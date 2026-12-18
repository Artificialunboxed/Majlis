import 'package:flutter_test/flutter_test.dart';
import 'package:majlis/core/solo.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('cup persists between games and awards a single trophy', () async {
    SharedPreferences.setMockInitialValues({});
    final store = await SharedPreferences.getInstance();
    final r = SoloRecord(store)..start();
    r.finish('ludo', true);
    expect(r.stage, 0);
    r.finish('baloot', true);
    r.start();
    expect(SoloRecord(store).next, 'jackaroo');
    r.finish('jackaroo', false);
    expect(r.streak, 0);
    r.finish('ludo', true);
    expect(r.trophies, 1);
    expect(r.next, isNull);
    expect(r.xp, 85);
    r.start();
    for (final id in SoloRecord.rounds) {
      r.finish(id, false);
    }
    expect(r.trophies, 1);
    expect(r.cupWins, 0);
  });
}
