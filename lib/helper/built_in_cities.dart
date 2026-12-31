import 'package:salatime/data/city_library.dart';
import 'package:salatime/data/model/response/city_suggestion_model.dart';
import 'package:salatime/helper/automatic_prayer_method.dart';
import 'package:salatime/util/app_constants.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Cities offered before any search. Their times are calculated on the phone.
class BuiltInCities {
  const BuiltInCities._();

  static final List<CitySuggestionModel> all = [
    CitySuggestionModel(
      name: 'Makkah',
      country: '',
      countryCode: 'SA',
      lat: 21.4225,
      lng: 39.8262,
    ),
  ];

  /// Earlier versions saved these cities by name only and read their times from
  /// a server table. Adding the coordinates makes the phone calculate them.
  static Future<void> addMissingCoordinates(SharedPreferences prefs) async {
    final manual =
        prefs.getBool(AppConstants.isPrayerTme) ??
        prefs.getBool(AppConstants.IS_MANUAL_PRAYER_TIME) ??
        false;
    if (!manual ||
        (prefs.getDouble(AppConstants.manualCityLat) != null &&
            prefs.getDouble(AppConstants.manualCityLng) != null)) {
      return;
    }
    final saved = prefs
        .getString(AppConstants.saveCityName)
        ?.trim()
        .toLowerCase();
    for (final city in all) {
      if (city.name.toLowerCase() != saved) continue;
      return _save(prefs, city);
    }
    if (saved == null) return;
    final name = CityLibrary.fold(saved.split(',').first).trim();
    final matches = await CityLibrary.search(name, language: 'en', limit: 1);
    if (matches.isEmpty || CityLibrary.fold(matches.first.name) != name) return;
    await _save(prefs, matches.first);
  }

  static Future<void> _save(
    SharedPreferences prefs,
    CitySuggestionModel city,
  ) async {
    await prefs.setDouble(AppConstants.manualCityLat, city.lat);
    await prefs.setDouble(AppConstants.manualCityLng, city.lng);
    await AutomaticPrayerMethod.saveCountry(
      prefs,
      manual: true,
      code: city.countryCode,
      latitude: city.lat,
      longitude: city.lng,
    );
  }
}
