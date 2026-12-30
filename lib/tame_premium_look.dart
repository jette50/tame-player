// Tamé Player — "premium look" kit (Apple TV style)
// --------------------------------------------------
// Drop-in, self-contained. Nothing here replaces existing code: add this file,
// then use these widgets/colors where the guide screen draws its background,
// tiles and selection. Requires only Flutter (no extra packages).
//
// Three looks are included (switchable): Sapphire & gold, Sapphire to violet, Twilight.

import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

/// One look: page background, base color the backdrop fades into, and the single accent color.
class TameLook {
  final String name;
  final Color
  base; // the color the backdrop fades into (bottom and left of the screen)
  final Gradient background; // page background behind everything
  final Color accent; // the ONE accent color: "Playing", now-line, progress dot
  final Color? glow; // soft light behind the top of the guide (none on most looks)
  final Color edge; // left edge of the selected show
  final Color dot; // marks the channel playing in the preview
  final Color tag; // "New", marks in the side panels
  final Color watching; // the "Watching" label
  final Color bar; // how far along the show is
  final Color time; // start and end times, quieter than the title
  final Color about; // the show's description
  final Color selected; // title on the white selected show
  final Color selectedSub; // times on the white selected show
  const TameLook(
    this.name,
    this.base,
    this.background,
    this.accent, {
    this.glow,
    this.edge = const Color(0xFFE08A2C),
    this.dot = const Color(0xFFFF8A2B),
    this.tag = const Color(0xFFE08A2C),
    this.watching = const Color(0xFFF0A04B),
    this.bar = const Color(0xFFE08A2C),
    this.time = TameText.time,
    this.about = const Color(0xFF9FB4D3),
    this.selected = TameText.onSelected,
    this.selectedSub = TameText.onSelectedSub,
    this.lit,
    this.later,
    this.panel,
    this.strip,
  });

  final LinearGradient? lit, later; // the shows: on now, and later
  final LinearGradient? panel, strip; // the side panels, and the channel you're on: a shade lighter than the page

  /// The left end of the white line you're on: it goes with the theme, on every page.
  static Color end = cocoa.edge;

