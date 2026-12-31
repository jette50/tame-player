import 'dart:async';
import 'dart:ui' show ImageFilter;
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'live_screen.dart';
import 'login_screen.dart';
import 'state.dart';
import 'theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();
  SystemChrome.setPreferredOrientations([DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]);
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
  final app = AppState();
  runApp(TameApp(app: app));
  await app.load();
}

class TameApp extends StatelessWidget {
  final AppState app;
  const TameApp({super.key, required this.app});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Tame Player',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        colorScheme: const ColorScheme.dark(primary: TP.orange, surface: TP.panel),
        scaffoldBackgroundColor: TP.bgBot,
        fontFamily: 'Roboto',
      ),
      home: IntroGate(
        app: app,
        child: ListenableBuilder(
        listenable: app,
        builder: (context, _) {
          if (!app.ready) {
            return Container(
              decoration: TP.background,
              alignment: Alignment.center,
              child: Image.asset('assets/logo.png', width: 140),
            );
          }
          if (app.acc == null) return LoginScreen(app: app);
          return ValueListenableBuilder<AppState?>(
            valueListenable: sampleGuide,
            builder: (context, demo, _) => LiveScreen(key: ValueKey(demo == null), app: demo ?? app),
          );
        },
        ),
      ),
    );
  }
}

/// Becomes true when the intro has finished (the guide waits for it before playing a channel).
final introDone = ValueNotifier<bool>(false);

/// True while the opening is on screen, so the press that skips it doesn't reach the guide underneath.
bool introUp = false;

double _c01(double v) => v < 0 ? 0 : (v > 1 ? 1 : v);

/// The opening: the shield eases in on a silver screen, the name follows, one shine passes,
/// and it gives way to the guide. About three seconds; any button skips it.
class IntroGate extends StatefulWidget {
  final Widget child;
  final AppState app;
  const IntroGate({super.key, required this.child, required this.app});

  @override
  State<IntroGate> createState() => _IntroGateState();
}

class _IntroGateState extends State<IntroGate> with SingleTickerProviderStateMixin {
  late final AnimationController c;
  bool done = false;
  Player? _sound;

  @override
  void initState() {
    super.initState();
    introUp = true;
    HardwareKeyboard.instance.addHandler(_skip);
    c = AnimationController(vsync: this, duration: const Duration(milliseconds: 3000));
    _run();
    _playSound();
  }

  bool _skip(KeyEvent e) {
    if (e is! KeyDownEvent || done) return false;
    _sound?.dispose();
    _sound = null;
    _finish();
    return true;
  }

  void _finish() {
    if (done || !mounted) return;
    HardwareKeyboard.instance.removeHandler(_skip);
    c.stop();
    introDone.value = true;
    setState(() => done = true);
    // a moment's grace, so the same press isn't also taken by the guide
    Timer(const Duration(milliseconds: 250), () => introUp = false);
  }

  Future<void> _run() async {
    await c.animateTo(0.88);
    // wait on the logo only briefly for the channels; the guide shows its own loading after that
    final until = DateTime.now().add(const Duration(seconds: 2));
    while (mounted && !done && (!widget.app.ready || widget.app.loading) && DateTime.now().isBefore(until)) {
      await Future.delayed(const Duration(milliseconds: 150));
    }
    if (!mounted || done) return;
    await c.animateTo(1);
    _finish();
  }

  Future<void> _playSound() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      var which = prefs.getString('opt_introsound') ?? 'cinematic';
      if (which == 'off') return;
      if (which != 'streaming') which = 'cinematic';
      if (!mounted || done) return; // already skipped
      final p = Player();
      _sound = p;
      await p.setVolume(80);
      await p.open(Media('asset:///assets/intro_$which.wav'));
      Future.delayed(const Duration(seconds: 6), () {
        if (!identical(_sound, p)) return; // skipped, so it's already gone
        p.dispose();
        _sound = null;
      });
    } catch (_) {}
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_skip);
    c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(children: [
      widget.child,
      if (!done)
        Positioned.fill(
          child: GestureDetector(
            onTap: _finish,
            child: AnimatedBuilder(animation: c, builder: (context, _) => IntroScreen(t: c.value)),
          ),
        ),
    ]);
  }
}

/// One frame of the opening; [t] runs from 0 to 1.
class IntroScreen extends StatelessWidget {
  final double t;
  const IntroScreen({super.key, required this.t});

  @override
  Widget build(BuildContext context) {
    double step(double from, double length) => Curves.easeOutCubic.transform(_c01((t - from) / length));
    final pop = step(0, .25);
    final name = step(.18, .22);
    final shine = _c01((t - .42) / .26);
    final gone = Curves.easeInOut.transform(_c01((t - .89) / .05));
    final out = Curves.easeInOut.transform(_c01((t - .93) / .07));
    Widget sheen(Widget child) => ShaderMask(
          blendMode: BlendMode.srcATop,
          shaderCallback: (r) => LinearGradient(
            begin: Alignment(-1 + 4 * shine - 1.5, -0.4),
            end: Alignment(-1 + 4 * shine - 0.5, 0.4),
            colors: const [Color(0x00FFFFFF), Color(0x99FFFFFF), Color(0x00FFFFFF)],
          ).createShader(r),
          child: child,
        );
    Text word(String text, double size, FontWeight weight, Color color, double spacing) => Text(text,
        style: TextStyle(fontFamily: 'Montserrat', fontWeight: weight, fontSize: size, height: 1,
            letterSpacing: spacing, color: color, decoration: TextDecoration.none));
    return Opacity(
      opacity: 1 - out,
      child: DecoratedBox(
        // satin silver, deeper toward the bottom
        decoration: const BoxDecoration(gradient: LinearGradient(
          begin: Alignment(-.35, -1), end: Alignment(.35, 1),
          colors: [Color(0xFFBCC3CC), Color(0xFFD6DBE1), Color(0xFFA8B0BB), Color(0xFF808996)],
          stops: [0, .4, .68, 1],
        )),
        child: DecoratedBox(
          decoration: const BoxDecoration(gradient: RadialGradient(
            center: Alignment(0, -.2), radius: .75,
            colors: [Color(0x73FFFFFF), Color(0x00FFFFFF)],
          )),
          child: FittedBox(
            child: SizedBox(
              width: 1280,
              height: 720,
              child: Opacity(
                opacity: 1 - gone,
                child: Column(children: [
                  const SizedBox(height: 100),
                  Opacity(
                    opacity: pop,
                    child: Transform.scale(
                      scale: .92 + .08 * pop,
                      child: Stack(children: [
                        // a soft shadow in the shield's own shape
                        Transform.translate(
                          offset: const Offset(0, 20),
                          child: ImageFiltered(
                            imageFilter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
                            child: Image.asset('assets/logo_large.png', height: 273, color: const Color(0x520A1624)),
                          ),
                        ),
                        sheen(Image.asset('assets/logo_large.png', height: 273, filterQuality: FilterQuality.high)),
                      ]),
                    ),
                  ),
                  const SizedBox(height: 46),
                  Opacity(
                    opacity: name,
                    child: Transform.translate(
                      offset: Offset(0, 14 * (1 - name)),
                      child: sheen(Column(children: [
                        word('TAMÉ', 107, FontWeight.w800, const Color(0xFF052B47), 8),
                        const SizedBox(height: 22),
                        word('PLAYER', 32, FontWeight.w700, const Color(0xFFA84608), 17),
                      ])),
                    ),
                  ),
                ]),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
