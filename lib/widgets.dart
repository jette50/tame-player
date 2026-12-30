import 'dart:async';
import 'dart:io' show Platform;
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart' show Player;
import 'package:media_kit_video/media_kit_video.dart';


import 'tame_premium_look.dart';
import 'theme.dart';
import 'xtream.dart';

String abbr(String n) {
  final s = n
      .split(RegExp(r'[\s&|:\-]+'))
      .where((w) => w.isNotEmpty)
      .map((w) => RegExp(r'^\d+$').hasMatch(w) ? w : w[0])
      .join()
      .toUpperCase();
  return s.length > 4 ? s.substring(0, 4) : s;
}

Color hueColor(int hue, double s, double l, [double a = 1]) =>
    HSLColor.fromAHSL(a, (hue % 360).toDouble(), s, l).toColor();

/// Channel logo, or colored initials when there is no logo.
class ChannelBadge extends StatelessWidget {
  final Channel ch;
  final double w, h, fontSize;
  const ChannelBadge({super.key, required this.ch, this.w = 54, this.h = 36, this.fontSize = 14});

  @override
  Widget build(BuildContext context) {
    final initials = Container(
      alignment: Alignment.center,
      color: hueColor(ch.hue, .5, .3),
      child: Text(abbr(ch.name), style: ts(fontSize, w: FontWeight.w800, c: Colors.white)),
    );
    final icon = ch.icon;
    return ClipRRect(
      borderRadius: BorderRadius.circular(h * 0.2),
      child: SizedBox(
        width: w,
        height: h,
        child: icon == null
            ? initials
            : Image.network(
                icon,
                fit: BoxFit.contain,
                // decode logos small: full-size art wastes memory on small TV boxes
                cacheWidth: 320,
                filterQuality: FilterQuality.medium,
                errorBuilder: (ctx, err, st) => initials,
              ),
      ),
    );
  }
}

/// A remote button and what it does.
class Kbd extends StatelessWidget {
  final String k, label;
  final Color labelColor;
  final bool strong; // on the guide the words sit right over it: bold, with a soft dark edge
  const Kbd(this.k, this.label, {super.key, this.labelColor = Colors.white, this.strong = false});
  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
        KeyCap(k),
        const SizedBox(width: 9),
        Text(label,
            style: strong
                ? ts(18, w: FontWeight.w700, c: Colors.white).copyWith(shadows: const [Shadow(color: Color(0xFF000000), offset: Offset(0, 1), blurRadius: 2), Shadow(color: Color(0xB3000000), blurRadius: 6)])
                : ts(18, w: FontWeight.w600, c: labelColor)),
      ]);
}

/// Unboxed button hints: the button name bright and bold, what it does quieter beside it.
class ClearHint extends StatelessWidget {
  final String keyName, label;
  const ClearHint(this.keyName, this.label, {super.key});
  static const _shade = [Shadow(color: Colors.black, blurRadius: 5)];
  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
    Text(keyName == 'BACK' ? 'Back' : keyName, style: ts(18, w: FontWeight.w700, c: Colors.white).copyWith(shadows: _shade)),
    const SizedBox(width: 8),
    Text(label, style: ts(17, w: FontWeight.w500, c: const Color(0xFFB9C0CA)).copyWith(shadows: _shade)),
  ]);
}

/// A row of button hints, in the middle of the screen.
class HintRow extends StatelessWidget {
  final List<Widget> kids;
  final double gap;
  const HintRow(this.kids, {super.key, this.gap = 38});
  @override
  Widget build(BuildContext context) => Center(
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            for (var i = 0; i < kids.length; i++) ...[if (i > 0) SizedBox(width: gap), kids[i]],
          ]),
        ),
      );
}

/// The round button on the remote, with the part you press lit up. The same on every remote, arrows or not.
class WheelKey extends StatelessWidget {
  final Set<String> lit; // left right up down ok
  final double size;
  const WheelKey(this.lit, {super.key, this.size = 31});
  @override
  Widget build(BuildContext context) => SizedBox.square(dimension: size, child: CustomPaint(painter: _WheelPainter(lit)));
}

class _WheelPainter extends CustomPainter {
  final Set<String> lit;
  const _WheelPainter(this.lit);
  @override
  void paint(Canvas c, Size s) {
    final m = s.center(Offset.zero), r = s.width / 2 - 1;
    // white, with a dark inside: easy to see on any color
    c.drawCircle(m, r, Paint()..color = const Color(0xE60E0E10));
    const from = {'right': -.25, 'down': .25, 'left': .75, 'up': 1.25};
    for (final e in from.entries) {
      if (!lit.contains(e.key)) continue;
      c.drawArc(Rect.fromCircle(center: m, radius: r * .7), e.value * math.pi, math.pi / 2, false,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = r * .4
            ..color = Colors.white);
    }
    c.drawCircle(m, r * .35, Paint()..color = lit.contains('ok') ? Colors.white : const Color(0x59FFFFFF));
    c.drawCircle(m, r, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = (s.width * .066).clamp(1.6, 4.0)
      ..color = Colors.white);
  }

