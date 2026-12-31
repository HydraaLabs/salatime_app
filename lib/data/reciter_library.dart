import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:salatime/data/model/response/mp3quran_model.dart';

/// The MP3Quran reciters that ship with the app, shown before the online list
/// arrives. Built by tool/build_reciter_assets.py.
abstract final class ReciterLibrary {
  static const asset = 'assets/quran/reciters.json';

  /// The reciters named in an MP3Quran [language] (`eng`, `ar`, `fr`…).
  static Future<List<Mp3QuranReciter>?> load(String language) async {
    final data = jsonDecode(await rootBundle.loadString(asset)) as Map;
    final names = data['languages'][language] as Map?;
    if (names == null) return null;
    final recitations = data['recitations'] as Map;
    final labels = names['labels'] as List;
    return [
      for (final row in (names['reciters'] as List).cast<List>())
        Mp3QuranReciter(
          id: row[0] as int,
          name: row[1] as String,
          moshaf: [
            for (var i = 2; i < row.length; i += 2)
              _recitation(
                row[i] as int,
                labels[row[i + 1] as int] as String,
                recitations['${row[i]}'] as List,
              ),
          ],
        ),
    ];
  }

  static Moshaf _recitation(int id, String name, List values) {
    final surahs = values[1] as String;
    final list = surahs.isEmpty
        ? [for (var number = 1; number <= 114; number++) number]
        : [for (final number in surahs.split(',')) int.parse(number)];
    return Moshaf(
      id: id,
      name: name,
      server: values[0] as String,
      surahTotal: list.length,
    )..surahList = list;
  }
}
