import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:salatime/controller/localization_controller.dart';
import 'package:salatime/helper/additional_reminder_plan.dart';
import 'package:salatime/helper/prayer_notification_preferences.dart';
import 'package:salatime/service/first_launch_setup_service.dart';
import 'package:salatime/service/reading/reading_progress_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'preference_device.dart';
import 'preference_schema.dart';

/// Keeps a copy of the reading history and settings in the user's own iCloud,
/// through Apple's key-value storage. SalaTime runs no server for it.
///
/// Android needs nothing here: Google's automatic backup already carries the
/// app's preferences to a new phone.
class PhoneCloudBackup with WidgetsBindingObserver {
  PhoneCloudBackup({
    ReadingProgressService? readings,
    this.quietPeriod = const Duration(seconds: 10),
    this.maxReadingBytes = 700 * 1024,
    this.reloadControllers = true,
  }) : _readings = readings ?? ReadingProgressService.instance;

  static final instance = PhoneCloudBackup();
  static const channel = MethodChannel('net.salatime.app/cloud_backup');
  static const stateKey = 'icloud_settings_v1';
  static const settingsKey = 'settings_v1';
  static const readingsKey = 'readings_v1';

  final ReadingProgressService _readings;
  final Duration quietPeriod;

  /// Apple allows 1 MB for the whole app. Above this size the oldest days stay
  /// on the phone only.
  final int maxReadingBytes;
  final bool reloadControllers;
  final _changes = <StreamSubscription<void>>[];
  Timer? _timer;
  Future<void> _queue = Future.value();
  Future<void>? _initializing;
  int _localRevision = 0;
  bool _applying = false;
  bool _started = false;
  bool _disposed = false;

  static bool get supported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;

  Future<void> initialize() => _initializing ??= _initialize();

  Future<void> _initialize() async {
    if (!supported || _disposed) return;
    // The first read stores the default notifications. Do it before listening,
    // so that they are not taken for a choice made by the user.
    await AppPreferenceDevice(await SharedPreferences.getInstance()).capture();
    if (_disposed) return;
    channel.setMethodCallHandler((call) async {
      if (call.method != 'changed') return;
      // Apple reports the first download and a change of iCloud user apart.
      await sync(replaced: call.arguments == 'replaced');
    });
    for (final stream in <Stream<void>>[
      PrayerNotificationPreferences.changes,
      AdditionalReminderPreferences.changes,
    ]) {
      _changes.add(
        stream.listen((_) {
          if (!_applying) noteLocalChange();
        }),
      );
    }
    // Only a choice made by the user emits, even while settings are restored.
    _changes.add(
      LocalizationController.languageChanges.listen((_) => noteLocalChange()),
    );
    WidgetsBinding.instance.addObserver(this);
    _started = true;
    await _readings.initialize();
    _readings.addListener(_schedule);
    await sync();
  }

  /// Called for every setting the user edits.
  void noteLocalChange() {
    _localRevision++;
    _schedule();
  }

  void _schedule() {
    if (!_started || _disposed) return;
    _timer?.cancel();
    _timer = Timer(quietPeriod, () => unawaited(sync()));
  }

  /// Brings the phone and iCloud to the same content. Never throws: iCloud can
  /// be switched off, full or offline, and the phone keeps everything anyway.
  Future<void> sync({bool replaced = false}) {
    if (!supported || _disposed) return Future.value();
    _timer?.cancel();
    return _queue = _queue.then((_) async {
      try {
        final cloud =
            await channel.invokeMapMethod<String, dynamic>('read') ?? {};
        await _syncReadings(cloud[readingsKey]);
        await _syncSettings(cloud[settingsKey], replaced: replaced);
      } catch (error) {
        debugPrint('iCloud backup postponed: ${error.runtimeType}');
      }
    });
  }

  Future<void> _write(String key, Uint8List value) =>
      channel.invokeMethod<void>('write', {'key': key, 'value': value});

