import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'food_contracts.dart';
import '../services/catalog_sync_schedule.dart';

/// Account-scoped repository providing unified projections across History, Home, and Passport.
/// Uses incremental per-scan / per-annotation keys (`food_scan_index_<uid>`, `food_scan_item_<uid>_<id>`,
/// `food_ann_index_<uid>`, `food_ann_<uid>_<id>`) plus cached immutable projections (PC-017..PC-020).
class FoodRepository extends ChangeNotifier {
  FoodRepository._();
  static final FoodRepository instance = FoodRepository._();

  static const int _maxCachedScans = 250;
  static final RegExp _scanIdPattern = RegExp(r'^[a-f0-9]{64}$');

  final List<FoodScanResult> _scans = [];
  final Map<String, FoodScanAnnotation> _annotations = {};
  final Map<String, DateTime> _earnedMilestones = {};

  // Track which scan IDs have full payloads hydrated in memory, which have dirty
  // payloads waiting to write, and last persisted compact index signatures.
  final Set<String> _hydratedIds = {};
  final Set<String> _persistedAnnIds = {};
  final Map<String, String> _persistedIndexSigs = {};
  bool _historyLoaded = false;
  Future<void>? _historyLoadFuture;
  bool _pendingLegacyScanMigration = false;
  bool _pendingLegacyAnnMigration = false;
  bool _identityHydrated = true;
  int _transitionSeq = 0;

  FoodAllergies _allergies = const FoodAllergies();
  bool _allergiesEdited = false;
  FoodAccount _account = FoodAccount.defaultGuest;
  int _accountGeneration = 0;
  int _historyGeneration = 0;
  int? _historyEpoch;
  Set<String>? _unseenCachedRemoteScans;
  int? _serverTotalScans;
  int? _serverLifetimeScans;
  bool _accountOnboarded = false;
  Object? _welcomePersistenceError;
  String? _storagePersistenceError;
  final ValueNotifier<FoodMilestone?> milestoneUnlockNotifier = ValueNotifier<FoodMilestone?>(null);
  Future<void>? _storageWrites;

  // Revision counters & cached immutable views (PC-020).
  int _scansVersion = 0;
  int _annotationsVersion = 0;
  int _milestonesVersion = 0;
  int _dataRevision = 0;

  UnmodifiableListView<FoodScanResult>? _scansView;
  int _scansViewVersion = -1;
  UnmodifiableListView<FoodScanResult>? _favoritesView;
  int _favoritesScansVersion = -1;
  int _favoritesAnnotationsVersion = -1;
  List<FoodMilestone>? _milestonesCache;
  int _milestonesCacheVersion = -1;

  String _key(String name, String uid) => '${name}_$uid';
  String _scanItemKey(String uid, String scanId) => 'food_scan_item_${uid}_$scanId';
  String _annItemKey(String uid, String scanId) => 'food_ann_${uid}_$scanId';
  String _canonicalMilestoneId(String id) => id == 'grocery_pro' ? 'label_master' : id;

  Future<void> _queueStorage(Future<void> Function() write) {
    final next = _storageWrites == null ? write() : _storageWrites!.then((_) => write());
    final settled = next.catchError((Object _) {});
    _storageWrites = settled;
    settled.then((_) {
      if (identical(_storageWrites, settled)) _storageWrites = null;
    });
    return next;
  }

  List<FoodScanResult> get scans {
    if (_scansView != null && _scansViewVersion == _scansVersion) {
      return _scansView!;
    }
    _scansView = UnmodifiableListView<FoodScanResult>(List<FoodScanResult>.of(_scans));
    _scansViewVersion = _scansVersion;
    return _scansView!;
  }

  FoodScanAnnotation annotationFor(String scanId) =>
      _annotations[scanId] ?? FoodScanAnnotation(scanId: scanId);

  List<FoodScanResult> get favoriteScans {
    if (_favoritesView != null &&
        _favoritesScansVersion == _scansVersion &&
        _favoritesAnnotationsVersion == _annotationsVersion) {
      return _favoritesView!;
    }
    _favoritesView = UnmodifiableListView<FoodScanResult>(
      _scans.where((s) => _annotations[s.scanId]?.isFavorite == true).toList(),
    );
    _favoritesScansVersion = _scansVersion;
    _favoritesAnnotationsVersion = _annotationsVersion;
    return _favoritesView!;
  }

  FoodAllergies get allergies => _allergies;
  bool get allergiesEdited => _allergiesEdited;
  FoodAccount get account => _account;
  int get accountGeneration => _accountGeneration;
  int get historyGeneration => _historyGeneration;
  int? get historyEpoch => _historyEpoch;
  int? get serverTotalScans => _serverTotalScans;
  /// Remote totals exclude scans that have never been uploaded from this owner.
  int get visibleTotalScans {
    final remote = _serverTotalScans;
    if (remote == null) return _scans.length;
    final deviceOnly = _scans.where((scan) => scan.isDeviceOnly && scan.remoteScanId == null).length;
    final combined = remote + deviceOnly;
    return combined > _scans.length ? combined : _scans.length;
  }
  int? get serverLifetimeScans => _serverLifetimeScans;

  void advanceHistoryGeneration() {
    _historyGeneration++;
    _unseenCachedRemoteScans = null;
  }

  bool get isCurrentAccountOnboarded => _accountOnboarded || _earnedMilestones.containsKey('welcome');
  Object? get welcomePersistenceError => _welcomePersistenceError;
  String? get storagePersistenceError => _storagePersistenceError;
  bool get isHistoryLoaded => _historyLoaded;
  bool get identityHydrated => _identityHydrated;
  bool get hasPendingLegacyMigration => _pendingLegacyScanMigration || _pendingLegacyAnnMigration;
  int get dataRevision => _dataRevision;

  void _touchScans() {
    _scansVersion++;
    _dataRevision++;
  }

  void _touchAnnotations() {
    _annotationsVersion++;
    _dataRevision++;
  }

  void _touchMilestones() {
    _milestonesVersion++;
    _dataRevision++;
  }

  String _encodeAccountStateSnapshot({
    required FoodAllergies allergies,
    required bool allergiesEdited,
    required bool onboarded,
    required Map<String, DateTime> milestones,
  }) => jsonEncode({
    'v': 1,
    'allergies': allergies.toJson(),
    'allergiesEdited': allergiesEdited,
    'onboarded': onboarded,
    'milestones': milestones.map((k, v) => MapEntry(k, v.toIso8601String())),
  });

  List<String> _trimInMemoryScans() {
    if (_scans.length <= _maxCachedScans) return const [];
    final evicted = [for (var i = _maxCachedScans; i < _scans.length; i++) _scans[i].scanId];
    _scans.removeRange(_maxCachedScans, _scans.length);
    for (final id in evicted) {
      _hydratedIds.remove(id);
    }
    return evicted;
  }

  void updateServerTotalScans(int total) => updateServerScanCounts(totalScans: total);

  void updateServerScanCounts({int? totalScans, int? lifetimeScans}) {
    final milestoneCount = _earnedMilestones.length;
    if (totalScans != null && totalScans >= 0) _serverTotalScans = totalScans;
    if (lifetimeScans != null && lifetimeScans >= 0) _serverLifetimeScans = lifetimeScans;
    _evaluateMilestones();
    if (_earnedMilestones.length != milestoneCount) _persistAccountState();
    notifyListeners();
  }

  /// Atomically commits a completed server scan, canonical counts, and milestones for [expectedUid] (RE-026, RE-027).
  bool commitCompletedScan(
    FoodScanResult result, {
    required String expectedUid,
    required int expectedGeneration,
    int? totalScans,
    int? lifetimeScans,
    Map<String, DateTime>? serverMilestones,
  }) {
    if (_account.uid != expectedUid || _accountGeneration != expectedGeneration) return false;
    if (totalScans != null && totalScans >= 0) _serverTotalScans = totalScans;
    if (lifetimeScans != null && lifetimeScans >= 0) _serverLifetimeScans = lifetimeScans;
    final upserted = <FoodScanResult>[];
    List<String> evicted = const [];
    if (!result.isFixture && _scanIdPattern.hasMatch(result.scanId)) {
      _scans.removeWhere((s) => s.scanId == result.scanId);
      final resolved = result.copyWith(isLocalImport: false, storageOrigin: 'remote', isSummary: false);
      _scans.insert(0, resolved);
      _scans.sort((a, b) => b.scannedAt.compareTo(a.scannedAt));
      _hydratedIds.add(resolved.scanId);
      evicted = _trimInMemoryScans();
      upserted.add(resolved);
      _touchScans();
    }
    _evaluateMilestones(celebrate: true);
    if (serverMilestones != null && serverMilestones.isNotEmpty) {
      final supported = FoodMilestone.catalog.map((m) => m.id).toSet();
      serverMilestones.forEach((rawId, remoteDate) {
        final id = _canonicalMilestoneId(rawId);
        if (!supported.contains(id)) return;
        final current = _earnedMilestones[id];
        if (current == null || remoteDate.isBefore(current)) {
          _earnedMilestones[id] = remoteDate;
          _touchMilestones();
        }
      });
    }
    _persistScansIncremental(upserted: upserted, deletedIds: evicted);
    _persistAccountState();
    notifyListeners();
    return true;
  }

