import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'tame_premium_look.dart';
import 'theme.dart';
import 'widgets.dart';

/// The Remote guide: a big remote on the left, every button in one line, and what the one you press does.
/// The same charcoal on every color theme.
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
  });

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
    ('ok', 'Center', false, 'Press once to watch, twice for full screen', 'Show the buttons', 'Pause or play'),
    ('ok', 'Center', true, 'Channel options', 'Player options', 'Add a poster to My List'),
    ('left', 'Left', false, 'Playlists', 'Channels', 'Back 10 seconds'),
    ('left', 'Left', true, 'Search', '', ''),
    ('right', 'Right', false, 'Later shows', 'Last channel', 'Ahead 10 seconds'),
    ('right', 'Right', true, 'Settings and Search', '', ''),
    ('updown', 'Up and Down', false, 'Move through the channels', 'Next channel', 'Down: captions on or off'),
    ('back', 'Back', false, 'To your channel, then Stay or Exit', 'Back to the guide', 'Stop and save your spot'),
    ('back', 'Back', true, 'Full screen', '', 'Come back to Tamé'),
  ];

  static const _soft = Color(0xB3FFFFFF);

  Widget _icon(String b, double size) => b == 'back'
      ? SizedBox.square(
          dimension: size,
          child: DecoratedBox(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF5A5E67), Color(0xFF2C2E34)]),
              border: Border.all(color: const Color(0xB3FFFFFF), width: size * .042),
            ),
            child: Icon(Icons.arrow_back_rounded, size: size * .58, color: Colors.white),
          ),
        )
      : Stack(children: [
          Container(
            width: size,
            height: size,
            decoration: const BoxDecoration(
              shape: BoxShape.circle,
              gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF5A5E67), Color(0xFF2C2E34)]),
            ),
          ),
          WheelKey(b == 'updown' ? const {'up', 'down'} : {b}, size: size),
        ]);

  @override
  Widget build(BuildContext context) {
    final b = button == 'up' || button == 'down' ? 'updown' : button;
    var at = _rows.indexWhere((r) => r.$1 == b && r.$3 == held);
    if (at < 0) at = _rows.indexWhere((r) => r.$1 == b);
    final now = at < 0 ? null : _rows[at];
    Widget row(int i) {
      final r = _rows[i];
      final on = i == at;
      return Semantics(
        button: true,
        selected: on,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => onButton(r.$1 == 'updown' ? 'up' : r.$1, r.$3),
          child: Container(
            height: 54,
            margin: const EdgeInsets.only(bottom: 3),
            clipBehavior: Clip.antiAlias,
            decoration: on
                ? BoxDecoration(
                    borderRadius: BorderRadius.circular(13),
                    gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Colors.white, Color(0xFFECECEE)]),
                    boxShadow: const [BoxShadow(color: Color(0xA6000000), blurRadius: 24, offset: Offset(0, 10)), BoxShadow(color: Color(0x2BFFFFFF), blurRadius: 24)],
                  )
                : const BoxDecoration(),
            child: Row(children: [
              Container(width: 7, color: on ? TameLook.end : null),
              SizedBox(width: 69, child: Center(child: _icon(r.$1, 34))),
              Expanded(child: Text(r.$2, maxLines: 1, style: ts(18.5, w: FontWeight.w600, c: on ? TameText.inkOnWhite : Colors.white))),
              if (r.$3)
                Container(
                  margin: const EdgeInsets.only(right: 14),
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(color: on ? const Color(0xFF2C2E34) : const Color(0x24FFFFFF), borderRadius: BorderRadius.circular(8)),
                  child: Text('Hold', style: ts(14, w: FontWeight.w600, c: Colors.white)),
                ),
            ]),
          ),
        ),
      );
    }

    Widget does(String where, String what) => Container(
          height: 138,
          alignment: Alignment.centerLeft,
          decoration: const BoxDecoration(border: Border(top: BorderSide(color: Color(0x19FFFFFF)))),
          child: Opacity(
            opacity: what.isEmpty ? .45 : 1,
            child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(where, style: ts(17, w: FontWeight.w600, c: _soft)),
              const SizedBox(height: 5),
              Text(what.isEmpty ? 'Nothing extra here' : what, maxLines: 2, style: ts(26, w: FontWeight.w600, c: Colors.white, h: 1.22)),
            ]),
          ),
        );

    final page = Stack(children: [
      Positioned(
        left: 78,
        top: 44,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapUp: (details) => _tapDrawing(details.localPosition, false),
          onLongPressStart: (details) => _tapDrawing(details.localPosition, true),
          child: CustomPaint(size: const Size(236, 640), painter: _RemotePaint(button, shield)),
        ),
      ),
      Positioned(left: 400, top: 34, child: Text('Remote guide', style: ts(34, w: FontWeight.w700, c: Colors.white))),
      Positioned(left: 400, top: 80, child: Text('Press any button to see what it does', style: ts(16.5, c: _soft))),
      Positioned(left: 386, top: 126, width: 292, child: Column(children: [for (var i = 0; i < _rows.length; i++) row(i)])),
      Positioned(
        left: 712,
        top: 38,
        width: 520,
        height: 606,
        child: Container(
          padding: const EdgeInsets.fromLTRB(36, 30, 36, 0),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(26),
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0x662D3038), Color(0x1A22252B), Color(0x0022252B)],
              stops: [0, .57, 1],
            ),
          ),
          child: now == null
              ? Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                  _icon('ok', 104),
                  const SizedBox(height: 26),
                  Text('Pick up your remote', style: ts(32, w: FontWeight.w700, c: Colors.white)),
                  const SizedBox(height: 10),
                  Text('Press a button, or hold it down.\nIt lights up here and tells you what it does.', textAlign: TextAlign.center, style: ts(19, c: _soft, h: 1.4)),
                  const SizedBox(height: 30),
                ])
              : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Row(children: [
                    _icon(now.$1, 104),
                    const SizedBox(width: 26),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        FittedBox(fit: BoxFit.scaleDown, child: Text(now.$2, style: ts(38, w: FontWeight.w700, c: Colors.white))),
                        Text(now.$3 ? 'Hold it down' : 'One press', style: ts(17, c: _soft)),
                      ]),
                    ),
                  ]),
                  const SizedBox(height: 26),
                  does('On the guide', now.$4),
                  does('In full screen', now.$5),
                  does(now.$1 == 'back' && now.$3 ? 'In other apps' : 'Movies and shows', now.$6),
                ]),
        ),
      ),
      Positioned(left: 400, bottom: 27, child: GestureDetector(onTap: onLeave, child: const Kbd('BACK', 'twice to exit remote guide'))),
    ]);
    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF141518), Color(0xFF08090A)]),
      ),
      child: DecoratedBox(
        decoration: const BoxDecoration(
          gradient: RadialGradient(center: Alignment(-.7, -.28), radius: .72, colors: [Color(0xA03A3C42), Color(0x003A3C42)]),
        ),
        child: FittedBox(child: SizedBox(width: 1280, height: 720, child: page)),
      ),
    );
  }
}

