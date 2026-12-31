import 'dart:async';
import 'dart:collection';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import 'state.dart';
import 'tame_premium_look.dart';
import 'theme.dart';
import 'widgets.dart';

/// One movie or episode to play, and what comes after it.
class VodPlay {
  final String url, title, subtitle, resumeKey, capKey;
  final int startAt; // seconds
  final VodPlay? Function()? next;
  final void Function()? started;
  const VodPlay(this.url, this.title, this.subtitle, this.resumeKey, {this.startAt = 0, this.capKey = '', this.next, this.started});
}

/// Full-screen player for a movie or an episode, with a progress bar and resume.
class VodPlayer extends StatefulWidget {
  final AppState app;
  final VodPlay play;
  const VodPlayer({super.key, required this.app, required this.play});

  @override
  State<VodPlayer> createState() => _VodPlayerState();
}

String hms(Duration d) {
  final h = d.inHours, m = d.inMinutes % 60, s = d.inSeconds % 60;
  final mm = m.toString().padLeft(h > 0 ? 2 : 1, '0'), ss = s.toString().padLeft(2, '0');
  return h > 0 ? '$h:$mm:$ss' : '$mm:$ss';
}

/// A movie that's already loading while you're still reading about it, so it starts right after you press Play.
class MovieAhead {
  static MovieAhead? _now;
  static bool get waiting => _now != null;

  final Player player;
  final String url;
  final int startAt;
  late final VideoController vc = VideoController(player, configuration: videoConfig());
  late final Future<void> pic, opened;
  late final StreamSubscription _err;
  bool failed = false;

  MovieAhead._(this.player, this.url, this.startAt, AppState app) {
    vc;
    final (w0, h0) = sizeFrom(app.opt('vodsize', '1920x1080'));
    pic = readyPicture(player, vc, w: w0, h: h0);
    _err = player.stream.error.listen((_) => failed = true);
    opened = () async {
      try {
        await _tuneMovie(player, app, startAt);
        await pic;
        await player.open(Media(url), play: false).timeout(const Duration(seconds: 14));
      } catch (_) {
        failed = true;
      }
    }();
  }

  static void get(AppState app, String url, int startAt) {
    if (_now?.url == url) return;
    drop();
    _now = MovieAhead._(Player(configuration: const PlayerConfiguration(bufferSize: 64 * 1024 * 1024)), url, startAt, app);
  }

  static MovieAhead? take(String url) {
    final x = _now;
    if (x == null) return null;
    if (x.url != url || x.failed) {
      drop();
      return null;
    }
    _now = null;
    x._err.cancel();
    return x;
  }

  static void drop() {
    final x = _now;
    _now = null;
    if (x == null) return;
    x._err.cancel();
    letGoOf(x.player);
  }
}

/// Tunes the engine for quick starts.
Future<void> _tuneMovie(Player player, AppState app, int startAt) async {
  final d = player.platform as dynamic;
  final props = <String, String>{
    'cache': 'yes',
    // saves up a moment first, so it starts once and keeps going instead of stopping again right away
    'cache-pause-initial': 'yes',
    'cache-pause-wait': '1.5',
    'demuxer-max-bytes': '${64 * 1024 * 1024}',
    'demuxer-readahead-secs': '60',
    'cache-secs': '60',
    'network-timeout': '20',
    // look at less of the file before the picture starts, and jump to the nearest full picture
    'demuxer-lavf-probesize': '1000000',
    'demuxer-lavf-analyzeduration': '1',
    'hr-seek': 'no',
    'sid': 'no',
    'user-agent': app.opt('ua', 'tame') == 'vlc' ? 'VLC/3.0.20 LibVLC/3.0.20' : 'TamePlayer/0.1',
    'alang': app.opt('alang', 'eng,en'),
    'start': startAt > 5 ? '$startAt' : 'none',
  };
  for (final e in props.entries) {
    try {
      await d.setProperty(e.key, e.value);
    } catch (_) {}
  }
}

