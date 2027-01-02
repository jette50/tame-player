import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'tv_bridge.dart';
import 'widgets.dart' show tidyName;
import 'xtream.dart';

DateTime floor30(DateTime t) => DateTime(t.year, t.month, t.day, t.hour, t.minute < 30 ? 0 : 30);

String friendlyError(Object e) {
  if (e is XtreamException) return e.message;
  if (e is TimeoutException) return 'The server took too long to answer. Check the server address and your internet, then try again.';
  if (e is SocketException || e is http.ClientException || e is HandshakeException) {
    return 'Couldn\'t reach the server. Check the server address (including the :port) and that you\'re online.';
  }
  if (e is FormatException) return 'That server didn\'t answer like an Xtream Codes server. Check the address.';
  // never the error's own words: they can hold the address with the login in it
  return 'Something went wrong (${e.runtimeType}).';
}

/// Why signing in didn't work, in plain words, and which box to look at.
class SignInProblem {
  final String title, text;
  final String field; // server | user | none
  const SignInProblem(this.title, this.text, this.field);

  static const _checkAddress = 'Check the spelling. Many addresses also need a colon and a number at the end, like :8080.';

  static Future<SignInProblem> from(Object e) async {
    if (e is SignInProblem) return e;
    if (e is XtreamException) {
      final c = e.code;
      if (c == 0) {
        return const SignInProblem('The username or password is wrong', 'Your provider answered, but it didn\'t accept this login. Capital letters matter. Use Show password to check it.', 'user');
      }
      if (c == 401 || c == 403) {
        return SignInProblem('Your provider turned this login down', 'The username or password may be wrong, or your provider is blocking this box. ($c)', 'user');
      }
      if (c == 404) return SignInProblem('That server address isn\'t right', 'Something answered, but it isn\'t your TV service. $_checkAddress ($c)', 'server');
      return SignInProblem('Your provider is having trouble', 'Your login may be fine. Try again in a little while. ($c)', 'none');
    }
    if (e is FormatException) {
      return const SignInProblem('That server address isn\'t right', 'Something answered, but it isn\'t your TV service. $_checkAddress', 'server');
    }
    final said = '$e';
    final noName = said.contains('host lookup');
    if (e is TimeoutException || e is SocketException || e is http.ClientException || e is HandshakeException) {
      if (!await _online()) {
        return const SignInProblem('This box isn\'t connected to the internet', 'Check the Wi-Fi on this box, then try again.', 'none');
      }
      if (noName) return const SignInProblem('GateCity TV can\'t find that server address', _checkAddress, 'server');
      if (e is HandshakeException || said.contains('CERTIFICATE') || said.contains('HandshakeException')) {
        return const SignInProblem('The secure connection didn\'t work', 'Try the server address with http:// at the front instead of https://.', 'server');
      }
      return const SignInProblem('Your provider isn\'t answering', 'Your login may be fine. Try again in a little while. If it keeps happening, check the server address. Many need a colon and a number at the end, like :8080.', 'server');
    }
    return SignInProblem('Something went wrong', 'Take a picture of this and send it. (${e.runtimeType})', 'none');
  }

  static Future<bool> _online() async {
    for (final h in const ['google.com', 'cloudflare.com']) {
      try {
        if ((await InternetAddress.lookup(h).timeout(const Duration(seconds: 5))).isNotEmpty) return true;
      } catch (_) {}
    }
    return false;
  }
}

/// Settings for the made-up guide the screen tests use: kept in memory only, so nothing of yours changes.
class _MemPrefs implements SharedPreferences {
  final Map<String, Object> m = {};
  @override
  String? getString(String k) => m[k] as String?;
  @override
  bool? getBool(String k) => m[k] as bool?;
  @override
  int? getInt(String k) => m[k] as int?;
  @override
  List<String>? getStringList(String k) => m[k] as List<String>?;
  @override
  Set<String> getKeys() => m.keys.toSet();
  Future<bool> _put(String k, Object v) async {
    m[k] = v;
    return true;
  }

