import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../state/fit_state.dart';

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

  static Future<String> _getAvatarPath(String uid) async {
    final dir = await getApplicationDocumentsDirectory();
    return '${dir.path}/food_avatar_$uid.jpg';
  }

  static Future<String> _getCoverPath(String uid) async {
    final dir = await getApplicationDocumentsDirectory();
    return '${dir.path}/food_cover_$uid.jpg';
  }

  static Future<void> switchTo(String uid, {bool adoptLegacy = true}) => _serialize(() async {
    filesActive = true;
    final prefs = await SharedPreferences.getInstance();
    final legacyAvatar = fit.profile.photo, legacyCover = fit.profile.banner;
    final previous = prefs.getString(_owner);
    if (previous == uid) return;
    if (previous == null) {
      final hasAvatar = await _restoreImage(
        prefs,
        _avatarKey(uid),
        await _getAvatarPath(uid),
        (b) => _withApplying(() => fit.setProfilePhoto(b)),
        () => _withApplying(fit.clearProfilePhoto),
      );
      final hasCover = await _restoreImage(
        prefs,
        _coverKey(uid),
        await _getCoverPath(uid),
        (b) => _withApplying(() => fit.setProfileBanner(b)),
        () => _withApplying(fit.clearProfileBanner),
      );
      if (adoptLegacy && !hasAvatar) {
        final path = await _getAvatarPath(uid);
        await _saveImageFromBytes(path, legacyAvatar);
        await _loadImageToFit(
          path,
          (b) => _withApplying(() => fit.setProfilePhoto(b)),
          () => _withApplying(fit.clearProfilePhoto),
        );
      } else if (!hasAvatar) {
        _withApplying(fit.clearProfilePhoto);
      }
      if (adoptLegacy && !hasCover) {
        final path = await _getCoverPath(uid);
        await _saveImageFromBytes(path, legacyCover);
        await _loadImageToFit(
          path,
          (b) => _withApplying(() => fit.setProfileBanner(b)),
          () => _withApplying(fit.clearProfileBanner),
        );
      } else if (!hasCover) {
        _withApplying(fit.clearProfileBanner);
      }
      await prefs.setString(_owner, uid);
      return;
    }
    final avatar = fit.profile.photo, cover = fit.profile.banner;
    await _saveImageFromBytes(await _getAvatarPath(previous), avatar);
    await _saveImageFromBytes(await _getCoverPath(previous), cover);
    await _restoreImage(
      prefs,
      _avatarKey(uid),
      await _getAvatarPath(uid),
      (b) => _withApplying(() => fit.setProfilePhoto(b)),
      () => _withApplying(fit.clearProfilePhoto),
    );
    await _restoreImage(
      prefs,
      _coverKey(uid),
      await _getCoverPath(uid),
      (b) => _withApplying(() => fit.setProfileBanner(b)),
      () => _withApplying(fit.clearProfileBanner),
    );
    await prefs.setString(_owner, uid);
  });

  static Future<void> persistCurrent() {
    if (!filesActive || _applyingMedia) return Future<void>.value();
    return _serialize(() async {
      if (!filesActive) return;
      final prefs = await SharedPreferences.getInstance();
      final uid = prefs.getString(_owner);
      if (uid == null || uid.isEmpty) return;
      await _saveImageFromBytes(await _getAvatarPath(uid), fit.profile.photo);
      await _saveImageFromBytes(await _getCoverPath(uid), fit.profile.banner);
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
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getString(_owner) != previousUid) return;
    final avatar = fit.profile.photo, cover = fit.profile.banner;
    await _saveImageFromBytes(await _getAvatarPath(uid), avatar);
    await _saveImageFromBytes(await _getCoverPath(uid), cover);
    await prefs.setString(_owner, uid);
  });

  static Future<void> clearCurrent() => _serialize(() async {
    filesActive = true;
    final prefs = await SharedPreferences.getInstance();
    final uid = prefs.getString(_owner);
    if (uid != null) {
      for (final path in [await _getAvatarPath(uid), await _getCoverPath(uid)]) {
        final file = File(path);
        if (await file.exists()) await file.delete();
      }
    }
    _withApplying(fit.clearProfilePhoto);
    _withApplying(fit.clearProfileBanner);
    await prefs.setString(_owner, 'guest-local');
  });
}
