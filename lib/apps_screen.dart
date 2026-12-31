import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'tame_premium_look.dart';
import 'theme.dart';
import 'tv_bridge.dart';
import 'widgets.dart';

class _Want {
  final String name, store; // store = where to get it if it isn't on this box
  final RegExp label;
  _Want(this.name, this.store, String l) : label = RegExp(l, caseSensitive: false);
}

/// Your streaming apps, two rows of four. OK opens one, like the TV's home screen does.
class AppsScreen extends StatefulWidget {
  final TameLook look;
  final bool ask; // hold BACK isn't set up yet, and you haven't been asked
  final VoidCallback? onAsked;
  const AppsScreen({super.key, required this.look, this.ask = false, this.onAsked});
  @override
  State<AppsScreen> createState() => _AppsScreenState();
}

class _AppsScreenState extends State<AppsScreen> with WidgetsBindingObserver {
  static final _want = [
    _Want('Philo', 'com.philo.philo.google', r'^philo\b'),
    _Want('YouTube', 'com.google.android.youtube.tv', r'^youtube$'),
    _Want('Paramount+', 'com.cbs.ott', r'^paramount'),
    _Want('Hulu', 'com.hulu.livingroomplus', r'^hulu\b'),
    _Want('Netflix', 'com.netflix.ninja', r'^netflix\b'),
    _Want('Peacock', 'com.peacocktv.peacockandroid', r'^peacock\b'),
    _Want('Prime Video', 'com.amazon.amazonvideo.livingroom', r'prime video'),
    _Want('Tubi', 'com.tubitv', r'^tubi\b'),
  ];