  @override
  Future<bool> setString(String k, String v) => _put(k, v);
  @override
  Future<bool> setBool(String k, bool v) => _put(k, v);
  @override
  Future<bool> setInt(String k, int v) => _put(k, v);
  @override
  Future<bool> setStringList(String k, List<String> v) => _put(k, v);
  @override
  Future<bool> remove(String k) async {
    m.remove(k);
    return true;
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

/// Everything the app knows: subscriptions, channels, guide, favorites and settings.
class AppState extends ChangeNotifier {
  static const _secure = FlutterSecureStorage();
  late SharedPreferences _prefs;

  bool ready = false, loading = false;
  String? error;

  /// The service is down and the guide is showing the channel list saved last time.
  bool offline = false;
  bool hasSaved = false;
  bool sample = false;

  AppState();

  /// Made-up channels for the screen tests. The app itself no longer offers them.
  @visibleForTesting
  factory AppState.sample(AppState from) {
    final mem = _MemPrefs();
    try {
      for (final k in from._prefs.getKeys()) {
        final v = k.startsWith('opt_') && k != 'opt_pin' ? from._prefs.getString(k) : null;
        if (v != null) mem.m[k] = v;
      }
    } catch (_) {} // not loaded (picture tests)
    final app = AppState()
      ..sample = true
      .._prefs = mem
      ..ready = true
      ..use24 = from.use24
      ..accounts = [Account(name: 'Sample guide', server: '', user: '', pass: '')]
      ..active = 0
      ..cats = const [ChannelGroup('news', 'News'), ChannelGroup('movies', 'Movies'), ChannelGroup('sports', 'Sports')];
    const names = [
      ('Morning Desk', 'news'), ('City Report', 'news'), ('World Tonight', 'news'), ('Weather Now', 'news'),
      ('Cinema One', 'movies'), ('Classic Reels', 'movies'), ('Family Films', 'movies'), ('After Hours', 'movies'),
      ('Arena', 'sports'), ('Fast Lane', 'sports'), ('Full Court', 'sports'), ('Outdoor Life', 'sports'),
    ];
    app.channels = [
      for (var i = 0; i < names.length; i++)
        Channel(id: i + 1, num: 101 + i, name: names[i].$1, catId: names[i].$2, hue: (i * 31) % 360, catchup: i % 4 == 0),
    ];
    app.byId = {for (final c in app.channels) c.id: c};
    app.catCounts = {'news': 4, 'movies': 4, 'sports': 4};
    app.favs = {1, 5, 2, 6, 10};
    app.watched = {5: 3600, 1: 2400, 10: 1800, 2: 900, 6: 600};
    app.resetRange();
    return app;
  }

  void _sampleShows() {
    const shows = {
      'news': ['Early Edition', 'The Briefing', 'Local Story', 'Evening Wrap'],
      'movies': ['After the Rain', 'The Long Road', 'Harbor Lights', 'One Summer'],
      'sports': ['Match Night', 'The Breakdown', 'Top Plays', 'Sideline'],
    };
    for (final c in channels) {
      var at = rangeStart;
      final l = <Program>[];
      for (var i = c.id; at.isBefore(rangeEnd); i++) {
        final end = at.add(Duration(minutes: const [30, 60, 90, 60][(i + c.id ~/ 3) % 4]));
        l.add(Program(at, end, shows[c.catId]![i % 4], 'A made-up show in the sample guide.'));
        at = end;
      }
      _epg[c.id] = l;
    }
  }

  List<Account> accounts = [];
  int active = -1;
  XtreamClient? client;
  AccountInfo? info;

  List<ChannelGroup> cats = [];
  List<Channel> channels = [];
  Map<int, Channel> byId = {};
  Map<String, int> catCounts = {};
  final Map<int, List<Program>> _epg = {};
  final Map<int, List<Program>> _placeholders = {};
  final Set<int> _pending = {};
  int _inFlight = 0;
  final List<int> _queue = [];

  /// The whole guide for every channel (downloaded in the background for search).
  Map<int, List<Program>> fullGuide = {};
  bool fullGuideLoading = false, fullGuideLoaded = false;
  Set<int> favs = {};
  List<int> favOrder = []; // favorites you numbered yourself, first to last
  Set<String> hiddenGroups = {};
  Set<int> hiddenCh = {};
  Map<int, String> renames = {};
  Set<String> lockedGroups = {};
  List<Map<String, dynamic>> reminders = []; // {ch, start, title}
  List<int> recent = [];
  Map<int, int> watched = {}; // seconds spent on each channel, so Favorites can lead with your regulars
  int? lastChannelId;
  bool use24 = false;
  final String fx = 'full'; // what you're on always pops out

  DateTime rangeStart = DateTime.now(), rangeEnd = DateTime.now();

  Account? get acc => (active >= 0 && active < accounts.length) ? accounts[active] : null;

  Future<void> load() async {
    _prefs = await SharedPreferences.getInstance();
    use24 = _prefs.getBool('use24') ?? false;
    try {
      final raw = await _secure.read(key: 'accounts');
      if (raw != null) {
        accounts = [
          for (final e in jsonDecode(raw) as List) Account.fromJson(Map<String, dynamic>.from(e as Map)),
        ];
      }
    } catch (_) {}
    active = _prefs.getInt('active') ?? 0;
    if (active >= accounts.length) active = accounts.isEmpty ? -1 : 0;
    ready = true;
    notifyListeners();
    if (acc != null) await openAccount(active);
  }

  Future<void> _saveAccounts() async {
    if (sample) return;
    final v = jsonEncode([for (final a in accounts) a.toJson()]);
    try {
      await _secure.write(key: 'accounts', value: v);
    } catch (_) {
      // the box's safe can't be opened (it was copied from another box): empty it and start a new one
      try {
        await _secure.deleteAll();
        await _secure.write(key: 'accounts', value: v);
      } catch (_) {
        throw const SignInProblem('This box couldn\'t save your login', 'Restart the box, then try again.', 'none');
      }
    }
  }

  /// Tries a login. Gives back the account with the address that worked, or throws the reason.
  Future<Account> _try(Account a) async {
    Future<void> check(Account x) async {
      final i = await XtreamClient(x).login();
      if (i.status == 'expired') throw const SignInProblem('Your subscription has expired', 'Renew it with your provider, then sign in again.', 'none');
      if (i.status == 'banned' || i.status == 'disabled') {
        throw const SignInProblem('Your provider turned this subscription off', 'You\'ll need to ask them about it.', 'none');
      }
    }

    try {
      await check(a);
      return a;
    } catch (e) {
      // the second address is enough to get you in
      if (a.alt.isNotEmpty) {
        try {
          await check(a.swapped);
          return a;
        } catch (_) {}
      }
      throw await SignInProblem.from(e);
    }
  }

  void resetRange() {
    final n = floor30(DateTime.now());
    rangeStart = n.subtract(const Duration(hours: 4));
    final days = int.tryParse(_prefs.getString('opt_days') ?? '2') ?? 2;
    rangeEnd = n.add(Duration(hours: 24 * days));
    _epg.clear();
    _placeholders.clear();
    if (sample) _sampleShows();
  }

  /// Signs in to subscription [i] and loads its groups and channels.
  Future<void> openAccount(int i) async {
    if (sample || i < 0 || i >= accounts.length) return;
    offline = false;
    hasSaved = false;
    active = i;
    await _prefs.setInt('active', i);
    final a = accounts[i];
    client = XtreamClient(a);
    loading = true;
    error = null;
    cats = [];
    channels = [];
    byId = {};
    catCounts = {};
    _pending.clear();
    _queue.clear();
    resetRange();
    notifyListeners();
    try {
      await _signIn(a);
      final results = await Future.wait([client!.categories(), client!.channels()]);
      cats = results[0] as List<ChannelGroup>;
      final ch = results[1] as List<Channel>;
      byId = {for (final c in ch) c.id: c};
      await followByName(a, cats, ch);
      _takeLineup(a, ch);
      channels = ch;
      loadedAt = DateTime.now();
      unawaited(_saveLineup(a, cats, ch));
      fullGuide = {};
      fullGuideLoaded = false;
      Future.delayed(const Duration(seconds: 8), loadFullGuide);
      vodCats.clear();
      vodLists.clear();
      vodAll.clear();
      _vodLoading.clear();
      Future.delayed(const Duration(seconds: 20), preloadVod);
    } catch (e) {
      error = friendlyError(e);
      try {
        hasSaved = (await (await _lineupFile(a))?.exists()) ?? false;
      } catch (_) {}
    }
    loading = false;
    notifyListeners();
  }

  /// When the channel list last came from the provider.
  DateTime? loadedAt;

  /// Gets new channels and playlists without clearing the screen or signing you out.
  /// False (and nothing changes) when the provider doesn't answer.
  Future<bool> quietRefresh() async {
    final a = acc;
    if (a == null || sample || loading || offline || error != null) return false;
    try {
      await _signIn(a);
      final results = await Future.wait([client!.categories(), client!.channels()]);
      final groups = results[0] as List<ChannelGroup>;
      final ch = results[1] as List<Channel>;
      if (ch.isEmpty || acc?.key != a.key || loading) return false;
      await followByName(a, groups, ch);
      cats = groups;
      byId = {for (final c in ch) c.id: c};
      _takeLineup(a, ch);
      channels = ch;
      loadedAt = DateTime.now();
      unawaited(_saveLineup(a, groups, ch));
      fullGuide = {};
      fullGuideLoaded = false;
      Future.delayed(const Duration(seconds: 8), loadFullGuide);
      refreshGuide();
      return true;
    } catch (_) {
      return false;
    }
  }

  /// A provider that rebuilds its service can give every channel a new number. Favorites, hidden
  /// channels, locks and the rest are remembered by name as well, and moved to the new numbers.
  /// Anything that hasn't come back yet is set aside until it does.
  @visibleForTesting
  Future<void> followByName(Account a, List<ChannelGroup> groups, List<Channel> ch) async {
    if (ch.isEmpty) return;
    final k = a.key;
    Map<String, String> names(String key) {
      try {
        return {for (final e in (jsonDecode(_prefs.getString(key) ?? '{}') as Map).entries) '${e.key}': '${e.value}'};
      } catch (_) {
        return {};
      }
    }

    final chNames = names('names_$k'), grNames = names('groupnames_$k');
    // the first time: the names come from the list saved before this one
    final saved = <String, String>{}, savedGroups = <String, String>{};
    try {
      final f = await _lineupFile(a);
      if (f != null && await f.exists()) {
        final j = jsonDecode(await f.readAsString()) as Map;
        for (final c in j['ch'] as List) {
          saved['${c[0]}'] = '${c[2]}';
        }
        for (final c in j['cats'] as List) {
          savedGroups['${c[0]}'] = '${c[1]}';
        }
      }
    } catch (_) {}

    List<String> list(String key) => _prefs.getStringList(key) ?? const <String>[];
    Object? json(String key, Object empty) {
      try {
        return jsonDecode(_prefs.getString(key) ?? '') ?? empty;
      } catch (_) {
        return empty;
      }
    }

    final renames = json('renames_$k', {}) as Map;
    final reminders = json('reminders_$k', []) as List;
    final watched = [for (final x in list('watched_$k')) x.split(':')];
    final last = _prefs.getInt('last_$k');
    final used = <String>{
      for (final key in ['favs_$k', 'favorder_$k', 'hiddench_$k', 'recent_$k']) ...list(key),
      for (final w in watched) w.first,
      for (final key in renames.keys) '$key',
      for (final r in reminders) '${(r as Map)['ch']}',
      if (last != null) '$last',
    };

    // one rule for channels and playlists: old number -> number to use from now on
    Map<String, String> moves(Set<String> ids, Map<String, String> known, Map<String, String> before, Map<String, String> now) {
      final byName = <String, String>{};
      now.forEach((id, n) => byName.putIfAbsent(n.toLowerCase(), () => id));
      for (final id in ids) {
        final n = known[id] ?? before[id];
        if (n != null) known[id] = n;
      }
      var same = 0, other = 0, moved = 0;
      for (final id in ids) {
        final n = known[id]?.toLowerCase();
        if (n == null) continue;
        if (now[id]?.toLowerCase() == n) {
          same++;
        } else {
          if (now.containsKey(id)) other++;
          if (byName.containsKey(n)) moved++;
        }
      }
      // renumbered, or only a few names tidied up by the provider?
      final rebuilt = moved > 0 || other > same;
      final out = <String, String>{}, kept = <String, String>{};
      var spare = DateTime.now().microsecondsSinceEpoch;
      for (final id in ids) {
        final n = known[id];
        var to = id;
        if (n != null && now[id]?.toLowerCase() != n.toLowerCase()) {
          final hit = byName[n.toLowerCase()];
          if (hit != null) {
            to = hit;
          } else if (rebuilt && now.containsKey(id)) {
            to = '${-(spare++)}'; // its old number belongs to a different channel now
          }
        }
        out[id] = to;
        final name = to == id && !rebuilt ? (now[id] ?? n) : (n ?? now[to]);
        if (name != null) kept[to] = name;
      }
      known
        ..clear()
        ..addAll(kept);
      return out;
    }

    final to = moves(used, chNames, saved, {for (final c in ch) '${c.id}': c.name});
    String m(String id) => to[id] ?? id;
    for (final key in ['favs_$k', 'favorder_$k', 'hiddench_$k', 'recent_$k']) {
      if (_prefs.containsKey(key)) await _prefs.setStringList(key, [for (final x in list(key)) m(x)]);
    }
    if (watched.isNotEmpty) {
      await _prefs.setStringList('watched_$k', [for (final w in watched) '${m(w.first)}:${w.last}']);
    }
    if (renames.isNotEmpty) {
      await _prefs.setString('renames_$k', jsonEncode({for (final e in renames.entries) m('${e.key}'): e.value}));
    }
    if (reminders.isNotEmpty) {
      await _prefs.setString('reminders_$k',
          jsonEncode([for (final r in reminders) {...r as Map, 'ch': int.parse(m('${r['ch']}'))}]));
    }
    if (last != null) await _prefs.setInt('last_$k', int.parse(m('$last')));
    await _prefs.setString('names_$k', jsonEncode(chNames));

    final usedGroups = <String>{...list('hidden_$k'), ...list('locks_$k')};
    final toGroup = moves(usedGroups, grNames, savedGroups, {for (final c in groups) c.id: c.name});
    for (final key in ['hidden_$k', 'locks_$k']) {
      if (_prefs.containsKey(key)) await _prefs.setStringList(key, [for (final x in list(key)) toGroup[x] ?? x]);
    }
    await _prefs.setString('groupnames_$k', jsonEncode(grNames));
  }

  /// Counts the groups and brings back everything you set up for this subscription.
  void _takeLineup(Account a, List<Channel> ch) {
    final counts = <String, int>{};
    for (final c in ch) {
      counts[c.catId] = (counts[c.catId] ?? 0) + 1;
    }
    catCounts = counts;
    favs = {for (final s in _prefs.getStringList('favs_${a.key}') ?? const <String>[]) int.tryParse(s) ?? -1}..remove(-1);
    favOrder = [for (final x in _prefs.getStringList('favorder_${a.key}') ?? const <String>[]) int.tryParse(x) ?? -1]..removeWhere((x) => !favs.contains(x));
    lastChannelId = _prefs.getInt('last_${a.key}');
    watched = {};
    for (final x in _prefs.getStringList('watched_${a.key}') ?? const <String>[]) {
      final at = x.split(':');
      final id = int.tryParse(at.first), secs = int.tryParse(at.last);
      if (id != null && secs != null) watched[id] = secs;
    }
    recent = [for (final x in _prefs.getStringList('recent_${a.key}') ?? const <String>[]) int.tryParse(x) ?? -1]..remove(-1);
    hiddenGroups = (_prefs.getStringList('hidden_${a.key}') ?? const <String>[]).toSet();
    hiddenCh = {for (final x in _prefs.getStringList('hiddench_${a.key}') ?? const <String>[]) int.tryParse(x) ?? -1}..remove(-1);
    lockedGroups = (_prefs.getStringList('locks_${a.key}') ?? const <String>[]).toSet();
    try {
      reminders = [
        for (final r in jsonDecode(_prefs.getString('reminders_${a.key}') ?? '[]') as List) Map<String, dynamic>.from(r as Map),
      ];
    } catch (_) {
      reminders = [];
    }
    renames = {};
    try {
      final raw = _prefs.getString('renames_${a.key}');
      if (raw != null) {
        (jsonDecode(raw) as Map).forEach((k, v) {
          final id = int.tryParse('$k');
          if (id != null) renames[id] = '$v';
        });
      }
    } catch (_) {}
  }

  /// Where the channel list is saved. The login is never part of it.
  static Future<String?> Function() lineupDir = () async {
    if (Platform.isAndroid) return TvBridge.cacheDir();
    final d = Platform.environment['APPDATA'];
    return d == null ? null : '$d/TamePlayer';
  };

  Future<File?> _lineupFile(Account a) async {
    final d = await lineupDir();
    if (d == null) return null;
    return File('$d/lineup_${a.key.replaceAll(RegExp(r'[^A-Za-z0-9]+'), '_')}.json');
  }

  Future<void> _saveLineup(Account a, List<ChannelGroup> groups, List<Channel> ch) async {
    if (ch.isEmpty) return;
    try {
      final f = await _lineupFile(a);
      if (f == null) return;
      await f.parent.create(recursive: true);
      await f.writeAsString(jsonEncode({
        'cats': [for (final c in groups) [c.id, c.name]],
        // logos are left out: their addresses can hold the login
        'ch': [for (final c in ch) [c.id, c.num, c.name, c.catId, c.hue, c.catchup, c.epgId]],
      }));
    } catch (_) {}
  }

  /// Opens the guide from the saved list while the service is down. False if there isn't one.
  Future<bool> openSaved() async {
    final a = acc;
    if (a == null || error == null || offline) return false;
    try {
      final f = await _lineupFile(a);
      if (f == null || !await f.exists()) return false;
      final j = jsonDecode(await f.readAsString()) as Map;
      final ch = [
        for (final c in j['ch'] as List)
          Channel(id: c[0] as int, num: c[1] as int, name: c[2] as String, catId: c[3] as String, hue: c[4] as int, catchup: c[5] as bool, epgId: c[6] as String),
      ];
      if (ch.isEmpty || acc?.key != a.key || error == null) return false;
      cats = [for (final c in j['cats'] as List) ChannelGroup(c[0] as String, c[1] as String)];
      _takeLineup(a, ch);
      offline = true;
      channels = ch;
      notifyListeners();
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Signs in. When the first address doesn't answer, the second one gets a try and is used from then on.
  Future<void> _signIn(Account a) async {
    client = XtreamClient(a);
    try {
      info = await client!.login();
    } catch (e) {
      if (a.alt.isEmpty) rethrow;
      final other = XtreamClient(a.swapped);
      try {
        info = await other.login();
      } catch (_) {
        throw e; // neither answered
      }
      client = other;
    }
  }

  /// A fresh connection to the same service. Null when it worked.
  Future<String?> reconnect() async {
    final a = acc;
    if (a == null || sample) return 'No subscription yet';
    try {
      await _signIn(a);
      _pending.clear();
      _queue.clear();
      notifyListeners();
      return null;
    } catch (e) {
      return friendlyError(e);
    }
  }

  // ---------------------------------------------------------------- backup: everything you set up, never the login

  static const _boxOnly = {'opt_backupat', 'opt_ua', 'opt_pin'};

  Map<String, dynamic> _chRef(int id) {
    final c = byId[id];
    return {'id': id, if (c != null) 'n': c.name, if (c != null) 'c': c.num};
  }

  void addWatched(int id, int seconds) {
    watched[id] = (watched[id] ?? 0) + seconds;
    _saveWatched();
  }

  void _saveWatched() {
    final a = acc;
    if (a != null) _prefs.setStringList('watched_${a.key}', [for (final e in watched.entries) '${e.key}:${e.value}']);
  }

  /// The same channels with the ones you watch the most first. Ties keep the order they came in.
  List<Channel> mostWatchedFirst(List<Channel> l) {
    final at = [for (var i = 0; i < l.length; i++) i]
      ..sort((a, b) {
        final by = (watched[l[b].id] ?? 0).compareTo(watched[l[a].id] ?? 0);
        return by != 0 ? by : a.compareTo(b);
      });
    return [for (final i in at) l[i]];
  }

  String exportBackup() {
    final k = acc?.key;
    return jsonEncode({
      'tame': 1,
      'at': DateTime.now().millisecondsSinceEpoch,
      'favs': [for (final id in favs) _chRef(id)],
      'order': [for (final id in favOrder) _chRef(id)],
      'watched': [for (final e in watched.entries) {..._chRef(e.key), 's': e.value}],
      'hiddenCh': [for (final id in hiddenCh) _chRef(id)],
      'renames': [for (final e in renames.entries) {..._chRef(e.key), 'to': e.value}],
      'reminders': [for (final r in reminders) {...r, 'ref': _chRef(r['ch'] as int)}],
      'groups': [for (final c in cats) if (hiddenGroups.contains(c.id)) c.name],
      'locks': [for (final c in cats) if (lockedGroups.contains(c.id)) c.name],
      for (final w in ['mylist', 'watching'])
        for (final s in ['m', 's']) '${w}_$s': _prefs.getString('${w}_${s}_$k') ?? '[]',
      'pos': {for (final x in _prefs.getKeys()) if (x.startsWith('pos_${k}_')) x.substring('pos_${k}_'.length): _prefs.getInt(x)},
      'opts': {for (final x in _prefs.getKeys()) if (x.startsWith('opt_') && !x.startsWith('opt_lastcat') && !_boxOnly.contains(x)) x: _prefs.getString(x)},
      'use24': use24,
    });
  }

  Map? _backup(String text) {
    try {
      final j = jsonDecode(text);
      return j is Map && j['tame'] == 1 ? j : null;
    } catch (_) {
      return null;
    }
  }

  String? backupDate(String text) {
    final at = _backup(text)?['at'];
    if (at is! int) return null;
    final t = DateTime.fromMillisecondsSinceEpoch(at);
    return '${t.month}/${t.day}/${t.year}';
  }

  /// Puts a backup back. Channels are found by name first, so it also works after you change providers.
  /// Returns how many channels aren't there anymore.
  int importBackup(String text) {
    final j = _backup(text), a = acc;
    if (j == null || a == null) return 0;
    final byName = <String, int>{}, byNum = <int, int>{};
    for (final c in channels) {
      byName.putIfAbsent(c.name.toLowerCase(), () => c.id);
      byNum[c.num] = c.id;
    }
    final lost = <Object?>{};
    int? find(Object? r) {
      if (r is! Map) return null;
      final id = r['id'] as int?, n = (r['n'] as String?)?.toLowerCase();
      if (n == null) return byId.containsKey(id) ? id : null;
      if (byId[id]?.name.toLowerCase() == n) return id;
      final hit = byName[n];
      if (hit == null) lost.add(n);
      return hit;
    }

    List<int> ids(String k) => [for (final r in j[k] as List? ?? const []) if (find(r) case final id?) id];
    favs = ids('favs').toSet();
    favOrder = ids('order');
    if (j['watched'] is List) {
      watched = {for (final r in j['watched'] as List) if (find(r) case final id?) id: (r['s'] as num).toInt()};
      _saveWatched();
    }
    hiddenCh = ids('hiddenCh').toSet();
    renames = {for (final r in j['renames'] as List? ?? const []) if (find(r) case final id?) id: '${r['to']}'};
    reminders = [
      for (final r in j['reminders'] as List? ?? const [])
        if (find(r['ref']) case final id?) {'ch': id, 'start': r['start'], 'title': r['title'], if (r['snooze'] == true) 'snooze': true},
    ];
    Set<String> groups(String k) {
      final names = {for (final n in j[k] as List? ?? const []) '$n'};
      return {for (final c in cats) if (names.contains(c.name)) c.id};
    }

    hiddenGroups = groups('groups');
    lockedGroups = groups('locks');
    final k = a.key;
    _prefs.setStringList('favs_$k', [for (final x in favs) '$x']);
    _prefs.setStringList('favorder_$k', [for (final x in favOrder) '$x']);
    _prefs.setStringList('hiddench_$k', [for (final x in hiddenCh) '$x']);
    _prefs.setStringList('hidden_$k', hiddenGroups.toList());
    _prefs.setStringList('locks_$k', lockedGroups.toList());
    _prefs.setString('renames_$k', jsonEncode({for (final e in renames.entries) '${e.key}': e.value}));
    _prefs.setString('reminders_$k', jsonEncode(reminders));
    for (final w in ['mylist_m', 'mylist_s', 'watching_m', 'watching_s']) {
      if (j[w] is String) _prefs.setString('${w}_$k', j[w] as String);
    }
    (j['pos'] as Map? ?? const {}).forEach((x, v) {
      if (v is int) _prefs.setInt('pos_${k}_$x', v);
    });
    (j['opts'] as Map? ?? const {}).forEach((x, v) {
      if ('$x'.startsWith('opt_') && v is String && !_boxOnly.contains('$x')) _prefs.setString('$x', v);
    });
    if (j['use24'] is bool) setUse24(j['use24'] as bool);
    notifyListeners();
    return lost.length;
  }

  /// Tests a new subscription and adds it. Returns an error message, or null if it worked.
  /// Null when it worked, otherwise why it didn't.
  Future<SignInProblem?> addAccount(Account a) async {
    if (sample) return const SignInProblem('This is the sample guide', 'Leave it to change your TV service.', 'none');
    final before = [...accounts];
    try {
      await _try(a);
      final id = returningId(_signedOut, a, inUse: {for (final x in accounts) x.key});
      if (id != null) a = Account(id: id, name: a.name, server: a.server, user: a.user, pass: a.pass, alt: a.alt);
      accounts.removeWhere((x) => x.key == a.key);
      accounts.add(a);
      await _saveAccounts();
    } catch (e) {
      accounts = before;
      return SignInProblem.from(e);
    }
    await openAccount(accounts.length - 1);
    return null;
  }

  /// Changes the server/username/password of subscription [i], keeping all its settings.
  Future<SignInProblem?> updateAccount(int i, Account a) async {
    if (sample) return const SignInProblem('This is the sample guide', 'Leave it to change your TV service.', 'none');
    if (i < 0 || i >= accounts.length) return const SignInProblem('That subscription is gone', 'Add it again in Settings.', 'none');
    final before = [...accounts];
    try {
      await _try(a);
      accounts[i] = Account(id: accounts[i].id, name: a.name, server: a.server, user: a.user, pass: a.pass, alt: a.alt);
      await _saveAccounts();
    } catch (e) {
      accounts = before;
      return SignInProblem.from(e);
    }
    await openAccount(i);
    return null;
  }

  List<Map<String, dynamic>> get _signedOut {
    try {
      return [for (final m in jsonDecode(_prefs.getString('signedout') ?? '[]') as List) Map<String, dynamic>.from(m as Map)];
    } catch (_) {
      return [];
    }
  }

  /// A login that was signed out and is coming back gets its old favorites and settings,
  /// also when the provider's address was changed in between.
  static String? returningId(List<Map<String, dynamic>> signedOut, Account a, {Set<String> inUse = const {}}) {
    final mine = [for (final m in signedOut) if (m['user'] == a.user && !inUse.contains('${m['id']}')) m];
    final here = {a.server.toLowerCase(), if (a.alt.isNotEmpty) a.alt.toLowerCase()};
    for (final m in mine.reversed) {
      if (here.contains('${m['server']}'.toLowerCase()) || here.contains('${m['alt']}'.toLowerCase())) return '${m['id']}';
    }
    // same username, new address: only when there is no doubt which one it was
    return mine.length == 1 ? '${mine.first['id']}' : null;
  }

  Future<void> removeActive() async {
    if (sample || acc == null) return;
    // remember which saved favorites and settings were this login's (never the password)
    final gone = accounts.removeAt(active);
    await _prefs.setString('signedout', jsonEncode([
      for (final m in _signedOut) if (m['id'] != gone.id) m,
      {'id': gone.id, 'server': gone.server, 'alt': gone.alt, 'user': gone.user},
    ]));
    await _saveAccounts();
    if (accounts.isEmpty) {
      active = -1;
      client = null;
      channels = [];
      cats = [];
      notifyListeners();
    } else {
      await openAccount(0);
    }
  }

  // ---------------- simple saved options ----------------
  String opt(String key, String def) {
    final v = _prefs.getString('opt_$key') ?? def;
    // 'Any' language is no longer offered: anyone who had it gets the usual choice
    return key == 'alang' && v.isEmpty ? def : v;
  }
  /// What you were doing last, so the page about a crash can say it. Never an address or a login.
  void did(String what) {
    if (what == _didNow) return;
    _didNow = what;
    _prefs.setString('did', what);
  }

  String _didNow = '';
  late final String didBefore = _prefs.getString('did') ?? '';

  /// Remembered without redrawing anything.
  void keepQuiet(String key, String v) => _prefs.setString('opt_$key', v);

  void setOpt(String key, String v) {
    _prefs.setString('opt_$key', v);
    if (key == 'shift' || key == 'days') {
      resetRange();
      _pending.clear();
      _queue.clear();
    }
    notifyListeners();
  }

  // resume positions for movies and episodes (seconds)
  int vodPos(String key) => _prefs.getInt('pos_${acc?.key}_$key') ?? 0;
  void setVodPos(String key, int seconds) => _prefs.setInt('pos_${acc?.key}_$key', seconds);

  int get shiftHours => int.tryParse(opt('shift', '0')) ?? 0;

  void refreshGuide() {
    resetRange();
    _pending.clear();
    _queue.clear();
    notifyListeners();
  }

  void setFavOrder(List<int> l) {
    favOrder = l;
    final a = acc;
    if (a != null) _prefs.setStringList('favorder_${a.key}', [for (final x in l) '$x']);
    notifyListeners();
  }

  void clearFavs() {
    favs.clear();
    setFavOrder([]);
    final a = acc;
    if (a != null) _prefs.setStringList('favs_${a.key}', const []);
    notifyListeners();
  }

  String nameOf(Channel c) => renames[c.id] ?? tidyName(c.name);

  void rename(int id, String name) {
    final n = name.trim();
    if (n.isEmpty) {
      renames.remove(id);
    } else {
      renames[id] = n;
    }
    final a = acc;
    if (a != null) _prefs.setString('renames_${a.key}', jsonEncode({for (final e in renames.entries) '${e.key}': e.value}));
    notifyListeners();
  }

  /// Favorites or hides (or undoes) a whole batch of channels in one go.
  void setMany(List<Channel> chs, bool on, {required bool hide}) {
    final set = hide ? hiddenCh : favs;
    for (final c in chs) {
      on ? set.add(c.id) : set.remove(c.id);
    }
    final a = acc;
    if (a != null) _prefs.setStringList('${hide ? 'hiddench' : 'favs'}_${a.key}', [for (final x in set) '$x']);
    notifyListeners();
  }

  void setAllGroups(bool shown) {
    hiddenGroups = shown ? {} : {for (final c in cats) c.id};
    final a = acc;
    if (a != null) _prefs.setStringList('hidden_${a.key}', hiddenGroups.toList());
    notifyListeners();
  }

  void toggleHiddenCh(int id) {
    if (!hiddenCh.remove(id)) hiddenCh.add(id);
    final a = acc;
    if (a != null) _prefs.setStringList('hiddench_${a.key}', [for (final x in hiddenCh) '$x']);
    notifyListeners();
  }

  void toggleLock(String groupId) {
    if (!lockedGroups.remove(groupId)) lockedGroups.add(groupId);
    final a = acc;
    if (a != null) _prefs.setStringList('locks_${a.key}', lockedGroups.toList());
    notifyListeners();
  }

  bool hasReminder(Channel c, Program p) =>
      reminders.any((r) => r['ch'] == c.id && r['start'] == p.start.millisecondsSinceEpoch);

  void toggleReminder(Channel c, Program p, {int lead = 1}) {
    final ms = p.start.millisecondsSinceEpoch;
    final before = reminders.length;
    reminders.removeWhere((r) => r['ch'] == c.id && r['start'] == ms);
    if (reminders.length == before) reminders.add({'ch': c.id, 'start': ms, 'title': p.title, 'lead': lead});
    _saveReminders();
  }

  /// Reminders that are due, each as early as you asked for (removed once handed out).
  List<Map<String, dynamic>> dueReminders() {
    final now = DateTime.now().millisecondsSinceEpoch;
    // a snoozed one comes back right on time, not early
    bool isDue(Map<String, dynamic> r) => (r['start'] as int) <= now + (r['snooze'] == true ? 0 : ((r['lead'] as int?) ?? 1) * 60000);
    final due = reminders.where(isDue).toList();
    if (due.isNotEmpty) {
      reminders.removeWhere(isDue);
      _saveReminders();
    }
    return due.where((r) => (r['start'] as int) > now - 10 * 60000).toList(); // skip very old ones
  }

  void snoozeReminder(int ch, String title, int minutes) {
    final at = DateTime.now().add(Duration(minutes: minutes)).millisecondsSinceEpoch;
    reminders.add({'ch': ch, 'start': at, 'title': title, 'snooze': true});
    _saveReminders();
  }

  void removeReminderAt(int i) {
    if (i >= 0 && i < reminders.length) reminders.removeAt(i);
    _saveReminders();
  }

  void _saveReminders() {
    final a = acc;
    if (a != null) _prefs.setString('reminders_${a.key}', jsonEncode(reminders));
    notifyListeners();
  }

  bool isLocked(Channel c) => opt('pin', '').isNotEmpty && lockedGroups.contains(c.catId);

  Map<int, List<Program>> get loadedEpg => _epg;

  List<ChannelGroup> get visibleCats => cats.where((c) => !hiddenGroups.contains(c.id)).toList();

  void toggleHidden(String groupId) {
    if (!hiddenGroups.remove(groupId)) hiddenGroups.add(groupId);
    final a = acc;
    if (a != null) _prefs.setStringList('hidden_${a.key}', hiddenGroups.toList());
    notifyListeners();
  }

  (int, int, int)? _catchupKey;
  int _catchupCount = 0;

  int countFor(ChannelGroup c) {
    if (c.id == '__all') {
      if (hiddenGroups.isEmpty) return channels.length;
      return channels.where((x) => !hiddenGroups.contains(x.catId)).length;
    }
    if (c.id == '__fav') return channels.where((x) => favs.contains(x.id)).length;
    if (c.id == '__recent') return recent.where((id) => byId.containsKey(id)).length;
    if (c.id == '__catchup') {
      // counted once, not on every button press: big channel lists made the side panel slow
      final key = (identityHashCode(channels), Object.hashAllUnordered(hiddenGroups), Object.hashAllUnordered(hiddenCh));
      if (key != _catchupKey) {
        _catchupKey = key;
        _catchupCount = _listFor(c).length;
      }
      return _catchupCount;
    }
    return catCounts[c.id] ?? 0;
  }

  List<Channel> listFor(ChannelGroup c) {
    final l = _listFor(c);
    if (c.id == '__recent') return l;
    if (c.id == '__fav' && favOrder.isNotEmpty) {
      // your own order first, the rest after it
      final set = favOrder.toSet();
      return [
        for (final id in favOrder) if (byId[id] != null && favs.contains(id)) byId[id]!,
        ..._sorted([for (final x in l) if (!set.contains(x.id)) x]),
      ];
    }
    return _sorted(l);
  }

  List<Channel> _sorted(List<Channel> l) {
    final sort = opt('sort', 'provider');
    if (sort == 'az') {
      return [...l]..sort((a, b) => nameOf(a).toLowerCase().compareTo(nameOf(b).toLowerCase()));
    }
    // "By number" (the usual setting) really is by number, not the order the provider happens to send
    for (var i = 1; i < l.length; i++) {
      if (l[i - 1].num > l[i].num) return [...l]..sort((a, b) => a.num.compareTo(b.num));
    }
    return l; // already in order: big lists aren't sorted again on every press
  }

  /// Hiding a playlist never hides your favorites in it, in search either.
  bool leftOutOfSearch(Channel c) => hiddenCh.contains(c.id) || (hiddenGroups.contains(c.catId) && !favs.contains(c.id));

  List<Channel> _listFor(ChannelGroup c) {
    if (c.id == '__all') {
      if (hiddenGroups.isEmpty && hiddenCh.isEmpty) return channels;
      return channels.where((x) => !hiddenGroups.contains(x.catId) && !hiddenCh.contains(x.id)).toList();
    }
    if (c.id == '__fav') return channels.where((x) => favs.contains(x.id)).toList();
    if (c.id == '__recent') return [for (final id in recent) if (byId[id] != null && !hiddenCh.contains(id)) byId[id]!];
    // every channel the provider keeps earlier shows for, gathered in one place
    if (c.id == '__catchup') {
      return channels.where((x) => x.catchup && !hiddenGroups.contains(x.catId) && !hiddenCh.contains(x.id)).toList();
    }
    return channels.where((x) => x.catId == c.id && !hiddenCh.contains(x.id)).toList();
  }

  void toggleFav(int id) {
    if (favs.remove(id)) {
      if (favOrder.contains(id)) setFavOrder([for (final x in favOrder) if (x != id) x]);
    } else {
      favs.add(id);
    }
    final a = acc;
    if (a != null) _prefs.setStringList('favs_${a.key}', [for (final f in favs) '$f']);
    notifyListeners();
  }

  void setLast(int id) {
    lastChannelId = id;
    recent.remove(id);
    recent.insert(0, id);
    if (recent.length > 15) recent = recent.sublist(0, 15); // the shelf shows the newest five
    final a = acc;
    if (a != null) {
      _prefs.setInt('last_${a.key}', id);
      _prefs.setStringList('recent_${a.key}', [for (final x in recent) '$x']);
    }
  }

  void clearRecent() {
    recent = [];
    final a = acc;
    if (a != null) _prefs.setStringList('recent_${a.key}', const []);
    notifyListeners();
  }

  void setUse24(bool v) {
    use24 = v;
    _prefs.setBool('use24', v);
    notifyListeners();
  }

  /// Downloads the provider's complete guide once, so search covers every channel and group.
  // ---------------------------------------------------------------- movies & shows, fetched once in the background
  final Map<bool, List<ChannelGroup>> vodCats = {};
  final Map<String, List<VodItem>> vodLists = {}; // "series:catId" -> items
  final Map<bool, List<VodItem>> vodAll = {}; // every movie / every show
  final Map<bool, Future<void>> _vodLoading = {};

  // My List and Continue Watching, kept per subscription
  String _vk(String what, bool series) => '${what}_${series ? 's' : 'm'}_${acc?.key}';
  List<VodItem> _vread(String what, bool series) {
    try {
      return [for (final j in jsonDecode(_prefs.getString(_vk(what, series)) ?? '[]') as List) VodItem.fromJson(j as Map, series)];
    } catch (_) {
      return [];
    }
  }

  void _vwrite(String what, bool series, List<VodItem> l) => _prefs.setString(_vk(what, series), jsonEncode([for (final v in l) v.toJson()]));

  List<VodItem> myList(bool series) => _vread('mylist', series);
  bool inMyList(VodItem v) => myList(v.series).any((x) => x.id == v.id);
  void toggleMyList(VodItem v) {
    final l = myList(v.series);
    final had = l.any((x) => x.id == v.id);
    l.removeWhere((x) => x.id == v.id);
    if (!had) l.insert(0, v);
    _vwrite('mylist', v.series, l);
  }

  /// Movies you stopped partway through, and shows you've been watching. Newest first.
  List<VodItem> watching(bool series) => [
        for (final v in _vread('watching', series))
          if (series || vodPos('m${v.id}') > 2) v,
      ];
  void addWatching(VodItem v) {
    final l = _vread('watching', v.series)..removeWhere((x) => x.id == v.id);
    l.insert(0, v);
    _vwrite('watching', v.series, l.take(30).toList());
  }

  void removeWatching(VodItem v) {
    _vwrite('watching', v.series, _vread('watching', v.series)..removeWhere((x) => x.id == v.id));
  }

  Future<void> loadVod(bool series) => _preloadVod(series);

  /// Loads every movie and show list once, so switching categories is instant.
  Future<void> preloadVod() async {
    await Future.wait([_preloadVod(false), _preloadVod(true)]);
  }

  Future<void> _preloadVod(bool series) => _vodLoading[series] ??= () async {
        final c = client;
        if (c == null) return;
        try {
          vodCats[series] ??= await c.vodCategories(series: series);
          final all = await c.vodList('', series: series); // one request for everything
          vodAll[series] = all;
          final by = <String, List<VodItem>>{};
          for (final v in all) {
            (by[v.catId] ??= []).add(v);
          }
          if (by.length > 1 || (by.isNotEmpty && by.keys.first.isNotEmpty)) {
            by.forEach((k, l) => vodLists['$series:$k'] = l);
          }
        } catch (_) {
          _vodLoading.remove(series); // try again next time
        }
      }();

  Future<void> loadFullGuide() async {
    final c = client;
    if (c == null || fullGuideLoading || fullGuideLoaded || channels.isEmpty) return;
    fullGuideLoading = true;
    notifyListeners();
    try {
      final url = c.xmltvUrl;
      final from = DateTime.now().subtract(const Duration(hours: 4)).millisecondsSinceEpoch;
      final to = rangeEnd.millisecondsSinceEpoch;
      final raw = await Isolate.run(() => downloadFullGuide(url, from, to));
      if (!identical(c, client)) return;
      final byEpg = <String, List<int>>{};
      for (final ch in channels) {
        if (ch.epgId.isNotEmpty) (byEpg[ch.epgId] ??= []).add(ch.id);
      }
      final sh = Duration(hours: shiftHours);
      final g = <int, List<Program>>{};
      raw.forEach((epgId, rows) {
        final ids = byEpg[epgId];
        if (ids == null) return;
        final progs = [
          for (final r in rows)
            Program(
              DateTime.fromMillisecondsSinceEpoch(r[0] as int).add(sh),
              DateTime.fromMillisecondsSinceEpoch(r[1] as int).add(sh),
              r[2] as String,
              r[3] as String,
              artworkUrl: r.length > 4 ? r[4] as String : null,
            ),
        ]..sort((a, b) => a.start.compareTo(b.start));
        for (final id in ids) {
          g[id] = progs;
        }
      });
      fullGuide = g;
      fullGuideLoaded = g.isNotEmpty;
    } catch (_) {
      // search falls back to the shows already loaded
    } finally {
      fullGuideLoading = false;
      notifyListeners();
    }
  }

  /// Every channel's shows that search can look through.
  Map<int, List<Program>> get searchableGuide {
    if (fullGuide.isEmpty) return _epg;
    final m = <int, List<Program>>{...fullGuide};
    _epg.forEach((k, v) => m.putIfAbsent(k, () => v));
    return m;
  }

  // ---------------- TV guide ----------------

  List<Program> _fillGaps(List<Program> list) {
    final out = <Program>[];
    var t = rangeStart;
    void gap(DateTime a, DateTime b) {
      while (a.isBefore(b)) {
        // empty blocks follow the half-hour marks on the timeline
        var e = DateTime(a.year, a.month, a.day, a.hour, a.minute < 30 ? 30 : 0).add(Duration(hours: a.minute < 30 ? 0 : 1));
        if (e.isAfter(b)) e = b;
        out.add(Program(a, e, 'No guide info', '', placeholder: true));
        a = e;
      }
    }

    for (final p in list) {
      if (!p.end.isAfter(t) || !p.start.isBefore(rangeEnd)) continue;
      if (p.start.isBefore(t.subtract(const Duration(minutes: 1)))) continue; // overlapping duplicate
      if (p.start.isAfter(t)) {
        final g = p.start.difference(t);
        if (g.inMinutes < 15 && out.isNotEmpty && !out.last.placeholder) {
          final last = out.removeLast();
          out.add(Program(last.start, p.start, last.title, last.desc, artworkUrl: last.artworkUrl)); // stretch over the short gap
        } else {
          gap(t, p.start);
        }
      }
      out.add(p);
      t = p.end.isAfter(t) ? p.end : t;
    }
    gap(t, rangeEnd);
    return out;
  }

  List<Program> epgFor(Channel ch) =>
      _epg[ch.id] ??
      (_placeholders[ch.id] ??= [Program(rangeStart, rangeEnd, 'Loading guide…', '', placeholder: true)]);

  bool hasEpg(Channel ch) => _epg.containsKey(ch.id);

  Program progAt(Channel ch, DateTime t) {
    final l = epgFor(ch);
    for (final p in l) {
      if (p.isLiveAt(t)) return p;
    }
    return t.isBefore(l.first.start) ? l.first : l.last;
  }

  /// Loads the guide for these channels in the background (a few at a time).
  void ensureEpg(Iterable<Channel> chs) {
    if (client == null) return;
    for (final c in chs) {
      if (_epg.containsKey(c.id) || _pending.contains(c.id)) continue;
      final full = fullGuide[c.id];
      if (full != null && full.isNotEmpty) {
        _epg[c.id] = _fillGaps(full);
        continue;
      }
      _pending.add(c.id);
      _queue.add(c.id);
    }
    _pump();
  }

  void _pump() {
    while (_inFlight < 4 && _queue.isNotEmpty) {
      final id = _queue.removeAt(0);
      _inFlight++;
      _fetch(id);
    }
  }

  Future<void> _fetch(int id) async {
    final c = client;
    try {
      var l = c == null ? <Program>[] : await c.epg(id);
      final sh = shiftHours;
      if (sh != 0) {
        final d = Duration(hours: sh);
        l = [for (final p in l) Program(p.start.add(d), p.end.add(d), p.title, p.desc, artworkUrl: p.artworkUrl)];
      }
      if (identical(c, client)) _epg[id] = _fillGaps(l);
    } catch (_) {
      if (identical(c, client)) _epg[id] = _fillGaps(const []);
    } finally {
      _inFlight--;
      _pending.remove(id);
      notifyListeners();
      _pump();
    }
  }
}
