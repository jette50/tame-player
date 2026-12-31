package com.tameplayer.tame_player

import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageInstaller
import android.net.Uri
import androidx.core.content.FileProvider
import java.io.File

/** Installs a new version of the app and hears back from Android how it went. */
class InstallReceiver : BroadcastReceiver() {
    companion object {
        private const val PATH = "path"

        /** Only call on Android 12 or newer, and off the main thread: it copies the whole file. */
        fun commit(c: Context, apk: File) {
            val installer = c.packageManager.packageInstaller
            val params = PackageInstaller.SessionParams(PackageInstaller.SessionParams.MODE_FULL_INSTALL)
            params.setAppPackageName(c.packageName)
            params.setRequireUserAction(PackageInstaller.SessionParams.USER_ACTION_NOT_REQUIRED)
            val id = installer.createSession(params)
            try {
                installer.openSession(id).use { s ->
                    s.openWrite("app.apk", 0, apk.length()).use { out ->
                        apk.inputStream().use { it.copyTo(out) }
                        s.fsync(out)
                    }
                    val back = Intent(c, InstallReceiver::class.java).putExtra(PATH, apk.path)
                    // Android writes its answer into this, so it has to be changeable
                    val p = PendingIntent.getBroadcast(c, id, back, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_MUTABLE)
                    s.commit(p.intentSender)
                }
            } catch (e: Exception) {
                try { installer.abandonSession(id) } catch (x: Exception) { }
                throw e
            }
        }
    }

    override fun onReceive(c: Context, i: Intent) {
        when (i.getIntExtra(PackageInstaller.EXTRA_STATUS, PackageInstaller.STATUS_FAILURE)) {
            PackageInstaller.STATUS_SUCCESS, PackageInstaller.STATUS_FAILURE_ABORTED -> return // done, or you said no
            PackageInstaller.STATUS_PENDING_USER_ACTION -> {
                @Suppress("DEPRECATION")
                val ask = i.getParcelableExtra<Intent>(Intent.EXTRA_INTENT) ?: return
                open(c, ask)
            }
            else -> { // this box won't do it that way: use its own install screen
                val path = i.getStringExtra(PATH) ?: return
                try {
                    val uri: Uri = FileProvider.getUriForFile(c, "${c.packageName}.files", File(path))
                    open(c, Intent(Intent.ACTION_VIEW)
                        .setDataAndType(uri, "application/vnd.android.package-archive")
                        .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION))
                } catch (e: Exception) { }
            }
        }
    }

    private fun open(c: Context, i: Intent) {
        try { c.startActivity(i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)) } catch (e: Exception) { }
    }
}
