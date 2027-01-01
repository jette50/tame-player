import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'state.dart';
import 'station.dart';
import 'tame_premium_look.dart';
import 'theme.dart';
import 'widgets.dart';
import 'xtream.dart';

/// One choice on the Tonight screen: a channel and a show on it.
typedef TonightPick = ({Channel ch, Program p});

/// Your favorites at a glance: what's on now, and what's coming next. The channels you watch most lead.
({List<TonightPick> now, List<TonightPick> next}) tonightPicks(AppState app, DateTime at) {
  final favs = app.mostWatchedFirst([
    for (final c in app.listFor(const ChannelGroup('__fav', 'Favorites')))
      if (!app.hiddenCh.contains(c.id) && !app.isLocked(c)) c
  ]).take(10).toList();
  app.ensureEpg(favs);
  final now = <TonightPick>[], next = <TonightPick>[];
  for (final c in favs) {
    final p = app.progAt(c, at);
    now.add((ch: c, p: p));
    if (p.placeholder) continue;
    for (final n in app.epgFor(c)) {
      if (!n.placeholder && !n.start.isBefore(p.end)) {
        next.add((ch: c, p: n));
        break;
      }
    }
  }
  // soonest first; shows starting together stay in your most-watched order
  final order = [for (var i = 0; i < next.length; i++) i]
    ..sort((a, b) {
      final by = next[a].p.start.compareTo(next[b].p.start);
      return by != 0 ? by : a.compareTo(b);
    });
  return (now: now, next: [for (final i in order) next[i]]);
}

class TonightScreen extends StatelessWidget {
  final AppState app;
  final List<TonightPick> now, next;
  final int row, col;
  final DateTime at;
  final String Function(DateTime) fmt;
  final void Function(int row, int col) onPick;
  const TonightScreen({super.key, required this.app, required this.now, required this.next, required this.row, required this.col, required this.at, required this.fmt, required this.onPick});

  // deep colors the white words sit well on
  static const _tints = [
    (Color(0xFF7A5232), Color(0xFF2C1C12)),
    (Color(0xFF2F4F7F), Color(0xFF14213A)),
    (Color(0xFF7D353D), Color(0xFF2A1215)),
    (Color(0xFF2F6B66), Color(0xFF12282A)),
    (Color(0xFF4A5263), Color(0xFF1C2029)),
  ];
  static const _ground = Color(0xFF1A1411);
  static const _soft = Color(0xFFD6CDC7);

  // a channel keeps one color in both rows
  (Color, Color) _tint(Channel c) => _tints[math.max(0, now.indexWhere((x) => x.ch.id == c.id)) % _tints.length];

  String _title(Program p) => p.placeholder ? 'No guide info' : splitTag(p.title).$1;

  String _left(Program p) {
    final m = math.max(0, (p.end.difference(at).inSeconds / 60).ceil());
    return m >= 60 ? '${m ~/ 60}h ${m % 60}m left' : '${m}m left';
  }

