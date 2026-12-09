import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/food_contracts.dart';
import '../services/media_store.dart';

/// Saved user photo moment with capture date and optional note.
class Moment {
  const Moment(this.date, this.file, {this.note = ''});

  final DateTime date;
  final String file;
  final String note;

  Map<String, dynamic> toJson() => {'d': date.toIso8601String(), 'f': file, if (note.isNotEmpty) 'n': note};

  factory Moment.fromJson(Map<String, dynamic> j) => Moment(
    DateTime.tryParse((j['d'] as String?) ?? '') ?? DateTime.now(),
    (j['f'] as String?) ?? '',
    note: (j['n'] as String?) ?? '',
  );
}

/// Scoped, lazily loaded photo moments store isolated per account UID (D7-003..008, AUD-012, UF-012/013).
class MomentsStore extends ChangeNotifier {
  MomentsStore._() {
    FoodRepository.instance.addListener(_onRepoChanged);
  }
  static final MomentsStore instance = MomentsStore._();

  static const storageKey = 'eatinformed_moments_v1';
  static const legacyDismissedKey = 'eatinformed_moments_v1_dismissed_by';
  static String scopedStorageKey(String uid) => 'eatinformed_moments_v2_$uid';

  final List<Moment> moments = [];
  final Set<String> momentPicks = {};
  String _ownerUid = FoodRepository.instance.account.uid;
  int _ownerGeneration = FoodRepository.instance.accountGeneration;
  bool _loaded = false;
  Future<void>? _loadInFlight;
  Future<void> _mutationTail = Future<void>.value();
  String? _loadError;
  String? _saveError;
  int _legacyAdoptionCount = 0;
  int _revision = 0;
  List<Moment>? _sortedCache;
  int _sortedRevision = -1;

  int get revision => _revision;
  bool get isLoaded => _loaded;
  bool get isLoading => _loadInFlight != null;
  String? get loadError => _loadError;
  String? get saveError => _saveError;
  int get momentCount => moments.length;
  int get legacyAdoptionCount => _legacyAdoptionCount;
  bool get hasLegacyMomentsToAdopt => _legacyAdoptionCount > 0 && _ownerUid != 'signed-out';
  String get ownerUid => _ownerUid;

  void _onRepoChanged() {
    final nextUid = FoodRepository.instance.account.uid;
    final nextGen = FoodRepository.instance.accountGeneration;
    if (nextUid != _ownerUid || nextGen != _ownerGeneration) {
      _ownerUid = nextUid;
      _ownerGeneration = nextGen;
      moments.clear();
      momentPicks.clear();
      _sortedCache = null;
      _loaded = FoodRepository.instance.account.isSignedOut;
      _loadInFlight = null;
      _loadError = null;
      _saveError = null;
      _legacyAdoptionCount = 0;
      _revision++;
      notifyListeners();
    }
  }

  List<Moment> get momentsNewest {
    if (_sortedCache != null && _sortedRevision == _revision) {
      return _sortedCache!;
    }
    final out = [...moments]..sort((a, b) => b.date.compareTo(a.date));
    _sortedCache = List.unmodifiable(out);
    _sortedRevision = _revision;
    return _sortedCache!;
  }

  Future<void> ensureLoaded({bool forceRetry = false}) {
    final acc = FoodRepository.instance.account;
    if (acc.uid != _ownerUid || FoodRepository.instance.accountGeneration != _ownerGeneration) {
      _onRepoChanged();
    }
    if (acc.isSignedOut) {
      _loaded = true;
      return Future<void>.value();
    }
    if (_loaded && (!forceRetry || _loadError == null)) {
      return Future<void>.value();
    }
    final existing = _loadInFlight;
    if (existing != null) return existing;
    final targetUid = _ownerUid;
    final targetGen = _ownerGeneration;
    late final Future<void> op;
    op = _performLoad(targetUid, targetGen).whenComplete(() {
      if (identical(_loadInFlight, op)) _loadInFlight = null;
    });
    _loadInFlight = op;
    return op;
  }

