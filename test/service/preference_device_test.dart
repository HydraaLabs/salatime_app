import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:salatime/helper/notification_sound_catalog.dart';
import 'package:salatime/helper/prayer_notification_preferences.dart';
import 'package:salatime/helper/additional_reminder_plan.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:salatime/service/cloud/preference_device.dart';
import 'package:salatime/service/cloud/preference_schema.dart';

Document copy(Document value) =>
    Map<String, dynamic>.from(jsonDecode(jsonEncode(value)));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('numbers compare by value and reset markers keep child edits', () {
    expect(PreferenceSchema.same(22.0, 22), true);
    expect(PreferenceSchema.same(22.5, 22), false);
    for (final flat in [
      {'parent.child': 1, 'parent': <String, dynamic>{}},
      {'parent': <String, dynamic>{}, 'parent.child': 1},
    ]) {
      expect(PreferenceSchema.expand(flat), {
        'parent': {'child': 1},
      });
    }
  });
  test(
    'whitelist excludes secrets, precise location, OS grants and personal file URIs',
    () {
      final result = PreferenceSchema.clean({
        'schemaVersion': 1,
        'accessToken': 'secret',
        'latitude': 34.123,
        'permissions': {'notifications': true},
        'themeMode': 'dark',
        'sounds': {
          'adhan': 'content://private/audio.mp3',
          'before': 'custom_${'a' * 64}',
          'after': 'silent',
        },
        'silence': {
          'enabled': true,
          'access': true,
          'ruleId': 'os-private',
          'duration': -1,
        },
        'reader': {'font': '../../private', 'arabicSize': 100000},
        'widgets': {'opacity': 500, 'city': true},
      });
      expect(result['sounds'], {
        'adhan': 'azan_2',
        'before': 'noti_beep',
        'after': 'silent',
      });
      expect(result['silence'], {'enabled': true});
      expect(result['widgets'], {'city': true});
      expect(jsonEncode(result), isNot(contains('secret')));
      expect(jsonEncode(result), isNot(contains('content://')));
      expect(result.containsKey('latitude'), false);
    },
  );
  test(
    'app snapshot exports bundled fallback while leaving own personal selection intact',
    () async {
      SharedPreferences.setMockInitialValues({
        'selectedSoundName': 'custom_${'a' * 64}',
        'theme_mode': 'dark',
        'manual_city_lat': 34.4,
        'secure_token': 'secret',
        'personal_notification_sounds_v1': 'private',
      });
      final prefs = await SharedPreferences.getInstance();
      final adapter = AppPreferenceDevice(prefs, reloadControllers: false);
      final snapshot = await adapter.capture();
      expect(snapshot['sounds']['adhan'], 'azan_2');
      expect(jsonEncode(snapshot), isNot(contains('private')));
      expect(jsonEncode(snapshot), isNot(contains('secret')));
      await adapter.apply({...snapshot, 'themeMode': 'light'});
      expect(prefs.getString('selectedSoundName'), 'custom_${'a' * 64}');
      expect(prefs.getString('theme_mode'), 'light');
    },
  );
  test(
    'fresh device receiving personal sound reference safely uses bundled sound',
    () async {
      SharedPreferences.setMockInitialValues({'selectedSoundName': 'azan_1'});
      final prefs = await SharedPreferences.getInstance();
      await AppPreferenceDevice(prefs, reloadControllers: false).apply({
        'schemaVersion': 1,
        'sounds': {'adhan': 'custom_${'b' * 64}'},
      });
      expect(prefs.getString('selectedSoundName'), 'azan_2');
    },
  );
  test('every bundled Moatheni choice survives cloud validation', () {
    for (final key in NotificationSoundCatalog.keys) {
      final clean = PreferenceSchema.clean({
        'sounds': {'adhan': key, 'before': key, 'after': key},
        'additionalReminders': {
          'duha': {'enabled': true, 'sound': key, 'minutes': 20},
        },
      });
      expect(clean['sounds']['adhan'], key);
      expect(clean['sounds']['before'], key);
      expect(clean['additionalReminders']['duha']['sound'], key);
    }
  });
  test(
    'cloud silence restore keeps OS activation a local explicit action',
    () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      final methods = <MethodCall>[];
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(AppPreferenceDevice.silenceChannel, (
        call,
      ) async {
        methods.add(call);
        return {'supported': true, 'enabled': false, 'access': false};
      });
      addTearDown(() {
        debugDefaultTargetPlatformOverride = null;
        messenger.setMockMethodCallHandler(
          AppPreferenceDevice.silenceChannel,
          null,
        );
      });
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final adapter = AppPreferenceDevice(prefs, reloadControllers: false);
      await adapter.apply({
        'silence': {'enabled': true, 'delay': 8, 'duration': 25},
      });
      final write = methods.singleWhere((call) => call.method == 'set');
      expect(write.arguments, {'delay': 8, 'duration': 25});
      expect(
        methods.every((call) => call.method == 'get' || call.method == 'set'),
        true,
      );
      expect(AppPreferenceDevice.silenceNeedsActivation.value, true);
      expect((await adapter.capture())['silence']['enabled'], true);
      await adapter.apply({
        'silence': {'enabled': false, 'delay': 8, 'duration': 25},
      });
      expect(
        methods.lastWhere((call) => call.method == 'set').arguments['enabled'],
        false,
      );
      expect(AppPreferenceDevice.silenceNeedsActivation.value, false);
    },
  );
  test(
    'all prayer phase tuples normalize personal sounds to their dedicated defaults',
    () {
      final clean = PreferenceSchema.clean({
        'schemaVersion': 1,
        'prayerNotificationSettings': {
          for (final phase in PrayerNotificationPhase.values)
            phase.name: {
              for (final prayer in PrayerNotificationPrayer.values)
                prayer.name: {
                  'enabled': prayer != PrayerNotificationPrayer.sunrise,
                  'sound': 'custom_${'a' * 64}',
                  'minutes': phase == PrayerNotificationPhase.adhan ? 0 : 60,
                  'localUri': 'content://private-file',
                },
            },
        },
      });
      expect(
        PreferenceSchema.prayerPhases,
        PrayerNotificationPhase.values.map((v) => v.name).toSet(),
      );
      expect(
        PreferenceSchema.notificationPrayers,
        PrayerNotificationPrayer.values.map((v) => v.name).toSet(),
      );
      for (final phase in PrayerNotificationPhase.values) {
        for (final prayer in PrayerNotificationPrayer.values) {
          final row =
              clean['prayerNotificationSettings'][phase.name][prayer.name];
          expect(
            row['sound'],
            PrayerNotificationSetting.defaults(prayer, phase).sound,
          );
          expect(NotificationSoundCatalog.contains(row['sound']), true);
          expect(row.containsKey('localUri'), false);
        }
      }
      expect(jsonEncode(clean), isNot(contains('custom_')));
      expect(jsonEncode(clean), isNot(contains('content://')));
    },
  );
  test('notification schema rejects invalid phases, fields and JSON types', () {
    final clean = PreferenceSchema.clean({
      'prayerNotificationSettings': {
        'invalid': {
          'fajr': {'enabled': true},
        },
        'before': {
          'fajr': {'enabled': 'true', 'minutes': 121, 'secret': 'x'},
          'unknown': {},
        },
        'adhan': {
          'jumaa': {'enabled': false, 'minutes': 1, 'sound': 'silent'},
        },
        'after': {
          'sunrise': {'enabled': true, 'minutes': '10'},
        },
      },
    });
    expect(clean['prayerNotificationSettings'], {
      'before': {'fajr': {}},
      'adhan': {
        'jumaa': {'enabled': false, 'sound': 'silent'},
      },
      'after': {
        'sunrise': {'enabled': true},
      },
    });
  });
  test(
    'additional reminder types, contextual sounds and timing limits survive portable schema',
    () {
      expect(
        PreferenceSchema.extraTypes,
        AdditionalReminderType.values.map((v) => v.name).toSet(),
      );
      final extras = {
        for (final type in AdditionalReminderType.values)
          type.name: {
            ...AdditionalReminderSetting.defaults(type).toJson(),
            'sound': 'custom_${'b' * 64}',
            'useDefaultSound': true,
          },
      };
      final clean = PreferenceSchema.clean({'additionalReminders': extras});
      for (final type in AdditionalReminderType.values) {
        expect(
          PreferenceSchema.extraAnchors[type.name],
          AdditionalReminderSetting.allowedAnchors(type).toSet(),
        );
        final row = clean['additionalReminders'][type.name];
        expect(row['sound'], AdditionalReminderSetting.defaults(type).sound);
        expect(row['useDefaultSound'], true);
        expect(row['minutes'], extras[type.name]!['minutes']);
      }
      final invalid = PreferenceSchema.clean({
        'additionalReminders': {
          'fajrAlarm': {'minutes': 121},
          'bedtime': {'minutes': 121},
          'middleNight': {'minutes': -1},
          'lastThird': {'minutes': 121},
          'mondayThursday': {'useDefaultSound': 'true'},
        },
      });
      for (final row in (invalid['additionalReminders'] as Map).values) {
        expect(row, isEmpty);
      }
    },
  );
  test(
    'notification overrides roundtrip, retain local personal audio, and reset on another device',
    () async {
      final custom = 'custom_${'c' * 64}';
      final original = {
        'before': {
          'fajr': {'enabled': true, 'minutes': 7, 'sound': custom},
        },
      };
      SharedPreferences.setMockInitialValues({
        PrayerNotificationPreferences.storageKey: jsonEncode(original),
      });
      final prefs = await SharedPreferences.getInstance();
      final adapter = AppPreferenceDevice(prefs, reloadControllers: false);
      final snapshot = await adapter.capture();
      expect(
        snapshot['prayerNotificationSettings']['before']['fajr']['sound'],
        'moatheni_before_prayer_fajr',
      );
      final updated = copy(snapshot);
      updated['prayerNotificationSettings']['before']['fajr']['minutes'] = 11;
      await adapter.apply(updated);
      var local = await PrayerNotificationPreferences.loadOverrides(prefs);
      expect(local['before']['fajr']['minutes'], 11);
      expect(local['before']['fajr']['sound'], custom);
      // A portable export restores the correct bundled fallback on a fresh device.
      await PrayerNotificationPreferences.replaceOverrides({}, prefs);
      await adapter.apply(updated);
      local = await PrayerNotificationPreferences.loadOverrides(prefs);
      expect(local['before']['fajr']['sound'], 'moatheni_before_prayer_fajr');
      await PrayerNotificationPreferences.replaceOverrides({}, prefs);
      final reset = await adapter.capture();
      expect(reset['prayerNotificationSettings'], isEmpty);
      await PrayerNotificationPreferences.replaceOverrides(original, prefs);
      await adapter.apply(reset);
      expect(await PrayerNotificationPreferences.loadOverrides(prefs), isEmpty);
    },
  );
  test(
    'older account backups migrate global prayer choices and combined fasting clocks without data loss',
    () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final adapter = AppPreferenceDevice(prefs, reloadControllers: false);
      await adapter
          .capture(); // The v2 key already exists before the old cloud document arrives.
      await adapter.apply({
        'schemaVersion': 1,
        'sounds': {'adhan': 'silent'},
        'prayerNotifications': {
          '1': false,
          '2': true,
          '3': true,
          '4': true,
          '5': true,
        },
        'additionalReminders': {
          'mondayThursday': {
            'enabled': true,
            'sound': 'moatheni_thursday_fasting',
            'minutes': 1234,
          },
          'whiteDays': {'enabled': true, 'sound': 'silent', 'minutes': 1321},
          'duha': {'enabled': true, 'sound': 'noti_beep', 'minutes': 21},
        },
      });
      final captured = await adapter.capture();
      final prayers = await PrayerNotificationPreferences.load(prefs);
      expect(
        prayers
            .firstWhere(
              (s) =>
                  s.phase == PrayerNotificationPhase.adhan &&
                  s.prayer == PrayerNotificationPrayer.fajr,
            )
            .enabled,
        false,
      );
      expect(
        prayers
            .firstWhere(
              (s) =>
                  s.phase == PrayerNotificationPhase.adhan &&
                  s.prayer == PrayerNotificationPrayer.asr,
            )
            .sound,
        'silent',
      );
      expect(captured['prayerNotifications']['1'], false);
      final extras = captured['additionalReminders'];
      for (final type in ['monday', 'thursday']) {
        expect(extras[type]['enabled'], true);
        expect(extras[type]['anchor'], 'clock');
        expect(extras[type]['minutes'], 1234);
        expect(extras[type]['sound'], 'moatheni_thursday_fasting');
        expect(extras[type]['useDefaultSound'], false);
      }
      expect(extras['mondayThursday']['enabled'], false);
      expect(extras['whiteDays']['anchor'], 'clock');
      expect(extras['whiteDays']['minutes'], 1321);
      expect(extras['duha']['anchor'], 'afterSunrise');
      expect(extras['duha']['minutes'], 21);
      expect(extras['duha']['sound'], 'moatheni_duha');
      expect(extras['duha']['useDefaultSound'], true);
    },
  );
  test(
    'legacy reminder master flags reflect authoritative per-prayer settings',
    () async {
      SharedPreferences.setMockInitialValues({
        'before_adhan_reminder_enabled': false,
        'after_adhan_reminder_enabled': false,
      });
      final prefs = await SharedPreferences.getInstance();
      final adapter = AppPreferenceDevice(prefs, reloadControllers: false);
      await PrayerNotificationPreferences.replaceOverrides({
        'before': {
          'fajr': {'enabled': true},
        },
        'after': {
          'isha': {'enabled': true},
        },
      }, prefs);
      final enabled = await adapter.capture();
      expect(enabled['reminders']['beforeEnabled'], true);
      expect(enabled['reminders']['afterEnabled'], true);
      await prefs.setBool('before_adhan_reminder_enabled', true);
      await prefs.setBool('after_adhan_reminder_enabled', true);
      await PrayerNotificationPreferences.replaceOverrides({
        for (final phase in [
          PrayerNotificationPhase.before,
          PrayerNotificationPhase.after,
        ])
          phase.name: {
            for (final prayer in PrayerNotificationPrayer.values)
              prayer.name: {'enabled': false},
          },
      }, prefs);
      final disabled = await adapter.capture();
      expect(disabled['reminders']['beforeEnabled'], false);
      expect(disabled['reminders']['afterEnabled'], false);
      // A v2 restore owns its settings even when a legacy companion flag disagrees.
      enabled['reminders']['beforeEnabled'] = false;
      await adapter.apply(enabled);
      expect((await adapter.capture())['reminders']['beforeEnabled'], true);
    },
  );
  test(
    'app adapter stops stale writes after an asynchronous preference save',
    () async {
      SharedPreferences.setMockInitialValues({
        'theme_mode': 'light',
        'language_code': 'fr',
      });
      final prefs = await SharedPreferences.getInstance();
      final adapter = AppPreferenceDevice(prefs, reloadControllers: false);
      final completed = await adapter.applyIfCurrent({
        'schemaVersion': 1,
        'themeMode': 'dark',
        'language': 'ar',
      }, () => prefs.getString('theme_mode') != 'dark');
      expect(completed, false);
      expect(prefs.getString('theme_mode'), 'dark');
      expect(prefs.getString('language_code'), 'fr');
    },
  );
  test('adjustments reset to zero reach another device', () async {
    SharedPreferences.setMockInitialValues({'prayerAdjustments': '{}'});
    final prefs = await SharedPreferences.getInstance();
    final adapter = AppPreferenceDevice(prefs, reloadControllers: false);
    final reset = await adapter.capture();
    expect(reset['prayerAdjustments']['fajr'], 0);
    await prefs.setString('prayerAdjustments', '{"fajr":7,"asr":3}');
    await adapter.apply(reset);
    final local = jsonDecode(prefs.getString('prayerAdjustments')!) as Map;
    expect([local['fajr'], local['asr']], [0, 0]);
  });
}