  /// Cocoa with a warm glow and burnt orange.
  static const cocoa = TameLook(
    'Cocoa & burnt orange',
    Color(0xFF28190F),
    LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF402619), Color(0xFF28190F), Color(0xFF130B07)], stops: [0, 0.46, 1]),
    Color(0xFFF2C14E),
    glow: Color(0xFF52301A),
    edge: Color(0xFFC8551B),
    dot: Color(0xFFD2601F),
    tag: Color(0xFFE07A3C),
    watching: Color(0xFFE07A3C),
    bar: Color(0xFFF2C14E),
    time: Color(0xFFDCC6B4),
    about: Color(0xFFCDB6A4),
    selected: Color(0xFF160C09),
    selectedSub: Color(0xFF5D4A42),
  );

  /// The purple tone from the browser demo, alongside the original warm Cocoa.
  static const plum = TameLook(
    'Plum',
    Color(0xFF241522),
    LinearGradient(
      begin: Alignment.topRight,
      end: Alignment.bottomLeft,
      colors: [Color(0xFF683E51), Color(0xFF2D1929), Color(0xFF130D18)],
      stops: [0, .55, 1],
    ),
    Color(0xFFF3B1D2),
    glow: Color(0xFF683E51),
    edge: Color(0xFFAA577F),
    tag: Color(0xFFF3B1D2),
    watching: Color(0xFFF3B1D2),
    time: Color(0xFFE2CDD8),
    about: Color(0xFFE0CAD7),
  );

  // The original picks from the color demo (exact demo colors). On TVs, tvCorrected() is applied so the
  // screen shows these colors instead of brightening them into electric blue.
  static const sapphire = TameLook(
    'Royal blue',
    Color(0xFF0D1D49),
    LinearGradient(begin: Alignment.topRight, end: Alignment.bottomLeft, colors: [Color(0xFF1F3676), Color(0xFF162657), Color(0xFF0D1D49), Color(0xFF080F27)], stops: [0, 0.3, 0.68, 1]),
    Color(0xFFF2C14E),
    edge: Color(0xFF2F7BE0),
    watching: Color(0xFFA8CAFF),
  );

  static const slateNavy = TameLook(
    'Slate navy',
    Color(0xFF111D30),
    LinearGradient(begin: Alignment.topRight, end: Alignment.bottomLeft, colors: [Color(0xFF1A2A42), Color(0xFF111D30), Color(0xFF0B1422)], stops: [0, 0.55, 1]),
    Color(0xFFE08A2C),
    edge: Color(0xFF4A82C4),
    watching: Color(0xFFB9D1F2),
  );

  static const duskBlue = TameLook(
    'Dusk blue',
    Color(0xFF2C4057),
    LinearGradient(begin: Alignment.topRight, end: Alignment.bottomLeft, colors: [Color(0xFF344E62), Color(0xFF2C4057), Color(0xFF182A3B)], stops: [0, 0.55, 1]),
    Color(0xFFE08A2C),
    edge: Color(0xFF5B8AD4),
    watching: Color(0xFFC2CEFF),
  );

  static const twilight = TameLook(
    'Twilight',
    Color(0xFF1E1F55),
    LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF0B1A4F), Color(0xFF1E1F55), Color(0xFF4A2A55), Color(0xFF6A3550)], stops: [0, 0.45, 0.8, 1]),
    Color(0xFFFFB07A),
    edge: Color(0xFFB4548F),
    watching: Color(0xFFEDB8FB),
  );

  /// For people who don't want a color: a soft dark gray, never flat black.
  static const charcoal = TameLook(
    'Charcoal',
    Color(0xFF24272C),
    LinearGradient(begin: Alignment(-0.5, -1), end: Alignment(0.5, 1), colors: [Color(0xFF3A3E45), Color(0xFF24272C), Color(0xFF14161A)], stops: [0, 0.48, 1]),
    Color(0xFFF2C14E),
    time: Color(0xFFC4C8CF),
    about: Color(0xFFB9BEC6),
    edge: Color(0xFF9AA0AA),
    watching: Color(0xFFE1E7EE),
  );

  static const indigo = TameLook(
    'Royal indigo', Color(0xFF171A40),
    LinearGradient(begin: Alignment.topRight, end: Alignment.bottomLeft,
      colors: [Color(0xFF303472), Color(0xFF171A40), Color(0xFF0D1024)], stops: [0, .55, 1]),
    Color(0xFFE08A2C),
  );

  static const amethyst = TameLook(
    'Amethyst', Color(0xFF291C3B),
    LinearGradient(begin: Alignment.topRight, end: Alignment.bottomLeft,
      colors: [Color(0xFF503761), Color(0xFF291C3B), Color(0xFF160F23)], stops: [0, .55, 1]),
    Color(0xFFE08A2C),
  );

  static const emerald = TameLook(
    'Emerald', Color(0xFF102D28),
    LinearGradient(begin: Alignment.topRight, end: Alignment.bottomLeft,
      colors: [Color(0xFF225146), Color(0xFF102D28), Color(0xFF081A17)], stops: [0, .55, 1]),
    Color(0xFFE08A2C),
  );

  static const burgundy = TameLook(
    'Burgundy', Color(0xFF321A25),
    LinearGradient(begin: Alignment.topRight, end: Alignment.bottomLeft,
      colors: [Color(0xFF603140), Color(0xFF321A25), Color(0xFF180C13)], stops: [0, .55, 1]),
    Color(0xFFE08A2C),
  );

  static const espresso = TameLook(
    'Espresso', Color(0xFF1A1614),
    LinearGradient(begin: Alignment.topRight, end: Alignment.bottomLeft,
      colors: [Color(0xFF2B221E), Color(0xFF1A1614), Color(0xFF0E0D0C)], stops: [0, .55, 1]),
    Color(0xFFE08A2C),
  );

  static const graphite = TameLook(
    'Graphite', Color(0xFF17181B),
    LinearGradient(begin: Alignment.topRight, end: Alignment.bottomLeft,
      colors: [Color(0xFF26282C), Color(0xFF17181B), Color(0xFF0B0C0E)], stops: [0, .55, 1]),
    Color(0xFFE08A2C),
  );

  static const midnight = TameLook(
    'Midnight navy', Color(0xFF111A2E),
    LinearGradient(begin: Alignment.topRight, end: Alignment.bottomLeft,
      colors: [Color(0xFF1C2A46), Color(0xFF111A2E), Color(0xFF090E1A)], stops: [0, .55, 1]),
    Color(0xFFE08A2C),
  );

  static const slateBlue = TameLook(
    'Slate blue', Color(0xFF202B37),
    LinearGradient(begin: Alignment.topRight, end: Alignment.bottomLeft,
      colors: [Color(0xFF30404F), Color(0xFF202B37), Color(0xFF121922)], stops: [0, .55, 1]),
    Color(0xFFE08A2C),
  );

  static const byId = {
    'espresso': espresso,
    'graphite': graphite,
    'midnight': midnight,
    'slateblue': slateBlue,
    'cocoa': cocoa,
    'charcoal': charcoal,
    'sapphire': sapphire,
    'slate': slateNavy,
    'dusk': duskBlue,
    'indigo': indigo,
    'amethyst': amethyst,
    'emerald': emerald,
    'burgundy': burgundy,
  };

  /// Colors that are gone go to the one that looks the most like them.
  static const _was = {'bronze': 'cocoa', 'sapgold': 'sapphire', 'sapviolet': 'sapphire', 'royalnight': 'slate', 'storm': 'dusk', 'plum': 'slate', 'twilight': 'sapphire'};
  static String idOf(String saved) => byId.containsKey(saved) ? saved : _was[saved] ?? 'espresso';

  /// Every theme sits on the same quiet, near-black with a hint of its own color (cocoa becomes espresso).
  /// What lies on top is a shade lighter, and the shows that are on right now are the lightest.
  /// [k] brightens or darkens it a little. [tv]: a TV shows these colors much lighter and grayer than a laptop
  /// (measured on hers), so there they're darker and richer. The page itself is the same near-black everywhere.
  TameLook deep(double k, {bool tv = false}) {
    final g = background as LinearGradient;
    Color corrected(Color color) {
      final h = HSLColor.fromColor(color);
      return h.withLightness((h.lightness * k * (tv ? (name == cocoa.name ? .70 : .90) : 1.0)).clamp(0.0, 1.0))
          .withSaturation((h.saturation * (tv ? (name == cocoa.name ? 1.18 : 1.06) : 1.0)).clamp(0.0, 1.0)).toColor();
    }
    final top = corrected(g.colors.first);
    final core = corrected(base);
    final bottom = corrected(g.colors.last);
    Color mix(Color c, double a) => Color.alphaBlend(Colors.white.withValues(alpha: a), c);
    LinearGradient down(List<Color> colors) => LinearGradient(
      begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: colors);
    return TameLook(name, core,
      LinearGradient(begin: g.begin, end: g.end, colors: [for (final c in g.colors) corrected(c)], stops: g.stops),
      accent, glow: glow == null ? null : corrected(glow!),
      edge: const Color(0xFFC8551B), dot: dot, tag: tag, watching: watching,
      bar: bar, time: const Color(0xFFE3E8F0), about: const Color(0xFFD1D9E4),
      selected: selected, selectedSub: selectedSub,
      lit: down([mix(top, .10), mix(core, .12), mix(core, .06)]),
      later: down([mix(core, .065), mix(core, .04), mix(bottom, .05)]),
      panel: down([mix(top, .045).withValues(alpha: .985), mix(core, .06).withValues(alpha: .98), mix(bottom, .04).withValues(alpha: .98)]),
      strip: down([mix(top, .18), mix(core, .10)]));
  }

  /// Pre-darken and calm the colors for TVs that boost brightness and saturation (Samsung "vivid"),
  /// so what shows on the TV matches the demo. strength 0 = no change.
  TameLook tvCorrected(double strength) {
    if (strength <= 0) return this;
    Color fix(Color c) {
      final h = HSLColor.fromColor(c);
      // The TV lifts dark colors and washes them toward gray: darken, and keep (slightly boost) the color.
      final blue = (h.hue > 200 && h.hue < 290) ? 1.0 : 0.9;
      final k = strength * blue;
      // Browns lose the most: the TV turns them into gray taupe with a pink edge. Cocoa gets extra color,
      // leaning a little toward orange, so it still reads as brown.
      final warm = glow != null;
      return h
          .withHue((h.hue + (warm ? 4 * strength : 0)) % 360)
          .withLightness((h.lightness * (1 - 0.35 * k)).clamp(0.0, 1.0))
          .withSaturation((h.saturation * (1 + (warm ? 0.4 : 0.12) * strength)).clamp(0.0, 1.0))
          .toColor();
    }
    final g = background as LinearGradient;
    return TameLook(
      name,
      fix(base),
      LinearGradient(begin: g.begin, end: g.end, colors: [for (final c in g.colors) fix(c)], stops: g.stops),
      accent,
      glow: glow == null ? null : fix(glow!),
      edge: edge,
      dot: dot,
      tag: tag,
      watching: watching,
      bar: bar,
      time: time,
      about: about,
      selected: selected,
      selectedSub: selectedSub,
    );
  }
}

