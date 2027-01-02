import 'package:flutter_test/flutter_test.dart';
import 'package:tame_player/state.dart';
import 'package:tame_player/xtream.dart';

void main() {
  test('hiding a playlist keeps its favorites in Favorites and search', () {
    final a = Channel(id: 1, num: 101, name: 'Fun One', catId: 'ent', hue: 0, catchup: false);
    final b = Channel(id: 2, num: 102, name: 'Fun Two', catId: 'ent', hue: 0, catchup: false);
    final app = AppState()
      ..channels = [a, b]
      ..byId = {1: a, 2: b}
      ..favs = {1}
      ..hiddenGroups = {'ent'};
    expect(app.listFor(const ChannelGroup('__fav', 'Favorites')), [a]);
    expect(app.listFor(const ChannelGroup('__all', 'All')), isEmpty);
    expect(app.leftOutOfSearch(a), isFalse);
    expect(app.leftOutOfSearch(b), isTrue);
  });
}
