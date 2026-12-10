import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show listEquals, visibleForTesting;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/food_contracts.dart';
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
  static String? _startupMediaUid;

  @visibleForTesting
  static void resetInMemoryStateForTest() {
    _loadedUid = null;
    _startupMediaUid = null;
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

  static final _panelSegment = RegExp(r'^[A-Za-z0-9_-]+$');
  static final _panelFilename = RegExp(r'^[A-Za-z0-9_-]+\.[a-z0-9]{2,5}$');

  static Future<String?> resolvePanelEvidence({
    required String uid,
    required String scanId,
    required String path,
  }) async {
    if (uid == 'signed-out' || !_panelSegment.hasMatch(uid) || !_panelSegment.hasMatch(scanId)) return null;
    final filename = path.split('/').last;
    if (!_panelFilename.hasMatch(filename)) return null;
    try {
      final docs = await getApplicationDocumentsDirectory();
      final relative = 'food_panels/$uid/$scanId/$filename';
      if (path != '${docs.path}/$relative') return null;
      final canonicalRoot = await docs.resolveSymbolicLinks();
      final canonical = await File(path).resolveSymbolicLinks();
      if (canonical == '$canonicalRoot/$relative' && await File(canonical).exists()) return canonical;
    } on Exception {
      return null;
    }
    return null;
  }

  /// Saves evidence atomically under the owner and scan. Failed writes leave
  /// the analysis usable without advertising a durable photo.
  static Future<String?> persistScanPanelEvidence({
    required String uid,
    required String scanId,
    required String panelId,
    required String sourcePath,
    bool preserveExisting = false,
  }) async {
    if (uid == 'signed-out' || ![uid, scanId, panelId].every(_panelSegment.hasMatch)) return null;
    try {
      final source = File(sourcePath);
      if (!await source.exists()) return null;
      final docs = await getApplicationDocumentsDirectory();
      final rawExt = source.uri.pathSegments.last.split('.').last.toLowerCase();
      final ext = RegExp(r'^[a-z0-9]{2,5}$').hasMatch(rawExt) ? rawExt : 'jpg';
      final dir = Directory('${docs.path}/food_panels/$uid/$scanId');
      await dir.create(recursive: true);
      if (await dir.resolveSymbolicLinks() != '${await docs.resolveSymbolicLinks()}/food_panels/$uid/$scanId') return null;
      var target = '${dir.path}/$panelId.$ext';
      if (await FileSystemEntity.type(target, followLinks: false) == FileSystemEntityType.link) return null;
      if (preserveExisting && await File(target).exists() && !await _samePanelBytes(source, File(target))) {
        target = '${dir.path}/$panelId-guest.$ext';
        if (await FileSystemEntity.type(target, followLinks: false) == FileSystemEntityType.link ||
            (await File(target).exists() && !await _samePanelBytes(source, File(target)))) {
          return null;
        }
      }
      if (source.path != target && !(preserveExisting && await File(target).exists())) {
        final staging = await dir.createTemp('.pending-');
        try {
          final tmp = await source.copy('${staging.path}/evidence');
          await tmp.rename(target);
        } finally {
          await staging.delete(recursive: true);
        }
      }
      final prefs = await SharedPreferences.getInstance();
      return await prefs.setBool('food_panels_written_$uid', true) ? target : null;
    } on Exception {
      return null;
    }
  }

  static Future<bool> _samePanelBytes(File source, File target) async {
    if (await source.length() != await target.length()) return false;
    final input = await source.open();
    try {
      final existing = await target.open();
      try {
        while (true) {
          final bytes = await input.read(64 * 1024);
          if (!listEquals(bytes, await existing.read(64 * 1024))) return false;
          if (bytes.isEmpty) return true;
        }
      } finally {
        await existing.close();
      }
    } finally {
      await input.close();
    }
  }

  /// Copies guest evidence before switching the repository owner. Keeping the
  /// source makes an interrupted adoption safe to retry.
  static Future<List<FoodScanResult>> copyGuestPanelEvidence(
    List<FoodScanResult> scans,
    String toUid,
  ) async {
    final migrated = <FoodScanResult>[];
    for (final scan in scans) {
      final copies = <String, String?>{};
      Future<String?> copy(String path) async {
        if (copies.containsKey(path)) return copies[path];
        final source = await resolvePanelEvidence(uid: 'guest-local', scanId: scan.scanId, path: path);
        if (source == null) return copies[path] = null;
        final filename = source.split('/').last;
        final copied = await persistScanPanelEvidence(
          uid: toUid,
          scanId: scan.scanId,
          panelId: filename.substring(0, filename.lastIndexOf('.')),
          sourcePath: source,
          preserveExisting: true,
        );
        if (copied == null) throw FileSystemException('Could not copy guest scan evidence.');
        return copies[path] = copied;
      }
      final imagePath = scan.imagePath;
      final primary = imagePath == null ? null : await copy(imagePath);
      final details = scan.labelDetails;
      final panelImages = details?['localPanelImages'];
      final panels = <String, dynamic>{};
      if (panelImages is Map) {
        for (final entry in panelImages.entries) {
          final metadata = entry.value;
          final original = metadata is Map ? metadata['path'] : metadata;
          if (entry.key is! String || original is! String) continue;
          final path = await copy(original);
          if (path != null) {
            panels[entry.key as String] = metadata is Map ? {...metadata, 'path': path} : path;
          }
        }
      }
      migrated.add(scan.copyWith(
        imagePath: primary,
        clearImagePath: primary == null,
        labelDetails: details == null ? null : {...details, 'localPanelImages': panels},
      ));
    }
    return migrated;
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

  static void _enableFileBackedMedia() {
    filesActive = true;
    AppSettings.mediaFilesActive = true;
    appSettings.onPersistMedia = () => persistCurrent().catchError((Object _) {});
  }

  /// Hides any inherited image state before the first screen. Routine boot
  /// needs only the owner record, while unscoped legacy images are migrated once.
  static Future<void> prepareStartup(String uid, {required bool adoptLegacy}) async {
    _startupMediaUid = null;
    final prefs = await SharedPreferences.getInstance();
    final previous = prefs.getString(_owner);
    final activeOwner = uid.isNotEmpty && uid != 'signed-out';
    final hasUnscopedImages = previous == null &&
        (appSettings.profile.photo.isNotEmpty || appSettings.profile.banner.isNotEmpty);
    if (activeOwner && adoptLegacy && hasUnscopedImages) {
      await switchTo(uid);
      return;
    }
    await _serialize(() async {
      if (FoodRepository.instance.account.uid != uid) return;
      _enableFileBackedMedia();
      if (appSettings.profile.photo.isNotEmpty) _withApplying(appSettings.clearProfilePhoto);
      if (appSettings.profile.banner.isNotEmpty) _withApplying(appSettings.clearProfileBanner);
      _loadedUid = null;
      if (activeOwner) {
        if (previous != uid && !await prefs.setString(_owner, uid)) {
          throw StateError('Could not record owner for local profile media.');
        }
        _startupMediaUid = uid;
      } else if (previous != null && !await prefs.remove(_owner)) {
        throw StateError('Could not clear local profile media owner.');
      }
    });
  }

  static Future<void> hydratePreparedStartup() async {
    final uid = _startupMediaUid;
    _startupMediaUid = null;
    if (uid == null) return;
    final repo = FoodRepository.instance;
    for (var attempt = 0; attempt < 2 && repo.account.uid == uid; attempt++) {
      final generation = repo.accountGeneration;
      await switchTo(uid, adoptLegacy: false, stillCurrent: () =>
        repo.account.uid == uid && repo.accountGeneration == generation,
      );
      if (repo.accountGeneration == generation) return;
    }
  }

  static Future<void> switchTo(
    String uid, {
    bool adoptLegacy = true,
    bool Function()? stillCurrent,
  }) => _serialize(() async {
    if (stillCurrent?.call() == false) return;
    _enableFileBackedMedia();
    final prefs = await SharedPreferences.getInstance();
    if (stillCurrent?.call() == false) return;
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
      bool canApplyPhoto() => stillCurrent == null ||
          (stillCurrent() && appSettings.profile.photo == legacyAvatar && legacyAvatar.isEmpty);
      bool canApplyCover() => stillCurrent == null ||
          (stillCurrent() && appSettings.profile.banner == legacyCover && legacyCover.isEmpty);
      await _restoreImage(
        prefs,
        _avatarKey(uid),
        await _getAvatarPath(uid),
        (b) {
          if (canApplyPhoto()) _withApplying(() => appSettings.setProfilePhoto(b));
        },
        () {
          if (canApplyPhoto()) _withApplying(appSettings.clearProfilePhoto);
        },
      );
      await _restoreImage(
        prefs,
        _coverKey(uid),
        await _getCoverPath(uid),
        (b) {
          if (canApplyCover()) _withApplying(() => appSettings.setProfileBanner(b));
        },
        () {
          if (canApplyCover()) _withApplying(appSettings.clearProfileBanner);
        },
      );
      if (stillCurrent?.call() != false) _loadedUid = uid;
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
      // Empty placeholders must not delete files before startup hydration.
      final loaded = _loadedUid == uid;
      final avatar = appSettings.profile.photo;
      final banner = appSettings.profile.banner;
      if (loaded || avatar.isNotEmpty) await _saveImageFromBytes(await _getAvatarPath(uid), avatar);
      if (loaded || banner.isNotEmpty) await _saveImageFromBytes(await _getCoverPath(uid), banner);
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