/// The soft light behind the top of the guide: a wide, flat oval that fades to nothing.
class LookGlow extends StatelessWidget {
  final Color color;
  const LookGlow(this.color, {super.key});
  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      gradient: RadialGradient(
        center: const Alignment(0.48, -1.16),
        radius: 1.055,
        colors: [color.withValues(alpha: 0.38), color.withValues(alpha: 0.14), color.withValues(alpha: 0)],
        stops: const [0, 0.55, 1],
        transform: const _Flatten(0.33, -1.16),
      ),
    ),
  );
}

/// Squashes a round gradient into a wide oval around its own center.
class _Flatten extends GradientTransform {
  final double amount;
  final double centerY; // the gradient's Alignment.y
  const _Flatten(this.amount, this.centerY);
  @override
  Matrix4 transform(Rect bounds, {TextDirection? textDirection}) {
    final cy = bounds.center.dy + centerY * bounds.height / 2;
    return Matrix4.identity()
      ..setEntry(1, 1, amount)
      ..setEntry(1, 3, cy * (1 - amount));
  }
}

/// Text colors used on top of the looks (white, never gray boxes).
class TameText {
  static const primary = Colors.white;
  static const secondary = Color(0xB3FFFFFF); // 70% white: times, descriptions
  static const tertiary = Color(
    0x99FFFFFF,
  ); // 60% white: channel numbers, hints
  static const gold = Color(0xFFF2C14E); // channel number: header and the row you're on
  static const playing = Color(0xFFFFFFFF); // the channel that's playing: pure white with a glow, on every theme
  static const playingOnWhite = Color(0xFF1B1E23); // under the white selector, dark like the words
  static const time = Color(0xFFA9BDD6); // start and end times, quieter than the title
  static const soft = Color(0xE0FFFFFF); // a touch dimmer than white: NEXT
  static const hint = Color(0xB3FFFFFF); // button hints at the bottom
  static const live = Color(0xFFE0222A); // the LIVE badge
  static const about = Color(0xE6FFFFFF); // the description: soft white, easy to read on every theme
  static const quiet = Color(0xB8FFFFFF); // channel numbers you're not on, counts in the side panel
  static const progress = Color(0xFFF4752A); // bright burnt orange
  static const inkOnWhite = Color(0xFF1A1C20); // letters on white tags and bubbles
  static const onSelected = Color(
    0xFF0B1020,
  ); // text on the white selected tile
  static const onSelectedSub = Color(0xFF4A5468);
}

