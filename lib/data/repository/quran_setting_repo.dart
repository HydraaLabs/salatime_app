import 'package:get/get_connect/http/src/response/response.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:salatime/data/reference_content.dart';

class QuranSettingsRepo {
  final SharedPreferences sharedPreferences;
  QuranSettingsRepo({required this.sharedPreferences});

  Future<Response> getMosqueSettingsRepo() async {
    return ReferenceContent.settings();
  }
}