  Future<void> _performLoad(String uid, int generation) async {
    _loadError = null;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (uid != _ownerUid || generation != _ownerGeneration) return;
      final raw = prefs.getString(scopedStorageKey(uid));
      final parsed = <Moment>[];
      var corruptEntries = 0;
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is! List) {
          throw const FormatException('Moments storage payload is invalid.');
        }
        for (final item in decoded) {
          if (item is Map) {
            try {
              final m = Moment.fromJson(item.cast<String, dynamic>());
              if (m.file.isNotEmpty) {
                parsed.add(m);
              } else {
                corruptEntries++;
              }
            } catch (_) {
              corruptEntries++;
            }
          } else {
            corruptEntries++;
          }
        }
      }
      final legacyCount = _countValidLegacyMoments(prefs, uid);
      if (uid != _ownerUid || generation != _ownerGeneration) return;
      moments
        ..clear()
        ..addAll(parsed);
      momentPicks.clear();
      _sortedCache = null;
      _legacyAdoptionCount = legacyCount;
      _loaded = true;
      _revision++;
      if (corruptEntries > 0) {
        _loadError = 'Skipped $corruptEntries damaged moment entries.';
      }
      notifyListeners();
    } catch (e) {
      if (uid == _ownerUid && generation == _ownerGeneration) {
        _loadError = 'Could not load saved moments from this device.';
        _loaded = true;
        notifyListeners();
      }
    }
  }

  List<Moment> _parseMomentList(String? raw) {
    if (raw == null || raw.isEmpty) return const [];
    final decoded = jsonDecode(raw);
    if (decoded is! List) return const [];
    final out = <Moment>[];
    for (final item in decoded) {
      if (item is Map) {
        try {
          final m = Moment.fromJson(item.cast<String, dynamic>());
          if (m.file.isNotEmpty) out.add(m);
        } catch (_) {}
      }
    }
    return out;
  }

  int _countValidLegacyMoments(SharedPreferences prefs, String uid) {
    if (uid.isEmpty || uid == 'signed-out') return 0;
    final dismissed = prefs.getStringList(legacyDismissedKey) ?? const <String>[];
    if (dismissed.contains(uid)) return 0;
    try {
      return _parseMomentList(prefs.getString(storageKey)).length;
    } catch (_) {
      return 0;
    }
  }

  /// Explicitly adopts unclaimed legacy `eatinformed_moments_v1` entries into
  /// the active owner's scoped `eatinformed_moments_v2_<uid>` store once confirmed.
  Future<bool> adoptLegacyMomentsForCurrentOwner() {
    final uid = _ownerUid;
    final generation = _ownerGeneration;
    return _queueMutation(() async {
      await ensureLoaded();
      if (!_matchesOwner(uid, generation)) return false;
      final prefs = await SharedPreferences.getInstance();
      final legacy = _parseMomentList(prefs.getString(storageKey));
      if (legacy.isEmpty) {
        if (_matchesOwner(uid, generation) && _legacyAdoptionCount != 0) {
          _legacyAdoptionCount = 0;
          notifyListeners();
        }
        return false;
      }
      final existingFiles = {for (final m in moments) m.file};
      final merged = [...moments, for (final m in legacy) if (existingFiles.add(m.file)) m];
      if (!await _persistFor(uid, generation, merged)) return false;
      await prefs.remove(storageKey);
      await prefs.remove(legacyDismissedKey);
      if (_matchesOwner(uid, generation)) {
        moments
          ..clear()
          ..addAll(merged);
        _sortedCache = null;
        _legacyAdoptionCount = 0;
        _revision++;
        notifyListeners();
      }
      return true;
    });
  }

  Future<void> dismissLegacyMomentsPrompt() async {
    final uid = _ownerUid;
    if (uid.isEmpty || uid == 'signed-out') return;
    final prefs = await SharedPreferences.getInstance();
    final dismissed = Set<String>.from(prefs.getStringList(legacyDismissedKey) ?? const <String>[])..add(uid);
    await prefs.setStringList(legacyDismissedKey, dismissed.toList());
    if (_ownerUid == uid) {
      _legacyAdoptionCount = 0;
      notifyListeners();
    }
  }

  /// Safely promotes a local guest's scoped Moments to a newly minted remote guest UID
  /// without disturbing any unrelated account's Moments (UF-012, AUD-012).
  Future<bool> reassignOwner(String fromUid, String toUid) => _queueMutation(() async {
    if (fromUid.isEmpty || toUid.isEmpty || fromUid == toUid || fromUid == 'signed-out' || toUid == 'signed-out') {
      return false;
    }
    final prefs = await SharedPreferences.getInstance();
    final sourceKey = scopedStorageKey(fromUid);
    final destKey = scopedStorageKey(toUid);
    final sourceList = _parseMomentList(prefs.getString(sourceKey));
    final destList = _parseMomentList(prefs.getString(destKey));
    final combined = <Moment>[
      ...destList,
      for (final m in sourceList)
        if (!destList.any((d) => d.file == m.file)) m,
    ];
    if (combined.isNotEmpty) {
      final ok = await prefs.setString(destKey, jsonEncode([for (final m in combined) m.toJson()]));
      if (!ok) return false;
    }
    await prefs.remove(sourceKey);
    if (_ownerUid == fromUid || _ownerUid == toUid) {
      _ownerUid = toUid;
      _ownerGeneration = FoodRepository.instance.accountGeneration;
      moments
        ..clear()
        ..addAll(combined);
      _sortedCache = null;
      _loaded = true;
      _revision++;
      notifyListeners();
    }
    return true;
  });

  void loadFromList(List<dynamic>? rawList, {bool notify = true}) {
    moments
      ..clear()
      ..addAll([
        for (final item in rawList ?? const [])
          if (item is Map) Moment.fromJson(item.cast<String, dynamic>()),
      ]);
    momentPicks.clear();
    _sortedCache = null;
    _loaded = true;
    _loadError = null;
    _revision++;
    if (notify) notifyListeners();
  }

  List<Map<String, dynamic>> toJsonList() => [for (final m in moments) m.toJson()];

  Future<T> _queueMutation<T>(Future<T> Function() operation) {
    final next = _mutationTail.then((_) => operation());
    _mutationTail = next.then<void>((_) {}, onError: (Object _) {});
    return next;
  }

  bool _matchesOwner(String uid, int generation) =>
      uid != 'signed-out' && uid == _ownerUid && generation == _ownerGeneration;

  Future<bool> _persistFor(String uid, int generation, List<Moment> next) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!_matchesOwner(uid, generation)) return false;
      final ok = await prefs.setString(
        scopedStorageKey(uid),
        jsonEncode([for (final moment in next) moment.toJson()]),
      );
      if (!ok) throw StateError('SharedPreferences declined write');
      if (_matchesOwner(uid, generation)) _saveError = null;
      return true;
    } catch (_) {
      if (_matchesOwner(uid, generation)) {
        _saveError = 'Could not save moment changes locally.';
        notifyListeners();
      }
      return false;
    }
  }

  Future<bool> addMoment(String srcPath, {String note = '', DateTime? date}) {
    final uid = _ownerUid;
    final generation = _ownerGeneration;
    return _queueMutation(() async {
      await ensureLoaded();
      if (!_matchesOwner(uid, generation) || _loadError != null) return false;
      final saved = await MediaStore.importFor('moment', srcPath);
      if (saved == null) return false;
      final moment = Moment(date ?? DateTime.now(), saved, note: note);
      if (!_matchesOwner(uid, generation) || !await _persistFor(uid, generation, [...moments, moment])) {
        await MediaStore.delete(saved);
        return false;
      }
      if (_matchesOwner(uid, generation)) {
        moments.add(moment);
        _revision++;
        notifyListeners();
      }
      return true;
    });
  }

  Future<bool> deleteMoment(Moment moment) => deleteMoments([moment.file]);

  Future<bool> deleteMoments(Iterable<String> files) {
    final uid = _ownerUid;
    final generation = _ownerGeneration;
    final requested = files.toSet();
    return _queueMutation(() async {
      await ensureLoaded();
      if (!_matchesOwner(uid, generation) || _loadError != null) return false;
      final owned = {
        for (final moment in moments)
          if (requested.contains(moment.file)) moment.file,
      };
      if (owned.isEmpty) return false;
      final next = moments.where((moment) => !owned.contains(moment.file)).toList();
      if (!await _persistFor(uid, generation, next)) return false;
      if (_matchesOwner(uid, generation)) {
        moments
          ..clear()
          ..addAll(next);
        momentPicks.removeAll(owned);
        _revision++;
        notifyListeners();
      }
      for (final file in owned) {
        await MediaStore.delete(file);
      }
      return true;
    });
  }

  Future<bool> restoreOwned(List<dynamic> raw, {required int generation}) {
    final uid = _ownerUid;
    final restored = [
      for (final item in raw)
        if (item is Map) Moment.fromJson(item.cast<String, dynamic>()),
    ];
    return _queueMutation(() async {
      if (!_matchesOwner(uid, generation) || !await _persistFor(uid, generation, restored)) return false;
      if (_matchesOwner(uid, generation)) {
        loadFromList(restored.map((moment) => moment.toJson()).toList());
      }
      return true;
    });
  }

  void toggleMomentPick(String file) {
    if (!momentPicks.remove(file)) momentPicks.add(file);
    notifyListeners();
  }

  void clearMomentPicks() {
    if (momentPicks.isEmpty) return;
    momentPicks.clear();
    notifyListeners();
  }

  /// Clears active in-memory moments view without erasing saved disk data for other sessions (AUD-001/012).
  void clearInMemoryForSignOut({bool notify = true}) {
    moments.clear();
    momentPicks.clear();
    _sortedCache = null;
    _loaded = false;
    _loadInFlight = null;
    _loadError = null;
    _saveError = null;
    _revision++;
    if (notify) notifyListeners();
  }

  /// Purges disk-backed moments and their image files for a deleted or reset [uid] (AUD-002/012).
  Future<void> purgeOwner(String uid) => _queueMutation(() async {
    if (uid.isEmpty || uid == 'signed-out') return;
    final prefs = await SharedPreferences.getInstance();
    final key = scopedStorageKey(uid);
    final raw = prefs.getString(key);
    final files = {if (uid == _ownerUid) ...moments.map((moment) => moment.file)};
    if (raw != null && raw.isNotEmpty) {
      final list = jsonDecode(raw);
      if (list is! List) throw const FormatException('Could not read the Moment file index.');
      for (final item in list) {
        if (item is Map && item['f'] is String) files.add(item['f'] as String);
      }
    }
    for (final file in files) {
      await MediaStore.delete(file, strict: true);
    }
    if (!await prefs.remove(key)) throw StateError('Could not remove saved Moments metadata.');
    if (uid == _ownerUid) {
      moments.clear();
      momentPicks.clear();
      _sortedCache = null;
      _loaded = true;
      _revision++;
      notifyListeners();
    }
  });

  void reset({bool notify = true}) {
    final filesToDelete = [for (final m in moments) m.file];
    moments.clear();
    momentPicks.clear();
    _sortedCache = null;
    _loaded = true;
    _loadError = null;
    _saveError = null;
    _revision++;
    for (final file in filesToDelete) {
      MediaStore.delete(file);
    }
    _persistFor(_ownerUid, _ownerGeneration, const []);
    if (notify) notifyListeners();
  }

  @visibleForTesting
  void resetForTest() {
    _ownerUid = FoodRepository.instance.account.uid;
    _ownerGeneration = FoodRepository.instance.accountGeneration;
    moments.clear();
    momentPicks.clear();
    _sortedCache = null;
    _loaded = false;
    _loadInFlight = null;
    _loadError = null;
    _saveError = null;
    _revision = 0;
  }
}

final MomentsStore momentsStore = MomentsStore.instance;
