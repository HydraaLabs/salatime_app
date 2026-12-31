import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:salatime/service/cloud/phone_cloud_backup.dart';
import 'package:salatime/service/cloud/preference_device.dart';
import 'package:salatime/service/cloud/preference_schema.dart';
import 'package:salatime/service/reading/reading_progress_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A failure to show, as a translation key.
class AccountRecoveryException implements Exception {
  const AccountRecoveryException(this.messageKey);
  final String messageKey;

  // Never put server answers, passwords or tokens in logs.
  @override
  String toString() => 'AccountRecoveryException($messageKey)';
}

/// The session that versions up to 1.0.40 kept in the phone's secure storage.
class FormerSessionStore {
  const FormerSessionStore();
  static const _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(
      storageNamespace: 'salatime_auth',
      resetOnError: false,
    ),
    iOptions: IOSOptions(
      accessibility: KeychainAccessibility.unlocked_this_device,
    ),
  );
  static final _key =
      'session_v1_${sha256.convert(utf8.encode(AccountRecovery.server))}';

  Future<String?> read() => _storage.read(key: _key);
  Future<void> delete() => _storage.delete(key: _key);
}

/// Brings the data of a former SalaTime account back to this phone. This is the
/// only code that still calls salatime.net, once per person: it can be removed
/// with the server.
class AccountRecovery {
  AccountRecovery({
    http.Client? client,
    this.sessions = const FormerSessionStore(),
    ReadingProgressService? readings,
    this.reloadControllers = true,
    this.busyPause = const Duration(seconds: 20),
  }) : _client = client ?? http.Client(),
       _readings = readings ?? ReadingProgressService.instance;

  static final instance = AccountRecovery();
  static const server = 'https://salatime.net';
  static const checkedKey = 'former_session_checked_v1';
  static const _timeout = Duration(seconds: 20);

  final http.Client _client;
  final FormerSessionStore sessions;
  final ReadingProgressService _readings;
  final bool reloadControllers;

  /// The server answers 30 requests a minute; a long history needs more.
  final Duration busyPause;

  /// The code works once: a retry after a network failure uses this password.
  ({String email, String password})? _renewed;

