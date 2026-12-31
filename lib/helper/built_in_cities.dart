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
      await prefs.setDouble(AppConstants.manualCityLat, city.lat);
      await prefs.setDouble(AppConstants.manualCityLng, city.lng);
      await AutomaticPrayerMethod.saveCountry(
        prefs,
        manual: true,
        code: city.countryCode,
        latitude: city.lat,
        longitude: city.lng,
      );
      return;
    }
  }
}
