import 'dart:convert';
import 'dart:io' show gzip;
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:salatime/helper/catalog_search.dart';
import 'package:salatime/helper/daily_verse.dart';

enum HadithSpeaker { prophet, qudsi, other }

enum HadithGrade { sahih, hasan, other }

class Hadith {
  const Hadith({
    required this.index,
    required this.id,
    required this.slug,
    required this.speaker,
    required this.grade,
    required this.sourceName,
    required this.hadeethEncId,
    required this.sourceLabel,
    required this.sourceLink,
    required this.categoryIds,
    required this.title,
    required this.text,
    required this.gradeLabel,
    required this.attribution,
    required this.aiTranslated,
  });

  /// Position in the bundled files, which locates the details.
  final int index;
  final int id;
  final String slug;
  final HadithSpeaker speaker;
  final HadithGrade grade;
  final String sourceName;
  final int hadeethEncId;
  final String sourceLabel;
  final String sourceLink;
  final List<int> categoryIds;
  final String title;
  final String text;
  final String gradeLabel;
  final String attribution;

  /// Translated automatically, and not reviewed by a person.
  final bool aiTranslated;

  /// The published page of this hadith at its source, when it has one.
  Uri? sourceUri(String language) => hadeethEncId != 0
      ? Uri.https('hadeethenc.com', '/$language/browse/hadith/$hadeethEncId')
      : Uri.tryParse(sourceLink)?.hasScheme == true
      ? Uri.parse(sourceLink)
      : null;
}

class HadithDetails {
  const HadithDetails({
    required this.full,
    required this.explanation,
    required this.lessons,
    required this.vocabulary,
    this.references = '',
  });

  factory HadithDetails._fromJson(List<dynamic> json) => HadithDetails(
    full: json[0] as String,
    explanation: json[1] as String,
    lessons: (json[2] as List).cast<String>(),
    vocabulary: [
      for (final word in json[3] as List)
        (word: word[0] as String, meaning: word[1] as String),
    ],
    references: json.length > 4 ? json[4] as String : '',
  );

  final String full;
  final String explanation;
  final List<String> lessons;
  final List<({String word, String meaning})> vocabulary;

  /// Books quoted by the source; only filled in for Arabic.
  final String references;
}

class HadithCategory {
  HadithCategory(this.id, this.parentId, this.title);

  final int id;
  final int parentId;
  final String title;
  final List<HadithCategory> children = [];

  /// Hadiths of this category and of the ones below it.
  final Set<int> _hadiths = {};
  int get count => _hadiths.length;
}

/// The hadiths of HadithShare (hadithshare.com), shipped with the app: nothing
/// here uses the network. See tool/build_hadith_assets.py for the files.
class HadithLibrary {
  HadithLibrary._(
    this.language,
    this._bundle,
    this._chunkSize,
    this.hadiths,
    this._categories,
  );

  static const _path = 'assets/hadith';
  static const _languages = {
    'ar', 'en', 'fr', 'tr', 'ur', 'id', 'es', 'bn', 'fa', //
  };

  /// HadithShare has no Malay: Indonesian is the closest language it has.
  static String languageFor(String? code) => _languages.contains(code)
      ? code!
      : code == 'ms'
      ? 'id'
      : 'en';

  static bool isRtl(String language) =>
      const {'ar', 'ur', 'fa'}.contains(language);

  static HadithLibrary? _cached;
  static final Map<String, Future<HadithLibrary>> _loading = {};

  /// Already in memory, or null: lets a screen skip its loading state.
  static HadithLibrary? ready(String language) =>
      _cached?.language == language ? _cached : null;

  /// Only the last language used stays in memory.
  static Future<HadithLibrary> load(String language, {AssetBundle? bundle}) {
    final cached = ready(language);
    if (cached != null) return SynchronousFuture(cached);
    return _loading[language] ??= _read(language, bundle ?? rootBundle)
        .then((library) => _cached = library)
        .whenComplete(() {
          // A block: returning the removed future would make it await itself.
          _loading.remove(language);
        });
  }

  @visibleForTesting
  static void resetForTest() {
    _cached = null;
    _loading.clear();
  }

  static Future<HadithLibrary> _read(
    String language,
    AssetBundle bundle,
  ) async {
    final files = await Future.wait([
      _asset(bundle, 'core'),
      _asset(bundle, language),
    ]);
    final parsed = await compute(_parse, files);
    return HadithLibrary._(
      language,
      bundle,
      parsed.chunkSize,
      parsed.hadiths,
      parsed.categories,
    );
  }

  static Future<Uint8List> _asset(AssetBundle bundle, String name) async {
    final data = await bundle.load('$_path/$name.bin');
    return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
  }

  final String language;
  final AssetBundle _bundle;
  final int _chunkSize;
  final List<Hadith> hadiths;
  final Map<int, HadithCategory> _categories;
  final Map<String, Future<List<dynamic>>> _chunks = {};
  Future<List<String>>? _arabicSearch;

  late final List<HadithCategory> topCategories = _bySize(
    _categories.values.where((category) => category.parentId == 0),
  );

  HadithCategory? category(int id) => _categories[id];

  List<HadithCategory> childrenOf(HadithCategory category) =>
      _bySize(category.children);

  static List<HadithCategory> _bySize(Iterable<HadithCategory> categories) =>
      categories.where((category) => category.count > 0).toList()
        ..sort((a, b) => b.count.compareTo(a.count));

