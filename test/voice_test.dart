import 'package:flutter_test/flutter_test.dart';
import 'package:tame_player/tv_bridge.dart';

void main() {
  test('spelled-out letters become one word', () {
    expect(TvBridge.joinLetters('w r a l'), 'WRAL');
    expect(TvBridge.joinLetters('W-R-A-L'), 'WRAL');
    expect(TvBridge.joinLetters('w r a l news'), 'WRAL news');
    expect(TvBridge.joinLetters('plan B tonight'), 'plan B tonight');
    expect(TvBridge.joinLetters('Law and Order'), 'Law and Order');
    expect(TvBridge.joinLetters('!'), '!');
  });
}