  @override
  bool shouldRepaint(_WheelPainter o) => o.lit != lit;
}

/// A little see-through, charcoal, with a thin light edge: every message and card that comes up over the screen.
BoxDecoration glassBox({double radius = 13, double solid = .8}) => BoxDecoration(
      color: const Color(0xFF1B1E23).withValues(alpha: solid),
      borderRadius: BorderRadius.circular(radius),
      border: Border.all(color: const Color(0x4DFFFFFF)),
      boxShadow: const [BoxShadow(color: Color(0x80000000), blurRadius: 24, offset: Offset(0, 9))],
    );

/// Pop-ups and little messages: deep charcoal, lit from the top, with a fine bright edge that fades on its way down.
class LitBox extends StatelessWidget {
  final Widget child;
  final double radius;
  final EdgeInsets padding;
  final Gradient? surface;
  const LitBox({super.key, required this.child, this.radius = 18, this.padding = EdgeInsets.zero, this.surface});
  @override
  Widget build(BuildContext context) => DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(radius),
          gradient: surface ?? const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, stops: [0, .3, .75, 1], colors: [Color(0xFFD5D8DE), Color(0xFF62666F), Color(0xFF3C3F46), Color(0xFF6A6E77)]),
          boxShadow: const [
            BoxShadow(color: Color(0xCC000000), blurRadius: 46, offset: Offset(0, 24)),
            BoxShadow(color: Color(0x80000000), blurRadius: 12, offset: Offset(0, 5)),
          ],
        ),
        child: Padding(
          padding: EdgeInsets.all(surface == null ? 1.3 : 0),
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(radius - 1.3),
              gradient: surface ?? const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, stops: [0, .5, 1], colors: [Color(0xFF41454E), Color(0xFF26282D), Color(0xFF17181B)]),
            ),
            child: Padding(padding: padding, child: child),
          ),
        ),
      );
}

/// The Tame shield on its own little silver tile.
class SilverTile extends StatelessWidget {
  final double size;
  final Widget child;
  const SilverTile({super.key, required this.size, required this.child});
  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(size * .29),
          gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Colors.white, Color(0xFFCDD0D6)]),
          border: Border.all(color: Colors.white, width: size > 50 ? 1.2 : .8),
          boxShadow: [BoxShadow(color: const Color(0x99000000), blurRadius: size * .3, offset: Offset(0, size * .13))],
        ),
        child: child,
      );
}

/// An answer in a question box.
class _AnswerButton extends StatelessWidget {
  final String label;
  final bool on;
  final VoidCallback onTap;
  const _AnswerButton(this.label, {required this.on, required this.onTap});
  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: onTap,
        child: Container(
          height: 52,
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: on ? const [Colors.white, Color(0xFFE3E5E9)] : const [Color(0xFF50545D), Color(0xFF34373D)],
            ),
            border: on ? Border.all(color: Colors.white) : null,
            boxShadow: on
                ? const [BoxShadow(color: Color(0x99000000), blurRadius: 18, offset: Offset(0, 9)), BoxShadow(color: Color(0x40FFFFFF), blurRadius: 22)]
                : const [BoxShadow(color: Color(0x59000000), blurRadius: 10, offset: Offset(0, 5))],
          ),
          child: FittedBox(fit: BoxFit.scaleDown, child: Text(label, maxLines: 1, style: ts(20, w: FontWeight.w600, c: on ? TameText.inkOnWhite : Colors.white))),
        ),
      );
}

/// The one button size used everywhere.
class SlimButton extends StatelessWidget {
  final String label;
  final bool on; // the one you're on
  final bool lit; // switched on: a gold button with a check mark
  final Widget? icon;
  final double height;
  final bool wide;
  final VoidCallback? onTap;
  const SlimButton(this.label, {super.key, required this.on, this.lit = false, this.icon, this.height = 38, this.wide = false, this.onTap});
  @override
  Widget build(BuildContext context) {
    final ink = on || lit ? TameText.inkOnWhite : Colors.white;
    return GestureDetector(
      onTap: onTap,
      child: Container(
        height: height,
        padding: EdgeInsets.symmetric(horizontal: height * .42),
        decoration: BoxDecoration(
          color: on ? Colors.white : lit ? TameText.gold : const Color(0x24FFFFFF),
          borderRadius: BorderRadius.circular(height * .27),
          border: lit ? Border.all(color: TameText.gold, width: 2.4) : null,
        ),
        child: Row(mainAxisSize: wide ? MainAxisSize.max : MainAxisSize.min, mainAxisAlignment: MainAxisAlignment.center, children: [
          if (icon != null) ...[
            IconTheme(data: IconThemeData(size: height * .5, color: ink), child: icon!),
            const SizedBox(width: 7),
          ],
          Text(label, maxLines: 1, style: ts(height * .415, w: FontWeight.w600, c: ink)),
          if (lit) ...[const SizedBox(width: 6), Icon(Icons.check_rounded, size: height * .5, color: ink)],
        ]),
      ),
    );
  }
}

