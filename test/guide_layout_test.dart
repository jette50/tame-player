import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tame_player/live_screen.dart';
import 'package:tame_player/state.dart';
import 'package:tame_player/tame_premium_look.dart';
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
        Channel(id: i + 1, num: 101 + 15 * i, name: names[i], catId: 'sample', hue: 180 + 25 * i),
    ];
    byId = {for (final c in channels) c.id: c};
    favs = {1, 2};
    for (var i = 0; i < channels.length; i++) {
      final a = start.subtract(const Duration(minutes: 15));
      final b = start.add(Duration(minutes: i.isEven ? 45 : 35));
      final c = b.add(Duration(minutes: i == 3 ? 10 : 40));
      schedule[i + 1] = [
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

const _preview = DecoratedBox(
  decoration: BoxDecoration(
    gradient: LinearGradient(
      begin: Alignment.topLeft, end: Alignment.bottomRight,
      colors: [Color(0xFF182A40), Color(0xFF39545F), Color(0xFF111821)],
    ),
  ),
  child: Center(child: Text('TEST PREVIEW', style: TextStyle(color: Colors.white54, fontSize: 14))),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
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

  for (final theme in TameLook.byId.keys) {
    testWidgets('TV guide $theme: real widgets fit 1280x720 and D-pad reaches controls', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1280, 720);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final app = _GuideData(theme);
      final shotKey = GlobalKey();
      await tester.pumpWidget(MaterialApp(
        theme: ThemeData.dark(),
        home: RepaintBoundary(key: shotKey, child: LiveScreen.forGuideTest(app: app, preview: _preview)),
      ));
      await tester.pump(const Duration(milliseconds: 500));
      expect(tester.takeException(), isNull);
      for (final label in ['TV Guide', 'Watch', 'My List', 'Search', 'Remote Guide', 'Appearance', 'Settings', 'All channels', 'Favorites']) {
        expect(find.widgetWithText(GuideNavButton, label), findsOneWidget);
      }
      expect(find.text('After the Rain'), findsWidgets);
      final preview = tester.getRect(find.text('TEST PREVIEW'));
      final firstTile = tester.getRect(find.byType(GuideCell).first);
      expect(firstTile.top, greaterThan(preview.bottom));
      final selected = tester.widgetList<GuideCell>(find.byType(GuideCell)).where((cell) => cell.focused);
      expect(selected.length, 1);
      await tester.runAsync(() async {
        final boundary = shotKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final image = await boundary.toImage(pixelRatio: 1);
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        Directory('guide-screenshots').createSync(recursive: true);
        File('guide-screenshots/guide-$theme.png').writeAsBytesSync(bytes!.buffer.asUint8List());
        image.dispose();
      });
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pump();
      expect(tester.widget<GuideNavButton>(find.widgetWithText(GuideNavButton, 'All channels')).focused, isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pump();
      expect(tester.widget<GuideNavButton>(find.widgetWithText(GuideNavButton, 'Watch live')).focused, isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pump();
      expect(tester.widget<GuideNavButton>(find.widgetWithText(GuideNavButton, 'TV Guide')).focused, isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      expect(tester.widget<GuideNavButton>(find.widgetWithText(GuideNavButton, 'My List')).focused, isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(tester.widget<GuideNavButton>(find.widgetWithText(GuideNavButton, 'Favorites')).active, isTrue);
      await tester.pumpWidget(const SizedBox.shrink());
      app.dispose();
    });
  }

  testWidgets('short selected program remains inside its allotted width', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: Center(
      child: SizedBox(width: 22, height: 62, child: GuideCell(title: '10m', compact: true, focused: true)),
    )));
    expect(tester.takeException(), isNull);
  });
}
