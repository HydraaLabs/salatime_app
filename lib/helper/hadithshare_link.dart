import 'package:flutter/foundation.dart';
import 'package:url_launcher/url_launcher.dart';

/// Store listing of HadithShare, our hadith cards app, for the device in use.
class HadithShareLink {
  const HadithShareLink._();

  static const name = 'HadithShare';
  static final playStoreUri = Uri.https(
    'play.google.com',
    '/store/apps/details',
    {'id': 'com.hadithshare.app'},
  );
  static final appStoreUri = Uri.https('apps.apple.com', '/app/id6845103546');

  /// Null where the app has no store listing (web, desktop).
  static Uri? get storeUri => kIsWeb
      ? null
      : switch (defaultTargetPlatform) {
          TargetPlatform.android => playStoreUri,
          TargetPlatform.iOS => appStoreUri,
          _ => null,
        };

  /// Returns false when no store or browser could be opened.
  static Future<bool> open() async {
    final uri = storeUri;
    if (uri == null) return false;
    try {
      return await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      return false;
    }
  }
}
