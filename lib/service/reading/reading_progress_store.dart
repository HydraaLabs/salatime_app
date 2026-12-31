import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:shared_preferences/shared_preferences.dart';

abstract class ReadingProgressStore {
  Future<Map<String, dynamic>?> read(String key);
  Future<void> write(String key, Map<String, dynamic> document);

  /// The documents left by versions that had accounts (up to 1.0.40).
  Future<List<Map<String, dynamic>>> readAccountEra();
}

/// One JSON write commits a day's edits together.
class SharedPreferencesReadingProgressStore implements ReadingProgressStore {
  static const _legacyPrefix = 'reading_progress_v1_';
  static const _legacyServer = 'https://salatime.net';

  static String legacyKey(String? account) =>
      '$_legacyPrefix${sha256.convert(utf8.encode(jsonEncode([_legacyServer, account == null ? 'guest' : 'account', account])))}';

  /// Still signed in: the guest's history and that account's. Signed out: every
  /// history found, because nothing tells which one belongs to the user.
  @override
  Future<List<Map<String, dynamic>>> readAccountEra() async {
    final prefs = await SharedPreferences.getInstance();
    final keys = prefs
        .getKeys()
        .where((key) => key.startsWith(_legacyPrefix))
        .toSet();
    final account = _lastAccount(prefs);
    if (account != null && keys.contains(legacyKey(account))) {
      keys.retainAll({legacyKey(null), legacyKey(account)});
    }
    final documents = <Map<String, dynamic>>[];
    for (final key in keys.toList()..sort()) {
      try {
        documents.add(jsonDecode(prefs.getString(key)!));
      } catch (_) {
        // An unreadable document must not hide the others.
      }
    }
    return documents;
  }

  static String? _lastAccount(SharedPreferences prefs) {
    final key = base64Url.encode(utf8.encode('$_legacyServer|deviceOwner'));
    try {
      final owner = jsonDecode(prefs.getString('cloud_sync_v1_$key')!);
      return (owner as Map)['id'] as String?;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<Map<String, dynamic>?> read(String key) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(key);
    if (raw == null) return null;
    final decoded = jsonDecode(raw);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Invalid reading cache');
    }
    return decoded;
  }

  @override
  Future<void> write(String key, Map<String, dynamic> document) async {
    final prefs = await SharedPreferences.getInstance();
    final before = prefs.getString(key);
    try {
      if (!await prefs.setString(key, jsonEncode(document))) {
        throw StateError('Reading progress could not be saved');
      }
    } catch (_) {
      try {
        if (before == null) {
          await prefs.remove(key);
        } else {
          await prefs.setString(key, before);
        }
      } catch (_) {
        /* Preserve the original storage failure. */
      }
      rethrow;
    }
  }
}