class _VodPlayerState extends State<VodPlayer> with WidgetsBindingObserver {
  late VodPlay it = widget.play;
  late Player player;
  late VideoController vc;
  bool _compat = false, _gone = false;
  final FocusNode _focus = FocusNode();
  final List<StreamSubscription> _subs = [];
  Duration pos = Duration.zero, total = Duration.zero;
  bool playing = true, buffering = true, osd = true, _seeked = false;
  String? error;
  Timer? _osdTimer, _saveTimer;
  DateTime _lastBack = DateTime(2000);

  GlobalKey<VideoState> _pic = GlobalKey();
  final Stopwatch _asked = Stopwatch()..start(); // since you pressed OK
  final List<String> _marks = [];
  bool _moving = false, _slow = false;
  Timer? _slowTimer;

  MovieAhead? _ahead;

  /// Opens the title, resuming right at the saved spot. One that was loading already only has to go.
  Future<void> _start() async {
    final a = _ahead;
    _ahead = null;
    if (a != null) {
      _seeked = true;
      _mark('ready');
      it.started?.call();
      await a.opened;
      if (!mounted || !identical(a.player, player)) return;
      if (a.failed) return _fresh();
      if (it.startAt != a.startAt) await player.seek(Duration(seconds: it.startAt));
      await player.play();
      return;
    }
    await _tuneMovie(player, widget.app, it.startAt);
    if (it.startAt > 5) _seeked = true;
    _mark('ready');
    it.started?.call();
    if (!mounted) return;
    final p = player;
    try {
      await _picReady;
      if (mounted && identical(p, player)) await p.open(Media(it.url)).timeout(const Duration(seconds: 14));
    } on TimeoutException {
      // the video engine got stuck: start over once with a new one
      if (!mounted || !identical(p, player) || _stuck) return;
      _stuck = true;
      debugPrint('tame: started a new player (movie)');
      _fresh();
    } catch (_) {}
  }

  bool _stuck = false;
  Future<void> _picReady = Future.value();

  void _fresh() {
    final old = player;
    for (final x in _subs) {
      x.cancel();
    }
    _subs.clear();
    _seeked = false;
    setState(_make);
    letGoOf(old);
    _start();
  }

  /// From the moment you press OK until the picture really moves, and what took how long.
  void _mark(String what) {
    if (_moving) return;
    _marks.add('$what ${(_asked.elapsedMilliseconds / 1000).toStringAsFixed(1)}');
    if (what != 'moving') return;
    _moving = true;
    _slowTimer?.cancel();
    final s = '${(_asked.elapsedMilliseconds / 1000).toStringAsFixed(1)} seconds';
    final line = '$s|${it.title}: $s (${_marks.join(', ')})';
    widget.app.keepQuiet('vodtimes', [line, ...widget.app.opt('vodtimes', '').split('\n').where((x) => x.isNotEmpty).take(4)].join('\n'));
    if (_slow && mounted) setState(() => _slow = false);
  }

  /// A new title: the clock starts again.
  void _askAgain() {
    _asked
      ..reset()
      ..start();
    _marks.clear();
    _moving = _slow = false;
    _slowTimer?.cancel();
    _slowTimer = Timer(const Duration(seconds: 6), () {
      if (mounted && !_moving) setState(() => _slow = true);
    });
  }

  // ---- captions: remembered for this movie, or for the whole show
  String _note = '';
  Timer? _noteTimer;
  late bool caps = _capsFor(it);
  bool _capsFor(VodPlay p) => widget.app.opt('cap_${p.capKey}', widget.app.opt('subs', 'no') == 'auto' ? 'on' : 'off') == 'on';
  List<SubtitleTrack> get _capTracks => [for (final t in player.state.tracks.subtitle) if (t.id != 'auto' && t.id != 'no') t];