/// Solid charcoal with a thin light edge: buttons, labels and cards that look the same on every color theme.
BoxDecoration charcoalBox({double radius = 8, double edge = 1.4, Color line = const Color(0x6BFFFFFF)}) => BoxDecoration(
      gradient: const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Color(0xFF3B3E45), Color(0xFF24262B)],
      ),
      borderRadius: BorderRadius.circular(radius),
      border: Border.all(color: line, width: edge),
    );

/// NEW, PREMIERE and the like, the same size as the red LIVE label.
class NewLabel extends StatelessWidget {
  final String text;
  final double size;
  const NewLabel(this.text, {super.key, this.size = 14});
  @override
  Widget build(BuildContext context) => Container(
        padding: EdgeInsets.symmetric(horizontal: size * .5, vertical: size * .12),
        decoration: charcoalBox(radius: size * .43, edge: 1.2),
        child: Text(text.toUpperCase(), style: ts(size, w: FontWeight.w700, c: Colors.white)),
      );
}

/// A progress bar (orange on dark).
Widget progressBar(double width, double value) => Container(
      width: width,
      height: 6,
      decoration: BoxDecoration(color: const Color(0x66FFFFFF), borderRadius: BorderRadius.circular(3)),
      alignment: Alignment.centerLeft,
      child: FractionallySizedBox(
        widthFactor: value < 0 ? 0.0 : (value > 1 ? 1.0 : value),
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(3),
            color: const Color(0xFFF4752A),
          ),
        ),
      ),
    );

/// A focusable-looking row (silver + lift when selected), used in menus and settings.
class LiftItem extends StatelessWidget {
  final bool focused;
  final String fx;
  final Widget child;
  final VoidCallback? onTap;
  final EdgeInsets padding;
  const LiftItem({
    super.key,
    required this.focused,
    required this.fx,
    required this.child,
    this.onTap,
    this.padding = const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
  });

  @override
  Widget build(BuildContext context) {
    final lift = focused && fx != 'off';
    final r = BorderRadius.circular(focused ? 10 : 0);
    return GestureDetector(
      onTap: onTap,
      child: AnimatedScale(
        scale: lift ? 1.03 : 1,
        duration: const Duration(milliseconds: 150),
        child: Container(
          margin: EdgeInsets.symmetric(horizontal: focused ? 8 : 0),
          decoration: BoxDecoration(
            gradient: focused ? const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Colors.white, Color(0xFFEDECEC)]) : null,
            borderRadius: r,
            boxShadow: lift ? const [BoxShadow(color: Color(0x73000000), blurRadius: 26, offset: Offset(0, 12))] : null,
          ),
          child: ClipRRect(
            borderRadius: r,
            child: Stack(children: [
              if (lift)
                Positioned.fill(
                  child: IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          stops: const [0, 0.55],
                          colors: [Colors.white.withAlpha(100), Colors.white.withAlpha(0)],
                        ),
                      ),
                    ),
                  ),
                ),
              if (focused) Positioned(left: 0, top: 0, bottom: 0, width: 7, child: ColoredBox(color: TameLook.end)),
              Padding(
                padding: padding,
                child: DefaultTextStyle(
                  style: ts(20, w: focused ? FontWeight.w800 : FontWeight.w500, c: focused ? TP.selText : TP.text),
                  child: child,
                ),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}


/// A bookmark ribbon, filled when the channel is saved.
class FavMark extends StatelessWidget {
  final double size;
  final bool filled;
  final Color? color;
  const FavMark({super.key, this.size = 18, this.filled = true, this.color});

  @override
  Widget build(BuildContext context) {
    final mark = Icon(
      filled ? Icons.bookmark_rounded : Icons.bookmark_border_rounded,
      semanticLabel: filled ? 'Favorite' : 'Not saved to Favorites',
      size: size,
      color: color ?? (filled ? TameText.gold : TameText.secondary),
    );
    if (!filled) return mark;
    return TweenAnimationBuilder<double>(
      key: const ValueKey('fav-on'),
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 450),
      builder: (context, v, child) =>
          Transform.scale(scale: 1 + 0.35 * (v < 0.5 ? v / 0.5 : (1 - v) / 0.5), child: child),
      child: mark,
    );
  }
}

/// Splits a provider tag like "ᴺᵉʷ" or "ᴸᶦᵛᵉ" (tiny raised letters) off the end of a show title.
/// Returns the clean title and the tag word (NEW, LIVE, …) or null.
/// Provider names, tidied: "Adul_ Swim" → Adult Swim, "MTV_Classic" → MTV Classic.
final _xmas = RegExp(r'^\s*[(\[{|]?\s*(x-?mas|christmas)\s*[)\]}|:]+\s*|\s*[(\[{|]+\s*(x-?mas|christmas)\s*[)\]}|]*\s*$', caseSensitive: false);

/// "(Xmas) Hallmark" → "Hallmark": the tag says nothing about the channel.
String _noXmas(String n) {
  final t = n.replaceAll(_xmas, '').trim();
  return t.isEmpty ? n : t;
}

String tidyName(String n) => _noXmas(n)
    .replaceAll(RegExp(r'\bAdul_\s*Swim', caseSensitive: false), 'Adult Swim')
    .replaceAll('_', ' ')
    .replaceAll(RegExp(r'\s{2,}'), ' ')
    .trim();

/// Group names: also without "(Sports)" at the end, so long ones fit.
String tidyGroup(String n) {
  final t = tidyName(n).replaceFirst(RegExp(r'\s*\(sports?\)\s*$', caseSensitive: false), '');
  return t.isEmpty ? n : t;
}

/// Movie and network names: also "Abc" → ABC, "Amc+" → AMC+.
String tidyVod(String n) {
  const caps = {'abc', 'amc', 'bbc', 'bet', 'cbs', 'cnn', 'cw', 'espn', 'fx', 'hbo', 'hgtv', 'itv', 'mgm', 'mtv', 'nbc', 'nfl', 'own', 'pbs', 'sbs', 'tbs', 'tlc', 'tnt', 'tv', 'uk', 'usa', 'vh1', 'we', 'cbc', 'syfy', 'uktv', 'a&e'};
  return tidyGroup(n).split(' ').map((w) {
    final core = w.replaceAll('+', '').toLowerCase();
    return caps.contains(core) && core != 'we' && core != 'own' ? w.toUpperCase() : w;
  }).join(' ');
}

/// Listings that say nothing is on ("No Game Today") don't get the LIVE tag.
bool nothingOn(String title) =>
    RegExp(r'^\s*(no (game|games|event|events|match|matches|race|fight|program|programming)\b|off[ -]?air)', caseSensitive: false).hasMatch(title);

/// "NHL Hockey on 2026-12-27 at 08:00PM EST" → "NHL Hockey, Sunday, Dec 27 at 8:00 PM"
String tidyDates(String s) => s.replaceAllMapped(
      RegExp(r'(\s+on)?\s+(20\d\d)-(\d\d)-(\d\d)(?:\s+at)?\s+(\d{1,2}):(\d\d)\s*([AaPp][Mm])(\s+[A-Z]{2,4}\b)?'),
      (m) {
        const days = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];
        const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
        final mo = int.parse(m[3]!), d = int.parse(m[4]!);
        if (mo < 1 || mo > 12 || d < 1 || d > 31) return m[0]!;
        final day = DateTime(int.parse(m[2]!), mo, d);
        // the time zone only shows when it isn't yours
        final zone = (m[8] ?? '').trim();
        final z = zone.isEmpty || zone == day.timeZoneName ? '' : ' $zone';
        return '${m[1] == null ? ' ' : ', '}${days[day.weekday - 1]}, ${months[mo - 1]} $d at ${int.parse(m[5]!)}:${m[6]} ${m[7]!.toUpperCase()}$z';
      },
    );