  /// Stores a genuine on-device analysis without changing verified server counts or milestones.
  Future<bool> commitLocalScan(
    FoodScanResult result, {
    required String expectedUid,
    required int expectedGeneration,
  }) async {
    if (_account.uid != expectedUid || _accountGeneration != expectedGeneration ||
        result.storageOrigin != 'device' || result.isLocalImport || result.isFixture ||
        !_scanIdPattern.hasMatch(result.scanId)) {
      return false;
    }
    final previousScans = List<FoodScanResult>.of(_scans);
    final previousHydrated = Set<String>.of(_hydratedIds);
    _scans.removeWhere((scan) => scan.scanId == result.scanId);
    _scans.insert(0, result);
    _scans.sort((a, b) => b.scannedAt.compareTo(a.scannedAt));
    _hydratedIds.add(result.scanId);
    final evicted = _trimInMemoryScans();
    _touchScans();
    final durable = await _persistScansIncremental(upserted: [result], deletedIds: evicted);
    if (_account.uid != expectedUid || _accountGeneration != expectedGeneration) return false;
    if (!durable) {
      _scans..clear()..addAll(previousScans);
      _hydratedIds..clear()..addAll(previousHydrated);
      _touchScans();
      notifyListeners();
      throw StateError('Could not save this scan on the device. Keep the photo and retry.');
    }
    notifyListeners();
    return true;
  }

  /// Persists the current in-memory state cleanly (used by backup restore & tests).
  Future<void> persistLocalSnapshot() {
    final uid = _account.uid;
    final generation = _accountGeneration;
    final evicted = _trimInMemoryScans();
    final itemsToWrite = <String, String>{
      for (final scan in _scans)
        if (!scan.isSummary) _scanItemKey(uid, scan.scanId): jsonEncode(scan.toJson()),
    };
    final indexJson = jsonEncode(_scans.map((scan) => scan.toIndexSummaryJson()).toList());
    final stateJson = _encodeAccountStateSnapshot(
      allergies: _allergies,
      allergiesEdited: _allergiesEdited,
      onboarded: _accountOnboarded,
      milestones: _earnedMilestones,
    );
    final nextSigs = {for (final s in _scans) s.scanId: s.indexSignature()};
    return _queueStorage(() async {
      final prefs = await SharedPreferences.getInstance();
      if (generation != _accountGeneration) throw StateError('Account changed before storing its backup.');

      for (final id in evicted) {
        await prefs.remove(_scanItemKey(uid, id));
      }
      for (final entry in itemsToWrite.entries) {
        if (!await prefs.setString(entry.key, entry.value)) {
          throw StateError('Local device storage declined the save.');
        }
      }
      if (!await prefs.setString(_key('food_scan_index', uid), indexJson) ||
          !await prefs.setString(_key('food_account_state', uid), stateJson)) {
        throw StateError('Local device storage declined the save.');
      }
      await prefs.remove(_key('food_scans', uid));
      if (generation == _accountGeneration) {
        _persistedIndexSigs
          ..clear()
          ..addAll(nextSigs);
      }
      if (generation == _accountGeneration && _storagePersistenceError != null) {
        _storagePersistenceError = null;
        notifyListeners();
      }
    });
  }

  /// Waits for queued storage writes to settle during automated tests.
  @visibleForTesting
  Future<void> flushStorageForTest() => _queueStorage(() async {});

  void _loadAccountStateMap(Map<String, dynamic> state) {
    if (state['allergies'] is Map<String, dynamic>) {
      _allergies = FoodAllergies.fromJson(state['allergies'] as Map<String, dynamic>);
    }
    if (state['allergiesEdited'] is bool) _allergiesEdited = state['allergiesEdited'] as bool;
    if (state['onboarded'] is bool) _accountOnboarded = state['onboarded'] as bool;
    if (state['milestones'] is Map<String, dynamic>) {
      (state['milestones'] as Map<String, dynamic>).forEach((k, v) {
        final dt = DateTime.tryParse(v.toString());
        if (dt != null) {
          _earnedMilestones[_canonicalMilestoneId(k)] = dt;
          _touchMilestones();
        }
      });
    }
    _dataRevision++;
  }

