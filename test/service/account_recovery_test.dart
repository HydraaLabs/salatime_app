import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:salatime/controller/home_layout_controller.dart';
import 'package:salatime/helper/athkar_catalog.dart';
import 'package:salatime/service/account_recovery.dart';
import 'package:salatime/service/reading/reading_progress_service.dart';
import 'package:salatime/view/screens/account/account_recovery_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Sessions implements FormerSessionStore {
  _Sessions(this.value);
  String? value;
  @override
  Future<String?> read() async => value;
  @override
  Future<void> delete() async => value = null;
}

/// The account API, as deployed on salatime.net.
class _Server {
  final requests = <String>[];
  String password = 'old password 1';
  bool offline = false;
  int busy = 0;
  bool loginOffline = false;
  Object preferences = {'schemaVersion': 1, 'themeMode': 'dark'};

  http.Response json(Object data, [int status = 200]) =>
      http.Response(jsonEncode({'data': data}), status);

  Future<http.Response> handle(http.Request request) async {
    expect(request.url.origin, AccountRecovery.server);
    final path = request.url.path.replaceFirst('/api/mobile/', '');
    if (offline || loginOffline && path == 'auth/login') {
      throw http.ClientException('offline');
    }
    requests.add('${request.method} $path');
    final body = request.body.isEmpty ? {} : jsonDecode(request.body) as Map;
    switch (path) {
      case 'auth/login':
        return body['password'] == password
            ? json({'token': 'token', 'user': {}})
            : json({}, 422);
      case 'auth/forgot-password':
        return json({'message': 'sent'});
      case 'auth/reset-password':
        if (body['token'] != '123456') return json({}, 422);
        expect(body['password'], body['password_confirmation']);
        password = body['password'] as String;
        return json({'password_reset': true});
    }
    if (request.headers['Authorization'] != 'Bearer token') {
      return json({}, 401);
    }
    if (path == 'auth/logout') return json({'logged_out': true});
    if (path == 'preferences') {
      return json({'version': 1, 'preferences': preferences});
    }
    if (busy-- > 0) return json({}, 429);
    final after = int.parse(request.url.queryParameters['after']!);
    return json({
      'entries': [
        {
          'kind': 'quran',
          'itemKey': '1:${after + 1}',
          'day': '2026-09-13',
          'count': 1,
          'revision': after + 1,
        },
        {'kind': 'unknown', 'itemKey': 'x', 'day': '2026-09-13', 'count': 1},
      ],
      'cursor': after + 1,
      'hasMore': after < 2,
    });
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const quran = ReadingProgressKind.quran;
  late _Server server;
  late _Sessions sessions;
  late ReadingProgressService readings;
  late SharedPreferences prefs;
  late AccountRecovery recovery;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    server = _Server();
    sessions = _Sessions(null);
    readings = ReadingProgressService(
      catalog: AthkarCatalog(categories: []),
      now: () => DateTime(2026, 9, 13, 14),
      observeLifecycle: false,
    );
    recovery = AccountRecovery(
      client: MockClient(server.handle),
      sessions: sessions,
      readings: readings,
      reloadControllers: false,
      busyPause: Duration.zero,
    );
  });
  tearDown(() => readings.dispose());

  test('a phone still signed in recovers its readings once', () async {
    sessions.value = jsonEncode({'token': 'token', 'user': {}});
    await readings.initialize();
    await readings.setCount(quran, '1:2', 1);
    await readings.setCount(quran, '1:2', 0);
    await recovery.recoverSignedInPhone();
    expect(readings.todayCount(quran, '1:1'), 1);
    expect(readings.todayCount(quran, '1:2'), 0, reason: 'edited here later');
    expect(readings.todayCount(quran, '1:3'), 1);
    expect(server.requests.last, 'POST auth/logout');
    expect(sessions.value, isNull);
    final count = server.requests.length;
    await recovery.recoverSignedInPhone();
    expect(server.requests.length, count);
  });

  test('offline, the session waits for the next launch', () async {
    sessions.value = jsonEncode({'token': 'token'});
    server.offline = true;
    await expectLater(
      recovery.recoverSignedInPhone(),
      throwsA(isA<AccountRecoveryException>()),
    );
    expect(sessions.value, isNotNull);
    server.offline = false;
    await recovery.recoverSignedInPhone();
    expect(readings.todayCount(quran, '1:1'), 1);
  });

  test('an expired session is forgotten; no session calls nobody', () async {
    sessions.value = jsonEncode({'token': 'expired'});
    await recovery.recoverSignedInPhone();
    expect(sessions.value, isNull);
    await prefs.remove(AccountRecovery.checkedKey);
    server.requests.clear();
    await recovery.recoverSignedInPhone();
    expect(server.requests, isEmpty);
  });

  test('the password brings back readings and settings', () async {
    server.busy = 2;
    await recovery.recoverWithPassword(' me@example.test ', server.password);
    expect(readings.stats.todayQuranVerses, 3);
    expect(prefs.getString('theme_mode'), 'dark');
    expect(server.requests.last, 'POST auth/logout');
  });

  test('an account without saved settings keeps those of the phone', () async {
    await prefs.setString('theme_mode', 'light');
    server.preferences = [];
    await recovery.recoverWithPassword('me@example.test', server.password);
    expect(prefs.getString('theme_mode'), 'light');
  });

  test('a code still works after the network fails half-way', () async {
    server.loginOffline = true;
    await expectLater(
      recovery.recoverWithCode('me@example.test', '123456'),
      throwsA(isA<AccountRecoveryException>()),
    );
    server.loginOffline = false;
    await recovery.recoverWithCode('me@example.test', '123456');
    expect(readings.stats.todayQuranVerses, 3);
    expect(
      server.requests.where((r) => r == 'POST auth/reset-password').length,
      1,
    );
  });

  test('codes typed with other digits; new passwords fit the rules', () {
    expect(AccountRecovery.code(' ١٢٣٤٥٦ '), '123456');
    expect(AccountRecovery.code('۱۲۳۴۵۶'), '123456');
    expect(AccountRecovery.code('12345'), isNull);
    final password = AccountRecovery.newPassword();
    expect(password.length, inInclusiveRange(12, 72));
    expect(password, isNot(AccountRecovery.newPassword()));
  });

  for (final locale in ['fr', 'ar']) {
    testWidgets('the form fits a small phone in $locale', (tester) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      Get.put(HomeLayoutController(sharedPreferences: prefs));
      addTearDown(Get.reset);
      await tester.runAsync(readings.initialize);
      await tester.pumpWidget(
        GetMaterialApp(
          locale: Locale(locale),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: const TextScaler.linear(2)),
            child: child!,
          ),
          home: AccountRecoveryScreen(recovery: recovery),
        ),
      );
      Future<void> tap(String key) async {
        final button = find.byKey(ValueKey(key));
        await tester.scrollUntilVisible(
          button,
          100,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.ensureVisible(button);
        await tester.pump();
        await tester.tap(button);
        for (var i = 0; i < 10; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 5)),
          );
          await tester.pump();
        }
      }

      await tap('recovery_action');
      expect(find.text('recovery_invalid_email'), findsOneWidget);
      await tester.drag(find.byType(ListView), const Offset(0, 1000));
      await tester.pump();
      await tester.enterText(
        find.byKey(const ValueKey('recovery_email')),
        'me@example.test',
      );
      await tap('recovery_get_code');
      expect(find.text('recovery_code_sent'), findsOneWidget);
      await tester.enterText(
        find.byKey(const ValueKey('recovery_code')),
        '123456',
      );
      await tap('recovery_action');
      expect(find.text('recovery_done'), findsOneWidget);
      expect(readings.stats.todayQuranVerses, 3);
      expect(tester.takeException(), isNull);
    });
  }
}
