import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:majlis/main.dart';

void main() {
  for (final entry in games.entries) {
    testWidgets('Arabic solo ${entry.key} opens without private controls',
        (tester) async {
      tester.view.physicalSize = const Size(375, 667);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final client = Dio();
      addTearDown(() => client.close(force: true));
      await tester.pumpWidget(MaterialApp(
          locale: const Locale('ar'),
          supportedLocales: const [Locale('ar')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          home: Arena(
              game: entry.key,
              kind: 'solo',
              level: 'Hard',
              avatar: 0,
              http: client)));
      await tester.pump();
      expect(find.text(entry.value.last), findsWidgets);
      expect(find.byIcon(Icons.videocam), findsNothing);
      expect(find.byIcon(Icons.videocam_off), findsNothing);
      expect(find.byType(EditableText), findsNothing);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}
