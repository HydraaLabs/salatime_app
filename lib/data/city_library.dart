import 'dart:convert';
import 'dart:io' show gzip;
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:salatime/data/model/response/city_suggestion_model.dart';

/// The cities of the world above 5,000 inhabitants, shipped with the app so a
/// search answers at once and offline. Built by tool/build_city_assets.py from
/// GeoNames (CC BY 4.0).
class CityLibrary {
  const CityLibrary._();

  static const asset = 'assets/cities/cities.bin';
  static Future<_Cities>? _cities;

  static Future<List<CitySuggestionModel>> search(
    String query, {
    required String language,
    int limit = 8,
    AssetBundle? bundle,
  }) async {
    final wanted = fold(query).trim().replaceAll(RegExp(' +'), ' ');
    if (wanted.length < 2) return const [];
    final Future<_Cities> pending = _cities ??= _read(bundle ?? rootBundle);
    try {
      return (await pending).search(wanted, language, limit);
    } catch (_) {
      if (identical(_cities, pending)) _cities = null;
      rethrow;
    }
  }

  /// The search text takes several megabytes: drop it with the search screen.
  static void release() => _cities = null;

  static Future<_Cities> _read(AssetBundle bundle) async {
    final data = await bundle.load(asset);
    return compute(
      _Cities.parse,
      data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
    );
  }

  static const _accents = {
    'a': 'àáâãäåāăąảạấầẩẫậắằẳẵặ',
    'c': 'çćĉċč',
    'd': 'ďđḑḍ',
    'e': 'èéêëēĕėęěẻẽẹếềểễệ',
    'g': 'ĝğġģ',
    'h': 'ĥħḥ',
    'i': 'ìíîïĩīĭįıỉịi̇',
    'j': 'ĵ',
    'k': 'ķ',
    'l': 'ĺļľŀł',
    'n': 'ñńņňŉ',
    'o': 'òóôõöøōŏőơỏọốồổỗộớờởỡợ',
    'r': 'ŕŗř',
    's': 'śŝşšșṣ',
    't': 'ţťŧțṭ',
    'u': 'ùúûüũūŭůűųưủụứừửữự',
    'w': 'ŵ',
    'y': 'ýÿŷỳỷỹỵ',
    'z': 'źżžẓ',
    ' ': "-'’‘`.,_/\u200c",
    'ا': 'أإآٱ',
    'ه': 'ةۀہھ',
    'ي': 'ىیئې',
    'ك': 'ک',
    'و': 'ؤ',
  };
  static final Map<int, int> _folds = {
    for (final entry in _accents.entries)
      for (final unit in entry.value.codeUnits)
        // The combining dot of "i̇" stays as it is.
        if (unit != 0x307) unit: entry.key.codeUnitAt(0),
  };

  /// Letters without accents or variants. The length never changes, so a
  /// position found in the folded text is valid in the original.
  static String fold(String text) {
    final units = Uint16List.fromList(text.codeUnits);
    for (var i = 0; i < units.length; i++) {
      var unit = units[i];
      if (unit >= 0x41 && unit <= 0x5a) {
        unit += 0x20;
      } else if (unit >= 0x80) {
        final lower = String.fromCharCode(unit).toLowerCase();
        if (lower.length == 1) unit = lower.codeUnitAt(0);
      }
      units[i] = _folds[unit] ?? unit;
    }
    return String.fromCharCodes(units);
  }
}

/// One city per line, the most populated first:
/// `name|other name|…`, country code, latitude, longitude, separated by tabs.
class _Cities {
  const _Cities(this.languages, this.countries, this.text, this.folded);

  factory _Cities.parse(Uint8List bytes) {
    final content = utf8.decode(gzip.decode(bytes));
    final end = content.indexOf('\n');
    final header = jsonDecode(content.substring(0, end)) as Map;
    final text = '${content.substring(end)}\n';
    return _Cities(
      (header['languages'] as List).cast<String>(),
      {
        for (final entry in (header['countries'] as Map).entries)
          entry.key as String: (entry.value as List).cast<String>(),
      },
      text,
      CityLibrary.fold(text),
    );
  }

  final List<String> languages;
  final Map<String, List<String>> countries;
  final String text;
  final String folded;

  static const _newLine = 0x0a, _tab = 0x09, _bar = 0x7c, _space = 0x20;

  List<CitySuggestionModel> search(String wanted, String language, int limit) {
    // A whole name, then the start of a name, then the start of a word.
    final found = [<int>[], <int>[], <int>[]];
    var line = -1, best = 3, position = 0;
    void keep() {
      if (best < 3 && found[best].length < limit) found[best].add(position);
    }

    for (
      var at = folded.indexOf(wanted);
      at >= 0;
      at = folded.indexOf(wanted, at + 1)
    ) {
      final before = folded.codeUnitAt(at - 1);
      final after = folded.codeUnitAt(at + wanted.length);
      final rank = switch (before) {
        _newLine || _bar => after == _bar || after == _tab ? 0 : 1,
        _space => 2,
        _ => 3,
      };
      if (rank == 3) continue;
      final start = folded.lastIndexOf('\n', at);
      if (start != line) {
        keep();
        line = start;
        best = 3;
      }
      if (rank < best) {
        best = rank;
        position = at;
      }
    }
    keep();
    return [
      for (final at in found.expand((list) => list).take(limit))
        _city(at, language),
    ];
  }

  CitySuggestionModel _city(int at, String language) {
    final start = text.lastIndexOf('\n', at) + 1;
    final fields = text.substring(start, text.indexOf('\n', at)).split('\t');
    // Show the name the user is typing: "Le Caire" rather than "Cairo".
    var offset = 0;
    final name = fields[0].split('|').firstWhere((name) {
      offset += name.length + 1;
      return start + offset > at;
    });
    final names = countries[fields[1]];
    final index = languages.indexOf(language);
    return CitySuggestionModel(
      name: name,
      country: names?[index < 0 ? 0 : index] ?? fields[1],
      countryCode: fields[1],
      lat: double.parse(fields[2]),
      lng: double.parse(fields[3]),
    );
  }
}