(String, String?) splitTag(String title) {
  // tiny raised letters (ᴺᵉʷ) and small capitals (ʟɪᴠᴇ) that providers add to titles
  final m = RegExp(r'\s*([\u0250-\u02FF\u1D00-\u1DBF\u2070-\u209F\u2C7C\u2C7D\uA7F8-\uA7FF]{2,})\s*$').firstMatch(title);
  if (m == null) return (title, null);
  const letters = {
    'ᴬ': 'A', 'ᵃ': 'A', 'ᴀ': 'A', 'ᴮ': 'B', 'ᵇ': 'B', 'ʙ': 'B', 'ᶜ': 'C', 'ᴄ': 'C', 'ᴰ': 'D', 'ᵈ': 'D', 'ᴅ': 'D',
    'ᴱ': 'E', 'ᵉ': 'E', 'ᴇ': 'E', 'ᶠ': 'F', 'ꜰ': 'F', 'ᴳ': 'G', 'ᵍ': 'G', 'ɢ': 'G', 'ᴴ': 'H', 'ʰ': 'H', 'ʜ': 'H',
    'ᴵ': 'I', 'ᶦ': 'I', 'ⁱ': 'I', 'ɪ': 'I', 'ᴶ': 'J', 'ʲ': 'J', 'ᴊ': 'J', 'ᴷ': 'K', 'ᵏ': 'K', 'ᴋ': 'K',
    'ᴸ': 'L', 'ˡ': 'L', 'ʟ': 'L', 'ᴹ': 'M', 'ᵐ': 'M', 'ᴍ': 'M', 'ᴺ': 'N', 'ⁿ': 'N', 'ɴ': 'N', 'ᴼ': 'O', 'ᵒ': 'O', 'ᴏ': 'O',
    'ᴾ': 'P', 'ᵖ': 'P', 'ᴘ': 'P', 'ᴿ': 'R', 'ʳ': 'R', 'ʀ': 'R', 'ˢ': 'S', 'ꜱ': 'S', 'ᵀ': 'T', 'ᵗ': 'T', 'ᴛ': 'T',
    'ᵁ': 'U', 'ᵘ': 'U', 'ᴜ': 'U', 'ⱽ': 'V', 'ᵛ': 'V', 'ᴠ': 'V', 'ᵂ': 'W', 'ʷ': 'W', 'ᴡ': 'W', 'ˣ': 'X', 'ʸ': 'Y', 'ʏ': 'Y', 'ᶻ': 'Z', 'ᴢ': 'Z',
  };
  final raw = m.group(1)!;
  final word = raw.split('').map((c) => letters[c] ?? '').join();
  if (word.length < 2) return (title, null);
  return (title.substring(0, m.start).trimRight(), word);
}