  @override
  Widget build(BuildContext context) {
    final list = row == 0 ? now : next;
    final pick = list.isEmpty ? null : list[col.clamp(0, list.length - 1)];
    return ColoredBox(
      color: _ground,
      child: Stack(children: [
        if (pick != null) Positioned(right: 0, top: 0, width: 720, height: 340, child: _backdrop(pick)),
        Positioned(left: 60, top: 32, child: Text('Tonight', style: ts(29, w: FontWeight.w700, c: Colors.white))),
        Positioned(right: 60, top: 34, child: Text(fmt(at), style: ts(24, w: FontWeight.w600, c: Colors.white))),
        if (pick == null)
          Positioned(left: 60, top: 150, width: 760, child: Text('Add a few favorites and they show up here.\nOn the guide, hold OK on a channel, then choose Add to Favorites.', style: ts(24, c: Colors.white, h: 1.5)))
        else ...[
          Positioned(left: 60, top: 96, width: 640, height: 215, child: _details(pick)),
          Positioned(left: 60, top: 318, child: Text('On now on your favorites', style: ts(21, w: FontWeight.w700, c: Colors.white))),
          ..._cards(now, 0, 354, 88),
          Positioned(left: 60, top: 522, child: Text('Coming next', style: ts(21, w: FontWeight.w700, c: Colors.white))),
          ..._cards(next, 1, 556, 62),
        ],
        Positioned(left: 0, right: 0, bottom: 10, child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          if (pick != null) ...[ClearHint('OK', row == 0 ? 'Watch' : 'Remind me'), const SizedBox(width: 28)],
          const ClearHint('Back', 'Guide'),
        ])),
      ]),
    );
  }

  /// The show's picture when your guide sends one; otherwise the channel's own color and logo.
  Widget _backdrop(TonightPick pick) {
    final (a, b) = _tint(pick.ch);
    final badge = ColoredBox(
      color: Colors.transparent,
      child: Align(alignment: const Alignment(.35, -.05), child: ChannelBadge(ch: pick.ch, w: 240, h: 150, fontSize: 84, plain: true)),
    );
    final art = pick.p.artworkUrl;
    return Stack(fit: StackFit.expand, children: [
      DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topRight, end: Alignment.bottomLeft, colors: [a, b]))),
      if (art != null && art.isNotEmpty) Image.network(art, fit: BoxFit.cover, errorBuilder: (_, __, ___) => badge) else badge,
      const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(colors: [_ground, Color(0x001A1411)], stops: [0, .65]))),
      const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0x001A1411), _ground], stops: [.5, 1]))),
    ]);
  }

  Widget _details(TonightPick pick) {
    final (:ch, :p) = pick;
    final name = stationName(app.nameOf(ch)).$1;
    final reminded = row == 1 && app.hasReminder(ch, p);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('${row == 0 ? 'ON NOW' : 'AT ${fmt(p.start)}'}  ·  ${ch.num} ${name.toUpperCase()}', maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(15, w: FontWeight.w700, c: const Color(0xFFE8A04A))),
      const SizedBox(height: 6),
      Text(_title(p), key: const ValueKey('tonight-title'), maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(50, w: FontWeight.w700, c: Colors.white, h: 1.2)),
      const SizedBox(height: 6),
      if (p.desc.isNotEmpty) Text(p.desc, maxLines: 2, overflow: TextOverflow.ellipsis, style: ts(18, c: _soft, h: 1.4)),
      const SizedBox(height: 10),
      if (!p.placeholder) Text(row == 0 ? _left(p) : reminded ? 'Reminder set' : '${fmt(p.start)} – ${fmt(p.end)}', style: ts(16, c: Colors.white)),
    ]);
  }

  List<Widget> _cards(List<TonightPick> l, int r, double top, double art) {
    const w = 218.0, gap = 18.0;
    final first = row == r ? math.max(0, col - 4) : 0;
    final int at_ = row == r ? col.clamp(0, math.max(0, l.length - 1)).toInt() : -1;
    Widget card(int i) {
      final (:ch, :p) = l[i];
      final f = i == at_;
      final (a, b) = _tint(ch);
      final ink = f ? const Color(0xFF1A1C20) : Colors.white;
      final soft = f ? const Color(0xFF33373E) : _soft;
      final done = p.placeholder ? 0.0 : (at.difference(p.start).inSeconds / math.max(1, p.end.difference(p.start).inSeconds)).clamp(0.0, 1.0).toDouble();
      return AnimatedPositioned(
        key: ValueKey('tonight-$r-$i'),
        duration: const Duration(milliseconds: 170),
        curve: Curves.easeOutCubic,
        left: 60 + (i - first) * (w + gap),
        top: top,
        width: w,
        child: GestureDetector(
          onTap: () => onPick(r, i),
          child: AnimatedScale(
            scale: f ? 1.06 : 1,
            duration: const Duration(milliseconds: 170),
            child: Container(
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(color: f ? Colors.white : null, borderRadius: BorderRadius.circular(12), boxShadow: f ? const [BoxShadow(color: Color(0xB3000000), blurRadius: 22, offset: Offset(0, 10))] : null),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Container(
                  height: art,
                  padding: const EdgeInsets.fromLTRB(12, 8, 10, 8),
                  decoration: BoxDecoration(borderRadius: f ? null : BorderRadius.circular(12), gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [a, b])),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.end, children: [
                    if (art > 70 && (ch.icon ?? '').isNotEmpty) ...[ChannelBadge(ch: ch, w: 64, h: 40, plain: true), const Spacer()],
                    Text('${ch.num}  ${stationName(app.nameOf(ch)).$1}', maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(15, w: FontWeight.w600, c: Colors.white)),
                  ]),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(10, 6, 10, 8),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(_title(p), maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(18, w: FontWeight.w700, c: ink, h: 1.25)),
                    Text(p.placeholder ? ' ' : r == 0 ? 'On until ${fmt(p.end)}' : '${fmt(p.start)}${app.hasReminder(ch, p) ? '  ·  Reminder set' : ''}', maxLines: 1, style: ts(14, w: f ? FontWeight.w600 : FontWeight.w400, c: soft)),
                    if (r == 0) ...[
                      const SizedBox(height: 5),
                      ClipRRect(borderRadius: BorderRadius.circular(2), child: LinearProgressIndicator(value: done, minHeight: 3.5, color: TameText.progress, backgroundColor: f ? const Color(0xFFD9DBE0) : const Color(0x33FFFFFF))),
                    ],
                  ]),
                ),
              ]),
            ),
          ),
        ),
      );
    }

    return [
      for (var i = math.max(0, first - 1); i < l.length && i < first + 6; i++)
        if (i != at_) card(i),
      if (at_ >= 0 && l.isNotEmpty) card(at_),
    ];
  }
}
