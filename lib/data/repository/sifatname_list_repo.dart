// ignore_for_file: strict_top_level_inference

import 'package:get/get_connect/http/src/response/response.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:salatime/data/api/api_client.dart';
import 'package:salatime/data/reference_content.dart';

class QuranRepo {
  ApiClient apiClient;
  final SharedPreferences sharedPreferences;
  QuranRepo({required this.sharedPreferences, required this.apiClient});

  Future<Response> getSifatNameRepo() => ReferenceContent.namesOfAllah();

  Future<Response> getSifatNameDetailsRepo(sifatNameId) =>
      ReferenceContent.nameOfAllah(sifatNameId);

  Future<Response> getSuraListRepo() => ReferenceContent.surahs();

  Future<Response> getJuzListRepo() => ReferenceContent.juzs();
}
