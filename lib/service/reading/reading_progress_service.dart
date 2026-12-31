import 'dart:async';
import 'dart:math';

import 'package:flutter/widgets.dart';
import 'package:salatime/helper/athkar_catalog.dart';
import 'reading_progress_models.dart';
import 'reading_progress_store.dart';

export 'reading_progress_models.dart';
export 'reading_progress_store.dart';

/// Explicit readings only, kept on this phone. The phone's own backup carries
/// the document: Google's automatic backup on Android, iCloud on iPhone.
class ReadingProgressService extends ChangeNotifier
    with WidgetsBindingObserver {
  ReadingProgressService({
    ReadingProgressStore? store,
    AthkarCatalog? catalog,
    DateTime Function()? now,
    this.observeLifecycle = true,
  }) : _store = store ?? SharedPreferencesReadingProgressStore(),
       _catalog = catalog,
       _now = now ?? DateTime.now {
    _today = _day(_now());
  }

  static final instance = ReadingProgressService();
  static const documentKey = 'reading_progress_v2';
  final ReadingProgressStore _store;
  AthkarCatalog? _catalog;
  final DateTime Function() _now;
  final bool observeLifecycle;

  /// Written to storage. A count of zero is kept: it tells the other devices
  /// that a reading was unchecked.
  Map<String, ReadingProgressEntry> _saved = {};
  final List<List<ReadingProgressEntry>> _pending = [];
  Map<String, ReadingProgressEntry> _visible = {};
  Map<String, ReadingDailyStats>? _dailyCache;
  ReadingProgressStats? _statsCache;
  Future<void>? _initializing;
  Completer<void>? _queue;
  Timer? _midnight;
  bool _disposed = false;
  bool _foreground = true;
  bool _observing = false;
  bool initialized = false;
  late String _today;
  String get today => _day(_now());
  List<ReadingProgressEntry> get entries => List.unmodifiable(_visible.values);

  Future<void> initialize() {
    if (initialized) return Future.value();
    return _initializing ??= _initialize().whenComplete(() {
      _initializing = null;
    });
  }

  Future<void> _initialize() async {
    _catalog ??= await AthkarCatalog.load();
    final document = await _store.read(documentKey);
    if (document != null) {
      _saved = _decode(document);
    } else {
      final recovered = _recoverAccounts(await _store.readAccountEra());
      if (recovered.isNotEmpty) {
        await _store.write(documentKey, _document(recovered));
      }
      _saved = recovered;
    }
    if (_disposed) return;
    initialized = true;
    _rebuild();
    if (observeLifecycle && !_observing) {
      _observing = true;
      WidgetsBinding.instance.addObserver(this);
      _armMidnight();
    }
  }

  /// Up to version 1.0.40 the phone kept one document for the guest and one
  /// per account, with edits still waiting for the server in an outbox. They
  /// become a single history; the old documents are left untouched.
  Map<String, ReadingProgressEntry> _recoverAccounts(
    List<Map<String, dynamic>> documents,
  ) {
    final result = <String, ReadingProgressEntry>{};
    for (final document in documents) {
      final counts = <String, ReadingProgressEntry>{};
      for (final raw in [
        ..._rows(document['entries']),
        ..._rows(document['outbox']),
      ]) {
        // One unreadable row must not cost the rest of the history.
        final entry = _tryParse(raw);
        if (entry == null) continue;
        final merge = raw is Map && raw['merge'] == true;
        if (!merge || entry.count > (counts[entry.key]?.count ?? 0)) {
          counts[entry.key] = entry;
        }
      }
      for (final entry in counts.values.where((entry) => entry.count > 0)) {
        if (entry.count > (result[entry.key]?.count ?? 0)) {
          // Server revisions are not dates: any later edit must win.
          result[entry.key] = entry.at(0);
        }
      }
    }
    return result;
  }

  static List<dynamic> _rows(Object? value) => value is List ? value : const [];

  ReadingProgressEntry? _tryParse(Object? raw) {
    try {
      return _parseEntry(Map<String, dynamic>.from(raw as Map));
    } catch (_) {
      return null;
    }
  }

  int target(ReadingProgressKind kind, String itemKey) {
    if (kind == ReadingProgressKind.quran) {
      if (!QuranReadingKeys.contains(itemKey)) {
        throw ArgumentError('Invalid Quran verse');
      }
      return 1;
    }
    final entry = _catalog?.entry(itemKey);
    if (entry == null) throw ArgumentError('Unknown Athkar entry');
    return entry.repetitions ?? 1;
  }

  int count(ReadingProgressKind kind, String itemKey, {String? day}) =>
      _visible['${kind.name}|${day ?? today}|$itemKey']?.count ?? 0;
  int todayCount(ReadingProgressKind kind, String itemKey) =>
      count(kind, itemKey);
  bool isComplete(ReadingProgressKind kind, String itemKey, {String? day}) =>
      count(kind, itemKey, day: day) >= target(kind, itemKey);

  Future<void> increment(
    ReadingProgressKind kind,
    String itemKey, {
    String? day,
  }) {
    if (!initialized) {
      return initialize().then((_) => increment(kind, itemKey, day: day));
    }
    return setCount(
      kind,
      itemKey,
      min(target(kind, itemKey), count(kind, itemKey, day: day) + 1),
      day: day,
    );
  }

  Future<void> setCount(
    ReadingProgressKind kind,
    String itemKey,
    int value, {
    String? day,
  }) => setMany(kind, {itemKey: value}, day: day);

  Future<void> setMany(
    ReadingProgressKind kind,
    Map<String, int> counts, {
    String? day,
  }) {
    if (!initialized) {
      return initialize().then((_) => setMany(kind, counts, day: day));
    }
    if (_disposed) {
      return Future.error(StateError('Reading service is disposed'));
    }
    final selectedDay = day ?? today;
    if (!_validDay(selectedDay)) {
      return Future.error(ArgumentError('Invalid reading day'));
    }
    final changes = <ReadingProgressEntry>[];
    try {
      final time = _now().millisecondsSinceEpoch;
      for (final item in counts.entries) {
        if (item.value < 0 || item.value > target(kind, item.key)) {
          throw RangeError('Invalid reading count');
        }
        final previous = _visible['${kind.name}|$selectedDay|${item.key}'];
        if ((previous?.count ?? 0) == item.value) continue;
        changes.add(
          ReadingProgressEntry(
            kind: kind,
            itemKey: item.key,
            day: selectedDay,
            count: item.value,
            // Still newer than the last edit if the clock went backwards.
            revision: max(time, (previous?.revision ?? 0) + 1),
          ),
        );
      }
    } catch (error) {
      return Future.error(error);
    }
    if (changes.isEmpty) return Future.value();
    _pending.add(changes);
    _rebuild(); // Taps see the latest count before any storage await.
    return _serial(() async {
      try {
        final candidate = Map.of(_saved);
        for (final entry in changes) {
          candidate[entry.key] = entry;
        }
        await _store.write(documentKey, _document(candidate));
        _saved = candidate;
      } finally {
        _pending.remove(changes);
        if (!_disposed) _rebuild();
      }
    });
  }

  /// Adds the readings of another copy (iCloud). For each reading the latest
  /// edit wins; equal dates keep the greater count.
  Future<void> merge(Iterable<ReadingProgressEntry> incoming) async {
    await initialize();
    await _serial(() async {
      final candidate = Map.of(_saved);
      var changed = false;
      for (final entry in incoming) {
        final current = candidate[entry.key];
        if (current != null &&
            (entry.revision < current.revision ||
                entry.revision == current.revision &&
                    entry.count <= current.count)) {
          continue;
        }
        candidate[entry.key] = entry;
        changed = true;
      }
      if (!changed || _disposed) return;
      await _store.write(documentKey, _document(candidate));
      _saved = candidate;
      if (!_disposed) _rebuild();
    });
  }

  /// Reads rows written by [ReadingProgressEntry.toJson], ignoring rows that
  /// this version does not know.
  List<ReadingProgressEntry> parseRows(Iterable<dynamic> rows) => [
    for (final row in rows) ?_tryParse(row),
  ];

  /// Waits for local writes.
  Future<void> flushLocal() async {
    while (_queue != null) {
      await _queue!.future;
    }
  }

  Map<String, dynamic> _document(Map<String, ReadingProgressEntry> entries) => {
    'schema': 2,
    'entries': [for (final entry in entries.values) entry.toJson()],
  };

  Map<String, ReadingProgressEntry> _decode(Map<String, dynamic> json) {
    if (json['schema'] != 2 || json['entries'] is! List) {
      throw const FormatException('Invalid reading cache');
    }
    return {
      for (final entry in parseRows(json['entries'] as List)) entry.key: entry,
    };
  }

  ReadingProgressEntry _parseEntry(Map<String, dynamic> json) {
    final kind = switch (json['kind']) {
      'athkar' => ReadingProgressKind.athkar,
      'quran' => ReadingProgressKind.quran,
      _ => throw const FormatException('Invalid reading kind'),
    };
    final key = json['itemKey'];
    final day = json['day'];
    final value = json['count'];
    final revision = json['revision'] ?? 0;
    if (key is! String ||
        day is! String ||
        !_validDay(day) ||
        value is! int ||
        revision is! int ||
        revision < 0 ||
        revision > 9007199254740991) {
      throw const FormatException('Invalid reading record');
    }
    if (value < 0 || value > target(kind, key)) {
      throw const FormatException('Invalid reading count');
    }
    return ReadingProgressEntry(
      kind: kind,
      itemKey: key,
      day: day,
      count: value,
      revision: revision,
    );
  }

  Future<T> _serial<T>(Future<T> Function() work) async {
    final previous = _queue;
    final barrier = Completer<void>();
    _queue = barrier;
    if (previous != null) await previous.future;
    try {
      return await work();
    } finally {
      if (identical(_queue, barrier)) _queue = null;
      barrier.complete();
    }
  }

  void _rebuild() {
    _visible = Map.of(_saved);
    for (final changes in _pending) {
      for (final entry in changes) {
        _visible[entry.key] = entry;
      }
    }
    _invalidate();
  }

  void _invalidate() {
    _dailyCache = null;
    _statsCache = null;
    if (!_disposed) notifyListeners();
  }

  Map<String, ReadingDailyStats> get _days {
    if (_dailyCache != null) return _dailyCache!;
    final athkar = <String, List<int>>{};
    final verses = <String, Map<int, Set<int>>>{};
    for (final entry in _visible.values.where((e) => e.count > 0)) {
      if (entry.kind == ReadingProgressKind.athkar) {
        final values = athkar.putIfAbsent(entry.day, () => [0, 0]);
        values[1] += entry.count;
        if (entry.count >= target(entry.kind, entry.itemKey)) values[0]++;
      } else {
        final parts = entry.itemKey.split(':').map(int.parse).toList();
        verses
            .putIfAbsent(entry.day, () => {})
            .putIfAbsent(parts[0], () => {})
            .add(parts[1]);
      }
    }
    return _dailyCache = {
      for (final day in {...athkar.keys, ...verses.keys})
        day: ReadingDailyStats(
          day: day,
          athkarCompleted: athkar[day]?[0] ?? 0,
          athkarRepetitions: athkar[day]?[1] ?? 0,
          quranVerses:
              verses[day]?.values.fold<int>(0, (n, set) => n + set.length) ?? 0,
          quranSurahs:
              verses[day]?.entries
                  .where(
                    (e) =>
                        e.value.length ==
                        QuranReadingKeys.verseCounts[e.key - 1],
                  )
                  .length ??
              0,
        ),
    };
  }

  ReadingDailyStats statsForDay(String day) =>
      _days[day] ?? ReadingDailyStats(day: day);
  List<ReadingDailyStats> lastDays([int days = 7]) {
    if (days < 1 || days > 36600) throw RangeError.range(days, 1, 36600);
    final now = _now();
    return List.unmodifiable(
      List.generate(
        days,
        (index) => statsForDay(
          _day(DateTime(now.year, now.month, now.day - days + index + 1)),
        ),
      ),
    );
  }

  ReadingProgressStats get stats {
    if (_today != today) {
      _today = today;
      _statsCache = null;
    }
    if (_statsCache != null) return _statsCache!;
    final daily = statsForDay(today);
    final now = _now();
    var date = DateTime(now.year, now.month, now.day);
    if (!statsForDay(_day(date)).active) {
      date = DateTime(date.year, date.month, date.day - 1);
    }
    var streak = 0;
    while (statsForDay(_day(date)).active) {
      streak++;
      date = DateTime(date.year, date.month, date.day - 1);
    }
    return _statsCache = ReadingProgressStats(
      todayAthkarCompleted: daily.athkarCompleted,
      todayQuranVerses: daily.quranVerses,
      todayQuranSurahs: daily.quranSurahs,
      quranUniqueVerses: _visible.values
          .where((e) => e.kind == ReadingProgressKind.quran && e.count == 1)
          .map((e) => e.itemKey)
          .toSet()
          .length,
      lifetimeAthkarCompleted: _days.values.fold(
        0,
        (n, day) => n + day.athkarCompleted,
      ),
      currentStreak: streak,
      activeDays: _days.values.where((day) => day.active).length,
      last7Days: lastDays(),
    );
  }

  void refreshDay() {
    if (_today != today) {
      _today = today;
      _invalidate();
    }
  }

  void _armMidnight() {
    _midnight?.cancel();
    if (!observeLifecycle || !_foreground || _disposed) return;
    final now = _now();
    _midnight = Timer(
      DateTime(now.year, now.month, now.day + 1).difference(now),
      () {
        refreshDay();
        _armMidnight();
      },
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    if (_foreground) {
      refreshDay();
      _armMidnight();
    } else {
      _midnight?.cancel();
      unawaited(flushLocal());
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _midnight?.cancel();
    if (_observing) WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  static String _day(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
  static bool _validDay(String day) {
    if (!RegExp(
      r'^20[0-9]{2}-[0-9]{2}-[0-9]{2}$|^2100-[0-9]{2}-[0-9]{2}$',
    ).hasMatch(day)) {
      return false;
    }
    final date = DateTime.tryParse(day);
    return date != null && _day(date) == day;
  }
}
