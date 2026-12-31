// ignore_for_file: strict_top_level_inference

import 'package:get/get_connect/http/src/response/response.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:salatime/data/reference_content.dart';

class DuaRepo {
  final SharedPreferences sharedPreferences;
  DuaRepo({required this.sharedPreferences});

  Future<Response> getDuaListRepo() async {
    return ReferenceContent.duas();
  }

  Future<Response> getDuaDetailsRepo(duaId) async {
    return ReferenceContent.dua(duaId);
  }
}
