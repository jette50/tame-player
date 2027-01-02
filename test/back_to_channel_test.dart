import 'package:tame_player/main.dart' show IntroScreen;
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tame_player/live_screen.dart';
import 'package:tame_player/apps_screen.dart';
import 'package:tame_player/remote_page.dart';
import 'package:tame_player/shelf_card.dart';
import 'package:tame_player/state.dart';
import 'package:tame_player/tame_premium_look.dart';
import 'package:tame_player/widgets.dart';
import 'package:tame_player/xtream.dart';

class _GuideData extends AppState {
  final Map<String, String> options;
  final Map<int, List<Program>> schedule = {};
  _GuideData(String theme)
      : options = {'guideLook': theme, 'guidesize': 'large'} {
    ready = true;
    final start = floor30(DateTime.now());
    rangeStart = start.subtract(const Duration(hours: 1));
    rangeEnd = start.add(const Duration(hours: 5));
    const names = ['Cinema One', 'Field Notes', 'Arena', 'Culture', 'After Hours', 'Discovery', 'The Journal'];
    const shows = [
      ['After the Rain', 'The Long Road', 'The City at Night'],
      ['Wild Coast', 'Mountain Light', 'River Country'],
      ['Match Night', 'The Breakdown', 'Arena Tonight'],
      ['The Interview', 'Studio Brief', 'City Stories'],
      ['Night Shift', 'Blue Hour', 'Midnight Café'],
      ['Ocean Stories', 'Beyond the Horizon', 'The Great Outdoors'],
      ['Evening News', 'The World Today', 'Late Report'],
    ];
    channels = [
      for (var i = 0; i < names.length; i++)
        Channel(id: i + 1, num: 101 + 15 * i, name: names[i], catId: 'sample', hue: 180 + 25 * i, catchup: i == 1),
    ];
    byId = {for (final c in channels) c.id: c};
    favs = {1, 2};
    for (var i = 0; i < channels.length; i++) {
      final a = start.subtract(const Duration(minutes: 15));
      final b = start.add(Duration(minutes: i.isEven ? 45 : 35));
      final c = b.add(Duration(minutes: i == 3 ? 10 : 40));
      schedule[i + 1] = [
        if (i == 1) Program(rangeStart, a, 'Earlier program', 'Catch-up listing'),
        Program(a, b, shows[i][0], 'A late-night call draws a journalist back to the town she left behind.'),
        Program(b, c, shows[i][1], 'Discover what happens next.'),
        Program(c, rangeEnd, shows[i][2], 'The evening continues.'),
      ];
    }
  }
  @override
  String opt(String key, String def) => options[key] ?? def;
  @override
  void keepQuiet(String key, String value) { options[key] = value; }
  @override
  void setOpt(String key, String value) { options[key] = value; notifyListeners(); }
  @override
  void ensureEpg(Iterable<Channel> channels) {}
  @override
  List<Program> epgFor(Channel ch) => schedule[ch.id]!;
}

// The approved demo still is used for visual comparison only, never in the player.
final _demoPreview = MemoryImage(File('test/demo-preview.jpg').readAsBytesSync());

Future<void> saveShot(WidgetTester tester, GlobalKey key, String name) async {
  await tester.runAsync(() async {
    final boundary = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 1);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    Directory('guide-screenshots').createSync(recursive: true);
    File('guide-screenshots/$name.png').writeAsBytesSync(bytes!.buffer.asUint8List());
    image.dispose();
  });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    final flutterRoot = Platform.environment['FLUTTER_ROOT'];
    if (flutterRoot != null) {
      final materialIcons = File('$flutterRoot/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
      if (materialIcons.existsSync()) {
        final loader = FontLoader('MaterialIcons');
        loader.addFont(Future.value(ByteData.sublistView(materialIcons.readAsBytesSync())));
        await loader.load();
      }
    }
    for (final entry in <String, List<String>>{
      'Inter': ['Inter-400', 'Inter-500', 'Inter-600', 'Inter-700'],
      'Roboto': ['Roboto-400', 'Roboto-500', 'Roboto-600'],
      'Montserrat': ['Montserrat-Bold', 'Montserrat-ExtraBold'],
    }.entries) {
      final loader = FontLoader(entry.key);
      for (final asset in entry.value) {
        loader.addFont(rootBundle.load('assets/fonts/$asset.ttf'));
      }
      await loader.load();
    }
  });


  testWidgets('Back goes to the playing channel first, then the menu', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1280, 720);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final app = _GuideData('cocoa');
    await tester.pumpWidget(MaterialApp(theme: ThemeData.dark(),
        home: LiveScreen.forGuideTest(app: app, preview: const SizedBox())));
    await tester.pump(const Duration(milliseconds: 500));
    final st = tester.state(find.byType(LiveScreen)) as dynamic;
    Future<void> press(LogicalKeyboardKey k) async {
      await tester.sendKeyEvent(k);
      await tester.pump(const Duration(milliseconds: 300));
    }
    Future<void> back() async {
      await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 400)));
      await press(LogicalKeyboardKey.escape);
    }
    st.playingId = 1;
    await press(LogicalKeyboardKey.arrowDown);
    await press(LogicalKeyboardKey.arrowDown);
    final away = st.row as int;
    await back();
    expect(away, isNot(0));
    expect(st.row, 0);
    expect(find.text('Playlists'), findsNothing);
    await back();
    expect(find.text('Playlists'), findsOneWidget);
    expect(find.text('Current channel'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    app.dispose();
  });
}
