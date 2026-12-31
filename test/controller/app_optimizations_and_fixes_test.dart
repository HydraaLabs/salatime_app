import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:http/http.dart' as http;
import 'package:salatime/controller/dhikr_controller.dart';
import 'package:salatime/controller/dua_controller.dart';
import 'package:salatime/controller/home_layout_controller.dart';
import 'package:salatime/controller/internet_check_controller.dart';
import 'package:salatime/controller/nearby_mosque_controller.dart';
import 'package:salatime/controller/package_prayer_time_controller.dart';
import 'package:salatime/controller/zakat_calculator_controller.dart';
import 'package:salatime/data/api/api_client.dart';
import 'package:salatime/data/model/response/todays_prayer_time_model.dart';
import 'package:salatime/view/base/bottom_navbar.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _OfflineInternet extends InternetController {
  @override
  // ignore: must_call_super
  void onInit() {}

  @override
  Future<void> checkConnection() async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    Get.testMode = true;
    SharedPreferences.setMockInitialValues({});
  });

  tearDown(Get.reset);

  test(
    'ApiClient handleResponse safely parses message and empty errors',
    () async {
      final prefs = await SharedPreferences.getInstance();
      final client = ApiClient(
        appBaseUrl: 'https://salatime.net',
        sharedPreferences: prefs,
      );

      final laravelError = client.handleResponse(
        http.Response(
          jsonEncode({'status': false, 'message': 'Invalid timezone'}),
          422,
        ),
      );
      expect(laravelError.statusCode, 422);
      expect(laravelError.statusText, 'Invalid timezone');

      final emptyErrors = client.handleResponse(
        http.Response(jsonEncode({'errors': []}), 400),
      );
      expect(emptyErrors.statusCode, 400);
    },
  );

  test(
    'PrayerTimeController prayerNameAndTimes handles unpadded, polar, and post-midnight times safely',
    () async {
      final prefs = await SharedPreferences.getInstance();
      final controller = PrayerTimeController(
        apiClient: ApiClient(
          appBaseUrl: 'https://salatime.net',
          sharedPreferences: prefs,
        ),
      );
      addTearDown(controller.onClose);

      // Null model must not throw.
      controller.prayerNameAndTimes();

      // Unpadded single-digit hours and post-midnight Isha must not crash.
      controller.prayerTimeModel = PrayerTimeModel(
        status: true,
        data: Data(
          date: '2026-06-21',
          fajrStart: '4:15',
          sunrise: '5:45',
          zuhrStart: '13:30',
          asrStart: '17:45',
          maghribStart: '21:55',
          ishaStart: '00:25',
        ),
      );
      expect(() => controller.prayerNameAndTimes(), returnsNormally);
      expect(controller.currentWaktTime.value, isNot('--'));

      // Polar / missing dashes must not throw FormatException.
      controller.prayerTimeModel = PrayerTimeModel(
        status: true,
        data: Data(
          date: '2026-06-21',
          fajrStart: '—',
          sunrise: '—',
          zuhrStart: '13:10',
          asrStart: '17:20',
          maghribStart: '—',
          ishaStart: '—',
        ),
      );
      expect(() => controller.prayerNameAndTimes(), returnsNormally);
    },
  );

  test(
    'ZakatCalculatorController obligates zakat at exact Nisab and rounds cleanly',
    () {
      final calculator = ZakatCalculatorController();
      addTearDown(calculator.onClose);

      calculator.totalNisab.text = '1000';
      calculator.own_cash.text = '1000';
      expect(calculator.getTotalOwn(), isTrue);
      expect(calculator.getTotalOwe(), isTrue);
      calculator.getEqual();
      expect(calculator.getZakat(), isTrue);
      expect(calculator.total_zakat, 25.0);
      expect(calculator.totalZakat.text, '25.0');

      calculator.own_cash.text = '1000.1';
      calculator.getTotalOwn();
      calculator.getEqual();
      expect(calculator.getZakat(), isTrue);
      expect(calculator.total_zakat, 25.0);
    },
  );

  test(
    'LocalDhikrStorage and LocalDuaStorage recover from corrupt JSON',
    () async {
      SharedPreferences.setMockInitialValues({
        LocalDhikrStorage.dhikrListKey: '{corrupt-json',
        LocalDuaStorage.duaListKey: 'not-a-list',
      });

      expect(await LocalDhikrStorage.loadDhikrList(), isEmpty);
      expect(await LocalDuaStorage.loadDuaList(), isEmpty);
    },
  );

  test(
    'NearbyMosqueController loadKmDropdownValue ignores malformed values',
    () {
      final controller = NearbyMosqueController();
      controller.loadKmDropdownValue('5 KM');
      expect(controller.kmToRadious, 5);
      controller.loadKmDropdownValue('invalid');
      expect(controller.kmToRadious, 5);
    },
  );

  testWidgets('More tab remains accessible when offline', (tester) async {
    final prefs = await SharedPreferences.getInstance();
    Get.put(HomeLayoutController(sharedPreferences: prefs));
    final internet = _OfflineInternet();
    internet.hasInternet.value = false;
    Get.put<InternetController>(internet);

    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      GetMaterialApp(
        home: BottomNavbarScreen(
          pageBuilder: (context, index, active, returnHome) =>
              Text('tab-$index'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('bottom-nav-item-4')));
    await tester.pumpAndSettle();
    expect(find.text('tab-4'), findsOneWidget);
    expect(find.byType(Dialog), findsNothing);
  });
}
