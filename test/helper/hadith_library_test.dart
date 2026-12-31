import 'package:flutter_test/flutter_test.dart';
import 'package:salatime/data/hadith_library.dart';
import 'package:salatime/util/app_constants.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  tearDown(HadithLibrary.resetForTest);

  test('every app language gets the same hadiths, with their text', () async {
    final languages = {
      for (final language in AppConstants.languages)
        HadithLibrary.languageFor(language.languageCode),
    };
    expect(languages, hasLength(9));
    List<int>? ids;
    for (final language in languages) {
      final library = await HadithLibrary.load(language);
      ids ??= [for (final hadith in library.hadiths) hadith.id];
      expect([for (final hadith in library.hadiths) hadith.id], ids);
      expect(ids, hasLength(greaterThan(4000)));
      for (final hadith in library.hadiths) {
        final where = '$language ${hadith.id}';
        expect(hadith.title, isNotEmpty, reason: where);
        expect(hadith.text, isNotEmpty, reason: where);
        expect(hadith.attribution, isNotEmpty, reason: where);
        expect(hadith.categoryIds, isNotEmpty, reason: where);
        expect(hadith.sourceName, isNotEmpty, reason: where);
      }
      // First, last and one per file: the details stay lined up.
      for (var i = 0; i < library.hadiths.length; i += 100) {
        final details = await library.details(library.hadiths[i]);
        expect(details.full, isNotEmpty, reason: '$language $i');
      }
      expect((await library.details(library.hadiths.last)).full, isNotEmpty);
    }
  });

  test('details belong to their hadith, in both languages', () async {
    final library = await HadithLibrary.load('fr');
    final hadith = library.byId(4)!;
    expect(hadith.title, contains('Al-Baqarah'));
    expect(hadith.gradeLabel, 'Authentique');
    expect(hadith.aiTranslated, isFalse);
    expect(
      hadith.sourceUri('fr').toString(),
      'https://hadeethenc.com/fr/browse/hadith/6274',
    );
    final details = await library.details(hadith);
    expect(details.full, contains('Al-Baqarah'));
    expect(details.explanation, isNotEmpty);
    expect(details.lessons, hasLength(3));
    final arabic = await library.details(hadith, language: 'ar');
    expect(arabic.full, contains('كَفَتَاهُ'));
    expect(arabic.references, contains('صحيح البخاري'));
  });

  test('categories count their sub-categories once', () async {
    final library = await HadithLibrary.load('en');
    expect(library.topCategories, isNotEmpty);
    for (final top in library.topCategories) {
      expect(library.inCategory(top), hasLength(top.count));
      for (final child in library.childrenOf(top)) {
        expect(child.count, lessThanOrEqualTo(top.count));
        expect(library.pathTo(child), [top, child]);
      }
    }
    final hadith = library.byId(4)!;
    final related = library.related(hadith);
    expect(related, isNotEmpty);
    expect(related, isNot(contains(hadith)));
  });

  test('search ignores accents and also reads Arabic', () async {
    final library = await HadithLibrary.load('fr');
    final plain = await library.search('priere vendredi');
    expect(plain, isNotEmpty);
    expect(await library.search('Prière VENDREDI'), plain);
    final arabic = await library.search('سورة البقرة كفتاه');
    expect(arabic.map((hadith) => hadith.id), contains(4));
    expect(await library.search('   '), isEmpty);
    expect(await library.search('zzzzqqq'), isEmpty);
  });

  test('the hadith of the day is the same in every language', () async {
    final day = DateTime(2026, 12, 31, 8);
    final french = await HadithLibrary.daily(day, 'fr');
    final arabic = await HadithLibrary.daily(DateTime(2026, 12, 31, 23), 'ar');
    final tomorrow = await HadithLibrary.daily(DateTime(2027, 1, 1), 'fr');
    expect(arabic.id, french.id);
    expect(tomorrow.id, isNot(french.id));
    final library = await HadithLibrary.load('fr');
    expect(library.byId(french.id)!.text, french.text);
  });

  test('Malay falls back to Indonesian and the rest to English', () {
    expect(HadithLibrary.languageFor('ms'), 'id');
    expect(HadithLibrary.languageFor('fr'), 'fr');
    expect(HadithLibrary.languageFor('de'), 'en');
    expect(HadithLibrary.languageFor(null), 'en');
  });
}
