import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:tame_player/state.dart';
import 'package:tame_player/xtream.dart';

Channel _c(int id, String name) => Channel(id: id, num: id, name: name, catId: '1', hue: 0);

void main() {
  test('favorites follow their names when the provider renumbers, even in batches', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    final app = AppState();
    await app.load();
    final prefs = await SharedPreferences.getInstance();
    final a = Account(name: 'x', server: 's', user: 'u', pass: 'p');
    final k = a.key;
    List<String> favs() => prefs.getStringList('favs_$k')!;
    await prefs.setStringList('favs_$k', ['1', '2']);
    await prefs.setStringList('hidden_$k', ['9']);
    const groups = [ChannelGroup('9', 'Adult'), ChannelGroup('1', 'News')];

    await app.followByName(a, groups, [_c(1, 'Alpha'), _c(2, 'Bravo')]);
    expect(favs(), ['1', '2']);

    // a tidied-up name keeps the same channel
    await app.followByName(a, groups, [_c(1, 'Alpha HD'), _c(2, 'Bravo')]);
    expect(favs(), ['1', '2']);

    // rebuilt: Alpha moved, Bravo isn't back and its number went to a stranger
    await app.followByName(a, const [ChannelGroup('40', 'Adult'), ChannelGroup('9', 'Kids')],
        [_c(50, 'Alpha HD'), _c(2, 'Stranger')]);
    expect(favs().first, '50');
    expect(int.parse(favs().last), lessThan(0));
    expect(prefs.getStringList('hidden_$k'), ['40']);

    // the next batch brings Bravo
    await app.followByName(a, groups, [_c(50, 'Alpha HD'), _c(2, 'Stranger'), _c(61, 'Bravo')]);
    expect(favs(), ['50', '61']);
  });
}