/// Small soft-gold word shown after a show title (New, Live…): no box, not bold.
class TagPill extends StatelessWidget {
  final String text;
  final double scale;
  const TagPill(this.text, {super.key, this.scale = 1});
  @override
  Widget build(BuildContext context) {
    final word = text.isEmpty ? text : text[0].toUpperCase() + text.substring(1).toLowerCase();
    return Transform.translate(
      offset: Offset(0, -5 * scale),
      child: Text(word, style: ts(10 * scale, w: FontWeight.w400, c: TP.softGold)),
    );
  }
}


/// Gets the place for the picture ready before a channel starts. Without this the box sets the picture up
/// twice (once to learn its size, then again), which is slower and could leave a channel stuck.
Future<void> readyPicture(Player p, VideoController vc, {int w = 1280, int h = 720}) async {
  if (!Platform.isAndroid) return;
  _holdSurface(p, vc);
  try {
    final handle = await p.handle.timeout(const Duration(seconds: 3));
    await vc.platform.future.timeout(const Duration(seconds: 3));
    await const MethodChannel('com.alexmercerind/media_kit_video').invokeMethod(
        'VideoOutputManager.SetSurfaceSize', {'handle': '$handle', 'width': '$w', 'height': '$h'}).timeout(const Duration(seconds: 2));
    for (var i = 0; i < 20 && vc.rect.value == null; i++) {
      await Future.delayed(const Duration(milliseconds: 25));
    }
    await Future.delayed(const Duration(milliseconds: 60));
  } catch (_) {}
}

/// Keeps one picture surface for as long as the player lives. The video library throws the surface away and makes a
/// new one whenever a channel comes in at another size, while the box's video chip is still drawing on the old one.
/// With two channels up that could take the whole app down. The chip draws any size on the surface it has, so only
/// the shape on the screen has to change. Must be called right after the controller is made, to be first in line.
void _holdSurface(Player p, VideoController vc) {
  dynamic pc;
  vc.platform.future.then((c) {
    if (c is PlatformVideoController && c.configuration.vo == 'mediacodec_embed') pc = c;
  }).catchError((_) {});
  p.stream.videoParams.listen((v) {
    final c = pc;
    if (c == null || p.platform == null) return;
    final turned = v.rotate == 90 || v.rotate == 270;
    final w = (turned ? v.dh : v.dw) ?? 0, h = (turned ? v.dw : v.dh) ?? 0;
    if (w <= 0 || h <= 0) return;
    try {
      if (((c.wid.value as int?) ?? 0) == 0) return; // no surface yet: let the library make one
      c.rect.value = Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble());
    } catch (_) {}
  });
}

/// Lets go of a player for good, but only once its video has really stopped. Throwing one away while the video chip
/// is still busy with it closes the whole app; one that never stops is left alone instead.
/// [turn] waits for its place in line, where players are opened and closed one at a time.
Future<void> letGoOf(Player p, {void Function(Future<void> Function())? turn}) async {
  var quiet = false;
  // the engine answers the second stop only after it has finished taking the channel down for the first
  final done = p.stop().then((_) => p.stop()).then((_) => quiet = true).catchError((_) => false);
  await Future.any([done, Future.delayed(const Duration(seconds: 3))]);
  unawaited(() async {
    await done;
    if (!quiet) return debugPrint('tame: a player never stopped, left alone');
    await Future.delayed(const Duration(milliseconds: 1500)); // after the picture has left the screen
    Future<void> away() async {
      try {
        await p.dispose().timeout(const Duration(seconds: 3));
      } catch (_) {}
    }

    turn == null ? await away() : turn(away);
  }());
}

/// The picture size to get ready for: the same as last time, which it nearly always is.
(int, int) sizeFrom(String saved) {
  final s = saved.split('x').map(int.tryParse).toList();
  return s.length == 2 && s[0] != null && s[1] != null ? (s[0]!, s[1]!) : (1280, 720);
}

/// How video is drawn. On Android TV boxes the "fast" path hands the stream straight to the
/// box's hardware decoder and onto the screen (no copying frames around), which keeps
/// live TV smooth and in sync on a Shield or Onn.
/// If a channel won't play that way, the app tries again with [compat], the slower but safer way.
VideoControllerConfiguration videoConfig({bool compat = false}) {
  if (Platform.isAndroid) {
    return compat
        ? const VideoControllerConfiguration()
        : const VideoControllerConfiguration(vo: 'mediacodec_embed', hwdec: 'mediacodec');
  }
  return VideoControllerConfiguration(enableHardwareAcceleration: !compat);
}


