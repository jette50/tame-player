import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tame_player/state.dart';
import 'package:tame_player/xtream.dart';

void main() {
  test('favorites go by channel number, unless you numbered them yourself', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    final app = AppState();
    await app.load();
    Channel c(int id, int n) => Channel(id: id, num: n, name: 'Channel $n', catId: 'a', hue: 0, catchup: false);
    app.channels = [c(1, 30), c(2, 10), c(3, 20)];
    app.byId = {for (final x in app.channels) x.id: x};
    app.favs = {1, 2, 3};
    const fav = ChannelGroup('__fav', 'Favorites');
    expect([for (final x in app.listFor(fav)) x.num], [10, 20, 30]);
    app.favOrder = [3, 1];
    expect([for (final x in app.listFor(fav)) x.num], [20, 30, 10]);
  });
}
