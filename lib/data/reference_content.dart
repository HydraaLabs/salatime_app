import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:get/get_connect/http/src/response/response.dart';

/// Texts and general settings shipped with the app. Responses keep the shape
/// of the former SalaTime API, so the models and screens read them unchanged.
class ReferenceContent {
  const ReferenceContent._();

  static const assetPath = 'assets/content/reference.json';
  static Future<Map<String, dynamic>>? _loading;

  static Future<Map<String, dynamic>> _load() =>
      _loading ??= _read(assetPath).catchError((Object error) {
        _loading = null;
        throw error;
      });

  static Future<Map<String, dynamic>> _read(String path) async =>
      jsonDecode(await rootBundle.loadString(path)) as Map<String, dynamic>;

  static Response _response(Object? data) => Response(
    statusCode: data == null ? 404 : 200,
    body: {'status': data != null, 'data': data},
  );

  static Future<Response> settings() async =>
      _response((await _load())['settings']);

  static Future<Response> duas() async => _response((await _load())['duas']);

  static Future<Response> dua(Object id) => _item('duas', id);

  static Future<Response> namesOfAllah() async =>
      _response((await _load())['names']);

  static Future<Response> nameOfAllah(Object id) => _item('names', id);

  static Future<Response> surahs() async =>
      _response((await _read('assets/quran/surah_list.json'))['data']);

  static Future<Response> juzs() async =>
      _response((await _read('assets/quran/juzz_list.json'))['data']);

  static Future<Response> _item(String section, Object id) async {
    final items = (await _load())[section] as List;
    return _response(
      items
          .cast<Map<String, dynamic>>()
          .where((e) => '${e['id']}' == '$id')
          .firstOrNull,
    );
  }
}
