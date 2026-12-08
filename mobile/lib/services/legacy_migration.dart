import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../state/moments_store.dart';
import 'local_store.dart';
import 'merged_ids.dart';

/// Journaled, idempotent one-time migration adapter from legacy GymMane/monolithic
/// `Store` payloads (`gymmane_v1` or un-migrated `eatinformed_v1`) to split
/// EatInformed storage keys (`eatinformed_settings_v1`, `eatinformed_moments_v1`,
/// and preserved `eatinformed_legacy_archive_v1`).
class LegacyMigration {
  LegacyMigration._();

  static const int currentVersion = 1;
  static const String settingsKey = 'eatinformed_settings_v1';
  static const String momentsKey = 'eatinformed_moments_v1';
  static const String journalKey = 'eatinformed_migration_journal_v1';
  static const String legacyArchiveKey = 'eatinformed_legacy_archive_v1';
  static const String monolithicStoreKey = 'eatinformed_v1';
  static const String legacyGymManeKey = 'gymmane_v1';

  static const Set<String> activeSettingKeys = {
    'profile',
    'dark',
    'theme',
    'units',
    'language',
    'bg',
    'bgDim',
    'bgPhoto',
    'blur',
    'textSize',
    'calm',
    'fine',
    'hz',
    'lowEndAsked',
    'onboarded',
    'gamify',
    'hideShots',
    'toastSound',
    'foodHardAllergens',
    'foodAvoidDyes',
    'foodAvoidSweeteners',
    'foodAvoidHfcs',
    'foodAvoidPalmOil',
  };

  /// Runs one-time migration when legacy monolithic keys exist and have not yet
  /// been journaled as complete. Returns `true` when migration ran.
  static Future<bool> migrateIfNeeded(SharedPreferences prefs) async {
    final journalDone = prefs.getString(journalKey) == 'done:$currentVersion';
    final hasLegacyGymMane = (prefs.getString(legacyGymManeKey) ?? '').isNotEmpty;
    final hasSettings = (prefs.getString(settingsKey) ?? '').isNotEmpty;

    if (journalDone && hasSettings && !hasLegacyGymMane) {
      return false;
    }

    final monoRaw = prefs.getString(monolithicStoreKey);
    final gymRaw = prefs.getString(legacyGymManeKey);
    final sourceRaw = (monoRaw != null && monoRaw.isNotEmpty) ? monoRaw : gymRaw;

    if (sourceRaw == null || sourceRaw.isEmpty) {
      if (hasSettings) {
        await prefs.setString(journalKey, 'done:$currentVersion');
      }
      return false;
    }

    final decoded = Store.decodeState(sourceRaw);
    if (decoded.isEmpty) {
      if (sourceRaw.trim() == '{}') {
        await prefs.setString(journalKey, 'done:$currentVersion');
        if (hasLegacyGymMane) {
          await prefs.remove(legacyGymManeKey);
        }
        return false;
      }
      await prefs.setString(journalKey, 'pending:$currentVersion');
      return false;
    }

    if (!await prefs.setString(journalKey, 'pending:$currentVersion')) {
      return false;
    }

    final remapped = withMergedExercises(decoded);

    final settingsPayload = extractSettingsPayload(remapped);
    final settingsJson = jsonEncode(Store.finite(settingsPayload));
    if (!await prefs.setString(settingsKey, settingsJson)) {
      return false;
    }

    final momentsList = remapped['moments'];
    if (momentsList is List && momentsList.isNotEmpty) {
      final momentsJson = jsonEncode(Store.finite(momentsList));
      final guestKey = MomentsStore.scopedStorageKey('guest-local');
      // GymMane photos predate Food accounts and belong to the device-local guest.
      final canScopeToGuest =
          (monoRaw == null || monoRaw.isEmpty) &&
          (prefs.getString(guestKey) == null || prefs.getString(guestKey) == momentsJson);
      final key = canScopeToGuest ? guestKey : momentsKey;
      if (!await prefs.setString(key, momentsJson)) return false;
    }

    final legacyArchive = extractLegacyArchive(remapped);
    if (legacyArchive.isNotEmpty) {
      final existingArchive = loadLegacyArchive(prefs);
      final mergedArchive = {...existingArchive, ...legacyArchive};
      final archiveJson = jsonEncode(Store.finite(mergedArchive));
      if (!await prefs.setString(legacyArchiveKey, archiveJson)) {
        return false;
      }
    }

    // Verify the written settings blob decodes cleanly before deleting `gymmane_v1`.
    final verifiedRaw = prefs.getString(settingsKey);
    if (verifiedRaw == null || Store.decodeState(verifiedRaw).isEmpty && settingsPayload.isNotEmpty) {
      return false;
    }

    if (!await prefs.setString(journalKey, 'done:$currentVersion')) {
      return false;
    }

    if (hasLegacyGymMane) {
      await prefs.remove(legacyGymManeKey);
    }
    return true;
  }

  /// Extracts only active EatInformed settings + profile into a compact payload.
  static Map<String, dynamic> extractSettingsPayload(Map<String, dynamic> data) {
    final out = <String, dynamic>{};
    for (final key in activeSettingKeys) {
      if (data.containsKey(key)) {
        out[key] = data[key];
      }
    }
    final media = data['media'];
    if (media is Map && media['bg'] is String && (media['bg'] as String).isNotEmpty) {
      out.putIfAbsent('bgPhoto', () => media['bg']);
    }
    final profileRaw = out['profile'];
    if (profileRaw is Map) {
      final clean = Map<String, dynamic>.from(profileRaw);
      if (const {'Athlete', 'Atleta', 'Name'}.contains(clean['name'])) {
        clean['name'] = 'Shopper';
      }
      out['profile'] = clean;
    }
    return out;
  }

  /// Preserves non-active legacy fitness/backup keys without loading them on cold boot.
  static Map<String, dynamic> extractLegacyArchive(Map<String, dynamic> data) {
    final out = <String, dynamic>{};
    for (final entry in data.entries) {
      final key = entry.key;
      if (activeSettingKeys.contains(key) || key == 'moments') continue;
      if (_isTrivialEmptyLegacyValue(entry.value)) continue;
      out[key] = entry.value;
    }
    return out;
  }

  static bool _isTrivialEmptyLegacyValue(Object? v) {
    if (v == null) return true;
    if (v is List && v.isEmpty) return true;
    if (v is Map && v.isEmpty) return true;
    return false;
  }

  static Map<String, dynamic> loadLegacyArchive(SharedPreferences prefs) {
    final raw = prefs.getString(legacyArchiveKey);
    if (raw != null && raw.isNotEmpty) {
      final parsed = Store.decodeState(raw);
      if (parsed.isNotEmpty) return parsed;
    }
    final monoRaw = prefs.getString(monolithicStoreKey);
    if (monoRaw != null && monoRaw.isNotEmpty) {
      final parsed = Store.decodeState(monoRaw);
      if (parsed.isNotEmpty) return extractLegacyArchive(parsed);
    }
    return {};
  }

  static Future<void> saveLegacyArchive(Map<String, dynamic> archive) async {
    final prefs = await SharedPreferences.getInstance();
    if (archive.isEmpty) {
      await prefs.remove(legacyArchiveKey);
    } else {
      await prefs.setString(legacyArchiveKey, jsonEncode(Store.finite(archive)));
    }
  }
}
