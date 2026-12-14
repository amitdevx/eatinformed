import 'dart:convert';

/// Metadata is trusted only when fetched from the configured catalog origin.
class CatalogManifest {
  const CatalogManifest({
    required this.version,
    required this.minimumAppVersion,
    required this.archiveUrl,
    required this.archiveBytes,
    required this.databaseBytes,
    required this.sha256,
    required this.publishedAt,
    required this.productCount,
    required this.aliasCount,
    required this.schemaVersion,
  });

  final String version;
  final String minimumAppVersion;
  final Uri archiveUrl;
  final int archiveBytes;
  final int databaseBytes;
  final String sha256;
  final DateTime publishedAt;
  final int productCount;
  final int aliasCount;
  final int schemaVersion;

  static CatalogManifest parse(
    List<int> bytes, {
    required Uri manifestUrl,
    required String appVersion,
  }) {
    if (bytes.isEmpty || bytes.length > 16384 || manifestUrl.scheme != 'https' ||
        !manifestUrl.path.endsWith('/latest.json') ||
        manifestUrl.userInfo.isNotEmpty || manifestUrl.hasQuery || manifestUrl.hasFragment) {
      throw const FormatException('Invalid catalog manifest source.');
    }
    final data = jsonDecode(utf8.decode(bytes));
    if (data is! Map<String, dynamic>) throw const FormatException('Invalid catalog manifest.');
    final version = data['version'];
    final minApp = data['minimumAppVersion'];
    final archive = data['archiveUrl'];
    final archiveBytes = data['archiveBytes'];
    final databaseBytes = data['databaseBytes'];
    final sha256 = data['sha256'];
    final publishedRaw = data['publishedAt'];
    final publishedAt = publishedRaw is String &&
            RegExp(r'^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}Z$').hasMatch(publishedRaw)
        ? DateTime.tryParse(publishedRaw) : null;
    final productCount = data['productCount'];
    final aliasCount = data['aliasCount'];
    final schemaVersion = data['schemaVersion'];
    if (schemaVersion is! int || schemaVersion < 0 || version is! String ||
        !RegExp(r'^[A-Za-z0-9][A-Za-z0-9._-]{0,63}$').hasMatch(version) ||
        minApp is! String || !_validVersion(minApp) || !_validVersion(appVersion) ||
        _compareVersions(appVersion, minApp) < 0 ||
        archive is! String || archiveBytes is! int || databaseBytes is! int ||
        archiveBytes < 1 || archiveBytes > 50000000 ||
        databaseBytes < 1 || databaseBytes > 512 * 1024 * 1024 ||
        publishedAt == null || !publishedAt.isUtc ||
        productCount is! int || productCount < 1 || productCount > 10000000 ||
        aliasCount is! int || aliasCount < 1 || aliasCount > 10000000 ||
        sha256 is! String || !RegExp(r'^[a-f0-9]{64}$').hasMatch(sha256)) {
      throw const FormatException('Unsupported catalog manifest.');
    }
    final archiveUrl = Uri.tryParse(archive);
    if (archiveUrl == null || archiveUrl.scheme != 'https' ||
        archiveUrl.origin != manifestUrl.origin || archiveUrl.userInfo.isNotEmpty ||
        archiveUrl.hasQuery || archiveUrl.hasFragment ||
        archiveUrl.path !=
            '${manifestUrl.path.substring(0, manifestUrl.path.length - 'latest.json'.length)}releases/$version/catalog.zip') {
      throw const FormatException('Untrusted catalog archive URL.');
    }
    return CatalogManifest(
      version: version,
      minimumAppVersion: minApp,
      archiveUrl: archiveUrl,
      archiveBytes: archiveBytes,
      databaseBytes: databaseBytes,
      sha256: sha256,
      publishedAt: publishedAt,
      productCount: productCount,
      aliasCount: aliasCount,
      schemaVersion: schemaVersion,
    );
  }

  static bool _validVersion(String value) => RegExp(r'^\d+\.\d+\.\d+$').hasMatch(value);

  static int _compareVersions(String current, String minimum) {
    final a = current.split('.').map(int.parse).toList();
    final b = minimum.split('.').map(int.parse).toList();
    for (var i = 0; i < 3; i++) {
      if (a[i] != b[i]) return a[i].compareTo(b[i]);
    }
    return 0;
  }
}
