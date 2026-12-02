import 'package:flutter/foundation.dart';
import 'package:hijri/hijri_calendar.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:salatime/helper/automatic_prayer_method.dart';

/// A local sighting correction, independent of prayer time adjustments.
///
/// By default the correction follows the country of the prayer location, with
/// the same table as the salatime.net Hijri calendar. Once the user changes it
/// by hand, their value is kept until they go back to the country default.
class IslamicCalendarPreferences {
  static const storageKey = 'hijri_date_adjustment_v1';
  static const manualKey = 'hijri_date_adjustment_manual_v1';
  static final offset = ValueNotifier<int>(0);

  /// Country of the saved prayer location, when it is known.
  static final country = ValueNotifier<String?>(null);

  /// Whether the user chose the correction instead of the country default.
  static final manual = ValueNotifier<bool>(false);

  /// Usual shift, in days, between the local start of the month and Umm
  /// al-Qura. Countries that wait for a local sighting of the crescent usually
  /// start a day later. Unlisted countries follow Umm al-Qura. Keep in sync
  /// with `config/hijri_pages.php` on the website.
  static const countryOffsets = <String, int>{
    'MA': -1,
    'MR': -1,
    'PK': -1,
    'IN': -1,
    'BD': -1,
    'LK': -1,
    'NP': -1,
    'IR': -1,
    'OM': -1,
    'MY': -1,
    'BN': -1,
    'SG': -1,
  };

  static int countryDefault(String? code) => countryOffsets[code] ?? 0;

  static Future<void> initialize([SharedPreferences? preferences]) async {
    final prefs = preferences ?? await SharedPreferences.getInstance();
    var stored = (prefs.getInt(storageKey) ?? 0).clamp(-2, 2);
    // Corrections saved before the country default existed were chosen by
    // the user: keep them.
    if (!prefs.containsKey(manualKey) && stored != 0) {
      await prefs.setBool(manualKey, true);
    }
    final isManual = prefs.getBool(manualKey) ?? false;
    final code = AutomaticPrayerMethod.configuredCountry(prefs);
    if (!isManual && code != null) {
      final expected = countryDefault(code);
      if (expected != stored && await prefs.setInt(storageKey, expected)) {
        stored = expected;
      }
    }
    country.value = code;
    manual.value = isManual;
    offset.value = stored;
  }

  static Future<void> setOffset(int value) async {
    if (value < -2 || value > 2) throw RangeError.range(value, -2, 2);
    final prefs = await SharedPreferences.getInstance();
    if (!await prefs.setInt(storageKey, value)) {
      throw StateError('Could not save the Hijri date correction');
    }
    await prefs.setBool(manualKey, true);
    manual.value = true;
    offset.value = value;
  }

  /// Drops the user's correction and follows the country again.
  static Future<void> useCountryDefault() async {
    final prefs = await SharedPreferences.getInstance();
    final code = AutomaticPrayerMethod.configuredCountry(prefs);
    final value = countryDefault(code);
    if (!await prefs.setInt(storageKey, value)) {
      throw StateError('Could not save the Hijri date correction');
    }
    await prefs.setBool(manualKey, false);
    country.value = code;
    manual.value = false;
    offset.value = value;
  }

  static HijriCalendar date(DateTime day) => HijriCalendar.fromDate(
    DateTime(day.year, day.month, day.day + offset.value),
  );

  static int daysInMonth(int year, int month) =>
      HijriCalendar().getDaysInMonth(year, month);

  static DateTime gregorian(int year, int month, int day) {
    final calendar = HijriCalendar();
    if (year < 1357 || year > 1499 || month < 1 || month > 12) {
      throw ArgumentError('Date is outside the supported calendar range');
    }
    if (day < 1 || day > calendar.getDaysInMonth(year, month)) {
      throw ArgumentError('Invalid Hijri day');
    }
    final base = calendar.hijriToGregorian(year, month, day);
    return DateTime(base.year, base.month, base.day - offset.value);
  }
}

class IslamicEvent {
  final String key;
  final int month;
  final int day;
  const IslamicEvent(this.key, this.month, this.day);

  DateTime dateInYear(int year) =>
      IslamicCalendarPreferences.gregorian(year, month, day);

  // These are calendar commemorations, not determinations of local moon
  // sighting. Same list as the salatime.net Hijri calendar.
  static const all = [
    IslamicEvent('event_new_year', 1, 1),
    IslamicEvent('event_ashura', 1, 10),
    IslamicEvent('event_mawlid', 3, 12),
    IslamicEvent('event_isra', 7, 27),
    IslamicEvent('event_mid_shaban', 8, 15),
    IslamicEvent('event_ramadan', 9, 1),
    IslamicEvent('event_laylat_al_qadr', 9, 27),
    IslamicEvent('event_eid_fitr', 10, 1),
    IslamicEvent('event_arafah', 12, 9),
    IslamicEvent('event_eid_adha', 12, 10),
  ];

  static List<IslamicEvent> on(int month, int day) => [
    for (final event in all)
      if (event.month == month && event.day == day) event,
  ];

  static int civilDaysBetween(DateTime first, DateTime second) => DateTime.utc(
    second.year,
    second.month,
    second.day,
  ).difference(DateTime.utc(first.year, first.month, first.day)).inDays;
}
