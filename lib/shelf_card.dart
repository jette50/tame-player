import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'state.dart';
import 'station.dart';
import 'tame_premium_look.dart';
import 'theme.dart';
import 'widgets.dart';
import 'xtream.dart';

/// One channel on the shelf along the bottom: its logo, what's on, and how much is left.
class ShelfCard extends StatelessWidget {
  final AppState app;
  final Channel ch;
  final int number;
  final bool playing, focused;
  final DateTime now;
  const ShelfCard({super.key, required this.app, required this.ch, required this.number, required this.playing, required this.focused, required this.now});

  @override
  Widget build(BuildContext context) {
    final f = focused;
    final p = app.progAt(ch, now);
    final noInfo = p.placeholder;
    final ink = f ? TameText.inkOnWhite : Colors.white;
    final soft = f ? const Color(0xFF33373E) : TameText.about;
    final m = math.max(0, (p.end.difference(now).inSeconds / 60).ceil());
    final left = m >= 60 ? '${m ~/ 60}h ${m % 60}m left' : '${m}m left';
    // slim and wide: the logo on the left, the channel and the show beside it
    return Lift3D(
      focused: focused,
      ring: false,
      radius: 13,
      grow: app.fx == 'off' ? 1 : 1.05,
      child: ColoredBox(
        color: f ? Colors.white : const Color(0xB82A2D33),
        child: Container(
          foregroundDecoration: f ? BoxDecoration(border: Border(left: BorderSide(color: TameLook.end, width: 7))) : null,
          padding: const EdgeInsets.fromLTRB(13, 9, 13, 9),
          child: Row(children: [
            ChannelBadge(ch: ch, w: 66, h: 46, fontSize: 15),
            const SizedBox(width: 13),
            Expanded(
              child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Text('$number', style: ts(13.5, w: FontWeight.w700, c: f ? soft : TameText.gold)),
                  const SizedBox(width: 7),
                  Expanded(child: Text(stationName(app.nameOf(ch)).$1, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(13.5, c: soft))),
                  if (playing) PlayMark(size: 21, color: f ? TameText.playingOnWhite : TameText.playing),
                  if (app.favs.contains(ch.id))
                    Padding(padding: const EdgeInsets.only(left: 5), child: FavMark(size: 15, color: f ? ink : null)),
                ]),
                const SizedBox(height: 2),
                Text(noInfo ? 'No guide info' : splitTag(p.title).$1,
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(17.5, w: FontWeight.w700, c: ink, h: 1.2)),
                const SizedBox(height: 6),
                SizedBox(
                  height: 15,
                  child: noInfo
                      ? null
                      : Row(children: [
                          Expanded(
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(2),
                              child: SizedBox(
                                height: 3.5,
                                child: ColoredBox(
                                  color: f ? const Color(0xFFD9DBE0) : const Color(0x4DFFFFFF),
                                  child: FractionallySizedBox(
                                    alignment: Alignment.centerLeft,
                                    widthFactor: (now.difference(p.start).inSeconds / math.max(1, p.end.difference(p.start).inSeconds)).clamp(0.0, 1.0).toDouble(),
                                    child: const ColoredBox(color: TameText.progress),
                                  ),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 9),
                          Text(left, style: ts(12.5, c: soft)),
                        ]),
                ),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}
