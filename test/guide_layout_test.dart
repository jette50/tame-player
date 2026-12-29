import 'dart:io';
import 'dart:typed_data';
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

// The approved demo still is used for visual comparison only, never in the player.
final _demoPreview = MemoryImage(File('test/demo-preview.jpg').readAsBytesSync());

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
        home: RepaintBoundary(key: shotKey, child: LiveScreen.forGuideTest(app: app, preview: Image(image: _demoPreview, fit: BoxFit.cover))),
      ));
      await tester.runAsync(() async {
        final context = tester.element(find.byType(LiveScreen));
        await precacheImage(_demoPreview, context);
        await precacheImage(const AssetImage('assets/logo.png'), context);
      });
      await tester.pump(const Duration(milliseconds: 500));
      expect(tester.takeException(), isNull);
      for (final label in ['TV Guide', 'Watch', 'My List', 'Search', 'Remote Guide', 'Appearance', 'Settings', 'All channels', 'Favorites']) {
        expect(find.widgetWithText(GuideNavButton, label), findsOneWidget);
      }
      expect(find.text('After the Rain'), findsWidgets);
      final preview = tester.getRect(find.byKey(const ValueKey('guide-preview')));
      final header = find.byKey(const ValueKey('guide-transparent-header'));
      expect(tester.widget(header), isA<Padding>());
      final status = tester.getRect(find.byKey(const ValueKey('guide-program-status')));
      expect(status.top, closeTo(preview.top, 1));
      final title = tester.widget<Text>(find.byKey(const ValueKey('guide-program-title')));
      final clock = tester.widget<Text>(find.byKey(const ValueKey('guide-clock-time')));
      final date = tester.widget<Text>(find.byKey(const ValueKey('guide-clock-date')));
      expect(title.style!.fontSize, 42);
      expect(clock.style!.fontSize, 26);
      expect(date.style!.fontSize, 16);
      final logos = find.byWidgetPredicate((w) => w is Image &&
          w.image is AssetImage && (w.image as AssetImage).assetName == 'assets/logo.png');
      expect(find.descendant(of: header, matching: logos), findsOneWidget);
      // The hidden menu has its own brand. Only test the visible clock zone.
      final clockLogos = logos.evaluate().where((element) {
        final render = element.renderObject! as RenderBox;
        final topLeft = render.localToGlobal(Offset.zero);
        return topLeft.dx >= 1100 && topLeft.dx < 1280 && topLeft.dy >= 62 && topLeft.dy < 330;
      });
      expect(clockLogos, isEmpty);
      final filters = tester.getRect(find.widgetWithText(GuideNavButton, 'All channels'));
      final watch = tester.getRect(find.widgetWithText(GuideNavButton, 'Watch live'));
      final footer = tester.getRect(find.byKey(const ValueKey('guide-key-hints')));
      expect(filters.top - preview.bottom, greaterThanOrEqualTo(24));
      expect(watch.height, lessThanOrEqualTo(28));
      expect(watch.bottom, lessThan(preview.bottom));
      expect(footer.left, closeTo(48, 1));
      expect(find.text('Watch or details'), findsOneWidget);
      expect(find.text('Top controls'), findsNothing);
      final firstTile = tester.getRect(find.byType(GuideCell).first);
      expect(firstTile.top - filters.bottom, greaterThanOrEqualTo(52));
      final rows = find.byType(GuideCell).evaluate().map((cell) {
        final render = cell.renderObject! as RenderBox;
        return render.localToGlobal(Offset.zero).dy.round();
      }).toSet();
      expect(rows.length, 6);
      expect(firstTile.height, greaterThan(40));
      for (final cell in find.byType(GuideCell).evaluate()) {
        final render = cell.renderObject! as RenderBox;
        expect(render.localToGlobal(Offset(0, render.size.height)).dy,
            lessThanOrEqualTo(footer.top - 10));
      }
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

  testWidgets('D-pad reaches every guide control from a scrolled viewport', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1280, 720);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final app = _GuideData('cocoa');
    await tester.pumpWidget(MaterialApp(
      home: LiveScreen.forGuideTest(app: app, preview: const SizedBox.expand()),
    ));

    Future<void> press(LogicalKeyboardKey key) async {
      await tester.sendKeyEvent(key);
      await tester.pump(const Duration(milliseconds: 300));
    }

    void expectButton(String label) {
      final button = find.widgetWithText(GuideNavButton, label);
      expect(tester.widget<GuideNavButton>(button).focused, isTrue, reason: label);
    }

    String selectedShow() => tester.widgetList<GuideCell>(find.byType(GuideCell))
        .singleWhere((cell) => cell.focused).title.replaceFirst('‹ ', '');

    const up = LogicalKeyboardKey.arrowUp;
    const down = LogicalKeyboardKey.arrowDown;
    const left = LogicalKeyboardKey.arrowLeft;
    const right = LogicalKeyboardKey.arrowRight;
    const ok = LogicalKeyboardKey.select;

    for (var i = 0; i < 6; i++) {
      await press(down);
    }
    expect(selectedShow(), 'Evening News');
    for (var i = 0; i < 5; i++) {
      await press(up);
    }
    expect(selectedShow(), 'Wild Coast');

    await press(up);
    expectButton('All channels');
    await press(right);
    expectButton('Favorites');
    await press(right);
    expectButton('Playlists');
    await press(up);
    expectButton('Watch live');
    await press(right);
    expectButton('Details');
    await press(up);
    expectButton('TV Guide');
    for (final label in ['Watch', 'My List', 'Search', 'Remote Guide', 'Appearance', 'Settings']) {
      await press(right);
      expectButton(label);
    }
    await press(down);
    expectButton('Watch live');
    await press(down);
    expectButton('All channels');
    await press(down);
    expect(selectedShow(), 'Wild Coast');

    // Left and Right still move between listings, and Up can reach Program details.
    await press(right);
    expect(selectedShow(), 'Mountain Light');
    await press(up);
    expectButton('All channels');
    await press(up);
    expectButton('Program details');
    await press(ok);
    expect(find.text('Remind me'), findsOneWidget);
    await press(LogicalKeyboardKey.escape);
    expect(selectedShow(), 'Mountain Light');
    await press(left);
    expect(selectedShow(), 'Wild Coast');

    // A held Up at the edge scrolls to the preceding channel.
    await tester.sendKeyDownEvent(up);
    await tester.pump();
    expectButton('All channels');
    await tester.sendKeyRepeatEvent(up);
    await tester.pump();
    await tester.sendKeyUpEvent(up);
    expect(selectedShow(), 'After the Rain');
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    app.dispose();
  });

  testWidgets('short selected program remains inside its allotted width', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: Center(
      child: SizedBox(width: 22, height: 62, child: GuideCell(title: '10m', compact: true, focused: true)),
    )));
    expect(tester.takeException(), isNull);
  });
}
