import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:majlis/main.dart';
import 'package:majlis/core/solo.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('three full native matches advance the cup across a mixed-version save',
      () async {
    SharedPreferences.setMockInitialValues({});
    final store = await SharedPreferences.getInstance();
    final record = SoloRecord(store)..start();
    int completed = 0;
    for (final game in SoloRecord.rounds) {
      expect(record.next, game);
      var session = SoloSession(game, store);
      var view = session.step({'game': game, 'seed': 99, 'players': 4});
      for (int i = 0; i < 5000 && view['winner'] == null; i++) {
        view = session.step({'bot': 'Hard', if (i >= 5) 'strategy': 13});
        expect(view['error'], isNull);
        if (i == 10 && view['winner'] == null) {
          session = SoloSession(game, store);
          expect(await session.restore(() => true), equals(view));
        }
      }
      expect(view['winner'], isNotNull);
      expect(store.containsKey(saveKey(game)), false);
      expect(record.stage, ++completed);
    }
    expect(record.next, isNull);
    expect(record.played, 3);
    expect(record.trophies, record.wins >= 2 ? 1 : 0);
  });
  testWidgets('new guest starts the cup from home', (tester) async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(ProviderScope(
        overrides: [lang.overrideWith((_) => 'en')], child: const Majlis()));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continue offline'));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.emoji_events_outlined));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Start cup'));
    await tester.tap(find.text('Start cup'));
    await tester.pumpAndSettle();
    expect(find.text('First bid'), findsOneWidget);
    expect(SoloRecord(prefs).next, 'baloot');
    await tester.pumpWidget(const SizedBox());
  });
}