  static Uint8List _pack(Object value) =>
      Uint8List.fromList(gzip.encode(utf8.encode(jsonEncode(value))));

  static Map<String, dynamic>? _unpack(Object? value) {
    if (value is! Uint8List) return null;
    try {
      final decoded = jsonDecode(utf8.decode(gzip.decode(value)));
      return decoded is Map<String, dynamic> ? decoded : null;
    } catch (_) {
      return null;
    }
  }

  // Readings: every reading carries the date of its last edit, so two copies
  // can always be merged without losing one.

  Future<void> _syncReadings(Object? stored) async {
    final cloud = _unpack(stored);
    // A later version may use another format. Leave its copy alone.
    if (cloud != null && cloud['schema'] != 1) return;
    final remote = _readings.parseRows(_expand(cloud?['days']));
    await _readings.merge(remote);
    await _readings.flushLocal();
    final packed = _packReadings(_readings.entries);
    if (packed == null) return;
    final known = {for (final entry in remote) entry.key: entry};
    final unchanged =
        packed.entries.length == known.length &&
        packed.entries.every((entry) {
          final other = known[entry.key];
          return other?.count == entry.count &&
              other?.revision == entry.revision;
        });
    if (!unchanged) await _write(readingsKey, packed.bytes);
  }

  ({List<ReadingProgressEntry> entries, Uint8List bytes})? _packReadings(
    List<ReadingProgressEntry> all,
  ) {
    if (all.isEmpty) return null;
    var entries = [...all]
      ..sort((a, b) => '${b.day}|${b.key}'.compareTo('${a.day}|${a.key}'));
    while (true) {
      final bytes = _pack({'schema': 1, 'days': _compact(entries)});
      if (bytes.length <= maxReadingBytes || entries.length < 2) {
        return (entries: entries, bytes: bytes);
      }
      // Newest first: drop the oldest readings.
      final keep = entries.length * maxReadingBytes ~/ bytes.length * 9 ~/ 10;
      entries = entries.sublist(0, max(1, min(keep, entries.length - 1)));
    }
  }

  /// {day: {kind: {item: [count, revision]}}}
  static Map<String, dynamic> _compact(List<ReadingProgressEntry> entries) {
    final days = <String, Map<String, Map<String, List<int>>>>{};
    for (final entry in entries) {
      days
          .putIfAbsent(entry.day, () => {})
          .putIfAbsent(entry.kind.name, () => {})[entry.itemKey] = [
        entry.count,
        entry.revision,
      ];
    }
    return days;
  }

  static Iterable<Map<String, dynamic>> _expand(Object? days) sync* {
    if (days is! Map) return;
    for (final day in days.entries) {
      if (day.value is! Map) continue;
      for (final kind in (day.value as Map).entries) {
        if (kind.value is! Map) continue;
        for (final item in (kind.value as Map).entries) {
          final value = item.value;
          if (value is! List || value.length != 2) continue;
          yield {
            'day': day.key,
            'kind': kind.key,
            'itemKey': item.key,
            'count': value[0],
            'revision': value[1],
          };
        }
      }
    }
  }

  // Settings: `base` is what this phone and iCloud last agreed on. Settings
  // that differ from it were changed here and win over the iCloud copy.

