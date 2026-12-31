import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:salatime/helper/athkar_catalog.dart';
import 'package:salatime/service/cloud/phone_cloud_backup.dart';
import 'package:salatime/service/reading/reading_progress_service.dart';
import 'package:salatime/util/app_constants.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The user's iCloud, as the native side exposes it.
class ICloud {
  Map<String, Object> values = {};
  int writes = 0;
  bool broken = false;

  Future<Object?> handle(MethodCall call) async {
    if (broken) throw PlatformException(code: 'unavailable');
    if (call.method == 'read') return {...values};
    writes++;
    final arguments = call.arguments as Map;
    values[arguments['key'] as String] = arguments['value'] as Uint8List;
    return null;
  }

  Map<String, dynamic> document(String key) =>
      jsonDecode(utf8.decode(gzip.decode(values[key]! as Uint8List)));
  Map<String, dynamic> get settings =>
      document(PhoneCloudBackup.settingsKey)['settings'];
  set settings(Map<String, dynamic> settings) =>
      values[PhoneCloudBackup.settingsKey] = Uint8List.fromList(
        gzip.encode(
          utf8.encode(
            jsonEncode({
              'schema': 1,
              'id': 'other-${writes++}',
              'settings': {'schemaVersion': 1, ...settings},
            }),
          ),
        ),
      );
}

