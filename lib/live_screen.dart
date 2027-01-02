import 'dart:math' as math;
import 'dart:async';
import 'dart:ui' show ImageFilter;
import 'dart:io' show InternetAddress, Platform, exit;

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import 'apps_screen.dart';
import 'login_screen.dart';
import 'main.dart' show introDone, introUp;
import 'multi_screen.dart';
import 'remote_page.dart';
import 'search_match.dart';
import 'shelf_card.dart';
import 'state.dart';
import 'tonight_screen.dart';
import 'station.dart';
import 'tame_premium_look.dart';
import 'theme.dart';
import 'tv_bridge.dart';
import 'updater.dart';
import 'vod_screen.dart';
import 'widgets.dart';
import 'xtream.dart';

enum Area { guide, menu, full, settings, dialog, input, side, tonight }

const double kChW = 308;
const Color kPanelLine = Color(0x47FFFFFF);
/// Options under a heading: plain and a shade softer, so the bright bold heading stands apart.
const Color _softInk = Color(0xFFD6D9DE);
const Color _gold = Color(0xFFE8C57A); // rings and marks (page headings are white)
const double _guideInset = 48;
const double _heroTop = 30;
// Keep the filters fixed below the preview, then leave a separate clear gap
// before the guide timeline. Header and footer sit on the same theme canvas.
const double _guideFilterTop = 297;
const double _guideHeroHeight = 332;
const double _timelineHeight = 28;
const double _guideFooterHeight = 32; // the button hints, with open space above them
const double _previewWidth = 448;
const double _previewHeight = _previewWidth * 9 / 16;
const double _infoLeft = _guideInset + _previewWidth + 40;
const double _infoDrop = 30; // the details sit lower, beside the middle of the preview
const double _clockWidth = 150;
const double _setPanelW = 400; // settings, on the right
const double _previewRight = _guideInset + _clockWidth + 22;


int clampI(int v, int lo, int hi) => v < lo ? lo : (v > hi ? hi : v);

class _SetItem {
  final String label, value;
  final void Function(int dir)? change;
  final VoidCallback? open; // OK opens a list to pick from instead of stepping to the next value
  final bool button, header, note, card;
  final bool? fav; // shield at the end of the row: filled = favorite
  final String help, ok; // one plain sentence about it, and what the OK button does here
  final int? number; // its place in your own order (0 = no place yet)
  final Channel? ch;
  final bool? eye; // open = it shows in your guide, closed = hidden
  final bool? check; // ticked in a list you're choosing from
  final IconData? icon; // drawn as a tile
  _SetItem(this.label, this.value, this.change,
      {this.button = false, this.open, this.fav, this.help = '', this.ok = '', this.number, this.ch, this.card = false, this.eye, this.check, this.icon})
      : header = false,
        note = false;
  _SetItem._text(this.label, this.note)
      : value = '',
        change = null,
        open = null,
        fav = null,
        button = false,
        help = '',
        ok = '',
        number = null,
        ch = null,
        card = false,
        eye = null,
        check = null,
        icon = null,
        header = true;
  factory _SetItem.header(String label) => _SetItem._text(label, false);
  factory _SetItem.note(String label) => _SetItem._text(label, true);
}

class _Result {
  final Channel ch;
  final Program? p;
  final String title, sub;
  _Result(this.ch, this.p, this.title, this.sub);
}

class _MenuItem {
  final String kind, label;
  final int cat, count;
  final IconData? icon;
  _MenuItem(this.kind, this.label, {this.cat = -1, this.count = 0, this.icon});
}

class LiveScreen extends StatefulWidget {
  final AppState app;
  const LiveScreen({super.key, required this.app}) : previewForTesting = null;

  // Render the real guide in widget tests, with synthetic listings and no native player.
  @visibleForTesting
  const LiveScreen.forGuideTest({super.key, required this.app, required Widget preview})
      : previewForTesting = preview;
  final Widget? previewForTesting;

  @override
  State<LiveScreen> createState() => _LiveScreenState();
}

