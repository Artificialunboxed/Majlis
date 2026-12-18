import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:majlis/main.dart';
import 'package:majlis/core/solo.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('Returning guest plays, leaves and resumes Baloot from home',
      (tester) async {
    SharedPreferences.setMockInitialValues({'offlineHome': true, 'lang': 'en'});
    prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(ProviderScope(
        overrides: [lang.overrideWith((_) => 'en')], child: const Majlis()));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Play now'));
    await tester.pumpAndSettle();
    expect(find.text('First bid'), findsOneWidget);
    final saved = prefs.getString(saveKey('baloot'));
    expect(saved, isNotNull);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Resume').first);
    await tester.pumpAndSettle();
    expect(find.text('First bid'), findsOneWidget);
    expect(prefs.getString(saveKey('baloot')), saved);
    await tester.tap(find.byIcon(Icons.restart_alt));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(prefs.getString(saveKey('baloot')), saved);
    await tester.pumpWidget(const SizedBox());
  });
}