  /// Phones still signed in recover the readings without being asked. Their
  /// settings were already synchronized and stay as they are.
  Future<void> recoverSignedInPhone() async {
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getBool(checkedKey) ?? false) return;
    final token = _token(await sessions.read());
    if (token != null) {
      try {
        await _recoverReadings(token);
      } on AccountRecoveryException catch (error) {
        // Offline or server failure: try again at the next launch.
        if (error.messageKey != 'recovery_invalid_credentials') rethrow;
      }
      await _signOut(token);
    }
    await sessions.delete();
    await prefs.setBool(checkedKey, true);
  }

  static String? _token(String? session) {
    try {
      final token = (jsonDecode(session!) as Map)['token'];
      return token is String && RegExp(r'^[!-~]{1,8192}$').hasMatch(token)
          ? token
          : null;
    } catch (_) {
      return null;
    }
  }

  static bool validEmail(String value) =>
      value.trim().length <= 254 &&
      RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(value.trim());

  /// The six digits of [value], typed with any keyboard; null when incomplete.
  static String? code(String value) {
    final digits = String.fromCharCodes(
      value.trim().runes.map((rune) {
        for (final zero in [0x0660, 0x06F0, 0x09E6]) {
          if (rune >= zero && rune <= zero + 9) return 0x30 + rune - zero;
        }
        return rune;
      }),
    );
    return RegExp(r'^\d{6}$').hasMatch(digits) ? digits : null;
  }

  Future<void> sendCode(String email) async {
    await _request(
      'POST',
      'auth/forgot-password',
      body: {'email': email.trim()},
    );
    _renewed = null;
  }

  Future<void> recoverWithPassword(String email, String password) async {
    final session = await _request(
      'POST',
      'auth/login',
      body: {
        'email': email.trim(),
        'password': password,
        'device_name': 'SalaTime recovery',
      },
      rejected: 'recovery_invalid_credentials',
    );
    final token = session['token'];
    if (token is! String || token.isEmpty) {
      throw const AccountRecoveryException('recovery_unavailable');
    }
    await _recoverReadings(token);
    await _recoverSettings(token);
    await _signOut(token);
  }

  /// The server only accepts a code together with a new password. Accounts are
  /// no longer used, so a random one does.
  Future<void> recoverWithCode(String email, String code) async {
    final address = email.trim().toLowerCase();
    if (_renewed?.email == address) {
      return recoverWithPassword(email, _renewed!.password);
    }
    final password = newPassword();
    await _request(
      'POST',
      'auth/reset-password',
      body: {
        'email': email.trim(),
        'token': code,
        'password': password,
        'password_confirmation': password,
      },
      rejected: 'recovery_code_expired',
    );
    _renewed = (email: address, password: password);
    await recoverWithPassword(email, password);
  }

  @visibleForTesting
  static String newPassword() {
    final random = Random.secure();
    final bytes = [for (var i = 0; i < 24; i++) random.nextInt(256)];
    // The server requires a letter and a digit.
    return '${base64Url.encode(bytes)}a1';
  }

  Future<void> _recoverReadings(String token) async {
    final rows = <Map<String, dynamic>>[];
    var cursor = 0;
    for (var more = true; more;) {
      final page = await _readingPage(token, cursor);
      final entries = page['entries'], next = page['cursor'];
      more = page['hasMore'] == true;
      if (entries is! List || next is! int || more && next <= cursor) {
        throw const AccountRecoveryException('recovery_unavailable');
      }
      cursor = next;
      for (final entry in entries.whereType<Map<String, dynamic>>()) {
        // The server counts its revisions, the phone dates them: at 0, any
        // later edit made on this phone wins.
        rows.add({...entry, 'revision': 0});
      }
    }
    await _readings.initialize();
    await _readings.merge(_readings.parseRows(rows));
  }

  Future<Map<String, dynamic>> _readingPage(String token, int after) async {
    for (var attempt = 1; ; attempt++) {
      try {
        return await _request(
          'GET',
          'reading-progress?after=$after&limit=500',
          token: token,
        );
      } on AccountRecoveryException catch (error) {
        if (error.messageKey != 'recovery_too_many' || attempt == 5) rethrow;
        await Future<void>.delayed(busyPause);
      }
    }
  }

  Future<void> _recoverSettings(String token) async {
    final document = await _request('GET', 'preferences', token: token);
    final raw = document['preferences'];
    // An account that never saved a setting answers an empty list or object.
    if (raw is! Map || raw.isEmpty) return;
    final settings = PreferenceSchema.clean(raw);
    final prefs = await SharedPreferences.getInstance();
    await AppPreferenceDevice(
      prefs,
      reloadControllers: reloadControllers,
    ).apply(settings);
    PhoneCloudBackup.instance.noteLocalChange();
  }

  Future<void> _signOut(String token) async {
    try {
      await _request('POST', 'auth/logout', token: token);
    } on AccountRecoveryException {
      // The session expires on its own.
    }
  }

  Future<Map<String, dynamic>> _request(
    String method,
    String path, {
    String? token,
    Map<String, String>? body,
    String rejected = 'recovery_unavailable',
  }) async {
    final http.Response response;
    try {
      final request = http.Request(
        method,
        Uri.parse('$server/api/mobile/$path'),
      );
      request.followRedirects = false;
      request.headers.addAll({
        'Accept': 'application/json',
        'Content-Type': 'application/json',
        if (token != null) 'Authorization': 'Bearer $token',
      });
      if (body != null) request.body = jsonEncode(body);
      response = await http.Response.fromStream(
        await _client.send(request).timeout(_timeout),
      ).timeout(_timeout);
    } catch (_) {
      throw const AccountRecoveryException('recovery_network');
    }
    switch (response.statusCode) {
      case >= 200 && < 300:
        break;
      case 401:
        throw const AccountRecoveryException('recovery_invalid_credentials');
      case 422:
        throw AccountRecoveryException(rejected);
      case 429:
        throw const AccountRecoveryException('recovery_too_many');
      default:
        throw const AccountRecoveryException('recovery_unavailable');
    }
    try {
      return (jsonDecode(utf8.decode(response.bodyBytes)) as Map)['data']
          as Map<String, dynamic>;
    } catch (_) {
      throw const AccountRecoveryException('recovery_unavailable');
    }
  }
}
