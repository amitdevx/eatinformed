import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../state/app_settings.dart';

/// Keeps Passport avatar and cover local to the active account.
/// Uses account-specific image files instead of base64 in SharedPreferences (EI-015).
class FoodAccountMedia {
  FoodAccountMedia._();

  static String _avatarKey(String uid) => 'food_avatar_$uid';
  static String _coverKey(String uid) => 'food_cover_$uid';
  static const _owner = 'food_media_owner';
  static Future<void>? _transitionTail;
  static bool filesActive = false;
  static bool _applyingMedia = false;
  static String? _loadedUid;

  @visibleForTesting
  static void resetInMemoryStateForTest() {
    _loadedUid = null;
    filesActive = false;
    AppSettings.mediaFilesActive = false;
  }

  static void _withApplying(void Function() fn) {
    _applyingMedia = true;
    try {
      fn();
    } finally {
      _applyingMedia = false;
    }
  }

  static Future<void> _serialize(Future<void> Function() operation) {
    final next = _transitionTail == null ? operation() : _transitionTail!.then((_) => operation());
    final settled = next.catchError((Object _) {});
    _transitionTail = settled;
    settled.then((_) {
      if (identical(_transitionTail, settled)) _transitionTail = null;
    });
    return next;
  }

  static Future<String> _resolveDocsRootPath() async {
    try {
      final dir = await getApplicationDocumentsDirectory();
      return dir.path;
    } catch (_) {
      return Directory.systemTemp.path;
    }
  }

  static Future<String> _getAvatarPath(String uid) async {
    final root = await _resolveDocsRootPath();
    return '$root/food_avatar_$uid.jpg';
  }

  static Future<String> _getCoverPath(String uid) async {
    final root = await _resolveDocsRootPath();
    return '$root/food_cover_$uid.jpg';
  }

  static String _sanitizeSegment(String raw) => raw.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');

  /// Persists a scan or multi-panel photo into durable owner-scoped storage keyed
  /// by unique [panelId] so temporary picker caches never discard or overwrite panels (D7-029).
  static Future<String?> persistScanPanelEvidence({
    required String uid,
    required String scanId,
    required String panelId,
    required String sourcePath,
  }) async {
    if (uid.isEmpty || uid == 'signed-out' || sourcePath.isEmpty) return null;
    try {
      final src = File(sourcePath);
      if (!await src.exists()) return null;
      final root = await _resolveDocsRootPath();
      final extDot = sourcePath.lastIndexOf('.');
      final rawExt = (extDot > 0 && extDot < sourcePath.length - 1)
          ? sourcePath.substring(extDot + 1).toLowerCase()
          : 'jpg';
      final ext = RegExp(r'^[a-z0-9]{2,5}$').hasMatch(rawExt) ? rawExt : 'jpg';
      final dir = Directory('$root/food_panels/${_sanitizeSegment(uid)}/${_sanitizeSegment(scanId)}');
      if (!await dir.exists()) await dir.create(recursive: true);
      final targetPath = '${dir.path}/${_sanitizeSegment(panelId)}.$ext';
      if (src.path == targetPath) return targetPath;
      final tmp = File('$targetPath.${DateTime.now().microsecondsSinceEpoch}.tmp');
      try {
        final bytes = await src.readAsBytes();
        await tmp.writeAsBytes(bytes, flush: true);
        await tmp.rename(targetPath);
      } finally {
        if (await tmp.exists()) {
          try {
            await tmp.delete();
          } catch (_) {}
        }
      }
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('food_panels_written_$uid', true);
      return targetPath;
    } catch (_) {
      return null;
    }
  }

