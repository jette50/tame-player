package com.tameplayer.tame_player

import android.Manifest
import android.app.Activity
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.drawable.Drawable
import android.net.Uri
import android.os.Bundle
import android.speech.RecognitionListener
import android.speech.RecognizerIntent
import android.speech.SpeechRecognizer
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {
    companion object {
        @Volatile var inFront = false
        private var open = 0
    }

    override fun onCreate(b: Bundle?) {
        super.onCreate(b)
        open++
    }

    /** Leaving Tame: the video engine must not go on by itself once its screen is gone, or it ends in a crash. */
    override fun onDestroy() {
        open--
        if (open <= 0) android.os.Process.killProcess(android.os.Process.myPid())
        super.onDestroy()
    }

    override fun onResume() {
        super.onResume()
        inFront = true
    }

    override fun onPause() {
        inFront = false
        super.onPause()
    }

    private fun backOn(): Boolean {
        val on = android.provider.Settings.Secure.getString(contentResolver, "enabled_accessibility_services") ?: ""
        return on.split(":").any { it.startsWith("$packageName/") }
    }

    private val listenCode = 7301
    private val micCode = 7302
    private var heard: MethodChannel.Result? = null
    private var prompt = ""
    private var channel: MethodChannel? = null
    private var heardAny = false
    private val main = android.os.Handler(android.os.Looper.getMainLooper())
    private val tooLong = Runnable { // it never stays on "listening"
        if (recognizer == null) finishActivity(listenCode)
        done(if (heardAny) null else "!")
    }
    private var recognizer: SpeechRecognizer? = null
    private var soFar = ""
    private var startedAt = 0L
    private var retried = false
    private val again = Runnable { if (heard != null) direct() }
    private val enough = Runnable {
        val r = recognizer ?: return@Runnable
        try { r.stopListening() } catch (e: Exception) { }
        main.postDelayed({ if (recognizer === r && soFar.isNotBlank()) done(soFar) }, 700) // the words are in already
    }
    private val work = Executors.newSingleThreadExecutor()

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val ch = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "tame/tv")
        channel = ch
        ch.setMethodCallHandler { call, result ->
            when (call.method) {
                "apps" -> background(result) { installedApps() }
                "picture" -> background(result) { picture(call.arguments as String) }
                "open" -> result.success(openApp(call.arguments as String))
                "store" -> result.success(openStore(call.arguments as String))
                "maker" -> result.success(android.os.Build.MANUFACTURER + " " + android.os.Build.MODEL)
                "backOn" -> result.success(backOn())
                "sleep" -> result.success(BackService.sleep())
                "backSettings" -> result.success(start(Intent(android.provider.Settings.ACTION_ACCESSIBILITY_SETTINGS)))
                "cacheDir" -> result.success(cacheDir.path)
                "canInstall" -> result.success(android.os.Build.VERSION.SDK_INT < 26 || packageManager.canRequestPackageInstalls())
                "mayInstall" -> result.success(mayInstall())
                "install" -> background(result) { install(call.arguments as String) }
                "installAsk" -> result.success(installAsk(call.arguments as String))
                "saveBackup" -> background(result) { saveBackup(call.arguments as String) }
                "readBackup" -> readBackup(result)
                "lastCrash" -> background(result) { lastCrash() }
                "canListen" -> result.success(listenIntent("").resolveActivity(packageManager) != null || SpeechRecognizer.isRecognitionAvailable(this))
                "listen" -> listen(call.arguments as? String ?: "", result)
                else -> result.notImplemented()
            }
        }
    }

    private fun background(result: MethodChannel.Result, job: () -> Any?) {
        work.execute {
            val r = try { job() } catch (e: Exception) { null }
            runOnUiThread { result.success(r) }
        }
    }

    // ---- updates: Android lets an app install a new version of itself once you've said it may

    private fun mayInstall(): Boolean {
        if (android.os.Build.VERSION.SDK_INT < 26 || packageManager.canRequestPackageInstalls()) return true
        val s = android.provider.Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES
        if (!start(Intent(s, Uri.parse("package:$packageName")))) start(Intent(android.provider.Settings.ACTION_SECURITY_SETTINGS))
        return false
    }

    /** Android 12 and newer let an app update itself without a second "Update?" question. */
    private fun install(path: String): Boolean {
        if (android.os.Build.VERSION.SDK_INT < 31) return installAsk(path)
        return try {
            InstallReceiver.commit(applicationContext, java.io.File(path))
            true
        } catch (e: Exception) { installAsk(path) }
    }

    /** The box's own install screen, which always asks first. */
    private fun installAsk(path: String): Boolean {
        val uri = androidx.core.content.FileProvider.getUriForFile(this, "$packageName.files", java.io.File(path))
        return start(Intent(Intent.ACTION_VIEW)
            .setDataAndType(uri, "application/vnd.android.package-archive")
            .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION))
    }

    // ---- backup

    private val backupName = "Tame Player backup.json"
    private val pickCode = 7303
    private var picking: MethodChannel.Result? = null

    private fun saveBackup(text: String): String {
        val f = java.io.File(filesDir, backupName)
        f.writeText(text)
        if (android.os.Build.VERSION.SDK_INT >= 29) try {
            val where = android.provider.MediaStore.Downloads.EXTERNAL_CONTENT_URI
            contentResolver.delete(where, "_display_name=?", arrayOf(backupName))
            val v = android.content.ContentValues()
            v.put("_display_name", backupName)
            v.put("mime_type", "application/json")
            contentResolver.insert(where, v)?.let { u -> contentResolver.openOutputStream(u)?.use { it.write(text.toByteArray()) } }
        } catch (e: Exception) { }
        return f.path
    }

    /** The one saved here; on a fresh install, one you pick from Downloads. */
    private fun readBackup(result: MethodChannel.Result) {
        val f = java.io.File(filesDir, backupName)
        if (f.exists()) return result.success(f.readText())
        picking?.success(null)
        picking = result
        try {
            startActivityForResult(Intent(Intent.ACTION_OPEN_DOCUMENT).addCategory(Intent.CATEGORY_OPENABLE).setType("*/*"), pickCode)
        } catch (e: Exception) {
            picking = null
            result.success(null)
        }
    }

    /** The last few times the app closed by itself, the newest first, and what Android says about them. */
    private fun lastCrash(): List<Map<String, Any?>> {
        if (android.os.Build.VERSION.SDK_INT < 30) return emptyList()
        val am = getSystemService(ACTIVITY_SERVICE) as android.app.ActivityManager
        val bad = mapOf(
            android.app.ApplicationExitInfo.REASON_CRASH to "app",
            android.app.ApplicationExitInfo.REASON_CRASH_NATIVE to "video",
            android.app.ApplicationExitInfo.REASON_ANR to "froze",
            android.app.ApplicationExitInfo.REASON_LOW_MEMORY to "memory",
            android.app.ApplicationExitInfo.REASON_EXCESSIVE_RESOURCE_USAGE to "power",
        )
        // running out of memory while it's in the background is normal, so only what happened on screen counts
        val list = am.getHistoricalProcessExitReasons(packageName, 0, 16).filter {
            bad.containsKey(it.reason) && it.importance <= android.app.ActivityManager.RunningAppProcessInfo.IMPORTANCE_FOREGROUND_SERVICE
        }.take(5)
        val day = java.text.SimpleDateFormat("MMM d, h:mm a", java.util.Locale.US)
        return list.mapIndexed { i, e ->
            mapOf(
                "when" to day.format(java.util.Date(e.timestamp)),
                "why" to bad[e.reason],
                "code" to "Android ${android.os.Build.VERSION.RELEASE}, signal ${e.status}, ${e.rss / 1024} MB",
                "trace" to if (i == 0) trace(e) else null,
            )
        }
    }

    /** The names of the parts that were running when it stopped. Nothing else is taken out: no addresses, no channel names. */
    private fun trace(e: android.app.ApplicationExitInfo): String? = try {
        if (e.reason == android.app.ApplicationExitInfo.REASON_CRASH_NATIVE && android.os.Build.VERSION.SDK_INT >= 31)
            e.traceInputStream?.use { Tombstone(it.readBytes()).short() }
        else null
    } catch (x: Throwable) { null }

    // ---- other apps

    private fun installedApps(): List<Map<String, String>> {
        val out = LinkedHashMap<String, Map<String, String>>()
        for (cat in listOf(Intent.CATEGORY_LEANBACK_LAUNCHER, Intent.CATEGORY_LAUNCHER)) {
            for (r in packageManager.queryIntentActivities(Intent(Intent.ACTION_MAIN).addCategory(cat), 0)) {
                val pkg = r.activityInfo.packageName
                if (pkg != packageName && !out.containsKey(pkg)) {
                    out[pkg] = mapOf("pkg" to pkg, "label" to r.activityInfo.applicationInfo.loadLabel(packageManager).toString())
                }
            }
        }
        return out.values.toList()
    }

    private fun launchIntent(pkg: String): Intent? =
        packageManager.getLeanbackLaunchIntentForPackage(pkg) ?: packageManager.getLaunchIntentForPackage(pkg)

    private fun picture(pkg: String): ByteArray? {
        val pm = packageManager
        val intent = launchIntent(pkg)
        val d: Drawable = (intent?.let { try { pm.getActivityBanner(it) } catch (e: Exception) { null } })
            ?: pm.getApplicationBanner(pkg) ?: pm.getApplicationIcon(pkg)
        val w0 = if (d.intrinsicWidth > 0) d.intrinsicWidth else 192
        val h0 = if (d.intrinsicHeight > 0) d.intrinsicHeight else 192
        val k = 640f / maxOf(w0, h0)
        val w = (w0 * k).toInt().coerceAtLeast(1)
        val h = (h0 * k).toInt().coerceAtLeast(1)
        val b = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
        d.setBounds(0, 0, w, h)
        d.draw(Canvas(b))
        val o = ByteArrayOutputStream()
        b.compress(Bitmap.CompressFormat.PNG, 100, o)
        b.recycle()
        return o.toByteArray()
    }

    private fun start(i: Intent): Boolean = try {
        startActivity(i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)); true
    } catch (e: Exception) { false }

    private fun openApp(pkg: String): Boolean = launchIntent(pkg)?.let { start(it) } ?: false

    private fun openStore(pkg: String): Boolean =
        start(Intent(Intent.ACTION_VIEW, Uri.parse("market://details?id=$pkg"))) ||
            start(Intent(Intent.ACTION_VIEW, Uri.parse("https://play.google.com/store/apps/details?id=$pkg")))

    // ---- voice search

    private fun listenIntent(p: String) = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH)
        .putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
        .putExtra(RecognizerIntent.EXTRA_MAX_RESULTS, 1)
        .putExtra(RecognizerIntent.EXTRA_PROMPT, p)

    // Tamé listens by itself first. The box's own voice screen is only the backup: on some boxes it never answers.
    private fun listen(p: String, result: MethodChannel.Result) {
        done(null) // only one at a time
        heard = result
        prompt = p
        heardAny = false
        retried = false
        if (!SpeechRecognizer.isRecognitionAvailable(this)) return boxScreen()
        if (checkSelfPermission(Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED) direct()
        else requestPermissions(arrayOf(Manifest.permission.RECORD_AUDIO), micCode)
    }

    private fun boxScreen() {
        if (heard == null) return
        try {
            startActivityForResult(listenIntent(prompt), listenCode)
            main.removeCallbacks(tooLong)
            main.postDelayed(tooLong, 20000)
        } catch (e: Exception) {
            done("!")
        }
    }

    private fun direct() {
        val r = try { SpeechRecognizer.createSpeechRecognizer(this) } catch (e: Exception) { return boxScreen() }
        recognizer = r
        soFar = ""
        main.removeCallbacks(tooLong)
        main.postDelayed(tooLong, 12000)
        startedAt = android.os.SystemClock.elapsedRealtime()
        r.setRecognitionListener(object : RecognitionListener {
            override fun onResults(b: Bundle?) = done(words(b))
            override fun onError(e: Int) {
                if (recognizer !== r) return
                if (soFar.isNotBlank()) return done(soFar)
                // the first try often fails at once while the box's voice service wakes up: try once more
                if (!retried && android.os.SystemClock.elapsedRealtime() - startedAt < 3000) {
                    retried = true
                    recognizer = null
                    try { r.destroy() } catch (x: Exception) { }
                    main.postDelayed(again, 400)
                    return
                }
                // it ran, but nobody said anything it knew
                if (e == SpeechRecognizer.ERROR_NO_MATCH || e == SpeechRecognizer.ERROR_SPEECH_TIMEOUT) return done(null)
                recognizer = null
                main.removeCallbacks(tooLong)
                try { r.destroy() } catch (x: Exception) { }
                boxScreen()
            }
            override fun onReadyForSpeech(b: Bundle?) {
                heardAny = true
                channel?.invokeMethod("voice", "ready")
            }
            override fun onBeginningOfSpeech() {}
            override fun onRmsChanged(v: Float) {}
            override fun onBufferReceived(b: ByteArray?) {}
            override fun onEndOfSpeech() {}
            override fun onPartialResults(b: Bundle?) {
                val t = words(b)?.takeIf { it.isNotBlank() } ?: return
                channel?.invokeMethod("voice", t)
                if (t == soFar) return
                soFar = t
                main.removeCallbacks(enough)
                main.postDelayed(enough, 900) // nothing new for a moment: that was all of it
            }
            override fun onEvent(t: Int, b: Bundle?) {}
        })
        try { r.startListening(listenIntent(prompt).putExtra(RecognizerIntent.EXTRA_PARTIAL_RESULTS, true)) } catch (e: Exception) {
            recognizer = null
            boxScreen()
        }
    }

    private fun words(b: Bundle?) = b?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)?.firstOrNull()

    private fun done(text: String?) {
        main.removeCallbacks(tooLong)
        main.removeCallbacks(enough)
        main.removeCallbacks(again)
        val r = heard
        heard = null
        r?.success(text)
        try { recognizer?.destroy() } catch (e: Exception) { }
        recognizer = null
    }

    override fun onRequestPermissionsResult(code: Int, permissions: Array<out String>, grants: IntArray) {
        super.onRequestPermissionsResult(code, permissions, grants)
        if (code == micCode) {
            if (grants.firstOrNull() == PackageManager.PERMISSION_GRANTED) direct() else boxScreen()
        }
    }

    override fun onActivityResult(code: Int, res: Int, data: Intent?) {
        super.onActivityResult(code, res, data)
        if (code == pickCode) {
            val text = try { data?.data?.let { u -> contentResolver.openInputStream(u)?.use { it.readBytes().toString(Charsets.UTF_8) } } } catch (e: Exception) { null }
            picking?.success(text)
            picking = null
        }
        if (code == listenCode) {
            done(if (res == Activity.RESULT_OK) data?.getStringArrayListExtra(RecognizerIntent.EXTRA_RESULTS)?.firstOrNull() else null)
        }
    }
}
