import 'package:app/services/links.dart';
import 'package:flutter/foundation.dart' show TargetPlatform;
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('legalPath picks the Bangla or English page', () {
    expect(legalPath('privacy', bangla: false), '/privacy');
    expect(legalPath('privacy', bangla: true), '/privacy/bn');
    expect(
      legalUri(
        'https://site.com/',
        legalPath('terms', bangla: true),
      ).toString(),
      'https://site.com/terms/bn',
    );
  });

  group('legalUri', () {
    test('joins base and path with exactly one slash', () {
      expect(
        legalUri('https://site.com', '/privacy').toString(),
        'https://site.com/privacy',
      );
      expect(
        legalUri('https://site.com/', '/terms').toString(),
        'https://site.com/terms',
      );
      expect(
        legalUri('https://site.com/', 'terms').toString(),
        'https://site.com/terms',
      );
    });
  });

  group('buildMailto', () {
    test('encodes spaces as %20 (not +) and keeps newlines', () {
      final u = buildMailto(
        to: 'a@b.com',
        subject: 'Gochano Life support',
        body: 'Hello world\nLine 2',
      );
      expect(u.scheme, 'mailto');
      expect(u.path, 'a@b.com');
      expect(u.toString(), contains('subject=Gochano%20Life%20support'));
      expect(u.toString(), isNot(contains('+')));
      expect(u.toString(), contains('body=Hello%20world%0ALine%202'));
    });

    test('omits the body when empty', () {
      expect(
        buildMailto(to: 'a@b.com', subject: 'x').toString(),
        'mailto:a@b.com?subject=x',
      );
    });

    test('special characters survive', () {
      final u = buildMailto(to: 'a@b.com', subject: 'Q&A = fun?', body: 'a&b');
      expect(u.toString(), contains('subject=Q%26A%20%3D%20fun%3F'));
      expect(u.toString(), contains('body=a%26b'));
    });
  });

  test('support mail body has version + platform only (no personal data)', () {
    final body = supportMailBody(
      version: '1.2.3',
      build: '45',
      platform: 'Android',
    );
    expect(body, contains('Gochano Life 1.2.3 (45)'));
    expect(body, contains('Platform: Android'));
    expect(body, isNot(contains('@')));
    expect(
      supportMailBody(
        version: '1',
        build: '1',
        platform: 'iOS',
        note: 'Hi',
      ).startsWith('Hi'),
      isTrue,
    );
  });

  test('exportFileName pads month and day', () {
    expect(
      exportFileName(DateTime(2026, 3, 5)),
      'gochano-life-export-2026-03-05.json',
    );
    expect(
      exportFileName(DateTime(2026, 12, 31)),
      'gochano-life-export-2026-12-31.json',
    );
  });

  test('prettyJson is indented', () {
    expect(prettyJson({'a': 1}), '{\n  "a": 1\n}');
  });

  group('storeUrlFor', () {
    test('picks the store for the platform', () {
      expect(storeUrlFor(TargetPlatform.android, play: 'P', apple: 'A'), 'P');
      expect(storeUrlFor(TargetPlatform.iOS, play: 'P', apple: 'A'), 'A');
      expect(storeUrlFor(TargetPlatform.macOS, play: 'P', apple: 'A'), 'A');
      expect(storeUrlFor(TargetPlatform.windows, play: 'P', apple: 'A'), '');
    });

    test('empty when not published yet', () {
      expect(storeUrlFor(TargetPlatform.android, play: '', apple: 'A'), '');
    });
  });

  test('share message includes the store url only when there is one', () {
    expect(shareMessage(''), isNot(contains('http')));
    expect(shareMessage('https://x.y/app'), contains('https://x.y/app'));
  });

  group('deleteConfirmed', () {
    test('DELETE in any letter case, or মুছুন', () {
      expect(deleteConfirmed('DELETE'), isTrue);
      expect(deleteConfirmed('  DELETE  '), isTrue);
      expect(deleteConfirmed('delete'), isTrue);
      expect(deleteConfirmed('Delete'), isTrue);
      expect(deleteConfirmed(' মুছুন '), isTrue);
      expect(deleteConfirmed('DELET'), isFalse);
      expect(deleteConfirmed('মুছ'), isFalse);
      expect(deleteConfirmed(''), isFalse);
    });
  });
}
