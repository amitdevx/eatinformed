import 'dart:convert';
import 'dart:typed_data';

import 'package:shared_preferences/shared_preferences.dart';

import '../state/fit_state.dart';

/// Keeps Passport avatar and cover local to the active account.
class FoodAccountMedia {
  FoodAccountMedia._();

  static String _avatar(String uid) => 'food_avatar_$uid';
  static String _cover(String uid) => 'food_cover_$uid';
  static const _owner = 'food_media_owner';

  static Future<void> switchTo(String uid, {bool adoptLegacy = true}) async {
    final prefs = await SharedPreferences.getInstance();
    final previous = prefs.getString(_owner);
    if (previous == uid) return;
    if (previous == null) {
      if (adoptLegacy) {
        await prefs.setString(_avatar(uid), fit.profile.photo);
        await prefs.setString(_cover(uid), fit.profile.banner);
      } else {
        fit.clearProfilePhoto();
        fit.clearProfileBanner();
      }
      await prefs.setString(_owner, uid);
      return;
    }
    await prefs.setString(_avatar(previous), fit.profile.photo);
    await prefs.setString(_cover(previous), fit.profile.banner);
    _applyPhoto(prefs.getString(_avatar(uid)), fit.setProfilePhoto, fit.clearProfilePhoto);
    _applyPhoto(prefs.getString(_cover(uid)), fit.setProfileBanner, fit.clearProfileBanner);
    await prefs.setString(_owner, uid);
  }

  static void _applyPhoto(String? encoded, void Function(Uint8List) set, void Function() clear) {
    if (encoded == null || encoded.isEmpty) {
      clear();
      return;
    }
    try {
      set(base64Decode(encoded));
    } catch (_) {
      clear();
    }
  }

  static Future<void> reassignGuest(String previousUid, String uid) async {
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getString(_owner) != previousUid) return;
    await prefs.setString(_avatar(uid), fit.profile.photo);
    await prefs.setString(_cover(uid), fit.profile.banner);
    await prefs.setString(_owner, uid);
  }

  static Future<void> clearCurrent() async {
    final prefs = await SharedPreferences.getInstance();
    final uid = prefs.getString(_owner);
    if (uid != null) {
      await prefs.remove(_avatar(uid));
      await prefs.remove(_cover(uid));
    }
    fit.clearProfilePhoto();
    fit.clearProfileBanner();
    await prefs.setString(_owner, 'guest-local');
  }
}
