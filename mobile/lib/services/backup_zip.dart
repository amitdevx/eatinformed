import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sync/sync.dart';

import '../models/food_contracts.dart';
import '../state/app_settings.dart';
import '../state/moments_store.dart';
import 'food_backup.dart';
import 'legacy_migration.dart';
import 'local_store.dart';
import 'media_store.dart';

const String kBackupJsonEntry = 'eatinformed.json';
const String _imagesDir = 'media/images';
const String _momentsDir = 'moments';

bool looksLikeZip(Uint8List b) =>
    b.length > 4 && b[0] == 0x50 && b[1] == 0x4B && (b[2] == 0x03 || b[2] == 0x05 || b[2] == 0x07);

Future<Uint8List> buildBackupZip() async {
  final repo = FoodRepository.instance;
  final generation = repo.accountGeneration;
  void checkOwner() {
    if (!repo.account.isActiveSession || generation != repo.accountGeneration) {
      throw StateError('Account changed. Restart the backup.');
    }
  }

  checkOwner();
  await momentsStore.ensureLoaded();
  await FoodRepository.instance.hydrateAllDetails();

  checkOwner();
  final data = <String, dynamic>{
    ...appSettings.toJson(),
    'moments': momentsStore.toJsonList(),
    'foodAccountData': exportFoodBackup(FoodRepository.instance),
  };

  final archive = Archive();

  // Include active custom background photo under `media/images` when present.
  final bgName = appSettings.bgPhoto;
  if (bgName.isNotEmpty) {
    final bytes = await MediaStore.readBytes(bgName);
    if (bytes != null && bytes.isNotEmpty) {
      final path = '$_imagesDir/bg.${MediaStore.extOf(bgName)}';
      archive.addFile(ArchiveFile.noCompress(path, bytes.length, bytes));
      final mediaMap = Map<String, String>.from((data['media'] as Map?) ?? const {});
      mediaMap['bg'] = path;
      data['media'] = mediaMap;
    }
  }

  final momentMedia = <String, String>{};
  for (final moment in momentsStore.momentsNewest) {
    if (momentMedia.containsKey(moment.file)) continue;
    final bytes = await MediaStore.readBytes(moment.file);
    if (bytes == null || bytes.isEmpty) continue;
    final path =
        '$_momentsDir/${_day(moment.date)}-${momentMedia.length + 1}.${MediaStore.extOf(moment.file)}';
    archive.addFile(ArchiveFile.noCompress(path, bytes.length, bytes));
    momentMedia[moment.file] = path;
  }
  checkOwner();
  data['momentMedia'] = momentMedia;

  archive.addFile(
    ArchiveFile.string(kBackupJsonEntry, const JsonEncoder.withIndent('  ').convert(Store.finite(data))),
  );
  return ZipEncoder().encodeBytes(archive);
}

bool isValidBackupZip(Uint8List zipBytes) {
  try {
    final archive = ZipDecoder().decodeBytes(zipBytes);
    final jsonFile = _findJson(archive);
    if (jsonFile == null) return false;
    if (jsonDecode(utf8.decode(jsonFile.readBytes() ?? const [])) is! Map<String, dynamic>) return false;
    for (final f in archive.files) {
      if (f.isFile && f.readBytes() == null) return false;
    }
    return true;
  } catch (_) {
    return false;
  }
}

Future<bool> importBackupJson(String raw) async {
  final map = Store.instance.tryParse(raw);
  if (map == null) return false;
  return _applyDecodedBackup(map, generation: FoodRepository.instance.accountGeneration);
}

Future<bool> _applyDecodedBackup(
  Map<String, dynamic> data, {
  required int generation,
  Map<String, String>? restoredMoments,
  String? restoredBgPhoto,
}) async {
  final repo = FoodRepository.instance;
  if (generation != repo.accountGeneration || !repo.account.isActiveSession) return false;
  final foodData = data['foodAccountData'];
  if (foodData != null) {
    if (foodData is! Map<String, dynamic>) return false;
    await restoreFoodBackup(foodData, repo);
    if (generation != repo.accountGeneration) return false;
  }

  final nextMap = Map<String, dynamic>.from(data);
  if (foodData == null) nextMap['profile'] = appSettings.profile.toJson();
  if (restoredBgPhoto != null && restoredBgPhoto.isNotEmpty) {
    nextMap['bgPhoto'] = restoredBgPhoto;
  }

  final rawMoments = nextMap['moments'];
  if (rawMoments is List && foodData != null) {
    final remappedMoments = [
      for (final item in rawMoments)
        if (item is Map)
          {
            ...item,
            if (restoredMoments != null && restoredMoments[item['f']] != null)
              'f': restoredMoments[item['f']],
          },
    ];
    if (!await momentsStore.restoreOwned(remappedMoments, generation: generation)) return false;
  }

  final legacyArchive = LegacyMigration.extractLegacyArchive(nextMap);
  if (legacyArchive.isNotEmpty) {
    await LegacyMigration.saveLegacyArchive(legacyArchive);
  }

  if (generation != repo.accountGeneration) return false;
  appSettings.applyFromMap(nextMap);
  await appSettings.persistIfDirty();
  return generation == repo.accountGeneration;
}