/// Compact translucent remote keycaps. Symbols are vector icons, not font-dependent arrows or emoji.
class KeyCap extends StatelessWidget {
  final String k;
  const KeyCap(this.k, {super.key});
  @override
  Widget build(BuildContext context) {
    final name = k.toLowerCase() == 'back' ? 'Back' : k;
    final icons = switch (name) {
      '◀' || '←' => const [Icons.arrow_back_rounded],
      '▶' || '→' => const [Icons.arrow_forward_rounded],
      '◀▶' || '←→' => const [Icons.arrow_back_rounded, Icons.arrow_forward_rounded],
      '▲▼' || '↑↓' => const [Icons.arrow_upward_rounded, Icons.arrow_downward_rounded],
      '▲' || '↑' => const [Icons.arrow_upward_rounded],
      '▼' || '↓' => const [Icons.arrow_downward_rounded],
      'Back' => const [Icons.reply_rounded],
      _ => const <IconData>[],
    };
    return Container(
      height: 30,
      constraints: const BoxConstraints(minWidth: 43),
      padding: const EdgeInsets.symmetric(horizontal: 9),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: const Color(0x38FFFFFF), borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0x35FFFFFF)),
      ),
      child: icons.isEmpty
          ? Text(name, style: ts(17, w: FontWeight.w700, c: Colors.white))
          : Row(mainAxisSize: MainAxisSize.min, children: [
              for (final icon in icons) Icon(icon, size: 22, color: Colors.white),
            ]),
    );
  }
}

/// Knows a held button from quick taps. Most remotes say "still held"; some wheels send a fast
/// string of separate presses instead, faster and shorter than a thumb can tap.
/// Goes by when the button was really pressed, not by when a busy screen got around to reading it.
class HoldSense {
  static final Stopwatch _clock = Stopwatch()..start();
  // Android stamps its keys in milliseconds, but Flutter hands them over as if they were microseconds
  static int _at(KeyEvent e) => Platform.isAndroid ? e.timeStamp.inMicroseconds : _clock.elapsedMilliseconds;

  /// How long a press has to last, in milliseconds. Back needs longer: a slow press must never count as a hold.
  final int? least;
  HoldSense({this.least});

  int _start = 0, _down = 0, _up = 0, _n = 0;
  bool _any = false, _blink = false, _repeated = false, _long = false;
  bool get blink => _blink; // let go faster than a thumb can
  bool repeats = false; // this remote says "still held", so a tap never has to wait to be sure
  bool fired = false; // this press has become a hold
  bool isNew = false; // the first signal of a press

  /// Feed it every down and repeat. True at the moment the press becomes a hold.
  bool down(KeyEvent e) {
    final t = _at(e);
    final repeat = e is KeyRepeatEvent;
    final gap = (t - _down).abs();
    // a thumb can lose the button for a moment in the middle of a long press
    final lost = !repeat && _long && !fired && (t - _up).abs() < 90;
    isNew = !_any || (!repeat && !lost && (_repeated || !(gap < 150 || (gap < 260 && _blink))));
    if (isNew) {
      _start = t;
      _n = 0;
      fired = false;
      _repeated = false;
    }
    _any = true;
    if (repeat) {
      _repeated = true;
      repeats = true;
    } else {
      _down = t;
    }
    _n++;
    // "still held" is only ever sent after a real hold; a string of quick presses has to last a bit longer
    return _check(t, repeat ? 330 : 430, repeat || lost || _n >= 4);
  }

  /// Feed it the release. True when the press turns out to have been a hold all along: a busy box can
  /// skip every "still held" in between, but the times on the press and the release are still right.
  bool up(KeyEvent e) {
    _up = _at(e);
    _blink = _up - _down < 25;
    _long = _up - _down > 150;
    return _check(_up, 480, _up - _down >= 480);
  }

  /// Another button on the wheel was touched while this one was held (a thumb that slid). Same hold, same clock.
  bool slip(KeyEvent e) {
    _up = _at(e);
    return _check(_up, 430, true);
  }

  /// How long ago this button was let go, by the times on the buttons themselves.
  int sinceUp(KeyEvent e) => _at(e) - _up;
  int get lasted => _up - _start;

  bool _check(int t, int ms, bool sure) {
    if (fired || !sure || t - _start < (least ?? ms)) return false;
    return fired = true;
  }
}

/// Keeps the highlighted row of a list in the middle of the view. The list moves together with the highlight:
/// at once while you scroll fast or jump from the last to the first, and with a short glide for a single press.
class Follow {
  final ScrollController list = ScrollController();
  DateTime _last = DateTime(2000);
  int _at = 0;

