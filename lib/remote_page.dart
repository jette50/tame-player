import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'theme.dart';

/// Device-specific remote and contextual instructions on a neutral light surface.
class RemotePage extends StatelessWidget {
  final String button; // ok, left, right, up, down, back or nothing yet
  final bool held;
  final bool shield; // which remote came with this box
  final VoidCallback onLeave;
  final void Function(String button, bool held) onButton;
  const RemotePage({
    super.key,
    required this.button,
    required this.held,
    required this.shield,
    required this.onLeave,
    required this.onButton,
    required this.background,
  });

  final Gradient background; // the theme's lighter shade

  String? _buttonAt(Offset p) {
    final wheel = shield ? const Offset(118, 148) : const Offset(118, 214);
    final delta = p - wheel;
    final radius = shield ? 68.0 : 82.0;
    if (delta.distance <= radius) {
      if (delta.distance <= radius * .4) return 'ok';
      if (delta.dx.abs() > delta.dy.abs()) return delta.dx > 0 ? 'right' : 'left';
      return delta.dy > 0 ? 'down' : 'up';
    }
    final back = shield ? const Offset(76, 256) : const Offset(52, 330);
    return (p - back).distance <= 24 ? 'back' : null;
  }

  void _tapDrawing(Offset position, bool hold) {
    final key = _buttonAt(position);
    if (key != null) onButton(key, hold);
  }

  static const _rows = [
    ('ok', 'Center', false, 'Play the selected program; press again for full screen. Future programs and the channel column open details.', 'Show channel info; press again for player options', 'Pause or play'),
    ('ok', 'Center', true, 'Details for a later show. For the channel, press Left, then OK', 'Player options', 'Open a title\'s menu (when browsing)'),
    ('left', 'Left', false, 'Earlier program; at the left boundary select the channel. Press Left again for the main menu', 'Open recent channels and favorites', 'Back 10 seconds'),
    ('left', 'Left', true, 'Fast-scroll earlier programs, stop at available listings', '', ''),
    ('right', 'Right', false, 'Next program; return from a selected channel', 'Last channel', 'Ahead 10 seconds'),
    ('right', 'Right', true, 'Fast-scroll future programs', '', ''),
    ('updown', 'Up and Down', false, 'Move through channels', 'Previous / next channel; switch rows in channel shelf', 'Down: captions on or off'),
    ('updown', 'Up and Down', true, 'Scroll channels quickly', '', ''),
    ('back', 'Back', false, 'Back to now; press again for the menu', 'Hide controls or return to guide', 'Stop and save your spot'),
    ('back', 'Back', true, 'Full screen', '', ''),
  ];

  static const _ink = Color(0xFF26303D);
  static const _secondary = Color(0xFF526070);
  static const _accent = Color(0xFFE6ECF2);

  @override
  Widget build(BuildContext context) {
    final b = button == 'up' || button == 'down' ? 'updown' : button;
    final at = _rows.indexWhere((r) => r.$1 == b && r.$3 == held);
    final singleAt = _rows.indexWhere((r) => r.$1 == b && !r.$3);
    final now = _rows[at >= 0 ? at : singleAt >= 0 ? singleAt : 0];
    final label = button == 'up' ? 'Up' : button == 'down' ? 'Down' : now.$2;
    final icon = switch (button) {
      'up' => Icons.keyboard_arrow_up_rounded,
      'down' => Icons.keyboard_arrow_down_rounded,
      'left' => Icons.keyboard_arrow_left_rounded,
      'right' => Icons.keyboard_arrow_right_rounded,
      'back' => Icons.arrow_back_rounded,
      _ => Icons.circle_outlined,
    };
    Widget detail(IconData symbol, String heading, String value) => Expanded(
      child: Container(
        alignment: Alignment.centerLeft,
        child: Row(children: [
          Container(
            width: 60, height: 60,
            decoration: BoxDecoration(color: _accent, borderRadius: BorderRadius.circular(12)),
            child: Icon(symbol, color: _ink, size: 32),
          ),
          const SizedBox(width: 22),
          Expanded(child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(heading, style: ts(24, w: FontWeight.w700, c: _ink)),
              const SizedBox(height: 7),
              Text(value.isEmpty ? 'No additional action' : value,
                style: ts(22, w: FontWeight.w500, c: _secondary, h: 1.2)),
            ],
          )),
        ]),
      ),
    );
    final page = Stack(children: [
      Positioned(left: 55, top: 43,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapUp: (d) => _tapDrawing(d.localPosition, false),
          onLongPressStart: (d) => _tapDrawing(d.localPosition, true),
          child: CustomPaint(size: const Size(236, 640), painter: _RemotePaint(button, shield)),
        ),
      ),
      Positioned(left: 336, top: 34, right: 54, child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Remote Guide', style: ts(38, w: FontWeight.w700, c: Colors.white)),
          const SizedBox(height: 5),
          Text('Press or hold a button to see what it does', style: ts(20, c: const Color(0xFFD6DEE8))),
        ],
      )),
      Positioned(left: 336, top: 124, right: 54, bottom: 68, child: Container(
        padding: const EdgeInsets.fromLTRB(30, 22, 30, 8),
        decoration: BoxDecoration(
          color: Colors.white, borderRadius: BorderRadius.circular(22),
          border: Border.all(color: const Color(0xFFDCE0E4)),
          boxShadow: const [BoxShadow(color: Color(0x120F172A), blurRadius: 18, offset: Offset(0, 6))],
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Container(
              width: 72, height: 72,
              decoration: BoxDecoration(shape: BoxShape.circle,
                border: Border.all(color: _ink, width: 2)),
              alignment: Alignment.center,
              child: now.$1 == 'ok' ? Text('OK', style: ts(25, w: FontWeight.w700, c: _ink))
                : Icon(icon, color: _ink, size: 42),
            ),
            const SizedBox(width: 24),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(label, style: ts(34, w: FontWeight.w700, c: _ink)),
              Text(now.$3 ? 'Hold' : 'One press', style: ts(20, c: _secondary)),
              Text(shield ? 'NVIDIA Shield remote' : 'onn. remote', style: ts(15, c: _secondary)),
            ])),
          ]),
          const SizedBox(height: 14),
          detail(Icons.live_tv_outlined, 'On the guide', now.$4),
          detail(Icons.fullscreen_rounded, 'In full screen', now.$5),
          detail(Icons.play_circle_outline_rounded, 'Movies and shows', now.$6),
        ]),
      )),
      Positioned(left: 336, bottom: 24, right: 54, child: GestureDetector(
        onTap: onLeave,
        child: Text('Back twice to exit Remote Guide', textAlign: TextAlign.center,
          style: ts(17, c: const Color(0xFFD6DEE8))),
      )),
    ]);
    return DecoratedBox(decoration: BoxDecoration(gradient: background),
      child: Center(child: FittedBox(child: SizedBox(width: 1280, height: 720, child: page))));
  }
}

