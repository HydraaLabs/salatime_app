// dhikr_controller.dart
import 'dart:convert';
import 'package:get/get.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:salatime/data/model/response/local_dhikr_model.dart';

class DhikrController extends GetxController implements GetxService {
  var count = 0.obs;
  var dhikrList = <LocalDhikrModel>[].obs;
  String? localDhikrId;

  Future<void> localLoadCount(String dhikrId) async {
    int loadedCount = await LocalDhikrStorage.getDhikrCount(dhikrId);
    count.value = loadedCount;
  }

  Future<void> localIncrementCount(String dhikrId) async {
    await LocalDhikrStorage.incrementDhikrCount(dhikrId);
    await localLoadCount(dhikrId);
  }

  Future<void> localDeleteCount(String dhikrId) async {
    await LocalDhikrStorage.deleteDhikrCount(dhikrId);
    count.value = 0;
  }

  void localDeleteDhikr(String dhikrId) {
    dhikrList.removeWhere((dhikr) => dhikr.id == dhikrId);
    LocalDhikrStorage.saveDhikrList(dhikrList);
  }

  void localAddDhikr(
    String englishName,
    String arabicName,
    String englishDescription,
    String arabicDescription,
  ) {
    final dhikrId = DateTime.now().millisecondsSinceEpoch.toString();
    dhikrList.add(
      LocalDhikrModel(
        id: dhikrId,
        englishName: englishName,
        arabicName: arabicName,
        englishDescription: englishDescription,
        arabicDescription: arabicDescription,
      ),
    );

    LocalDhikrStorage.saveDhikrList(dhikrList);
  }

  void localLoadDhikrList() {
    LocalDhikrStorage.loadDhikrList().then((savedList) {
      dhikrList.assignAll(savedList);
    });
  }
}

class LocalDhikrStorage {
  static const dhikrListKey = 'dhikr_list';

  static Future<int> getDhikrCount(String dhikrId) async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getInt(dhikrId) ?? 0;
  }

  static Future<void> incrementDhikrCount(String dhikrId) async {
    final prefs = await SharedPreferences.getInstance();
    int count = prefs.getInt(dhikrId) ?? 0;
    count++;
    await prefs.setInt(dhikrId, count);
  }

  static Future<void> deleteDhikrCount(String dhikrId) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(dhikrId);
  }

  static Future<void> saveDhikrList(List<LocalDhikrModel> dhikrList) async {
    final prefs = await SharedPreferences.getInstance();
    final jsonString = jsonEncode(
      dhikrList.map((dhikr) => dhikr.toJson()).toList(),
    );
    await prefs.setString(dhikrListKey, jsonString);
  }

  static Future<List<LocalDhikrModel>> loadDhikrList() async {
    final prefs = await SharedPreferences.getInstance();
    final jsonString = prefs.getString(dhikrListKey);
    if (jsonString == null) return [];
    try {
      final decoded = jsonDecode(jsonString);
      if (decoded is! List) return [];
      return decoded
          .whereType<Map<String, dynamic>>()
          .map(LocalDhikrModel.fromJson)
          .toList();
    } catch (_) {
      return [];
    }
  }
}