  Future<void> _syncSettings(Object? stored, {required bool replaced}) async {
    final prefs = await SharedPreferences.getInstance();
    final device = AppPreferenceDevice(
      prefs,
      reloadControllers: reloadControllers,
    );
    final revision = _localRevision;
    final local = PreferenceSchema.clean(await device.capture());
    final cloud = _unpack(stored);
    if (cloud != null && cloud['schema'] != 1) return;
    final cloudId = cloud?['id'] as String?;
    final state = _state(prefs);
    // A phone whose setup is not finished is being restored; any other phone
    // already has settings that its owner is used to.
    final restoring =
        state?['restoring'] as bool? ??
        FirstLaunchSetupService(prefs).shouldShow;

    Future<void> remember(String? id, Document base, {bool? restoring}) =>
        prefs.setString(
          stateKey,
          jsonEncode({'id': id, 'base': base, 'restoring': ?restoring}),
        );

    // While restoring, `base` stays at the defaults: an older iCloud copy that
    // arrives late then only yields to what the user has changed since.
    Future<void> rememberUpload(String id, Document local) =>
        restoring && state != null
        ? remember(
            id,
            Map<String, dynamic>.from(state['base'] as Map),
            restoring: true,
          )
        : remember(id, local);

    if (cloudId == null) {
      if (state == null && restoring) {
        // The iCloud copy may still be downloading. These defaults must not
        // take its place, so nothing is sent until the user changes something.
        return remember(null, local, restoring: true);
      }
      if (state != null &&
          state['id'] == null &&
          PreferenceSchema.same(local, state['base'])) {
        return;
      }
      return _upload(local, (id) => rememberUpload(id, local));
    }
    if (cloudId == state?['id']) {
      if (PreferenceSchema.same(local, state!['base']) ||
          restoring &&
              PreferenceSchema.same(
                local,
                PreferenceSchema.clean(cloud!['settings']),
              )) {
        return;
      }
      return _upload(local, (id) => rememberUpload(id, local));
    }
    if (!restoring && (state == null || replaced)) {
      return remember(cloudId, local);
    }

    final remote = PreferenceSchema.clean(cloud!['settings']);
    final base = state == null
        ? local
        : Map<String, dynamic>.from(state['base'] as Map);
    final merged = _merge(base: base, local: local, remote: remote);
    _applying = true;
    final bool completed;
    try {
      completed = await device.applyIfCurrent(
        merged,
        () => !_disposed && revision == _localRevision,
      );
    } finally {
      _applying = false;
    }
    // An edit made meanwhile has scheduled the next attempt.
    if (!completed) return;
    final after = PreferenceSchema.clean(await device.capture());
    if (PreferenceSchema.same(merged, remote)) {
      return remember(cloudId, after);
    }
    return _upload(merged, (id) => remember(id, after));
  }

  Map<String, dynamic>? _state(SharedPreferences prefs) {
    try {
      final value = jsonDecode(prefs.getString(stateKey)!);
      return value is Map<String, dynamic> && value['base'] is Map
          ? value
          : null;
    } catch (_) {
      return null;
    }
  }

  Future<void> _upload(
    Document settings,
    Future<void> Function(String id) remember,
  ) async {
    final id =
        '${DateTime.now().microsecondsSinceEpoch}-${Random().nextInt(1 << 32)}';
    await _write(
      settingsKey,
      _pack({'schema': 1, 'id': id, 'settings': settings}),
    );
    await remember(id);
  }

  static Document _merge({
    required Document base,
    required Document local,
    required Document remote,
  }) {
    final before = PreferenceSchema.flatten(base);
    final now = PreferenceSchema.flatten(local);
    final result = PreferenceSchema.flatten(remote);
    for (final key in {...before.keys, ...now.keys}) {
      if (PreferenceSchema.same(before[key], now[key])) continue;
      if (now.containsKey(key)) {
        result[key] = now[key];
      } else {
        result.remove(key);
      }
    }
    // A language and its country are one choice.
    if (!PreferenceSchema.same(before['language'], now['language'])) {
      result.remove('country');
      if (now.containsKey('country')) result['country'] = now['country'];
    }
    return PreferenceSchema.clean(PreferenceSchema.expand(result));
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Leaving the app sends what is pending; coming back picks up the changes
    // made on another device.
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.resumed) {
      unawaited(sync());
    }
  }

  void dispose() {
    _disposed = true;
    _timer?.cancel();
    if (!_started) return;
    channel.setMethodCallHandler(null);
    _readings.removeListener(_schedule);
    for (final subscription in _changes) {
      unawaited(subscription.cancel());
    }
    WidgetsBinding.instance.removeObserver(this);
  }
}