  bool _picCaps = false;
  static bool _isPic(SubtitleTrack t) => RegExp('pgs|dvd|dvb|xsub', caseSensitive: false).hasMatch(t.codec ?? '');

  void _applyCaps() {
    final l = _capTracks;
    if (l.isEmpty) return;
    if (!caps) {
      player.setSubtitleTrack(SubtitleTrack.no());
      return;
    }
    final want = widget.app.opt('alang', 'eng,en').split(',');
    // words first; captions that come as pictures inside the movie can't be shown
    final words = [for (final t in l) if (!_isPic(t)) t];
    _picCaps = words.isEmpty;
    final from = words.isEmpty ? l : words;
    player.setSubtitleTrack(from.firstWhere((t) => want.contains((t.language ?? '').toLowerCase()), orElse: () => from.first));
  }

  void _toggleCaps() {
    _showOsd();
    if (_capTracks.isEmpty) return _say(it.subtitle == 'Movie' ? 'This movie has no captions' : 'This episode has no captions');
    setState(() => caps = !caps);
    widget.app.setOpt('cap_${it.capKey}', caps ? 'on' : 'off');
    _applyCaps();
    _say(!caps
        ? 'Captions off'
        : _picCaps
            ? 'These captions are pictures. Gate City TV can\'t show that kind yet'
            : 'Captions on');
  }

  void _say(String t) {
    _noteTimer?.cancel();
    setState(() => _note = t);
    _noteTimer = Timer(const Duration(milliseconds: 2400), () {
      if (mounted) setState(() => _note = '');
    });
  }

  // ---- the next episode: the button fills up slowly, then it plays
  VodPlay? _next;
  bool _nextSeen = false; // asked for, once per episode
  bool _nextOff = false; // you chose to keep watching this one
  double _fill = 0;
  int _nextIdx = 0;
  Timer? _fillTimer;

  void _nextSoon() {
    if (_nextSeen || it.next == null || total < const Duration(minutes: 3) || total - pos > const Duration(seconds: 25)) return;
    _nextSeen = true;
    _next = it.next!();
    if (_next == null) return;
    _fill = 0;
    _nextIdx = 0;
    _fillTimer = Timer.periodic(const Duration(milliseconds: 100), (_) {
      if (!mounted || !playing) return;
      setState(() => _fill += .1 / 12);
      if (_fill >= 1) _goNext();
    });
    setState(() => osd = false);
  }

  void _endNext() {
    _fillTimer?.cancel();
    setState(() => _next = null);
  }

  void _goNext() {
    final n = _next ?? it.next?.call();
    _fillTimer?.cancel();
    if (n == null) return;
    widget.app.setVodPos(it.resumeKey, 0); // this one is finished
    setState(() {
      it = n;
      _next = null;
      _nextSeen = false;
      _nextOff = false;
      _target = null;
      _scrub = false;
      _frames.clear();
      pos = total = Duration.zero;
      buffering = true;
      error = null;
      _seeked = false;
      caps = _capsFor(n);
    });
    _askAgain();
    _start();
    _showOsd();
  }