/// Full-screen background: the look's gradient, plus the CURRENT show's artwork
/// blown up and heavily blurred, so the screen takes on the show's colors.
/// Cross-fades when [artworkUrl] changes (as the user moves through the guide).
class ContentBackdrop extends StatelessWidget {
  final TameLook look;
  final String? artworkUrl;
  final String? fallbackUrl;
  const ContentBackdrop({
    super.key,
    required this.look,
    this.artworkUrl,
    this.fallbackUrl,
  });

  Widget _image(String url, Duration duration, {String? fallback}) {
    return Image.network(
      url,
      fit: BoxFit.cover,
      cacheWidth: 320,
      frameBuilder: (context, child, frame, synchronous) => synchronous
          ? child
          : AnimatedOpacity(
              opacity: frame == null ? 0 : 1,
              duration: duration,
              child: child,
            ),
      errorBuilder: (_, __, ___) => fallback != null && fallback != url
          ? _image(fallback, duration)
          : const SizedBox.expand(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final url = artworkUrl ?? fallbackUrl;
    final duration = MediaQuery.of(context).disableAnimations
        ? Duration.zero
        : const Duration(milliseconds: 800);
    return Stack(
      fit: StackFit.expand,
      children: [
        DecoratedBox(decoration: BoxDecoration(gradient: look.background)),
        AnimatedSwitcher(
          duration: duration,
          switchInCurve: Curves.easeInOut,
          switchOutCurve: Curves.easeInOut,
          layoutBuilder: (current, outgoing) => Stack(
            fit: StackFit.expand,
            children: [
              if (outgoing.isNotEmpty) outgoing.last,
              if (current != null) current,
            ],
          ),
          child: url == null
              ? const SizedBox.expand(key: ValueKey('none'))
              : Opacity(
                  key: ValueKey((url, fallbackUrl)),
                  opacity: 0.55,
                  child: ImageFiltered(
                    imageFilter: ImageFilter.blur(
                      sigmaX: 60,
                      sigmaY: 60,
                      tileMode: TileMode.decal,
                    ),
                    child: Transform.scale(
                      scale: 1.3,
                      child: _image(url, duration, fallback: fallbackUrl),
                    ),
                  ),
                ),
        ),
        // fade into the base color toward the bottom (guide area) and the left (show title)
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                look.base.withValues(alpha: 0),
                look.base.withValues(alpha: 0.9),
              ],
              stops: const [0, 0.6],
            ),
          ),
        ),
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [
                look.base.withValues(alpha: 0.92),
                look.base.withValues(alpha: 0),
              ],
              stops: const [0, 0.55],
            ),
          ),
        ),
      ],
    );
  }
}

