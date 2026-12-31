import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:salatime/controller/package_prayer_time_controller.dart';
import 'package:salatime/controller/quran_controller.dart';
import 'package:salatime/controller/dua_controller.dart';
import 'package:salatime/controller/quran_settings_controller.dart';
import 'package:salatime/data/repository/dua_list_repo.dart';
import 'package:salatime/data/repository/quran_setting_repo.dart';
import 'package:salatime/data/repository/sifatname_list_repo.dart';
import 'package:salatime/util/app_constants.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late SharedPreferences prefs;

  Future<void> start(Map<String, Object> values) async {
    SharedPreferences.setMockInitialValues(values);
    prefs = await SharedPreferences.getInstance();
  }

  test('lists, duas, names and settings load without the server', () async {
    await start({});
    final quran = QuranController(
      quranRepo: QuranRepo(sharedPreferences: prefs),
    );
    await quran.fetchSuraListData();
    expect(quran.suraListApiData!.data, hasLength(114));
    await quran.fetchJuzListData();
    expect(quran.juzListApiData!.data, hasLength(30));
    await quran.fetchSifatNameListData();
    final names = quran.sifatNameApiData!.data!;
    expect(names.map((name) => name.id), List.generate(99, (i) => i + 1));
    for (final name in names) {
      await quran.fetchSifatNameDetailsData(sifatNameId: '${name.id}');
      final details = quran.sifatnameDetailsApidata!.data!;
      expect(details.arName, name.arName);
      expect(details.meaning, isNotEmpty);
      expect(details.nameBenefits, isNotEmpty);
    }

    final dua = DuaController(duaRepo: DuaRepo(sharedPreferences: prefs));
    await dua.fetchDuaListData();
    expect(dua.duaApiData!.data, hasLength(21));
    for (final item in dua.duaApiData!.data!) {
      await dua.fetchDuaDetailsData(duaId: '${item.id}');
      expect(dua.duaDetailApiData!.data!.enShortName, item.enShortName);
      expect(dua.duaDetailApiData!.data!.arFullName, isNotEmpty);
    }

    final settings = SettingsController(
      quranSettingRepo: QuranSettingsRepo(sharedPreferences: prefs),
    );
    await settings.fetchMosqueSettingsData();
    expect(settings.mosqueSettingsLoadFailed, isFalse);
    expect(settings.mosqueSettingsApiData!.data!.zakatDescription, isNotEmpty);
    expect(settings.mosqueSettingsApiData!.data!.homeLayout, 'modern');
  });

  test('a city saved by name gets calculated times, not the table', () async {
    await start({
      AppConstants.isPrayerTme: true,
      AppConstants.IS_MANUAL_PRAYER_TIME: true,
      AppConstants.saveCityName: 'Makkah',
    });
    const channel = MethodChannel('flutter_timezone');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (_) async => 'Asia/Riyadh');
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    final controller = PrayerTimeController();
    await controller.refreshConfiguredPrayerTime();
    final model = await controller.getPrayerTimeForDate(DateTime(2026, 12, 31));
    expect(model!.calculatedLocally, isTrue);
    expect(controller.usesManualPrayerTimetable, isFalse);
    final day = model.data!;
    expect(day.zuhrStart, startsWith('12:2'));
    expect(day.asrStart, startsWith('15:'));
    expect(day.maghribStart, startsWith('17:'));
    expect(prefs.getDouble(AppConstants.manualCityLat), 21.4225);
  });
}
