// ignore_for_file: strict_top_level_inference

import 'package:get/get_connect/http/src/response/response.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:salatime/data/api/api_client.dart';
import 'package:salatime/data/reference_content.dart';

class DuaRepo {
  ApiClient apiClient;
  final SharedPreferences sharedPreferences;
  DuaRepo({required this.sharedPreferences, required this.apiClient});

  Future<Response> getDuaListRepo() async {
    return ReferenceContent.duas();
  }

  Future<Response> getDuaDetailsRepo(duaId) async {
    return ReferenceContent.dua(duaId);
  }
}