/// A guide tile: frosted glass normally; when focused it turns white, grows a little
/// and casts a soft shadow (the Apple TV "lift").
class GlassTile extends StatelessWidget {
  final bool focused;
  final bool onNow;
  final bool outlined;
  final String title;
  final String? times;
  final Widget? leading;
  final double textScale;
  final bool compact;
  final double lift;
  final TameLook look;

  const GlassTile({
    super.key,
    required this.focused,
    required this.title,
    this.times,
    this.onNow = false,
    this.outlined = false,
    this.leading,
    this.textScale = 1,
    this.compact = false,
    this.lift = 1.045,
    this.look = TameLook.cocoa,
  });

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(14);
    // the highlight arrives quickly and leaves instantly, so fast scrolling never leaves white cells behind
    final duration = MediaQuery.of(context).disableAnimations || !focused
        ? Duration.zero
        : const Duration(milliseconds: 120);
    return AnimatedScale(
      scale: focused ? lift : 1.0,
      duration: duration,
      curve: Curves.easeOutCubic,
      child: AnimatedContainer(
        duration: duration,
        curve: Curves.easeOutCubic,
        decoration: BoxDecoration(
          borderRadius: radius,
          boxShadow: focused
              ? const [
                  BoxShadow(
                    color: Color(0x66000000),
                    blurRadius: 10,
                    offset: Offset(0, 2),
                  ),
                ]
              : const [],
        ),
        child: ClipRRect(
          borderRadius: radius,
          child: BackdropFilter.grouped(
            enabled: false,
            filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
            child: AnimatedContainer(
              duration: duration,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: focused
                      ? const [Colors.white, Colors.white]
                      : onNow
                          ? const [Color(0x26FFFFFF), Color(0x18FFFFFF)] // on now: a touch brighter
                          : const [Color(0x1FFFFFFF), Color(0x12FFFFFF)],
                ),
                borderRadius: radius,
                border: outlined ? Border.all(color: TameText.tertiary) : null,
              ),
              padding: EdgeInsets.symmetric(horizontal: compact ? 3 : 16),
              alignment: compact ? Alignment.center : Alignment.centerLeft,
              foregroundDecoration: !focused
                  ? BoxDecoration(
                      borderRadius: radius,
                      gradient: const LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Color(0x2BFFFFFF), Color(0x00FFFFFF), Color(0x00FFFFFF)],
                        stops: [0, 0.03, 1],
                      ),
                    )
                  : null,
              child: Stack(clipBehavior: Clip.none, children: [
                if (focused)
                  Positioned(
                    left: compact ? -3.0 : -16.0,
                    top: 0,
                    bottom: 0,
                    width: compact ? 5 : 9,
                    child: ColoredBox(color: look.edge), // orange edge on the selected show
                  ),
                Positioned.fill(child: Padding(
                  // room for the orange edge on the selected show
                  padding: EdgeInsets.only(left: !focused ? 0 : compact ? 4 : 5),
                  child: Align(alignment: compact ? Alignment.center : Alignment.centerLeft, child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisSize: compact ? MainAxisSize.min : MainAxisSize.max,
                    children: [
                      if (leading != null) leading!,
                      Flexible(
                        child: Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: 'Inter',
                            fontSize: (compact ? 11 : 14) * textScale,
                            fontWeight: FontWeight.w700,
                            color: focused
                                ? look.selected
                                : TameText.primary,
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (times != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        times!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: 'Inter',
                          fontSize: 11.4 * textScale,
                          fontWeight: FontWeight.w500,
                          // clean white on every color theme, dark on the white box you're on
                          color: focused ? const Color(0xFF33373E) : const Color(0xF2FFFFFF),
                        ),
                      ),
                    ),
                ],
              )))),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

/// The left channel cell: the same frosted glass, a bit brighter on the current row.
class GlassChannelCell extends StatelessWidget {
  final bool current;
  final Widget child;
  const GlassChannelCell({
    super.key,
    required this.current,
    required this.child,
  });
  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(14),
    child: BackdropFilter.grouped(
      enabled: false,
      filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
      child: AnimatedContainer(
        duration: Duration.zero,
        color: Color(current ? 0x1FFFFFFF : 0x0DFFFFFF), // 16% / 7% white
        padding: const EdgeInsets.symmetric(horizontal: 10),
        child: child,
      ),
    ),
  );
}

/// The "now" line: a thin line in the accent color with a dot at the top, drawn BEHIND the tiles.
class NowLine extends StatelessWidget {
  final Color accent;
  const NowLine({super.key, required this.accent});
  @override
  Widget build(BuildContext context) => Stack(
    clipBehavior: Clip.none,
    children: [
      Positioned.fill(
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: accent.withValues(alpha: .55),
            borderRadius: BorderRadius.circular(1),
          ),
        ),
      ),
      Positioned(
        top: -5,
        left: -4,
        child: Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(color: accent, shape: BoxShape.circle),
        ),
      ),
    ],
  );
}


