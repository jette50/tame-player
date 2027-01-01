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
      expect(find.widgetWithText(GuideNavButton, 'Menu'), findsNothing);
      expect(find.widgetWithText(GuideNavButton, 'TV Guide'), findsNothing);
      expect(find.text('After the Rain'), findsWidgets);
      final preview = tester.getRect(find.byKey(const ValueKey('guide-preview')));
      final header = find.byKey(const ValueKey('guide-transparent-header'));
      final status = tester.getRect(find.byKey(const ValueKey('guide-program-status')));
      expect(preview.left, closeTo(48, 1));
      expect(status.left - preview.right, greaterThanOrEqualTo(39));
      expect(status.top, closeTo(preview.top + 30, 1));
      final title = tester.widget<Text>(find.byKey(const ValueKey('guide-program-title')));
      final clock = tester.widget<Text>(find.byKey(const ValueKey('guide-clock-time')));
      expect(title.style!.fontSize, 27);
      expect(title.maxLines, 2);
      expect(clock.style!.fontSize, 30);
      final logos = find.byWidgetPredicate((w) => w is Image &&
          w.image is AssetImage && (w.image as AssetImage).assetName == 'assets/logo.png');
      expect(find.descendant(of: header, matching: logos), findsOneWidget);
      expect(find.widgetWithText(GuideNavButton, 'Watch live'), findsNothing);
      expect(find.widgetWithText(GuideNavButton, 'Program details'), findsNothing);
      final footer = tester.getRect(find.byKey(const ValueKey('guide-key-hints')));
      expect(tester.getRect(find.byKey(const ValueKey('guide-up-next-row'))).bottom, lessThanOrEqualTo(preview.bottom));
      expect(footer.left, closeTo(48, 1));
      expect(find.text('Watch'), findsOneWidget);
      final firstTile = tester.getRect(find.byType(GuideCell).first);
      expect(firstTile.top - preview.bottom, greaterThanOrEqualTo(65));
      expect(firstTile.height, greaterThanOrEqualTo(64));
      final channel = tester.getRect(find.byKey(const ValueKey('guide-channel-1')));
      expect(channel.width, closeTo(308, 1));
      expect(channel.left, closeTo(preview.left, 1));
      expect(firstTile.left, closeTo(channel.right, 1));
      expect(footer.right, closeTo(1232, 1));
      final badge = tester.widget<Container>(find.byKey(const ValueKey('guide-up-next-badge')));
      expect((badge.decoration as BoxDecoration).color, const Color(0xFFF1EEE9));
      expect(find.byKey(const ValueKey('guide-now-triangle')), findsOneWidget);
      final rows = find.byType(GuideCell).evaluate().map((cell) {
        final render = cell.renderObject! as RenderBox;
        return render.localToGlobal(Offset.zero).dy.round();
      }).toSet();
      expect(rows.length, 5);
      expect(firstTile.height, greaterThan(40));
      for (final cell in find.byType(GuideCell).evaluate()) {
        final render = cell.renderObject! as RenderBox;
        expect(render.localToGlobal(Offset(0, render.size.height)).dy,
            lessThanOrEqualTo(footer.top - 4));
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
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pump();
      expect(find.byKey(const ValueKey('guide-menu-overlay')), findsNothing);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pump();
      expect(find.descendant(of: find.byKey(const ValueKey('guide-menu-overlay')), matching: find.text('Favorites')), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(find.byKey(const ValueKey('guide-menu-overlay')), findsNothing);
      expect(tester.widget<Text>(find.byKey(const ValueKey('guide-group-name'))).data, 'Favorites');
      await tester.pumpWidget(const SizedBox.shrink());
      app.dispose();
    });
  }

  testWidgets('Left from a deep row opens menu; Back restores the same channel and focus', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1280, 720);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final app = _GuideData('cocoa');
    final shotKey = GlobalKey();
    await tester.pumpWidget(MaterialApp(theme: ThemeData.dark(),
      home: RepaintBoundary(key: shotKey, child: LiveScreen.forGuideTest(app: app, preview: const SizedBox()))));
    await tester.pump(const Duration(milliseconds: 500));
    String chosen() => tester.widgetList<GuideCell>(find.byType(GuideCell)).singleWhere((c) => c.focused).title;
    for (var i = 0; i < 5; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    }
    await tester.pump();
    final before = chosen();
    final title = tester.widget<Text>(find.byKey(const ValueKey('guide-program-title'))).data;
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pump();
    expect(find.byKey(const ValueKey('guide-menu-overlay')), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    final overlay = find.byKey(const ValueKey('guide-menu-overlay'));
    for (final label in ['All channels', 'Favorites', 'Playlists', 'Movies', 'TV shows', 'Search', 'Remote Guide', 'Settings', 'Exit']) {
      expect(find.descendant(of: overlay, matching: find.text(label)), findsOneWidget);
    }
    for (final label in ['Appearance', 'Add a subscription']) {
      expect(find.descendant(of: overlay, matching: find.text(label)), findsNothing);
    }
    await saveShot(tester, shotKey, 'main-menu');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(overlay, findsNothing);
    // Back from the menu is on the way out, so it asks; Back again stays
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.text('Exit GateCity TV?'), findsOneWidget);
    await saveShot(tester, shotKey, 'exit-ask');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(find.text('Exit GateCity TV?'), findsNothing);
    expect(tester.widget<Text>(find.byKey(const ValueKey('guide-program-title'))).data, title);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    expect(chosen(), before);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    app.dispose();
  });

  testWidgets('remote guide shows the selected press mode and light neutral headings', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1280, 720);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final shotKey = GlobalKey();
    await tester.pumpWidget(MaterialApp(home: RepaintBoundary(key: shotKey, child: RemotePage(
      button: 'ok', held: false, shield: true, onLeave: () {}, onButton: (button, held) {},
    ))));
    await tester.pump();
    await saveShot(tester, shotKey, 'remote-guide');
    expect(tester.takeException(), isNull);
    expect(find.text('One press'), findsOneWidget);
    expect(find.text('Hold'), findsNothing);
    expect(find.byType(Divider), findsNothing);
    for (final label in ['On the guide', 'In full screen', 'Movies and shows']) {
      final text = tester.widget<Text>(find.text(label));
      expect(text.style!.color, const Color(0xFF26303D));
    }
    for (final (button, name) in const [('right', 'remote-onn-right'), ('ok', 'remote-onn-ok')]) {
      final onnKey = GlobalKey();
      await tester.pumpWidget(MaterialApp(home: RepaintBoundary(key: onnKey, child: RemotePage(
        key: ValueKey(name), button: button, held: false, shield: false, onLeave: () {}, onButton: (button, held) {},
      ))));
      await tester.pump();
      await saveShot(tester, onnKey, name);
    }
    await tester.pumpWidget(MaterialApp(home: RemotePage(
      key: const ValueKey('onn-held'), button: 'ok', held: true, shield: false, onLeave: () {}, onButton: (button, held) {},
    )));
    await tester.pump();
    expect(find.text('Hold'), findsOneWidget);
    expect(find.textContaining('press Left, then OK'), findsOneWidget);
    expect(find.text('Player options'), findsOneWidget);
    expect(find.text('Add a poster to My List (when browsing)'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('held arrows move through programs without opening Search or Menu; channel column opens options', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1280, 720);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final app = _GuideData('cocoa');
    final programs = app.schedule[1]!;
    final second = programs[1];
    programs[1] = Program(second.start, second.end,
      'NBA Basketball: Orlando Magic at Charlotte Hornets — extended special coverage and analysis', second.desc);
    final shotKey = GlobalKey();
    await tester.pumpWidget(MaterialApp(theme: ThemeData.dark(),
      home: RepaintBoundary(key: shotKey, child: LiveScreen.forGuideTest(app: app, preview: Image(image: _demoPreview, fit: BoxFit.cover)))));
    await tester.runAsync(() async {
      final context = tester.element(find.byType(LiveScreen));
      await precacheImage(_demoPreview, context);
      await precacheImage(const AssetImage('assets/logo.png'), context);
    });
    await tester.pump(const Duration(milliseconds: 500));
    Text title() => tester.widget<Text>(find.byKey(const ValueKey('guide-program-title')));
    final size = title().style!.fontSize;
    final original = title().data;
    await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    expect(title().data, contains('NBA Basketball'));
    expect(title().style!.fontSize, size);
    expect(title().maxLines, 2);
    final preview = tester.getRect(find.byKey(const ValueKey('guide-preview')));
    expect(tester.getRect(find.byKey(const ValueKey('guide-up-next-row'))).bottom, lessThanOrEqualTo(preview.bottom));
    expect(tester.takeException(), isNull);
    await tester.sendKeyRepeatEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    expect(title().data, 'The City at Night');
    for (var i = 0; i < 4; i++) await tester.sendKeyRepeatEvent(LogicalKeyboardKey.arrowRight);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    expect(find.byKey(const ValueKey('guide-menu-overlay')), findsNothing);
    expect(find.byType(TextField), findsNothing);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowLeft);
    for (var i = 0; i < 6; i++) await tester.sendKeyRepeatEvent(LogicalKeyboardKey.arrowLeft);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pump();
    expect(title().data, original);
    expect(find.text('Watch'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pump();
    expect(find.text('Details'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pump();
    expect(find.byKey(const ValueKey('guide-menu-overlay')), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape); // stay
    await tester.pump(const Duration(milliseconds: 350));
    // Back has restored the channel column, not an invisible header button.
    expect(find.text('Details'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump(); // start the sheet's entrance animation
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.byKey(const ValueKey('channel-summary-title')), findsOneWidget);
    for (final label in ['Remove favorite', 'Other airings', 'Multiview', 'More']) {
      expect(find.text(label), findsOneWidget);
    }
    for (final label in ['Watch now', 'Show details', 'Remind me']) {
      expect(find.text(label), findsNothing);
    }
    expect(tester.takeException(), isNull);
    await saveShot(tester, shotKey, 'channel-actions');
    final more = find.text('More');
    // Navigate the sheet with the TV remote, rather than relying on pointer input.
    for (var i = 0; i < 3; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump(const Duration(milliseconds: 200));
    }
    await tester.pump(const Duration(milliseconds: 350));
    expect(tester.getRect(more).bottom, lessThanOrEqualTo(720));
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    for (final label in ['Move', 'Rename', 'Hide', 'Favorites', 'Hide several', 'Hidden list']) {
      expect(find.text(label), findsWidgets);
    }
    await saveShot(tester, shotKey, 'channel-options');
    expect(find.text('Show details'), findsNothing);
    expect(find.text('Watch now'), findsNothing);
    expect(find.text('Remind me'), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Move down'), findsOneWidget);
    await saveShot(tester, shotKey, 'reorder-channel');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(app.favOrder.first, 2);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    app.dispose();
  });

  testWidgets('settings has five sections and the remote can change color warmth', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1280, 720);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final app = _GuideData('espresso');
    final shotKey = GlobalKey();
    await tester.pumpWidget(MaterialApp(theme: ThemeData.dark(),
      home: RepaintBoundary(key: shotKey, child: LiveScreen.forGuideTest(app: app, preview: Image(image: _demoPreview, fit: BoxFit.cover)))));
    await tester.pump(const Duration(milliseconds: 500));
    Future<void> press(LogicalKeyboardKey k) async {
      await tester.sendKeyEvent(k);
      await tester.pump(const Duration(milliseconds: 300));
    }
    await press(LogicalKeyboardKey.arrowLeft);
    await press(LogicalKeyboardKey.arrowLeft);
    for (var i = 0; i < 8; i++) { await press(LogicalKeyboardKey.arrowDown); }
    await press(LogicalKeyboardKey.arrowUp); // Settings sits just above Exit
    await press(LogicalKeyboardKey.enter);
    for (final label in ['Appearance', 'Channels', 'Playback', 'My TV Service', 'Help']) {
      expect(find.text(label), findsWidgets);
    }
    await press(LogicalKeyboardKey.enter);
    await press(LogicalKeyboardKey.arrowDown);
    await press(LogicalKeyboardKey.arrowDown);
    await press(LogicalKeyboardKey.arrowRight);
    expect(app.opt('warmth', 'standard'), 'warmer');
    await press(LogicalKeyboardKey.arrowLeft);
    expect(app.opt('warmth', 'standard'), 'standard');
    await saveShot(tester, shotKey, 'settings');
    await press(LogicalKeyboardKey.escape);
    await press(LogicalKeyboardKey.arrowDown);
    await press(LogicalKeyboardKey.enter);
    expect(find.text('Choose favorites'), findsOneWidget);
    await saveShot(tester, shotKey, 'settings-channels');
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    app.dispose();
  });

  testWidgets('channel tiles lead to the eye list, favorites ticks, an Undo row and a narrow search', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1280, 720);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    const tv = MethodChannel('tame/tv');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(tv, (c) async => c.method == 'canListen' ? true : null);
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(tv, null));
    final app = _GuideData('espresso');
    final shotKey = GlobalKey();
    await tester.pumpWidget(MaterialApp(theme: ThemeData.dark(),
      home: RepaintBoundary(key: shotKey, child: LiveScreen.forGuideTest(app: app, preview: Image(image: _demoPreview, fit: BoxFit.cover)))));
    await tester.pump(const Duration(milliseconds: 500));
    Future<void> press(LogicalKeyboardKey k, [int times = 1]) async {
      for (var i = 0; i < times; i++) {
        await tester.sendKeyEvent(k);
        await tester.pump(const Duration(milliseconds: 400));
      }
    }
    // the app ignores a second Back within a quarter second of real time
    Future<void> back([int times = 1]) async {
      for (var i = 0; i < times; i++) {
        sleep(const Duration(milliseconds: 300));
        await press(LogicalKeyboardKey.escape);
      }
    }
    Future<void> tiles() async {
      await press(LogicalKeyboardKey.enter); // channel details
      await press(LogicalKeyboardKey.arrowDown, 3);
      await press(LogicalKeyboardKey.enter); // More
      expect(find.text('Hidden list'), findsOneWidget);
    }
    await press(LogicalKeyboardKey.arrowLeft); // the channel column
    await tiles();
    await press(LogicalKeyboardKey.arrowDown);
    await press(LogicalKeyboardKey.arrowRight);
    await press(LogicalKeyboardKey.enter); // Hide several
    await press(LogicalKeyboardKey.arrowDown, 3);
    await press(LogicalKeyboardKey.enter);
    expect(app.hiddenCh, hasLength(1));
    await saveShot(tester, shotKey, 'hide-list');
    debugPrint('step: hide-list');
    await press(LogicalKeyboardKey.enter); // open the eye again
    expect(app.hiddenCh, isEmpty);
    await back();
    await press(LogicalKeyboardKey.arrowLeft); // Favorites tile
    await press(LogicalKeyboardKey.enter);
    await saveShot(tester, shotKey, 'favorites-list');
    debugPrint('step: favorites-list');
    await back(3); // back to the guide
    await tiles();
    await press(LogicalKeyboardKey.arrowRight, 2);
    await press(LogicalKeyboardKey.enter); // Hide
    expect(app.hiddenCh, contains(1));
    expect(find.text('Cinema One is hidden'), findsOneWidget);
    await saveShot(tester, shotKey, 'undo-row');
    debugPrint('step: undo-row');
    await press(LogicalKeyboardKey.enter);
    expect(app.hiddenCh, isEmpty);
    expect(find.text('Cinema One is hidden'), findsNothing);
    await press(LogicalKeyboardKey.arrowLeft); // the menu
    await press(LogicalKeyboardKey.arrowDown, 5);
    await press(LogicalKeyboardKey.enter); // Search
    expect(find.text('Speak'), findsOneWidget);
    expect(find.text('Type'), findsOneWidget);
    await saveShot(tester, shotKey, 'search');
    debugPrint('step: search');
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    app.dispose();
  }, timeout: const Timeout(Duration(minutes: 2)));

  testWidgets('couldn\'t-load screen: Back opens Settings on top of it', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1280, 720);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final app = _GuideData('slate')
      ..channels = []
      ..byId = {}
      ..error = 'Could not reach the server';
    final shotKey = GlobalKey();
    await tester.pumpWidget(MaterialApp(theme: ThemeData.dark(),
      home: RepaintBoundary(key: shotKey, child: LiveScreen.forGuideTest(app: app, preview: const SizedBox()))));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Appearance').hitTestable(), findsOneWidget);
    await saveShot(tester, shotKey, 'down-settings');
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    app.dispose();
  });

  testWidgets('down screen: big tiles, and a sample guide that touches nothing of yours', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1920, 1080);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final app = _GuideData('slate')
      ..accounts = [Account(name: 'T StreamZ', server: 'x', user: 'u', pass: 'p')]
      ..active = 0
      ..channels = []
      ..byId = {}
      ..error = 'Could not reach the server';
    final shotKey = GlobalKey();
    await tester.pumpWidget(MaterialApp(theme: ThemeData.dark(),
      home: RepaintBoundary(key: shotKey, child: LiveScreen.forGuideTest(app: app, preview: const SizedBox()))));
    await tester.pump(const Duration(milliseconds: 500));
    for (final t in ['Try again', 'Sample guide', 'Menu', 'Settings']) {
      expect(find.text(t), findsWidgets);
    }
    await tester.runAsync(() => precacheImage(const AssetImage('assets/logo.png'), shotKey.currentContext!));
    await tester.pump();
    await saveShot(tester, shotKey, 'down-screen');
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    final demo = sampleGuide.value!;
    expect(demo.sample, isTrue);
    expect(demo.channels.length, 12);
    // the first screen has to be gone before the sample one starts
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(MaterialApp(theme: ThemeData.dark(),
      home: RepaintBoundary(key: shotKey, child: LiveScreen.forGuideTest(app: demo, preview: const SizedBox()))));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Morning Desk'), findsWidgets);
    await saveShot(tester, shotKey, 'sample-guide');
    // OK on a show opens full screen, and the keys work there even with nothing to play
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump(const Duration(seconds: 1));
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('LIVE'), findsOneWidget);
    await saveShot(tester, shotKey, 'sample-full');
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Recent'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 600));
    await saveShot(tester, shotKey, 'sample-recent');
    // Favorites leads with what you watch the most, and shows the real channel numbers
    demo.addWatched(5, 600);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump(const Duration(milliseconds: 500));
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pump(const Duration(milliseconds: 500));
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.byWidgetPredicate((w) => w is ShelfCard && w.focused && w.ch.id == 5 && w.number == 105), findsOneWidget);
    await saveShot(tester, shotKey, 'sample-favorites');
    // Tonight: at the top of the menu, your favorites now and next
    Future<void> key(LogicalKeyboardKey k) async {
      await tester.sendKeyEvent(k);
      await tester.pump(const Duration(milliseconds: 500));
    }
    // two Backs close together count as one, so wait a moment between them
    for (var i = 0; i < 3; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
      await key(LogicalKeyboardKey.escape); // favorites row, full screen, then the menu
    }
    await key(LogicalKeyboardKey.arrowUp);
    await key(LogicalKeyboardKey.arrowUp);
    await saveShot(tester, shotKey, 'tonight-menu');
    await key(LogicalKeyboardKey.enter);
    expect(find.text('Tonight'), findsOneWidget);
    expect(find.text('On now on your favorites'), findsOneWidget);
    expect(find.text('Coming next'), findsOneWidget);
    await saveShot(tester, shotKey, 'tonight');
    await key(LogicalKeyboardKey.arrowRight);
    await key(LogicalKeyboardKey.arrowDown);
    await key(LogicalKeyboardKey.enter);
    expect(demo.reminders.length, 1);
    await saveShot(tester, shotKey, 'tonight-next');
    await tester.pump(const Duration(seconds: 5));
    await key(LogicalKeyboardKey.arrowUp);
    await key(LogicalKeyboardKey.enter); // watch what's on
    expect(find.text('Coming next'), findsNothing);
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }
    await saveShot(tester, shotKey, 'tonight-watch');
    expect(find.text('LIVE'), findsOneWidget);
    // one Back returns to Tonight, the next goes to the guide
    Future<void> back() async {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
      await key(LogicalKeyboardKey.escape);
    }
    await back();
    expect(find.text('Coming next'), findsOneWidget);
    await back();
    expect(find.text('Coming next'), findsNothing);
    demo.favs.add(3);
    expect(app.favs, {1, 2});
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    sampleGuide.value = null;
    demo.dispose();
    app.dispose();
  });

  testWidgets('a saved channel list opens the guide while the service is down', (tester) async {
    final dir = Directory.systemTemp.createTempSync('tame');
    addTearDown(() => dir.deleteSync(recursive: true));
    final before = AppState.lineupDir;
    AppState.lineupDir = () async => dir.path;
    addTearDown(() => AppState.lineupDir = before);
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({
      'accounts': jsonEncode([{'name': 'T StreamZ', 'server': 'http://127.0.0.1:9', 'user': 'u', 'pass': 'p'}]),
    });
    final app = AppState();
    await tester.runAsync(() async {
      await app.load();
      expect(await app.openSaved(), isFalse);
      File('${dir.path}/lineup_${app.acc!.key.replaceAll(RegExp(r'[^A-Za-z0-9]+'), '_')}.json').writeAsStringSync(jsonEncode({
        'cats': [['1', 'News']],
        'ch': [[7, 1, 'Morning News', '1', 20, false, '']],
      }));
      await app.openAccount(0);
      expect(app.error, isNotNull);
      expect(app.hasSaved, isTrue);
      expect(await app.openSaved(), isTrue);
    });
    expect(app.offline, isTrue);
    expect(app.channels.single.name, 'Morning News');
    app.dispose();
  }, timeout: const Timeout(Duration(minutes: 1)));

  testWidgets('catch-up channel can navigate to available earlier show', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1280, 720);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final app = _GuideData('slate');
    await tester.pumpWidget(MaterialApp(theme: ThemeData.dark(),
      home: LiveScreen.forGuideTest(app: app, preview: const SizedBox())));
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pump();
    expect(tester.widget<Text>(find.byKey(const ValueKey('guide-program-title'))).data, 'Earlier program');
    expect(find.byType(TextField), findsNothing);
    expect(find.byKey(const ValueKey('guide-menu-overlay')), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(tester.widget<Text>(find.byKey(const ValueKey('guide-program-title'))).data, 'Wild Coast');
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    app.dispose();
  });

  testWidgets('the opening draws on a silver screen', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1280, 720);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final key = GlobalKey();
    await tester.pumpWidget(MaterialApp(home: RepaintBoundary(key: key, child: const IntroScreen(t: .8))));
    await tester.runAsync(() async {
      await precacheImage(const AssetImage('assets/logo_large.png'), tester.element(find.byType(IntroScreen)));
    });
    await tester.pump();
    expect(tester.takeException(), isNull);
    await saveShot(tester, key, 'intro');
  });

  testWidgets('full screen player options and transactional picture fit', (tester) async {
    debugDisableShadows = false;
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1280, 720);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final app = _GuideData('cocoa');
    final key = GlobalKey();
    await tester.pumpWidget(MaterialApp(theme: ThemeData.dark(),
      home: RepaintBoundary(key: key, child: LiveScreen.forGuideTest(app: app, preview: Image(image: _demoPreview, fit: BoxFit.cover)))));
    await tester.pump(const Duration(milliseconds: 350));
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(tester.takeException(), isNull);
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.takeException(), isNull);
    await tester.pump(const Duration(milliseconds: 250));
    expect(tester.takeException(), isNull);
    expect(find.byKey(const ValueKey('guide-key-hints')), findsNothing);
    if (find.byKey(const ValueKey('channel-panel')).evaluate().isEmpty) {
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump(const Duration(milliseconds: 300));
    }
    expect(find.byKey(const ValueKey('channel-panel')), findsOneWidget);
    expect(find.text('Options'), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.runAsync(() => precacheImage(_demoPreview, tester.element(find.byType(LiveScreen))));
    await tester.pump();
    await saveShot(tester, key, 'full-screen');
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pump(const Duration(milliseconds: 500));
    expect(tester.takeException(), isNull);
    await tester.pump(const Duration(milliseconds: 500));
    await saveShot(tester, key, 'recent-favorites');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump(const Duration(milliseconds: 600));
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    for (final label in ['Quick Guide', 'Sleep timer', 'Captions', 'Picture fit', 'Channel options', 'Audio settings', 'Reconnect this channel']) {
      expect(find.text(label), findsOneWidget);
    }
    expect(tester.takeException(), isNull);
    await saveShot(tester, key, 'player-options');
    for (var i = 0; i < 3; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump(const Duration(milliseconds: 200));
    }
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    final panel = find.byKey(const ValueKey('picture-fit-panel'));
    expect(panel, findsOneWidget);
    expect(tester.getRect(panel).height, lessThan(235));
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    expect(tester.widget<GuideNavButton>(find.widgetWithText(GuideNavButton, 'Fill')).focused, isTrue);
    expect(app.opt('fsfit', 'fit'), 'fit');
    expect(tester.takeException(), isNull);
    await saveShot(tester, key, 'picture-fit');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(app.opt('fsfit', 'fit'), 'fit');
    expect(panel, findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(app.opt('fsfit', 'fit'), 'fill');
    expect(panel, findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    debugDisableShadows = true;
    app.dispose();
  });

  testWidgets('Apps focus lifts in place and moves horizontally and vertically', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1280, 720);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final shotKey = GlobalKey();
    await tester.pumpWidget(MaterialApp(theme: ThemeData.dark(), home: RepaintBoundary(key: shotKey, child: AppsScreen(look: TameLook.cocoa))));
    await tester.pump(const Duration(milliseconds: 400));
    double scale(int i) => tester.widget<AnimatedScale>(find.byKey(ValueKey('app-tile-scale-$i'))).scale;
    expect(scale(0), greaterThan(1));
    expect(scale(1), 1);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump(const Duration(milliseconds: 300));
    expect(scale(0), 1);
    expect(scale(1), greaterThan(1));
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump(const Duration(milliseconds: 300));
    expect(scale(1), 1);
    expect(scale(5), greaterThan(1));
    expect(find.byType(Image), findsNothing); // no logo on this screen
    await saveShot(tester, shotKey, 'apps');
    expect(tester.takeException(), isNull);
  });

  testWidgets('update card shows the download', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1280, 720);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final shotKey = GlobalKey();
    await tester.pumpWidget(MaterialApp(theme: ThemeData.dark(), home: Material(child: RepaintBoundary(key: shotKey, child: const UpdateCard(.42)))));
    await tester.runAsync(() => precacheImage(const AssetImage('assets/logo.png'), tester.element(find.byType(UpdateCard))));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('42%'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.runAsync(() async {
      final image = await (shotKey.currentContext!.findRenderObject()! as RenderRepaintBoundary).toImage();
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      Directory('guide-screenshots').createSync(recursive: true);
      File('guide-screenshots/update.png').writeAsBytesSync(bytes!.buffer.asUint8List());
    });
  });

  testWidgets('short selected program remains inside its allotted width', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: Center(
      child: SizedBox(width: 22, height: 62, child: GuideCell(title: '10m', compact: true, focused: true)),
    )));
    expect(tester.takeException(), isNull);
  });
}