/// Tame's own drawing of a remote, with the buttons where they are on the one that came with your box.
class _RemotePaint extends CustomPainter {
  final String lit;
  final bool shield;
  _RemotePaint(this.lit, this.shield);

  static const _ink = Color(0xFFE9EBEF);
  static const _dark = [Color(0xFF6A6E77), Color(0xFF33363C)];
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
            : (Paint()..shader = const RadialGradient(center: Alignment(-.2, -.45), radius: 1, colors: [Color(0xFF8F9299), Color(0xFF72757C), Color(0xFF53565D)], stops: [0, .6, 1]).createShader(all)));
    const from = {'right': -.24, 'down': .26, 'left': .76, 'up': 1.26};
    final inner = r * .4;
    if (from[lit] case final f?) {
      Paint side(bool glow) => Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = r - inner - 2
        ..color = Colors.white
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
    if (lit == 'ok') c.drawCircle(m, inner, _glowPaint);
    final mid = Rect.fromCircle(center: m, radius: inner);
    c.drawCircle(m, inner, _down(mid, lit == 'ok' ? const [Colors.white, Color(0xFFECECEE)] : _dark));
    c.drawCircle(m, inner, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..color = const Color(0x73000000));
  }

  @override
  void paint(Canvas c, Size s) {
    final w = shield ? 176.0 : s.width;
    c.save();
    c.translate((s.width - w) / 2, 0);
    final box = Rect.fromLTWH(0, 0, w, s.height);
    final body = RRect.fromRectAndRadius(box, Radius.circular(shield ? 24 : 46));
    c.drawRRect(body.shift(const Offset(8, 20)), Paint()
      ..color = const Color(0xB3000000)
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