/// Charcoal used by cards that float over the guide, so they never fight the color theme.
const kCharcoal = LinearGradient(
  begin: Alignment.topCenter,
  end: Alignment.bottomCenter,
  colors: [Color(0xF72E3035), Color(0xF71D1E22)],
);

/// Brushed silver behind the Tamé logo and name.
class SilverPlate extends StatelessWidget {
  final Widget child;
  final EdgeInsets padding;
  const SilverPlate({super.key, required this.child, this.padding = EdgeInsets.zero});
  @override
  Widget build(BuildContext context) => Container(
        padding: padding,
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFFE2E6EA), Color(0xFFC6CDD4), Color(0xFFA5AEB8)],
            stops: [0, .5, 1],
          ),
          borderRadius: BorderRadius.circular(14),
          boxShadow: const [BoxShadow(color: Color(0x59000000), blurRadius: 14, offset: Offset(0, 5))],
        ),
        child: child,
      );
}

/// Fades the top and bottom of a list, so rows never look chopped in half.
class SoftEdges extends StatelessWidget {
  final Widget child;
  const SoftEdges({super.key, required this.child});
  @override
  Widget build(BuildContext context) => ShaderMask(
        blendMode: BlendMode.dstIn,
        shaderCallback: (r) => const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0x00000000), Color(0xFF000000), Color(0xFF000000), Color(0x00000000)],
          stops: [0, .06, .94, 1],
        ).createShader(r),
        child: child,
      );
}

