import 'dart:convert';

import 'package:flutter/foundation.dart' show TargetPlatform;

import '../l10n/lang.dart';

/// Pure helpers behind the Settings links (no plugins, fully unit-testable).

/// `https://site.com/` + `/privacy` -> `https://site.com/privacy` (no doubled or missing slash).
Uri legalUri(String base, String path) {
  final b = base.endsWith('/') ? base.substring(0, base.length - 1) : base;
  final p = path.startsWith('/') ? path : '/$path';
  return Uri.parse('$b$p');
}

/// `privacy` -> `/privacy` (English) or `/privacy/bn` (Bangla), matching the website's routes.
String legalPath(String doc, {required bool bangla}) =>
    bangla ? '/$doc/bn' : '/$doc';

/// Builds a `mailto:` link. [Uri] would encode spaces as '+', which mail apps show literally,
/// so subject/body are percent-encoded by hand.
Uri buildMailto({
  required String to,
  required String subject,
  String body = '',
}) {
  final q = <String>[
    'subject=${Uri.encodeComponent(subject)}',
    if (body.isNotEmpty) 'body=${Uri.encodeComponent(body)}',
  ].join('&');
  return Uri.parse('mailto:$to?$q');
}

/// Technical context for support mails — app version and platform only, nothing personal.
String supportMailBody({
  required String version,
  required String build,
  required String platform,
  String note = '',
}) =>
    '${note.isEmpty ? '' : '$note\n\n'}'
    '—\n'
    'App: Gochano Life $version ($build)\n'
    'Platform: $platform\n';

String exportFileName(DateTime d) {
  String two(int n) => n.toString().padLeft(2, '0');
  return 'gochano-life-export-${d.year}-${two(d.month)}-${two(d.day)}.json';
}

String prettyJson(Object? data) =>
    const JsonEncoder.withIndent('  ').convert(data);

/// The store listing URL for this platform, or '' if the app isn't published there (yet).
String storeUrlFor(
  TargetPlatform platform, {
  required String play,
  required String apple,
}) => switch (platform) {
  TargetPlatform.android => play,
  TargetPlatform.iOS || TargetPlatform.macOS => apple,
  _ => '',
};

/// The destructive confirmation: the user has to type DELETE (any letter case) or, in Bangla, মুছুন.
bool deleteConfirmed(String typed) {
  final t = typed.trim();
  return t.toLowerCase() == 'delete' || t == 'মুছুন';
}

String platformLabel(TargetPlatform p) => switch (p) {
  TargetPlatform.android => 'Android',
  TargetPlatform.iOS => 'iOS',
  TargetPlatform.macOS => 'macOS',
  TargetPlatform.windows => 'Windows',
  TargetPlatform.linux => 'Linux',
  TargetPlatform.fuchsia => 'Fuchsia',
};

String shareMessage(String storeUrl) => storeUrl.isEmpty
    ? tr(
        'I use Gochano Life to plan my tasks and never miss a reminder.',
        'আমি গোছানো লাইফ দিয়ে কাজের প্ল্যান করি, কোনো রিমাইন্ডার আর মিস হয় না।',
      )
    : tr(
        'I use Gochano Life to plan my tasks and never miss a reminder. Get it here: $storeUrl',
        'আমি গোছানো লাইফ দিয়ে কাজের প্ল্যান করি, কোনো রিমাইন্ডার আর মিস হয় না। এখান থেকে নিন: $storeUrl',
      );
