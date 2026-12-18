import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:majlis/core/solo.dart';
import 'package:majlis/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  for (final game in games.keys) {
    test('Resume $game after changing games', () async {
      SharedPreferences.setMockInitialValues({});
      final store = await SharedPreferences.getInstance();
      final session = SoloSession(game, store);
      var view =
          session.step({'game': game, 'players': 4, 'seed': 73, 'player': 0});
      for (int i = 0;
          i < (game == 'uno' ? 5 : 26) && view['winner'] == null;
          i++) {
        if (view['turn'] == 0 && (view['actions'] as List).isNotEmpty) {
          view = session.step(
              {'action': view['actions'][0], 'elapsed': 1432, 'player': 0});
        } else {
          view = session.step({'bot': 'Medium', 'player': 0});
        }
        expect(view['error'], isNull);
      }
      if (view['winner'] != null) {
        expect(store.containsKey(session.key), isFalse);
        return;
      }
      final other = SoloSession(game == 'ludo' ? 'baloot' : 'ludo', store);
      other.step({'game': other.game, 'players': 4, 'seed': 12, 'player': 0});
      final next = SoloSession(game, store);
      final clock = Stopwatch()..start();
      final recovered = await next.restore(() => true);
      debugPrint(
          '$game restored ${next.moves.length} entries in ${clock.elapsedMicroseconds} us');
      expect(recovered, equals(view));
      expect(store.containsKey(other.key), isTrue);
    });
  }
}