  void to(int i, double rowH) {
    void go() {
      if (!list.hasClients || !list.position.hasContentDimensions) return;
      final p = list.position;
      final t = (i * rowH + rowH / 2 - p.viewportDimension / 2).clamp(0.0, p.maxScrollExtent).toDouble();
      final now = DateTime.now();
      final quick = now.difference(_last).inMilliseconds < 260 || (i - _at).abs() > 1;
      _last = now;
      _at = i;
      if (quick) {
        list.jumpTo(t);
      } else {
        list.animateTo(t, duration: const Duration(milliseconds: 120), curve: Curves.easeOut);
      }
    }

    if (list.hasClients && list.position.hasContentDimensions) {
      go(); // before the next frame is drawn, so the highlight never shows without its row
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) => go());
    }
  }

  /// For a list that is just being put on the screen.
  void fresh(int i, double rowH) => WidgetsBinding.instance.addPostFrameCallback((_) {
        _last = DateTime.now();
        to(i, rowH);
      });

  void dispose() => list.dispose();
}

/// A tile with depth: the one you're on rises toward you, with a soft shadow under it and light along the top.
class Lift3D extends StatelessWidget {
  final bool focused, ring;
  final double radius, grow;
  final Widget child;
  const Lift3D({super.key, required this.focused, required this.child, this.radius = 16, this.grow = 1.08, this.ring = true});

  @override
  Widget build(BuildContext context) {
    final r = BorderRadius.circular(radius);
    return AnimatedScale(
      scale: focused ? grow : 1,
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOutCubic,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: r,
          boxShadow: focused
              ? const [
                  BoxShadow(color: Color(0xCC000000), blurRadius: 40, offset: Offset(0, 24)),
                  BoxShadow(color: Color(0x80000000), blurRadius: 9, offset: Offset(0, 5)),
                ]
              : const [BoxShadow(color: Color(0x4D000000), blurRadius: 9, offset: Offset(0, 4))],
        ),
        child: ClipRRect(
          borderRadius: r,
          child: Stack(fit: StackFit.expand, children: [
            child,
            IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: const Alignment(.1, .6),
                    colors: [Color(focused ? 0x38FFFFFF : 0x0FFFFFFF), const Color(0x00FFFFFF)],
                  ),
                ),
              ),
            ),
            if (ring)
              IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: r,
                    border: Border.all(color: focused ? Colors.white : const Color(0x24FFFFFF), width: focused ? 3 : 1),
                  ),
                ),
              ),
          ]),
        ),
      ),
    );
  }
}

/// "Takedown - S01E01 - Dump Truck Guy" → "Dump Truck Guy": the show and number are already on the screen.
String tidyEpisode(String title, String show) {
  var t = title.trim();
  if (show.isNotEmpty && t.toLowerCase().startsWith(show.toLowerCase())) {
    final rest = t.substring(show.length);
    if (RegExp(r'^\s*($|[-–:·|(]|[Ss]\d{1,2}\s*[Ee]\d)').hasMatch(rest)) t = rest;
  }
  return t
      .replaceFirst(RegExp(r'^[\s\-–:·|]*(\((19|20)\d\d\))?[\s\-–:·|]*'), '')
      .replaceFirst(RegExp(r'^[Ss]\d{1,2}\s*[Ee]\d{1,4}[\s\-–:·|.]*'), '')
      .trim();
}

/// Artwork from the big movie picture site comes in several sizes: ask for a sharp one.
String sharp(String url, {bool wide = false}) => url.replaceFirstMapped(
    RegExp(r'(image\.tmdb\.org/t/p/)w(\d+)(?=/)'),
    (m) => int.parse(m[2]!) < (wide ? 1280 : 500) ? '${m[1]}${wide ? 'w1280' : 'w500'}' : m[0]!);


/// Captions: big white letters with a soft dark edge, no box behind them.
SubtitleViewConfiguration captionLook(String size, {double lift = 0}) => SubtitleViewConfiguration(
      style: TextStyle(
        fontFamily: 'Roboto',
        fontSize: const {'m': 38.0, 'xl': 66.0}[size] ?? 52.0,
        height: 1.25,
        fontWeight: FontWeight.w600,
        color: Colors.white,
        decoration: TextDecoration.none,
        shadows: const [
          Shadow(color: Color(0xE6000000), blurRadius: 3, offset: Offset(1.5, 1.5)),
          Shadow(color: Color(0xE6000000), blurRadius: 3, offset: Offset(-1.5, -1.5)),
          Shadow(color: Color(0xE6000000), blurRadius: 3, offset: Offset(1.5, -1.5)),
          Shadow(color: Color(0xE6000000), blurRadius: 3, offset: Offset(-1.5, 1.5)),
          Shadow(color: Color(0x99000000), blurRadius: 14),
        ],
      ),
      padding: EdgeInsets.fromLTRB(40, 0, 40, 40 + lift),
    );

