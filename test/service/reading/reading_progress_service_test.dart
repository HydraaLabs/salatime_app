import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:salatime/helper/athkar_catalog.dart';
import 'package:salatime/service/reading/reading_progress_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

class MemoryStore implements ReadingProgressStore {
  final values = <String, Map<String, dynamic>>{};
  int writes = 0;
  Completer<void>? gate;
  bool fail = false;
  int? failAt;
  @override
  Future<Map<String, dynamic>?> read(String key) async => values[key];
  @override
  Future<void> write(String key, Map<String, dynamic> document) async {
    writes++;
    await gate?.future;
    if (fail || writes == failAt) throw StateError('storage unavailable');
    values[key] = jsonDecode(jsonEncode(document)) as Map<String, dynamic>;
  }

  @override
  Future<List<Map<String, dynamic>>> readAccountEra() async => const [];
}

final catalog = AthkarCatalog(
  categories: [
    AthkarCategory(
      id: 'morning',
      titleArabic: '',
      entries: [
        const AthkarEntry(
          id: 'morning:1',
          sourceId: 1,
          categoryId: 'morning',
          body: 'ذكر',
          repetition: 'ثلاث مرات',
        ),
        const AthkarEntry(
          id: 'morning:2',
          sourceId: 2,
          categoryId: 'morning',
          body: 'دعاء',
        ),
      ],
    ),
  ],
);
const quran = ReadingProgressKind.quran;
const athkar = ReadingProgressKind.athkar;
Future<void> settle() async {
  for (var i = 0; i < 12; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

ReadingProgressService make({
  ReadingProgressStore? store,
  DateTime Function()? now,
}) => ReadingProgressService(
  store: store ?? MemoryStore(),
  catalog: catalog,
  now: now ?? () => DateTime(2026, 9, 13, 14),
  observeLifecycle: false,
);

/// A reading as 1.0.40 and earlier stored it.
Map<String, dynamic> row(
  String kind,
  String item,
  int count, {
  String day = '2026-09-13',
  int? revision,
  String? id,
  bool merge = false,
}) => {
  'id': ?id,
  'kind': kind,
  'itemKey': item,
  'day': day,
  'count': count,
  'revision': ?revision,
  if (merge) 'merge': true,
};
String oldDocument(List<Object> entries, [List<Object> outbox = const []]) =>
    jsonEncode({
      'schema': 1,
      'cursor': 9,
      'entries': entries,
      'outbox': outbox,
    });

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('history of the former accounts', () {
    final guest = SharedPreferencesReadingProgressStore.legacyKey(null);
    final mine = SharedPreferencesReadingProgressStore.legacyKey('A');
    final other = SharedPreferencesReadingProgressStore.legacyKey('B');
    final owner =
        'cloud_sync_v1_${base64Url.encode(utf8.encode('https://salatime.net|deviceOwner'))}';
    final documents = {
      guest: oldDocument([row('quran', '1:1', 1)]),
      mine: oldDocument(
        [
          row('athkar', 'morning:1', 1, revision: 4),
          row('quran', '1:2', 1, revision: 5),
          row('quran', '1:3', 1, day: '2026-09-12', revision: 6),
          row('quran', '999:1', 1, revision: 7),
        ],
        [
          row('athkar', 'morning:1', 3, id: 'x'),
          row('quran', '1:2', 0, id: 'y'),
          row('quran', '1:4', 1, id: 'z', merge: true),
        ],
      ),
      other: oldDocument([row('quran', '1:5', 1, revision: 2)]),
    };

    test('a signed-in user keeps the account and guest readings', () async {
      SharedPreferences.setMockInitialValues({
        ...documents,
        owner: jsonEncode({'id': 'A'}),
      });
      final service = make(store: SharedPreferencesReadingProgressStore());
      await service.initialize();
      expect(service.todayCount(athkar, 'morning:1'), 3);
      expect(service.todayCount(quran, '1:1'), 1);
      expect(service.todayCount(quran, '1:2'), 0, reason: 'unchecked offline');
      expect(service.statsForDay('2026-09-12').quranVerses, 1);
      expect(service.todayCount(quran, '1:4'), 1);
      expect(service.todayCount(quran, '1:5'), 0, reason: 'another account');
      // Later edits build on it, and the old documents stay as they were.
      await service.setCount(quran, '1:1', 0);
      service.dispose();
      final prefs = await SharedPreferences.getInstance();
      for (final document in documents.entries) {
        expect(prefs.getString(document.key), document.value);
      }
      final restarted = make(store: SharedPreferencesReadingProgressStore());
      await restarted.initialize();
      expect(restarted.todayCount(quran, '1:1'), 0);
      expect(restarted.todayCount(athkar, 'morning:1'), 3);
      restarted.dispose();
    });

    test('a signed-out user finds every reading left on the phone', () async {
      SharedPreferences.setMockInitialValues({
        ...documents,
        'reading_progress_v1_broken': '{not json',
        owner: jsonEncode({'id': null}),
      });
      final service = make(store: SharedPreferencesReadingProgressStore());
      await service.initialize();
      expect(service.todayCount(athkar, 'morning:1'), 3);
      expect(service.stats.todayQuranVerses, 3);
      service.dispose();
    });

    test('nothing to recover starts empty', () async {
      SharedPreferences.setMockInitialValues({});
      final service = make(store: SharedPreferencesReadingProgressStore());
      await service.initialize();
      expect(service.entries, isEmpty);
      service.dispose();
    });
  });

  test('merging another copy keeps the latest edit of each reading', () async {
    var now = DateTime(2026, 9, 13, 14);
    final store = MemoryStore();
    final service = make(store: store, now: () => now);
    await service.initialize();
    await service.setCount(quran, '1:1', 1);
    final first = service.entries.single;
    now = DateTime(2026, 9, 13, 15);
    await service.setCount(quran, '1:2', 1);
    await service.setCount(quran, '1:2', 0);
    ReadingProgressEntry entry(String item, int count, int revision) =>
        ReadingProgressEntry(
          kind: quran,
          itemKey: item,
          day: '2026-09-13',
          count: count,
          revision: revision,
        );
    await service.merge([
      entry('1:1', 0, first.revision + 1),
      entry('1:2', 1, first.revision),
      entry('1:3', 1, 0),
    ]);
    expect(service.todayCount(quran, '1:1'), 0, reason: 'unchecked later');
    expect(service.todayCount(quran, '1:2'), 0, reason: 'older copy');
    expect(service.todayCount(quran, '1:3'), 1);
    final writes = store.writes;
    await service.merge([...service.entries]);
    expect(store.writes, writes, reason: 'nothing new');
    // A clock set back must not make a new edit look older.
    final before = service.entries.firstWhere((e) => e.itemKey == '1:1');
    now = DateTime(2020);
    await service.setCount(quran, '1:1', 1, day: '2026-09-13');
    await service.merge([before]);
    expect(service.statsForDay('2026-09-13').quranVerses, 2);
    service.dispose();
  });

  test('canonical Quran bounds include 87:19 and exactly 6236 verses', () {
    expect(QuranReadingKeys.verseCounts.length, 114);
    expect(QuranReadingKeys.verseCounts.reduce((a, b) => a + b), 6236);
    expect(QuranReadingKeys.contains('87:19'), isTrue);
    for (final key in [
      '0:1',
      '115:1',
      '1:8',
      '01:1',
      '2:287',
      '87:20',
      '1:0',
    ]) {
      expect(QuranReadingKeys.contains(key), isFalse);
    }
    expect(QuranReadingKeys.keysForSurah(2).length, 286);
  });
  test(
    'rapid increments are immediately optimistic with storage blocked',
    () async {
      final store = MemoryStore()..gate = Completer<void>();
      final service = make(store: store);
      await service.initialize();
      final writes = [
        service.increment(athkar, 'morning:1'),
        service.increment(athkar, 'morning:1'),
        service.increment(athkar, 'morning:1'),
      ];
      expect(service.todayCount(athkar, 'morning:1'), 3);
      store.gate!.complete();
      await Future.wait(writes);
      expect(service.isComplete(athkar, 'morning:1'), isTrue);
      service.dispose();
    },
  );
  test(
    'failed optimistic write rolls back without undoing later pending edits',
    () async {
      final store = MemoryStore()
        ..gate = Completer<void>()
        ..fail = true;
      final service = make(store: store);
      await service.initialize();
      final first = service.setCount(quran, '1:1', 1);
      final failed = expectLater(first, throwsStateError);
      final second = service.setCount(quran, '1:2', 1);
      final failed2 = expectLater(second, throwsStateError);
      expect(service.stats.todayQuranVerses, 2);
      store.gate!.complete();
      await failed;
      await failed2;
      expect(service.stats.todayQuranVerses, 0);
      expect(store.values, isEmpty);
      service.dispose();
    },
  );
  test(
    'validation rejects bad day, verse, count and unknown athkar before writing',
    () async {
      final store = MemoryStore();
      final service = make(store: store);
      await service.initialize();
      for (final day in [
        '1999-12-31',
        '2101-01-01',
        '2026-02-30',
        '2026-1-01',
      ]) {
        await expectLater(
          service.setCount(quran, '1:1', 1, day: day),
          throwsArgumentError,
        );
      }
      await expectLater(service.setCount(quran, '1:8', 1), throwsArgumentError);
      await expectLater(service.setCount(quran, '1:1', 2), throwsRangeError);
      await expectLater(
        service.setCount(athkar, 'morning:1', 4),
        throwsRangeError,
      );
      await expectLater(
        service.setCount(athkar, 'missing', 1),
        throwsArgumentError,
      );
      expect(store.writes, 0);
      service.dispose();
    },
  );
  test(
    'midnight resets today without deleting history; streak ignores empty days',
    () async {
      var now = DateTime(2026, 9, 13, 23, 59);
      final service = make(now: () => now);
      await service.initialize();
      await service.setCount(quran, '1:1', 1, day: '2026-09-12');
      await service.setCount(quran, '1:1', 1);
      await service.setCount(athkar, 'morning:1', 2);
      expect(service.stats.currentStreak, 2);
      expect(service.stats.todayAthkarCompleted, 0);
      expect(service.stats.quranUniqueVerses, 1);
      now = DateTime(2026, 9, 14, 0, 1);
      service.refreshDay();
      expect(service.stats.todayQuranVerses, 0);
      expect(service.stats.currentStreak, 2);
      expect(service.lastDays().last.day, '2026-09-14');
      expect(service.lastDays().last.active, isFalse);
      now = DateTime(2026, 9, 15);
      service.refreshDay();
      expect(service.stats.currentStreak, 0);
      expect(service.stats.activeDays, 2);
      service.dispose();
    },
  );
  test(
    'checked verse totals and surah completion reverse when unchecked; freeform athkar target1',
    () async {
      final service = make();
      await service.initialize();
      expect(service.stats.currentStreak, 0);
      expect(service.lastDays().length, 7);
      await service.setMany(quran, {
        for (final key in QuranReadingKeys.keysForSurah(1)) key: 1,
      });
      expect(service.stats.todayQuranSurahs, 1);
      await service.setCount(quran, '1:7', 0);
      expect(service.stats.todayQuranSurahs, 0);
      expect(service.stats.quranUniqueVerses, 6);
      await service.setCount(athkar, 'morning:2', 1);
      expect(service.stats.todayAthkarCompleted, 1);
      service.dispose();
    },
  );
}