Future<bool> restoreBackupZip(Uint8List zipBytes) async {
  final repo = FoodRepository.instance;
  final generation = repo.accountGeneration;
  final Archive archive;
  try {
    archive = ZipDecoder().decodeBytes(zipBytes);
  } catch (_) {
    return false;
  }

  final jsonFile = _findJson(archive);
  if (jsonFile == null) return false;
  final Map<String, dynamic> data;
  try {
    final decoded = jsonDecode(utf8.decode(jsonFile.readBytes() ?? const []));
    if (decoded is! Map<String, dynamic>) return false;
    data = decoded;
  } catch (_) {
    return false;
  }

  final foodData = data['foodAccountData'];
  if (foodData != null) {
    try {
      validateFoodBackup(foodData as Map<String, dynamic>, FoodRepository.instance.account.uid);
    } catch (_) {
      return false;
    }
  }

  final added = <String>[];

  String? restoredBgPhoto;
  final mediaMap = data['media'];
  if (mediaMap is Map && mediaMap['bg'] is String && (mediaMap['bg'] as String).isNotEmpty) {
    final path = mediaMap['bg'] as String;
    final bytes = archive.findFile(path)?.readBytes();
    if (bytes != null) {
      restoredBgPhoto = await MediaStore.saveBytes('bg', MediaStore.extOf(path), bytes);
      if (restoredBgPhoto != null) added.add(restoredBgPhoto);
    }
  }

  final wantedMoments = <String, String>{};
  if (foodData != null) {
    ((data['momentMedia'] as Map?) ?? {}).forEach((k, v) {
      if (k is String && v is String && v.isNotEmpty) wantedMoments[k] = v;
    });
  }
  final restoredMoments = <String, String>{};
  for (final e in wantedMoments.entries) {
    final bytes = archive.findFile(e.value)?.readBytes();
    if (bytes == null) continue;
    final base = await MediaStore.saveBytes('moment', MediaStore.extOf(e.value), bytes);
    if (base != null) {
      restoredMoments[e.key] = base;
      added.add(base);
    }
  }

  final ok = await _applyDecodedBackup(
    data,
    generation: generation,
    restoredMoments: restoredMoments,
    restoredBgPhoto: restoredBgPhoto,
  );
  if (!ok) {
    for (final name in added) {
      await MediaStore.delete(name);
    }
    return false;
  }
  return true;
}

Future<bool?> mergeBackupZip(Uint8List zipBytes, {required bool incomingNewer}) async {
  final repo = FoodRepository.instance;
  final generation = repo.accountGeneration;
  final Archive archive;
  final Map<String, dynamic> incoming;
  try {
    archive = ZipDecoder().decodeBytes(zipBytes);
    final jsonFile = _findJson(archive);
    if (jsonFile == null) return null;
    final decoded = jsonDecode(utf8.decode(jsonFile.readBytes() ?? const []));
    if (decoded is! Map<String, dynamic>) return null;
    incoming = decoded;
  } catch (_) {
    return null;
  }

  await appSettings.persistIfDirty();
  await momentsStore.ensureLoaded();
  await FoodRepository.instance.hydrateAllDetails();

  final prefs = await SharedPreferences.getInstance();
  final local =
      jsonDecode(
            jsonEncode(
              Store.finite({
                ...LegacyMigration.loadLegacyArchive(prefs),
                ...appSettings.toJson(),
                'moments': momentsStore.toJsonList(),
              }),
            ),
          )
          as Map<String, dynamic>;

  final foodData = incoming['foodAccountData'];
  if (foodData == null || generation != repo.accountGeneration) return null;
  try {
    validateFoodBackup(foodData as Map<String, dynamic>, repo.account.uid);
  } catch (_) {
    return null;
  }

  final added = <String>[];
  final have = momentsStore.moments.map((moment) => moment.file).toSet();
  final momentMedia = (incoming['momentMedia'] as Map?) ?? const {};
  final renamedMoments = <String, String>{};
  for (final e in momentMedia.entries) {
    final k = e.key;
    final path = e.value;
    if (k is! String || path is! String || have.contains(k)) continue;
    final bytes = archive.findFile(path)?.readBytes();
    if (bytes == null) continue;
    final base = await MediaStore.saveBytes('moment', MediaStore.extOf(path), bytes);
    if (base == null) continue;
    renamedMoments[k] = base;
    added.add(base);
  }

  final merged = mergeStates(local, incoming, incomingNewer: incomingNewer);

  final out = renameStrings(merged, renamedMoments) as Map<String, dynamic>;
  final mergedFood = Map<String, dynamic>.from(foodData);
  if (!incomingNewer) mergedFood['allergies'] = repo.allergies.toJson();
  out['foodAccountData'] = mergedFood;
  final applied = await _applyDecodedBackup(out, generation: generation);
  if (applied) return true;
  for (final name in added) {
    await MediaStore.delete(name);
  }
  return null;
}

ArchiveFile? _findJson(Archive a) {
  ArchiveFile? fallback;
  for (final f in a.files) {
    if (!f.isFile || !f.name.toLowerCase().endsWith('.json')) continue;
    if (f.name == kBackupJsonEntry || f.name == 'gymmane.json') return f;
    fallback ??= f;
  }
  return fallback;
}

String _day(DateTime d) => '${d.year}-${_two(d.month)}-${_two(d.day)}';
String _two(int n) => n.toString().padLeft(2, '0');