  final FocusNode _focus = FocusNode();
  final Map<int, String> _pkg = {};
  final Map<int, Uint8List> _pic = {};
  bool ready = false;
  int at = 0;
  String? note;
  DateTime _backKeyAt = DateTime(2000);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _look();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _focus.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed) _look(); // you may have just installed one
  }

  Future<void> _look() async {
    final all = await TvBridge.apps();
    if (!mounted) return;
    setState(() {
      ready = true;
      _pkg.clear();
      for (var i = 0; i < _want.length; i++) {
        for (final a in all) {
          if (a.pkg == _want[i].store || _want[i].label.hasMatch(a.label.trim())) {
            _pkg[i] = a.pkg;
            break;
          }
        }
      }
    });
    for (final e in _pkg.entries.toList()) {
      if (_pic.containsKey(e.key)) continue;
      final b = await TvBridge.picture(e.value);
      if (!mounted) return;
      if (b != null) setState(() => _pic[e.key] = b);
    }
  }

  late bool _ask = widget.ask;
  int? _asking; // the app you picked, while the question is up
  int _answer = 1;

  void _answered() {
    final i = _asking;
    setState(() => _asking = null);
    if (i == null) return;
    if (_answer == 0) {
      _open(i);
    } else {
      TvBridge.backSettings().then((ok) {
        if (!ok && mounted) setState(() => note = 'This device doesn\'t have that setting');
      });
    }
  }

  Future<void> _open(int i) async {
    final p = _pkg[i];
    if ((p != null || const bool.fromEnvironment('APPS')) && _ask) {
      _ask = false;
      widget.onAsked?.call();
      setState(() {
        _asking = i;
        _answer = 1;
      });
      return;
    }
    final ok = p != null ? await TvBridge.open(p) : await TvBridge.store(_want[i].store);
    if (!ok && mounted) {
      setState(() => note = p != null ? '${_want[i].name} didn\'t open. Try again.' : '${_want[i].name} isn\'t on this device yet.');
    }
  }

  void _act(String a) {
    if (_asking != null) {
      if (a == 'ok') return _answered();
      if (a == 'back') return setState(() => _asking = null);
      return setState(() => _answer = 1 - _answer);
    }
    setState(() {
      note = null;
      switch (a) {
        case 'left':
          if (at % 4 > 0) at--;
        case 'right':
          if (at % 4 < 3) at++;
        case 'up':
          if (at >= 4) at -= 4;
        case 'down':
          if (at < 4) at += 4;
      }
    });
    if (a == 'ok') _open(at);
    if (a == 'back') Navigator.of(context).pop();
  }

  KeyEventResult _onKey(FocusNode n, KeyEvent e) {
    if (e is KeyRepeatEvent) return KeyEventResult.handled;
    if (e is! KeyDownEvent) return KeyEventResult.ignored;
    final k = e.logicalKey;
    String? a;
    if (k == LogicalKeyboardKey.arrowUp) a = 'up';
    if (k == LogicalKeyboardKey.arrowDown) a = 'down';
    if (k == LogicalKeyboardKey.arrowLeft) a = 'left';
    if (k == LogicalKeyboardKey.arrowRight) a = 'right';
    if (k == LogicalKeyboardKey.select ||
        k == LogicalKeyboardKey.enter ||
        k == LogicalKeyboardKey.numpadEnter ||
        k == LogicalKeyboardKey.gameButtonA) {
      a = 'ok';
    }
    if (k == LogicalKeyboardKey.escape ||
        k == LogicalKeyboardKey.goBack ||
        k == LogicalKeyboardKey.browserBack ||
        k == LogicalKeyboardKey.gameButtonB) {
      a = 'back';
      _backKeyAt = DateTime.now();
    }
    if (a == null) return KeyEventResult.ignored;
    _act(a);
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (did, r) {
        // ignore the system back that follows a Back key we already handled
        if (did || DateTime.now().difference(_backKeyAt).inMilliseconds < 1500) return;
        _act('back');
      },
      child: Focus(
        focusNode: _focus,
        autofocus: true,
        onKeyEvent: _onKey,
        child: Scaffold(
          backgroundColor: const Color(0xFF22242A),
          body: SizedBox.expand(
            child: FittedBox(
              fit: BoxFit.fill,
              child: SizedBox(
                width: 1280,
                height: 720,
                child: DefaultTextStyle(
                  style: ts(16),
                  child: Stack(children: [
                    const Positioned.fill(
                      child: DecoratedBox(
                        decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF383B42), Color(0xFF22242A)])),
                      ),
                    ),
                    Positioned(left: 60, top: 40, child: Text('Apps', style: ts(40, w: FontWeight.w700, c: Colors.white))),
                    // the chosen app is drawn last, so its shadow falls over its neighbors
                    for (final i in [for (var k = 0; k < _want.length; k++) if (k != at) k, at])
                      Positioned(
                        key: ValueKey('app-place-$i'),
                        left: 60 + (i % 4) * 300,
                        top: 160 + (i ~/ 4) * 227,
                        width: 260,
                        child: _tile(i),
                      ),
                    NoteSpot(note),
                    if (note == null)
                      const Positioned(
                        left: 48,
                        right: 48,
                        bottom: 16,
                        height: 34,
                        child: HintRow([ClearHint('OK', 'Open'), ClearHint('Back', 'Close')]),
                      ),
                    if (_asking != null)
                      Positioned.fill(
                        child: AskBox(
                          title: 'Come back with one button',
                          sub: 'In any app, hold BACK to come right back to Gate City TV. Your TV asks you to allow it first.\n\n1. Choose Set it up\n2. On the TV\'s list, choose "Hold BACK to return to Gate City TV"\n3. Turn it on, then press BACK until you\'re here again',
                          options: const ['Not now', 'Set it up'],
                          at: _answer,
                          ends: false,
                          onTap: (i) {
                            _answer = i;
                            _answered();
                          },
                        ),
                      ),
                  ]),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Wide TV pictures fill the whole tile. A square icon sits on a soft blur of its own colors.
  Widget _picture(Uint8List p) {
    final d = ByteData.sublistView(p);
    final wide = p.length > 24 && d.getUint32(16) > d.getUint32(20) * 1.4;
    if (wide) return Image.memory(p, gaplessPlayback: true, fit: BoxFit.cover, filterQuality: FilterQuality.medium);
    return Stack(fit: StackFit.expand, children: [
      Transform.scale(
        scale: 1.5,
        child: ImageFiltered(
          imageFilter: ImageFilter.blur(sigmaX: 26, sigmaY: 26),
          child: Image.memory(p, gaplessPlayback: true, fit: BoxFit.cover, cacheWidth: 120),
        ),
      ),
      const ColoredBox(color: Color(0x33000000)),
      Padding(
        padding: const EdgeInsets.all(22),
        child: Image.memory(p, gaplessPlayback: true, fit: BoxFit.contain, filterQuality: FilterQuality.medium),
      ),
    ]);
  }

  static const _lift = Duration(milliseconds: 220);

  Widget _tile(int i) {
    final f = at == i;
    final here = _pkg.containsKey(i);
    final pic = _pic[i];
    return GestureDetector(
      onTap: () {
        setState(() => at = i);
        _open(i);
      },
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        SizedBox(
          width: 260,
          height: 147,
          child: AnimatedSlide(
            offset: Offset(0, f ? -.055 : 0),
            duration: _lift,
            curve: Curves.easeOutCubic,
            child: AnimatedScale(
              key: ValueKey('app-tile-scale-$i'),
              scale: f ? 1.24 : 1,
              duration: _lift,
              curve: Curves.easeOutCubic,
              child: AnimatedContainer(
                duration: _lift,
                curve: Curves.easeOutCubic,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(15),
                  boxShadow: [BoxShadow(color: f ? const Color(0xB3000000) : const Color(0x00000000), blurRadius: f ? 32 : 0, spreadRadius: f ? -4 : 0, offset: Offset(0, f ? 24 : 0))],
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(15),
                  child: Stack(fit: StackFit.expand, children: [
                    DecoratedBox(
                      decoration: const BoxDecoration(gradient: kCharcoal),
                      // the app's own picture from this box; its name when there isn't one
                      child: pic != null
                          ? _picture(pic)
                          : Center(
                              child: Text(_want[i].name,
                                  style: ts(26, w: FontWeight.w700, c: here || !ready ? Colors.white : const Color(0x99FFFFFF))),
                            ),
                    ),
                    // the others sit back a little; a soft shine crosses the chosen one
                    AnimatedContainer(
                      duration: _lift,
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          stops: const [0, .42, .6],
                          colors: f
                              ? const [Color(0x2EFFFFFF), Color(0x14FFFFFF), Color(0x00FFFFFF)]
                              : const [Color(0x26141619), Color(0x26141619), Color(0x26141619)],
                        ),
                      ),
                    ),
                  ]),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 25),
        // only the app you're on is named
        SizedBox(
          height: 34,
          child: AnimatedOpacity(
            opacity: f ? 1 : 0,
            duration: _lift,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(here || !ready ? _want[i].name : 'Get ${_want[i].name}', style: ts(25, w: FontWeight.w700, c: Colors.white)),
            ),
          ),
        ),
      ]),
    );
  }
}