/// The same little message everywhere: one slim line at the bottom, in the middle.
class NoteBar extends StatelessWidget {
  final String text;
  const NoteBar(this.text, {super.key});
  @override
  Widget build(BuildContext context) => Container(
        constraints: const BoxConstraints(maxWidth: 760),
        height: 48,
        child: LitBox(
          radius: 15,
          padding: const EdgeInsets.fromLTRB(9, 0, 20, 0),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
          SilverTile(size: 31, child: Image.asset('assets/logo.png', width: 20, filterQuality: FilterQuality.medium)),
          const SizedBox(width: 12),
          Flexible(child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(18, w: FontWeight.w600, c: Colors.white))),
        ])),
      );
}

/// Where a [NoteBar] goes on any page.
class NoteSpot extends StatelessWidget {
  final String? text;
  final double bottom, right; // [right]: keeps clear of a side panel
  const NoteSpot(this.text, {super.key, this.bottom = 16, this.right = 0});
  @override
  Widget build(BuildContext context) => Positioned(
        left: 0,
        right: right,
        bottom: bottom,
        child: IgnorePointer(
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 200),
            child: text == null ? const SizedBox(height: 48) : Center(key: ValueKey(text), child: NoteBar(text!)),
          ),
        ),
      );
}

/// "Are you sure?": a charcoal box that owns the screen. The safe answer is on the left.
class AskBox extends StatelessWidget {
  final String title, sub;
  final List<String> options;
  final int at;
  final bool ends; // the last answer ends something: a hint of orange
  final void Function(int) onTap;
  final Gradient? surface;
  AskBox({super.key, required this.title, required this.sub, this.surface, String no = '', String yes = '', List<String>? options, required this.at, required this.onTap, this.ends = true})
      : options = options ?? [no, yes];

  @override
  Widget build(BuildContext context) {
    final many = options.length > 2;
    final steps = sub.contains('\n1.'); // something to follow, line by line
    Widget btn(int i) => _AnswerButton(options[i], on: at == i, onTap: () => onTap(i));
    return ColoredBox(
      color: const Color(0xB3050608), // the screen behind goes darker, so the box owns it
      child: Center(
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: .95, end: 1),
          duration: const Duration(milliseconds: 170),
          curve: Curves.easeOutCubic,
          builder: (context, v, child) => Transform.scale(scale: v, child: child),
          child: SizedBox(
            width: many ? 390 : steps ? 560 : 450,
            child: Stack(clipBehavior: Clip.none, alignment: Alignment.topCenter, children: [
              LitBox(
                surface: surface,
                radius: 26,
                padding: const EdgeInsets.fromLTRB(28, 54, 28, 28),
                child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(title, textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis, style: ts(27, w: FontWeight.w700, c: Colors.white)),
              if (sub.isNotEmpty) ...[
                const SizedBox(height: 7),
                Text(sub, textAlign: steps ? TextAlign.left : TextAlign.center, style: ts(steps ? 18 : 17, c: const Color(0xD9FFFFFF), h: steps ? 1.45 : 1.35)),
              ],
              const SizedBox(height: 24),
              if (many)
                for (var i = 0; i < options.length; i++) Padding(padding: EdgeInsets.only(top: i == 0 ? 0 : 9), child: btn(i))
              else
                Row(children: [Expanded(child: btn(0)), const SizedBox(width: 14), Expanded(child: btn(1))]),
            ]),
              ),
              Positioned(top: -38, child: SilverTile(size: 76, child: Image.asset('assets/logo.png', width: 49, filterQuality: FilterQuality.medium))),
            ]),
          ),
        ),
      ),
    );
  }
}

/// The update while it downloads: the same box as the questions, with the progress in it and nothing to press.
class UpdateCard extends StatelessWidget {
  final double progress;
  final Gradient? surface;
  const UpdateCard(this.progress, {super.key, this.surface});

  @override
  Widget build(BuildContext context) {
    final done = progress >= 1;
    return ColoredBox(
      color: const Color(0xB3050608),
      child: Center(
        child: SizedBox(
          width: 450,
          child: Stack(clipBehavior: Clip.none, alignment: Alignment.topCenter, children: [
            LitBox(
              surface: surface,
              radius: 26,
              padding: const EdgeInsets.fromLTRB(34, 54, 34, 32),
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text(done ? (Platform.isAndroid ? 'Opening the install screen' : 'Installing the update') : 'Downloading the update', textAlign: TextAlign.center, style: ts(27, w: FontWeight.w700, c: Colors.white)),
                const SizedBox(height: 22),
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(value: progress.clamp(0, 1).toDouble(), minHeight: 8, color: TameText.progress, backgroundColor: const Color(0x33FFFFFF)),
                ),
                const SizedBox(height: 12),
                Text(done ? (Platform.isAndroid ? 'Please wait, then choose Update' : 'Almost done') : '${(progress * 100).round()}%', textAlign: TextAlign.center, style: ts(18, w: FontWeight.w600, c: const Color(0xD9FFFFFF))),
              ]),
            ),
            Positioned(top: -38, child: SilverTile(size: 76, child: Image.asset('assets/logo.png', width: 49, filterQuality: FilterQuality.medium))),
          ]),
        ),
      ),
    );
  }
}
