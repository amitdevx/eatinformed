import 'dart:convert';

import 'package:eatinformed/services/catalog_manifest.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final source = Uri.parse('https://example.supabase.co/storage/v1/object/public/catalog/latest.json');
  const version = 'v4-979f67ad5cdb';
  Map<String, Object> fixture() => {
    'schemaVersion': 0,
    'version': version,
    'minimumAppVersion': '2.3.2',
    'archiveUrl': 'https://example.supabase.co/storage/v1/object/public/catalog/releases/$version/catalog.zip',
    'archiveBytes': 29578995,
    'databaseBytes': 129425408,
    'productCount': 48183,
    'aliasCount': 9552,
    'publishedAt': '2026-12-14T07:49:45Z',
    'sha256': '979f67ad5cdbed2e339536ccbd3d99363ac0549b96e0a78819d234f9895a9ff8',
  };

  CatalogManifest parse(Map<String, Object> data) => CatalogManifest.parse(
    utf8.encode(jsonEncode(data)),
    manifestUrl: source,
    appVersion: '2.3.2',
  );

  test('accepts a bounded same-origin immutable release', () {
    expect(parse(fixture()).version, version);
  });

  test('rejects cross-origin and oversized archives', () {
    final other = fixture()..['archiveUrl'] = 'https://elsewhere.example/releases/$version/catalog.zip';
    expect(() => parse(other), throwsFormatException);
    final otherBucket = fixture()
      ..['archiveUrl'] = 'https://example.supabase.co/storage/v1/object/public/other/releases/$version/catalog.zip';
    expect(() => parse(otherBucket), throwsFormatException);
    final huge = fixture()..['archiveBytes'] = 51 * 1024 * 1024;
    expect(() => parse(huge), throwsFormatException);
  });

  test('rejects incompatible app versions', () {
    final future = fixture()..['minimumAppVersion'] = '2.4.0';
    expect(() => parse(future), throwsFormatException);
  });

  test('uses the UTC timestamp format supported by foreground and background readers', () {
    final fractional = fixture()..['publishedAt'] = '2026-12-14T07:49:45.123Z';
    expect(() => parse(fractional), throwsFormatException);
  });

  test('accepts a later compatible release without a code change', () {
    final later = fixture()
      ..['version'] = '2027.01.20-r2'
      ..['archiveUrl'] = 'https://example.supabase.co/storage/v1/object/public/catalog/releases/2027.01.20-r2/catalog.zip'
      ..['archiveBytes'] = 31000000
      ..['databaseBytes'] = 140000000
      ..['productCount'] = 50000
      ..['aliasCount'] = 10000;
    expect(parse(later).productCount, 50000);
  });

  test('accepts the SQLite user_version reported by the release manifest', () {
    final v4 = fixture()..['schemaVersion'] = 4;
    expect(parse(v4).schemaVersion, 4);
    final unsupported = fixture()..['schemaVersion'] = -1;
    expect(() => parse(unsupported), throwsFormatException);
  });
}
