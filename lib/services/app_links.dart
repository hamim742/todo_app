import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../config.dart';
import '../l10n/lang.dart';
import 'links.dart';

/// Version / build, loaded once. Falls back to the pubspec values if the plugin isn't available (tests).
class AppInfo {
  AppInfo._();
  static String version = '1.0.0';
  static String build = '1';
  static bool _loaded = false;

  static Future<void> load() async {
    if (_loaded) return;
    try {
      final p = await PackageInfo.fromPlatform();
      version = p.version;
      build = p.buildNumber;
    } catch (_) {
      // keep the defaults
    }
    _loaded = true;
  }

  static String get label => '$appName · v$version ($build)';
}

/// Tests set this to see what [openExternal] would open, without the platform plugin.
@visibleForTesting
Future<bool> Function(Uri uri)? openExternalForTest;

/// Opens [uri] outside the app. Returns false (never throws) if nothing could handle it.
Future<bool> openExternal(Uri uri) async {
  if (openExternalForTest case final f?) return f(uri);
  try {
    return await launchUrl(uri, mode: LaunchMode.externalApplication);
  } catch (_) {
    return false;
  }
}

/// The website has each legal page in English (/privacy) and Bangla (/privacy/bn): open the one in the app's language.
Uri get privacyUri =>
    legalUri(legalBaseUrl, legalPath('privacy', bangla: isBn));
Uri get termsUri => legalUri(legalBaseUrl, legalPath('terms', bangla: isBn));

Future<bool> openPrivacy() => openExternal(privacyUri);
Future<bool> openTerms() => openExternal(termsUri);

Future<bool> composeSupportMail({
  required String subject,
  String note = '',
}) async {
  await AppInfo.load();
  return openExternal(
    buildMailto(
      to: supportEmail,
      subject: subject,
      body: supportMailBody(
        version: AppInfo.version,
        build: AppInfo.build,
        platform: platformLabel(defaultTargetPlatform),
        note: note,
      ),
    ),
  );
}

String currentStoreUrl() =>
    storeUrlFor(defaultTargetPlatform, play: playStoreUrl, apple: appStoreUrl);

/// Opens the store page. Returns false when the app isn't on this platform's store yet.
Future<bool> openStoreListing() async {
  final url = currentStoreUrl();
  if (url.isEmpty) return false;
  return openExternal(Uri.parse(url));
}

Future<bool> shareApp() async {
  try {
    await SharePlus.instance.share(
      ShareParams(text: shareMessage(currentStoreUrl()), subject: appName),
    );
    return true;
  } catch (_) {
    return false;
  }
}

/// Overridable in tests: opens the share sheet with plain [text] (a loan reminder to send on WhatsApp, SMS, …).
Future<bool> Function(String text) shareText = shareTextMessage;

Future<bool> shareTextMessage(String text) async {
  try {
    await SharePlus.instance.share(ShareParams(text: text));
    return true;
  } catch (_) {
    return false;
  }
}

/// Overridable in tests (real file I/O can't complete inside a widget test's fake clock).
Future<bool> Function(String json, DateTime now) shareExport = shareExportFile;

/// Writes [json] to a temp file and opens the share sheet. Returns false if sharing failed.
/// Writes [png] to a temp file and opens the share sheet (Save to Files / Photos, WhatsApp, …).
Future<bool> shareImageFile(Uint8List png, String fileName, String text) async {
  try {
    final file = File('${Directory.systemTemp.path}/$fileName');
    await file.writeAsBytes(png);
    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(file.path, mimeType: 'image/png', name: fileName)],
        fileNameOverrides: [fileName],
        text: text,
        subject: text,
      ),
    );
    return true;
  } catch (_) {
    return false;
  }
}

Future<bool> shareExportFile(String json, DateTime now) async {
  try {
    final name = exportFileName(now);
    final file = File('${Directory.systemTemp.path}/$name');
    await file.writeAsString(json);
    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(file.path, mimeType: 'application/json', name: name)],
        fileNameOverrides: [name],
        subject: 'Gochano Life data export',
      ),
    );
    return true;
  } catch (_) {
    return false;
  }
}
