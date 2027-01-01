import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tame_player/state.dart';
import 'package:tame_player/tame_premium_look.dart';
import 'package:tame_player/vod_screen.dart';
import 'package:tame_player/xtream.dart';

class _Art extends Fake implements HttpClient {
  @override
  bool autoUncompress = true;
  @override
  Future<HttpClientRequest> getUrl(Uri url) async => _Req(File('/tmp/art/${url.pathSegments.last}'));
}

class _Req extends Fake implements HttpClientRequest {
  final File file;
  _Req(this.file);
  @override
  HttpHeaders get headers => _Headers();
  @override
  Future<HttpClientResponse> close() async => _Res(file.existsSync() ? file.readAsBytesSync() : const []);
}

class _Headers extends Fake implements HttpHeaders {
  @override
  void add(String name, Object value, {bool preserveHeaderCase = false}) {}
}

class _Res extends Fake implements HttpClientResponse {
  final List<int> bytes;
  _Res(this.bytes);
  @override
  int get statusCode => bytes.isEmpty ? 404 : 200;
  @override
  int get contentLength => bytes.length;
  @override
  HttpClientResponseCompressionState get compressionState => HttpClientResponseCompressionState.notCompressed;
  @override
  Future<E> drain<E>([E? futureValue]) async => futureValue as E;
  @override
  StreamSubscription<List<int>> listen(void Function(List<int>)? onData, {Function? onError, void Function()? onDone, bool? cancelOnError}) =>
      Stream.value(bytes).listen(onData, onError: onError, onDone: onDone, cancelOnError: cancelOnError);
}

const _names = ['Harbor Lights', 'Second Sunday', 'North Road', 'The Quiet Year', 'Copper Creek', 'Open Water', 'Late Shift'];

VodItem _v(int i) => VodItem.fromJson({
      'id': i + 1,
      'n': _names[i % 7],
      'r': '',
      'y': '2025',
      'g': 'Drama',
      'c': '1',
      'p': 'http://art/p${i % 7}.png',
      'b': 'http://art/w${i % 7}.png',
    }, true);

void main() {
  testWidgets('hold OK opens a menu that can clear Continue Watching', (tester) async {
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final list = [for (var i = 0; i < 14; i++) _v(i)];
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    final app = AppState();
    await tester.runAsync(app.load);
    for (final v in list.take(3).toList().reversed) {
      app.addWatching(v);
    }
    app.client = XtreamClient(Account(name: 'x', server: 'http://nowhere', user: 'u', pass: 'p'));
    app.vodCats[true] = const [ChannelGroup('1', 'Drama')];
    app.vodLists['true:1'] = list;
    app.vodAll[true] = list;

    debugNetworkImageHttpClientProvider = _Art.new;
    await tester.runAsync(() async {
      Future<void> font(String family, List<String> files) async {
        final l = FontLoader(family);
        for (final f in files) {
          if (File(f).existsSync()) l.addFont(Future.value(ByteData.sublistView(File(f).readAsBytesSync())));
        }
        await l.load();
      }

      await font('Roboto', [for (final w in [400, 500, 600]) 'assets/fonts/Roboto-$w.ttf']);
      await font('Inter', [for (final w in [400, 500, 600, 700]) 'assets/fonts/Inter-$w.ttf']);
      await font('MaterialIcons', ['${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf']);
    });
    final key = GlobalKey();
    debugDisableShadows = false;
    await tester.pumpWidget(MaterialApp(
        debugShowCheckedModeBanner: false,
        home: RepaintBoundary(key: key, child: VodScreen(app: app, series: true, look: TameLook.byId.values.first))));
    Future<void> settle() async {
      for (var i = 0; i < 6; i++) {
        await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 40)));
        await tester.pump(const Duration(milliseconds: 150));
      }
    }

    Future<void> shot(String name) async {
      await settle();
      await tester.runAsync(() async {
        final image = await (key.currentContext!.findRenderObject()! as RenderRepaintBoundary).toImage(pixelRatio: 1.5);
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        Directory('guide-screenshots').createSync(recursive: true);
        File('guide-screenshots/$name.png').writeAsBytesSync(bytes!.buffer.asUint8List());
      });
    }

    Future<void> hold() async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.select);
      await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 650)));
      await tester.sendKeyRepeatEvent(LogicalKeyboardKey.select);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.select);
      await tester.pump();
    }

    await shot('shows-wide');
    await hold();
    expect(find.text('Remove from Continue Watching'), findsOneWidget);
    await shot('shows-hold');
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown); // to Add to My List (nothing to resume yet)
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pump();
    expect(app.watching(true).map((v) => v.id), [2, 3]);
    expect(find.text('Remove from Continue Watching'), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await shot('shows-wide-second');
    // one type at a time shows a grid: no outline, the rest sit back
    for (final k in [LogicalKeyboardKey.arrowUp, LogicalKeyboardKey.select, LogicalKeyboardKey.arrowDown, LogicalKeyboardKey.select, LogicalKeyboardKey.arrowRight]) {
      await tester.sendKeyEvent(k);
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.pump(const Duration(seconds: 3));
    await shot('shows-grid');
    debugDisableShadows = true;
    debugNetworkImageHttpClientProvider = null;
  });
}