/// A restrained, high-contrast play indicator with no colored halo.
class PlayMark extends StatelessWidget {
  final double size;
  final Color color;
  const PlayMark({super.key, this.size = 20, this.color = TameText.playing});
  @override
  Widget build(BuildContext context) => SizedBox(
    width: size * .8,
    height: size,
    child: Icon(Icons.play_arrow_rounded, size: size, color: color),
  );
}

/// Visible TV controls use the same focus treatment as the program grid.
/// Focus is owned by LiveScreen rather than separate Flutter focus nodes,
/// so the existing remote hold and shortcut handling stays intact.
class GuideNavButton extends StatelessWidget {
  final String label;
  final IconData? icon;
  final bool focused, active, primary;
  final double fontSize, height, horizontalPadding;
  final bool outlined;
  final VoidCallback onTap;
  const GuideNavButton({
    super.key, required this.label, required this.onTap,
    this.icon, this.focused = false, this.active = false,
    this.primary = false, this.fontSize = 16,
    this.height = 34, this.horizontalPadding = 12, this.outlined = false,
  });

  @override
  Widget build(BuildContext context) {
    final white = focused || primary;
    final ink = white ? TameText.onSelected : Colors.white;
    return Semantics(
      button: true, selected: focused || active, label: label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque, onTap: onTap,
        child: Container(
          height: height,
          alignment: Alignment.center,
          padding: EdgeInsets.symmetric(horizontal: horizontalPadding),
          decoration: BoxDecoration(
            color: white ? Colors.white : active || outlined ? const Color(0x20FFFFFF) : Colors.transparent,
            gradient: focused ? const LinearGradient(colors: [Color(0xFFC8551B), Color(0xFFC8551B), Colors.white, Colors.white], stops: [0, .025, .025, 1]) : null,
            borderRadius: BorderRadius.circular(8),
            border: focused && primary ? Border.all(color: TameLook.end, width: 2)
                : null,
            boxShadow: focused ? const [BoxShadow(color: Color(0x59000000), blurRadius: 10, offset: Offset(0, 3))] : null,
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            if (icon != null) ...[Icon(icon, size: fontSize + 1, color: ink), const SizedBox(width: 6)],
            Text(label, style: TextStyle(fontFamily: 'Inter', fontSize: fontSize, color: ink,
              fontWeight: white || active ? FontWeight.w600 : FontWeight.w500)),
          ]),
        ),
      ),
    );
  }
}

/// A show in the guide: words on one smooth surface, with a thin line before the next one. No box, except the white
/// one you're on. The time line runs under the words, so it never cuts through a letter.
class GuideCell extends StatelessWidget {
  final bool focused, outlined, first, compact, shut;
  final String title;
  final String? times;
  final Widget? leading;
  final double scale, pad;
  final double? lineX; // where the time line passes, from the left of this show
  final Gradient? fill; // the show's own color, lit from the top
  final Color edge; // the left end of the white one you're on
  final Color line; // the time line: one solid color, so the rows never show in it
  final double melt; // the last row: how far its color runs on below it, fading into the page
  const GuideCell({
    super.key,
    required this.title,
    this.times,
    this.leading,
    this.focused = false,
    this.outlined = false,
    this.first = false,
    this.compact = false,
    this.shut = true,
    this.scale = 1,
    this.pad = 14,
    this.lineX,
    this.fill,
    this.edge = const Color(0xFFC8551B),
    this.line = kNowLine,
    this.melt = 0,
  });

