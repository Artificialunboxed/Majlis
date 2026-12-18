import 'package:dio/dio.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter/services.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:majlis/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    for (final family in ['Jakarta', 'Plex', 'Symbols', 'MaterialIcons']) {
      final loader = FontLoader(family)
        ..addFont(rootBundle.load(family == 'MaterialIcons'
            ? 'fonts/MaterialIcons-Regular.otf'
            : 'fonts/$family.ttf'));
      await loader.load();
    }
  });
  for (final locale in ['en', 'ar']) {
    for (final game in [
      'baloot',
      'jackaroo',
      'snakes_ladders',
      'sequence',
      'trivia_g5'
    ]) {
      testWidgets('$game $locale table artwork and interaction',
          (tester) async {
        tester.view.physicalSize = const Size(402, 874);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final ar = locale == 'ar';
        final http = Dio();
        addTearDown(() => http.close(force: true));
        await tester.pumpWidget(MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: ThemeData(
                brightness: Brightness.dark,
                scaffoldBackgroundColor: const Color(0xff06110e),
                appBarTheme:
                    const AppBarTheme(backgroundColor: Color(0xff06110e)),
                colorScheme: const ColorScheme.dark(
                    primary: Color(0xff10b981),
                    onPrimary: Color(0xff06110e),
                    surface: Color(0xff0c1e19)),
                fontFamily: ar ? 'Plex' : 'Jakarta',
                fontFamilyFallback: const ['Plex', 'Jakarta', 'Symbols']),
            locale: Locale(locale),
            supportedLocales: const [Locale('en'), Locale('ar')],
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            home: Arena(
                game: game,
                seed: 71,
                kind: 'solo',
                level: 'Hard',
                avatar: 8,
                http: http)));
        await tester.pump();
        if (game == "trivia_g5") {
          // Keep the progress bar at the same instant on slow and fast hosts.
          final dynamic arena = tester.state(find.byType(Arena));
          final Stopwatch watch = arena.watch;
          watch
            ..stop()
            ..reset();
        }
        await tester.pump(const Duration(milliseconds: 700));
        if (game == 'jackaroo') {
          final selectable = find.byWidgetPredicate((w) =>
              w is Semantics &&
              w.properties.selected == false &&
              w.properties.enabled == true);
          expect(selectable, findsWidgets);
          await tester.tap(selectable.first);
          await tester.pumpAndSettle();
        }
        await expectLater(find.byType(Scaffold),
            matchesGoldenFile('goldens/${game}_$locale.png'));
        if (game == 'baloot') {
          await tester.tap(find.byType(FilledButton).first);
          await tester.pump();
          expect(find.text(ar ? 'الدورة الأولى' : 'First bid'), findsNothing);
        }
        await tester.pumpWidget(const SizedBox.shrink());
      });
    }

    for (final size in const [Size(375, 667), Size(402, 874), Size(412, 915)]) {
      testWidgets('$locale ${size.width} launch, library, table',
          (tester) async {
        SharedPreferences.setMockInitialValues({});
        prefs = await SharedPreferences.getInstance();
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final ar = locale == 'ar';
        final dir = ar ? TextDirection.rtl : TextDirection.ltr;
        await tester.pumpWidget(const ProviderScope(child: Majlis()));
        await tester.pumpAndSettle();
        await expectLater(find.byType(Scaffold).first,
            matchesGoldenFile('goldens/welcome_${size.width}.png'));
        await tester.tap(find.text(ar ? 'العربية' : 'English'));
        await tester.pumpAndSettle();
        expect(prefs.getString('lang'), locale);
        expect(Directionality.of(tester.element(find.byType(Scaffold).first)),
            dir);
        final offline =
            find.text(ar ? 'المتابعة دون اتصال' : 'Continue offline');
        await tester.ensureVisible(offline);
        await tester.tap(offline);
        await tester.pumpAndSettle();
        expect(Directionality.of(tester.element(find.byType(GridView).first)),
            dir);
        await expectLater(find.byType(Scaffold).first,
            matchesGoldenFile('goldens/hub_${locale}_${size.width}.png'));
        if (size.width == 402) {
          await tester.tap(find.byIcon(Icons.emoji_events_outlined));
          await tester.pumpAndSettle();
          expect(find.text(ar ? 'ابدأ البطولة' : 'Start cup'), findsOneWidget);
          await expectLater(find.byType(MaterialApp),
              matchesGoldenFile('goldens/cup_$locale.png'));
          Navigator.of(
                  tester.element(find.text(ar ? 'ابدأ البطولة' : 'Start cup')))
              .pop();
          await tester.pumpAndSettle();
        }
        final game = find.text(ar ? 'ألوان' : 'Colour Rush');
        await tester.ensureVisible(game);
        await tester.tap(game);
        await tester.pumpAndSettle();
        expect(find.byType(Arena), findsOneWidget);
        expect(Directionality.of(tester.element(find.byType(Arena))), dir);
        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();
        await tester.pumpWidget(MaterialApp(
            locale: Locale(locale),
            supportedLocales: const [Locale('ar'), Locale('en')],
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            theme: ThemeData.dark().copyWith(
                textTheme: ThemeData.dark()
                    .textTheme
                    .apply(fontFamily: ar ? 'Plex' : 'Jakarta')),
            home: Arena(
                game: 'ludo',
                kind: 'solo',
                level: 'Medium',
                avatar: 0,
                http: Dio())));
        await tester.pumpAndSettle();
        await expectLater(find.byType(Scaffold),
            matchesGoldenFile('goldens/table_${locale}_${size.width}.png'));
        await tester.tap(find.text(ar ? 'ارم النرد' : 'Roll dice'));
        await tester.pump();
        await tester.pumpWidget(const SizedBox.shrink());
      });
    }
  }
}