class _LiveScreenState extends State<LiveScreen> with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  AppState get app => widget.app;

  late Player player;
  late VideoController vc;
  late final AnimationController stripes;
  final FocusNode _focus = FocusNode();
  final Follow _menuScroll = Follow();
  final Follow _guideMenuScroll = Follow();
  final List<StreamSubscription> _subs = [];
  Timer? _tick, _osdTimer, _toastTimer, _watchTimer;

  Area area = Area.guide;
  int catIdx = 0, menuIdx = 0, row = 0, top = 0, setIdx = 1, dlgIdx = 0;
  String _dlgTitle = '', _dlgSub = '', _dlgNo = 'Stay', _dlgYes = 'Exit';
  VoidCallback? _dlgYesAct;
  Area _dlgFrom = Area.guide;
  Program? _optProg;
  int? _prevId;
  // the channel shelf in full screen: rows of channels along the bottom
  List<(String, String, List<Channel>)> _shelf = const []; // group id, name, channels
  int shelfRow = 0, shelfIdx = 0;
  bool _quickGuide = false;
  // Main menu is an overlay, not a hidden focus band above the guide.
  bool _guideMenuOpen = false;
  bool _channelFocused = false;
  int _guideMenuIndex = 0;
  bool get _chromeFocused => area == Area.guide && _guideMenuOpen;
  (String, int, int, int)? _spot; // where you were in the guide when Back took you to full screen
  String setPage = 'main';
  double sw = 1280, sh = 720; // stage size: always fills the window exactly
  bool get roomy => true;
  // roomy: taller rows and wider half hours (about 2 hours across instead of 2½)
  // seven channels on Small, then six, five and four; they fill everything under the filters
  double get rowH => const {'xl': 78.0, 'large': 65.0, 'medium': 54.0}[app.opt('guidesize', _defSize)] ?? 45.0;
  double get _guideWidth => sw - 2 * _guideInset; // equal TV-safe margins on both sides
  double get pxPerMin => roomy ? (_guideWidth - kChW) / 120 : 980 / 150;
  static final String _defSize = Platform.isAndroid ? 'large' : 'small';
  int get rows => clampI(((sh - _guideHeroHeight - _timelineHeight - _guideFooterHeight) / rowH).floor(), 3, 30);
  int get winMin => ((_guideWidth - kChW) / pxPerMin + 0.001).floor();
  String _catId = '__all';
  Area _panelFrom = Area.guide;
  Channel? _optCh;
  String _inputMode = 'search';
  final TextEditingController _inputCtl = TextEditingController();
  late final FocusNode _inputFocus = FocusNode(onKeyEvent: _onInputKey);
  List<_Result> _results = [];
  int resIdx = 0;
  bool _unlocked = false;
  VoidCallback? _afterPin;
  int _retries = 0;
  Timer? _retryTimer;
  DateTime? _okDown;
  bool _longFired = false;
  UpdateInfo? _upd;
  double? _updProg;
  final GlobalKey _setFocusKey = GlobalKey();
  List<Channel> list = [];
  DateTime cursor = DateTime.now();
  DateTime win = floor30(DateTime.now());
  bool _past = false; // looking back at earlier shows in the guide (catch-up channels only)
  int? playingId;
  bool osd = false, buffering = false, hasVideo = false, paused = false, _triedAlt = false;
  String? playError, toast;
  DateTime _lastBack = DateTime(2000), _backKeyAt = DateTime(2000);
  List<Channel>? _seen;

  // ---------------------------------------------------------------- playback, set up by itself

  bool _otherName = false;
  bool _compat = false; // this channel needed the backup way to show video
  int _bufLevel = 0, _stalls = 0;

  void _startPlayer({bool compat = false}) {
    final old = _playerReady ? player : null;
    for (final x in _subs) {
      x.cancel();
    }
    _subs.clear();
    _compat = compat;
    player = Player(configuration: const PlayerConfiguration(bufferSize: 32 * 1024 * 1024));
    vc = VideoController(player, configuration: videoConfig(compat: compat));
    _playerReady = true;
    final (w0, h0) = sizeFrom(app.opt('vsize', ''));
    _picReady = readyPicture(player, vc, w: w0, h: h0);
    _subs.add(player.stream.buffering.listen((b) {
      if (!mounted) return;
      if (b) _onStall();
      setState(() => buffering = b);
    }));
    _subs.add(player.stream.width.listen((w) {
      if (!mounted) return;
      setState(() {
        hasVideo = (w ?? 0) > 0;
        if (hasVideo) _keepSize();
        if (hasVideo) _seenAt = DateTime.now();
        if (hasVideo && !_offAir) {
          _retries = 0;
          playError = null;
          if (_otherName) {
            // that name worked: use it from now on
            _otherName = false;
            app.setOpt('ua', app.opt('ua', 'tame') == 'vlc' ? 'tame' : 'vlc');
          }
        }
      });
    }));
    _subs.add(player.stream.completed.listen((done) {
      if (!done) return;
      // a live channel should never "finish". One that stops twice after the same short time is the provider's
      // own "offline" clip: from then on Tamé's screen stays up until the real channel is there.
      final ran = _seenAt == null ? null : DateTime.now().difference(_seenAt!);
      _seenAt = null;
      if (ran != null && ran.inSeconds < 40) {
        if (_clip != null && (ran - _clip!).inMilliseconds.abs() < 3000) _offAir = true;
        _clip = ran;
      } else if (ran != null) {
        _clip = null;
      }
      if (_offAir) {
        _hush(true);
        if (playingId != null && _clip != null) _knownOff[playingId!] = _clip!;
      }
      _scheduleReconnect();
    }));
    _applyPlayerProps();
    _subs.add(player.stream.error.listen(_onPlayError));
    if (old != null) {
      letGoOf(old); // only once its video has really stopped
    }
  }

  DateTime? _seenAt; // when the picture came up
  Duration? _clip; // how long the last short one lasted
  bool _offAir = false;
  final Map<int, Duration> _knownOff = {}; // channels seen playing the provider's offline clip, and how long it ran
  bool _asked = false; // OK was just pressed on the unavailable screen
  Timer? _askedTimer;
  void _hush(bool on) => (player.platform as dynamic)?.setProperty('mute', on ? 'yes' : 'no').catchError((_) {});

  void _backOnAir() {
    _seenAt = null;
    _clip = null;
    if (!_offAir) return;
    _offAir = false;
    _hush(false);
  }

  bool _playerReady = false;
  Future<void> _picReady = Future.value();

  /// A channel that keeps stopping gets more loaded ahead, without anyone touching a setting.
  void _onStall() {
    final t = _tuneAt;
    if (!hasVideo || paused || DateTime.now().difference(t).inSeconds < 8) return;
    _stalls++;
    if (_stalls >= 2 && _bufLevel < 2) {
      _stalls = 0;
      _bufLevel++;
      _applyPlayerProps();
    }
  }

  // ---------------------------------------------------------------- lifecycle

  @override
  void initState() {
    super.initState();
    TvBridge.canListen().then((v) => _canListen = v);
    if (widget.previewForTesting != null) {
      _boot = false;
      _opened = true;
      stripes = AnimationController(vsync: this, duration: const Duration(seconds: 7));
      _setCategory(0);
      playingId = list.isEmpty ? null : list.first.id;
      return;
    }
    if (app.sample) {
      _boot = false;
      WidgetsBinding.instance.addPostFrameCallback((_) => _toast('Sample guide with made-up channels. To leave, open the menu and pick Leave.'));
    }
    final look = app.opt('guideLook', 'espresso');
    if (TameLook.idOf(look) != look) app.setOpt('guideLook', TameLook.idOf(look));
    FocusManager.instance.addEarlyKeyEventHandler(_remKey);
    _startPlayer();
    stripes = AnimationController(vsync: this, duration: const Duration(seconds: 7))..repeat();
    _tick = Timer.periodic(const Duration(seconds: 15), (_) {
      if (!mounted) return;
      final now = DateTime.now();
      if (now.isAfter(app.rangeEnd.subtract(const Duration(hours: 6)))) app.resetRange();
      if (!_past && cursor.isBefore(now)) cursor = now;
      final minT = floor30(now);
      if (!_past && win.isBefore(minT)) win = minT;
      setState(() {});
      _checkReminders();
    });
    _watchTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      _sleepTick();
      _watch();
      _countViewing();
    });
    app.addListener(_onApp);
    WidgetsBinding.instance.addObserver(this);
    TvBridge.maker().then((v) {
      if (!mounted) return;
      if (area == Area.settings && setPage == 'remote') {
        setState(() => _maker = v);
      } else {
        _maker = v;
      }
    });
    _didBefore = app.didBefore;
    TvBridge.lastCrash().then((v) => _crash = v);
    TvBridge.backOn().then((v) => _backOn = v);
    WidgetsBinding.instance.addPostFrameCallback((_) => _onApp());
    introDone.addListener(_bootOver);
    Future.delayed(const Duration(seconds: 5), () => _checkUpdate(manual: false));
    _updTimer = Timer.periodic(const Duration(minutes: 30), (_) {
      if (_updProg == null) _checkUpdate(manual: false);
    });
  }

  @override
  void dispose() {
    _askedTimer?.cancel();
    FocusManager.instance.removeEarlyKeyEventHandler(_remKey);
    _remCard?.remove();
    _sleepCard?.remove();
    _darkCard?.remove();
    introDone.removeListener(_bootOver);
    app.removeListener(_onApp);
    WidgetsBinding.instance.removeObserver(this);
    for (final s in _subs) {
      s.cancel();
    }
    _tick?.cancel();
    _againTimer?.cancel();
    _backTimer?.cancel();
    _watchTimer?.cancel();
    _osdTimer?.cancel();
    _toastTimer?.cancel();
    _retryTimer?.cancel();
    _flipTimer?.cancel();
    _savedTimer?.cancel();
    _remTimer?.cancel();
    _againTimer?.cancel();
    _updTimer?.cancel();
    _updLater?.cancel();
    _inputCtl.dispose();
    _inputFocus.dispose();
    stripes.dispose();
    _menuScroll.dispose();
    _guideMenuScroll.dispose();
    _panelTick.dispose();
    _photo.dispose();
    _manyScroll.dispose();
    _focus.dispose();
    if (_playerReady) player.dispose();
    super.dispose();
  }

  bool _hadFullGuide = false;
  String? _seenSort;

  /// Channel order changes the guide right away, and you stay on the same channel.
  void _resort() {
    final id = cur?.id;
    final i = allCats.indexWhere((c) => c.id == _catId);
    if (i < 0) return;
    list = app.listFor(allCats[i]);
    final at = list.indexWhere((c) => c.id == id);
    row = at < 0 ? 0 : at;
    top = row - 1;
    _fixTop();
  }

  String? _errSeen;
  void _onApp() {
    _bootOver();
    if (app.error != _errSeen) {
      _errSeen = app.error;
      _whyNot();
    }
    if (!mounted) return;
    _news++;
    if (app.fullGuideLoaded != _hadFullGuide) {
      _hadFullGuide = app.fullGuideLoaded;
      if (area == Area.input && _inputMode == 'search') {
        WidgetsBinding.instance.addPostFrameCallback((_) => _onInputChanged(_inputCtl.text));
      }
    }
    final sort = app.opt('sort', 'provider');
    if (_seenSort != null && _seenSort != sort) _resort();
    _seenSort = sort;
    if (!identical(app.channels, _seen)) {
      _seen = app.channels;
      if (app.channels.isEmpty) {
        list = [];
        playingId = null;
        _stopPlay();
      } else {
        // opens on the group you were in last time
        final g = allCats.indexWhere((c) => c.id == _savedCat);
        _setCategory(g < 0 ? 0 : g);
        if (list.isEmpty) _setCategory(0);
        if (area == Area.menu) {
          // the side panel was opened before the channels were in
          _homeCat = _catId;
          _homeRow = _homeTop = 0;
        }
        Channel? last;
        for (final c in app.channels) {
          if (c.id == app.lastChannelId) last = c;
        }
        last ??= app.channels.first;
        // the last channel always plays by itself; when Tamé opens, straight in full screen
        final ch = last;
        _first = ch;
        final first = !_opened && _wantFull;
        _opened = true;
        // waits until the intro has finished before the channel (and its sound) starts
        void go() {
          introDone.removeListener(go);
          if (!mounted) return;
          if (playingId == null || introDone.value && !first) _tune(ch);
          if (first) _startFull(ch);
        }

        if (app.sample || app.offline) {
          // nothing can play: stay on the guide
          _opened = false;
          _boot = false;
        } else {
          introDone.value ? go() : introDone.addListener(go);
        }
        final i = list.indexOf(last);
        if (i >= 0) {
          row = i;
          top = i - 2;
          _fixTop();
        }
      }
    }
    setState(() {});
  }

  bool _opened = false;

  // the picture tests need to start on the guide sometimes
  static const _test = bool.fromEnvironment('APPS') || bool.hasEnvironment('HOST');

  /// Until the first channel is up, the screen is already the full one, so the guide never flashes by.
  late final bool _wantFull = !(_test && app.opt('open', 'full') == 'guide');
  late bool _boot = _wantFull;

  /// Opens in full screen. If the channel doesn't come up, the guide does.
  void _startFull(Channel ch) {
    if (area == Area.guide && playingId == ch.id) {
      _goFull();
      Future.delayed(const Duration(seconds: 25), () {
        if (mounted && area == Area.full && playingId == ch.id && !hasVideo) _exitFull();
      });
    }
    setState(() => _boot = false);
  }

  /// Nothing to play after all (no internet, or no channels): the guide and its message come up.
  void _bootOver() {
    if (!mounted || !_boot || !introDone.value || _opened) return;
    if (app.error != null || (app.ready && !app.loading && app.channels.isEmpty)) setState(() => _boot = false);
  }

  void _onPlayError(String e) {
    if (playingId == null || !mounted || (_flipTimer?.isActive ?? false)) return;
    if (!_triedAlt) {
      _triedAlt = true;
      _open(alt: true);
      return;
    }
    _scheduleReconnect();
  }

  void _scheduleReconnect() {
    if (!mounted || playingId == null || paused || (_flipTimer?.isActive ?? false)) return;
    void later(int seconds) {
      _retryTimer?.cancel();
      _retryTimer = Timer(Duration(seconds: seconds), () {
        if (mounted && playingId != null && playError != null) _open();
      });
    }

    if (_offAir) {
      setState(() => playError = 'This channel is off right now');
      return later(20);
    }
    if (_retries >= 5) {
      // last resort: play it the other way (not straight through the box's video chip)
      if (!_compat) {
        _retries = 0;
        _triedAlt = false;
        _startPlayer(compat: true);
        _open();
        return;
      }
      setState(() => playError = 'This channel isn\'t playing right now');
      return later(30); // it comes back by itself
    }
    _retries++;
    setState(() => playError = 'Reconnecting… ($_retries of 5)');
    _retryTimer?.cancel();
    _retryTimer = Timer(Duration(seconds: 2 * _retries), () {
      if (!mounted || playingId == null) return;
      if (_retries < 2) return _open();
      _otherName = _retries.isEven;
      _applyPlayerProps().then((_) {
        if (mounted && playingId != null) _open();
      });
    });
  }

  int _voiceStep(int id) => int.tryParse(app.opt('voice_$id', '')) ?? 0;
  String _voiceText(int id) => switch (_voiceStep(id)) { 0 => 'Normal', > 0 && final n => 'Later $n', final n => 'Sooner ${-n}' };

  /// Each step is a twentieth of a second.
  void _matchVoice() {
    final id = playingId;
    if (id == null) return;
    (player.platform as dynamic)?.setProperty('audio-delay', '${_voiceStep(id) * .05}').catchError((_) {});
  }

  /// Sends the playback settings to the video engine (mpv).
  Future<void> _applyPlayerProps() async {
    final pl = player.platform;
    if (pl == null) return;
    final d = pl as dynamic;
    // starts small so channels open fast; grows by itself if this channel keeps stopping
    final ahead = const ['30', '60', '120'][_bufLevel];
    final props = <String, String>{
      'cache': 'yes',
      'demuxer-lavf-probesize': '200000', // smaller probe = picture starts sooner
      'demuxer-lavf-analyzeduration': '0.4',
      'cache-pause-initial': 'no',
      'cache-pause-wait': const ['1', '3', '5'][_bufLevel],
      'demuxer-max-bytes': '${(32 << _bufLevel) * 1024 * 1024}',
      'cache-secs': ahead,
      'demuxer-readahead-secs': ahead,
      'network-timeout': '20',
      'deinterlace': 'auto', // only when a channel needs it
      'alang': app.opt('alang', 'eng,en'),
      'slang': app.opt('alang', 'eng,en'),
      'sid': app.opt('subs', 'no') == 'auto' ? 'auto' : 'no',
      'audio-delay': '${(playingId == null ? 0 : _voiceStep(playingId!)) * .05}',
      // some providers only let in names they know: after two failed tries it goes by the other name
      'user-agent': (app.opt('ua', 'tame') == 'vlc') != _otherName ? 'VLC/3.0.20 LibVLC/3.0.20' : 'TamePlayer/0.1',
    };
    for (final e in props.entries) {
      try {
        await d.setProperty(e.key, e.value);
      } catch (_) {}
    }
  }

  // ---------------------------------------------------------------- helpers

  List<ChannelGroup> get allCats => [
        const ChannelGroup('__all', 'All Channels'),
        const ChannelGroup('__fav', 'Favorites'),
        const ChannelGroup('__recent', 'Recently watched'),
        ...app.visibleCats,
      ];

  bool get _isFull =>
      _boot ||
      area == Area.full ||
      area == Area.side ||
      ((area == Area.settings || area == Area.input) && _panelFrom == Area.full) ||
      (area == Area.dialog && _dlgFrom == Area.full);

  Channel? get cur => (row >= 0 && row < list.length) ? list[row] : null;
  Channel? get playing => playingId == null ? null : app.byId[playingId];

  String fmt(DateTime t) {
    final m = t.minute.toString().padLeft(2, '0');
    if (app.use24) return '${t.hour.toString().padLeft(2, '0')}:$m';
    final h = t.hour % 12 == 0 ? 12 : t.hour % 12;
    return '$h:$m ${t.hour < 12 ? 'AM' : 'PM'}';
  }

  String dur(Duration d) {
    final m = d.inMinutes, h = m ~/ 60;
    return h > 0 ? '${h}h ${m % 60}m' : '${m}m';
  }

  /// "9:30 – 10:00 AM": AM/PM is written once when both times share it.
  String fmtRange(DateTime a, DateTime b) {
    final s = fmt(a), e = fmt(b);
    final same = !app.use24 && (a.hour < 12) == (b.hour < 12);
    return '${same ? s.substring(0, s.length - 3) : s} – $e';
  }

  int minsLeft(Program p, DateTime now) {
    final s = p.end.difference(now).inSeconds;
    return s <= 0 ? 0 : (s / 60).ceil();
  }

  /// "26m left", "3h 59m left"
  String leftText(Program p, DateTime now) => '${dur(Duration(minutes: minsLeft(p, now)))} left';

  double progress(Program p, DateTime now) {
    final total = p.end.difference(p.start).inSeconds;
    if (total <= 0 || !p.isLiveAt(now)) return 0;
    return now.difference(p.start).inSeconds / total;
  }

  void _fixTop() {
    if (row < top) top = row;
    if (row >= top + rows) top = row - rows + 1;
    final maxTop = list.length - rows;
    top = clampI(top, 0, maxTop < 0 ? 0 : maxTop);
  }

  void _setCategory(int i) {
    _justHidden = null;
    final cats = allCats;
    catIdx = clampI(i, 0, cats.length - 1);
    _catId = cats[catIdx].id;
    list = app.listFor(cats[catIdx]);
    // every group opens at its first channel, like a regular TV guide
    row = 0;
    top = 0;
    _channelFocused = false;
    _past = false;
    cursor = DateTime.now();
    win = floor30(cursor);
  }

  /// The app opens on this group next time.
  String get _savedCat => app.opt('lastcat_${app.acc?.key}', '__all');
  void _keepCat() => app.setOpt('lastcat_${app.acc?.key}', _catId);

  void _toNow() {
    _channelFocused = false;
    _past = false;
    cursor = DateTime.now();
    win = floor30(cursor);
  }

  /// Earlier shows only make sense on channels with catch-up: landing on any other channel goes back to now.
  void _leavePastIfNoCatchup() {
    if (_past && !(cur?.catchup ?? false)) _toNow();
  }

  void _ensureVis() {
    final minT = floor30(DateTime.now());
    final we = win.add(Duration(minutes: winMin));
    if (!cursor.isBefore(we.subtract(const Duration(minutes: 30)))) {
      win = floor30(cursor).subtract(const Duration(minutes: 30));
    }
    if (cursor.isBefore(win)) win = floor30(cursor);
    if (!_past && win.isBefore(minT)) win = minT;
    final first = floor30(app.rangeStart);
    if (win.isBefore(first)) win = first;
  }

  void _toast(String m) {
    if (area == Area.full && RegExp(r'^(▶|●)').hasMatch(m)) return; // the info bar already says it
    setState(() => toast = m);
    _toastTimer?.cancel();
    _toastTimer = Timer(Duration(milliseconds: m.length > 30 ? 3600 : 2400), () {
      if (mounted) setState(() => toast = null);
    });
  }

  // ---------------------------------------------------------------- playback

  DateTime _tuneAt = DateTime(2000);
  Timer? _tuneCardTimer;

  Timer? _flipTimer;
  int? _flipFrom;
  DateTime? _flipLast;

  /// Up and Down in full screen: the name shows at once, but only the channel you land on is loaded.
  /// Starting every channel you pass on the way was too much for the box.
  void _flip(Channel ch) {
    if (!(_flipTimer?.isActive ?? false)) _flipFrom = playingId;
    _flipTimer?.cancel();
    _retryTimer?.cancel();
    setState(() {
      playingId = ch.id;
      playError = null;
      paused = false;
    });
    // when you keep going one by one, wait until you've really stopped
    final quick = DateTime.now().difference(_tuneAt).inMilliseconds < 2000 || (_flipLast != null && DateTime.now().difference(_flipLast!).inMilliseconds < 1200);
    _flipLast = DateTime.now();
    _flipTimer = Timer(Duration(milliseconds: quick ? 650 : 300), () {
      if (!mounted) return;
      final from = _flipFrom;
      _flipFrom = null;
      if (from == ch.id) {
        setState(() {}); // back where you started: it never stopped
        return;
      }
      playingId = from;
      _tune(ch);
      if (area == Area.full) _showOsd();
    });
  }

  void _endFlip() {
    if (!(_flipTimer?.isActive ?? false)) return;
    _flipTimer!.cancel();
    playingId = _flipFrom;
    _flipFrom = null;
  }

  /// One channel at a time: a new one waits until the one before it has finished opening or closing.
  String? _want;
  bool _opening = false;
  int _stuck = 0;
  /// The next start gets the picture ready at this size.
  void _keepSize() => Future.delayed(const Duration(seconds: 3), () {
        final s = '${player.state.width}x${player.state.height}';
        if (mounted && (player.state.height ?? 0) > 0 && app.opt('vsize', '') != s) app.setOpt('vsize', s);
      });

  Future<void> _load(String url) async {
    _want = url;
    if (_opening) return;
    _opening = true;
    while (_want != null && mounted) {
      final u = _want!;
      _want = null;
      try {
        await _picReady;
        await player.open(Media(u)).timeout(const Duration(seconds: 6));
      } on TimeoutException {
        // the video engine got stuck: leave it behind and carry on with a new one
        if (!mounted) break;
        debugPrint('tame: started a new player (live)');
        _startPlayer(compat: _compat);
        _want ??= playingId == null ? null : u;
        if (++_stuck > 3) break;
        continue;
      } catch (_) {}
      _stuck = 0;
    }
    _opening = false;
  }

  // a picture that stands still while it should be playing gets a fresh start
  Duration _sawAt = Duration.zero;
  int _still = 0;
  Channel? _first; // the channel to start with; tried again if something got in the way
  int? _viewing;
  int _viewSecs = 0;

  /// Learns what you watch. A channel counts once you've stayed a minute, so flipping past doesn't.
  void _countViewing() {
    final id = playingId;
    final life = WidgetsBinding.instance.lifecycleState;
    if (id == null || paused || _away || area == Area.tonight || _darkCard != null || playError != null || _offAir ||
        (!app.sample && (!hasVideo || buffering)) || (life != null && life != AppLifecycleState.resumed)) {
      return;
    }
    if (id != _viewing) {
      _viewing = id;
      _viewSecs = 0;
    }
    _viewSecs++;
    if (_viewSecs == 60) {
      app.addWatched(id, 60);
    } else if (_viewSecs > 60 && _viewSecs % 30 == 0) {
      app.addWatched(id, 30);
    }
  }

  void _watch() {
    final f = _first;
    if (f != null && playingId == null && introDone.value && !_away && area != Area.input) _tune(f);
    // it has played on past the end of the "offline" clip: the real channel is back
    if (_offAir && _seenAt != null && !buffering && DateTime.now().difference(_seenAt!) > (_clip ?? const Duration(seconds: 40)) + const Duration(seconds: 4)) {
      _knownOff.remove(playingId);
      _backOnAir();
      _retries = 0;
      setState(() => playError = null);
    }
    if (playingId == null || paused || _away || buffering || !hasVideo || playError != null || _opening || (_flipTimer?.isActive ?? false)) {
      _still = 0;
      return;
    }
    final p = player.state.position;
    _still = p == _sawAt ? _still + 1 : 0;
    _sawAt = p;
    if (_still == 4) _open();
    if (_still >= 9) {
      _still = 0;
      _startPlayer(compat: _compat);
      _open();
    }
  }

  void _stopPlay() {
    _want = null;
    player.stop();
  }

  void _tune(Channel ch) {
    // the sample guide has no pictures, but you can still go full screen and try every button
    if (app.sample) {
      _first = null;
      if (playingId != null && playingId != ch.id) _prevId = playingId;
      setState(() {
        playingId = ch.id;
        playError = null;
        hasVideo = false;
        paused = false;
      });
      app.setLast(ch.id);
      return;
    }
    if (app.offline) {
      _toast('Your service is down, so channels can\'t play yet');
      return;
    }
    _first = null;
    _endFlip();
    if (app.isLocked(ch) && !_unlocked) {
      _askPin(() => _tune(ch));
      return;
    }
    _retries = 0;
    _retryTimer?.cancel();
    _backOnAir();
    if (playingId != ch.id) {
      // every channel starts out the fast way
      _stalls = 0;
      if (_otherName) {
        _otherName = false;
        _applyPlayerProps();
      }
      if (_compat) {
        _bufLevel = 0;
        _startPlayer();
      } else if (_bufLevel > 0) {
        _bufLevel = 0;
        _applyPlayerProps();
      }
    }
    if (playingId != null && playingId != ch.id) _prevId = playingId;
    setState(() {
      playingId = ch.id;
      playError = null;
      hasVideo = false;
      buffering = true;
      paused = false;
      _triedAlt = false;
    });
    _askedTimer?.cancel();
    _asked = false;
    if (_knownOff[ch.id] case final clip?) {
      // it was off a moment ago: stay on our screen and check quietly behind it
      _offAir = true;
      _clip = clip;
      _hush(true);
      setState(() => playError = 'This channel is off right now');
    }
    _matchVoice();
    app.setLast(ch.id);
    if (list.any((c) => c.id == ch.id)) {
      _playingFrom();
    } else {
      _playCat = ch.catId;
    }
    app.did('Watching live TV');
    // the big "Tuning in" card only shows if the picture takes longer than a moment
    _tuneAt = DateTime.now();
    _tuneCardTimer?.cancel();
    _tuneCardTimer = Timer(const Duration(milliseconds: 900), () {
      if (mounted) setState(() {});
    });
    _open();
  }

  void _open({bool alt = false}) {
    final ch = playing;
    final c = app.client;
    if (ch == null || c == null) return;
    final fmt = app.opt('fmt', 'auto');
    // the chosen format goes first; if it won't play, the other one gets a try
    final ext = (fmt == 'hls') != alt ? 'm3u8' : 'ts';
    _load(c.liveUrl(ch.id, ext: ext));
  }

  void _togglePause() {
    if (playingId == null) return;
    player.playOrPause();
    setState(() => paused = !paused);
    if (area == Area.full) _showOsd();
  }

  /// The channel you watched before this one, also after closing the app.
  Channel? get _prevCh {
    for (final id in [if (_prevId != null) _prevId!, ...app.recent]) {
      final c = app.byId[id];
      if (c != null && id != playingId && !app.hiddenCh.contains(id)) return c;
    }
    return null;
  }

  /// [keep]: Back from full screen returns to this same spot in the guide.
  void _goFull({bool keep = false}) {
    if (playingId == null) return;
    _channelFocused = false;
    _spot = keep ? (_catId, row, top, playingId!) : null;
    _leftFull = true;
    _fromTonight = false;
    app.keepQuiet('view', 'full');
    setState(() {
      area = Area.full;
      toast = null;
    });
    _showOsd();
  }

  /// You came out of full screen and did nothing else on the guide: leaving now counts as leaving from full screen.
  bool _leftFull = false;

  /// You started watching from Tonight, so Back takes you there first.
  bool _fromTonight = false;

  void _exitFull() {
    app.keepQuiet('view', 'guide');
    if (_fromTonight) {
      _fromTonight = false;
      // stay on the channel you're watching, even if the row has re-ordered since
      final picks = tonightPicks(app, DateTime.now());
      final i = (_tonightRow == 0 ? picks.now : picks.next).indexWhere((x) => x.ch.id == playingId);
      setState(() {
        if (i >= 0) _tonightCol = i;
        area = Area.tonight;
        osd = false;
        _spot = null;
        _toNow();
      });
      return;
    }
    setState(() {
      area = Area.guide;
      osd = false;
      final sp = _spot;
      _spot = null;
      if (sp != null && sp.$1 == _catId && sp.$4 == playingId && sp.$2 < list.length) {
        row = sp.$2;
        top = sp.$3;
        _toNow();
        return;
      }
      final i = list.indexWhere((c) => c.id == playingId);
      if (i >= 0) {
        row = i;
        _past = false;
        cursor = DateTime.now();
        win = floor30(cursor);
        _fixTop();
      }
    });
  }


  /// The channel panel. With it up, OK opens the options and BACK takes it away.
  void _showOsd() {
    setState(() => osd = true);
    _osdTimer?.cancel();
    _osdTimer = Timer(const Duration(seconds: 5), () {
      if (mounted && !paused) setState(() => osd = false);
    });
  }

  void _toggleFav(Channel? ch, {bool quiet = false}) {
    if (ch == null) return;
    final adding = !app.favs.contains(ch.id);
    app.toggleFav(ch.id);
    if (!quiet) _toast(adding ? '♥ Added to Favorites' : '♡ Removed from Favorites');
    if (allCats[catIdx].id == '__fav') {
      final id = cur?.id;
      list = app.listFor(allCats[catIdx]);
      row = clampI(list.indexWhere((c) => c.id == id), 0, list.isEmpty ? 0 : list.length - 1);
      _fixTop();
    }
  }

  void _quit() {
    app.keepQuiet('view', _leftFull ? 'full' : 'guide');
    _stopPlay();
    if (Platform.isAndroid || Platform.isIOS) {
      SystemNavigator.pop();
    } else {
      exit(0);
    }
  }

  DateTime? _updLooked; // when we last asked for a newer version

  /// Coming back to Tamé: look again, and ask again if an update is still waiting.
  /// A TV box keeps the app open in the background, so "when it starts" is not often enough.
  void _lookOnReturn() {
    final last = _updLooked;
    if (_updProg != null || (last != null && DateTime.now().difference(last) < const Duration(minutes: 2))) return;
    _updOffered = 0;
    _updLater?.cancel();
    _updLater = Timer(const Duration(seconds: 5), () => _checkUpdate(manual: false));
  }

  Future<void> _checkUpdate({required bool manual}) async {
    _updLooked = DateTime.now();
    final u = await checkForUpdate();
    if (!mounted) return;
    setState(() {
      _upd = u;
      _checked = manual || _checked;
    });
    // in Settings the button itself says what it found
    if (manual) {
      if (kBuild == 0) _toast('This copy can\'t check for updates');
    } else {
      _offerUpdate();
    }
  }

  int _updOffered = 0; // asks once for each new version, until Tamé is opened again
  Timer? _updTimer, _updLater;
  bool _updHidden = false; // Back tucks the card away; the download goes on
  bool _updAllow = false; // Android's own "may Tamé install" page is open
  bool get _updCard => _updProg != null && !_updHidden;

  /// One box: a new update is ready. Never over a movie, multiview, a panel or another question.
  void _offerUpdate() {
    final u = _upd;
    if (!mounted || u == null || !canInstallUpdates || _updProg != null || _updOffered == u.build) return;
    if (_away || _inMulti || _boot || (list.isEmpty && app.error == null) || _moving != null || _chromeFocused || (area != Area.guide && area != Area.full)) {
      _updLater?.cancel();
      _updLater = Timer(const Duration(seconds: 20), _offerUpdate);
      return;
    }
    _updOffered = u.build;
    _showDialog('A new update is ready', '', 'Later', 'Update now', _startUpdate);
  }

  // one button: checks first; once an update is found, the same button installs it
  Future<void> _updateButton() async {
    if (_updProg != null) return;
    if (_upd == null || !canInstallUpdates) return _checkUpdate(manual: true);
    _startUpdate();
  }

  /// The progress card is up from the press of OK until Android asks its own question.
  Future<void> _startUpdate() async {
    if (_upd == null || _updProg != null) return;
    setState(() {
      _updProg = 0;
      _updHidden = false;
      _updAllow = false;
      toast = null;
    });
    try {
      final fresh = await checkForUpdate(); // always install the newest build
      if (!mounted) return;
      if (fresh != null) _upd = fresh;
      final r = await installUpdate(_upd!, (p) {
        if (mounted) setState(() => _updProg = p);
      });
      if (!mounted || !Platform.isAndroid) return;
      _updAllow = r == 'permission'; // goes on by itself when you come back
      if (_updAllow) {
        setState(() => _updProg = null);
      } else {
        // Android can take a moment to show its own "update this app?" screen. Stay on the
        // card until it does, so it never looks finished when it isn't.
        _updLooked = DateTime.now();
        _updOpening?.cancel();
        _updSent = true;
        _updOpening = Timer(const Duration(seconds: 45), () {
          _doneOpening();
          _askInstall(); // the install screen never came up
        });
      }
    } catch (_) {
      if (!mounted) return;
      setState(() => _updProg = null);
      if (_away || _inMulti) return;
      _showDialog('The update didn\'t finish', 'Check your internet and try again.', 'Later', 'Try again', _startUpdate, stay: area == Area.settings);
    }
  }

  Timer? _updOpening;
  bool _updSent = false; // Android was asked to install, and this copy is still running

  /// Still here after asking Android to install: say so, on whatever screen you're on.
  void _askInstall() {
    if (!mounted || !_updSent || _away || _inMulti) return;
    _updSent = false;
    _showDialog('The update isn\'t installed yet', 'If your TV asks, choose Install or Update.', 'Later', 'Install now', _installAgain,
        stay: area == Area.settings);
  }

  /// Opens the install screen again for the copy already downloaded.
  Future<void> _installAgain() async {
    final dir = await TvBridge.cacheDir();
    final ok = dir != null && await TvBridge.installAsk('$dir/TamePlayer.apk');
    if (!mounted) return;
    if (!ok) return _startUpdate();
    _updSent = true;
  }

  void _doneOpening() {
    _updOpening?.cancel();
    _updOpening = null;
    if (mounted) setState(() => _updProg = null);
  }

  Future<void> _afterAllow() async {
    _updAllow = false;
    if (await TvBridge.canInstall()) {
      if (mounted) _startUpdate();
    } else if (mounted) {
      _toast('To update, allow GateCity TV to install apps');
    }
  }

  bool _away = false; // Movies, TV Shows or Apps is on top

  /// Up to four channels at once, starting with this one. Leaving puts the one you're on in full screen.
  void _openMulti(Channel ch) {
    if (app.isLocked(ch) && !_unlocked) return _askPin(() => _openMulti(ch));
    _endFlip();
    _retryTimer?.cancel();
    MultiScreen.after(player.stop());
    _stopPlay();
    final back = playing;
    final first = [ch, if (back != null && back.id != ch.id) back];
    _away = _inMulti = true;
    Navigator.of(context).push<Channel>(MaterialPageRoute(builder: (_) => MultiScreen(app: app, first: first, maxed: _unlocked))).then((c) async {
      _inMulti = false;
      if (!mounted || _remTo != null) return;
      _focus.requestFocus();
      final to = c ?? back;
      if (to == null) {
        _away = false;
        return;
      }
      // the screen is full screen from the first moment, with the channel's name on it; the guide never flashes by
      _guideTo(to);
      setState(() {
        if (playingId != to.id) _prevId = playingId;
        playingId = to.id;
        playError = null;
        hasVideo = false;
        area = Area.full;
        toast = null;
      });
      _showOsd();
      await MultiScreen.letGo;
      if (!mounted || _remTo != null) return;
      _away = false;
      _tune(to);
      _guideTo(to);
      if (area == Area.full) _showOsd();
    });
  }

  void _openApps({String from = ''}) {
    final wasPlaying = playingId != null && !paused;
    if (wasPlaying) _stopPlay();
    _away = true;
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => AppsScreen(look: _guideLook))).then((_) {
      if (!mounted || _remTo != null) return;
      _away = false;
      if (wasPlaying) _open();
      _focus.requestFocus();
      _backTo(from);
    });
  }

  /// Left open on the TV for hours: pick up new channels and playlists on the way back, quietly.
  Future<void> _freshenOnReturn() async {
    final at = app.loadedAt;
    if (at == null || DateTime.now().difference(at) < const Duration(hours: 4)) return;
    if ((area != Area.guide && area != Area.full) || _moving != null || _inMulti) return;
    final on = playing;
    if (!await app.quietRefresh() || !mounted) return;
    // the channel you're on stays, even if the provider just dropped it
    if (on != null && app.byId[on.id]?.name != on.name) {
      final moved = app.channels.where((c) => c.name == on.name);
      if (moved.isNotEmpty) {
        playingId = moved.first.id;
      } else {
        app.byId.putIfAbsent(on.id, () => on);
      }
    }
    final keep = cur?.id;
    setState(() {
      final i = allCats.indexWhere((c) => c.id == _catId);
      catIdx = i < 0 ? 0 : i;
      _catId = allCats[catIdx].id;
      list = app.listFor(allCats[catIdx]);
      final r = list.indexWhere((c) => c.id == keep);
      row = clampI(r < 0 ? row : r, 0, list.isEmpty ? 0 : list.length - 1);
      _fixTop();
    });
  }

  /// Another app came to the front: let go of the channel, or it would keep playing behind it and use
  /// one of your screens. It starts again when you're back.
  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (_updOpening != null) _doneOpening(); // Android's install screen is up (or you came back)
    if (s == AppLifecycleState.resumed) {
      if (_updAllow) {
        _afterAllow();
      } else if (_updSent) {
        _askInstall();
      } else {
        _lookOnReturn();
      }
      _freshenOnReturn();
      TvBridge.backOn().then((v) {
        if (mounted) setState(() => _backOn = v);
      });
    }
    if (s == AppLifecycleState.paused && _darkCard == null) _sleepOff(); // you left for another app
    if (s == AppLifecycleState.resumed && _darkCard != null) return _wake(); // the TV is back on
    if (!Platform.isAndroid || _away || playingId == null || paused) return;
    if (s == AppLifecycleState.paused) {
      _retryTimer?.cancel();
      _stopPlay();
    } else if (s == AppLifecycleState.resumed) {
      _open();
    }
  }

  void _openVod(bool series, {String from = ''}) {
    if (app.sample) return _toast('Not part of the sample guide');
    app.did(series ? 'TV Shows' : 'Movies');
    _away = true;
    final wasPlaying = playingId != null && !paused;
    // stop (not just pause) so the movie gets the TV box's video decoder
    if (wasPlaying) _stopPlay();
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => VodScreen(app: app, series: series, look: _guideLook))).then((_) {
      if (!mounted || _remTo != null) return; // a reminder is on its way to another channel
      _away = false;
      if (wasPlaying) _open();
      _focus.requestFocus();
      _backTo(from);
    });
  }

  void _addAccount({String from = ''}) {
    final had = app.accounts.length;
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => LoginScreen(app: app, addMode: true))).then((_) {
      if (!mounted) return;
      _focus.requestFocus();
      if (app.accounts.length == had) _backTo(from); // changed your mind: back to the menu you came from
    });
  }

  void _backTo(String from) {
    if (from == 'quick') {
      _openQuick();
    } else if (from == 'menu') {
      setState(() => area = Area.menu);
    }
  }

  // ---------------------------------------------------------------- menus

  static final bool _hasApps = Platform.isAndroid || const bool.fromEnvironment('APPS');

  List<_MenuItem> get _menuItems {
    final cats = allCats;
    return [
      for (var i = 0; i < cats.length; i++) _MenuItem('cat', tidyGroup(cats[i].name), cat: i, count: app.countFor(cats[i])),
    ];
  }

  void _cycle(String key, String def, List<String> opts, int d) {
    final i = opts.indexOf(app.opt(key, def));
    final n = opts[((i < 0 ? 0 : i) + (d < 0 ? opts.length - 1 : 1)) % opts.length];
    app.setOpt(key, n);
  }

  static String _shiftName(int h) => h == 0 ? 'Normal' : '${h.abs()} hour${h.abs() == 1 ? '' : 's'} ${h > 0 ? 'later' : 'earlier'}';

  /// Something the guide can show or not: an open or closed eye says which.
  _SetItem _eyeRow(String label, String key, String help) {
    final on = app.opt(key, 'on') == 'on';
    return _SetItem(label, '', (d) => app.setOpt(key, on ? 'off' : 'on'), eye: on, help: help, ok: on ? 'Hide' : 'Show');
  }

  _SetItem _choice(String label, String key, String def, Map<String, String> opts, {String help = '', bool engine = false, bool reopen = false}) {
    void apply() {
      if (engine) _applyPlayerProps();
      if (reopen && playingId != null) {
        // the channel starts again so the change works right away
        _retries = 0;
        _triedAlt = false;
        _applyPlayerProps().then((_) {
          if (mounted && playingId != null) _open();
        });
      }
    }

    final v = opts[app.opt(key, def)] ?? opts.values.first;
    return _SetItem(label, v, (d) {
      _cycle(key, def, opts.keys.toList(), d);
      apply();
    },
        help: help,
        ok: 'Change',
        // two choices just switch; more than two open a list
        open: opts.length < 3
            ? null
            : () => _openPick(label, opts, () => app.opt(key, def), (k) {
                  app.setOpt(key, k);
                  apply();
                }));
  }

  final List<(String, int)> _pages = []; // the pages behind this one, and the row you were on
  void _openPage(String page, {int idx = 1}) {
    setState(() {
      _pages.add((setPage, setIdx));
      setPage = page;
      setIdx = idx;
    });
    _scrollSettings();
  }

  // ---- many channels at once: pick a group, then check channels one by one or all together
  bool _manyHide = false; // false = favorites
  String _manyGroup = '';

  void _openMany(bool hide, {String? group}) {
    _manyHide = hide;
    if (group != null) _manyGroup = group;
    _openPage(group == null ? 'mgroups' : 'mch', idx: 0);
  }

  String get _manyTitle {
    if (setPage == 'mgroups') return _manyHide ? 'Hide channels' : 'Favorites';
    for (final c in app.cats) {
      if (c.id == _manyGroup) return tidyGroup(c.name);
    }
    return '';
  }

  List<int> _hiddenList = const []; // what was hidden when you opened the list, so rows don't jump away

  void _openHidden() {
    _hiddenList = [...app.hiddenCh];
    _openPage('hiddench');
  }

  // ---- a channel you just hid holds its row, with Undo, until you move
  Channel? _justHidden;

  void _hideNow(Channel ch) {
    app.toggleHiddenCh(ch.id);
    _justHidden = ch;
    _closeSettings();
  }

  /// Returns true when the button was used up by the Undo row.
  bool _undoRow(String a) {
    final h = _justHidden;
    if (h == null) return false;
    final at = list.indexWhere((c) => c.id == h.id);
    _justHidden = null;
    if (at < 0) return false;
    final on = at == row;
    if (on && a == 'ok') {
      setState(() => app.toggleHiddenCh(h.id));
      return true;
    }
    setState(() {
      list = [...list]..removeAt(at);
      if (row > at || (on && a == 'up')) row--;
      row = clampI(row, 0, list.isEmpty ? 0 : list.length - 1);
      _fixTop();
    });
    return on && (a == 'up' || a == 'down' || a == 'back');
  }

  // ---- your own order: OK gives a channel the next number, OK again takes it away
  List<Channel> _orderList = const [];

  static const _noFavs = 'No favorites yet. Press Left to a channel, then OK to add it';

  void _openOrder() {
    _orderList = app.listFor(const ChannelGroup('__fav', 'Favorites'));
    _openPage('favorder', idx: 0);
  }

  List<_SetItem> _orderItems() => [
        _SetItem('Start over', app.favOrder.isEmpty ? '' : '${app.favOrder.length} numbered', (d) {
          if (app.favOrder.isEmpty) return;
          _showDialog('Start your order over?', 'Your favorites stay. Only the numbers are taken off.', 'Keep it', 'Start over', () {
            _setFavOrder([]);
          }, stay: true);
        }, button: true, ok: 'Start over', help: 'Press OK on your favorites in the order you want them: 1, 2, 3. The rest follow after.'),
        for (final c in _orderList)
          if (app.favs.contains(c.id))
            _SetItem(app.nameOf(c), '', (d) {
              final l = [...app.favOrder];
              l.remove(c.id) ? null : l.add(c.id);
              _setFavOrder(l);
            },
                button: true,
                ch: c,
                number: app.favOrder.indexOf(c.id) + 1,
                ok: app.favOrder.contains(c.id) ? 'Take its number off' : 'Make it number ${app.favOrder.length + 1}',
                help: 'Press OK on your favorites in the order you want them: 1, 2, 3. The rest follow after.'),
      ];

  _SetItem _clearFavsItem() => _SetItem('Clear favorites', '${app.favs.length} saved', (d) {
        final n = app.favs.length;
        if (n == 0) return _toast('No favorites to clear');
        _showDialog('Clear all your favorites?', n == 1 ? '1 channel comes out of Favorites.' : 'All $n channels come out of Favorites.', 'Keep them', 'Clear', () {
          app.clearFavs();
          _toast('Favorites cleared');
        }, stay: true);
      }, button: true, ok: 'Clear', help: 'Takes every channel out of Favorites. It asks first.');

  /// "(Xmas) Christmas Songs" → "Christmas Songs" when the whole group starts the same way.
  String _groupTag(List<Channel> chs) {
    final m = <String, int>{};
    for (final c in chs) {
      final t = RegExp(r'^\([^)]{1,16}\)\s*').stringMatch(app.nameOf(c));
      if (t != null) m[t] = (m[t] ?? 0) + 1;
    }
    for (final e in m.entries) {
      if (e.value > 1 && e.value >= chs.length * .6) return e.key;
    }
    return '';
  }

  List<_SetItem> _manyItems() {
    final on = _manyHide ? app.hiddenCh : app.favs;
    if (setPage == 'mgroups') {
      final total = <String, int>{}, picked = <String, int>{};
      for (final c in app.channels) {
        total[c.catId] = (total[c.catId] ?? 0) + 1;
        if (on.contains(c.id)) picked[c.catId] = (picked[c.catId] ?? 0) + 1;
      }
      return [
        if (_manyHide) _SetItem('Hidden channels', '${on.length}  ›', (d) => _openHidden(), button: true),
        for (final c in app.visibleCats)
          _SetItem(tidyGroup(c.name), '${picked[c.id] ?? 0} of ${total[c.id] ?? 0}  ›', (d) => _openMany(_manyHide, group: c.id), button: true),
        if (!_manyHide && app.favs.isNotEmpty) _clearFavsItem(),
      ];
    }
    final chs = [for (final c in app.channels) if (c.catId == _manyGroup) c];
    final tag = _groupTag(chs);
    String short(Channel c) {
      final n = app.nameOf(c);
      return tag.isNotEmpty && n.length > tag.length && n.startsWith(tag) ? n.substring(tag.length) : n;
    }

    return [
      _SetItem(_manyHide ? 'Hide all' : 'Select all', chs.length == 1 ? '1 channel' : '${chs.length} channels', (d) => app.setMany(chs, true, hide: _manyHide), button: true, ok: _manyHide ? 'Hide' : 'Add'),
      _SetItem(_manyHide ? 'Show all' : 'Clear all', '', (d) {
        final n = chs.where((c) => on.contains(c.id)).length;
        if (n == 0) return;
        if (_manyHide) return app.setMany(chs, false, hide: true);
        _showDialog('Clear these favorites?', n == 1 ? '1 channel in this playlist comes out of Favorites.' : '$n channels in this playlist come out of Favorites.',
            'Keep them', 'Clear', () => app.setMany(chs, false, hide: false), stay: true);
      }, button: true, ok: _manyHide ? 'Show' : 'Clear'),
      for (final c in chs)
        _SetItem(short(c), '',
            (d) => _manyHide ? app.toggleHiddenCh(c.id) : app.toggleFav(c.id),
            button: true, ch: c, eye: _manyHide ? !on.contains(c.id) : null, check: _manyHide ? null : on.contains(c.id), ok: _manyHide ? (on.contains(c.id) ? 'Show' : 'Hide') : (on.contains(c.id) ? 'Remove' : 'Add')),
    ];
  }

  // a list of choices for one setting: OK picks the one you're on and stays here; BACK returns to the settings
  static const _fitOptions = {'fit': 'Fit', 'fill': 'Fill', 'movie': 'Zoom', 'stretch': 'Stretch'};
  String? _fitPreview;
  String get _activeFit => _fitPreview ?? app.opt('fsfit', 'fit');

  void _openPictureFit() {
    _fitPreview = app.opt('fsfit', 'fit');
    _openPage('pictureFit', idx: 0);
    setState(() => osd = false);
  }

  void _pictureAct(String a) {
    final choices = _fitOptions.keys.toList();
    if (a == 'left' || a == 'right') {
      setState(() {
        final i = choices.indexOf(_activeFit);
        _fitPreview = choices[clampI(i + (a == 'left' ? -1 : 1), 0, choices.length - 1)];
      });
    } else if (a == 'ok' || a == 'back' || a == 'menu') {
      if (a == 'ok') app.setOpt('fsfit', _activeFit);
      setState(() {
        _fitPreview = null;
        final (page, i) = _pages.removeLast();
        setPage = page;
        setIdx = i;
      });
    }
  }

  Widget _picturePanel() => Positioned(
    left: 34, right: 34, bottom: 24,
    child: Center(child: Container(
      key: const ValueKey('picture-fit-panel'),
      width: 740,
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 14),
      decoration: BoxDecoration(color: const Color(0xE91A1C20), borderRadius: BorderRadius.circular(18),
        boxShadow: const [BoxShadow(color: Color(0x55000000), blurRadius: 22, offset: Offset(0, 6))]),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Row(children: [
          Text('Picture fit', style: ts(23, w: FontWeight.w700, c: Colors.white)),
          const Spacer(),
          Text('Preview changes as you move', style: ts(16, c: TameText.secondary)),
        ]),
        const SizedBox(height: 12),
        Row(children: [
          for (final e in _fitOptions.entries) Expanded(child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: GuideNavButton(label: e.value, focused: e.key == _activeFit,
              outlined: true, height: 46, fontSize: 19,
              onTap: () => setState(() => _fitPreview = e.key)),
          )),
        ]),
        const SizedBox(height: 14),
        const HintRow([ClearHint('←→', 'Preview'), ClearHint('OK', 'Apply'), ClearHint('Back', 'Cancel')], gap: 24),
      ]),
    )),
  );

  String _pickTitle = '', _pickFrom = 'main';
  int _pickBackIdx = 1;
  Map<String, String> _pickOpts = const {};
  String Function() _pickCur = () => '';
  void Function(String) _pickSet = (_) {};

  /// While you pick a picture shape, the preview slides out from under the settings so you can see it change.
  bool get _picking => area == Area.settings && setPage == 'pick' && _pickTitle.endsWith(' picture') && !_isFull;
  bool get _pickingFull => _picking && _pickTitle.startsWith('Full');
  double get _pvShift => _picking ? _setPanelW * _panelK + 24 - _previewRight : 0;

  void _openPick(String title, Map<String, String> opts, String Function() cur, void Function(String) set) {
    setState(() {
      _pickTitle = title;
      _pickOpts = opts;
      _pickCur = cur;
      _pickSet = set;
      _pickFrom = setPage;
      _pickBackIdx = setIdx;
      setPage = 'pick';
      final i = opts.keys.toList().indexOf(cur());
      setIdx = i < 0 ? 0 : i;
    });
    _scrollSettings();
  }

  String _trackName(dynamic t, int n) {
    final title = (t.title as String?)?.trim();
    final lang = (t.language as String?)?.trim();
    if (title != null && title.isNotEmpty) return lang != null && lang.isNotEmpty ? '$title ($lang)' : title;
    const words = {'en': 'English', 'eng': 'English', 'es': 'Spanish', 'spa': 'Spanish', 'fr': 'French', 'fre': 'French', 'fra': 'French', 'pt': 'Portuguese', 'por': 'Portuguese', 'ko': 'Korean', 'kor': 'Korean'};
    if (lang != null && lang.isNotEmpty) return words[lang.toLowerCase()] ?? lang.toUpperCase();
    return 'Track $n';
  }

  List<_SetItem> _pageItems() {
    final ch = _optCh;
    switch (setPage) {
      case 'quick':
        return [
          _SetItem('Settings', '›', (d) => _openPage('main'), button: true),
          _SetItem('Search', '', (d) {
            _closeSettings();
            _openInput('search', from: 'quick');
          }, button: true),
          _SetItem('Remote guide', '›', (d) => _openPage('remote', idx: 0), button: true),
          _SetItem('Add a subscription', '›', (d) {
            _closeSettings();
            _addAccount(from: 'quick');
          }, button: true),
        ];
      case 'crash':
      case 'remote':
        return [_SetItem('Close', '', null, button: true)];
      case 'mgroups':
      case 'mch':
        return _manyItems();
      case 'favorder':
        return _orderItems();
      case 'pick':
        return [
          for (final e in _pickOpts.entries)
            _SetItem(e.value, e.key == _pickCur() ? '✓' : '', (d) => _pickSet(e.key), button: true),
          if (_picking) _SetItem.note(app.sample
              ? 'The sample guide has no video, so you won\'t see a difference here.'
              : 'You\'ll see a difference only when a show has black bars.'),
        ];
      case 'show':
        {
          if (ch == null) return [_SetItem.header('Channel')];
          final now = DateTime.now();
          final p = _optProg ?? app.progAt(ch, now);
          final live = app.progAt(ch, now);
          final future = !p.placeholder && p.start.isAfter(now);
          final fav = app.favs.contains(ch.id);
          return [
            if (future)
              _SetItem(app.hasReminder(ch, p) ? 'Cancel reminder' : 'Remind me', app.hasReminder(ch, p) ? 'Set' : 'Starts in ${dur(p.start.difference(now))}', (d) => _remindMe(ch, p), button: true, ok: 'Select'),
            if (future)
              _SetItem('Watch now', live.placeholder ? '' : live.title, (d) {
                _closeSettings();
                _tune(ch);
              }, button: true),
            _SetItem(fav ? 'Remove favorite' : 'Add favorite', '', (d) => _toggleFav(ch, quiet: true), button: true, fav: fav, ok: 'Select'),
            if (!p.placeholder)
              _SetItem('Other airings', '›', (d) {
                final title = splitTag(p.title).$1;
                _closeSettings();
                _openInput('search', initial: title, resultsOnly: true);
                _onInputChanged(title);
              }, button: true),
            _SetItem('Multiview', '›', (d) {
              _closeSettings();
              _openMulti(ch);
            }, button: true),
            _SetItem('More', '›', (d) => _openPage('channel'), button: true),
          ];
        }
      case 'channel':
        if (ch == null) return [_SetItem.header('Channel')];
        final fav = app.favs.contains(ch.id);
        final pin = app.opt('pin', '').isNotEmpty;
        final locked = app.lockedGroups.contains(ch.catId);
        return [
          _SetItem.header('This channel'),
          if (fav)
            _SetItem('Move', '', (d) => _openPage('reorder', idx: 2), button: true, icon: Icons.swap_vert_rounded),
          _SetItem('Rename', '', (d) {
            setState(() => area = Area.guide);
            _openInput('rename', initial: app.nameOf(ch));
          }, button: true, icon: Icons.edit_outlined),
          _SetItem('Hide', '', (d) => _hideNow(ch), button: true, icon: Icons.visibility_off_outlined),
          // a lock needs a PIN, which is set up in Settings
          if (pin)
            _SetItem(locked ? 'Unlock' : 'Lock', '', (d) {
              void doIt() => app.toggleLock(ch.catId);
              if (_unlocked) {
                doIt();
              } else {
                _askPin(doIt);
              }
            }, button: true, icon: locked ? Icons.lock_open_rounded : Icons.lock_outline_rounded),
          _SetItem.header('Several channels'),
          _SetItem('Favorites', '', (d) => _openMany(false, group: ch.catId), button: true, icon: Icons.bookmark_border_rounded),
          _SetItem('Hide several', '', (d) => _openMany(true, group: ch.catId), button: true, icon: Icons.library_add_check_outlined),
          _SetItem('Hidden list', '', (d) => _openHidden(), button: true, icon: Icons.inventory_2_outlined),
        ];
      case 'reorder':
        if (ch == null) return [_SetItem.header('Channel')];
        final ids = app.listFor(const ChannelGroup('__fav', 'Favorites')).map((c) => c.id).toList();
        final at = ids.indexOf(ch.id);
        return [
          _SetItem.header(app.nameOf(ch)),
          _SetItem.note(at < 0 ? 'Add to Favorites first' : 'Position ${at + 1} of ${ids.length} in Favorites'),
          if (at > 0)
            _SetItem('Move up', '', (d) => _reorderFavorite(ch, -1), button: true),
          if (at >= 0 && at < ids.length - 1)
            _SetItem('Move down', '', (d) => _reorderFavorite(ch, 1), button: true),
          if (at > 0)
            _SetItem('Move to top', '', (d) => _reorderFavorite(ch, -ids.length), button: true),
          _SetItem('Done', '', (d) => _closeSettings(), button: true),
        ];
      case 'player':
        {
          final tracks = widget.previewForTesting == null ? player.state.tracks : null;
          final subs = tracks?.subtitle.where((t) => t.id != 'auto' && t.id != 'no').toList() ?? <SubtitleTrack>[];
          final curS = widget.previewForTesting == null ? player.state.track.subtitle : null;
          final si = subs.indexWhere((t) => t.id == curS?.id);
          return [
            _SetItem.header(ch == null ? 'Player' : 'Now playing · ${app.nameOf(ch)}'),
            _SetItem('Quick Guide', '›', (d) {
              _closeSettings();
              _openQuickGuide();
            }, button: true, ok: 'Open'),
            _SetItem('Sleep timer', _sleepText, (d) => _sleepPick(d), ok: 'Change',
              help: Platform.isAndroid && _backOn ? 'Stops playback and turns off your TV when time is up.' : 'Stops playback and goes dark when time is up.'),
            _SetItem('Captions', subs.isEmpty ? 'Unavailable' : si < 0 ? 'Off' : _trackName(subs[si], si + 1), (d) {
              if (subs.isEmpty) return _toast('No captions on this channel');
              final n = si + (d < 0 ? -1 : 1);
              player.setSubtitleTrack(n < 0 || n >= subs.length ? SubtitleTrack.no() : subs[n]);
              setState(() {});
            }, ok: 'Change'),
            _SetItem('Picture fit', _fitOptions[app.opt('fsfit', 'fit')] ?? 'Fit', (d) => _openPictureFit(),
              button: true, ok: 'Open'),
            if (ch != null)
              _SetItem('Channel options', '›', (d) => _openPage('show', idx: 0), button: true, ok: 'Open'),
            _SetItem('Audio settings', '›', (d) => _openPage('audio'), button: true, ok: 'Open'),
            _SetItem('Reconnect this channel', '', (d) {
              _closeSettings();
              _retries = 0;
              _open();
            }, button: true, ok: 'Retry'),
          ];
        }
      case 'audio':
        {
          final tracks = widget.previewForTesting == null ? player.state.tracks : null;
          final audio = tracks?.audio.where((t) => t.id != 'auto' && t.id != 'no').toList() ?? <AudioTrack>[];
          final curA = widget.previewForTesting == null ? player.state.track.audio : null;
          final ai = audio.indexWhere((t) => t.id == curA?.id);
          return [
            _SetItem.header('Current stream'),
            _SetItem('Audio track', audio.isEmpty ? 'No tracks listed' : audio.length == 1 ? _trackName(audio.first, 1) : ai < 0 ? 'Automatic' : _trackName(audio[ai], ai + 1),
              audio.length <= 1 ? null : (d) {
                final n = ((ai < 0 ? 0 : ai) + (d < 0 ? audio.length - 1 : 1)) % audio.length;
                player.setAudioTrack(audio[n]);
                setState(() {});
              }, help: audio.length <= 1 ? 'No alternative audio track is available on this stream.' : 'Choose an audio track offered by this stream.', ok: 'Change'),
            if (ch != null)
              _SetItem('Audio sync', _voiceText(ch.id), (d) {
                var n = _voiceStep(ch.id) + (d < 0 ? -1 : 1);
                if (n > 10) n = -10;
                if (n < -10) n = 10;
                app.setOpt('voice_${ch.id}', n == 0 ? '' : '$n');
                _matchVoice();
                setState(() {});
              }, ok: 'Change', help: 'Adjust sound timing when voices do not match the picture. Saved for this channel.'),
          ];
        }
      case 'reminders':
        return [
          _SetItem.header(app.reminders.isEmpty ? 'No reminders set' : 'OK to cancel a reminder'),
          for (var i = 0; i < app.reminders.length; i++)
            _SetItem(
              '${app.reminders[i]['title']}',
              () {
                final t = DateTime.fromMillisecondsSinceEpoch(app.reminders[i]['start'] as int);
                final c = app.byId[app.reminders[i]['ch']];
                return '${_dayName(t)} ${fmt(t)}${c == null ? '' : ' · ${app.nameOf(c)}'}';
              }(),
              (d) {
                app.removeReminderAt(i);
                _toast('Reminder cancelled');
              },
              button: true,
            ),
        ];
      case 'hiddench':
        {
          final hidden = [for (final id in _hiddenList) if (app.byId[id] != null) app.byId[id]!];
          return [
            _SetItem.header(hidden.isEmpty ? 'No hidden channels' : 'Open the eye to bring one back'),
            for (final c in hidden)
              _SetItem(app.nameOf(c), '', (d) => app.toggleHiddenCh(c.id),
                  button: true, ch: c, eye: !app.hiddenCh.contains(c.id), ok: app.hiddenCh.contains(c.id) ? 'Show' : 'Hide'),
          ];
        }
      case 'locks':
        return [
          _SetItem.header('Locked playlists need the PIN to watch'),
          for (final c in app.cats)
            _SetItem(tidyGroup(c.name), app.lockedGroups.contains(c.id) ? 'Locked' : 'Open', (d) => app.toggleLock(c.id), button: true),
        ];
    }
    return [];
  }

  static const _sections = ['Appearance', 'Channels', 'Playback', 'My TV Service', 'Help'];
  static const _warmths = {'cooler': 'Cooler', 'standard': 'Standard', 'warmer': 'Warmer'};
  int _setSec = 0;
  bool _secFocus = true; // on the list of sections, not yet inside one

  // the smaller pages inside My TV Service: '' = the first one
  String _sub = '';
  int _subBack = 0;
  static const _subNames = {'login': 'Login and subscriptions', 'lock': 'Parental lock', 'backup': 'Backup'};

  _SetItem _subItem(String id, String value, String help) => _SetItem(_subNames[id]!, value, (d) {
        setState(() {
          _subBack = setIdx;
          _sub = id;
          setIdx = 0;
        });
        _scrollSettings();
      }, button: true, help: help);

  void _closeSub() {
    setState(() {
      _sub = '';
      setIdx = _subBack;
    });
    _scrollSettings();
  }

  void _pickSection(int i) {
    _setSec = i;
    _sub = '';
    final first = _settings.indexWhere((x) => !x.header);
    setIdx = first < 0 ? 0 : first;
  }

  /// Settings is a side panel: the five sections, and each one opens its own page in the same place.
  Widget _settingsScreen(List<_SetItem> items, int idx) {
    Widget row({required bool on, required Widget Function(Color ink, Color quiet) child, required VoidCallback onTap, Key? key, double? height}) =>
        GestureDetector(
          key: key,
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: Container(
            constraints: BoxConstraints(minHeight: height ?? (items.length <= 6 ? 60 : 46)),
            margin: EdgeInsets.symmetric(vertical: items.length <= 6 ? 5 : 2),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 7),
            alignment: Alignment.centerLeft,
            decoration: BoxDecoration(color: on ? Colors.white : null, borderRadius: BorderRadius.circular(10)),
            child: child(on ? const Color(0xFF1B2430) : Colors.white, on ? const Color(0xFF4A5566) : const Color(0xFFC9CDD3)),
          ),
        );
    Widget line(int i) {
      final it = items[i];
      if (it.header) {
        return Padding(padding: const EdgeInsets.fromLTRB(16, 22, 16, 8),
            child: Text(it.label, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(24, w: FontWeight.w700, c: Colors.white)));
      }
      final on = !_secFocus && i == idx;
      void tap() {
        setState(() {
          _secFocus = false;
          setIdx = i;
        });
        _act('ok');
      }
      if (it.label == 'Color warmth') {
        return Padding(padding: const EdgeInsets.symmetric(vertical: 10), child: row(
          key: i == idx ? _setFocusKey : null, on: false, onTap: tap,
          child: (ink, quiet) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(it.label, style: ts(19, c: _softInk)),
            const SizedBox(height: 14),
            Row(children: [
            for (final e in _warmths.entries) Expanded(child: Container(
              height: 36, alignment: Alignment.center, margin: const EdgeInsets.only(right: 8),
              decoration: BoxDecoration(
                color: it.value == e.key ? Colors.white : const Color(0x1FFFFFFF),
                borderRadius: BorderRadius.circular(9),
                border: Border.all(color: on && it.value == e.key ? _gold : Colors.transparent, width: 3)),
              child: Text(e.value, style: ts(15, w: FontWeight.w600, c: it.value == e.key ? const Color(0xFF1B2430) : Colors.white)),
            )),
            ]),
          ]),
        ));
      }
      final value = it.value.replaceAll('›', '').trim();
      return row(
        key: i == idx ? _setFocusKey : null, on: on, onTap: tap,
        child: (ink, quiet) => Row(children: [
          Expanded(child: Text(it.label, maxLines: 2, overflow: TextOverflow.ellipsis, style: ts(19, c: on ? ink : _softInk))),
          if (value.isNotEmpty) ...[
            const SizedBox(width: 14),
            ConstrainedBox(constraints: const BoxConstraints(maxWidth: 195),
                child: Text(value, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(17, c: quiet))),
          ],
          if (it.eye case final open?)
            Icon(open ? Icons.visibility_outlined : Icons.visibility_off_outlined, size: 24,
                semanticLabel: open ? '${it.label} showing' : '${it.label} hidden', color: open ? ink : quiet)
          else if (it.change != null) ...[const SizedBox(width: 8), Text('›', style: ts(20, c: quiet))],
        ]),
      );
    }

    final help = _secFocus || items.isEmpty ? '' : items[idx].help;
    return Positioned.fill(
      child: Stack(children: [
        Positioned.fill(child: GestureDetector(onTap: _closeSettings, child: const ColoredBox(color: Color(0x71000000)))),
        Positioned(
          right: 0,
          top: 0,
          bottom: 0,
          width: sw * .35 / _panelK,
          child: _softSide(DecoratedBox(
            decoration: BoxDecoration(gradient: _sideGrad),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 26, 14, 16),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Padding(padding: const EdgeInsets.only(left: 16, bottom: 18),
                    child: Text(_secFocus ? 'Settings' : _subNames[_sub] ?? _sections[_setSec], maxLines: 2, style: ts(30, w: FontWeight.w700, c: Colors.white))),
                Expanded(child: _secFocus
                    ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                        for (var i = 0; i < _sections.length; i++) Padding(
                          padding: const EdgeInsets.only(bottom: 6),
                          child: row(
                            height: 60,
                            on: i == _setSec,
                            onTap: () => setState(() {
                              _pickSection(i);
                              _secFocus = false;
                            }),
                            child: (ink, quiet) => Row(children: [
                              Expanded(child: Text(_sections[i], style: ts(20, w: FontWeight.w600, c: ink))),
                              Text('›', style: ts(22, c: quiet)),
                            ]),
                          ),
                        ),
                      ])
                    : _softEnds(.1, .9, child: SingleChildScrollView(
                        key: ValueKey('settings-section-$_setSec$_sub'),
                        padding: const EdgeInsets.only(top: 10),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                          for (var i = 0; i < items.length; i++) if (!items[i].note) line(i),
                          const SizedBox(height: 30),
                        ]),
                      ))),
                if (help.isNotEmpty) Padding(padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
                    child: Text(help, maxLines: 3, overflow: TextOverflow.ellipsis, style: ts(15, c: const Color(0xFFC9CDD3), h: 1.3))),
                Padding(padding: const EdgeInsets.only(left: 16), child: Row(children: [
                  const ClearHint('OK', 'Select'),
                  const SizedBox(width: 26),
                  ClearHint('Back', _sub.isNotEmpty && !_secFocus ? _sections[_setSec] : !_secFocus ? 'Settings' : _setFrom == 'menu' ? 'Menu' : 'Close'),
                ])),
              ]),
            ),
          )),
        ),
      ]),
    );
  }

  List<_SetItem> get _settings {
    if (setPage != 'main' && setPage != 'groups') return _pageItems();
    if (setPage == 'groups') {
      const h = 'Hidden playlists leave the side menu and All Channels. Your favorites always stay.';
      return [
        _SetItem('Show all', '', (d) => app.setAllGroups(true), button: true, ok: 'Show', help: h),
        _SetItem('Hide all', '', (d) => app.setAllGroups(false), button: true, ok: 'Hide', help: h),
        for (final c in app.cats)
          _SetItem(tidyGroup(c.name), '', (d) => app.toggleHidden(c.id),
              eye: !app.hiddenGroups.contains(c.id), ok: app.hiddenGroups.contains(c.id) ? 'Show' : 'Hide', help: h),
      ];
    }
    final sh = app.shiftHours;
    final info = app.info;
    final exp = info?.expires;
    final hasPin = app.opt('pin', '').isNotEmpty;
    switch (_setSec) {
      case 0:
        return [
      _choice('Text size', 'guidesize', _defSize, const {'small': 'Small', 'medium': 'Medium', 'large': 'Large', 'xl': 'Extra large'},
          help: 'How big the words are on the guide and in the menus.'),
      _choice('Color theme', 'guideLook', 'espresso', {
        for (final entry in TameLook.byId.entries) entry.key: entry.value.name,
      }, help: 'The colors of the guide and the menus.'),
        _SetItem('Color warmth', app.opt('warmth', 'standard'), (d) {
          final at = _warmths.keys.toList().indexOf(app.opt('warmth', 'standard'));
          app.setOpt('warmth', _warmths.keys.elementAt(d < 0 ? math.max(0, at - 1) : (at + 1) % _warmths.length));
        }, ok: 'Change', help: 'Makes the app\'s own colors warmer or cooler on this device. Your shows are not changed.'),
        _SetItem('Opening sound', app.opt('introsound', 'warm') == 'off' ? 'Off' : 'Warm swell', (d) {
          app.setOpt('introsound', app.opt('introsound', 'warm') == 'off' ? 'warm' : 'off');
          _introSample(app.opt('introsound', 'warm'));
        },
            ok: 'Change',
            help: 'The sound you hear when GateCity TV opens.',
            open: () => _openPick('Opening sound', const {'warm': 'Warm swell', 'off': 'Off'},
                    () => app.opt('introsound', 'warm') == 'off' ? 'off' : 'warm', (k) {
                  app.setOpt('introsound', k);
                  _introSample(k);
                })),
        ];
      case 1:
        return [
      _SetItem('Choose favorites', '${app.favs.length} saved  ›', (d) => _openMany(false), button: true, help: 'Pick the channels you watch the most.'),
      _SetItem('Reorder favorites', app.favs.isEmpty ? 'No favorites yet' : '›', (d) => app.favs.isEmpty ? _toast(_noFavs) : _openOrder(), button: true, help: 'Put your favorites in the order you want: 1, 2, 3.'),
      _SetItem('Show or hide playlists', app.hiddenGroups.isEmpty ? '›' : '${app.hiddenGroups.length} hidden  ›', (d) => _openPage('groups', idx: 0),
          button: true, help: 'Take playlists you never watch out of the side menu. You can also hold OK on one in the side menu.'),
      _SetItem('Hide channels', app.hiddenCh.isEmpty ? '›' : '${app.hiddenCh.length} hidden  ›', (d) => _openMany(true), button: true, help: 'Take channels you never watch out of the guide.'),
        _SetItem.header('Guide'),
        _choice('Channel order', 'sort', 'provider', const {'provider': 'By number', 'az': 'A to Z'},
            help: 'How channels are lined up. Your own order in Favorites stays.'),
        _choice('Days in the guide', 'days', '2', const {'1': '1 day', '2': '2 days', '3': '3 days', '5': '5 days', '7': '7 days'},
            help: 'How far ahead the guide goes. More days take longer to load.'),
        _SetItem('Guide times', _shiftName(sh), (d) => app.setOpt('shift', '${clampI(sh + (d < 0 ? -1 : 1), -12, 12)}'),
            ok: 'Change',
            help: 'Only if shows are listed at the wrong time. Normal is right for most people.',
            open: () => _openPick('Guide times', {
                  '0': 'Normal',
                  for (var i = 1; i <= 6; i++) '$i': _shiftName(i),
                  for (var i = 1; i <= 6; i++) '-$i': _shiftName(-i),
                  if (sh.abs() > 6) '$sh': _shiftName(sh),
                }, () => '${app.shiftHours}', (k) => app.setOpt('shift', k))),
        _eyeRow('Channel numbers', 'nums', 'The numbers beside the channel names.'),
        _eyeRow('Channel logos', 'logos', 'The pictures beside the channel names.'),
        _eyeRow('Program times', 'celltimes', 'The start and end time under each show.'),
        _SetItem('Clock', app.use24 ? '24-hour' : '12-hour', (d) => app.setUse24(!app.use24), ok: 'Change', help: '12-hour says 8:00 PM. 24-hour says 20:00.'),
        _SetItem.header('Recent and favorites'),
        _SetItem('Clear recent', app.recent.length == 1 ? '1 channel' : '${app.recent.length} channels', (d) {
          app.clearRecent();
          _toast('Recent channels cleared');
        }, button: true, ok: 'Clear', help: 'Empties the Recent row and the Recently watched playlist.'),
        _clearFavsItem(),
        ];
      case 2:
        return [
        _choice('Full-screen picture', 'fsfit', 'fit', const {'fit': 'Fit', 'fill': 'Fill', 'movie': 'Zoom', 'stretch': 'Stretch'},
            help: 'Fit shows everything. Fill and Zoom take away black bars. Stretch pulls the picture to the edges.'),
        _SetItem.header('Sound and captions'),
        _choice('Audio language', 'alang', 'eng,en',
            const {'eng,en': 'English', 'spa,es': 'Spanish', 'fre,fra,fr': 'French', 'por,pt': 'Portuguese', 'kor,ko': 'Korean', 'chi,zho,zh': 'Chinese'},
            engine: true, help: 'The language you hear when a channel or movie has more than one.'),
        _choice('Default captions', 'subs', 'no', const {'no': 'Off', 'auto': 'On'},
            engine: true, help: 'Shows the words on the screen when a channel or movie has them.'),
        _choice('Caption size', 'capsize', 'l', const {'m': 'Medium', 'l': 'Large', 'xl': 'Extra large'},
            engine: true, help: 'How big the words are.'),
        _SetItem.header('Troubleshooting'),
        _choice('Stream type', 'fmt', 'auto', const {'auto': 'Auto', 'ts': 'MPEG-TS', 'hls': 'HLS'},
            reopen: true, help: 'Try MPEG-TS or HLS if channels won\'t start. Auto is best for most people.'),
        ];
      case 3:
        if (_sub == 'login') {
          return [
      if (app.acc != null)
        _SetItem('Change login', '›', (d) {
          // Settings stays open underneath, so Back comes back here and not to the guide.
          Navigator.of(context)
              .push(MaterialPageRoute(builder: (_) => LoginScreen(app: app, editIndex: app.active)))
              .then((_) => _focus.requestFocus());
        }, button: true, ok: 'Change', help: 'Use this if your provider sends you a new address or password. Your favorites and settings stay.'),
      _SetItem('Add a subscription', '', (d) {
        _closeSettings();
        _addAccount();
      }, button: true, ok: 'Add', help: 'Add another TV service.'),
      _SetItem('Sign out of ${app.acc?.name ?? ''}', '', (d) {
        _showDialog('Sign out of ${app.acc?.name ?? ''}?', 'You\'ll need your login to come back.', 'Stay', 'Sign out', () {
          _closeSettings();
          _stopPlay();
          app.removeActive();
        }, stay: true);
      }, button: true, ok: 'Sign out', help: 'Takes this subscription off this device. It asks first.'),
          ];
        }
        if (_sub == 'lock') {
          return [
      _SetItem(hasPin ? 'Change the PIN' : 'Set a 4-digit PIN', '', (d) {
        void go() {
          setState(() => area = Area.guide);
          _openInput('setpin');
        }

        if (!hasPin || _unlocked) {
          go();
        } else {
          _askPin(go);
        }
      }, button: true, ok: hasPin ? 'Change' : 'Set', help: 'Locked playlists ask for this number before they play.'),
      if (hasPin)
        _SetItem('Locked playlists', '${app.lockedGroups.length} locked  ›', (d) {
          void go() => setState(() {
                area = Area.settings;
                _pages.add(('main', setIdx));
                setPage = 'locks';
                setIdx = 1;
              });
          if (_unlocked) {
            go();
          } else {
            _askPin(go);
          }
        }, button: true, help: 'Choose which playlists need the PIN.'),
      if (hasPin)
        _SetItem('Remove the PIN', '', (d) {
          void go() {
            app.setOpt('pin', '');
            _toast('PIN removed');
          }

          if (_unlocked) {
            go();
          } else {
            _askPin(go);
          }
        }, button: true, ok: 'Remove', help: 'Nothing is locked after this.'),
          ];
        }
        if (_sub == 'backup') {
          return [
      _SetItem('Save a backup', app.opt('backupat', ''), (d) => _saveBackup(),
          button: true, ok: 'Save', help: 'Saves your favorites and their order, hidden and renamed channels, reminders, My List and settings. Never your login.'),
      _SetItem('Restore a backup', '', (d) => _restoreBackup(), button: true, ok: 'Restore', help: 'Puts everything back the way it was in your last backup. It asks first.'),
          ];
        }
        return [
      for (var i = 0; i < app.accounts.length; i++)
        _SetItem(
          app.accounts[i].name,
          i == app.active
              ? (info != null && info.maxConnections > 0 ? '${info.maxConnections} screens' : 'In use')
              : 'Switch to this',
          i == app.active
              ? null
              : (d) {
                  _closeSettings();
                  app.openAccount(i);
                },
          button: true,
          ok: 'Switch',
          help: i == app.active
              ? 'The one you\'re using now.${info != null && info.maxConnections > 0 ? ' Up to ${info.maxConnections} screens can watch at once.' : ''}'
              : 'Use this subscription instead.',
        ),
      _SetItem('Refresh playlists and guide', '', (d) {
        _closeSettings();
        app.openAccount(app.active).then((_) => app.refreshGuide());
      }, button: true, ok: 'Refresh', help: 'Gets new channels, playlists and show times. You stay signed in.'),
      _subItem('login', '›', 'Change your login or web address, add a subscription, or sign out.'),
      _subItem('lock', hasPin ? 'On' : 'Off', 'Ask for a 4-digit PIN before some playlists play.'),
      _subItem('backup', '›', 'Save your favorites and settings, or put them back.'),
        ];
      default:
        return [
      _SetItem('Remote guide', '›', (d) => _openPage('remote', idx: 0), button: true, help: 'See what every button on your remote does.'),
      _SetItem('My reminders', '${app.reminders.length}  ›', (d) => _openPage('reminders'), button: true, help: 'See your reminders or cancel one.'),
      _SetItem(
        _updProg != null
            ? (_updProg! >= 1 ? 'Installing' : 'Downloading the update')
            : _upd == null
                ? 'Check for updates'
                : 'Update GateCity TV now',
        _updProg != null ? (_updProg! >= 1 ? '' : '${(100 * _updProg!).round()}%') : (_upd == null ? (_checked ? 'You\'re up to date' : '') : 'Build ${_upd!.build}'),
        (d) => _updateButton(),
        button: true,
        ok: _upd == null ? 'Check' : 'Update',
        help: _upd == null ? 'Looks for a newer version of GateCity TV.' : 'Gets the new version and installs it. Your settings stay.',
      ),
      _SetItem('Version', 'Build $kBuild', null, button: true),
      if (exp != null) _SetItem('Subscription ends', '${exp.month}/${exp.day}/${exp.year}', null, button: true),
      if (_crash.isNotEmpty) _SetItem('Last closed by itself', '${_crash.first['when']}'.split(',').first, (d) => _openPage('crash', idx: 0), button: true, ok: 'Open', help: 'When it happened and what went wrong.'),
        ];
    }
  }

  List<Map<String, dynamic>> _crash = const []; // the newest first
  String _didBefore = '';
  /// A step up or down in the side menu or in Settings redraws only that panel, never the guide behind it.
  final ValueNotifier<int> _panelTick = ValueNotifier(0);
  bool _backOn = false;
  bool _checked = false;

  void _introSample(String w) {
    if (w == 'off') return;
    final p = Player();
    p.open(Media('asset:///assets/intro_warm.wav'));
    Future.delayed(const Duration(seconds: 4), p.dispose);
  }

  Future<void> _saveBackup() async {
    if (app.sample) return _toast('Not part of the sample guide');
    final where = await TvBridge.saveBackup(app.exportBackup());
    if (!mounted) return;
    if (where == null) return _toast('The backup couldn\'t be saved');
    final n = DateTime.now();
    app.setOpt('backupat', '${n.month}/${n.day}/${n.year}');
    _toast('★ Backup saved');
  }

  Future<void> _restoreBackup() async {
    final text = await TvBridge.readBackup();
    if (!mounted) return;
    if (text == null) return _toast('No backup found on this device');
    final when = app.backupDate(text);
    if (when == null) return _toast('That file isn\'t a GateCity TV backup');
    _showDialog('Restore your backup?', 'From $when. What you have now is replaced. Your login stays.', 'Cancel', 'Restore', () {
      final n = app.importBackup(text);
      _toast(n == 0 ? '★ Backup restored' : '★ Restored. $n channels aren\'t in your list anymore');
    }, stay: true);
  }

  // the group you were on when the side panel opened, and where you were in it
  String _homeCat = '__all';
  int _homeRow = 0, _homeTop = 0;

  /// The group the channel that's playing was started from. Only that one gets the play mark.
  String _playCat = '';
  void _playingFrom() {
    _playCat = _catId;
    if (_savedCat != _catId) _keepCat();
  }

  void _openMenu() => setState(() {
        area = Area.menu;
        // while the channels are still loading, home is the group you were in last time
        _homeCat = app.channels.isEmpty ? _savedCat : _catId;
        _homeRow = row;
        _homeTop = top;
        menuIdx = catIdx;
        _scrollMenu();
      });

  void _closeMenu() => setState(() => area = Area.guide);

  /// Back to the group you were on before opening the side panel, at the same channel.
  void _goHomeCat() {
    if (_catId == _homeCat) return;
    final i = allCats.indexWhere((c) => c.id == _homeCat);
    if (i < 0) return;
    _setCategory(i);
    if (_homeRow < list.length) {
      row = _homeRow;
      top = _homeTop;
      _fixTop();
    }
  }

  void _scrollMenu() => _menuScroll.to(menuIdx, 54);

  void _openSettings() => setState(() {
        _setFrom = '';
        _panelFrom = Area.guide;
        area = Area.settings;
        setPage = 'main';
        _setSec = 0;
        _sub = '';
        _secFocus = true;
        setIdx = 0;
        _pages.clear();
      });

  void _openPanel(String page, {Channel? ch, Program? prog}) => setState(() {
        _pages.clear();
        if (page == 'channel' || page == 'show' || page == 'player') {
          _optProg = prog ?? (ch == null ? null : app.progAt(ch, DateTime.now()));
        }
        _panelFrom = area == Area.full ? Area.full : Area.guide;
        _optCh = ch;
        area = Area.settings;
        setPage = page;
        final items = _settings;
        final first = items.indexWhere((x) => !x.header);
        setIdx = first < 0 ? 0 : first;
      });

  // ---------------------------------------------------------------- search / rename / PIN

  bool _noKbd = false; // results list only (Other airings): no on-screen keyboard

  String _inFrom = '', _setFrom = ''; // the menu Search or Settings was opened from: Back returns there

  void _openInput(String mode, {String initial = '', bool resultsOnly = false, String from = ''}) {
    _inFrom = from;
    _kbdUp = false;
    if (mode == 'search') app.loadFullGuide();
    _asking = mode == 'search' && !resultsOnly && initial.isEmpty && _canListen;
    _askAt = 0;
    _heard = '';
    _noKbd = resultsOnly || _asking;
    setState(() {
      if (area != Area.input) _panelFrom = area == Area.full ? Area.full : Area.guide;
      area = Area.input;
      _inputMode = mode;
      _inputCtl.text = initial;
      _results = [];
      resIdx = 0;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _noKbd ? _focus.requestFocus() : _inputFocus.requestFocus());
  }

  void _closeInput({bool back = false}) {
    _noKbd = _asking = false;
    _inputFocus.unfocus();
    setState(() => area = _panelFrom == Area.full && playingId != null ? Area.full : Area.guide);
    _panelFrom = Area.guide;
    _focus.requestFocus();
    final from = back ? _inFrom : '';
    _inFrom = '';
    _backTo(from);
  }

  /// The TV keyboard takes the first Back for itself. With nothing typed, that one Back closes the search too.
  bool _kbdUp = false;
  @override
  void didChangeMetrics() {
    if (area != Area.input || !mounted) return;
    final up = View.of(context).viewInsets.bottom > 0;
    final closed = _kbdUp && !up;
    _kbdUp = up;
    if (closed && _inputMode == 'search' && _inputCtl.text.isEmpty) {
      _backKeyAt = _lastBack = DateTime.now();
      _closeInput(back: true);
    }
  }

  void _askPin(VoidCallback then) {
    _afterPin = then;
    _openInput('pin');
  }

  bool _canListen = false;
  String _maker = ''; // who made this box, for the Remote guide

  bool _listening = false;
  String _hearing = ''; // 'ready' = talk now, or the words so far
  Future<void> _speak() async {
    if (_listening) return;
    setState(() {
      _listening = true;
      _heard = '';
      _hearing = '';
    });
    TvBridge.onVoice = (t) {
      if (mounted && _listening) setState(() => _hearing = t);
    };
    final t = await TvBridge.listen('Say a channel or show');
    TvBridge.onVoice = null;
    if (!mounted) return;
    setState(() => _listening = false);
    if (t == '!') {
      // this box can't: say so, and put you on the other button
      setState(() {
        _askAt = 1;
        _heard = 'Voice isn\'t working on this box right now. Type it instead.';
      });
      return;
    }
    if (area != Area.input) return;
    if (t == null || t.trim().isEmpty) {
      setState(() => _heard = 'I didn\'t catch that. Try again, or type it.');
      return;
    }
    _inputCtl.text = t.trim();
    _onInputChanged(t);
    if (_results.isEmpty) {
      setState(() => _heard = 'I heard "${t.trim()}", but nothing has that name.');
      return;
    }
    _choose();
  }

  /// Search starts with two buttons, so the keyboard never covers "Say it".
  bool _asking = false;
  int _askAt = 0; // 0 = say it, 1 = type it
  String _heard = '';
  DateTime _choseAt = DateTime(2000);

  void _askSearch() {
    _inputFocus.unfocus();
    setState(() {
      _asking = _noKbd = true;
      _askAt = 0;
    });
    _focus.requestFocus();
  }

  void _typeIt() {
    setState(() {
      _asking = _noKbd = false;
      _kbdUp = false;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _inputFocus.requestFocus());
  }

  /// One match goes straight there; with more, the list stays up to pick from.
  void _choose() {
    if (_results.isEmpty) return;
    _choseAt = DateTime.now();
    if (_results.length == 1 || resIdx > 0) return _openResult(_results[clampI(resIdx, 0, _results.length - 1)]);
    _inputFocus.unfocus();
    setState(() {
      resIdx = clampI(resIdx, 0, _results.length - 1);
      _asking = false;
      _noKbd = true;
    });
    _focus.requestFocus();
  }

  void _showKeyboard() {
    // letting go of the box and taking it again opens the keyboard even after it was closed
    _kbdUp = false;
    _inputFocus.unfocus();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && area == Area.input) _inputFocus.requestFocus();
    });
  }

  KeyEventResult _onInputKey(FocusNode n, KeyEvent e) {
    if (e is! KeyDownEvent && e is! KeyRepeatEvent) return KeyEventResult.ignored;
    final k = e.logicalKey;
    // Up from the first result selects the box itself; up again goes back to saying it or typing it
    if (k == LogicalKeyboardKey.arrowUp && _inputMode == 'search' && _results.isNotEmpty && resIdx == 0) {
      if (e is KeyDownEvent) setState(() => resIdx = -1);
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.arrowUp && _canListen && _inputMode == 'search' && (_results.isEmpty || resIdx < 0)) {
      if (e is KeyDownEvent) _askSearch();
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.arrowDown || k == LogicalKeyboardKey.arrowUp) {
      if (_results.isNotEmpty) {
        setState(() => resIdx = (resIdx + (k == LogicalKeyboardKey.arrowUp ? -1 : 1) + _results.length) % _results.length);
        _scrollSettings();
      }
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.escape || k == LogicalKeyboardKey.goBack || k == LogicalKeyboardKey.browserBack) {
      _backKeyAt = _lastBack = DateTime.now();
      _closeInput(back: true);
      return KeyEventResult.handled;
    }
    // the center button on the box (not the keyboard's own Enter) brings the keyboard back
    if (_inputMode == 'search' &&
        (k == LogicalKeyboardKey.select || k == LogicalKeyboardKey.gameButtonA) &&
        (_results.isEmpty || resIdx < 0)) {
      if (e is KeyDownEvent) _showKeyboard();
      return KeyEventResult.handled;
    }
    if (_isOkKey(k)) {
      _submitInput();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  void _onInputChanged(String q) {
    if (_inputMode != 'search') return;
    final key = SearchKey(q);
    final out = <_Result>[];
    if (!key.tooShort) {
      final hits = <(int, Channel)>[];
      for (final c in app.channels) {
        if (app.leftOutOfSearch(c)) continue;
        final f = key.fits(app.nameOf(c));
        if (f >= 0) hits.add((f * 2 + (app.favs.contains(c.id) ? 0 : 1), c));
      }
      // the closest name first, and your favorites before the rest
      hits.sort((a, b) => a.$1 != b.$1 ? a.$1.compareTo(b.$1) : a.$2.num.compareTo(b.$2.num));
      final now = DateTime.now();
      final guide = app.searchableGuide;
      for (final (_, c) in hits.take(40)) {
        // say what is on it right now, so it's clear OK takes you there live
        var on = '';
        for (final p in guide[c.id] ?? const []) {
          if (!p.placeholder && p.isLiveAt(now)) {
            on = 'On now: ${p.title} \u00b7 ';
            break;
          }
        }
        out.add(_Result(c, null, app.nameOf(c), '${on}Ch ${c.num}'));
      }
      final shows = <_Result>[];
      app.searchableGuide.forEach((id, progs) {
        final c = app.byId[id];
        if (c == null || app.hiddenCh.contains(id)) return;
        for (final p in progs) {
          if (p.placeholder || !p.end.isAfter(now)) continue;
          if (key.fits(p.title) >= 0) {
            final when = p.isLiveAt(now) ? 'On now' : '${_dayName(p.start)} ${fmt(p.start)}';
            shows.add(_Result(c, p, p.title, '$when · ${app.nameOf(c)}'));
          }
        }
      });
      shows.sort((a, b) => a.p!.start.compareTo(b.p!.start));
      out.addAll(shows.take(60));
    }
    setState(() {
      _results = out;
      resIdx = 0;
    });
  }

  String _dayName(DateTime t) {
    final n = DateTime.now();
    if (t.year == n.year && t.month == n.month && t.day == n.day) return 'Today';
    final tm = n.add(const Duration(days: 1));
    if (t.year == tm.year && t.month == tm.month && t.day == tm.day) return 'Tomorrow';
    const d = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    return d[t.weekday - 1];
  }

  void _submitInput() {
    final text = _inputCtl.text.trim();
    switch (_inputMode) {
      case 'search':
        // the TV keyboard's Enter can arrive twice
        if (DateTime.now().difference(_choseAt).inMilliseconds < 400) return;
        if (!_noKbd) return _choose();
        if (_results.isNotEmpty) _openResult(_results[clampI(resIdx, 0, _results.length - 1)]);
      case 'rename':
        {
          final ch = _optCh;
          if (ch != null) app.rename(ch.id, text);
          _closeInput();
          _toast(text.isEmpty ? 'Original name restored' : 'Renamed');
        }
      case 'pin':
        if (text == app.opt('pin', '')) {
          _unlocked = true;
          final then = _afterPin;
          _afterPin = null;
          _closeInput();
          then?.call();
        } else {
          _inputCtl.clear();
          _toast('Wrong PIN');
        }
      case 'setpin':
        if (RegExp(r'^\d{4}$').hasMatch(text)) {
          app.setOpt('pin', text);
          _unlocked = true;
          _closeInput();
          _toast('★ PIN saved');
        } else {
          _toast('The PIN needs 4 numbers');
        }
    }
  }

  void _openResult(_Result r) {
    final now = DateTime.now();
    final p = r.p;
    _closeInput();
    if (p == null || !p.start.isAfter(now)) {
      // it's on now: straight to full screen, with the guide waiting on that channel behind it
      _tune(r.ch);
      if (area == Area.input) return; // a locked group asks for the PIN first
      setState(() {
        _guideTo(r.ch, r.ch.catId);
        _toNow();
        top = row - 2;
        _fixTop();
      });
      return _goFull();
    }
    // later on: its spot on the guide
    setState(() {
      area = Area.guide;
      _guideTo(r.ch, r.ch.catId);
      top = row - 2;
      _fixTop();
      cursor = p.start;
      _ensureVis();
    });
  }

  void _closeSettings() => setState(() {
        _pages.clear();
        _fitPreview = null;
        if (_panelFrom == Area.full && playingId != null) {
          area = Area.full;
          setPage = 'main';
          _panelFrom = Area.guide;
          return;
        }
        area = Area.guide;
        final fromShow = setPage == 'show';
        setPage = 'main';
        if (fromShow) return; // the details panel leaves the guide position intact
        // groups may have been hidden: stay on the same group if it still exists
        final keepRow = row;
        final keepChannel = cur?.id;
        final keepCursor = cursor;
        final keepWin = win;
        final keepPast = _past;
        final keepChannelFocus = _channelFocused;
        final i = allCats.indexWhere((c) => c.id == _catId);
        final gone = _justHidden; // switching groups forgets it, so hold on to it first
        _setCategory(i < 0 ? 0 : i);
        if (i >= 0 && list.isNotEmpty) {
          final newRow = list.indexWhere((c) => c.id == keepChannel);
          row = newRow >= 0 ? newRow : clampI(keepRow, 0, list.length - 1);
          if (newRow >= 0) {
            cursor = keepCursor;
            win = keepWin;
            _past = keepPast;
            _channelFocused = keepChannelFocus;
            _leavePastIfNoCatchup();
          }
          _fixTop();
        }
        if (gone != null && app.hiddenCh.contains(gone.id) && !list.any((c) => c.id == gone.id)) {
          _justHidden = gone;
          final at = clampI(keepRow, 0, list.length);
          list = [...list]..insert(at, gone);
          row = at;
          _channelFocused = true;
          _fixTop();
        }
      });

  final Follow _manyScroll = Follow();
  DateTime _setMoved = DateTime(2000);
  int _setMovedTo = 0;
  static const double _manyRow = 58;

  void _scrollSettings() {
    if (area == Area.settings && (setPage == 'mch' || setPage == 'mgroups' || setPage == 'favorder')) return _manyScroll.to(setIdx, _manyRow);
    final i = area == Area.input ? resIdx : setIdx;
    final now = DateTime.now();
    final quick = now.difference(_setMoved).inMilliseconds < 260 || (i - _setMovedTo).abs() > 3;
    _setMoved = now;
    _setMovedTo = i;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ctx = _setFocusKey.currentContext;
      if (ctx != null) Scrollable.ensureVisible(ctx, alignment: 0.5, duration: quick ? Duration.zero : const Duration(milliseconds: 150));
    });
  }

  // ---------------------------------------------------------------- input

  bool _isOkKey(LogicalKeyboardKey k) =>
      k == LogicalKeyboardKey.select ||
      k == LogicalKeyboardKey.enter ||
      k == LogicalKeyboardKey.numpadEnter ||
      k == LogicalKeyboardKey.gameButtonA;

  final HoldSense _backHold = HoldSense(least: 1000), _anyHold = HoldSense(), _okHold = HoldSense();
  bool _backIn = false;

  // ---- moving a favorite up or down in your list
  int? _moving;

  List<int> _moveFrom = const []; // the order before you started, for Back

  void _startMove(Channel ch) {
    _closeSettings();
    final i = list.indexWhere((c) => c.id == ch.id);
    setState(() {
      _moving = ch.id;
      _moveFrom = [for (final c in list) c.id];
      if (i >= 0) row = i;
      toast = null;
    });
  }

  void _moveAct(String a) {
    final i = list.indexWhere((c) => c.id == _moving);
    if (i < 0 || a == 'ok' || a == 'back') {
      final was = _moveFrom.indexOf(_moving ?? -1), name = i < 0 ? '' : stationName(app.nameOf(list[i])).$1;
      if (a == 'back' && i >= 0 && was != i) {
        _setFavOrder(_moveFrom);
        row = clampI(was, 0, list.length - 1);
        _fixTop();
      }
      setState(() => _moving = null);
      _toast(i < 0 || was == i ? 'Nothing moved' : a == 'back' ? '$name is back where it was' : '$name is now number ${i + 1}');
      return;
    }
    final to = clampI(a == 'up' ? i - 1 : a == 'down' ? i + 1 : a == 'pgup' ? i - rows : a == 'pgdn' ? i + rows : i, 0, list.length - 1);
    if (to == i) return;
    final ids = [for (final c in list) c.id];
    ids.insert(to, ids.removeAt(i));
    _setFavOrder(ids);
    setState(() {
      row = to;
      _fixTop();
    });
  }

  void _reorderFavorite(Channel ch, int delta) {
    final ids = app.listFor(const ChannelGroup('__fav', 'Favorites')).map((c) => c.id).toList();
    final at = ids.indexOf(ch.id);
    if (at < 0) return;
    final to = clampI(at + delta, 0, ids.length - 1);
    ids.insert(to, ids.removeAt(at));
    _setFavOrder(ids);
    setState(() {
      if (_catId == '__fav') { row = to; _fixTop(); }
      final items = _settings;
      setIdx = clampI(setIdx, 2, items.length - 1);
    });
  }

  void _setFavOrder(List<int> ids) {
    app.setFavOrder(ids);
    if (_catId == '__fav') list = app.listFor(allCats[catIdx]);
  }

  String _remBtn = ''; // the button lit up in the Remote guide
  bool _remHeld = false;
  DateTime _remBack = DateTime(2000); // the last quick press of Back there

  bool _isBackKey(LogicalKeyboardKey k) =>
      k == LogicalKeyboardKey.goBack ||
      k == LogicalKeyboardKey.escape ||
      k == LogicalKeyboardKey.browserBack ||
      k == LogicalKeyboardKey.backspace ||
      k == LogicalKeyboardKey.gameButtonB;

  void _openQuick() => setState(() {
        _setFrom = '';
        _panelFrom = Area.guide;
        area = Area.settings;
        _pages.clear();
        setPage = 'quick';
        setIdx = 0;
      });

  KeyEventResult _onKey(FocusNode node, KeyEvent e) {
    final k = e.logicalKey;
    if (_updCard) {
      if (_isBackKey(k)) {
        _backKeyAt = DateTime.now();
        if (e is KeyUpEvent) setState(() => _updHidden = true);
      }
      return KeyEventResult.handled;
    }
    if (_chromeFocused) {
      if (_isOkKey(k) || k == LogicalKeyboardKey.space || _isBackKey(k)) {
        if (_isBackKey(k)) _backKeyAt = DateTime.now();
        if (e is KeyUpEvent) _chromeAct(_isBackKey(k) ? 'back' : 'ok');
        return KeyEventResult.handled;
      }
      final a = <LogicalKeyboardKey, String>{
        LogicalKeyboardKey.arrowUp: 'up', LogicalKeyboardKey.arrowDown: 'down',
        LogicalKeyboardKey.arrowLeft: 'left', LogicalKeyboardKey.arrowRight: 'right',
      }[k];
      if (a != null) {
        if (e is KeyDownEvent || (e is KeyRepeatEvent && (a == 'up' || a == 'down'))) _chromeAct(a);
        return KeyEventResult.handled;
      }
      return KeyEventResult.handled;
    }
    if (area == Area.guide && e is KeyDownEvent && e.logicalKey == LogicalKeyboardKey.tab) {
      _openGuideMenu();
      return KeyEventResult.handled;
    }
    if (area == Area.input && !_noKbd) return KeyEventResult.ignored; // the text box handles its own keys
    if (_isBackKey(k)) {
      _backKeyAt = DateTime.now(); // also while it's held, and when it's let go
      // in the Remote guide Back lights up like the others; two quick presses leave
      if (area == Area.settings && setPage == 'remote') {
        if (e is KeyUpEvent) {
          if (_backHold.up(e)) {
            setState(() => _remHeld = true);
          }
          if (_remHeld) _remBack = DateTime(2000);
          return KeyEventResult.handled;
        }
        final held = _backHold.down(e);
        if (_backHold.isNew) {
          final now = DateTime.now();
          if (_remBtn == 'back' && now.difference(_remBack).inMilliseconds < 1100) {
            _remBack = DateTime(2000);
            _remBtn = '';
            _act('back');
            return KeyEventResult.handled;
          }
          _remBack = now;
          setState(() {
            _remBtn = 'back';
            _remHeld = false;
          });
        } else if (held) {
          setState(() => _remHeld = true);
        }
        return KeyEventResult.handled;
      }
      if (e is KeyUpEvent) {
        if (_backHold.up(e) && _backIn && area == Area.guide) _goFull(keep: true);
        // in the guide a short press acts when it's let go, so holding it never shows the exit message
        if (_backIn && !_backHold.fired) {
          _backIn = false;
          if (area == Area.guide) _act('back');
          return KeyEventResult.handled;
        }
      } else {
        final held = _backHold.down(e);
        if (_backHold.isNew) {
          _backIn = area == Area.guide && _moving == null;
          if (_backIn) return KeyEventResult.handled;
        } else {
          // held in the guide: full screen, also from later shows
          if (held && _backIn && area == Area.guide) _goFull(keep: true);
          return KeyEventResult.handled;
        }
      }
    }
    // the Remote guide lights up the button you press instead of doing its job
    if (area == Area.settings && setPage == 'remote' && !_isBackKey(k)) {
      final b = _isOkKey(k)
          ? 'ok'
          : const {'Arrow Left': 'left', 'Arrow Right': 'right', 'Arrow Up': 'up', 'Arrow Down': 'down'}[k.keyLabel];
      if (b == null) return KeyEventResult.ignored;
      if (e is KeyUpEvent) {
        setState(() => _remHeld = _anyHold.up(e) || _remHeld);
      } else {
        final held = _anyHold.down(e);
        if (_anyHold.isNew || held) {
          setState(() {
            _remBtn = b;
            _remHeld = held;
          });
        }
      }
      _okDown = null;
      return KeyEventResult.handled;
    }
    // OK: a short press acts on release; holding it opens the options (like TiviMate)
    if (_isOkKey(k)) {
      if (e is KeyDownEvent) {
        _okHold.down(e);
        _okDown = DateTime.now();
        _longFired = false;
      } else if (e is KeyRepeatEvent) {
        if (!_longFired && _okDown != null && DateTime.now().difference(_okDown!).inMilliseconds > 550) {
          _longFired = true;
          _act('long');
        }
      } else if (e is KeyUpEvent) {
        // a busy box can skip the "still held" part; the times on the button still tell
        if (_okHold.up(e) && !_longFired && _okDown != null && _okHold.lasted > 550) {
          _longFired = true;
          _act('long');
        }
        if (!_longFired && _okDown != null) _act('ok');
        _okDown = null;
      }
      return KeyEventResult.handled;
    }
    // Directional presses and repeats navigate the schedule, never open a panel.
    // Full-screen right/left are one-shot shortcuts; holding must not keep toggling them.
    if (k == LogicalKeyboardKey.arrowRight || k == LogicalKeyboardKey.arrowLeft) {
      if (e is KeyUpEvent) return KeyEventResult.handled;
      if (area == Area.full && e is KeyRepeatEvent) return KeyEventResult.handled;
      if (area == Area.guide && _moving == null && list.isNotEmpty) {
        _guideAct(k == LogicalKeyboardKey.arrowLeft ? 'left' : 'right',
            repeated: e is KeyRepeatEvent);
        return KeyEventResult.handled;
      }
    }
    if (e is! KeyDownEvent && e is! KeyRepeatEvent) return KeyEventResult.ignored;
    String? a;
    if (k == LogicalKeyboardKey.arrowUp) {
      // holding it stops at the first channel; a new press goes on to the buttons
      if (e is KeyRepeatEvent && area == Area.guide && _moving == null && row == 0) return KeyEventResult.handled;
      a = 'up';
    } else if (k == LogicalKeyboardKey.arrowDown) {
      a = 'down';
    } else if (k == LogicalKeyboardKey.arrowLeft) {
      a = 'left';
    } else if (k == LogicalKeyboardKey.arrowRight) {
      a = 'right';
    } else if (e is KeyRepeatEvent) {
      return KeyEventResult.handled; // only arrows repeat
    } else if (k == LogicalKeyboardKey.space) {
      a = 'ok';
    } else if (k == LogicalKeyboardKey.keyS || k == LogicalKeyboardKey.slash || k == LogicalKeyboardKey.find) {
      a = 'search';
    } else if (k == LogicalKeyboardKey.keyO) {
      a = 'long';
    } else if (k == LogicalKeyboardKey.escape ||
        k == LogicalKeyboardKey.goBack ||
        k == LogicalKeyboardKey.browserBack ||
        k == LogicalKeyboardKey.backspace ||
        k == LogicalKeyboardKey.gameButtonB) {
      a = 'back';
      _backKeyAt = DateTime.now(); // the system "back" that Android sends afterwards is the same press
    } else if (k == LogicalKeyboardKey.contextMenu || k == LogicalKeyboardKey.keyM || k == LogicalKeyboardKey.info) {
      a = 'menu';
    } else if (k == LogicalKeyboardKey.keyF) {
      a = 'fav';
    } else if (k == LogicalKeyboardKey.mediaRewind || k == LogicalKeyboardKey.comma) {
      a = 'rw';
    } else if (k == LogicalKeyboardKey.mediaFastForward || k == LogicalKeyboardKey.period) {
      a = 'ff';
    } else if (k == LogicalKeyboardKey.pageUp || k == LogicalKeyboardKey.channelUp) {
      a = 'pgup';
    } else if (k == LogicalKeyboardKey.pageDown || k == LogicalKeyboardKey.channelDown) {
      a = 'pgdn';
    } else if (k == LogicalKeyboardKey.mediaPlayPause ||
        k == LogicalKeyboardKey.mediaPlay ||
        k == LogicalKeyboardKey.mediaPause ||
        k == LogicalKeyboardKey.keyP) {
      a = 'pp';
    }
    if (a == null) return KeyEventResult.ignored;
    _act(a);
    return KeyEventResult.handled;
  }

  void _act(String a) {
    if (introUp) return; // the press that skips the opening does nothing else
    if (a == 'back') {
      final now = DateTime.now();
      if (now.difference(_lastBack).inMilliseconds < 250) return; // same press reported twice
      _lastBack = now;
    }

    if (_updCard) {
      if (a == 'back') setState(() => _updHidden = true);
      return;
    }
    if (_chromeFocused) return _chromeAct(a);

    // Not loaded yet / couldn't load
    if (list.isEmpty && area == Area.guide && !_guideMenuOpen && (app.loading || app.error != null)) {
      if (a == 'up' || a == 'menu') return _openGuideMenu();
      if (app.error != null) {
        _guideIn = 0; // you're choosing, so the guide doesn't open by itself
        if (a == 'left' || a == 'right') {
          final l = _downTiles;
          setState(() => _downSel = l[clampI(l.indexOf(_downSel) + (a == 'left' ? -1 : 1), 0, l.length - 1)]);
        }
        if (a == 'ok') _downPick(_downSel);
        // Back goes to Settings (Exit is in the menu)
        if (a == 'back') _openSettings();
        setState(() {});
        return;
      }
      if (a == 'left') _openGuideMenu();
      if (a == 'back') _backOrExit();
      return;
    }

    switch (area) {
      case Area.guide:
        _guideAct(a);
      case Area.menu:
        _menuAct(a);
      case Area.full:
        _fullAct(a);
      case Area.settings:
        _settingsAct(a);
      case Area.dialog:
        _dialogAct(a);
      case Area.input:
        if (a == 'back') return _closeInput(back: true);
        if (!_noKbd) return;
        if (_asking) {
          if (_listening) return;
          if (a == 'left' || a == 'right' || a == 'up' || a == 'down') setState(() => _askAt = 1 - _askAt);
          if (a == 'ok') _askAt == 0 ? _speak() : _typeIt();
          return;
        }
        // Other airings: pick from the list with the remote; press up at the top to type instead
        if ((a == 'up' || a == 'down') && _results.isNotEmpty) {
          if (a == 'up' && resIdx == 0) {
            setState(() {
              _noKbd = false;
              if (_inputMode == 'search') resIdx = -1;
            });
            _inputFocus.requestFocus();
            return;
          }
          setState(() => resIdx = (resIdx + (a == 'up' ? -1 : 1) + _results.length) % _results.length);
          _scrollSettings();
        } else if (a == 'ok') {
          _submitInput();
        }
      case Area.side:
        _shelfAct(a);
      case Area.tonight:
        _tonightAct(a);
    }
  }

  /// You scrolled away from the channel that's playing.
  bool get _lost => playingId != null && _moving == null && app.byId[playingId] != null && cur?.id != playingId && (list.any((c) => c.id == playingId) || _catId != _playCat);

  /// Straight to the channel that's playing: in this group if it's here, otherwise in the group it was started from.
  void _toPlaying() {
    final ch = app.byId[playingId];
    if (ch == null) return;
    _guideTo(ch, _playCat);
    _toNow();
    top = row - rows ~/ 2;
    _fixTop();
  }

  void _backOrExit() {
    final now = DateTime.now();
    if (_past || win.isAfter(floor30(now)) || cursor.isAfter(now.add(const Duration(minutes: 1)))) {
      _past = false;
      // looking ahead in the guide: Back first brings you to what's on now
      setState(() {
        cursor = now;
        win = floor30(now);
        _channelFocused = false;
      });
      return;
    }
    // scrolled away from what's playing: Back goes to that channel first, the next one opens the menu
    if (_lost) {
      setState(_toPlaying);
      if (!_lost) return; // (if it can't be shown, carry on so Back never gets stuck)
    }
    // Back at the current time is an alternate shortcut; no hidden header buttons.
    _openGuideMenu();
  }

  /// Every way out asks first.
  void _askExit() => app.sample
      ? _showDialog('Leave the sample guide?', '', 'Stay', 'Leave', _quit)
      : _showDialog('Exit GateCity TV?', playingId == null ? '' : 'Your channel will stop playing.', 'Stay', 'Exit', _quit);

  void _guideAct(String a, {bool repeated = false}) {
    if (a != 'back') _leftFull = false;
    if (_moving != null) return _moveAct(a);
    if (_undoRow(a)) return;
    final ch = cur;
    final now = DateTime.now();
    if (!_past && cursor.isBefore(now)) cursor = now;
    switch (a) {
      case 'up':
        if (row == 0 || list.isEmpty) return;
        continue scrollUp;
      scrollUp:
      case 'scrollUp':
      case 'down':
        if (list.isEmpty) return;
        row = a == 'down' ? math.min(row + 1, list.length - 1) : math.max(0, row - 1);
        _fixTop();
        _leavePastIfNoCatchup();
      case 'pgup':
      case 'pgdn':
        if (list.isEmpty) return;
        row = clampI(row + (a == 'pgup' ? -rows : rows), 0, list.length - 1);
        _fixTop();
        _leavePastIfNoCatchup();
      case 'right':
        {
          if (ch == null) return;
          if (_channelFocused) {
            if (!repeated) setState(() => _channelFocused = false);
            return;
          }
          final p = app.progAt(ch, cursor);
          if (!p.end.isBefore(app.rangeEnd)) return;
          cursor = p.end;
          if (!cursor.isAfter(now) && app.progAt(ch, cursor).end.isAfter(now)) cursor = now; // back on what's on now
          if (!cursor.isBefore(now)) _past = false;
          _ensureVis();
        }
      case 'rw':
      case 'ff':
        if (list.isEmpty) return;
        row = clampI(row + (a == 'rw' ? -rows : rows), 0, list.length - 1);
        _fixTop();
        _leavePastIfNoCatchup();
      case 'left':
        {
          if (ch == null) return;
          if (_channelFocused) {
            if (!repeated) _openGuideMenu();
            return;
          }
          final p = app.progAt(ch, cursor);
          final pr = app.progAt(ch, p.start.subtract(const Duration(seconds: 1)));
          // A fresh press at the available left boundary selects the channel.
          // A held arrow stops at the boundary rather than jumping into another area.
          if (identical(pr, p) || !pr.end.isAfter(app.rangeStart.add(const Duration(minutes: 1))) ||
              (!ch.catchup && !pr.end.isAfter(now))) {
            if (!repeated) setState(() => _channelFocused = true);
            return;
          }
          if (pr.isLiveAt(now)) {
            cursor = now;
            _past = false;
          } else {
            cursor = pr.start.isBefore(app.rangeStart) ? app.rangeStart : pr.start;
            if (!pr.end.isAfter(now)) _past = true;
          }
          _ensureVis();
        }
      case 'ok':
        if (ch == null) return;
        if (_channelFocused) return _openShow(ch, app.progAt(ch, cursor));
        {
          final p = app.progAt(ch, cursor);
          if (!p.placeholder && p.start.isAfter(now)) return _openShow(ch, p);
          if (!p.placeholder && !p.end.isAfter(now)) _toast('That show has ended. Playing what\'s on now');
        }
        if (app.sample) {
          _tune(ch);
          return _goFull(keep: true);
        }
        if (ch.id == playingId) return _goFull();
        _keepCat();
        _tune(ch); // the preview shows the channel name, so no pop-up needed
        return;
      case 'menu':
        return _openGuideMenu();
      case 'long':
        // a show that's on now has one way in: the channel column
        if (ch != null && !app.progAt(ch, cursor).isLiveAt(now)) _openShow(ch, app.progAt(ch, cursor));
        return;
      case 'search':
        return _openInput('search');
      case 'fav':
        _toggleFav(ch);
      case 'pp':
        _togglePause();
      case 'back':
        return _backOrExit();
    }
    setState(() {});
  }

  void _menuAct(String a) {
    final items = _menuItems;
    switch (a) {
      case 'up':
      case 'down':
        {
          menuIdx = (menuIdx + (a == 'up' ? -1 : 1) + items.length) % items.length;
          // the guide behind it stays the way it is until you pick something
          _scrollMenu();
          if (_test) debugPrint('tame: menu $a $menuIdx');
          _panelTick.value++;
        }
      case 'ok':
        {
          final m = items[clampI(menuIdx, 0, items.length - 1)];
          if (m.kind != 'cat') _goHomeCat(); // passing over groups on the way down doesn't change yours
          if (m.kind == 'cat') {
            if (allCats[m.cat].id != _catId) _setCategory(m.cat);
            _keepCat();
            _closeMenu();
          } else if (m.kind == 'settings') {
            _openSettings();
            _setFrom = 'menu';
          } else if (m.kind == 'search') {
            _closeMenu();
            _openInput('search', from: 'menu');
          } else if (m.kind == 'exit') {
            _closeMenu();
            _askExit();
          } else if (m.kind == 'apps') {
            _closeMenu();
            _openApps(from: 'menu');
          } else if (m.kind == 'movies' || m.kind == 'series') {
            _closeMenu();
            _openVod(m.kind == 'series', from: 'menu');
          } else {
            _closeMenu();
            _addAccount(from: 'menu');
          }
        }
      case 'long':
        {
          final m = items[clampI(menuIdx, 0, items.length - 1)];
          final id = m.kind == 'cat' ? allCats[m.cat].id : '';
          if (id == '__fav' && app.favs.isEmpty) return _toast(_noFavs);
          if (id.isNotEmpty && !id.startsWith('__')) {
            // a playlist you never watch: gone from here in two presses
            _goHomeCat();
            final back = _homeCat == id;
            _showDialog('Hide ${m.label}?', 'It leaves this menu and All Channels. Bring it back in Settings, under Show or hide playlists.', 'Keep it', 'Hide it', () {
              if (!app.hiddenGroups.contains(id)) app.toggleHidden(id);
              if (back) _setCategory(0);
              final to = menuIdx;
              _openMenu();
              setState(() => menuIdx = clampI(to, 0, _menuItems.length - 1));
              _scrollMenu();
              _toast('${m.label} is hidden');
            });
            return;
          }
          if (id == '__fav') {
            _setCategory(m.cat);
            _closeMenu();
            _openSettings();
            _setFrom = 'menu';
            _pages.clear();
            _openOrder();
            _pages.clear(); // Back goes to the side panel
          }
        }
      case 'right':
        _closeMenu(); // stay in the group you're on
      case 'back':
      case 'menu':
        // changed your mind: back to the group and the channel you came from
        setState(_goHomeCat);
        _closeMenu();
    }
  }

  void _fullAct(String a) {
    switch (a) {
      case 'up':
      case 'down':
      case 'pgup':
      case 'pgdn':
        {
          if (list.isEmpty) return;
          var i = list.indexWhere((c) => c.id == playingId);
          final d = (a == 'up' || a == 'pgup') ? -1 : 1;
          i = (i + d + list.length) % list.length;
          row = i;
          _flip(list[i]);
          _showOsd();
        }
      case 'ok':
        if (playError != null) {
          _retries = 0;
          _retryTimer?.cancel();
          _askedTimer?.cancel();
          setState(() => _asked = true); // say it's trying, so OK never looks dead
          _askedTimer = Timer(const Duration(seconds: 6), () {
            if (mounted) setState(() => _asked = false);
          });
          _open();
          return;
        }
        // first OK shows what's on, the next one opens the options
        if (osd) {
          _openPanel('player', ch: playing);
        } else {
          _showOsd();
        }
      case 'back':
        if (osd && playError == null && !_fromTonight) {
          setState(() => osd = false);
          return;
        }
        _exitFull();
      case 'fav':
        _toggleFav(playing);
        _showOsd();
      case 'pp':
        _togglePause();
      case 'menu':
      case 'long':
        _openPanel('player', ch: playing);
      case 'right':
        {
          final prev = _prevCh;
          if (prev == null) {
            _toast('No previous channel yet');
            return;
          }
          _tune(prev);
          _guideTo(prev);
          _showOsd();
        }
      case 'left':
        {
          _openShelf();
        }
      default:
        _showOsd();
    }
  }

  // ---------------------------------------------------------------- the channel shelf (Left in full screen)

  void _openShelf() {
    _quickGuide = false;
    final recent = app.listFor(const ChannelGroup('__recent', ''));
    final favs = app.mostWatchedFirst(app.listFor(const ChannelGroup('__fav', '')));
    final rows = <(String, String, List<Channel>)>[
      if (recent.isNotEmpty) ('__recent', 'Recent', recent.take(5).toList()),
      ('__fav', 'Favorites', favs), // also when it's empty: it tells you how to add one
    ];
    setState(() {
      _shelf = rows;
      shelfRow = 0;
      _shelfStart();
      area = Area.side;
      osd = false;
    });
  }

  void _openQuickGuide() {
    final channels = app.listFor(const ChannelGroup('__all', 'All Channels'));
    setState(() {
      _quickGuide = true;
      _shelf = [('__all', 'Quick Guide', channels)];
      shelfRow = 0;
      _shelfStart();
      area = Area.side;
      osd = false;
    });
  }

  /// Recent opens on the channel before this one, Favorites at the front, where your regulars are.
  void _shelfStart() {
    final (id, _, l) = _shelf[shelfRow];
    if (l.isEmpty) {
      shelfIdx = 0;
      return;
    }
    final want = id == '__recent' ? _prevCh?.id : id == '__fav' ? null : playingId;
    final i = l.indexWhere((c) => c.id == want);
    shelfIdx = i < 0 ? 0 : i;
    _shelfListings();
  }

  void _shelfListings() {
    final l = _shelf[shelfRow].$3;
    app.ensureEpg(l.skip(math.max(0, shelfIdx - 4)).take(9));
  }

  /// Points the guide at a channel you picked in full screen, in a group that has it.
  /// Can't decide what to watch: one of your favorites with a real show on right now, straight in full screen.
  void _surprise() {
    final now = DateTime.now();
    bool open(Channel c) => c.id != playingId && !app.isLocked(c);
    var pool = app.channels.where((c) => app.favs.contains(c.id) && open(c)).toList();
    if (pool.length < 3) pool = list.where(open).toList();
    final on = pool.where((c) {
      final p = app.progAt(c, now);
      return !p.placeholder && p.isLiveAt(now) && !nothingOn(p.title);
    }).toList();
    if (on.isNotEmpty) pool = on;
    _closeSettings();
    if (pool.isEmpty) return _toast('Nothing to pick from yet');
    final to = pool[math.Random().nextInt(pool.length)];
    _tune(to);
    _guideTo(to);
    if (playingId == to.id) _goFull();
  }

  void _guideTo(Channel ch, [String? group]) {
    var i = list.indexWhere((c) => c.id == ch.id);
    if (i < 0) {
      for (final id in [if (group != null) group, '__all']) {
        final g = allCats.indexWhere((c) => c.id == id);
        if (g < 0 || !app.listFor(allCats[g]).any((c) => c.id == ch.id)) continue;
        _setCategory(g);
        i = list.indexWhere((c) => c.id == ch.id);
        break;
      }
    }
    if (i >= 0) row = i;
    if (i >= 0 && ch.id == playingId) _playingFrom();
  }

  void _shelfAct(String a) {
    if (_quickGuide) {
      if (a == 'up') {
        a = 'left';
      } else if (a == 'down') {
        a = 'right';
      } else if (a == 'left') {
        a = 'back';
      } else if (a == 'right') {
        return;
      }
    }
    if (_shelf.isEmpty) {
      setState(() => area = Area.full);
      return;
    }
    final (id, _, l) = _shelf[shelfRow];
    if (l.isEmpty) {
      if (a == 'back' || a == 'ok') setState(() => area = Area.full);
      if ((a == 'up' || a == 'down') && _shelf.length > 1) {
        setState(() {
          shelfRow = clampI(shelfRow + (a == 'up' ? -1 : 1), 0, _shelf.length - 1);
          _shelfStart();
        });
      }
      return;
    }
    final ch = l[clampI(shelfIdx, 0, l.length - 1)];
    switch (a) {
      case 'left':
      case 'right':
        setState(() => shelfIdx = clampI(shelfIdx + (a == 'left' ? -1 : 1), 0, l.length - 1));
        _shelfListings();
      case 'pgup':
      case 'pgdn':
      case 'rw':
      case 'ff':
        setState(() => shelfIdx = clampI(shelfIdx + ((a == 'pgup' || a == 'rw') ? -5 : 5), 0, l.length - 1));
        _shelfListings();
      case 'up':
      case 'down':
        if (_shelf.length < 2) return;
        setState(() {
          final to = clampI(shelfRow + (a == 'up' ? -1 : 1), 0, _shelf.length - 1);
          if (to == shelfRow) return;
          shelfRow = to;
          _shelfStart();
        });
      case 'ok':
        setState(() => area = Area.full);
        if (ch.id != playingId) {
          _tune(ch);
          _guideTo(ch, id == '__recent' ? null : id);
        }
        if (area == Area.full) _showOsd();
      case 'fav':
        _toggleFav(ch);
      case 'back':
        setState(() => area = Area.full);
      case 'long':
      case 'menu':
        area = Area.full; // so closing the options lands back on your channel
        _openPanel('channel', ch: ch);
    }
  }

  Widget _quickGuidePanel() {
    final channels = _shelf[shelfRow].$3;
    final now = DateTime.now();
    final visible = math.max(1, ((sh - 132) / 74).floor());
    final first = math.max(0, math.min(shelfIdx - visible ~/ 2, channels.length - visible));
    final end = math.min(channels.length, first + visible);
    return Positioned(
      top: 0, right: 0, bottom: 0, width: 452,
      child: _softSide(Container(
        padding: const EdgeInsets.fromLTRB(24, 22, 24, 12),
        decoration: BoxDecoration(
          gradient: _sideGrad,
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Quick Guide', style: _guideText(27, weight: FontWeight.w600)),
          const SizedBox(height: 4),
          Text('On now', style: _guideText(15, color: TameText.secondary)),
          const SizedBox(height: 14),
          if (channels.isEmpty) Text('No channels available', style: _guideText(17)),
          for (var i = first; i < end; i++)
            Builder(builder: (_) {
              final ch = channels[i];
              final p = app.progAt(ch, now);
              final focused = i == shelfIdx;
              final ink = focused ? TameText.onSelected : Colors.white;
              return GestureDetector(
                onTap: () {
                  setState(() => shelfIdx = i);
                  _shelfAct('ok');
                },
                child: Container(
                  height: 70,
                  margin: const EdgeInsets.only(bottom: 4),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  decoration: BoxDecoration(
                    color: focused ? Colors.white : const Color(0x0DFFFFFF),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(children: [
                    SizedBox(width: 43, child: Text('${ch.num}', style: _guideText(14, color: ink))),
                    ChannelBadge(ch: ch, w: 44, h: 32),
                    const SizedBox(width: 10),
                    Expanded(child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(app.nameOf(ch), maxLines: 1, overflow: TextOverflow.ellipsis,
                            style: _guideText(16, color: ink, weight: FontWeight.w600)),
                        const SizedBox(height: 4),
                        Text(splitTag(p.title).$1, maxLines: 1, overflow: TextOverflow.ellipsis,
                            style: _guideText(14, color: focused ? TameText.onSelectedSub : TameText.secondary)),
                      ],
                    )),
                    if (ch.id == playingId)
                      Icon(Icons.play_arrow_rounded, color: ink, size: 24),
                    if (app.favs.contains(ch.id))
                      Icon(Icons.bookmark_rounded, color: ink, size: 18),
                  ]),
                ),
              );
            }),
          const Spacer(),
          const HintRow([Kbd('▲▼', 'Channels'), Kbd('OK', 'Watch'), Kbd('BACK', 'Close')]),
        ]),
      )),
    );
  }

  Widget _shelfPanel() {
    if (_quickGuide) return _quickGuidePanel();
    final now = DateTime.now();
    const w = 338.0, h = 128.0, gap = 19.0, side = 56.0, tall = 300.0;
    final (_, title, l) = _shelf[shelfRow];
    final at = clampI(shelfIdx, 0, math.max(0, l.length - 1));
    final first = math.max(0, at - 2); // the next card always peeks in
    // the other row's name sits quietly beside this one, so you know it's there
    final other = shelfRow < _shelf.length - 1 ? '▼  ${_shelf[shelfRow + 1].$2}' : shelfRow > 0 ? '▲  ${_shelf[shelfRow - 1].$2}' : '';
    return Positioned(
      left: 0,
      right: 0,
      bottom: 0,
      height: tall,
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 1, end: 0),
        duration: const Duration(milliseconds: 240),
        curve: Curves.easeOutCubic,
        builder: (context, v, child) => Transform.translate(offset: Offset(0, tall * v), child: child),
        child: DecoratedBox(
          decoration: const BoxDecoration(gradient: _fade),
            child: Stack(clipBehavior: Clip.none, children: [
              Positioned(left: side, top: 44, child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
                Text(title, style: ts(27, w: FontWeight.w700, c: Colors.white)),
                const SizedBox(width: 30),
                Text(other, style: ts(19, c: TameText.secondary)),
              ])),
              if (l.isEmpty) Positioned(left: side, top: 122, child: Text('$_noFavs.', style: ts(19, c: Colors.white))),
              for (var i = math.max(0, first - 1); i < l.length && i < first + 5; i++)
                if (i != at) _shelfCard(l[i], i, side + (i - first) * (w + gap), w, h, false, now),
              if (l.isNotEmpty) _shelfCard(l[at], at, side + (at - first) * (w + gap), w, h, true, now),
            ]),
        ),
      ),
    );
  }

  Widget _shelfCard(Channel ch, int i, double x, double w, double h, bool f, DateTime now) {
    return AnimatedPositioned(
      key: ValueKey('$shelfRow-$i-${ch.id}'),
      duration: const Duration(milliseconds: 170),
      curve: Curves.easeOutCubic,
      left: x,
      top: 100,
      width: w,
      height: h,
      child: GestureDetector(
        onTap: () {
          setState(() => shelfIdx = i);
          if (f) _shelfAct('ok');
        },
        child: ShelfCard(
          app: app,
          ch: ch,
          number: ch.num,
          playing: ch.id == playingId,
          focused: f,
          now: now,
        ),
      ),
    );
  }

  // ---------------------------------------------------------------- why it closed by itself

  Widget _crashPage() {
    final c = _crash.first;
    const plain = {
      'video': ('The part that plays video stopped working', 'It took the rest of GateCity TV down with it.'),
      'app': ('GateCity TV ran into a problem of its own', ''),
      'froze': ('GateCity TV froze', 'It stopped answering the remote, so the box closed it.'),
      'memory': ('The box ran out of memory', 'It closed GateCity TV to make room.'),
      'power': ('The box said GateCity TV was working too hard', ''),
    };
    final (what, more) = plain[c['why']] ?? ('GateCity TV closed by itself', '');
    Widget line(String a, String b) => Padding(
          padding: const EdgeInsets.only(bottom: 20),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox(width: 250, child: Text(a, style: ts(21, w: FontWeight.w600, c: _guideLook.tag))),
            Expanded(child: Text(b, style: ts(23, w: FontWeight.w600, c: Colors.white, h: 1.25))),
          ]),
        );
    final before = [for (final x in _crash.skip(1)) '${x['when']}'].join('   ·   ');
    return Positioned.fill(
      child: DecoratedBox(
        decoration: BoxDecoration(gradient: _panelGrad),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(64, 40, 64, 24),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Why GateCity TV closed by itself', style: ts(38, w: FontWeight.w800)),
            const SizedBox(height: 28),
            line('When', '${c['when']}'),
            line('What went wrong', more.isEmpty ? '$what.' : '$what. $more'),
            if (_didBefore.isNotEmpty) line('What you were doing', _didBefore),
            if (before.isNotEmpty) line('Also closed', before),
            Expanded(
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 12),
                clipBehavior: Clip.hardEdge,
                decoration: charcoalBox(radius: 14, line: const Color(0x40FFFFFF)),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('For fixing it', style: ts(16, w: FontWeight.w700, c: Colors.white)),
                  const SizedBox(height: 6),
                  Expanded(
                    child: Text('Build $kBuild  ·  $_maker  ·  ${c['code']}\n${c['trace'] ?? ''}'.trim(),
                        overflow: TextOverflow.fade, style: ts(14.5, c: TameText.about, h: 1.32)),
                  ),
                ]),
              ),
            ),
            const SizedBox(height: 16),
            Row(children: [
              const Kbd('BACK', 'Back to Settings'),
              const SizedBox(width: 40),
              Text('Take a picture of this page and send it.', style: ts(18, c: TameText.secondary)),
            ]),
          ]),
        ),
      ),
    );
  }

  // ---------------------------------------------------------------- Remote guide

  Widget _remoteGuide() => Positioned.fill(
        child: RemotePage(
          button: _remBtn,
          background: _sideGrad,
          held: _remHeld,
          shield: _maker.toLowerCase().contains('nvidia'),
          onLeave: () => _act('back'),
          onButton: (button, held) => setState(() {
            _remBtn = button;
            _remHeld = held;
            _remBack = DateTime(2000);
          }),
        ),
      );

  void _settingsAct(String a) {
    if (setPage == 'pictureFit') return _pictureAct(a);
    final items = _settings;
    if (items.isEmpty) return;
    if (setPage == 'main') {
      if (_secFocus) {
        if (a == 'up' || a == 'down') return setState(() => _pickSection(clampI(_setSec + (a == 'up' ? -1 : 1), 0, _sections.length - 1)));
        if (a == 'ok' || a == 'right') {
          setState(() => _secFocus = false);
          return _scrollSettings();
        }
        if (a == 'left') return;
      } else {
        final s = items[clampI(setIdx, 0, items.length - 1)];
        // Left and Back step out to the sections; on Color warmth, Left first steps down to Cooler
        if (a == 'back' || a == 'menu' || (a == 'left' && !(s.label == 'Color warmth' && s.value != 'cooler'))) {
          if (_sub.isNotEmpty) return _closeSub();
          return setState(() => _secFocus = true);
        }
      }
    }
    if (setPage == 'channel' && const {'up', 'down', 'left', 'right'}.contains(a)) {
      final rows = _tileRows(items);
      var r = rows.indexWhere((x) => x.contains(setIdx));
      if (r < 0) return;
      var c = rows[r].indexOf(setIdx);
      if (a == 'up' || a == 'down') r = clampI(r + (a == 'up' ? -1 : 1), 0, rows.length - 1);
      if (a == 'left' || a == 'right') c += a == 'left' ? -1 : 1;
      setState(() => setIdx = rows[r][clampI(c, 0, rows[r].length - 1)]);
      _panelTick.value++;
      return _scrollSettings();
    }
    switch (a) {
      case 'up':
      case 'down':
        {
          final d = a == 'up' ? -1 : 1;
          var i = clampI(setIdx, 0, items.length - 1);
          for (var n = 0; n < items.length; n++) {
            i = (i + d + items.length) % items.length;
            if (!items[i].header) break;
          }
          setIdx = i;
          _panelTick.value++;
          _scrollSettings();
        }
      case 'left':
      case 'right':
      case 'ok':
        {
          final s = items[clampI(setIdx, 0, items.length - 1)];
          if (s.header || s.change == null) return;
          if (s.button && a != 'ok') return;
          if (a == 'ok' && s.open != null) return s.open!();
          s.change!(a == 'left' ? -1 : 1);
          if (_savesPages.contains(setPage)) {
            _savedTimer?.cancel();
            _saved = true;
            _savedTimer = Timer(const Duration(milliseconds: 1400), () {
              if (mounted) setState(() => _saved = false);
            });
          }
          setState(() {});
        }
      case 'back':
      case 'menu':
        if (setPage == 'pick') {
          setState(() {
            setPage = _pickFrom;
            setIdx = _pickBackIdx;
          });
          _scrollSettings();
        } else if (_pages.isNotEmpty) {
          setState(() {
            final (p, i) = _pages.removeLast();
            setPage = p;
            setIdx = i;
          });
          _scrollSettings();
        } else {
          final from = _setFrom;
          _setFrom = '';
          _closeSettings();
          _backTo(from);
        }
    }
  }

  bool _dlgStay = false; // go back to the settings page afterwards

  void _showDialog(String title, String sub, String no, String yes, VoidCallback yesAct, {int start = 0, bool stay = false}) {
    setState(() {
      _dlgFrom = area == Area.full ? Area.full : Area.guide;
      _dlgList = null;
      _dlgStay = stay;
      _dlgTitle = title;
      _dlgSub = sub;
      _dlgNo = no;
      _dlgYes = yes;
      _dlgYesAct = yesAct;
      area = Area.dialog;
      toast = null; // the small message makes room for the box right away
      dlgIdx = start;
    });
  }

  List<(String, VoidCallback)>? _dlgList; // more than two answers

  /// A question in the middle of the screen with a few answers under each other.
  void _showChoices(String title, String sub, List<(String, VoidCallback)> list) {
    _showDialog(title, sub, '', '', () {});
    setState(() => _dlgList = list);
  }

  void _dialogAct(String a) {
    void close() {
      setState(() => area = _dlgStay ? Area.settings : _dlgFrom == Area.full && playingId != null ? Area.full : Area.guide);
      if (_dlgStay) _scrollSettings();
    }

    switch (a) {
      case 'left':
      case 'right':
        if (_dlgList == null) setState(() => dlgIdx = 1 - dlgIdx);
      case 'up':
      case 'down':
        final n = _dlgList?.length ?? 0;
        if (n > 0) setState(() => dlgIdx = (dlgIdx + (a == 'up' ? -1 : 1) + n) % n);
      case 'ok':
        final many = _dlgList;
        close();
        if (many != null) return many[clampI(dlgIdx, 0, many.length - 1)].$2();
        if (dlgIdx == 1) _dlgYesAct?.call();
      case 'back':
        close();
    }
  }

  // ---- the sleep timer: a card in the last minute, then the channel stops and the TV goes off
  static const _sleepSteps = [0, 30, 60, 90];
  DateTime? _sleepAt;
  int _sleepSet = 0, _sleepLeft = 0;
  OverlayEntry? _sleepCard, _darkCard;

  String get _sleepText {
    final at = _sleepAt;
    if (at == null) return 'Off';
    final m = (at.difference(DateTime.now()).inSeconds / 60).ceil();
    return m == _sleepSet ? '$m minutes' : '$m min left';
  }

  void _sleepPick(int d) {
    final n = _sleepSteps[(_sleepSteps.indexOf(_sleepSet) + (d < 0 ? _sleepSteps.length - 1 : 1)) % _sleepSteps.length];
    setState(() {
      _sleepSet = n;
      _sleepAt = n == 0 ? null : DateTime.now().add(Duration(seconds: const bool.fromEnvironment('APPS') ? 70 : n * 60));
    });
  }

  void _sleepOff() {
    _sleepAt = null;
    _sleepSet = 0;
    _sleepCard?.remove();
    _sleepCard = null;
  }

  void _sleepTick() {
    final at = _sleepAt;
    if (at == null || !mounted) return;
    _sleepLeft = at.difference(DateTime.now()).inSeconds;
    if (_sleepLeft > 60) return;
    if (_sleepLeft <= 0) {
      _sleepOff();
      _goDark();
    } else if (_sleepCard == null) {
      _sleepCard = OverlayEntry(builder: (_) => _sleepNote());
      Overlay.of(context, rootOverlay: true).insert(_sleepCard!);
    } else {
      _sleepCard!.markNeedsBuild();
    }
  }

  Widget _sleepNote() => Positioned(
        top: 26,
        left: 0,
        right: 0,
        child: IgnorePointer(
          child: DefaultTextStyle(
            style: ts(18),
            child: Center(
              child: LitBox(
                padding: const EdgeInsets.fromLTRB(14, 11, 24, 12),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  const SilverTile(size: 46, child: Icon(Icons.bedtime_rounded, size: 27, color: TameText.inkOnWhite)),
                  const SizedBox(width: 16),
                  Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('Going to sleep in $_sleepLeft', style: ts(20, w: FontWeight.w700, c: Colors.white)),
                    const SizedBox(height: 2),
                    Text('Press any button to keep watching', style: ts(16, c: const Color(0xCCFFFFFF))),
                  ]),
                ]),
              ),
            ),
          ),
        ),
      );

  Future<void> _goDark() async {
    _remindCancel();
    final top = Overlay.of(context, rootOverlay: true);
    _darkCard = OverlayEntry(builder: (_) => const Positioned.fill(child: ColoredBox(color: Colors.black)));
    top.insert(_darkCard!);
    _retryTimer?.cancel();
    _endFlip();
    if (_away) {
      _remTo = playing; // so the pages that close don't start the channel again
      Navigator.of(context).popUntil((r) => r.isFirst); // a movie saves its spot
      await Future.delayed(const Duration(milliseconds: 900));
      await MultiScreen.letGo;
      _remTo = null;
      if (!mounted) return;
      _inMulti = false;
    }
    _away = true; // nothing starts by itself while it's dark
    _stopPlay();
    await TvBridge.sleep();
  }

  /// Any button brings the picture back.
  void _wake({bool play = true}) {
    _darkCard?.remove();
    _darkCard = null;
    _away = false;
    _focus.requestFocus();
    if (play && playingId != null) _open();
  }

  // ---- the reminder card: small, at the top in the middle, over every page of Tamé
  Channel? _remCh;
  String _remTitle = '';
  int _remTotal = 0, _remLeft = 0;
  Timer? _remTimer;
  int _remIdx = 0; // 0 = Watch now, 1 = Snooze
  OverlayEntry? _remCard;
  bool _inMulti = false; // there it only tells you, it never changes the channel by itself
  Channel? _remTo; // on the way to this one
  LogicalKeyboardKey? _remEat; // the press that answered the card, until it's let go

  /// With more than a minute to go the card shows for a bit, then shrinks to a little countdown until the last half minute.
  bool get _remSmall => _remLeft > 30 && _remTotal - _remLeft > 15;

  void _checkReminders() {
    if (_remCh != null || _remTo != null || _darkCard != null || !introDone.value) return;
    final due = app.dueReminders();
    if (due.isEmpty) return;
    final r = due.first;
    final ch = app.byId[r['ch']];
    if (ch == null) return;
    final secsToStart = ((r['start'] as int) - DateTime.now().millisecondsSinceEpoch) ~/ 1000;
    setState(() {
      _remCh = ch;
      _remIdx = 0;
      _remTitle = splitTag('${r['title']}').$1;
      _remTotal = secsToStart < 20 ? 20 : secsToStart;
      _remLeft = _remTotal;
    });
    _remCard = OverlayEntry(builder: (_) => _reminderCard());
    Overlay.of(context, rootOverlay: true).insert(_remCard!);
    _remTimer?.cancel();
    final end = DateTime.now().add(Duration(seconds: _remTotal));
    _remTimer = Timer.periodic(const Duration(milliseconds: 500), (_) {
      if (!mounted) return;
      final left = (end.difference(DateTime.now()).inMilliseconds / 1000).ceil();
      if (left == _remLeft) return;
      _remLeft = left;
      _remCard?.markNeedsBuild();
      if (_remLeft <= 0) _inMulti ? _remindCancel() : _remindGo(); // nobody answered: that's what the reminder was for
    });
  }

  /// The card gets the remote first, whatever page is under it.
  KeyEventResult _remKey(KeyEvent e) {
    final k = e.logicalKey;
    if (_remEat == k) {
      if (e is KeyUpEvent) _remEat = null;
      return KeyEventResult.handled;
    }
    if (_darkCard != null) {
      if (e is KeyDownEvent) {
        _backKeyAt = _lastBack = DateTime.now();
        _remEat = k;
        _wake();
      }
      return KeyEventResult.handled;
    }
    if (_sleepCard != null && e is KeyDownEvent) {
      _backKeyAt = _lastBack = DateTime.now();
      _remEat = k;
      _sleepOff();
      _toast('Sleep timer is off');
      return KeyEventResult.handled;
    }
    if (_remCh == null || _remSmall || e is! KeyDownEvent) return KeyEventResult.ignored;
    if (k == LogicalKeyboardKey.arrowLeft || k == LogicalKeyboardKey.arrowRight) {
      _remIdx = 1 - _remIdx;
      _remCard?.markNeedsBuild();
    } else if (_isOkKey(k)) {
      _remIdx == 0 ? _remindGo() : _remindSnooze();
    } else if (_isBackKey(k)) {
      _backKeyAt = _lastBack = DateTime.now();
      _remindCancel();
    } else {
      return KeyEventResult.ignored;
    }
    _remEat = k;
    return KeyEventResult.handled;
  }

  /// To the channel, in full screen, from wherever you are: a movie saves its spot, menus close.
  Future<void> _remindGo() async {
    final ch = _remCh;
    _remindCancel();
    if (ch == null) return;
    _remTo = ch;
    final wasAway = _away;
    if (_away) {
      Navigator.of(context).popUntil((r) => r.isFirst);
      await Future.delayed(const Duration(milliseconds: 900)); // the movie lets go of the video first
      await MultiScreen.letGo;
      if (!mounted) return;
      _away = false;
    }
    if (area == Area.input) {
      _noKbd = _asking = false;
      _inputFocus.unfocus();
    }
    setState(() {
      area = Area.guide;
      _pages.clear();
      _fitPreview = null;
    });
    _focus.requestFocus();
    _remTo = null;
    if (wasAway || ch.id != playingId) _tune(ch);
    _guideTo(ch);
    _fixTop();
    _goFull();
  }

  void _remindSnooze() {
    final ch = _remCh, t = _remTitle;
    _remindCancel();
    if (ch == null) return;
    app.snoozeReminder(ch.id, t, 5);
    _toast('I\'ll remind you again in 5 minutes');
  }

  void _remindCancel() {
    _remTimer?.cancel();
    _remCard?.remove();
    _remCard = null;
    if (mounted) setState(() => _remCh = null);
  }

  Widget _reminderCard() {
    final ch = _remCh;
    if (ch == null) return const SizedBox.shrink();
    final secs = _remLeft < 0 ? 0 : _remLeft;
    final when = secs >= 60 ? '${secs ~/ 60}:${(secs % 60).toString().padLeft(2, '0')}' : '$secs';
    final small = _remSmall;
    final ring = SizedBox.square(
      dimension: small ? 28 : 38,
      child: Stack(alignment: Alignment.center, children: [
        Positioned.fill(
          child: CircularProgressIndicator(
            value: _remTotal <= 0 ? 0 : (secs / _remTotal).clamp(0.0, 1.0).toDouble(),
            strokeWidth: 2.8,
            color: const Color(0xFFFF8A45),
            backgroundColor: const Color(0x33FFFFFF),
          ),
        ),
        if (!small) Text(when, style: ts(secs >= 60 ? 11.5 : 14, w: FontWeight.w700, c: Colors.white)),
      ]),
    );
    return IgnorePointer(
      ignoring: small,
      child: FittedBox(
        child: SizedBox(
          width: 1280,
          height: 720,
          child: Material(
            type: MaterialType.transparency,
            child: Align(
              alignment: Alignment.topCenter,
              child: Padding(
                padding: const EdgeInsets.only(top: 16),
                child: Container(
                  constraints: const BoxConstraints(maxWidth: 560),
                  padding: small ? const EdgeInsets.fromLTRB(7, 6, 15, 6) : const EdgeInsets.fromLTRB(10, 8, 10, 8),
                  decoration: glassBox(solid: .77),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    ring,
                    SizedBox(width: small ? 9 : 12),
                    Flexible(
                      child: small
                          ? Text('$_remTitle in $when', maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(15, w: FontWeight.w600, c: Colors.white))
                          : Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text(_remTitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(16.5, w: FontWeight.w700, c: Colors.white)),
                              Text('${ch.num}  ${app.nameOf(ch)}', maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(13.5, c: const Color(0xCCFFFFFF))),
                            ]),
                    ),
                    if (!small) ...[
                      const SizedBox(width: 18),
                      SlimButton('Watch now', on: _remIdx == 0, height: 34, onTap: _remindGo),
                      const SizedBox(width: 8),
                      SlimButton('Snooze 5 min', on: _remIdx == 1, height: 34, onTap: _remindSnooze),
                    ],
                  ]),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _openShow(Channel ch, Program p) {
    _openPanel('show', ch: ch, prog: p);
  }

  void _tapCell(int r, Program p) {
    if (area == Area.menu) return _closeMenu();
    if (area != Area.guide || r >= list.length) return;
    final wasChrome = _chromeFocused || _channelFocused;
    _channelFocused = false;
    final focused = !wasChrome && r == row ? app.progAt(list[r], cursor) : null;
    if (identical(focused, p)) return _act('ok');
    final now = DateTime.now();
    setState(() {
      row = r;
      cursor = p.start.isAfter(now) ? p.start : now;
    });
    // one click on a show that's on now starts that channel in the preview
    final ch = list[r];
    if (!p.start.isAfter(now) && ch.id != playingId) _tune(ch);
  }

  void _tapChannel(int i) {
    if (area == Area.menu) return _closeMenu();
    if (area != Area.guide || i >= list.length) return;
    final ch = list[i];
    setState(() {
        _channelFocused = true;
      row = i;
      _fixTop();
      _leavePastIfNoCatchup();
    });
    _openShow(ch, app.progAt(ch, cursor));
  }

  // ---------------------------------------------------------------- build

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        // ignore the system back that follows a Back key we already handled
        if (didPop || DateTime.now().difference(_backKeyAt).inMilliseconds < 1500) return;
        _act('back');
      },
      child: Focus(
        focusNode: _focus,
        autofocus: true,
        onKeyEvent: _onKey,
        child: Container(
          decoration: TP.background,
          child: LayoutBuilder(builder: (context, c) {
            guideScale = const {'medium': 1.2, 'large': 1.34, 'xl': 1.6}[app.opt('guidesize', _defSize)] ?? 1.05;
            final w = c.maxWidth, h = c.maxHeight;
            if (w > 0 && h > 0) {
              final aspect = w / h;
              if (aspect >= 16 / 9) {
                sh = 720;
                sw = 720 * aspect;
              } else {
                sw = 1280;
                sh = 1280 / aspect;
              }
            }
            return SizedBox(
              width: w,
              height: h,
              child: FittedBox(fit: BoxFit.fill, child: SizedBox(width: sw, height: sh, child: _stage())),
            );
          }),
        ),
      ),
    );
  }

  Widget _stage() {
    return DefaultTextStyle(
      style: ts(16),
      child: Container(
        decoration: TP.background,
        child: Stack(clipBehavior: Clip.hardEdge, children: [
          _behind(),
          _video(),
          // under the menu and panels, so Settings and the update question show on top of it
          if (list.isEmpty && (app.loading || app.error != null || _boot)) _loadingPanel(),
          if (area == Area.guide && _guideMenuOpen) _guideMenu(),
          if (area == Area.menu)
            Positioned.fill(
              // dims with the theme's own darkest color, so cocoa doesn't turn purple behind the menu
              child: IgnorePointer(child: ColoredBox(color: _guideLook.background.colors.last.withValues(alpha: .55))),
            ),
          ValueListenableBuilder(valueListenable: _panelTick, builder: (_, __, ___) => _big(_menu())),
          if (area == Area.settings)
            setPage == 'remote'
                ? _remoteGuide()
                : setPage == 'crash'
                    ? _crashPage()
                    : ValueListenableBuilder(valueListenable: _panelTick, builder: (_, __, ___) => _big(_settingsPanel())),
          if (area == Area.dialog) _big(_dialog()),
          if (area == Area.input) _big(_inputPanel()),
          if (area == Area.side) _shelfPanel(),
          if (area == Area.tonight) Positioned.fill(child: _tonight()),
          _toastWidget(),
          if (_updCard) Positioned.fill(child: UpdateCard(_updProg!, surface: _sideGrad)),
        ]),
      ),
    );
  }

  // side panels use the chosen color theme instead of the old bright blue
  LinearGradient get _panelGrad {
    final g = _guideLook.background as LinearGradient;
    return LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: g.colors, stops: g.stops);
  }

  /// The colors of the shows: what's on now, and what comes later.
  (LinearGradient, LinearGradient) get _tones => (_guideLook.lit!, _guideLook.later!);

  /// Burnt orange on every color theme, and solid, so the pieces in each row read as one line.
  Color get _lineColor => kNowLine.withValues(alpha: .55);

  /// A solid color from the chosen theme, lightened a little (0 = the theme's own base color).
  Color _shade(double white) => Color.alphaBlend(Colors.white.withValues(alpha: white), _guideLook.base);

  TameLook get _guideLook {
    final w = _warmth;
    final id = TameLook.idOf(app.opt('guideLook', 'espresso'));
    final l = w == 0 ? _deepLook(id) : _looks['$id$w'] ??= _deepLook(id).warmed(w);
    TameLook.end = l.edge;
    return l;
  }

  int get _warmth => const {'cooler': -1, 'warmer': 1}[app.opt('warmth', 'standard')] ?? 0;
  LinearGradient get _sideGrad => _guideLook.shade;

  static final Map<String, TameLook> _looks = {}; // worked out once, not on every frame
  // a TV gets its own, darker and richer colors
  static final bool _onTv = Platform.isAndroid || const String.fromEnvironment('TVC') == 'on';
  static TameLook _deepLook(String id) =>
      _looks[id] ??= (TameLook.byId[id] ?? TameLook.cocoa).deep(_onTv || id == 'cocoa' ? 1 : .9, tv: _onTv);

  TextStyle _guideText(double size, {
    FontWeight weight = FontWeight.w400,
    Color color = TameText.primary,
  }) => TextStyle(fontFamily: 'Inter', fontSize: size, fontWeight: weight, color: color);

  Widget _guideBackdrop() {
    return Positioned.fill(
      child: IgnorePointer(
        // painted exactly like the side panels, so the guide and the panels are the same color on the TV
        child: DecoratedBox(
          decoration: BoxDecoration(gradient: _guideLook.background),
          child: _guideLook.glow == null ? null : LookGlow(_guideLook.glow!),
        ),
      ),
    );
  }

  Widget _guideProgress(double fraction, {double width = 360}) => SizedBox(
        width: width,
        height: 4,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(2),
          child: ColoredBox(
            color: const Color(0x4DFFFFFF),
            child: FractionallySizedBox(
              alignment: Alignment.centerLeft,
              widthFactor: fraction.clamp(0.0, 1.0).toDouble(),
              child: const ColoredBox(color: TameText.progress),
            ),
          ),
        ),
      );

  // ---------------------------------------------------------------- Tonight

  int _tonightRow = 0, _tonightCol = 0;

  void _openTonight() {
    setState(() {
      _tonightRow = 0;
      _tonightCol = 0;
      area = Area.tonight;
      toast = null;
    });
  }

  Widget _tonight() {
    final now = DateTime.now();
    final picks = tonightPicks(app, now);
    return TonightScreen(
      app: app, now: picks.now, next: picks.next, row: _tonightRow, col: _tonightCol, at: now, fmt: fmt,
      onPick: (r, i) {
        setState(() {
          _tonightRow = r;
          _tonightCol = i;
        });
        _tonightAct('ok');
      },
    );
  }

  void _tonightAct(String a) {
    if (a == 'back') return setState(() => area = Area.guide);
    final picks = tonightPicks(app, DateTime.now());
    final l = _tonightRow == 0 ? picks.now : picks.next;
    if (l.isEmpty) return;
    final col = clampI(_tonightCol, 0, l.length - 1);
    switch (a) {
      case 'left' || 'right':
        setState(() => _tonightCol = clampI(col + (a == 'left' ? -1 : 1), 0, l.length - 1));
      case 'up':
        setState(() => _tonightRow = 0);
      case 'down':
        if (picks.next.isNotEmpty) setState(() => _tonightRow = 1);
        _tonightCol = clampI(_tonightCol, 0, math.max(0, (_tonightRow == 0 ? picks.now : picks.next).length - 1));
      case 'ok':
        final (:ch, :p) = l[col];
        if (_tonightRow == 1) {
          final had = app.hasReminder(ch, p);
          app.toggleReminder(ch, p);
          _toast(had ? 'Reminder removed' : 'I\'ll remind you at ${fmt(p.start)}');
          setState(() {});
          return;
        }
        setState(() => area = Area.guide);
        if (playingId != ch.id) _tune(ch);
        _guideTo(ch);
        if (playingId == ch.id) {
          _goFull();
          _fromTonight = true;
        }
    }
  }

  void _chooseGuideGroup(String id) {
    final i = allCats.indexWhere((c) => c.id == id);
    if (i < 0) return;
    setState(() {
        if (_catId != id) _setCategory(i);
    });
    _keepCat();
  }

  List<(String, IconData, VoidCallback)> _guideMenuItems() => [
    ('Tonight', Icons.nightlight_round, _openTonight),
    ('All channels', Icons.list_rounded, () => _chooseGuideGroup('__all')),
    ('Favorites', Icons.bookmark_border_rounded, () => _chooseGuideGroup('__fav')),
    ('Playlists', Icons.folder_open_rounded, _openMenu),
    ('Movies', Icons.movie_outlined, () => _openVod(false)),
    ('TV shows', Icons.tv_rounded, () => _openVod(true)),
    if (_hasApps) ('Apps', Icons.apps_rounded, () => _openApps()),
    ('Search', Icons.search_rounded, () => _openInput('search')),
    ('Remote Guide', Icons.settings_remote_outlined, () => _openPanel('remote')),
    ('Settings', Icons.settings_outlined, _openSettings),
    (app.sample ? 'Leave sample' : 'Exit', Icons.exit_to_app_rounded, _askExit),
  ];

  void _openGuideMenu() {
    setState(() {
      _guideMenuIndex = _catId == '__fav' ? 2 : 1; // Tonight is just above
      _guideMenuOpen = true;
    });
    _guideMenuScroll.fresh(_guideMenuIndex, 46);
  }

  void _closeGuideMenu() => setState(() => _guideMenuOpen = false);

  void _selectGuideMenu(int i) {
    final action = _guideMenuItems()[i].$3;
    _closeGuideMenu();
    action();
  }

  Widget _guideMenu() {
    final items = _guideMenuItems();
    return Positioned.fill(key: const ValueKey('guide-menu-overlay'), child: Stack(children: [
      Positioned.fill(child: GestureDetector(onTap: _closeGuideMenu,
        child: ClipRect(child: BackdropFilter(filter: ImageFilter.blur(sigmaX: 3, sigmaY: 3), child: const ColoredBox(color: Color(0x66000000)))))),
      Positioned(left: 0, top: 0, bottom: 0, width: 320,
        child: DecoratedBox(
          decoration: BoxDecoration(gradient: _sideGrad, border: const Border(right: BorderSide(color: kPanelLine, width: 1.5))),
          child: Padding(padding: const EdgeInsets.fromLTRB(20, 26, 20, 16), child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Padding(padding: const EdgeInsets.fromLTRB(14, 0, 14, 14), child: Row(children: [
                Text('Menu', style: _guideText(25, weight: FontWeight.w700, color: Colors.white)),
              ])),
              Expanded(child: ListView.builder(
                controller: _guideMenuScroll.list,
                padding: EdgeInsets.zero,
                itemCount: items.length,
                itemBuilder: (_, i) => Padding(
                  // a little space sets the three groups apart
                  padding: EdgeInsets.only(top: items[i].$1 == 'Movies' || items[i].$1 == 'Search' ? 20 : 0),
                  child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: () => _selectGuideMenu(i),
                    child: Container(height: 44, padding: const EdgeInsets.symmetric(horizontal: 14), alignment: Alignment.centerLeft,
                      decoration: BoxDecoration(color: i == _guideMenuIndex ? Colors.white : null, borderRadius: BorderRadius.circular(9)),
                      child: Row(children: [
                        Icon(items[i].$2, size: 23, color: i == _guideMenuIndex ? const Color(0xFF1B2430) : Colors.white),
                        const SizedBox(width: 15),
                        Expanded(child: Text(items[i].$1, maxLines: 1, style: _guideText(21, weight: i == _guideMenuIndex ? FontWeight.w700 : FontWeight.w500,
                          color: i == _guideMenuIndex ? const Color(0xFF1B2430) : Colors.white))),
                      ])))),
              )),
              const SizedBox(height: 10),
              const Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [ClearHint('OK', 'Open'), ClearHint('Back', 'Exit app')]),
            ]))),
      ),
    ]));
  }

  void _chromeAct(String a) {
    if (!_guideMenuOpen) return;
    switch (a) {
      case 'up':
        setState(() => _guideMenuIndex = clampI(_guideMenuIndex - 1, 0, _guideMenuItems().length - 1));
        _guideMenuScroll.to(_guideMenuIndex, 46);
      case 'down':
        setState(() => _guideMenuIndex = clampI(_guideMenuIndex + 1, 0, _guideMenuItems().length - 1));
        _guideMenuScroll.to(_guideMenuIndex, 46);
      case 'ok':
        _selectGuideMenu(_guideMenuIndex);
      case 'right':
      case 'menu':
        _closeGuideMenu();
      case 'back': // Back again from the menu: on the way out, so ask
        _closeGuideMenu();
        _askExit();
    }
  }

  Widget _guideToolbar() {
    final cats = allCats;
    final name = tidyGroup(cats[clampI(catIdx, 0, cats.length - 1)].name);
    return Positioned(
      left: _guideInset, right: _guideInset, top: _guideFilterTop, height: 28,
      child: Row(children: [
        Expanded(child: Text(name, key: const ValueKey('guide-group-name'), maxLines: 1, overflow: TextOverflow.ellipsis,
          style: _guideText(25, weight: FontWeight.w700, color: Colors.white))),
      ]),
    );
  }

  /// Program metadata and preview belong to one uninterrupted background.
  Widget _info() {
    final ch = cur ?? playing;
    if (ch == null) return const SizedBox.shrink();
    final now = DateTime.now();
    final p = app.progAt(ch, cur != null ? cursor : now);
    final onNow = p.isLiveAt(now);
    final nx = app.progAt(ch, p.end);
    final noInfo = p.placeholder && p.title.startsWith('No guide');
    final next = !noInfo && !identical(nx, p) && !nx.placeholder;
    final title = noInfo ? app.nameOf(ch) : splitTag(p.title).$1;
    return Positioned(
      left: _infoLeft, top: _heroTop + _infoDrop,
      right: _previewRight,
      height: _previewHeight - _infoDrop,
      child: LayoutBuilder(builder: (context, box) {
        // A long title wraps at the same size; it never shrinks the hierarchy.
        const size = 27.0;
        return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(key: const ValueKey('guide-program-status'), children: [
            Container(padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
              decoration: BoxDecoration(color: onNow ? const Color(0xFFB52D30) : p.start.isAfter(now) ? const Color(0xFF40576B) : const Color(0xFF4A4D54),
                borderRadius: BorderRadius.circular(3)),
              child: Text(onNow ? 'ON NOW' : p.start.isAfter(now) ? 'UPCOMING' : 'ENDED',
                style: _guideText(15, weight: FontWeight.w700, color: Colors.white))),
            const SizedBox(width: 10),
            Expanded(child: Text('${ch.num}  ${app.nameOf(ch)}', maxLines: 1, overflow: TextOverflow.ellipsis,
              style: _guideText(19, weight: FontWeight.w600, color: Colors.white))),
          ]),
          const SizedBox(height: 9),
          Text(title, key: const ValueKey('guide-program-title'), maxLines: 2, overflow: TextOverflow.ellipsis,
            style: _guideText(size, weight: FontWeight.w700).copyWith(height: 1.06, letterSpacing: -.5)),
          const SizedBox(height: 9),
          if (!noInfo) Row(children: [
            Flexible(child: Text(fmtRange(p.start, p.end), maxLines: 1, overflow: TextOverflow.ellipsis,
              style: _guideText(19, color: Colors.white))),
            if (onNow && !p.placeholder) ...[
              const SizedBox(width: 12), _guideProgress(progress(p, now), width: 65),
              const SizedBox(width: 12),
              Flexible(child: Text(leftText(p, now), maxLines: 1, overflow: TextOverflow.ellipsis,
                style: _guideText(18, color: TameText.secondary))),
            ],
          ]) else Text('No guide information', style: _guideText(18, color: TameText.secondary)),
          const SizedBox(height: 10),
          if (p.desc.trim().isNotEmpty) ...[
            Flexible(fit: FlexFit.loose, child: ConstrainedBox(constraints: BoxConstraints(maxWidth: box.maxWidth),
              child: Text(tidyDates(p.desc), maxLines: 2, overflow: TextOverflow.ellipsis,
                style: _guideText(20, color: TameText.about).copyWith(height: 1.25)))),
            const SizedBox(height: 10),
          ],
          if (next)
            Row(key: const ValueKey('guide-up-next-row'), children: [
               Container(key: const ValueKey('guide-up-next-badge'), padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                 decoration: BoxDecoration(color: const Color(0xFFF1EEE9), borderRadius: BorderRadius.circular(3)),
                 child: Text('UP NEXT', style: _guideText(15, weight: FontWeight.w700, color: const Color(0xFF171719)))),
               const SizedBox(width: 9),
               Expanded(child: Text('${fmt(nx.start)}   ${splitTag(nx.title).$1}', maxLines: 1, overflow: TextOverflow.ellipsis,
                 style: _guideText(18, weight: FontWeight.w500, color: TameText.soft))),
             ]),

        ]);
      }),
    );
  }

  Widget _brand() {
    const days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    final n = DateTime.now();
    return Positioned(
      right: _guideInset,
      top: _heroTop,
      width: _clockWidth,
      child: Column(key: const ValueKey('guide-transparent-header'), crossAxisAlignment: CrossAxisAlignment.center, children: [
        Image.asset('assets/logo.png', key: const ValueKey('guide-logo'), height: 96, filterQuality: FilterQuality.medium),
        const SizedBox(height: 16),
        FittedBox(fit: BoxFit.scaleDown, child: Text(fmt(n), key: const ValueKey('guide-clock-time'), maxLines: 1, style: _guideText(30, weight: FontWeight.w600, color: Colors.white))),
        const SizedBox(height: 5),
        Builder(builder: (context) {
          final v = cursor.isAfter(n) ? cursor : n;
          final other = v.year != n.year || v.month != n.month || v.day != n.day;
          final label = '${days[v.weekday - 1]}, ${months[v.month - 1]} ${v.day}';
          return FittedBox(fit: BoxFit.scaleDown, child: Text(label, key: const ValueKey('guide-clock-date'), maxLines: 1, style: _guideText(17, color: other ? TameText.primary : TameText.secondary)));
        }),

      ]),
    );
  }

  Widget? _kept;
  Object? _keptFor;
  int _news = 0; // goes up whenever the app has something new to show

  /// While a side panel is open the guide behind it stands still, so it isn't drawn again for every press. That made
  /// a slower box fall behind, and a press of Up or Down seemed to do nothing.
  Widget _guideKept() {
    if (area != Area.menu && (area != Area.settings || _picking) && area != Area.input) {
      _kept = null;
      return _guide();
    }
    final now = DateTime.now();
    final key = (area, _catId, row, top, win, cursor, playingId, _news, now.minute, _moving, (sw, sh, toast == null, _guideMenuOpen, _channelFocused));
    if (_kept != null && key == _keptFor) return _kept!;
    _keptFor = key;
    return _kept = _guide();
  }

  Widget? _stillShot;
  Object? _stillShotFor;

  /// The guide and all around it. While the side menu is open it's one still picture, so a slow box
  /// has nothing to draw but the menu itself.
  Widget _behind() {
    final menu = area == Area.menu;
    final key = (_catId, row, top, win, playingId, DateTime.now().minute, _guideLook.name, _warmth, list.length, (sw, sh, toast == null));
    if (menu && _stillShot != null && key == _stillShotFor) return _stillShot!;
    if (menu && key != _stillShotFor) _photo.clear();
    _stillShotFor = key;
    _photo.allowSnapshotting = menu && Platform.isAndroid;
    final w = Positioned.fill(
      child: SnapshotWidget(
        controller: _photo,
        autoresize: true,
        child: Stack(clipBehavior: Clip.none, children: [
          if (!_isFull) _guideBackdrop(),
          if (!_isFull) ...[
            _info(),
            _brand(),
            _guideToolbar(),
            _guideKept(),
            _hints(),
          ],
        ]),
      ),
    );
    _stillShot = menu ? w : null;
    return w;
  }

  final SnapshotController _photo = SnapshotController();

  Widget _guide() {
    final now = DateTime.now();
    final we = win.add(Duration(minutes: winMin));

    final rowW = <Widget>[];
    final nRows = rows;
    Widget? focusedRow;
    // each row is known by its place in the list: a provider can send the same channel twice, and two rows
    // with one name left old rows behind on the screen
    for (var i = top; i < list.length && i < top + nRows; i++) {
      final w = Positioned(key: ValueKey(i), left: 0, top: (i - top) * rowH, width: _guideWidth, height: rowH, child: _row(i, now, we));
      if (i == row) {
        focusedRow = w;
      } else {
        rowW.add(w);
      }
    }
    if (focusedRow != null) rowW.add(focusedRow);
    if (list.isNotEmpty) app.ensureEpg(list.skip(top).take(nRows * 2));

    final showNow = !now.isBefore(win) && now.isBefore(we);
    final nowX = kChW + now.difference(win).inSeconds / 60 * pxPerMin - 1;

    return Positioned(
      left: _guideInset,
      top: _guideHeroHeight,
      width: _guideWidth,
      height: sh - _guideHeroHeight - _guideFooterHeight,
      child: BackdropGroup(
        child: Stack(clipBehavior: Clip.none, children: [
          // header
          Positioned(
            left: 0,
            top: 0,
            width: _guideWidth,
            height: _timelineHeight,
            child: Stack(children: [
                Positioned(
                  left: 0,
                  top: 0,
                  width: kChW,
                  height: _timelineHeight,
                  child: GestureDetector(
                    onTap: () {
                      if (area == Area.guide) _openGuideMenu();
                    },
                    child: Container(
                      color: Colors.transparent,
                      padding: const EdgeInsets.only(left: 18, right: 14),
                    ),
                  ),
                ),
                for (var i = 0; i < winMin ~/ 30; i++)
                  Positioned(
                    left: kChW + i * 30 * pxPerMin,
                    top: 0,
                    width: 30 * pxPerMin,
                    height: _timelineHeight,
                    child: Container(
                      padding: const EdgeInsets.only(left: 14),
                      alignment: Alignment.centerLeft,
                      child: Builder(builder: (context) {
                        final t = win.add(Duration(minutes: 30 * i));
                        final n = DateTime.now();
                        final otherDay = t.day != n.day || t.month != n.month;
                        const wd = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
                        final showDay = otherDay && (i == 0 || (t.hour == 0 && t.minute == 0));
                        // the current half hour is bright and bold; the rest a touch softer
                        final isNow = !n.isBefore(t) && n.isBefore(t.add(const Duration(minutes: 30)));
                        return Text(showDay ? '${wd[t.weekday - 1]} ${fmt(t)}' : fmt(t),
                            style: _guideText(15 * guideScale,
                                weight: showDay || isNow ? FontWeight.w600 : FontWeight.w400,
                                color: showDay || isNow ? TameText.primary : TameText.secondary));
                      }),
                    ),
                  ),
            ]),
          ),
          // rows
          // Channel and program tiles float directly on the same uninterrupted
          // theme canvas; no tinted rail or solid strip behind them.
          Positioned(
            left: 0,
            top: _timelineHeight,
            width: _guideWidth,
            height: rowH * nRows,
            child: Listener(
              onPointerSignal: (e) {
                if (e is PointerScrollEvent && area == Area.guide && !_chromeFocused && e.scrollDelta.dy != 0) {
                  final up = e.scrollDelta.dy < 0;
                  _act(up ? (_moving == null ? 'scrollUp' : 'up') : 'down');
                }
              },
              child: GestureDetector(
                onVerticalDragEnd: (d) {
                  final v = d.primaryVelocity ?? 0;
                  if (v.abs() < 150 || list.isEmpty || area != Area.guide) return;
                  final steps = clampI((v.abs() / 500).ceil(), 1, nRows);
                  setState(() {
                    row = clampI(row + (v < 0 ? steps : -steps), 0, list.length - 1);
                    _fixTop();
                  });
                },
                onHorizontalDragEnd: (d) {
                  final v = d.primaryVelocity ?? 0;
                  if (v.abs() < 150 || area != Area.guide) return;
                  final minT = floor30(DateTime.now());
                  setState(() {
                    win = win.add(Duration(minutes: v < 0 ? 60 : -60));
                    if (win.isBefore(minT)) win = minT;
                    cursor = win == minT ? DateTime.now() : win;
                  });
                },
                child: Stack(clipBehavior: Clip.none, children: rowW),
              ),
            ),
          ),
          // the dot on top of the time line; the line itself runs under the words of every show
          if (showNow && list.isNotEmpty)
            Positioned(
              left: nowX - 10,
              top: _timelineHeight - 15,
              child: IgnorePointer(child: Icon(Icons.arrow_drop_down_rounded,
                key: const ValueKey('guide-now-triangle'), size: 20, color: _lineColor)),
            ),
          if (list.isEmpty && !app.loading && app.error == null)
            Positioned(
              left: kChW,
              right: 0,
              top: 140,
              child: Text(
                allCats[clampI(catIdx, 0, allCats.length - 1)].id == '__fav'
                    ? _noFavs
                        : allCats[clampI(catIdx, 0, allCats.length - 1)].id == '__recent'
                            ? 'Nothing here yet. Channels you watch will show up here'
                            : 'No channels in this playlist.',
                textAlign: TextAlign.center,
                style:gs(18, c: TP.dim2),
              ),
            ),
        ]),
      ),
    );
  }

  Widget _undoTile(Channel ch) => Container(
        width: _guideWidth,
        height: rowH,
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(8), color: const Color(0x14FFFFFF), border: Border.all(color: _gold, width: 2)),
          child: Row(children: [
            Expanded(child: Text('${app.nameOf(ch)} is hidden', maxLines: 1, overflow: TextOverflow.ellipsis, style: _guideText(16, color: Colors.white, weight: FontWeight.w600))),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 3),
              decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(8)),
              child: Text('OK  Undo', style: _guideText(14, color: const Color(0xFF1B2430), weight: FontWeight.w700)),
            ),
          ]),
        ),
      );

  Widget _row(int i, DateTime now, DateTime we) {
    final ch = list[i];
    final isCur = i == row;
    if (_justHidden?.id == ch.id && app.hiddenCh.contains(ch.id)) return _undoTile(ch);
    final fp = isCur ? app.progAt(ch, cursor) : null;
    final lx = now.difference(win).inSeconds / 60 * pxPerMin;
    final cells = <Widget>[
      // also where there's nothing to draw a show for, the time line runs on
      if (!now.isBefore(win) && now.isBefore(we)) Positioned(left: lx - 1, top: -1, bottom: -1, width: 2, child: ColoredBox(color: _lineColor)),
    ];
    Widget? fcell;
    for (final p in app.epgFor(ch)) {
      if (!p.end.isAfter(win) || !p.start.isBefore(we)) continue;
      final f = identical(fp, p);
      // a show cut down to a sliver at the edge of the time window is not drawn (it showed as a thin empty pill)
      final va = p.start.isBefore(win) ? win : p.start, vb = p.end.isAfter(we) ? we : p.end;
      final seen = vb.difference(va).inSeconds / 60 * pxPerMin;
      // the same goes for a tiny gap in the guide data, which would have nothing to say
      if (!f && seen < (p.placeholder ? 62 : 24) * guideScale) continue;
      final w = _cell(p, i, f, p.isLiveAt(now), we);
      if (f) {
        fcell = w;
      } else {
        cells.add(w);
      }
    }
    if (fcell != null) cells.add(fcell);
    final moving = _moving == ch.id;
    final strip = Stack(clipBehavior: Clip.none, children: [
      // Each channel gets a quiet rounded tile, like the approved demo.
      Positioned(
        left: 0,
        width: kChW - 6,
        top: 2,
        bottom: 2,
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(8),
            gradient: isCur && _channelFocused && area == Area.guide && !_chromeFocused
                ? const LinearGradient(colors: [Color(0xFFC8551B), Color(0xFFC8551B), Colors.white, Colors.white], stops: [0, .02, .02, 1])
                : isCur ? _guideLook.strip : null,
            color: isCur ? null : const Color(0x0CFFFFFF),
          ),
        ),
      ),
      Positioned(left: 0, top: 0, width: kChW, height: rowH, child: _chCell(ch, i, isCur)),
      Positioned(left: kChW, top: 0, width: _guideWidth - kChW, height: rowH, child: Stack(clipBehavior: Clip.none, children: cells)),
      // the one you're moving is lifted out of the list, with arrows on it
      if (moving)
        Positioned(
          left: 2,
          top: 2,
          right: 12,
          bottom: 2,
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: TameText.gold, width: 3),
              boxShadow: const [BoxShadow(color: Color(0x33F2C14E), blurRadius: 18)],
            ),
          ),
        ),
    ]);
    if (_moving == null || moving) return strip;
    return Opacity(opacity: .42, child: strip);
  }

  /// In Favorites your channels count 1, 2, 3; everywhere else they keep their own number.

  Widget _chCell(Channel ch, int i, bool isCur) {
    final num = ch.num;
    final here = ch.id == playingId;
    final own = app.nameOf(ch);
    final (name, place) = app.renames.containsKey(ch.id) ? (own, '') : stationName(own);
    final s = guideScale;
    final channelFocus = isCur && _channelFocused && area == Area.guide && !_chromeFocused;
    final ink = channelFocus ? TP.selText : Colors.white;
    final subInk = channelFocus ? TP.selSub : TameText.secondary;
    final style = _guideText(14.8 * s, color: ink, weight: here || isCur ? FontWeight.w600 : FontWeight.w500).copyWith(height: 1.25);
    return GestureDetector(
      key: ValueKey('guide-channel-${ch.id}'),
      behavior: HitTestBehavior.opaque,
      onTap: () => _tapChannel(i),
      onSecondaryTap: () => _tapChannel(i),
      onLongPress: () => _tapChannel(i),
      child: Padding(
        padding: const EdgeInsets.only(left: 6, right: 8),
        child: Row(children: [
          if (app.opt('nums', 'on') == 'on') ...[
            SizedBox(
              width: 8.4 * s * math.max(3, '$num'.length),
              // the number turns gold on the row you're on; the name stays white
              child: Text('$num',
                  maxLines: 1,
                  softWrap: false,
                  textAlign: TextAlign.right,
                  style: _guideText(13.6 * s, weight: FontWeight.w600, color: channelFocus ? TP.selText : isCur ? TameText.gold : TameText.quiet)),
            ),
            const SizedBox(width: 11),
          ] else
            const SizedBox(width: 12),
          // channels without a real logo get no letter box; the name uses the room instead
          if (app.opt('logos', 'on') == 'on' && (ch.icon ?? '').trim().isNotEmpty) ...[
            ChannelBadge(ch: ch, w: 40, h: 28),
            const SizedBox(width: 9),
          ],
          Expanded(
            child: place.isEmpty
                ? Text(name, maxLines: 2, overflow: TextOverflow.ellipsis, style: style)
                : Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: style),
                    Text(place, maxLines: 1, overflow: TextOverflow.ellipsis, style: _guideText(11.6 * s, color: subInk).copyWith(height: 1.35)),
                  ]),
          ),
          if (_moving == ch.id)
            Padding(padding: const EdgeInsets.only(left: 4), child: Icon(Icons.unfold_more_rounded, size: 22 * s, color: TameText.gold))
          else ...[
            if (here) Padding(padding: const EdgeInsets.only(left: 5), child: Semantics(label: 'Current playback channel', child: PlayMark(size: 17 * s, color: ink))),
            // one narrow column on every row: the bookmark, with the catch-up clock tucked under it
            Padding(padding: const EdgeInsets.only(left: 5), child: SizedBox(width: 15 * s, child: Column(mainAxisAlignment: MainAxisAlignment.center, mainAxisSize: MainAxisSize.min, children: [
              if (app.favs.contains(ch.id)) FavMark(size: 15 * s, color: channelFocus ? ink : null),
              if (app.favs.contains(ch.id) && ch.catchup) SizedBox(height: 5 * s),
              if (ch.catchup) Icon(Icons.history_rounded, semanticLabel: 'Catch-up available', size: 14 * s, color: subInk),
            ]))),
          ],
        ]),
      ),
    );
  }

  Widget _cell(Program p, int r, bool f, bool isNow, DateTime we) {
    final a = p.start.isBefore(win) ? win : p.start;
    // a show that goes past the window ends at the edge of the screen, with its title cut short in time
    final cut = p.end.isAfter(we);
    final b = cut ? we : p.end;
    final x = a.difference(win).inSeconds / 60 * pxPerMin;
    final last = !p.end.isBefore(we);
    final w = math.max(1.0, (last ? _guideWidth - kChW - x : b.difference(a).inSeconds / 60 * pxPerMin) - (last && f ? 4 : 0));
    final focus = f && area == Area.guide && !_chromeFocused && !_channelFocused;
    final compact = !cut && w < 66 * guideScale;
    final showTime = app.opt('celltimes', 'on') == 'on' && w > 25 * pxPerMin && !compact && !p.placeholder;
    final duration = p.end.difference(p.start);
    final (title, _) = splitTag(p.title);
    final label = compact
        ? (p.placeholder ? '' : (w < 44 * guideScale && duration.inMinutes > 0 ? dur(duration) : title))
        : '${p.start.isBefore(win) ? '‹ ' : ''}$title';
    final now = DateTime.now();
    return Positioned(
      key: ValueKey(p),
      left: x,
      top: 0,
      width: w,
      height: rowH,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => _tapCell(r, p),
        onSecondaryTap: () {
          if (r < list.length) {
            setState(() { row = r; cursor = p.start; _channelFocused = false; });
            _openPanel('channel', ch: list[r], prog: p);
          }
        },
        onLongPress: () {
          if (r < list.length) {
            setState(() { row = r; cursor = p.start; _channelFocused = false; });
            _openPanel('channel', ch: list[r], prog: p);
          }
        },
        child: GuideCell(
          focused: focus,
          outlined: f && !focus && !_channelFocused,
          first: x < 1,
          fill: isNow ? _tones.$1 : _tones.$2,
          edge: _guideLook.edge,
          line: _lineColor,
          melt: 0, // keep the last row readable and the footer separate
          title: label,
          times: showTime ? fmtRange(p.start, p.end) : null,
          compact: compact,
          shut: !last,
          scale: guideScale,
          lineX: isNow && !now.isBefore(win) && now.isBefore(we) ? now.difference(a).inSeconds / 60 * pxPerMin : null,
          leading: !compact && app.hasReminder(list[r], p)
              ? Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: Icon(Icons.alarm_rounded, size: 17 * guideScale, color: focus ? TameText.onSelected : TameText.gold),
                )
              : null,
        ),
      ),
    );
  }

  /// Pressing Remind me: only ever for this show, never the next one. Asks how early, right there.
  void _remindMe(Channel ch, Program p) {
    final now = DateTime.now();
    if (app.hasReminder(ch, p)) {
      app.toggleReminder(ch, p);
      _closeSettings();
      return _toast('Reminder cancelled');
    }
    if (!p.start.isAfter(now)) return _toast('This show is already on');
    final title = splitTag(p.title).$1;
    void set(int lead) {
      app.toggleReminder(ch, p, lead: lead);
      if (const bool.fromEnvironment('APPS')) app.snoozeReminder(ch.id, title, 0); // the picture tests can't wait an hour
      setState(() {});
      _toast('Reminder set: $title, ${fmt(p.start)}');
    }

    final left = p.start.difference(now).inMinutes;
    _closeSettings();
    if (left < 5) return set(1);
    _showChoices('Remind me about $title', '${_dayName(p.start)} at ${fmt(p.start)} on ${app.nameOf(ch)}', [
      ('When it starts', () => set(1)),
      ('5 minutes before', () => set(5)),
      if (left >= 10) ('10 minutes before', () => set(10)),
    ]);
  }

  double get _panelK => const {'medium': 1.12, 'large': 1.25, 'xl': 1.4}[app.opt('guidesize', _defSize)] ?? 1.0;

  /// Draws a panel larger, to match the Guide text size setting.
  Widget _big(Widget panel) {
    final k = _panelK;
    if (k == 1.0) return panel;
    return Positioned.fill(
      child: FittedBox(
        fit: BoxFit.fill,
        child: SizedBox(width: sw / k, height: sh / k, child: Stack(children: [panel])),
      ),
    );
  }

  Widget _hints() {
    final later = _past || cursor.isAfter(DateTime.now().add(const Duration(minutes: 1)));
    final items = _moving != null
        ? const [ClearHint('Up / Down', 'Move channel'), ClearHint('OK', 'Done'), ClearHint('Back', 'Cancel')]
        : [ClearHint('OK', _channelFocused ? 'Details' : 'Watch'),
           ClearHint('Back', later ? 'Back to now' : 'Menu')];
    return Positioned(
      left: _guideInset, right: _guideInset, bottom: 4, height: 24,
      child: AnimatedOpacity(
        opacity: toast != null || _guideMenuOpen || area != Area.guide ? 0 : 1,
        duration: const Duration(milliseconds: 160),
        child: SizedBox(key: const ValueKey('guide-key-hints'), width: double.infinity,
          child: HintRow(items, gap: 34)),
      ),
    );
  }

  /// Neutral stream status. An app-side failure does not prove the provider is offline.
  Widget _tuneCard(Channel ch, bool full) {
    final (name, place) = app.renames.containsKey(ch.id) ? (app.nameOf(ch), '') : stationName(app.nameOf(ch));
    final p = app.progAt(ch, DateTime.now());
    final gone = !_asked && (_offAir || (_retries >= 5 && _compat) || !(playError ?? '').startsWith('Reconnecting'));
    final k = full ? 1.0 : .75;
    final big = full ? 1.0 : 0.0; // full screen fills the room; the small preview stays as it was
    return Positioned.fill(
      child: DecoratedBox(
        decoration: BoxDecoration(gradient: _guideLook.shade),
        child: FittedBox(fit: BoxFit.contain,
          child: SizedBox(
            width: full ? 1280 : 620,
            height: full ? 720 : 348.75,
            child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              ChannelBadge(ch: ch, w: full ? 340 : 170 * k, h: full ? 216 : 108 * k, fontSize: full ? 80 : 40 * k),
              SizedBox(height: 22 * k + 14 * big),
              Text(name, maxLines: 1, overflow: TextOverflow.ellipsis,
                style: ts(full ? 68 : 39 * k, w: FontWeight.w700, c: Colors.white)),
              if (place.isNotEmpty) Text(place, style: ts(19 * k + 9 * big, c: TameText.secondary)),
              if (!p.placeholder) Padding(padding: EdgeInsets.only(top: 8 * k),
                child: Text(splitTag(p.title).$1, maxLines: 1, overflow: TextOverflow.ellipsis,
                  style: ts(22 * k + 8 * big, c: TameText.about))),
              SizedBox(height: 26 * k),
              Row(mainAxisSize: MainAxisSize.min, children: [
                if (!gone) ...[
                  SizedBox.square(dimension: 23 * k, child: const CircularProgressIndicator(
                    strokeWidth: 2.7, color: Color(0xFFFF985C), backgroundColor: Color(0x33FFFFFF))),
                  SizedBox(width: 12 * k),
                ],
                Text(gone ? 'Stream unavailable' : 'Reconnecting', style: ts(full ? 42 : 24 * k, w: FontWeight.w700, c: Colors.white)),
              ]),
              SizedBox(height: 8 * k),
              Text(gone ? 'We could not receive this stream. GateCity TV will keep trying.' : 'Trying to restore the connection…',
                textAlign: TextAlign.center, style: ts(18 * k + 11 * big, c: TameText.secondary)),
              if (full) ...[
                const SizedBox(height: 70),
                Transform.scale(scale: 1.4, child: const HintRow([ClearHint('OK', 'Try again'), ClearHint('Up / Down', 'Change channel'),
                  ClearHint('Back', 'TV guide')], gap: 28)),
              ],
            ]),
          ),
        ),
      ),
    );
  }

  Widget _video() {
    final full = _isFull;
    final ch = playing;
    // no "Tuning in" screen: while a channel connects the screen just stays dark; the card only shows a problem
    final showSignalNotice = ch != null && playError != null;
    return AnimatedPositioned(
      key: const ValueKey('guide-preview'),
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      left: full ? 0 : _guideInset,
      top: full ? 0 : _heroTop,
      width: full ? sw : _previewWidth,
      height: full ? sh : _previewHeight,
      child: GestureDetector(
        onTap: () {
          if (area == Area.guide) {
            _goFull();
          } else if (area == Area.full) {
            _act('ok');
          } else if (area == Area.menu) {
            _closeMenu();
          }
        },
        child: Container(
          decoration: BoxDecoration(
            color: Colors.black,
            borderRadius: BorderRadius.circular(full ? 0 : 6),
            boxShadow: full
                ? null
                : const [BoxShadow(color: Color(0x65000000), blurRadius: 27, offset: Offset(0, 12))],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(full ? 0 : 6),
            child: Stack(fit: StackFit.expand, children: [
              if (widget.previewForTesting != null) widget.previewForTesting! else Transform.scale(
                // "Zoom" hides black bars that are built into widescreen movies
                scale: (full || _pickingFull) && _activeFit == 'movie' ? 1.34 : 1,
                child: Video(
                  key: ObjectKey(vc),
                  controller: vc,
                  controls: NoVideoControls,
                  fill: Colors.black,
                  subtitleViewConfiguration: captionLook(app.opt('capsize', 'l')),
                  fit: full || _pickingFull
                      ? const {'fill': BoxFit.cover, 'movie': BoxFit.cover, 'stretch': BoxFit.fill}[_activeFit] ?? BoxFit.contain
                      : BoxFit.cover,
                ),
              ),
              if (app.sample && ch != null)
                // stands in for the picture, so the see-through panels have something behind them
                const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(
                  begin: Alignment.topLeft, end: Alignment.bottomRight,
                  colors: [Color(0xFF5B6B86), Color(0xFF2C3446), Color(0xFF6A4A3C)],
                ))),
              if (ch == null && !_boot)
                Center(
                  child: Text('Press OK on a show to start watching',
                      textAlign: TextAlign.center, style: ts(18, c: const Color(0xFF8DA0B5))),
                ),
              if (!full && ch != null && !showSignalNotice && !_picking)
                Positioned(
                  left: 0, right: 0, bottom: 0,
                  child: IgnorePointer(child: DecoratedBox(
                    decoration: const BoxDecoration(gradient: LinearGradient(
                      begin: Alignment.topCenter, end: Alignment.bottomCenter,
                      colors: [Color(0x00000000), Color(0xD9000000)],
                    )),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(12, 18, 12, 9),
                      child: Text('Watching · ${app.nameOf(ch)}', maxLines: 1,
                        overflow: TextOverflow.ellipsis, style: _guideText(13, weight: FontWeight.w500)),
                    ),
                  )),
                ),
              if (showSignalNotice) _tuneCard(ch, full),
              if (paused)
                Center(
                  child: Container(
                    width: full ? 120 : 70,
                    height: full ? 120 : 70,
                    alignment: Alignment.center,
                    decoration: const BoxDecoration(color: Color(0xA6050C16), shape: BoxShape.circle),
                    child: Icon(Icons.pause_rounded, size: full ? 76 : 44, color: Colors.white),
                  ),
                ),
              if (full && area == Area.full && osd && !showSignalNotice)
                Positioned.fill(child: LayoutBuilder(builder: (_, box) {
                  // The preview animates from its guide rect into full screen.
                  // Do not lay out full-size controls in the transitional rect.
                  if (box.maxWidth < 850 || box.maxHeight < 440) return const SizedBox.shrink();
                  return _osd();
                })),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _osd() {
    final ch = playing;
    if (ch == null) return const SizedBox.shrink();
    final now = DateTime.now();
    final p = app.progAt(ch, now);
    final noInfo = p.placeholder;
    final live = p.isLiveAt(now) && !p.placeholder && !nothingOn(p.title);
    final next = noInfo ? null : app.epgFor(ch).where((e) => !e.placeholder && !e.start.isBefore(p.end)).firstOrNull;
    return Stack(children: [
      Positioned(
        left: 0, right: 0, top: 0, height: 150,
        child: DecoratedBox(
          decoration: const BoxDecoration(gradient: LinearGradient(
            begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0x99000000), Color(0x00000000)])),
          child: Align(alignment: Alignment.topRight, child: Padding(
            padding: const EdgeInsets.fromLTRB(0, 28, 48, 0),
            child: Text(fmt(now), style: ts(27, w: FontWeight.w500, c: Colors.white)),
          )),
        ),
      ),
      Positioned(
        left: 0, right: 0, bottom: 0,
        child: Container(
          key: const ValueKey('channel-panel'),
          padding: const EdgeInsets.fromLTRB(56, 120, 56, 46),
          decoration: const BoxDecoration(gradient: _fade),
          child: Row(children: [
            ChannelBadge(ch: ch, w: 172, h: 114, fontSize: 52, plain: true),
            const SizedBox(width: 32),
            Expanded(
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Text('${ch.num}', style: ts(22, w: FontWeight.w700, c: TameText.gold)),
                  const SizedBox(width: 12),
                  if (!noInfo) Flexible(child: Text(app.nameOf(ch), maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(22, c: TameText.about))),
                  if (app.favs.contains(ch.id)) const Padding(padding: EdgeInsets.only(left: 10), child: FavMark(size: 22)),
                ]),
                const SizedBox(height: 4),
                Text(noInfo ? stationName(app.nameOf(ch)).$1 : splitTag(p.title).$1,
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(42, w: FontWeight.w700, c: Colors.white, h: 1.2).copyWith(shadows: _lift)),
                const SizedBox(height: 4),
                if (paused)
                  Text('Paused. Press Play to keep watching.', style: ts(21, w: FontWeight.w700, c: const Color(0xFFFF8A45)))
                else if (noInfo)
                  Text('No guide info', style: ts(21, c: TameText.secondary))
                else
                  Row(children: [
                    if (live) Text('LIVE', style: ts(21, w: FontWeight.w700, c: const Color(0xFFFF9B8C))),
                    if (live) const SizedBox(width: 14),
                    _guideProgress(progress(p, now), width: 210),
                    const SizedBox(width: 16),
                    Flexible(child: Text('${fmtRange(p.start, p.end)}  ·  ${leftText(p, now)}', maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(22, c: Colors.white))),
                  ]),
                if (next != null) Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Text('Next  ${fmt(next.start)}  ${splitTag(next.title).$1}',
                      maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(19, c: TameText.secondary)),
                ),
              ]),
            ),
          ]),
        ),
      ),
    ]);
  }

  /// No box and no outline behind full screen details: the picture just darkens softly toward the bottom.
  static const _fade = LinearGradient(
    begin: Alignment.topCenter, end: Alignment.bottomCenter,
    colors: [Color(0x00000000), Color(0x66000000), Color(0xC2000000), Color(0xEB000000)],
    stops: [0, .3, .65, 1],
  );
  static const _lift = [Shadow(color: Color(0x99000000), blurRadius: 12, offset: Offset(0, 2))];

  String _wideFor = '';
  double _wide = 300;

  /// Just wide enough for the longest name in the side menu.
  double _menuWide(List<_MenuItem> items) {
    final key = items.map((m) => '${m.label}${m.count}').join('|');
    if (key == _wideFor) return _wide;
    _wideFor = key;
    final scale = MediaQuery.textScalerOf(context);
    double w(String t, double size) {
      final p = TextPainter(text: TextSpan(text: t, style: ts(size, w: FontWeight.w500)), maxLines: 1, textDirection: TextDirection.ltr, textScaler: scale)..layout();
      final x = p.width;
      p.dispose();
      return x;
    }

    var most = 0.0;
    for (final m in items) {
      most = math.max(most, w(m.label, 20) + (m.kind == 'cat' ? 8 + w('${m.count}', 15.5) + (allCats[m.cat].id == '__fav' ? 27 : 0) : 0));
    }
    return _wide = (most + 48 + 36 + 8).clamp(284.0, 340.0).toDouble();
  }

  /// The list fades into the panel at its top and bottom. Painted over it, which a slow box does much faster
  /// than making the list itself see-through. [from] and [to]: where the list starts and ends on the panel.
  Widget _softEnds(double from, double to, {required Widget child}) {
    final g = _sideGrad.colors;
    Color at(double y) => y < .45 ? Color.lerp(g[0], g[1], y / .45)! : Color.lerp(g[1], g[2], (y - .45) / .55)!;
    Widget end(bool top) {
      final c = at(top ? from : to);
      return Positioned(
        left: 0,
        right: 0,
        top: top ? 0 : null,
        bottom: top ? null : 0,
        height: top ? 16 : 34,
        child: IgnorePointer(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: top ? [c, c.withValues(alpha: 0)] : [c.withValues(alpha: 0), c]),
            ),
          ),
        ),
      );
    }

    return Stack(fit: StackFit.expand, children: [RepaintBoundary(child: child), end(true), end(false)]);
  }

  /// The shade beside an open panel.
  Widget _panelShade({required bool left}) => Positioned(
        left: left ? null : -1.5,
        right: left ? -1.5 : null,
        top: 0,
        bottom: 0,
        width: 1.5,
        // a clean edge with one faint thin line (a soft fade looked smudged on a real TV)
        child: const IgnorePointer(child: ColoredBox(color: kPanelLine)),
      );

  Widget _softSide(Widget panel) => Stack(clipBehavior: Clip.none, fit: StackFit.expand, children: [_panelShade(left: false), panel]);

  Widget _menu() {
    final items = _menuItems;
    final open = area == Area.menu;
    final wide = _menuWide(items);
    final cats = allCats;
    final dotId = playingId == null ? '' : _playCat;
    return AnimatedPositioned(
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOutCubic,
      left: open ? 0 : -(wide + 60),
      top: 0,
      bottom: 0,
      width: wide,
      child: Stack(clipBehavior: Clip.none, fit: StackFit.expand, children: [if (open) _panelShade(left: true), Container(
        decoration: BoxDecoration(
          gradient: _sideGrad,

        ),
        padding: const EdgeInsets.only(top: 22, bottom: 14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const SilverPlate(
                padding: EdgeInsets.fromLTRB(11, 7, 16, 7),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Wordmark(size: 17, onWhite: true),
                ]),
              ),
              const SizedBox(height: 20),
              Text(app.acc?.name ?? '', maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(16, w: FontWeight.w600, c: const Color(0xA6FFFFFF))),
            ]),
          ),
          Expanded(
            child: _softEnds(.17, .98, child: ListView.builder(
              padding: const EdgeInsets.symmetric(vertical: 14),
              controller: _menuScroll.list,
              itemCount: items.length,
              itemExtent: 54,
              itemBuilder: (context, k) {
                final m = items[k];
                final focused = open && k == menuIdx;
                return GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () {
                    setState(() => menuIdx = k);
                    _act('ok');
                  },
                  child: Container(
                    margin: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    foregroundDecoration: focused
                        ? BoxDecoration(
                            borderRadius: const BorderRadius.all(Radius.circular(11)),
                            gradient: LinearGradient(colors: [TameLook.end, TameLook.end, TameLook.end.withValues(alpha: 0), TameLook.end.withValues(alpha: 0)], stops: const [0, .02, .02, 1]),
                          )
                        : null,
                    decoration: BoxDecoration(
                      gradient: focused ? const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Colors.white, Color(0xFFEAEAED)]) : null,
                      borderRadius: BorderRadius.circular(11),
                      boxShadow: focused ? const [BoxShadow(color: Color(0x80000000), blurRadius: 18, offset: Offset(0, 7))] : null,
                    ),
                    child: Row(children: [
                      if (m.icon != null)
                        Padding(
                          padding: const EdgeInsets.only(right: 12),
                          child: Icon(m.icon, size: 24, color: focused ? TP.ink : const Color(0xFFAAB3BE)), // soft silver, so the words lead
                        ),
                      if (m.kind == 'cat')
                        SizedBox(
                          width: 36, // the same room as the pictures above, so every name lines up
                          // the same play mark as the guide; darker on the white bar so it still shows
                          child: cats[m.cat].id == dotId
                              ? Align(alignment: Alignment.centerLeft, child: PlayMark(size: 25, color: focused ? TameText.playingOnWhite : Colors.white))
                              : null,
                        ),
                      Expanded(
                        child: Text(
                          m.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: ts(20, w: FontWeight.w500, c: focused ? TP.selText : TP.text),
                        ),
                      ),
                      if (m.kind == 'cat' && cats[m.cat].id == '__fav')
                        Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: FavMark(size: 21, color: focused ? TameText.inkOnWhite : null),
                        ),
                      if (m.kind == 'cat') const SizedBox(width: 8),
                      if (m.kind == 'cat')
                        Text('${m.count}', style: ts(15.5, w: FontWeight.w400, c: focused ? TP.selSub : TameText.quiet)),
                    ]),
                  ),
                );
              },
            )),
          ),
        ]),
      )]),
    );
  }

  /// Advanced settings: its own charcoal card, set apart from the list.
  Widget _setCard(_SetItem it, int i, bool on, {Key? key}) => GestureDetector(
        key: key,
        onTap: () {
          setState(() => setIdx = i);
          _act('ok');
        },
        child: Container(
          margin: const EdgeInsets.fromLTRB(16, 16, 16, 10),
          height: 52,
          padding: const EdgeInsets.symmetric(horizontal: 18),
          decoration: on
              ? BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12), boxShadow: const [BoxShadow(color: Color(0x73000000), blurRadius: 22, offset: Offset(0, 10))])
              : charcoalBox(radius: 12, line: const Color(0x47FFFFFF)),
          child: Row(children: [
            Icon(Icons.settings_rounded, size: 25, color: on ? TameText.inkOnWhite : Colors.white),
            const SizedBox(width: 14),
            Expanded(child: Text(it.label, style: ts(19, w: FontWeight.w600, c: on ? TameText.inkOnWhite : Colors.white))),
            Icon(Icons.chevron_right_rounded, size: 28, color: on ? TameText.inkOnWhite : Colors.white),
          ]),
        ),
      );

  Widget _setRow(List<_SetItem> items, int i, int idx, {Key? key, bool tall = false}) => items[i].card
      ? _setCard(items[i], i, i == idx, key: key)
      : LiftItem(
                            key: key,
                            focused: i == idx,
                            fx: app.fx,
                            // the words stay in line with the headings when the white line comes
                            padding: EdgeInsets.symmetric(horizontal: i == idx ? (setPage == 'quick' ? 26 : 28) : 30, vertical: tall ? 7 : 11),
                            onTap: () {
                              setState(() => setIdx = i);
                              _act('ok');
                            },
                            child: _helped(i == idx && !tall && !_sameHelp(items) ? items[i].help : '', Row(children: [
                              if (items[i].ch case final c?) ...[
                                Opacity(opacity: items[i].eye == false ? .3 : 1, child: ChannelBadge(ch: c, w: 48, h: 32, fontSize: 12)),
                                const SizedBox(width: 13),
                              ],
                              Expanded(
                                flex: 2,
                                child: Text(items[i].label,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: ts(const {'channel', 'show', 'reorder', 'main', 'advanced', 'player'}.contains(setPage) ? 19 : 17, c: (i == idx ? TP.selText : TP.text).withValues(alpha: items[i].eye == false ? .42 : 1), h: tall ? 1.15 : null)),
                              ),
                              const SizedBox(width: 10),
                              if (items[i].number case final n?)
                                Container(
                                  width: 38,
                                  height: 30,
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    color: n > 0 ? TameText.gold : null,
                                    borderRadius: BorderRadius.circular(8),
                                    border: n > 0 ? null : Border.all(color: i == idx ? const Color(0x59000000) : const Color(0x4DFFFFFF)),
                                  ),
                                  child: n > 0 ? Text('$n', style: ts(17, w: FontWeight.w700, c: TameText.inkOnWhite)) : null,
                                )
                              else if (items[i].eye case final open?)
                                Icon(open ? Icons.visibility_outlined : Icons.visibility_off_outlined,
                                    size: 24, color: i == idx ? TameText.inkOnWhite.withValues(alpha: open ? 1 : .45) : open ? _gold : const Color(0x59FFFFFF))
                              else if (items[i].check case final ticked?)
                                Container(
                                  width: 24,
                                  height: 24,
                                  decoration: BoxDecoration(
                                    color: ticked ? _gold : null,
                                    borderRadius: BorderRadius.circular(6),
                                    border: ticked ? null : Border.all(width: 2, color: i == idx ? const Color(0x80000000) : const Color(0x80FFFFFF)),
                                  ),
                                  child: ticked ? const Icon(Icons.check_rounded, size: 18, color: Color(0xFF1B2430)) : null,
                                )
                              else if (items[i].fav != null)
                                FavMark(size: 21, filled: items[i].fav!, color: i == idx ? TameText.inkOnWhite : null)
                              else if (items[i].value.isNotEmpty && !items[i].button)
                                // a choice: every box the same size, charcoal on every color theme
                                Container(
                                  width: 128,
                                  height: 32,
                                  padding: const EdgeInsets.symmetric(horizontal: 9),
                                  alignment: Alignment.center,
                                  // lets the panel's own color through
                                  decoration: BoxDecoration(color: i == idx ? _guideLook.base : const Color(0x1CFFFFFF), borderRadius: BorderRadius.circular(16)),
                                  child: FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: Text(items[i].value, maxLines: 1, style: ts(15.5, w: FontWeight.w600, c: Colors.white)),
                                  ),
                                )
                              else if (items[i].value.isNotEmpty)
                                Expanded(
                                  flex: items[i].value.length > 14 ? 2 : 1,
                                  child: Text(
                                    items[i].value,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    textAlign: TextAlign.right,
                                    style: ts(15, w: i == idx ? FontWeight.w600 : FontWeight.w400, c: i == idx ? TP.selSub : TameText.about),
                                  ),
                                ),
                            ])),
                          );

  /// The rows of tiles on the channel options, three across.
  List<List<int>> _tileRows(List<_SetItem> items) {
    final rows = <List<int>>[];
    var fresh = true;
    for (var i = 0; i < items.length; i++) {
      if (items[i].header) {
        fresh = true;
        continue;
      }
      if (fresh || rows.last.length == 3) rows.add([]);
      rows.last.add(i);
      fresh = false;
    }
    return rows;
  }

  Widget _tile(List<_SetItem> items, int i, int idx) {
    final on = i == idx, ink = on ? const Color(0xFF1B2430) : Colors.white;
    return GestureDetector(
      key: on ? _setFocusKey : null,
      behavior: HitTestBehavior.opaque,
      onTap: () {
        setState(() => setIdx = i);
        _act('ok');
      },
      child: Container(
        height: 104,
        decoration: BoxDecoration(color: on ? Colors.white : const Color(0x14FFFFFF), borderRadius: BorderRadius.circular(16)),
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          Icon(items[i].icon, size: 30, color: ink),
          const SizedBox(height: 10),
          Text(items[i].label, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(15, w: FontWeight.w600, c: ink)),
        ]),
      ),
    );
  }

  List<Widget> _tiles(List<_SetItem> items, int idx) {
    final out = <Widget>[];
    for (final r in _tileRows(items)) {
      if (items[r.first - 1].header) {
        out.add(Padding(
          padding: const EdgeInsets.fromLTRB(30, 14, 30, 10),
          child: Text(items[r.first - 1].label.toUpperCase(), style: ts(14, w: FontWeight.w700, c: Colors.white).copyWith(letterSpacing: 1)),
        ));
      }
      out.add(Padding(
        padding: const EdgeInsets.fromLTRB(30, 0, 30, 10),
        child: Row(children: [
          for (var n = 0; n < 3; n++) ...[
            if (n > 0) const SizedBox(width: 10),
            Expanded(child: n < r.length ? _tile(items, r[n], idx) : const SizedBox()),
          ],
        ]),
      ));
    }
    return out;
  }

  Widget _channelHead() {
    final ch = _optCh;
    if (ch == null) return const SizedBox.shrink();
    var group = '';
    for (final c in app.cats) {
      if (c.id == ch.catId) group = tidyGroup(c.name);
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(30, 0, 30, 4),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        ChannelBadge(ch: ch, w: 112, h: 72, fontSize: 24),
        const SizedBox(height: 12),
        Text(app.nameOf(ch), maxLines: 2, overflow: TextOverflow.ellipsis, style: ts(26, w: FontWeight.w700, c: Colors.white, h: 1.15)),
        const SizedBox(height: 6),
        Text(group.isEmpty ? 'Channel ${ch.num}' : 'Channel ${ch.num} · $group', maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(16, c: const Color(0xFFDCE3EC))),
      ]),
    );
  }

  /// The line you're on says what it does, right under its name.
  Widget _helped(String help, Widget line) => help.isEmpty
      ? line
      : Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
          line,
          Padding(
            padding: const EdgeInsets.fromLTRB(0, 7, 8, 3),
            child: Text(help, style: ts(16.5, w: FontWeight.w500, c: const Color(0xFF536171), h: 1.36)),
          ),
        ]);

  /// Long lists where every line would say the same: said once, under the title.
  bool _sameHelp(List<_SetItem> l) => l.length > 2 && l.first.help.isNotEmpty && l.every((x) => x.help == l.first.help);


  static const _savesPages = {'mch', 'groups', 'hiddench', 'locks', 'favorder'};
  bool _saved = false;
  Timer? _savedTimer;

  static const _pageNames = {
    'quick': 'menu', 'main': 'Settings', 'advanced': 'Advanced settings', 'mgroups': 'playlists', 'channel': 'options', 'player': 'player options', 'show': 'details',
  };

  /// The bottom of every settings page: a plain sentence about the line you're on, then what OK and BACK do.
  Widget _setFoot(_SetItem? it) {
    final saves = _savesPages.contains(setPage);
    final ok = it == null || it.header || it.change == null
        ? ''
        : it.ok.isNotEmpty
            ? it.ok
            : setPage == 'pick'
                ? 'Choose'
                : setPage == 'reminders'
                    ? 'Cancel it'
                    : setPage == 'hiddench'
                        ? 'Show again'
                        : setPage == 'locks'
                            ? (it.value == 'Locked' ? 'Open' : 'Lock')
                            : setPage == 'player' && !it.button
                                ? 'Change'
                                : setPage == 'channel' || setPage == 'show' || setPage == 'player'
                                    ? 'Select'
                                    : 'Open';
    final to = setPage == 'pick' ? _pickFrom : (_pages.isEmpty ? '' : _pages.last.$1);
    final back = to.isNotEmpty ? 'Back to ${_pageNames[to] ?? 'the list'}' : (_setFrom == 'menu' ? 'Back to menu' : 'Close');
    // tall lists have no room in the line itself
    final all = _settings;
    final help = _sameHelp(all) || const {'mch', 'mgroups', 'favorder'}.contains(setPage) ? it?.help ?? '' : '';
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      if (help.isNotEmpty)
        Padding(
          padding: const EdgeInsets.fromLTRB(30, 10, 24, 0),
          child: Text(help, maxLines: 4, style: ts(15, c: TameText.about, h: 1.3)),
        ),
      Container(
        padding: const EdgeInsets.fromLTRB(30, 12, 20, 16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (saves)
            Padding(
              padding: const EdgeInsets.only(bottom: 9),
              child: Row(children: [
                Icon(Icons.check_circle_rounded, size: 19, color: _saved ? TameText.gold : TameText.about),
                const SizedBox(width: 8),
                Text(_saved ? 'Saved' : 'Every change is saved', style: ts(16, w: _saved ? FontWeight.w700 : FontWeight.w500, c: _saved ? TameText.gold : TameText.about)),
              ]),
            ),
          SizedBox(
            height: 30,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Row(children: [
                if (ok.isNotEmpty) ...[ClearHint('OK', ok), const SizedBox(width: 26)],
                ClearHint('Back', back),
              ]),
            ),
          ),
        ]),
      ),
    ]);
  }

  /// The little menu only needs room for its few words.
  double get _setW => setPage == 'quick' ? 310
      : const {'channel', 'show', 'reorder', 'player', 'audio'}.contains(setPage) ? sw * .335 / _panelK : _setPanelW;

  Widget _programSummary() {
    final ch = _optCh;
    if (ch == null) return const SizedBox.shrink();
    final now = DateTime.now();
    final p = _optProg ?? app.progAt(ch, now);
    final status = p.placeholder || p.isLiveAt(now) ? '' : p.start.isAfter(now) ? 'UPCOMING' : 'ENDED';
    return Padding(
      padding: const EdgeInsets.fromLTRB(30, 0, 30, 10),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        // the channel's logo, large and on its own line
        ChannelBadge(ch: ch, w: 112, h: 72, fontSize: 24),
        const SizedBox(height: 12),
        if (status.isNotEmpty) ...[
          Text(status, style: ts(13, w: FontWeight.w700, c: _gold)),
          const SizedBox(height: 4),
        ],
        Text(p.placeholder ? app.nameOf(ch) : splitTag(p.title).$1,
          key: const ValueKey('channel-summary-title'), maxLines: 2, overflow: TextOverflow.ellipsis,
          style: ts(26, w: FontWeight.w700, c: Colors.white, h: 1.15)),
        const SizedBox(height: 6),
        Text('${ch.num} · ${app.nameOf(ch)}', maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(16, c: const Color(0xFFDCE3EC))),
        if (!p.placeholder)
          Text('${_dayName(p.start)} · ${fmtRange(p.start, p.end)}', maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(16, c: const Color(0xFFDCE3EC))),
        if (p.desc.trim().isNotEmpty) ...[
          const SizedBox(height: 10),
          Text(tidyDates(p.desc), maxLines: 3, overflow: TextOverflow.ellipsis,
              style: ts(17, c: const Color(0xFFE6EAF0), h: 1.3)),
        ],
      ]),
    );
  }

  Widget _settingsPanel() {
    final items = _settings;
    final idx = clampI(setIdx, 0, items.isEmpty ? 0 : items.length - 1);
    if (setPage == 'pictureFit') return _picturePanel();
    if (setPage == 'main') return _settingsScreen(items, idx);
    return Positioned.fill(
      child: Stack(children: [
        // tap the uncovered part of the screen to close
        Positioned.fill(
          child: GestureDetector(onTap: _closeSettings, child: const {'channel', 'show'}.contains(setPage) && !_picking
              ? ClipRect(child: BackdropFilter(filter: ImageFilter.blur(sigmaX: 7, sigmaY: 7), child: const ColoredBox(color: Color(0x55000000))))
              : Container(color: _picking ? const Color(0x33000000) : const Color(0x71000000))),
        ),
        Positioned(
          right: 0,
          top: 0,
          bottom: 0,
          width: _setW,
          child: TweenAnimationBuilder<double>(
            tween: Tween(begin: 1, end: 0),
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            builder: (context, v, child) => Transform.translate(offset: Offset(_setW * v, 0), child: child),
            child: _softSide(Container(
              padding: const EdgeInsets.only(top: 26),
              decoration: BoxDecoration(
                gradient: _sideGrad,
              ),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                if (setPage == 'channel') _channelHead()
                else if (setPage != 'show') Padding(
                  padding: const EdgeInsets.fromLTRB(30, 0, 30, 10),
                  child: Text(
                    {
                          'pick': _pickTitle,
                          'quick': 'Menu',
                          'advanced': 'Advanced settings',
                          'groups': 'Show or hide playlists',
                          'favorder': 'Reorder favorites',
                          'hiddench': 'Hidden channels',
                          'mgroups': _manyTitle,
                          'mch': _manyTitle,
                          'locks': 'Locked playlists',
                          'channel': 'Channel options',
                          'player': 'Player options',
                          'audio': 'Audio settings',
                          'show': 'Channel details',
                          'reorder': 'Reorder channel',
                          'reminders': 'My reminders',
                        }[setPage] ??
                        'Settings',
                    style: ts(30, w: FontWeight.w800),
                  ),
                ),
                if (setPage == 'show') _programSummary(),
                Expanded(
                  child: _softEnds(.1, .9, child: setPage == 'mch' || setPage == 'mgroups' || setPage == 'favorder'
                      ? ListView.builder(
                          controller: _manyScroll.list,
                          itemCount: items.length,
                          itemExtent: _manyRow,
                          itemBuilder: (context, i) => Center(child: _setRow(items, i, idx, tall: true)),
                        )
                      : SingleChildScrollView(
                    padding: const EdgeInsets.only(top: 14),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      if (setPage == 'channel') ..._tiles(items, idx)
                      else for (var i = 0; i < items.length; i++)
                        if (items[i].note && items[i].label.startsWith('Tip: '))
                          Padding(
                            padding: const EdgeInsets.fromLTRB(22, 6, 30, 8),
                            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              const Icon(Icons.lightbulb_outline_rounded, size: 18, color: Color(0xB3F2C14E)),
                              const SizedBox(width: 8),
                              Expanded(child: Text(items[i].label.substring(5), style: ts(14, c: const Color(0x99FFFFFF), h: 1.35))),
                            ]),
                          )
                        else if (items[i].note)
                          Padding(
                            padding: const EdgeInsets.fromLTRB(30, 4, 30, 8),
                            child: Text(items[i].label, maxLines: 6, overflow: TextOverflow.ellipsis, style: ts(18, c: const Color(0xFFD2D4D8), h: 1.35)),
                          )
                        else if (items[i].header)
                          Padding(
                            padding: const EdgeInsets.fromLTRB(30, 24, 30, 8),
                            child: Text(items[i].label, maxLines: 2, overflow: TextOverflow.ellipsis,
                                style: ts(23, w: FontWeight.w700, c: Colors.white)),
                          )
                        else
                          _setRow(items, i, idx, key: i == idx ? _setFocusKey : null),
                      const SizedBox(height: 26),
                    ]),
                  )),
                ),
                _setFoot(items.isEmpty ? null : items[idx]),
              ]),
            )),
          ),
        ),
      ]),
    );
  }

  Widget _inputPanel() {
    const titles = {
      'search': 'Search',
      'rename': 'Rename channel',
      'pin': 'Enter your PIN',
      'setpin': 'Choose a 4-digit PIN',
    };
    final isPin = _inputMode == 'pin' || _inputMode == 'setpin';
    final hint = const {
          'search': 'Channel or show name',
          'rename': 'New name (leave empty to restore)',
        }[_inputMode] ??
        '••••';
    return Positioned.fill(
      child: Stack(children: [
        Positioned.fill(child: GestureDetector(onTap: _closeInput, child: Container(color: const Color(0x330A1626)))),
        Positioned(
          right: 0,
          top: 0,
          bottom: 0,
          width: _asking ? 250 : 380,
          child: _softSide(Container(
            padding: const EdgeInsets.fromLTRB(0, 24, 0, 14),
            decoration: BoxDecoration(
              gradient: _sideGrad,
            ),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(30, 0, 30, 14),
                child: Text(titles[_inputMode] ?? '', style: ts(26, w: FontWeight.w800)),
              ),
              if (!_asking) Padding(
                padding: const EdgeInsets.symmetric(horizontal: 30),
                child: TextField(
                  controller: _inputCtl,
                  focusNode: _inputFocus,
                  autofocus: !_noKbd,
                  readOnly: _noKbd,
                  onTap: () {
                    if (_noKbd) setState(() => _noKbd = false);
                    _inputFocus.requestFocus();
                  },
                  obscureText: isPin,
                  maxLength: isPin ? 4 : null,
                  keyboardType: isPin ? TextInputType.number : TextInputType.text,
                  textInputAction: TextInputAction.done,
                  style: ts(20),
                  cursorColor: TP.orange,
                  onChanged: _onInputChanged,
                  onSubmitted: (_) => _submitInput(),
                  decoration: InputDecoration(
                    hintText: hint,
                    hintStyle: ts(18, c: _guideLook.about),
                    counterText: '',
                    prefixIcon: _inputMode == 'search' ? const Icon(Icons.search, color: TP.dim) : null,
                    suffixIcon: _inputMode == 'search' && _canListen
                        ? IconButton(icon: const Icon(Icons.mic_rounded, color: Colors.white), onPressed: _speak)
                        : null,
                    filled: true,
                    fillColor: _shade(.12),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide.none,
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: resIdx < 0 ? const BorderSide(color: Colors.white, width: 2.5) : BorderSide(color: _guideLook.tag.withValues(alpha: .7), width: 1.5),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Expanded(
                child: _asking
                    ? _askPanel()
                    : _inputMode != 'search'
                    ? const SizedBox.shrink()
                    : (_results.isEmpty
                        ? Padding(
                            padding: const EdgeInsets.fromLTRB(30, 10, 30, 0),
                            child: Text(
                              _inputCtl.text.trim().length < 2
                                  ? 'Type at least 2 letters. Searches channel names and shows on every channel.'
                                  : (app.fullGuideLoading ? 'Still loading the full TV guide… results will appear in a moment.' : 'Nothing found.'),
                              style: ts(18, c: const Color(0xFFD2D4D8), h: 1.35),
                            ),
                          )
                        : SingleChildScrollView(
                            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                              for (var i = 0; i < _results.length; i++)
                                LiftItem(
                                  key: i == resIdx ? _setFocusKey : null,
                                  focused: i == resIdx,
                                  fx: app.fx,
                                  padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 10),
                                  onTap: () => _openResult(_results[i]),
                                  child: Row(children: [
                                    ChannelBadge(ch: _results[i].ch, w: 48, h: 32, fontSize: 12),
                                    const SizedBox(width: 14),
                                    Expanded(
                                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                        Text(_results[i].title,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: ts(20, w: FontWeight.w700, c: i == resIdx ? TP.selText : TP.text)),
                                        Text(_results[i].sub,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: ts(16, c: i == resIdx ? TP.selSub : _guideLook.time)),
                                      ]),
                                    ),
                                  ]),
                                ),
                            ]),
                          )),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 10, 14, 4),
                child: SizedBox(
                  height: 34,
                  child: HintRow(gap: _asking ? 14 : 24, _inputMode == 'search'
                      ? const [
                          ClearHint('OK', 'Select'),
                          ClearHint('Back', 'Close'),
                        ]
                      : const [ClearHint('OK', 'Save'), ClearHint('Back', 'Cancel')]),
                ),
              ),
            ]),
          )),
        ),
      ]),
    );
  }

  Widget _askPanel() {
    Widget b(int i, IconData icon, String t) {
      final on = _askAt == i, ink = on ? const Color(0xFF1B2430) : Colors.white;
      return Padding(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 12),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () {
            setState(() => _askAt = i);
            _act('ok');
          },
          child: Container(
            constraints: const BoxConstraints(minHeight: 120),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: on ? Colors.white : const Color(0x14FFFFFF), borderRadius: BorderRadius.circular(18)),
            child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              Icon(icon, size: 36, color: ink),
              const SizedBox(height: 12),
              Text(t, maxLines: 3, textAlign: TextAlign.center, overflow: TextOverflow.ellipsis, style: ts(19, w: FontWeight.w600, c: ink)),
            ]),
          ),
        ),
      );
    }

    final words = _hearing.isNotEmpty && _hearing != 'ready';
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const SizedBox(height: 6),
      b(0, Icons.mic_rounded, !_listening ? 'Speak' : _hearing.isEmpty ? 'One moment…' : words ? '"$_hearing"' : 'Talk now'),
      b(1, Icons.keyboard_rounded, 'Type'),
      if (_heard.isNotEmpty)
        Padding(padding: const EdgeInsets.fromLTRB(26, 8, 26, 0), child: Text(_heard, style: ts(16.5, w: FontWeight.w500, c: Colors.white, h: 1.35))),
    ]);
  }

  Widget _dialog() => Positioned.fill(
        child: AskBox(
          surface: _sideGrad,
          title: _dlgTitle,
          sub: _dlgSub,
          options: _dlgList == null ? [_dlgNo, _dlgYes] : [for (final o in _dlgList!) o.$1],
          at: dlgIdx,
          onTap: (i) {
            setState(() => dlgIdx = i);
            _act('ok');
          },
        ),
      );

  // ---- couldn't load: finds out whose side it's on, and keeps trying by itself
  bool? _netOff; // null = still finding out
  int _againIn = 0;
  Timer? _againTimer;
  bool get _cantReach => (app.error ?? '').contains('reach');

  int _downSel = 0, _guideIn = 0;
  Timer? _backTimer;

  void _whyNot() {
    _againTimer?.cancel();
    _netOff = null;
    _guideIn = 0;
    if (app.error == null) return;
    _downSel = 0;
    if (_cantReach) {
      Future.wait([
        for (final h in const ['google.com', 'cloudflare.com'])
          InternetAddress.lookup(h).then((a) => a.isNotEmpty).timeout(const Duration(seconds: 5)).catchError((_) => false),
      ]).then((l) {
        if (mounted) setState(() => _netOff = !l.contains(true));
      });
    }
    // with a saved channel list, the message shows for a moment and then your guide opens
    _guideIn = app.hasSaved ? 10 : 0;
    _againIn = 15;
    if (!_cantReach && !app.hasSaved) return;
    _againTimer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted || app.error == null || app.offline) return t.cancel();
      if (area != Area.guide || _guideMenuOpen) return; // not while you're in Settings or the menu
      if (_updProg != null || _updSent) return; // nothing moves while an update is going in
      if (_guideIn > 0) {
        setState(() => _guideIn--);
        if (_guideIn == 0) _openSaved();
        return;
      }
      if (!_cantReach) return;
      setState(() => _againIn--);
      if (_againIn > 0) return;
      t.cancel();
      app.openAccount(app.active);
    });
  }

  Future<void> _openSaved() async {
    _guideIn = 0;
    if (!await app.openSaved()) return;
    if (!mounted) return;
    _toast('Your service is down. These are your saved channels.');
    // keeps checking quietly, and reloads once the service answers
    _backTimer?.cancel();
    _backTimer = Timer.periodic(const Duration(seconds: 45), (t) async {
      if (!mounted || !app.offline) return t.cancel();
      if (area != Area.guide) return;
      if (await app.reconnect() != null || !mounted || !app.offline) return;
      t.cancel();
      app.openAccount(app.active);
    });
  }

  List<int> get _downTiles => [0, if (app.hasSaved) 1, 2, 3];

  void _downPick(int i) {
    switch (i) {
      case 0:
        app.openAccount(app.active);
      case 1:
        if (app.hasSaved) _openSaved();
      case 2:
        _openGuideMenu();
      case 3:
        _openSettings();
    }
  }

  Widget _downScreen(String title, String about) {
    final tiles = [
      (Icons.refresh_rounded, 'Try again'),
      (Icons.view_list_rounded, 'Your guide'), // only when there's a saved channel list
      (Icons.menu_rounded, 'Menu'),
      (Icons.settings_outlined, 'Settings'),
    ];
    final next = _guideIn > 0
        ? 'Opening your guide in $_guideIn ${_guideIn == 1 ? 'second' : 'seconds'}'
        : _cantReach && _againIn > 0 ? 'Trying again in ${math.max(0, _againIn)} ${_againIn == 1 ? 'second' : 'seconds'}' : '';
    Widget tile(int i) {
      final on = i == _downSel;
      final ink = on ? const Color(0xFF1B2430) : Colors.white;
      return Expanded(
        child: GestureDetector(
          onTap: () => _downPick(i),
          child: Container(
            height: 230,
            decoration: BoxDecoration(color: on ? Colors.white : const Color(0x14FFFFFF), borderRadius: BorderRadius.circular(30)),
            child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              Icon(tiles[i].$1, size: 74, color: ink),
              const SizedBox(height: 22),
              Text(tiles[i].$2, style: ts(40, w: FontWeight.w700, c: ink)),
            ]),
          ),
        ),
      );
    }

    // drawn on a 1920 x 1080 sheet and stretched to the TV, so it fills any screen
    return FittedBox(
      child: SizedBox(
        width: 1920,
        height: 1080,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(120, 110, 120, 110),
          child: Column(children: [
            Expanded(
              child: Row(children: [
                Image.asset('assets/logo.png', width: 430),
                const SizedBox(width: 100),
                Expanded(
                  child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(title, maxLines: 2, style: ts(88, w: FontWeight.w700, c: Colors.white, h: 1.1)),
                    const SizedBox(height: 36),
                    Text(about, maxLines: 4, overflow: TextOverflow.ellipsis, style: ts(44, c: const Color(0xFFE4E7EC), h: 1.4)),
                    const SizedBox(height: 32),
                    Text(next, style: ts(36, w: FontWeight.w600, c: _gold)),
                  ]),
                ),
              ]),
            ),
            Row(children: [
              for (final i in _downTiles) ...[if (i != 0) const SizedBox(width: 36), tile(i)],
            ]),
          ]),
        ),
      ),
    );
  }

  Widget _loadingPanel() {
    final err = app.error;
    final name = app.acc?.name ?? 'your channels';
    if (err != null) {
      final (title, about) = !_cantReach
          ? ('Couldn\'t load your channels', err)
          : _netOff == null
              ? ('Couldn\'t load your channels', 'Finding out why.')
              : _netOff!
                  ? ('This device isn\'t online', 'Check your Wi-Fi or the internet box. Your channels come back by themselves once it\'s on.')
                  : ('Your TV service is down right now', 'Your internet is fine. $name isn\'t answering. We\'ll keep trying, and your channels come back by themselves.');
      return Positioned.fill(
        child: Container(
          decoration: BoxDecoration(gradient: _sideGrad),
          child: _downScreen(title, about),
        ),
      );
    }
    return Positioned.fill(
      child: Container(
        decoration: BoxDecoration(gradient: _panelGrad),
        alignment: Alignment.center,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Image.asset('assets/logo.png', width: 92),
          const SizedBox(height: 22),
          const SizedBox(width: 32, height: 32, child: CircularProgressIndicator(color: TP.orange, strokeWidth: 3)),
          const SizedBox(height: 18),
          Text('Loading your channels', style: ts(22, w: FontWeight.w700, c: Colors.white)),
          const SizedBox(height: 5),
          Text(app.acc?.name ?? '', style: ts(16, c: TameText.secondary)),
        ]),
      ),
    );
  }

  /// Little messages: one slim line at the bottom, in the middle. The button hints step aside for it.
  Widget _toastWidget() {
    final m = toast;
    final text = m?.replaceFirst(RegExp(r'^(●|▶|★|❚❚|♥|♡)\s*'), '');
    final panel = area == Area.settings && setPage != 'pictureFit' && setPage != 'remote' && setPage != 'crash';
    return NoteSpot(text, right: panel ? _setW * _panelK : 0, bottom: _isFull && osd ? 218 : 7);
  }
}