const quran = ReadingProgressKind.quran;
const setupDone = {AppConstants.FIRST_LAUNCH_SETUP_COMPLETE_KEY: true};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late ICloud cloud;
  late SharedPreferences prefs;
  late ReadingProgressService readings;
  late PhoneCloudBackup backup;
  final open = <void Function()>[];

  /// Starts the app on a phone holding [values].
  Future<void> phone(
    Map<String, Object> values, {
    int maxReadingBytes = 700 * 1024,
  }) async {
    SharedPreferences.setMockInitialValues(values);
    prefs = await SharedPreferences.getInstance();
    readings = ReadingProgressService(
      catalog: AthkarCatalog(categories: []),
      now: () => DateTime(2026, 9, 13, 14),
      observeLifecycle: false,
    );
    backup = PhoneCloudBackup(
      readings: readings,
      maxReadingBytes: maxReadingBytes,
      reloadControllers: false,
    );
    open.addAll([backup.dispose, readings.dispose]);
    await backup.initialize();
  }

  Map<String, Object> content() => {
    for (final key in prefs.getKeys()) key: prefs.get(key)!,
  };

  Future<void> closeApp() async {
    for (final close in open) {
      close();
    }
    open.clear();
  }

  setUp(() {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    cloud = ICloud();
    messenger.setMockMethodCallHandler(PhoneCloudBackup.channel, cloud.handle);
  });
  tearDown(() async {
    await closeApp();
    messenger.setMockMethodCallHandler(PhoneCloudBackup.channel, null);
    debugDefaultTargetPlatformOverride = null;
  });

  test('a new iPhone finds the readings and settings again', () async {
    await phone({...setupDone, 'theme_mode': 'dark', 'language_code': 'fr'});
    await readings.setCount(quran, '1:1', 1);
    await readings.setCount(quran, '1:2', 1, day: '2026-09-10');
    await backup.sync();
    expect(cloud.settings['themeMode'], 'dark');
    await closeApp();

    await phone({});

    expect(prefs.getString('theme_mode'), 'dark');
    expect(prefs.getString('language_code'), 'fr');
    expect(readings.todayCount(quran, '1:1'), 1);
    expect(readings.statsForDay('2026-09-10').quranVerses, 1);
  });

  test('defaults of a new iPhone never replace a copy arriving late', () async {
    final saved = ICloud()
      ..settings = {'themeMode': 'dark', 'use24HourFormat': false};
    await phone({});
    expect(cloud.writes, 0);
    // During setup the user picks a method; Apple then delivers the old copy.
    await prefs.setString('selectedCalculationMethod', '3');
    backup.noteLocalChange();
    await backup.sync();
    cloud.values = saved.values;
    await backup.sync(replaced: true);
    expect(prefs.getString('theme_mode'), 'dark');
    expect(prefs.getBool('is24HrFormat'), false);
    expect(prefs.getString('selectedCalculationMethod'), '3');
    expect(cloud.settings['themeMode'], 'dark');
    expect(cloud.settings['calculationMethod'], '3');
  });

  test('an iPhone in use keeps its settings when a copy appears', () async {
    cloud.settings = {'themeMode': 'dark'};
    final writes = cloud.writes;
    await phone({...setupDone, 'theme_mode': 'light'});
    await backup.sync();
    expect(prefs.getString('theme_mode'), 'light');
    expect(cloud.writes, writes, reason: 'the other phone is left alone');
    await prefs.setBool('is24HrFormat', false);
    await backup.sync();
    expect(cloud.settings['use24HourFormat'], false);
  });

  test('edits made on two iPhones are combined', () async {
    await phone({...setupDone, 'theme_mode': 'light'});
    cloud.settings = {...cloud.settings, 'themeMode': 'dark'};
    await prefs.setBool('is24HrFormat', false);
    await backup.sync();
    expect(prefs.getString('theme_mode'), 'dark');
    expect(prefs.getBool('is24HrFormat'), false);
    expect(cloud.settings['themeMode'], 'dark');
    expect(cloud.settings['use24HourFormat'], false);
  });

  test('nothing is written while nothing changes', () async {
    await phone({...setupDone, 'theme_mode': 'dark'});
    await readings.setCount(quran, '1:1', 1);
    await backup.sync();
    final writes = cloud.writes;
    await backup.sync();
    await backup.sync();
    expect(cloud.writes, writes);
    final values = content();
    await closeApp();
    await phone(values.cast());
    expect(cloud.writes, writes, reason: 'after a restart');
  });

  test('a reading unchecked on one iPhone is unchecked on the other', () async {
    await phone({...setupDone});
    await readings.setCount(quran, '1:1', 1);
    await backup.sync();
    final other = content();
    await readings.setCount(quran, '1:1', 0);
    await readings.setCount(quran, '1:2', 1);
    await backup.sync();
    await closeApp();
    await phone(other.cast());
    expect(readings.todayCount(quran, '1:1'), 0);
    expect(readings.todayCount(quran, '1:2'), 1);
  });

  test('a history too large for iCloud keeps the latest days there', () async {
    await phone({...setupDone}, maxReadingBytes: 1200);
    for (var day = 10; day < 30; day++) {
      await readings.setMany(quran, {
        for (final key in QuranReadingKeys.keysForSurah(day)) key: 1,
      }, day: '2026-08-$day');
    }
    await backup.sync();
    final packed = cloud.values[PhoneCloudBackup.readingsKey]! as Uint8List;
    expect(packed.length, lessThanOrEqualTo(1200));
    final days = cloud.document(PhoneCloudBackup.readingsKey)['days'] as Map;
    expect(days.keys, contains('2026-08-29'));
    expect(days.keys, isNot(contains('2026-08-10')));
    expect(readings.statsForDay('2026-08-10').active, isTrue);
    final writes = cloud.writes;
    await backup.sync();
    expect(cloud.writes, writes);
  });

  test('unavailable, damaged or newer copies never harm the phone', () async {
    cloud.broken = true;
    await phone({...setupDone, 'theme_mode': 'light'});
    await readings.setCount(quran, '1:1', 1);
    await backup.sync();
    expect(readings.todayCount(quran, '1:1'), 1);
    cloud
      ..broken = false
      ..values = {
        PhoneCloudBackup.settingsKey: Uint8List.fromList([1, 2, 3]),
        PhoneCloudBackup.readingsKey: Uint8List.fromList(
          gzip.encode(utf8.encode('{"schema":2,"days":[]}')),
        ),
      };
    await backup.sync();
    expect(prefs.getString('theme_mode'), 'light');
    expect(cloud.document(PhoneCloudBackup.readingsKey)['schema'], 2);
  });

  test('Android leaves the backup to the system', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    cloud.broken = true;
    await phone({...setupDone});
    await backup.sync();
    expect(cloud.writes, 0);
  });
}
