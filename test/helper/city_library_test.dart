import 'package:flutter_test/flutter_test.dart';
import 'package:salatime/data/city_library.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<List<String>> names(String query, [String language = 'fr']) async => [
    for (final city in await CityLibrary.search(query, language: language))
      city.displayName,
  ];

  test('finds cities in every language of the app, offline', () async {
    expect((await names('casabl')).first, 'Casablanca, Maroc');
    expect((await names('le caire')).first, 'Le Caire, Égypte');
    expect((await names('القاهره', 'ar')).first, startsWith('القاهرة, مصر'));
    expect((await names('Istanbul', 'tr')).first, endsWith('Türkiye'));
    expect((await names('ঢাকা', 'bn')).first, startsWith('ঢাকা'));
    expect((await names('کراچی', 'ur')).first, endsWith('پاکستان'));
  });

  test('ignores accents, case and hyphens', () async {
    expect((await names('fès')).first, endsWith('Maroc'));
    expect((await names('SAINT ETIENNE')).first, 'Saint-Étienne, France');
    expect(await names('  meknes ', 'en'), contains('Meknes, Morocco'));
  });

  test('a whole name comes before a longer one, then by population', () async {
    final paris = await CityLibrary.search('paris', language: 'en');
    expect(paris.first.countryCode, 'FR');
    expect(paris.first.lat, closeTo(48.85, 0.02));
    expect(paris.first.lng, closeTo(2.35, 0.02));
    expect(paris.length, 8);
    final makkah = await CityLibrary.search('mecca', language: 'en');
    expect(makkah.first.countryCode, 'SA');
  });

  test('unknown places and very short queries give nothing', () async {
    expect(await names('zzqxw'), isEmpty);
    expect(await names('a'), isEmpty);
    expect(await names('\n'), isEmpty);
    CityLibrary.release();
    expect(await names('rabat'), isNotEmpty);
  });
}