  void _make() {
    final a = _ahead = _compat ? null : MovieAhead.take(it.url);
    if (a != null) {
      player = a.player;
      vc = a.vc;
      _picReady = a.pic;
    } else {
      player = Player(configuration: const PlayerConfiguration(bufferSize: 64 * 1024 * 1024));
      vc = VideoController(player, configuration: videoConfig(compat: _compat));
      final (w0, h0) = sizeFrom(widget.app.opt('vodsize', '1920x1080'));
      _picReady = readyPicture(player, vc, w: w0, h: h0);
    }
    _pic = GlobalKey();
    _from = null;
    _subs.add(player.stream.position.listen((p) {
      if (!mounted) return;
      final to = _target;
      if (to != null) {
        // keep showing where you jumped to until the picture gets there
        if (_seekTimer != null || ((p - to).inSeconds.abs() > 12 && DateTime.now().difference(_sentAt).inSeconds < 6)) return;
        _target = null;
      }
      // "moving" only counts once the picture has really gone on for half a second
      if (!_moving && (player.state.width ?? 0) > 0 && !player.state.buffering && player.state.playing) {
        if (_from == null || p < _from!) _from = p;
        if (p - _from! >= const Duration(milliseconds: 500)) _mark('moving');
      }
      setState(() => pos = p);
      _keepFrame();
      _nextSoon();
    }));
    _subs.add(player.stream.duration.listen((d) {
      if (!mounted) return;
      if (d > Duration.zero && !_marks.any((x) => x.startsWith('provider'))) _mark('provider');
      setState(() => total = d);
      if (!_seeked && d > Duration.zero && it.startAt > 5 && pos < const Duration(seconds: 3)) {
        _seeked = true;
        player.seek(Duration(seconds: it.startAt));
      }
    }));
    _subs.add(player.stream.tracks.listen((_) => _applyCaps()));
    _subs.add(player.stream.width.listen((w) {
      if ((w ?? 0) <= 0 || _marks.any((x) => x.startsWith('picture'))) return;
      _mark('picture');
      Future.delayed(const Duration(seconds: 2), () {
        final s = '${player.state.width}x${player.state.height}';
        if (mounted && (player.state.height ?? 0) > 0) widget.app.setOpt('vodsize', s);
      });
    }));
    _subs.add(player.stream.playing.listen((p) {
      if (!mounted) return;
      setState(() => playing = p);
      _captionSpot();
    }));
    _subs.add(player.stream.buffering.listen((b) {
      if (mounted) setState(() => buffering = b);
    }));
    _subs.add(player.stream.error.listen((e) {
      _failed();
    }));
    _subs.add(player.stream.completed.listen((done) {
      if (done) {
        widget.app.setVodPos(it.resumeKey, 0);
        if (!mounted) return;
        if (!_nextOff && it.next?.call() != null) return _goNext();
        Navigator.of(context).maybePop();
      }
    }));
    if (a != null) {
      // what it found out while it was loading ahead
      total = player.state.duration;
      if (total > Duration.zero) _marks.add('provider 0.0');
      if ((player.state.width ?? 0) > 0) _marks.add('picture 0.0');
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _applyCaps();
      });
    }
  }

  Duration? _from; // where the picture was when it first showed

  /// It wouldn't start: try once more the backup way before giving up.
  void _failed() {
    if (!mounted || _gone || pos > Duration.zero) return;
    if (_compat) {
      setState(() => error = 'This title won\'t play right now. Try again later.');
      return;
    }
    _compat = true;
    _fresh();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    // another app came to the front: pause here and keep the spot
    if (s == AppLifecycleState.paused) {
      _save();
      player.pause();
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _askAgain();
    _make();
    _start();
    _saveTimer = Timer.periodic(const Duration(seconds: 10), (_) => _save());
    _showOsd();
  }

  void _save() {
    final t = total.inSeconds, p = pos.inSeconds;
    if (t <= 0) return;
    // finished (last 3%) → start over next time
    widget.app.setVodPos(it.resumeKey, p > t * 0.97 ? 0 : p);
  }

  @override
  void dispose() {
    _gone = true;
    WidgetsBinding.instance.removeObserver(this);
    _save();
    for (final s in _subs) {
      s.cancel();
    }
    _osdTimer?.cancel();
    _noteTimer?.cancel();
    _fillTimer?.cancel();
    _seekTimer?.cancel();
    _scrubTimer?.cancel();
    _saveTimer?.cancel();
    _slowTimer?.cancel();
    _focus.dispose();
    letGoOf(player);
    super.dispose();
  }

  bool _osdAll = true; // the time bar and the buttons too, or only the title

  /// BACK first takes the buttons away and leaves the title. The next one stops.
  void _showOsd({bool all = true}) {
    setState(() {
      osd = true;
      _osdAll = all;
    });
    _captionSpot();
    _osdTimer?.cancel();
    _osdTimer = Timer(const Duration(seconds: 4), () {
      if (!mounted || !playing) return;
      setState(() => osd = false);
      _captionSpot();
    });
  }

  /// Captions sit near the bottom, and only move up while the time bar is there.
  EdgeInsets _captionPad() {
    final h = MediaQuery.maybeSizeOf(context)?.height ?? 540;
    return EdgeInsets.fromLTRB(h * .06, 0, h * .06, h * (_scrub ? .56 : osd || !playing ? .285 : .055));
  }

  void _captionSpot() => WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _pic.currentState?.setSubtitleViewPadding(_captionPad());
      });

  // ---- jumping: presses add up, and it loads once when you stop. Holding the button goes faster and faster.
  Duration? _target;
  Timer? _seekTimer;
  DateTime _sentAt = DateTime(2000), _holdFrom = DateTime(2000);

  void _seekBy(int seconds) {
    var t = (_target ?? pos) + Duration(seconds: seconds);
    if (t < Duration.zero) t = Duration.zero;
    if (total > Duration.zero && t > total) t = total - const Duration(seconds: 1);
    _target = t;
    setState(() {
      pos = t;
      _scrub = true;
    });
    _scrubTimer?.cancel();
    _scrubTimer = Timer(const Duration(milliseconds: 2400), () {
      if (!mounted) return;
      setState(() => _scrub = false);
      _captionSpot();
    });
    _seekTimer?.cancel();
    _seekTimer = Timer(const Duration(milliseconds: 550), () {
      _seekTimer = null;
      _sentAt = DateTime.now();
      if (mounted && _target != null) player.seek(_target!);
    });
    _showOsd();
  }

  // ---- the pictures while you go back: small ones of what you've already seen, kept as it plays.
  // Nothing extra is asked from the provider, so it never uses up another one of your screens.
  bool _scrub = false;
  Timer? _scrubTimer;
  final GlobalKey _shot = GlobalKey();
  final SplayTreeMap<int, Uint8List> _frames = SplayTreeMap(); // second -> picture
  bool _shooting = false;
  static const _every = 10; // seconds between two pictures

  Uint8List? _frameAt(int s, {int near = 6}) {
    if (s < -near) return null;
    final a = _frames.lastKeyBefore(s + 1), b = _frames.firstKeyAfter(s);
    int? k;
    if (a != null && s - a <= near) k = a;
    if (b != null && b - s <= near && (k == null || b - s < s - k)) k = b;
    return k == null ? null : _frames[k];
  }

  Future<void> _keepFrame() async {
    final s = pos.inSeconds;
    if (_shooting || !_moving || !playing || buffering || _target != null || _scrub || _frameAt(s, near: _every - 1) != null) return;
    _shooting = true;
    final of = it.url;
    try {
      final box = _shot.currentContext?.findRenderObject();
      if (box is! RenderRepaintBoundary || box.size.width <= 0) return;
      final img = await box.toImage(pixelRatio: 288 / box.size.width);
      final raw = await img.toByteData(format: ui.ImageByteFormat.rawRgba);
      var seen = false; // a picture that's all dark says nothing
      for (var i = 0; raw != null && i + 2 < raw.lengthInBytes && !seen; i += 4 * 53) {
        seen = raw.getUint8(i) > 34 || raw.getUint8(i + 1) > 34 || raw.getUint8(i + 2) > 34;
      }
      final png = seen ? await img.toByteData(format: ui.ImageByteFormat.png) : null;
      if (const bool.fromEnvironment('APPS') || const bool.hasEnvironment('HOST')) debugPrint('tame: frame $s ${img.width}x${img.height} seen=$seen ${png?.lengthInBytes}');
      img.dispose();
      if (!mounted || it.url != of) return;
      _frames[s] = png?.buffer.asUint8List() ?? _nothing;
      if (_frames.length > 420) {
        // a long movie: every other one of the older half goes
        final old = _frames.keys.take(210).toList();
        for (var i = 1; i < old.length; i += 2) {
          _frames.remove(old[i]);
        }
      }
    } catch (_) {
      _frames[s] = _nothing;
    } finally {
      _shooting = false;
    }
  }

  static final Uint8List _nothing = Uint8List(0);

  /// Five pictures in a row; the one in the white frame is where you'll be.
  Widget _strip() {
    final at = pos.inSeconds;
    final l = [for (var i = -2; i <= 2; i++) at + i * _every < 0 ? null : _frameAt(at + i * _every)];
    if (!l.any((x) => x != null && x.isNotEmpty)) return const SizedBox.shrink();
    Widget one(int i) {
      final mid = i == 2;
      final b = l[i];
      final r = BorderRadius.circular(mid ? 11 : 8);
      return Container(
        width: mid ? 264 : 212,
        height: mid ? 149 : 119,
        margin: const EdgeInsets.symmetric(horizontal: 5),
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(color: const Color(0xB3101114), borderRadius: r),
        foregroundDecoration: BoxDecoration(borderRadius: r, border: Border.all(color: mid ? Colors.white : const Color(0x33FFFFFF), width: mid ? 3.5 : 1)),
        child: b == null || b.isEmpty ? null : Image.memory(b, fit: BoxFit.cover, gaplessPlayback: true, filterQuality: FilterQuality.medium),
      );
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: FittedBox(fit: BoxFit.scaleDown, child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [for (var i = 0; i < 5; i++) one(i)])),
    );
  }

  /// The line, with a white dot where you are. While you go back or ahead, the time rides along above the dot.
  Widget _line(double wide, double frac) {
    final x = wide * frac.clamp(0.0, 1.0);
    final d = _scrub ? 22.0 : 15.0;
    return SizedBox(
      width: wide,
      height: _scrub ? 54 : 24,
      child: Stack(clipBehavior: Clip.none, children: [
        Positioned(left: 0, bottom: 9, child: progressBar(wide, frac)),
        if (total > Duration.zero) ...[
          Positioned(
            left: x - d / 2,
            bottom: 12 - d / 2,
            child: Container(width: d, height: d, decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle, boxShadow: [BoxShadow(color: Color(0xB3000000), blurRadius: 7, offset: Offset(0, 2))])),
          ),
          if (_scrub)
            Positioned(
              left: (x - 60).clamp(0.0, wide - 120),
              width: 120,
              bottom: 27,
              child: Text(hms(pos), textAlign: TextAlign.center, style: ts(21, w: FontWeight.w700, c: Colors.white)),
            ),
        ],
      ]),
    );
  }

  int _step(KeyEvent e) {
    if (e is KeyDownEvent) {
      _holdFrom = DateTime.now();
      return 10;
    }
    final ms = DateTime.now().difference(_holdFrom).inMilliseconds;
    return ms < 1500 ? 10 : ms < 4000 ? 20 : 40;
  }

  KeyEventResult _onKey(FocusNode n, KeyEvent e) {
    if (e is! KeyDownEvent && e is! KeyRepeatEvent) return KeyEventResult.ignored;
    final k = e.logicalKey;
    final ok = k == LogicalKeyboardKey.select || k == LogicalKeyboardKey.enter || k == LogicalKeyboardKey.numpadEnter || k == LogicalKeyboardKey.gameButtonA;
    if (_next != null && !osd) {
      // the Next Episode buttons are up
      if (k == LogicalKeyboardKey.arrowLeft || k == LogicalKeyboardKey.arrowRight) {
        setState(() => _nextIdx = k == LogicalKeyboardKey.arrowLeft ? 0 : 1);
        return KeyEventResult.handled;
      }
      if (ok && e is KeyDownEvent) {
        if (_nextIdx == 0) {
          _goNext();
        } else {
          _nextOff = true;
          _endNext();
        }
        return KeyEventResult.handled;
      }
    }
    if (k == LogicalKeyboardKey.arrowDown) {
      if (e is KeyDownEvent) _toggleCaps();
    } else if (k == LogicalKeyboardKey.arrowLeft) {
      _seekBy(-_step(e));
    } else if (k == LogicalKeyboardKey.arrowRight) {
      _seekBy(_step(e));
    } else if (k == LogicalKeyboardKey.mediaRewind || k == LogicalKeyboardKey.comma) {
      _seekBy(-30);
    } else if (k == LogicalKeyboardKey.mediaFastForward || k == LogicalKeyboardKey.period) {
      _seekBy(30);
    } else if (e is KeyRepeatEvent) {
      return KeyEventResult.handled;
    } else if (ok ||
        k == LogicalKeyboardKey.space ||
        k == LogicalKeyboardKey.mediaPlayPause ||
        k == LogicalKeyboardKey.mediaPlay ||
        k == LogicalKeyboardKey.mediaPause ||
        k == LogicalKeyboardKey.keyP) {
      player.playOrPause();
      _showOsd();
    } else if (k == LogicalKeyboardKey.arrowUp) {
      _showOsd();
    } else if (k == LogicalKeyboardKey.escape ||
        k == LogicalKeyboardKey.goBack ||
        k == LogicalKeyboardKey.browserBack ||
        k == LogicalKeyboardKey.backspace) {
      _back();
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  void _back() {
    final now = DateTime.now();
    if (now.difference(_lastBack).inMilliseconds < 300) return;
    _lastBack = now;
    if (osd && _osdAll && _moving && error == null) return _showOsd(all: false);
    _save(); // before the page behind shows, so Resume is there right away
    Navigator.of(context).maybePop();
  }

  @override
  Widget build(BuildContext context) {
    final frac = total.inMilliseconds > 0 ? pos.inMilliseconds / total.inMilliseconds : 0.0;
    return Focus(
      focusNode: _focus,
      autofocus: true,
      onKeyEvent: _onKey,
      child: Scaffold(
        backgroundColor: Colors.black,
        body: GestureDetector(
          onTap: () {
            player.playOrPause();
            _showOsd();
          },
          child: Stack(fit: StackFit.expand, children: [
            RepaintBoundary(
              key: _shot,
              child: Video(
                key: _pic, // a new one for every player
                controller: vc,
                controls: NoVideoControls,
                fill: Colors.black,
                subtitleViewConfiguration: _capLook,
              ),
            ),
            // everything over the picture is drawn on the same scale as the guide
            FittedBox(fit: BoxFit.fill, child: SizedBox(width: 1280, height: 720, child: _over(frac))),
          ]),
        ),
      ),
    );
  }

  late final SubtitleViewConfiguration _capLook = captionLook(widget.app.opt('capsize', 'l'));

  Widget _over(double frac) => Stack(fit: StackFit.expand, children: [
            if (buffering && error == null)
              Center(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  const SizedBox(width: 48, height: 48, child: CircularProgressIndicator(color: TP.orange, strokeWidth: 3)),
                  if (!_moving) ...[
                    const SizedBox(height: 18),
                    Text(it.title, style: ts(24, w: FontWeight.w700, c: Colors.white)),
                    const SizedBox(height: 5),
                    Text(_slow ? 'Your provider is slow with this one. Hang on.' : 'Getting it ready', style: ts(17, c: TameText.secondary)),
                  ],
                ]),
              ),
            if (error != null)
              Center(child: Text(error!, textAlign: TextAlign.center, style: ts(22, w: FontWeight.w700))),
            if (!playing && error == null)
              Center(
                child: Container(
                  width: 110,
                  height: 110,
                  alignment: Alignment.center,
                  decoration: const BoxDecoration(color: Color(0xA6050C16), shape: BoxShape.circle),
                  child: const Icon(Icons.pause_rounded, size: 70, color: Colors.white),
                ),
              ),
            if (_next != null && !osd) _nextCard(),
            NoteSpot(_note.isEmpty ? null : _note, bottom: osd || !playing ? 352 : 190),
            AnimatedOpacity(
              opacity: osd || !playing ? 1 : 0,
              duration: const Duration(milliseconds: 250),
              child: Align(
                alignment: Alignment.bottomCenter,
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.fromLTRB(48, 70, 48, 12),
                  decoration: const BoxDecoration(
                    gradient: kSeeThrough,
                  ),
                  child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                    if (_scrub && _osdAll) Center(child: _strip()),
                    if (it.subtitle.isNotEmpty) Text(it.subtitle, style: ts(16, c: TameText.secondary)),
                    Text(it.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(27, w: FontWeight.w700, c: Colors.white)),
                    if (!_osdAll) const SizedBox(height: 16),
                    if (_osdAll) ...[
                    LayoutBuilder(
                      builder: (context, c) => GestureDetector(
                        onTapDown: (d) {
                          if (total > Duration.zero) {
                            player.seek(total * (d.localPosition.dx / c.maxWidth).clamp(0.0, 1.0).toDouble());
                          }
                        },
                        child: Container(color: Colors.transparent, child: _line(c.maxWidth, frac)),
                      ),
                    ),
                    Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                      Text(hms(pos), style: ts(16.5, w: FontWeight.w600, c: Colors.white)),
                      Text(total > Duration.zero ? '-${hms(total - pos)}' : '', style: ts(16.5, w: FontWeight.w600, c: Colors.white)),
                    ]),
                    const SizedBox(height: 10),
                    SizedBox(
                      height: 36,
                      child: HintRow([
                        const Kbd('◀', 'Back 10 seconds'),
                        const Kbd('▶', 'Ahead 10 seconds'),
                        Kbd('OK', playing ? 'Pause' : 'Play'),
                        Kbd('▼', _capTracks.isEmpty ? 'No captions' : 'Captions: ${caps ? 'On' : 'Off'}'),
                        const Kbd('BACK', 'Hide'),
                      ]),
                    ),
                    ],
                  ]),
                ),
              ),
            ),
          ]);

  /// "Next Episode" fills up from the left, then plays by itself. The other button lets this one finish.
  Widget _nextCard() {
    Widget btn(int i, String label, {double fill = 0}) {
      final on = _nextIdx == i;
      return GestureDetector(
        onTap: () {
          if (i == 0) return _goNext();
          _nextOff = true;
          _endNext();
        },
        child: Container(
          height: 40,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: on ? Colors.white : const Color(0xC41B1E23),
            borderRadius: BorderRadius.circular(11),
            border: Border.all(color: on ? Colors.white : const Color(0x4DFFFFFF)),
          ),
          child: Stack(children: [
            if (fill > 0)
              Positioned.fill(
                child: FractionallySizedBox(
                  alignment: Alignment.centerLeft,
                  widthFactor: fill.clamp(0.0, 1.0).toDouble(),
                  child: ColoredBox(color: on ? const Color(0xFFF7A878) : const Color(0x99F4752A)),
                ),
              ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18),
              child: Center(
                widthFactor: 1,
                child: Text(label, style: ts(16.5, w: FontWeight.w700, c: on ? TameText.inkOnWhite : Colors.white)),
              ),
            ),
          ]),
        ),
      );
    }

    return Positioned(
      right: 48,
      bottom: 48,
      child: Column(crossAxisAlignment: CrossAxisAlignment.end, mainAxisSize: MainAxisSize.min, children: [
        Text(_next!.title,
            style: ts(17, w: FontWeight.w600, c: Colors.white).copyWith(shadows: const [Shadow(color: Color(0xE6000000), blurRadius: 8)])),
        const SizedBox(height: 12),
        Row(children: [btn(0, 'Next Episode', fill: _fill), const SizedBox(width: 10), btn(1, 'Watch credits')]),
      ]),
    );
  }
}