/// Tame's own drawing of a remote, with the buttons where they are on the one that came with your box.
class _RemotePaint extends CustomPainter {
  final String lit;
  final bool shield;
  _RemotePaint(this.lit, this.shield);

  static const _ink = Color(0xFFE9EBEF);
  static const _dark = [Color(0xFF353941), Color(0xFF16191F)];
  static const _light = [Color(0xFFFFFFFF), Color(0xFFC3C5C9)];

  Paint _down(Rect r, List<Color> c) => Paint()..shader = LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: c).createShader(r);

  void _pill(Canvas c, Rect r, List<Color> colors) {
    final rr = RRect.fromRectAndRadius(r, Radius.circular(math.min(r.width, r.height) / 2));
    c.drawRRect(rr.shift(const Offset(0, 4)), Paint()
      ..color = const Color(0x8C000000)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4));
    c.drawRRect(rr, _down(r, colors));
    c.drawRRect(rr.deflate(.5), Paint()
      ..style = PaintingStyle.stroke
      ..color = const Color(0x4DFFFFFF));
  }

  void _icon(Canvas c, Offset m, IconData i, double size, Color color) {
    final t = TextPainter(
      text: TextSpan(text: String.fromCharCode(i.codePoint), style: TextStyle(fontFamily: i.fontFamily, package: i.fontPackage, fontSize: size, color: color)),
      textDirection: TextDirection.ltr,
    )..layout();
    t.paint(c, m - Offset(t.width / 2, t.height / 2));
    t.dispose();
  }

  void _dot(Canvas c, double x, double y, double r, IconData i, {bool light = false, bool on = false}) {
    final m = Offset(x, y);
    if (on) c.drawCircle(m, r, _glowPaint);
    _pill(c, Rect.fromCircle(center: m, radius: r), on ? const [Colors.white, Color(0xFFE6E7EA)] : light ? _light : _dark);
    _icon(c, m, i, r * 1.12, light || on ? const Color(0xFF1B1E23) : _ink);
  }

  static final _glowPaint = Paint()
    ..color = const Color(0xD9FFFFFF)
    ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 13);

  void _wheel(Canvas c, Offset m, double r) {
    final all = Rect.fromCircle(center: m, radius: r);
    c.drawCircle(m + const Offset(0, 5), r, Paint()
      ..color = const Color(0x99000000)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6));
    c.drawCircle(
        m,
        r,
        shield
            ? _down(all, const [Color(0xFF5E626B), Color(0xFF2A2C31)])
            : (Paint()..shader = const RadialGradient(center: Alignment(-.2, -.45), radius: 1, colors: [Color(0xFFFFFFFF), Color(0xFFF0F1F2), Color(0xFFC6C9CD)], stops: [0, .6, 1]).createShader(all)));
    const from = {'right': -.24, 'down': .26, 'left': .76, 'up': 1.26};
    final inner = r * .4;
    if (from[lit] case final f?) {
      Paint side(bool glow) => Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = r - inner - 2
        ..color = shield ? Colors.white : const Color(0xFF07080A)
        ..maskFilter = glow ? const MaskFilter.blur(BlurStyle.normal, 12) : null;
      final arc = Rect.fromCircle(center: m, radius: (r + inner) / 2);
      for (final g in const [true, false]) {
        c.drawArc(arc, f * math.pi, .48 * math.pi, false, side(g));
      }
    }
    c.drawCircle(m, r - .5, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2
      ..color = const Color(0x80FFFFFF));
    final mid = Rect.fromCircle(center: m, radius: inner);
    c.drawCircle(m, inner, _down(mid, _dark));
    c.drawCircle(m, inner, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..color = const Color(0x73000000));
    // Pressed: the button stays black, with a glowing ring around it: white on the dark
    // Shield wheel, black on the white onn. wheel.
    if (lit == 'ok') {
      for (final glow in const [true, false]) {
        c.drawCircle(m, inner + 2, Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = glow ? (shield ? 11 : 20) : 3.5
          ..color = shield ? Colors.white : const Color(0xFF07080A)
          ..maskFilter = glow ? const MaskFilter.blur(BlurStyle.normal, 7) : null);
      }
    }
  }

  @override
  void paint(Canvas c, Size s) {
    final w = shield ? 176.0 : s.width;
    c.save();
    c.translate((s.width - w) / 2, 0);
    final box = Rect.fromLTWH(0, 0, w, s.height);
    final body = RRect.fromRectAndRadius(box, Radius.circular(shield ? 24 : 46));
    c.drawRRect(body.shift(const Offset(8, 20)), Paint()
      ..color = const Color(0x55000000)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 20));
    c.drawRRect(
        body,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: shield ? const [Color(0xFF3F434A), Color(0xFF24262A), Color(0xFF141518)] : const [Color(0xFF565B64), Color(0xFF383B42), Color(0xFF202226)],
            stops: const [0, .35, 1],
          ).createShader(box));
    c.drawRRect(
        body.deflate(.8),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6
          ..shader = const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xCCFFFFFF), Color(0x22FFFFFF), Color(0x55FFFFFF)], stops: [0, .4, 1]).createShader(box));
    final back = lit == 'back';
    if (shield) {
      _dot(c, 46, 44, 17, Icons.power_settings_new_rounded);
      _dot(c, 130, 44, 17, Icons.menu_rounded);
      _wheel(c, const Offset(88, 148), 68);
      _dot(c, 46, 256, 20, Icons.arrow_back_rounded, on: back);
      _dot(c, 130, 256, 20, Icons.home_outlined);
      _dot(c, 46, 324, 20, Icons.fast_forward_rounded);
      _dot(c, 130, 324, 20, Icons.mic_none_rounded);
      _dot(c, 46, 392, 20, Icons.play_arrow_rounded);
      _dot(c, 130, 392, 20, Icons.volume_up_rounded);
      _dot(c, 46, 460, 20, Icons.fast_rewind_rounded);
      _dot(c, 130, 460, 20, Icons.volume_down_rounded);
      _pill(c, const Rect.fromLTWH(34, 520, 108, 34), _light);
    } else {
      _dot(c, 52, 42, 16, Icons.power_settings_new_rounded);
      _dot(c, 184, 42, 16, Icons.star_rounded);
      _dot(c, 52, 100, 21, Icons.person_outline_rounded);
      _dot(c, 118, 88, 22, Icons.mic_none_rounded, light: true);
      _icon(c, const Offset(118, 88), Icons.mic_rounded, 23, const Color(0xFF347BC9));
      _dot(c, 184, 100, 21, Icons.settings_outlined);
      _wheel(c, const Offset(118, 214), 82);
      _dot(c, 52, 330, 21, Icons.arrow_back_rounded, on: back);
      _dot(c, 118, 342, 22, Icons.home_outlined, light: true);
      _dot(c, 184, 330, 21, Icons.live_tv_rounded);
      for (final (x, a, b) in const [(30.0, Icons.add_rounded, Icons.remove_rounded), (162.0, Icons.keyboard_arrow_up_rounded, Icons.keyboard_arrow_down_rounded)]) {
        _pill(c, Rect.fromLTWH(x, 376, 44, 84), _dark);
        _icon(c, Offset(x + 22, 397), a, 23, _ink);
        _icon(c, Offset(x + 22, 440), b, 23, _ink);
      }
      _dot(c, 118, 418, 16, Icons.volume_off_outlined);
      for (final y in const [478.0, 524.0]) {
        for (final x in const [28.0, 124.0]) {
          _pill(c, Rect.fromLTWH(x, y, 84, 34), _light);
        }
      }
    }
    c.restore();
  }

  @override
  bool shouldRepaint(_RemotePaint o) => o.lit != lit || o.shield != shield;
}