  /// Loads only active account identity, allergies, onboarded status, and earned
  /// milestones so cold startup avoids decoding full scan history (PC-017).
  Future<void> loadCriticalIdentity({bool throwOnStorageError = false}) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final userRaw = prefs.getString('auth_user');
      if (userRaw != null && userRaw.isNotEmpty) {
        _account = FoodAccount.fromJson(jsonDecode(userRaw) as Map<String, dynamic>);
      }
      _loadIdentityPrefsFor(prefs, _account.uid);
      notifyListeners();
    } catch (e) {
      debugPrint('FoodRepository.loadCriticalIdentity error: $e');
      if (throwOnStorageError) rethrow;
    }
  }

  void _loadIdentityPrefsFor(SharedPreferences prefs, String uid) {
    final stateRaw = prefs.getString(_key('food_account_state', uid));
    if (stateRaw != null && stateRaw.isNotEmpty) {
      _loadAccountStateMap(jsonDecode(stateRaw) as Map<String, dynamic>);
    } else {
      final allergiesRaw = prefs.getString(_key('food_allergies', uid));
      _allergiesEdited = prefs.getBool(_key('food_allergies_edited', uid)) ?? false;
      _accountOnboarded = prefs.getBool(_key('food_onboarded', uid)) ?? false;
      if (allergiesRaw != null && allergiesRaw.isNotEmpty) {
        _allergies = FoodAllergies.fromJson(jsonDecode(allergiesRaw) as Map<String, dynamic>);
      }
      final milestonesRaw = prefs.getString(_key('food_milestones', uid));
      if (milestonesRaw != null && milestonesRaw.isNotEmpty) {
        final map = jsonDecode(milestonesRaw) as Map<String, dynamic>;
        _earnedMilestones.clear();
        map.forEach((k, v) {
          final dt = DateTime.tryParse(v.toString());
          if (dt != null) _earnedMilestones[_canonicalMilestoneId(k)] = dt;
        });
        _touchMilestones();
      }
    }
  }

  /// Lazily loads scan index and per-scan annotations once identity is known.
  Future<void> ensureHistoryLoaded({bool throwOnStorageError = false}) {
    if (_historyLoaded) return Future<void>.value();
    final pending = _historyLoadFuture;
    if (pending != null) return pending;
    final gen = _accountGeneration;
    final op = _loadHistoryForUid(_account.uid, gen, throwOnStorageError: throwOnStorageError);
    _historyLoadFuture = op;
    op.whenComplete(() {
      if (identical(_historyLoadFuture, op)) _historyLoadFuture = null;
    });
    return op;
  }

  Future<void> _loadHistoryForUid(String uid, int generation, {bool throwOnStorageError = false}) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (generation != _accountGeneration) return;

      _scans.clear();
      _hydratedIds.clear();
      _persistedIndexSigs.clear();

      _historyEpoch = prefs.getInt(_key('food_history_epoch', uid));
      final indexRaw = prefs.getString(_key('food_scan_index', uid));
      if (indexRaw != null && indexRaw.isNotEmpty) {
        final list = jsonDecode(indexRaw) as List<dynamic>;
        for (final item in list) {
          if (item is Map<String, dynamic>) {
            try {
              final scan = FoodScanResult.fromIndexSummaryJson(item);
              if (!scan.isFixture && _scanIdPattern.hasMatch(scan.scanId)) {
                _scans.add(scan);
                _persistedIndexSigs[scan.scanId] = scan.indexSignature();
              }
            } catch (error) {
              debugPrint('Skipping corrupt saved scan index entry: $error');
            }
          }
        }
        _trimInMemoryScans();
      } else {
        // Legacy monolithic fallback: decodes full list and journal-migrates all per-scan keys before removing legacy blob (D7-012).
        final scansRaw = prefs.getString(_key('food_scans', uid));
        if (scansRaw != null && scansRaw.isNotEmpty) {
          final list = jsonDecode(scansRaw) as List<dynamic>;
          final migrated = <FoodScanResult>[];
          for (final item in list) {
            if (item is Map<String, dynamic>) {
              try {
                final scan = FoodScanResult.fromJson(item);
                if (!scan.isFixture && _scanIdPattern.hasMatch(scan.scanId)) {
                  migrated.add(scan);
                }
              } catch (error) {
                debugPrint('Skipping corrupt saved scan: $error');
              }
            }
          }
          if (generation != _accountGeneration) return;
          _scans.addAll(migrated);
          _trimInMemoryScans();
          for (final scan in _scans) {
            _hydratedIds.add(scan.scanId);
          }
          var migrationOk = true;
          for (final scan in _scans) {
            if (!await prefs.setString(_scanItemKey(uid, scan.scanId), jsonEncode(scan.toJson()))) {
              migrationOk = false;
              break;
            }
          }
          if (migrationOk && _scans.isNotEmpty) {
            final indexJson = jsonEncode(_scans.map((s) => s.toIndexSummaryJson()).toList());
            migrationOk = await prefs.setString(_key('food_scan_index', uid), indexJson);
          }
          if (migrationOk && generation == _accountGeneration) {
            for (final scan in _scans) {
              _persistedIndexSigs[scan.scanId] = scan.indexSignature();
            }
            _pendingLegacyScanMigration = false;
            await prefs.remove(_key('food_scans', uid));
          } else if (generation == _accountGeneration) {
            _pendingLegacyScanMigration = true;
          }
        }
      }

      if (generation != _accountGeneration) return;
      _annotations.clear();
      _persistedAnnIds.clear();
      final annIndexRaw = prefs.getString(_key('food_ann_index', uid));
      if (annIndexRaw != null && annIndexRaw.isNotEmpty) {
        final ids = jsonDecode(annIndexRaw) as List<dynamic>;
        for (final rawId in ids) {
          final id = rawId.toString();
          final itemRaw = prefs.getString(_annItemKey(uid, id));
          if (itemRaw == null || itemRaw.isEmpty) continue;
          try {
            final decoded = jsonDecode(itemRaw);
            if (decoded is Map<String, dynamic>) {
              _annotations[id] = FoodScanAnnotation.fromJson(decoded);
              _persistedAnnIds.add(id);
            }
          } catch (_) {}
        }
      } else {
        final annRaw = prefs.getString(_key('food_annotations', uid));
        if (annRaw != null && annRaw.isNotEmpty) {
          final decoded = jsonDecode(annRaw);
          if (decoded is Map<String, dynamic>) {
            final entries = <String, FoodScanAnnotation>{};
            decoded.forEach((k, v) {
              if (v is Map<String, dynamic>) {
                entries[k] = FoodScanAnnotation.fromJson(v);
              }
            });
            if (generation != _accountGeneration) return;
            _annotations.addAll(entries);
            // Journal-migrate every legacy annotation key before deleting legacy blob (D7-028).
            var annMigrationOk = true;
            for (final entry in entries.entries) {
              if (!await prefs.setString(_annItemKey(uid, entry.key), jsonEncode(entry.value.toJson()))) {
                annMigrationOk = false;
                break;
              }
            }
            if (annMigrationOk && entries.isNotEmpty) {
              annMigrationOk = await prefs.setString(
                _key('food_ann_index', uid),
                jsonEncode(entries.keys.toList()),
              );
            }
            if (annMigrationOk && generation == _accountGeneration) {
              _persistedAnnIds.addAll(entries.keys);
              _pendingLegacyAnnMigration = false;
              await prefs.remove(_key('food_annotations', uid));
            } else if (generation == _accountGeneration) {
              _pendingLegacyAnnMigration = true;
            }
          }
        }
      }

      _historyLoaded = true;
      _touchScans();
      _touchAnnotations();
      _evaluateMilestones();
      notifyListeners();
    } catch (e) {
      debugPrint('FoodRepository._loadHistoryForUid error: $e');
      if (throwOnStorageError) rethrow;
    }
  }

  /// Hydrates a single scan's full local detail from keyed storage when opened
  /// in Result or Compare views, returning the resolved record if cached locally.
  Future<FoodScanResult?> ensureScanDetailLoaded(String scanId) async {
    FoodScanResult? current() => _scans.where((scan) => scan.scanId == scanId).firstOrNull;
    if (_hydratedIds.contains(scanId)) return current();
    final uid = _account.uid;
    final gen = _accountGeneration;
    final historyGen = _historyGeneration;
    bool stillCurrent() => gen == _accountGeneration && historyGen == _historyGeneration;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!stillCurrent()) return null;
      final index = _scans.indexWhere((scan) => scan.scanId == scanId);
      if (index < 0) return null;
      final itemRaw = prefs.getString(_scanItemKey(uid, scanId));
      if (itemRaw == null || itemRaw.isEmpty) return _scans[index];
      final full = FoodScanResult.fromJson(jsonDecode(itemRaw) as Map<String, dynamic>);
      if (full.isSummary || full.scanId != scanId || full.revision < _scans[index].revision) {
        return _scans[index];
      }
      _scans[index] = full;
      _hydratedIds.add(scanId);
      _touchScans();
      notifyListeners();
      return full;
    } catch (e) {
      debugPrint('Failed loading cached scan detail for $scanId: $e');
      return stillCurrent() ? current() : null;
    }
  }

  /// Hydrates all cached scan records into memory (e.g. before full backup export).
  Future<void> hydrateAllDetails() async {
    await ensureHistoryLoaded();
    final pendingIds = [
      for (final scan in _scans)
        if (!_hydratedIds.contains(scan.scanId)) scan.scanId,
    ];
    if (pendingIds.isEmpty) return;
    final uid = _account.uid;
    final gen = _accountGeneration;
    final prefs = await SharedPreferences.getInstance();
    if (gen != _accountGeneration) return;
    var updated = false;
    for (var i = 0; i < _scans.length; i++) {
      final scan = _scans[i];
      if (_hydratedIds.contains(scan.scanId)) continue;
      final raw = prefs.getString(_scanItemKey(uid, scan.scanId));
      if (raw == null || raw.isEmpty) {
        _hydratedIds.add(scan.scanId);
        continue;
      }
      try {
        final full = FoodScanResult.fromJson(jsonDecode(raw) as Map<String, dynamic>);
        if (!full.isSummary && full.scanId == scan.scanId && full.revision >= scan.revision) {
          _scans[i] = full;
          _hydratedIds.add(scan.scanId);
          updated = true;
        }
      } catch (_) {}
    }
    if (updated) {
      _touchScans();
      notifyListeners();
    }
  }

  /// Full load helper preserving test and caller expectations.
  Future<void> load({bool throwOnStorageError = false}) async {
    await loadCriticalIdentity(throwOnStorageError: throwOnStorageError);
    _historyLoaded = false;
    await ensureHistoryLoaded(throwOnStorageError: throwOnStorageError);
  }

  void _persistAccountState() {
    final uid = _account.uid;
    final generation = _accountGeneration;
    final stateJson = _encodeAccountStateSnapshot(
      allergies: _allergies,
      allergiesEdited: _allergiesEdited,
      onboarded: _accountOnboarded,
      milestones: _earnedMilestones,
    );
    _queueStorage(() async {
      final prefs = await SharedPreferences.getInstance();
      if (!await prefs.setString(_key('food_account_state', uid), stateJson)) {
        throw StateError('Local device storage declined the save.');
      }
      if (generation == _accountGeneration && _storagePersistenceError != null) {
        _storagePersistenceError = null;
        notifyListeners();
      }
    }).catchError((Object _) {
      if (generation == _accountGeneration) {
        _storagePersistenceError = 'Could not save account preferences locally on this device.';
        notifyListeners();
      }
    });
  }

  /// Incrementally persists only changed/added/deleted scan items and updates the
  /// compact index only after durable disk writes succeed for the active generation (PC-018, D7-013, D7-014).
  Future<bool> _persistScansIncremental({
    Iterable<FoodScanResult> upserted = const [],
    Iterable<String> deletedIds = const [],
    bool forceIndexWrite = false,
  }) {
    final uid = _account.uid;
    final generation = _accountGeneration;
    final completingLegacyMigration = _pendingLegacyScanMigration;
    final evicted = _trimInMemoryScans();
    final toDelete = {...deletedIds, ...evicted};
    final effectiveUpserted = completingLegacyMigration ? _scans : upserted;
    final itemPayloads = <String, String>{
      for (final scan in effectiveUpserted)
        if (!scan.isSummary && !toDelete.contains(scan.scanId))
          _scanItemKey(uid, scan.scanId): jsonEncode(scan.toJson()),
    };

    final nextSigs = Map<String, String>.unmodifiable({for (final s in _scans) s.scanId: s.indexSignature()});
    final epoch = _historyEpoch;
    final summaries = List<FoodScanResult>.of(_scans);

    var durable = false;
    return _queueStorage(() async {
      if (generation != _accountGeneration) return;
      final prefs = await SharedPreferences.getInstance();
      if (generation != _accountGeneration) return;
      for (final id in toDelete) {
        await prefs.remove(_scanItemKey(uid, id));
      }
      for (final entry in itemPayloads.entries) {
        if (generation != _accountGeneration) return;
        if (!await prefs.setString(entry.key, entry.value)) {
          throw StateError('Local device storage declined the save.');
        }
      }
      final indexChanged =
          forceIndexWrite ||
          completingLegacyMigration ||
          nextSigs.length != _persistedIndexSigs.length ||
          nextSigs.entries.any((entry) => _persistedIndexSigs[entry.key] != entry.value);
      if (indexChanged) {
        final indexJson = jsonEncode(summaries.map((scan) => scan.toIndexSummaryJson()).toList());
        if (generation != _accountGeneration) return;
        if (!await prefs.setString(_key('food_scan_index', uid), indexJson)) {
          throw StateError('Local device storage declined the save.');
        }
        if (generation == _accountGeneration) {
          _persistedIndexSigs
            ..clear()
            ..addAll(nextSigs);
        }
      }
      durable = true;
      if (generation == _accountGeneration) {
        final epochKey = _key('food_history_epoch', uid);
        if (epoch != null && prefs.getInt(epochKey) != epoch && !await prefs.setInt(epochKey, epoch)) {
          throw StateError('Local device storage declined the history epoch.');
        }
        if (!completingLegacyMigration ||
            summaries.every((scan) => scan.isSummary || itemPayloads.containsKey(_scanItemKey(uid, scan.scanId)))) {
          if (!await prefs.remove(_key('food_scans', uid))) {
            throw StateError('Local device storage declined legacy cleanup.');
          }
          _pendingLegacyScanMigration = false;
        }
        if (_storagePersistenceError != null) {
          _storagePersistenceError = null;
          notifyListeners();
        }
      }
    }).then((_) => durable).catchError((Object _) {
      if (generation == _accountGeneration && _storagePersistenceError == null) {
        _storagePersistenceError = 'Could not save scan cache locally on this device.';
        notifyListeners();
      }
      return durable;
    });
  }

  /// Atomically switches active owner only after staging and hydrating its identity
  /// preferences so listeners never observe an unhydrated transition state (UF-004, D7-015).
  Future<void> setAccount(FoodAccount acc, {bool loadHistory = true}) async {
    final transition = ++_transitionSeq;
    final changed = _account.uid != acc.uid;
    if (changed) {
      _identityHydrated = false;
    }
    final prefs = await SharedPreferences.getInstance();
    if (transition != _transitionSeq) return;

    // Stage identity preferences before mutating published state or notifying listeners.
    _account = acc;
    final generation = ++_accountGeneration;
    if (changed) {
      _scans.clear();
      _annotations.clear();
      _hydratedIds.clear();
      _persistedAnnIds.clear();
      _persistedIndexSigs.clear();
      _historyLoaded = false;
      _historyLoadFuture = null;
      _pendingLegacyScanMigration = false;
      _pendingLegacyAnnMigration = false;
      advanceHistoryGeneration();
      _historyEpoch = null;
      _serverTotalScans = null;
      _serverLifetimeScans = null;
      _earnedMilestones.clear();
      _allergies = const FoodAllergies();
      _allergiesEdited = false;
      _accountOnboarded = false;
      _welcomePersistenceError = null;
      _storagePersistenceError = null;
      milestoneUnlockNotifier.value = null;
      _touchScans();
      _touchAnnotations();
      _touchMilestones();
    }
    // Use distinct persistence schema for each account state (EI-017).
    if (acc.state == AccountState.signedOut) {
      await prefs.remove('auth_user');
      await prefs.remove('food_guest_profile_${acc.uid}');
    } else if (acc.isGuest) {
      await prefs.remove('auth_user');
    }
    if (transition != _transitionSeq || generation != _accountGeneration) return;
    if (changed) {
      try {
        _loadIdentityPrefsFor(prefs, acc.uid);
      } catch (e) {
        debugPrint('Could not load account-scoped identity prefs: $e');
      }
    }
    _identityHydrated = true;
    if (!kIsWeb && Platform.isAndroid) {
      final storedMode = prefs.getString('food_analysis_engine_${acc.uid}');
      final mode = acc.isSignedOut ? 'cloud' :
          const {'local', 'cloud', 'hybrid'}.contains(storedMode)
          ? storedMode! : (acc.isLocalOnly ? 'local' : 'cloud');
      unawaited(CatalogSyncSchedule.instance.setActiveMode(mode).catchError((Object error) {
        debugPrint('Catalog schedule owner mode could not be updated: $error');
      }));
    }
    notifyListeners();
    if (!changed || !loadHistory) return;
    if (generation != _accountGeneration) return;
    try {
      await _loadHistoryForUid(acc.uid, generation);
    } catch (e) {
      debugPrint('Could not load account-scoped food data: $e');
    }
  }

  void setAllergies(FoodAllergies a, {bool edited = true}) {
    final milestoneCount = _earnedMilestones.length;
    _allergies = a;
    _allergiesEdited = edited;
    _dataRevision++;
    _evaluateMilestones();
    _persistAccountState();
    if (_earnedMilestones.length != milestoneCount || edited) {
      notifyListeners();
    } else {
      notifyListeners();
    }
  }

  bool addScan(FoodScanResult result) {
    return addScans([result]) > 0;
  }

  int addScans(Iterable<FoodScanResult> results, {bool celebrate = true, bool evaluateMilestones = true}) {
    final known = _scans.map((scan) => scan.scanId).toSet();
    final previousMilestones = _earnedMilestones.length;
    final inserted = <FoodScanResult>[];
    for (final result in results) {
      if (result.isFixture || !_scanIdPattern.hasMatch(result.scanId) || !known.add(result.scanId)) {
        continue;
      }
      _scans.insert(0, result);
      _hydratedIds.add(result.scanId);
      inserted.add(result);
    }
    if (inserted.isEmpty) return 0;
    _scans.sort((a, b) => b.scannedAt.compareTo(a.scannedAt));
    final evicted = _trimInMemoryScans();
    _touchScans();
    if (evaluateMilestones) _evaluateMilestones(celebrate: celebrate);
    _persistScansIncremental(upserted: inserted, deletedIds: evicted);
    if (_earnedMilestones.length != previousMilestones) _persistAccountState();
    notifyListeners();
    return inserted.length;
  }

  void applyServerHistoryPage(
    List<FoodScanResult> page, {
    required bool replace,
    bool hasMore = false,
    int? totalScans,
    int? lifetimeScans,
    int? historyEpoch,
  }) {
    final epochAdvanced = historyEpoch != null && _historyEpoch != null && historyEpoch > _historyEpoch!;
    if (historyEpoch != null) {
      if (_historyEpoch != null && historyEpoch < _historyEpoch!) return;
      _historyEpoch = historyEpoch;
    }
    if (totalScans != null && totalScans >= 0) _serverTotalScans = totalScans;
    if (lifetimeScans != null && lifetimeScans >= 0) _serverLifetimeScans = lifetimeScans;
    final pageIds = <String>{
      for (final scan in page)
        if (!scan.isFixture && _scanIdPattern.hasMatch(scan.scanId)) scan.scanId,
    };
    if (replace || epochAdvanced) {
      _unseenCachedRemoteScans = {
        for (final scan in _scans)
          if (!scan.isDeviceOnly) scan.scanId,
      };
    }
    _unseenCachedRemoteScans?.removeAll(pageIds);
    final missingAfterLastPage = hasMore ? null : _unseenCachedRemoteScans;
    if (!hasMore) _unseenCachedRemoteScans = null;
    DateTime? cutoff;
    if (replace && hasMore && page.isNotEmpty) {
      cutoff = page.map((s) => s.scannedAt).reduce((a, b) => a.isBefore(b) ? a : b);
    }
    final byId = <String, FoodScanResult>{};
    final deletedIds = <String>{};
    final linkedRemoteIds = <String>{
      for (final scan in _scans)
        if (scan.remoteScanId != null && scan.isDeviceOnly) scan.remoteScanId!,
    };
    for (final scan in _scans) {
      if (linkedRemoteIds.contains(scan.scanId) && !scan.isDeviceOnly) {
        deletedIds.add(scan.scanId);
        _hydratedIds.remove(scan.scanId);
        continue;
      }
      if (!scan.isDeviceOnly) {
        // First-page server refresh reconciles deletions down to cutoff (or entire cache if !hasMore) (EI-046, UF-026).
        if (epochAdvanced ||
            missingAfterLastPage?.contains(scan.scanId) == true ||
            (replace && (totalScans == 0 || (cutoff != null && scan.scannedAt.isAfter(cutoff))))) {
          if (!pageIds.contains(scan.scanId)) {
            deletedIds.add(scan.scanId);
            _hydratedIds.remove(scan.scanId);
            continue;
          }
        }
      }
      byId[scan.scanId] = scan;
    }
    final upserted = <FoodScanResult>[];
    for (final scan in page) {
      if (linkedRemoteIds.contains(scan.scanId)) continue;
      if (!scan.isFixture && _scanIdPattern.hasMatch(scan.scanId)) {
        final existing = byId[scan.scanId];
        if (existing != null && scan.revision < existing.revision) {
          continue;
        }
        // Preserve already loaded full details only when summary revision matches (D7-023),
        // and preserve owner-local panel photos across server refreshes (D7-029).
        final existingPanelImages = existing?.labelDetails?['localPanelImages'];
        if (scan.isSummary && existing != null && !existing.isSummary && scan.revision <= existing.revision) {
          final updated = existing.copyWith(isLocalImport: false, storageOrigin: 'remote');
          byId[scan.scanId] = updated;
          if (existing.isLocalImport) upserted.add(updated);
        } else {
          if (scan.isSummary && existing != null && scan.revision > existing.revision) {
            _hydratedIds.remove(scan.scanId);
          }
          Map<String, dynamic>? mergedLabelDetails = scan.labelDetails;
          if (existingPanelImages is Map && existingPanelImages.isNotEmpty) {
            final incomingPanelImages = scan.labelDetails?['localPanelImages'];
            mergedLabelDetails = {
              ...?scan.labelDetails,
              'localPanelImages': {
                ...Map<String, dynamic>.from(existingPanelImages),
                if (incomingPanelImages is Map) ...Map<String, dynamic>.from(incomingPanelImages),
              },
            };
          }
          // Server-returned records supersede any unverified local-import flag (EI-063).
          final resolved = scan.copyWith(
            isLocalImport: false,
            storageOrigin: 'remote',
            imagePath: scan.imagePath ?? existing?.imagePath,
            labelDetails: mergedLabelDetails,
          );
          byId[scan.scanId] = resolved;
          if (!resolved.isSummary) {
            _hydratedIds.add(resolved.scanId);
          }
          upserted.add(resolved);
        }
      }
    }
    final previousMilestones = _earnedMilestones.length;
    _scans
      ..clear()
      ..addAll(byId.values)
      ..sort((a, b) => b.scannedAt.compareTo(a.scannedAt));
    final evicted = _trimInMemoryScans();
    _historyLoaded = true;
    _touchScans();
    _evaluateMilestones();
    _persistScansIncremental(upserted: upserted, deletedIds: [...deletedIds, ...evicted]);
    if (_earnedMilestones.length != previousMilestones) _persistAccountState();
    notifyListeners();
  }

  void mergeHistoryDetail(FoodScanResult detail) {
    if (detail.isFixture || !_scanIdPattern.hasMatch(detail.scanId)) return;
    final index = _scans.indexWhere((s) => s.scanId == detail.scanId);
    final existing = index >= 0 ? _scans[index] : null;
    if (existing != null && detail.revision < existing.revision) {
      return;
    }
    final existingPanelImages = existing?.labelDetails?['localPanelImages'];
    Map<String, dynamic>? mergedLabelDetails = detail.labelDetails;
    if (existingPanelImages is Map && existingPanelImages.isNotEmpty) {
      final incomingPanelImages = detail.labelDetails?['localPanelImages'];
      mergedLabelDetails = {
        ...?detail.labelDetails,
        'localPanelImages': {
          ...Map<String, dynamic>.from(existingPanelImages),
          if (incomingPanelImages is Map) ...Map<String, dynamic>.from(incomingPanelImages),
        },
      };
    }
    final resolved = detail.copyWith(
      isLocalImport: false,
      storageOrigin: 'remote',
      isSummary: false,
      imagePath: detail.imagePath ?? existing?.imagePath,
      labelDetails: mergedLabelDetails,
    );
    if (index >= 0) {
      _scans[index] = resolved;
    } else {
      _scans.insert(0, resolved);
      _scans.sort((a, b) => b.scannedAt.compareTo(a.scannedAt));
    }
    _hydratedIds.add(resolved.scanId);
    final evicted = _trimInMemoryScans();
    _touchScans();
    _persistScansIncremental(upserted: [resolved], deletedIds: evicted, forceIndexWrite: true);
    notifyListeners();
  }

  Future<void> deleteScan(String scanId) {
    final uid = _account.uid;
    final generation = _accountGeneration;
    advanceHistoryGeneration();
    _scans.removeWhere((scan) => scan.scanId == scanId);
    _hydratedIds.remove(scanId);
    _annotations.remove(scanId);
    _touchScans();
    _touchAnnotations();
    final remaining = List<FoodScanResult>.of(_scans);
    notifyListeners();
    return _queueStorage(() async {
      final prefs = await SharedPreferences.getInstance();
      final nextAnnIds = Set<String>.of(_persistedAnnIds)..remove(scanId);
      if (generation != _accountGeneration) throw StateError('Account changed. Refresh History.');
      if (!await prefs.setString(
            _key('food_scan_index', uid),
            jsonEncode(remaining.map((scan) => scan.toIndexSummaryJson()).toList()),
          ) ||
          !await prefs.setString(_key('food_ann_index', uid), jsonEncode(nextAnnIds.toList())) ||
          !await prefs.remove(_scanItemKey(uid, scanId)) ||
          !await prefs.remove(_annItemKey(uid, scanId))) {
        throw StateError('Could not finish deleting the local scan.');
      }
      if (generation != _accountGeneration) return;
      _persistedIndexSigs
        ..clear()
        ..addEntries(remaining.map((scan) => MapEntry(scan.scanId, scan.indexSignature())));
      _persistedAnnIds.remove(scanId);
    });
  }

  void _persistAnnotationFor(String scanId) {
    final uid = _account.uid;
    final generation = _accountGeneration;
    final ann = _annotations[scanId];
    final completingLegacyAnn = _pendingLegacyAnnMigration;
    final itemJson = ann == null ? null : jsonEncode(ann.toJson());
    final allAnnPayloads = completingLegacyAnn
        ? <String, String>{
            for (final entry in _annotations.entries) _annItemKey(uid, entry.key): jsonEncode(entry.value.toJson()),
          }
        : const <String, String>{};
    _queueStorage(() async {
      if (generation != _accountGeneration) return;
      final prefs = await SharedPreferences.getInstance();
      if (generation != _accountGeneration) return;
      final nextIds = Set<String>.of(_persistedAnnIds);
      final bool indexChanged;
      if (completingLegacyAnn) {
        for (final entry in allAnnPayloads.entries) {
          if (!await prefs.setString(entry.key, entry.value)) {
            throw StateError('Local device storage declined the save.');
          }
        }
        nextIds
          ..clear()
          ..addAll(_annotations.keys);
        indexChanged = true;
      } else {
        indexChanged = itemJson != null ? nextIds.add(scanId) : nextIds.remove(scanId);
      }
      final indexJson = indexChanged ? jsonEncode(nextIds.toList()) : null;
      if (itemJson == null) {
        await prefs.remove(_annItemKey(uid, scanId));
      } else if (!completingLegacyAnn) {
        if (!await prefs.setString(_annItemKey(uid, scanId), itemJson)) {
          throw StateError('Local device storage declined the save.');
        }
      }
      if (indexJson != null) {
        if (generation != _accountGeneration) return;
        if (!await prefs.setString(_key('food_ann_index', uid), indexJson)) {
          throw StateError('Local device storage declined the save.');
        }
      }
      if (completingLegacyAnn && generation == _accountGeneration) {
        await prefs.remove(_key('food_annotations', uid));
        _pendingLegacyAnnMigration = false;
      }
      if (generation == _accountGeneration) {
        _persistedAnnIds
          ..clear()
          ..addAll(nextIds);
        if (_storagePersistenceError != null) {
          _storagePersistenceError = null;
          notifyListeners();
        }
      }
    }).catchError((Object _) {
      if (generation == _accountGeneration && _storagePersistenceError == null) {
        _storagePersistenceError = 'Could not save annotations locally on this device.';
        notifyListeners();
      }
    });
  }

  void toggleFavorite(String scanId) {
    final current = annotationFor(scanId);
    _annotations[scanId] = current.copyWith(isFavorite: !current.isFavorite, updatedAt: DateTime.now());
    _touchAnnotations();
    _persistAnnotationFor(scanId);
    notifyListeners();
  }

  void saveUserNote(String scanId, String note) {
    final current = annotationFor(scanId);
    _annotations[scanId] = current.copyWith(userNote: note.trim(), updatedAt: DateTime.now());
    _touchAnnotations();
    _persistAnnotationFor(scanId);
    notifyListeners();
  }

  void saveManualCorrection(
    FoodScanResult original, {
    String? productName,
    String? brand,
    String? ingredientsRaw,
    String? servingSize,
  }) {
    final current = annotationFor(original.scanId);
    final nextHistory = List<Map<String, dynamic>>.of(current.correctionHistory);
    final now = DateTime.now().toIso8601String();
    void record(String field, String? prev, String? next) {
      if ((prev ?? '') != (next ?? '')) {
        nextHistory.insert(0, {'field': field, 'from': prev ?? '', 'to': next ?? '', 'at': now});
      }
    }

    final cleanName = productName?.trim();
    final cleanBrand = brand?.trim();
    final cleanIng = ingredientsRaw?.trim();
    final cleanServing = servingSize?.trim();
    record('productName', current.correctedProductName ?? original.productName, cleanName);
    record('brand', current.correctedBrand ?? original.normalizedBrand, cleanBrand);
    record('ingredients', current.correctedIngredientsRaw ?? original.ingredients.join(', '), cleanIng);
    record('servingSize', current.correctedServingSize ?? original.servingSizeLabel, cleanServing);

    _annotations[original.scanId] = current.copyWith(
      correctedProductName: (cleanName == null || cleanName.isEmpty || cleanName == original.productName)
          ? null
          : cleanName,
      clearProductName: cleanName == null || cleanName.isEmpty || cleanName == original.productName,
      correctedBrand: (cleanBrand == null || cleanBrand.isEmpty || cleanBrand == original.normalizedBrand)
          ? null
          : cleanBrand,
      clearBrand: cleanBrand == null || cleanBrand.isEmpty || cleanBrand == original.normalizedBrand,
      correctedIngredientsRaw:
          (cleanIng == null || cleanIng.isEmpty || cleanIng == original.ingredients.join(', '))
          ? null
          : cleanIng,
      clearIngredients: cleanIng == null || cleanIng.isEmpty || cleanIng == original.ingredients.join(', '),
      correctedServingSize:
          (cleanServing == null || cleanServing.isEmpty || cleanServing == original.servingSizeLabel)
          ? null
          : cleanServing,
      clearServingSize:
          cleanServing == null || cleanServing.isEmpty || cleanServing == original.servingSizeLabel,
      correctionHistory: nextHistory.take(30).toList(),
      updatedAt: DateTime.now(),
    );
    _touchAnnotations();
    _persistAnnotationFor(original.scanId);
    notifyListeners();
  }

  void revertManualCorrections(String scanId) {
    final current = annotationFor(scanId);
    if (!current.hasCorrections) return;
    final nextHistory = [
      {'field': 'all', 'from': 'edited', 'to': 'original', 'at': DateTime.now().toIso8601String()},
      ...current.correctionHistory,
    ];
    _annotations[scanId] = current.copyWith(
      clearProductName: true,
      clearBrand: true,
      clearIngredients: true,
      clearServingSize: true,
      correctionHistory: nextHistory.take(30).toList(),
      updatedAt: DateTime.now(),
    );
    _touchAnnotations();
    _persistAnnotationFor(scanId);
    notifyListeners();
  }

  /// Clears only reproducible local scan cache files/index while preserving authored
  /// annotations (notes, favorites, manual corrections) and server count metadata (UF-025, D7-028).
  Future<void> clearLocalCache() async {
    advanceHistoryGeneration();
    final uid = _account.uid;
    final generation = _accountGeneration;
    final scanIdsToDrop = [
      for (final s in _scans)
        if (!s.isDeviceOnly) s.scanId,
    ];
    _scans.removeWhere((s) => !s.isDeviceOnly);
    for (final id in scanIdsToDrop) {
      _hydratedIds.remove(id);
    }
    _touchScans();
    notifyListeners();
    final remainingSigs = Map<String, String>.unmodifiable({
      for (final s in _scans) s.scanId: s.indexSignature(),
    });
    final remainingIndexJson = _scans.isEmpty
        ? null
        : jsonEncode(_scans.map((s) => s.toIndexSummaryJson()).toList());
    await _queueStorage(() async {
      if (generation != _accountGeneration) return;
      final prefs = await SharedPreferences.getInstance();
      if (generation != _accountGeneration) return;
      final itemPrefix = 'food_scan_item_${uid}_';
      final retainedIds = {for (final s in _scans) s.scanId};
      final allCacheKeysToDrop = <String>{
        for (final id in scanIdsToDrop) _scanItemKey(uid, id),
        for (final k in prefs.getKeys())
          if (k.startsWith(itemPrefix) && !retainedIds.contains(k.substring(itemPrefix.length))) k,
      };
      for (final key in allCacheKeysToDrop) {
        if (!await prefs.remove(key)) {
          throw StateError('Could not remove cached scan key $key.');
        }
      }
      if (remainingIndexJson == null) {
        if (!await prefs.remove(_key('food_scan_index', uid))) {
          throw StateError('Could not clear scan index.');
        }
      } else {
        if (!await prefs.setString(_key('food_scan_index', uid), remainingIndexJson)) {
          throw StateError('Could not update scan index.');
        }
      }
      await prefs.remove(_key('food_scans', uid));
      if (generation == _accountGeneration) {
        _persistedIndexSigs
          ..clear()
          ..addAll(remainingSigs);
      }
    });
  }

  /// Removes all server-synced history cache & associated server scan annotations after verified bulk server delete (UF-020, UF-023).
  Future<void> clearServerHistoryLocal({int? historyEpoch, int? totalScans}) async {
    advanceHistoryGeneration();
    if (historyEpoch != null) _historyEpoch = historyEpoch;
    _serverTotalScans = totalScans ?? 0;
    final uid = _account.uid;
    final generation = _accountGeneration;
    final removedIds = <String>{
      for (final s in _scans)
        if (!s.isDeviceOnly) s.scanId,
    };
    _scans.removeWhere((s) => !s.isDeviceOnly);
    final detached = <FoodScanResult>[];
    for (var i = 0; i < _scans.length; i++) {
      final scan = _scans[i];
      if (scan.remoteScanId == null) continue;
      final local = scan.copyWith(clearRemoteScanId: true);
      _scans[i] = local;
      detached.add(local);
    }
    for (final id in removedIds) {
      _hydratedIds.remove(id);
      _annotations.remove(id);
    }
    _touchScans();
    _touchAnnotations();
    notifyListeners();
    final remainingSigs = Map<String, String>.unmodifiable({
      for (final s in _scans) s.scanId: s.indexSignature(),
    });
    final remainingIndexJson = jsonEncode(_scans.map((scan) => scan.toIndexSummaryJson()).toList());
    final remainingAnnIds = Set<String>.of(_annotations.keys);
    await _queueStorage(() async {
      if (generation != _accountGeneration) return;
      final prefs = await SharedPreferences.getInstance();
      if (generation != _accountGeneration) return;
      final itemPrefix = 'food_scan_item_${uid}_';
      final retainedIds = {for (final s in _scans) s.scanId};
      final allScanKeys = <String>{
        for (final id in removedIds) _scanItemKey(uid, id),
        for (final k in prefs.getKeys())
          if (k.startsWith(itemPrefix) && !retainedIds.contains(k.substring(itemPrefix.length))) k,
      };
      for (final k in allScanKeys) {
        await prefs.remove(k);
      }
      for (final id in removedIds) {
        await prefs.remove(_annItemKey(uid, id));
      }
      for (final scan in detached) {
        if (!await prefs.setString(_scanItemKey(uid, scan.scanId), jsonEncode(scan.toJson()))) {
          throw StateError('Could not preserve linked local scan evidence.');
        }
      }
      if (!await prefs.setString(_key('food_scan_index', uid), remainingIndexJson) ||
          !await prefs.setString(_key('food_ann_index', uid), jsonEncode(remainingAnnIds.toList())) ||
          !await prefs.remove(_key('food_scans', uid))) {
        throw StateError('Local device storage declined the history clear.');
      }
      if (historyEpoch != null && !await prefs.setInt(_key('food_history_epoch', uid), historyEpoch)) {
        throw StateError('Local device storage declined the history epoch.');
      }
      if (generation == _accountGeneration) {
        _persistedIndexSigs
          ..clear()
          ..addAll(remainingSigs);
        _persistedAnnIds
          ..clear()
          ..addAll(remainingAnnIds);
      }
    });
  }

  /// Deletes only the active explicit local profile's scans and annotations.
  /// Catalog files, allergies, onboarding, and other owners are untouched.
  Future<void> clearLocalProfileHistory({
    required String expectedUid,
    required int expectedGeneration,
  }) async {
    if (!_account.isLocalOnly || _account.uid != expectedUid ||
        _accountGeneration != expectedGeneration) {
      throw StateError('The local profile changed. Refresh History.');
    }
    final prefs = await SharedPreferences.getInstance();
    await _queueStorage(() async {
      if (_account.uid != expectedUid || _accountGeneration != expectedGeneration) {
        throw StateError('The local profile changed. Refresh History.');
      }
      final itemPrefix = 'food_scan_item_${expectedUid}_';
      final annotationPrefix = 'food_ann_${expectedUid}_';
      final ownedKeys = prefs.getKeys().where((key) =>
          key.startsWith(itemPrefix) || key.startsWith(annotationPrefix)).toList();
      for (final key in ownedKeys) {
        if (!await prefs.remove(key)) {
          throw StateError('Could not delete local scan data.');
        }
      }
      if (!await prefs.setString(_key('food_scan_index', expectedUid), '[]') ||
          !await prefs.setString(_key('food_ann_index', expectedUid), '[]') ||
          !await prefs.remove(_key('food_scans', expectedUid)) ||
          !await prefs.remove(_key('food_annotations', expectedUid))) {
        throw StateError('Could not clear local scan history.');
      }
    });
    if (_account.uid != expectedUid || _accountGeneration != expectedGeneration) return;
    advanceHistoryGeneration();
    _scans.clear();
    _annotations.clear();
    _hydratedIds.clear();
    _persistedIndexSigs.clear();
    _persistedAnnIds.clear();
    _touchScans();
    _touchAnnotations();
    notifyListeners();
  }

  /// Purges only the captured [targetUid]'s durable storage without disturbing other UIDs (AUD-002).
  Future<void> purgeUid(String targetUid) async {
    if (targetUid.isEmpty || targetUid == 'signed-out') return;
    if (_account.uid == targetUid) {
      _accountGeneration++;
      advanceHistoryGeneration();
      _scans.clear();
      _annotations.clear();
      _hydratedIds.clear();
      _persistedAnnIds.clear();
      _persistedIndexSigs.clear();
      _historyLoaded = false;
      _historyLoadFuture = null;
      _historyEpoch = null;
      _serverTotalScans = null;
      _serverLifetimeScans = null;
      _earnedMilestones.clear();
      _allergies = const FoodAllergies();
      _allergiesEdited = false;
      _accountOnboarded = false;
      _welcomePersistenceError = null;
      _storagePersistenceError = null;
      milestoneUnlockNotifier.value = null;
      _touchScans();
      _touchAnnotations();
      _touchMilestones();
      notifyListeners();
    }
    await _queueStorage(() async {
      final prefs = await SharedPreferences.getInstance();
      final itemPrefix = 'food_scan_item_${targetUid}_';
      final annPrefix = 'food_ann_${targetUid}_';
      final dynamicKeys = prefs
          .getKeys()
          .where(
            (key) =>
                (key.startsWith(itemPrefix) && _scanIdPattern.hasMatch(key.substring(itemPrefix.length))) ||
                (key.startsWith(annPrefix) && _scanIdPattern.hasMatch(key.substring(annPrefix.length))),
          )
          .toList();
      for (final key in [
        _key('food_account_state', targetUid),
        _key('food_scans', targetUid),
        _key('food_scan_index', targetUid),
        _key('food_history_epoch', targetUid),
        _key('food_annotations', targetUid),
        _key('food_ann_index', targetUid),
        _key('food_milestones', targetUid),
        _key('food_allergies', targetUid),
        _key('food_allergies_edited', targetUid),
        _key('food_onboarded', targetUid),
        _key('food_guest_profile', targetUid),
        ...dynamicKeys,
      ]) {
        if (!await prefs.remove(key)) throw StateError('Could not clear local food data for $targetUid.');
      }
    });
  }

  Future<void> reset() async {
    final uid = _account.uid;
    _transitionSeq++;
    _accountGeneration++;
    _identityHydrated = true;
    _pendingLegacyScanMigration = false;
    _pendingLegacyAnnMigration = false;
    advanceHistoryGeneration();
    _scans.clear();
    _annotations.clear();
    _hydratedIds.clear();
    _persistedAnnIds.clear();
    _persistedIndexSigs.clear();
    _historyLoaded = false;
    _historyLoadFuture = null;
    _historyEpoch = null;
    _serverTotalScans = null;
    _serverLifetimeScans = null;
    _earnedMilestones.clear();
    _allergies = const FoodAllergies();
    _allergiesEdited = false;
    _account = FoodAccount.defaultGuest;
    _accountOnboarded = false;
    _welcomePersistenceError = null;
    _storagePersistenceError = null;
    _touchScans();
    _touchAnnotations();
    _touchMilestones();
    notifyListeners();
    await _queueStorage(() async {
      final prefs = await SharedPreferences.getInstance();
      final itemPrefix = 'food_scan_item_${uid}_';
      final annPrefix = 'food_ann_${uid}_';
      final dynamicKeys = prefs
          .getKeys()
          .where(
            (key) =>
                (key.startsWith(itemPrefix) && _scanIdPattern.hasMatch(key.substring(itemPrefix.length))) ||
                (key.startsWith(annPrefix) && _scanIdPattern.hasMatch(key.substring(annPrefix.length))),
          )
          .toList();
      for (final key in [
        _key('food_account_state', uid),
        _key('food_scans', uid),
        _key('food_scan_index', uid),
        _key('food_history_epoch', uid),
        _key('food_annotations', uid),
        _key('food_ann_index', uid),
        _key('food_milestones', uid),
        _key('food_allergies', uid),
        _key('food_allergies_edited', uid),
        _key('food_onboarded', uid),
        _key('food_guest_profile', uid),
        ...dynamicKeys,
        'food_scans',
        'food_milestones',
        'food_allergies',
        'auth_user',
      ]) {
        if (!await prefs.remove(key)) throw StateError('Could not clear local food data.');
      }
    });
  }

  /// Atomically adopts local guest scans, allergies, milestones, and onboarding state
  /// onto a newly provisioned same-device Firebase guest UID (EI-001).
  Future<void> adoptLocalGuest({
    required FoodAccount account,
    required List<FoodScanResult> scans,
    required Map<String, DateTime> milestones,
    required FoodAllergies allergies,
    required bool allergiesEdited,
    required bool onboarded,
  }) async {
    await setAccount(account);
    final known = _scans.map((s) => s.scanId).toSet();
    for (final scan in scans) {
      if (!scan.isFixture && _scanIdPattern.hasMatch(scan.scanId) && known.add(scan.scanId)) {
        _scans.add(scan);
        _hydratedIds.add(scan.scanId);
      }
    }
    _scans.sort((a, b) => b.scannedAt.compareTo(a.scannedAt));
    milestones.forEach((id, date) {
      final canonical = _canonicalMilestoneId(id);
      _earnedMilestones.putIfAbsent(canonical, () => date);
    });
    if (_allergies.items.isEmpty && allergies.items.isNotEmpty) {
      _allergies = allergies;
      _allergiesEdited = allergiesEdited;
    }
    if (onboarded) _accountOnboarded = true;
    _historyLoaded = true;
    _touchScans();
    _touchMilestones();
    _evaluateMilestones();
    await persistLocalSnapshot();
    notifyListeners();
  }

  Future<void> markAccountOnboarded() async {
    if (_account.state == AccountState.signedOut) return;
    _accountOnboarded = true;
    _dataRevision++;
    notifyListeners();
    final uid = _account.uid;
    final stateJson = _encodeAccountStateSnapshot(
      allergies: _allergies,
      allergiesEdited: _allergiesEdited,
      onboarded: _accountOnboarded,
      milestones: _earnedMilestones,
    );
    await _queueStorage(() async {
      final prefs = await SharedPreferences.getInstance();
      if (!await prefs.setString(_key('food_account_state', uid), stateJson)) {
        throw StateError('Could not save onboarding state.');
      }
    });
  }

  Future<bool> retryPendingWelcome() async {
    if (_welcomePersistenceError == null) return true;
    try {
      await markWelcome();
      return true;
    } catch (_) {
      return false;
    }
  }

  List<FoodMilestone> getMilestones() {
    if (_milestonesCache != null && _milestonesCacheVersion == _milestonesVersion) {
      return _milestonesCache!;
    }
    _milestonesCache = List.unmodifiable(
      FoodMilestone.catalog.map((m) {
        final earned = _earnedMilestones.containsKey(m.id);
        return m.copyWith(isEarned: earned, earnedAt: earned ? _earnedMilestones[m.id] : null);
      }),
    );
    _milestonesCacheVersion = _milestonesVersion;
    return _milestonesCache!;
  }

  Future<void> markWelcome({bool celebrate = true}) async {
    if (_account.state == AccountState.signedOut) return;
    if (_earnedMilestones.containsKey('welcome') && _welcomePersistenceError == null) return;
    _welcomePersistenceError = null;
    final earnedAt = _earnedMilestones['welcome'] ?? DateTime.now();
    _earnedMilestones['welcome'] = earnedAt;
    _touchMilestones();
    if (celebrate) _emitCelebration('welcome', earnedAt);
    notifyListeners();
    final uid = _account.uid;
    final stateJson = _encodeAccountStateSnapshot(
      allergies: _allergies,
      allergiesEdited: _allergiesEdited,
      onboarded: _accountOnboarded,
      milestones: _earnedMilestones,
    );
    try {
      await _queueStorage(() async {
        final prefs = await SharedPreferences.getInstance();
        if (!await prefs.setString(_key('food_account_state', uid), stateJson)) {
          throw StateError('Could not save Welcome achievement.');
        }
      });
    } catch (error) {
      _welcomePersistenceError = error;
      if (_account.uid == uid && _earnedMilestones['welcome'] == earnedAt) {
        _earnedMilestones.remove('welcome');
        _touchMilestones();
        notifyListeners();
      }
      rethrow;
    }
  }

  void _emitCelebration(String id, DateTime earnedAt) {
    final item = FoodMilestone.catalog.where((m) => m.id == id).firstOrNull;
    if (item != null) {
      milestoneUnlockNotifier.value = item.copyWith(isEarned: true, earnedAt: earnedAt);
    }
  }

  void _evaluateMilestones({bool celebrate = false}) {
    final now = DateTime.now();
    // Imported backup scans cannot unlock verified scan milestones until server-reconciled (EI-063).
    final verifiedChronological = _scans.where((s) => !s.isDeviceOnly).toList()
      ..sort((a, b) => a.scannedAt.compareTo(b.scannedAt));
    if (verifiedChronological.isNotEmpty && !_earnedMilestones.containsKey('first_scan')) {
      final at = verifiedChronological.first.scannedAt;
      _earnedMilestones['first_scan'] = at;
      _touchMilestones();
      if (celebrate) _emitCelebration('first_scan', at);
    }
    final additiveScans = verifiedChronological.where((s) => s.effectiveHasAdditives);
    if (additiveScans.isNotEmpty && !_earnedMilestones.containsKey('additive_detective')) {
      final at = additiveScans.first.scannedAt;
      _earnedMilestones['additive_detective'] = at;
      _touchMilestones();
      if (celebrate) _emitCelebration('additive_detective', at);
    }
    final lifetimeCount = _serverLifetimeScans ?? _serverTotalScans ?? verifiedChronological.length;
    if (lifetimeCount >= 5 && !_earnedMilestones.containsKey('label_master')) {
      final at = verifiedChronological.length >= 5 ? verifiedChronological[4].scannedAt : now;
      _earnedMilestones['label_master'] = at;
      _touchMilestones();
      if (celebrate) _emitCelebration('label_master', at);
    }
  }

  /// Merges canonical cloud achievement timestamps (earliest timestamp wins) (EI-022).
  void applyServerMilestones(Map<String, DateTime> serverMilestones) {
    var changed = false;
    final supported = FoodMilestone.catalog.map((m) => m.id).toSet();
    serverMilestones.forEach((rawId, remoteDate) {
      final id = _canonicalMilestoneId(rawId);
      if (!supported.contains(id)) return;
      final current = _earnedMilestones[id];
      if (current == null || remoteDate.isBefore(current)) {
        _earnedMilestones[id] = remoteDate;
        changed = true;
      }
    });
    if (changed) {
      _touchMilestones();
      _persistAccountState();
      notifyListeners();
    }
  }

  /// Captures an in-memory snapshot for rollback when atomic backup persistence fails (EI-062).
  ({
    List<FoodScanResult> scans,
    Map<String, DateTime> milestones,
    FoodAllergies allergies,
    bool allergiesEdited,
  })
  captureInMemorySnapshot() => (
    scans: List<FoodScanResult>.of(_scans),
    milestones: Map<String, DateTime>.of(_earnedMilestones),
    allergies: _allergies,
    allergiesEdited: _allergiesEdited,
  );

  void restoreInMemorySnapshot(
    ({
      List<FoodScanResult> scans,
      Map<String, DateTime> milestones,
      FoodAllergies allergies,
      bool allergiesEdited,
    })
    snapshot,
  ) {
    _scans
      ..clear()
      ..addAll(snapshot.scans);
    _earnedMilestones
      ..clear()
      ..addAll(snapshot.milestones);
    _allergies = snapshot.allergies;
    _allergiesEdited = snapshot.allergiesEdited;
    _touchScans();
    _touchMilestones();
    notifyListeners();
  }

  /// Stages validated backup changes in memory prior to durable persistence (EI-023, EI-062, EI-063).
  void stageBackupRestore({
    required FoodAllergies allergies,
    required List<FoodScanResult> importedScans,
    required Map<String, DateTime> milestones,
  }) {
    _allergies = allergies;
    _allergiesEdited = true;
    final known = _scans.map((s) => s.scanId).toSet();
    for (final scan in importedScans) {
      if (!scan.isFixture && _scanIdPattern.hasMatch(scan.scanId) && known.add(scan.scanId)) {
        _scans.insert(0, scan.copyWith(isLocalImport: true, storageOrigin: 'imported'));
        _hydratedIds.add(scan.scanId);
      }
    }
    milestones.forEach((id, date) => _earnedMilestones[_canonicalMilestoneId(id)] = date);
    _historyLoaded = true;
    _touchScans();
    _touchMilestones();
    notifyListeners();
  }

  /// Restores milestones from backup without triggering evaluation (EI-023).
  void restoreMilestonesFromBackup(Map<String, DateTime> milestones) {
    milestones.forEach((id, date) => _earnedMilestones[_canonicalMilestoneId(id)] = date);
    _touchMilestones();
    _persistAccountState();
    notifyListeners();
  }
}