  /// From the broadest category down to [category] itself.
  List<HadithCategory> pathTo(HadithCategory category) {
    final path = [category];
    var parent = _categories[category.parentId];
    while (parent != null && !path.contains(parent)) {
      path.insert(0, parent);
      parent = _categories[parent.parentId];
    }
    return path;
  }

  List<Hadith> inCategory(HadithCategory category) => [
    for (final index in category._hadiths) hadiths[index],
  ];

  Hadith? byId(int id) {
    for (final hadith in hadiths) {
      if (hadith.id == id) return hadith;
    }
    return null;
  }

  Hadith random([Random? random]) =>
      hadiths[(random ?? Random()).nextInt(hadiths.length)];

  /// Other hadiths of the same narrowest category, starting after this one so
  /// that each hadith leads to different ones.
  List<Hadith> related(Hadith hadith, {int limit = 6}) {
    if (hadith.categoryIds.isEmpty) return const [];
    final category = _categories[hadith.categoryIds.first];
    if (category == null) return const [];
    final all = inCategory(category);
    final start = all.indexOf(hadith) + 1;
    return [
      ...all.skip(start),
      ...all.take(max(0, start - 1)),
    ].take(limit).toList();
  }

  Future<HadithDetails> details(Hadith hadith, {String? language}) async {
    final name = '${language ?? this.language}-${hadith.index ~/ _chunkSize}';
    final chunk = _chunks[name] ??= _asset(
      _bundle,
      name,
    ).then((bytes) => _decode(bytes) as List<dynamic>);
    try {
      return HadithDetails._fromJson(
        (await chunk)[hadith.index % _chunkSize] as List<dynamic>,
      );
    } catch (_) {
      _chunks.remove(name);
      rethrow;
    }
  }

  late final Future<List<String>> _search = compute(_searchTexts, [
    for (final hadith in hadiths)
      '${hadith.title}\n${hadith.text}\n${hadith.attribution}',
  ]);

  /// Hadiths holding every word of [query], in this language or in Arabic.
  Future<List<Hadith>> search(String query) async {
    final words = normalizeCatalogSearch(
      query,
    ).split(' ').where((word) => word.isNotEmpty).toList();
    if (words.isEmpty) return const [];
    var texts = await _search;
    if (language != 'ar' && query.contains(RegExp('[\u0600-\u06ff]'))) {
      final arabic = await (_arabicSearch ??= _read(
        'ar',
        _bundle,
      ).then((library) => library._search));
      texts = [
        for (var i = 0; i < texts.length; i++) '${texts[i]} ${arabic[i]}',
      ];
    }
    return [
      for (var i = 0; i < texts.length; i++)
        if (words.every(texts[i].contains)) hadiths[i],
    ];
  }

  /// The hadith of [day], the same everywhere in the app. Reads a small file of
  /// its own, so that the home screen does not load the whole library.
  static Future<DailyHadith> daily(
    DateTime day,
    String language, {
    AssetBundle? bundle,
  }) async {
    final list =
        _decode(await _asset(bundle ?? rootBundle, 'daily-$language'))
            as List<dynamic>;
    final row = list[DailyVerse.dayIndex(day) % list.length] as List<dynamic>;
    return DailyHadith(
      id: row[0] as int,
      text: row[1] as String,
      attribution: row[2] as String,
    );
  }
}

class DailyHadith {
  const DailyHadith({
    required this.id,
    required this.text,
    required this.attribution,
  });

  final int id;
  final String text;
  final String attribution;
}

dynamic _decode(Uint8List bytes) => jsonDecode(utf8.decode(gzip.decode(bytes)));

List<String> _searchTexts(List<String> texts) =>
    texts.map(normalizeCatalogSearch).toList();

({int chunkSize, List<Hadith> hadiths, Map<int, HadithCategory> categories})
_parse(List<Uint8List> files) {
  final core = _decode(files[0]) as Map<String, dynamic>;
  final texts = _decode(files[1]) as Map<String, dynamic>;
  final sources = (core['sources'] as List).cast<String>();
  final titles = (texts['categories'] as List).cast<String>();

  final categories = <int, HadithCategory>{};
  final tree = core['categories'] as List;
  for (var i = 0; i < tree.length; i++) {
    final id = tree[i][0] as int;
    categories[id] = HadithCategory(id, tree[i][1] as int, titles[i]);
  }
  for (final category in categories.values) {
    categories[category.parentId]?.children.add(category);
  }

  final hadiths = <Hadith>[];
  final rows = core['hadiths'] as List;
  final translated = texts['hadiths'] as List;
  for (var i = 0; i < rows.length; i++) {
    final row = rows[i] as List;
    final text = translated[i] as List;
    final hadith = Hadith(
      index: i,
      id: row[0] as int,
      slug: row[1] as String,
      speaker: HadithSpeaker.values[row[2] as int],
      grade: HadithGrade.values[row[3] as int],
      sourceName: sources[row[4] as int],
      hadeethEncId: row[5] as int,
      sourceLabel: row[6] as String,
      sourceLink: row[7] as String,
      categoryIds: (row[8] as List).cast<int>(),
      title: text[0] as String,
      text: text[1] as String,
      gradeLabel: text[2] as String,
      attribution: text[3] as String,
      aiTranslated: text[4] == 1,
    );
    hadiths.add(hadith);
    for (final id in hadith.categoryIds) {
      var category = categories[id];
      while (category != null && category._hadiths.add(i)) {
        category = categories[category.parentId];
      }
    }
  }
  return (
    chunkSize: core['chunk'] as int,
    hadiths: hadiths,
    categories: categories,
  );
}