  static Future<void> reassignPanelEvidence(String fromUid, String toUid) async {
    if (fromUid.isEmpty || toUid.isEmpty || fromUid == toUid) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getBool('food_panels_written_$fromUid') != true) return;
      final root = await _resolveDocsRootPath();
      final fromDir = Directory('$root/food_panels/${_sanitizeSegment(fromUid)}');
      if (!await fromDir.exists()) return;
      final toDir = Directory('$root/food_panels/${_sanitizeSegment(toUid)}');
      if (!await toDir.parent.exists()) await toDir.parent.create(recursive: true);
      if (!await toDir.exists()) {
        await fromDir.rename(toDir.path);
      } else {
        await for (final entity in fromDir.list(recursive: false)) {
          if (entity is Directory) {
            final name = entity.uri.pathSegments.where((s) => s.isNotEmpty).last;
            final dest = Directory('${toDir.path}/$name');
            if (!await dest.exists()) {
              await entity.rename(dest.path);
            }
          }
        }
        if (await fromDir.exists()) await fromDir.delete(recursive: true);
      }
      await prefs.remove('food_panels_written_$fromUid');
      await prefs.setBool('food_panels_written_$toUid', true);
    } catch (_) {}
  }

  static Future<void> purgePanelEvidence(String uid, {String? scanId}) async {
    if (uid.isEmpty || uid == 'signed-out') return;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getBool('food_panels_written_$uid') != true) return;
      final root = await _resolveDocsRootPath();
      final dir = scanId != null
          ? Directory('$root/food_panels/${_sanitizeSegment(uid)}/${_sanitizeSegment(scanId)}')
          : Directory('$root/food_panels/${_sanitizeSegment(uid)}');
      if (await dir.exists()) {
        await dir.delete(recursive: true);
      }
      if (scanId == null) {
        await prefs.remove('food_panels_written_$uid');
      }
    } catch (_) {}
  }

  static Future<void> switchTo(String uid, {bool adoptLegacy = true}) => _serialize(() async {
    filesActive = true;
    AppSettings.mediaFilesActive = true;
    appSettings.onPersistMedia = () => persistCurrent().catchError((Object _) {});
    final prefs = await SharedPreferences.getInstance();
    if (uid.isEmpty || uid == 'signed-out') {
      _withApplying(appSettings.clearProfilePhoto);
      _withApplying(appSettings.clearProfileBanner);
      await prefs.remove(_owner);
      _loadedUid = null;
      return;
    }
    final legacyAvatar = appSettings.profile.photo, legacyCover = appSettings.profile.banner;
    final previous = prefs.getString(_owner);
    if (previous == uid) {
      // Same owner across a fresh process still needs file/legacy hydration into memory.
      if (_loadedUid == uid) return;
      await _restoreImage(
        prefs,
        _avatarKey(uid),
        await _getAvatarPath(uid),
        (b) => _withApplying(() => appSettings.setProfilePhoto(b)),
        () => _withApplying(appSettings.clearProfilePhoto),
      );
      await _restoreImage(
        prefs,
        _coverKey(uid),
        await _getCoverPath(uid),
        (b) => _withApplying(() => appSettings.setProfileBanner(b)),
        () => _withApplying(appSettings.clearProfileBanner),
      );
      _loadedUid = uid;
      return;
    }
    if (previous == null) {
      final hasAvatar = await _restoreImage(
        prefs,
        _avatarKey(uid),
        await _getAvatarPath(uid),
        (b) => _withApplying(() => appSettings.setProfilePhoto(b)),
        () => _withApplying(appSettings.clearProfilePhoto),
      );
      final hasCover = await _restoreImage(
        prefs,
        _coverKey(uid),
        await _getCoverPath(uid),
        (b) => _withApplying(() => appSettings.setProfileBanner(b)),
        () => _withApplying(appSettings.clearProfileBanner),
      );
      if (adoptLegacy && !hasAvatar) {
        final path = await _getAvatarPath(uid);
        await _saveImageFromBytes(path, legacyAvatar);
        await _loadImageToFit(
          path,
          (b) => _withApplying(() => appSettings.setProfilePhoto(b)),
          () => _withApplying(appSettings.clearProfilePhoto),
        );
      } else if (!hasAvatar) {
        _withApplying(appSettings.clearProfilePhoto);
      }
      if (adoptLegacy && !hasCover) {
        final path = await _getCoverPath(uid);
        await _saveImageFromBytes(path, legacyCover);
        await _loadImageToFit(
          path,
          (b) => _withApplying(() => appSettings.setProfileBanner(b)),
          () => _withApplying(appSettings.clearProfileBanner),
        );
      } else if (!hasCover) {
        _withApplying(appSettings.clearProfileBanner);
      }
      await prefs.setString(_owner, uid);
      _loadedUid = uid;
      return;
    }
    final avatar = appSettings.profile.photo, cover = appSettings.profile.banner;
    await _saveImageFromBytes(await _getAvatarPath(previous), avatar);
    await _saveImageFromBytes(await _getCoverPath(previous), cover);
    await _restoreImage(
      prefs,
      _avatarKey(uid),
      await _getAvatarPath(uid),
      (b) => _withApplying(() => appSettings.setProfilePhoto(b)),
      () => _withApplying(appSettings.clearProfilePhoto),
    );
    await _restoreImage(
      prefs,
      _coverKey(uid),
      await _getCoverPath(uid),
      (b) => _withApplying(() => appSettings.setProfileBanner(b)),
      () => _withApplying(appSettings.clearProfileBanner),
    );
    await prefs.setString(_owner, uid);
    _loadedUid = uid;
  });

  static Future<void> persistCurrent() {
    if (!filesActive || _applyingMedia) return Future<void>.value();
    return _serialize(() async {
      if (!filesActive) return;
      final prefs = await SharedPreferences.getInstance();
      final uid = prefs.getString(_owner);
      if (uid == null || uid.isEmpty) return;
      await _saveImageFromBytes(await _getAvatarPath(uid), appSettings.profile.photo);
      await _saveImageFromBytes(await _getCoverPath(uid), appSettings.profile.banner);
    });
  }

  static Future<bool> _restoreImage(
    SharedPreferences prefs,
    String legacyKey,
    String path,
    void Function(Uint8List) set,
    void Function() clear,
  ) async {
    final file = File(path);
    if (await file.exists()) {
      await _loadImageToFit(path, set, clear);
      return true;
    }
    final encoded = prefs.getString(legacyKey);
    if (encoded == null || encoded.isEmpty) {
      clear();
      return false;
    }
    try {
      final bytes = base64Decode(encoded);
      await file.writeAsBytes(bytes, flush: true);
      await prefs.remove(legacyKey);
      set(bytes);
      return true;
    } catch (_) {
      clear();
      return false;
    }
  }

  static Future<void> _saveImageFromBytes(String path, String base64) async {
    final file = File(path);
    if (base64.isEmpty) {
      if (await file.exists()) await file.delete();
      return;
    }
    final tmp = File('$path.${DateTime.now().microsecondsSinceEpoch}.tmp');
    try {
      final bytes = base64Decode(base64);
      await tmp.writeAsBytes(bytes, flush: true);
      await tmp.rename(path);
    } finally {
      if (await tmp.exists()) {
        try {
          await tmp.delete();
        } catch (_) {}
      }
    }
  }

  static Future<void> _loadImageToFit(
    String path,
    void Function(Uint8List) set,
    void Function() clear,
  ) async {
    final file = File(path);
    if (!await file.exists()) {
      clear();
      return;
    }
    try {
      final bytes = await file.readAsBytes();
      set(bytes);
    } catch (_) {
      clear();
    }
  }

  static Future<void> reassignGuest(String previousUid, String uid) => _serialize(() async {
    filesActive = true;
    AppSettings.mediaFilesActive = true;
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getString(_owner) != previousUid) return;
    final avatar = appSettings.profile.photo, cover = appSettings.profile.banner;
    await _saveImageFromBytes(await _getAvatarPath(uid), avatar);
    await _saveImageFromBytes(await _getCoverPath(uid), cover);
    await prefs.setString(_owner, uid);
    _loadedUid = uid;
  });

  /// Removes stored avatar and cover media exclusively for [uid] (AUD-002, AUD-015).
  static Future<void> clearUid(String uid) => _serialize(() async {
    if (uid.isEmpty || uid == 'signed-out') return;
    filesActive = true;
    AppSettings.mediaFilesActive = true;
    final prefs = await SharedPreferences.getInstance();
    for (final path in [await _getAvatarPath(uid), await _getCoverPath(uid)]) {
      final file = File(path);
      if (await file.exists()) await file.delete();
    }
    if (!await prefs.remove(_avatarKey(uid)) || !await prefs.remove(_coverKey(uid))) {
      throw StateError('Could not clear locally saved profile media.');
    }
    if (prefs.getString(_owner) == uid) {
      _withApplying(appSettings.clearProfilePhoto);
      _withApplying(appSettings.clearProfileBanner);
      await prefs.remove(_owner);
      _loadedUid = null;
    }
  });

  static Future<void> clearCurrent() => _serialize(() async {
    filesActive = true;
    AppSettings.mediaFilesActive = true;
    final prefs = await SharedPreferences.getInstance();
    final uid = prefs.getString(_owner);
    if (uid != null && uid.isNotEmpty && uid != 'signed-out') {
      for (final path in [await _getAvatarPath(uid), await _getCoverPath(uid)]) {
        final file = File(path);
        if (await file.exists()) await file.delete();
      }
      await prefs.remove(_avatarKey(uid));
      await prefs.remove(_coverKey(uid));
    }
    _withApplying(appSettings.clearProfilePhoto);
    _withApplying(appSettings.clearProfileBanner);
    await prefs.remove(_owner);
    _loadedUid = null;
  });
}
