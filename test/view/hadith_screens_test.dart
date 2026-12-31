import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:salatime/controller/home_layout_controller.dart';
import 'package:salatime/data/hadith_library.dart';
import 'package:salatime/helper/route_helper.dart';
import 'package:salatime/view/screens/hadith/hadith_category_screen.dart';
import 'package:salatime/view/screens/hadith/hadith_details_screen.dart';
import 'package:salatime/view/screens/hadith/hadith_home_screen.dart';
import 'package:salatime/view/screens/hadith/widget/hadith_card.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late HadithLibrary library;

  tearDown(() {
    HadithLibrary.resetForTest();
    Get.reset();
  });

  Future<void> open(
    WidgetTester tester,
    String code,
    String route, {
    Object? arguments,
  }) async {
    tester.view.physicalSize = const Size(400, 850) * 2;
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    await tester.runAsync(() async {
      library = await HadithLibrary.load(HadithLibrary.languageFor(code));
      Get.put(
        HomeLayoutController(
          sharedPreferences: await SharedPreferences.getInstance(),
        ),
      );
    });
    final strings =
        (jsonDecode(File('assets/language/$code.json').readAsStringSync())
                as Map)
            .cast<String, String>();
    Get.addTranslations({code: strings});
    await tester.pumpWidget(
      GetMaterialApp(
        locale: Locale(code),
        supportedLocales: [Locale(code)],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: const SizedBox(),
        getPages: RouteHelper.routes,
      ),
    );
    Get.toNamed<void>(route, arguments: arguments);
    await settle(tester);
  }

  testWidgets('home shows the daily card and opens a category', (tester) async {
    await open(tester, 'fr', RouteHelper.hadithBookName);
    expect(find.byType(HadithHomeScreen), findsOneWidget);
    expect(find.text('Hadith du jour'), findsOneWidget);
    expect(find.byType(HadithCard), findsOneWidget);
    expect(tester.takeException(), isNull);

    final category = library.topCategories.first;
    await tester.dragUntilVisible(
      find.text(category.title),
      find.byType(CustomScrollView),
      const Offset(0, -200),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text(category.title));
    await settle(tester);
    expect(find.byType(HadithCategoryScreen), findsOneWidget);
    expect(find.text('${category.count} Hadiths'), findsWidgets);
  });

  testWidgets('search lists the matching hadiths', (tester) async {
    await open(tester, 'fr', RouteHelper.hadithBookName);
    await tester.enterText(find.byType(TextField), 'Al-Baqarah');
    await tester.pump(const Duration(milliseconds: 400));
    await settle(tester);
    expect(find.text('Hadith du jour'), findsNothing);
    expect(find.byType(HadithCard), findsWidgets);

    await tester.tap(find.byTooltip('Fermer'));
    await settle(tester);
    expect(find.text('Hadith du jour'), findsOneWidget);
  });

  testWidgets('a hadith shows its text, source, explanation and lessons', (
    tester,
  ) async {
    await open(tester, 'fr', RouteHelper.hadithDetails, arguments: 4);
    final screen = find.byType(HadithDetailsScreen);
    expect(screen, findsOneWidget);
    for (final text in [
      'Degré : Authentique',
      'Traduction',
      'HadeethEnc.com · #6274',
      'Explication',
      'Enseignements',
      'Références',
      'Hadiths de la même catégorie',
    ]) {
      expect(find.text(text), findsOneWidget, reason: text);
    }
    // Published translation: no automatic translation warning on it.
    expect(find.text('Traduction automatique, non relue'), findsNothing);

    expect(find.textContaining('كَفَتَاهُ'), findsOneWidget);
    await tester.ensureVisible(find.byType(Switch));
    await tester.tap(find.byType(Switch));
    await settle(tester);
    expect(find.textContaining('كَفَتَاهُ'), findsNWidgets(2));
    expect(tester.takeException(), isNull);
  });

  testWidgets('an unreviewed translation says so', (tester) async {
    await tester.runAsync(() async {
      library = await HadithLibrary.load('fr');
    });
    final hadith = library.hadiths.firstWhere((item) => item.aiTranslated);
    await open(tester, 'fr', RouteHelper.hadithDetails, arguments: hadith.id);
    expect(find.text('Traduction automatique, non relue'), findsWidgets);
  });

  testWidgets('Arabic shows one text and no translation', (tester) async {
    await open(tester, 'ar', RouteHelper.hadithDetails, arguments: 4);
    expect(find.text('الشرح'), findsOneWidget);
    expect(find.text('الترجمة'), findsNothing);
    expect(find.byType(Switch), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Malay explains that the hadiths are in Indonesian', (
    tester,
  ) async {
    await open(tester, 'ms', RouteHelper.hadithBookName);
    expect(find.textContaining('bahasa Indonesia'), findsOneWidget);
  });

  // flutter test --dart-define=HADITH_SHOTS=/tmp/shots test/view/hadith_screens_test.dart
  const shots = String.fromEnvironment('HADITH_SHOTS');
  testWidgets('screenshots', skip: shots.isEmpty, (tester) async {
    await tester.runAsync(() async {
      for (final (family, file) in [
        ('Roboto', 'Roboto-Regular'),
        ('Roboto', 'Roboto-Bold'),
        ('Amiri', 'Amiri-Regular'),
        ('NotoNaskhArabic', 'NotoNaskhArabic-Regular'),
      ]) {
        final loader = FontLoader(family)
          ..addFont(rootBundle.load('assets/font/$file.ttf'));
        await loader.load();
      }
    });
    for (final (code, route, id) in [
      ('fr', RouteHelper.hadithBookName, null),
      ('fr', RouteHelper.hadithDetails, 4),
      ('ur', RouteHelper.hadithDetails, 4),
      ('ar', RouteHelper.hadithChapters, 28),
    ]) {
      await open(tester, code, route, arguments: id);
      tester.view.physicalSize = const Size(400, 2600);
      tester.view.devicePixelRatio = 1;
      await settle(tester);
      await expectLater(
        find.byType(GetMaterialApp),
        matchesGoldenFile('$shots/app-$code-${id ?? 'home'}.png'),
      );
      await tester.pumpWidget(const SizedBox());
      Get.reset();
    }
  });
}

/// Lets real asset reads and isolates finish between frames.
Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 40)),
    );
    await tester.pump(const Duration(milliseconds: 100));
  }
}
