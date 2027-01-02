import 'package:flutter_test/flutter_test.dart';
import 'package:tame_player/state.dart';
import 'package:tame_player/xtream.dart';

void main() {
  Account login(String server, [String user = 'me']) => Account(name: 'TV', server: server, user: user, pass: 'p');
  final old = {'id': 'http://first.com|me', 'server': 'http://moved.com', 'alt': '', 'user': 'me'};

  test('signing back in finds the saved favorites again', () {
    expect(AppState.returningId([old], login('http://moved.com')), 'http://first.com|me');
    expect(AppState.returningId([old], login('http://newer.com')), 'http://first.com|me');
  });

  test('another login never takes them', () {
    expect(AppState.returningId([old], login('http://moved.com', 'someone')), isNull);
    expect(AppState.returningId([old], login('http://moved.com'), inUse: {'http://first.com|me'}), isNull);
  });
}