  @override
  Widget build(BuildContext context) {
    final ink = focused ? TameText.onSelected : TameText.primary;
    final x = lineX;
    return LayoutBuilder(builder: (context, box) {
      // Keep EPG width/time accurate. Even very brief shows must never
      // overflow their allocated width or obscure the next program.
      final slim = compact || box.maxWidth < 72 * scale;
      final inset = box.maxWidth < 25 ? 1.0 : 2.0;
      final textPad = (slim ? 5.0 : pad).clamp(0.0, box.maxWidth / 5).toDouble();
      final rightPad = textPad;
      final edgeWidth = box.maxWidth < 36 ? 3.0 : 6.0;
      return Stack(fit: StackFit.expand, clipBehavior: Clip.hardEdge, children: [
        Padding(
          padding: EdgeInsets.fromLTRB(first ? 1 : inset, 2, inset, 2),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(focused ? 9 : 8),
            child: Stack(fit: StackFit.expand, children: [
              DecoratedBox(
                decoration: BoxDecoration(
                  color: focused ? const Color(0xFFFAFBFD) : null,
                  gradient: focused ? null : fill,
                  border: null,
                ),
              ),
              // One understated top highlight and a dark foot give the
              // tile depth without a hard outline or large empty gaps.
              if (!focused) ...[
                const Positioned(left: 0, right: 0, top: 0, height: 1,
                  child: ColoredBox(color: Color(0x20FFFFFF))),
                const Positioned(left: 0, right: 0, bottom: 0, height: 1,
                  child: ColoredBox(color: Color(0x52000000))),
              ],
              if (outlined && !focused)
                DecoratedBox(decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(4),
                  border: Border.all(color: const Color(0x78FFFFFF)),
                )),
              if (focused)
                Positioned(left: 0, top: 0, bottom: 0, width: edgeWidth, child: ColoredBox(color: edge)),
              // the same 2 px as the line behind the row, moved back by this tile's own margin so they meet
              if (x != null && x >= 0 && x < box.maxWidth)
                Positioned(left: x - 1 - (first ? 1 : inset), top: 0, bottom: 0, width: 2, child: ColoredBox(color: line)),
              Padding(
                padding: EdgeInsets.only(left: textPad + (focused ? edgeWidth : 0), right: rightPad),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(children: [
                      if (leading != null && !slim) leading!,
                      Expanded(child: Text(title, maxLines: 1, softWrap: false, overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontFamily: 'Inter', fontSize: (slim ? 13 : 16.0) * scale,
                          height: 1.2, fontWeight: FontWeight.w600, color: ink))),
                    ]),
                    if (times != null && !slim) ...[
                      SizedBox(height: 3 * scale),
                      Text(times!, maxLines: 1, softWrap: false, overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontFamily: 'Inter', fontSize: 13.0 * scale, height: 1.2,
                          fontWeight: FontWeight.w500, color: focused ? TameText.onSelectedSub : const Color(0xD9FFFFFF))),
                    ],
                  ],
                ),
              ),
            ]),
          ),
        ),
      ]);
    });
  }
}

/// The time line: one even strip from the dot all the way down.
const kNowLine = Color(0xFFE07A3C); // burnt orange, solid

/// Behind words over a show: dark at the bottom, clear at the top, and light enough to see the picture through it.
const kSeeThrough = LinearGradient(
  begin: Alignment.topCenter,
  end: Alignment.bottomCenter,
  stops: [0, .34, .68, 1],
  colors: [Color(0x000C0C0E), Color(0xA80C0C0E), Color(0xD10C0C0E), Color(0xE00C0C0E)],
);
