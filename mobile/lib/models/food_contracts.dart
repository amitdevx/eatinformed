import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../l10n/app_localizations.dart';

/// Account view state for food scanner users.
enum AccountState { restoring, signedOut, guest, preparing, signedIn, expired, offline, error }

class FoodAccount {
  const FoodAccount({
    required this.uid,
    required this.isGuest,
    this.name = 'Shopper',
    this.email = '',
    this.handle = 'shopper',
    this.photoUrl = '',
    this.isVerified = false,
    this.state = AccountState.guest,
  });

  final String uid;
  final bool isGuest;
  final String name;
  final String email;
  final String handle;
  final String photoUrl;
  final bool isVerified;
  final AccountState state;

  FoodAccount copyWith({
    String? uid,
    bool? isGuest,
    String? name,
    String? email,
    String? handle,
    String? photoUrl,
    bool? isVerified,
    AccountState? state,
  }) {
    return FoodAccount(
      uid: uid ?? this.uid,
      isGuest: isGuest ?? this.isGuest,
      name: name ?? this.name,
      email: email ?? this.email,
      handle: handle ?? this.handle,
      photoUrl: photoUrl ?? this.photoUrl,
      isVerified: isVerified ?? this.isVerified,
      state: state ?? this.state,
    );
  }

  /// Returns true if the account is a guest or signed-out (not eligible for achievements).
  bool get isGuestOrSignedOut => isGuest || state == AccountState.signedOut;

  Map<String, dynamic> toJson() => {
    'uid': uid,
    'isGuest': isGuest,
    'name': name,
    'email': email,
    'handle': handle,
    'photoUrl': photoUrl,
    'isVerified': isVerified,
    'state': state.name,
  };

  factory FoodAccount.fromJson(Map<String, dynamic> j) => FoodAccount(
    uid: j['uid'] as String? ?? 'guest-local',
    isGuest: j['isGuest'] as bool? ?? true,
    name: j['name'] as String? ?? 'Shopper',
    email: j['email'] as String? ?? '',
    handle: j['handle'] as String? ?? 'shopper',
    photoUrl: j['photoUrl'] as String? ?? '',
    isVerified: j['isVerified'] as bool? ?? false,
    state: AccountState.values.firstWhere((s) => s.name == j['state'], orElse: () => AccountState.guest),
  );

  static const FoodAccount defaultGuest = FoodAccount(
    uid: 'guest-local',
    isGuest: true,
    name: 'Shopper',
    handle: 'shopper',
    state: AccountState.guest,
  );

  static const FoodAccount signedOut = FoodAccount(
    uid: 'signed-out',
    isGuest: false,
    name: 'Shopper',
    state: AccountState.signedOut,
  );
}

/// Normalized allergy list bounded by server profile contract (max 20 entries, max 40 chars each).
class FoodAllergies {
  const FoodAllergies({this.items = const []});

  final List<String> items;

  static const List<String> commonAllergens = [
    'Milk',
    'Eggs',
    'Peanuts',
    'Tree Nuts',
    'Wheat',
    'Soy',
    'Fish',
    'Shellfish',
    'Sesame',
    'Gluten',
    'Sulfites',
    'Mustard',
    'Celery',
  ];

  static List<String> normalize(Iterable<String> raw) {
    final seen = <String>{};
    final result = <String>[];
    for (final item in raw) {
      final trimmed = item.trim();
      if (trimmed.isEmpty) continue;
      final capped = trimmed.length > 40 ? trimmed.substring(0, 40) : trimmed;
      final lower = capped.toLowerCase();
      if (!seen.contains(lower)) {
        seen.add(lower);
        result.add(capped);
        if (result.length >= 20) break;
      }
    }
    return result;
  }

  FoodAllergies withAdded(String allergen) {
    final list = List<String>.from(items)..add(allergen);
    return FoodAllergies(items: normalize(list));
  }

  FoodAllergies withRemoved(String allergen) {
    final target = allergen.trim().toLowerCase();
    final list = items.where((e) => e.trim().toLowerCase() != target).toList();
    return FoodAllergies(items: list);
  }

  Map<String, dynamic> toJson() => {'items': items};

  factory FoodAllergies.fromJson(Map<String, dynamic> j) {
    final raw = (j['items'] as List<dynamic>?)?.map((e) => e.toString()) ?? [];
    return FoodAllergies(items: normalize(raw));
  }
}

/// Structured label nutrition entry retaining declared measurement bases (EI-055).
class FoodNutritionRow {
  const FoodNutritionRow({
    required this.nutrient,
    this.perServing,
    this.per100g,
    this.per100mL,
  });

  final String nutrient;
  final String? perServing;
  final String? per100g;
  final String? per100mL;

  Map<String, dynamic> toJson() => {
    'nutrient': nutrient,
    if (perServing != null) 'perServing': perServing,
    if (per100g != null) 'per100g': per100g,
    if (per100mL != null) 'per100mL': per100mL,
  };

  factory FoodNutritionRow.fromJson(Map<String, dynamic> j) => FoodNutritionRow(
    nutrient: j['nutrient']?.toString() ?? '',
    perServing: j['perServing']?.toString(),
    per100g: j['per100g']?.toString(),
    per100mL: j['per100mL']?.toString(),
  );
}

/// Presentation model for food label scan analysis.
class FoodScanResult {
  const FoodScanResult({
    required this.scanId,
    required this.productName,
    this.brand,
    this.ingredients = const [],
    this.additives = const [],
    this.warnings = const [],
    this.containsStatements = const [],
    this.mayContainStatements = const [],
    this.allergenEvidenceStatus = 'not_assessed',
    this.nutrition = const {},
    this.structuredNutrition = const [],
    this.servingSizeLabel,
    this.novaGroup,
    this.healthRating,
    this.ratingValue,
    this.isFixture = false,
    this.isLocalImport = false,
    this.isSummary = false,
    this.summaryIngredientCount,
    this.summaryWarningCount,
    this.summaryHasAdditives,
    required this.scannedAt,
    this.imagePath,
  });

  final String scanId;
  final String productName;
  final String? brand;
  final List<String> ingredients;
  final List<String> additives;
  final List<String> warnings;
  final List<String> containsStatements;
  final List<String> mayContainStatements;
  final String allergenEvidenceStatus;
  final Map<String, String> nutrition;
  final List<FoodNutritionRow> structuredNutrition;
  final String? servingSizeLabel;
  final int? novaGroup; // 1 to 4
  final String? healthRating; // e.g. '4.2/5'
  final double? ratingValue;
  final bool isFixture;
  final bool isLocalImport;
  final bool isSummary;
  final int? summaryIngredientCount;
  final int? summaryWarningCount;
  final bool? summaryHasAdditives;
  final DateTime scannedAt;
  final String? imagePath;

  String? get normalizedBrand {
    final trimmed = brand?.trim();
    return (trimmed == null || trimmed.isEmpty) ? null : trimmed;
  }

  int get effectiveIngredientCount => ingredients.isNotEmpty ? ingredients.length : (summaryIngredientCount ?? 0);
  int get effectiveWarningCount => warnings.isNotEmpty ? warnings.length : (summaryWarningCount ?? 0);
  bool get effectiveHasAdditives => additives.isNotEmpty || summaryHasAdditives == true;

  FoodScanResult copyWith({
    String? scanId,
    String? productName,
    String? brand,
    List<String>? ingredients,
    List<String>? additives,
    List<String>? warnings,
    List<String>? containsStatements,
    List<String>? mayContainStatements,
    String? allergenEvidenceStatus,
    Map<String, String>? nutrition,
    List<FoodNutritionRow>? structuredNutrition,
    String? servingSizeLabel,
    int? novaGroup,
    String? healthRating,
    double? ratingValue,
    bool? isFixture,
    bool? isLocalImport,
    bool? isSummary,
    int? summaryIngredientCount,
    int? summaryWarningCount,
    bool? summaryHasAdditives,
    DateTime? scannedAt,
    String? imagePath,
  }) => FoodScanResult(
    scanId: scanId ?? this.scanId,
    productName: productName ?? this.productName,
    brand: brand ?? this.brand,
    ingredients: ingredients ?? this.ingredients,
    additives: additives ?? this.additives,
    warnings: warnings ?? this.warnings,
    containsStatements: containsStatements ?? this.containsStatements,
    mayContainStatements: mayContainStatements ?? this.mayContainStatements,
    allergenEvidenceStatus: allergenEvidenceStatus ?? this.allergenEvidenceStatus,
    nutrition: nutrition ?? this.nutrition,
    structuredNutrition: structuredNutrition ?? this.structuredNutrition,
    servingSizeLabel: servingSizeLabel ?? this.servingSizeLabel,
    novaGroup: novaGroup ?? this.novaGroup,
    healthRating: healthRating ?? this.healthRating,
    ratingValue: ratingValue ?? this.ratingValue,
    isFixture: isFixture ?? this.isFixture,
    isLocalImport: isLocalImport ?? this.isLocalImport,
    isSummary: isSummary ?? this.isSummary,
    summaryIngredientCount: summaryIngredientCount ?? this.summaryIngredientCount,
    summaryWarningCount: summaryWarningCount ?? this.summaryWarningCount,
    summaryHasAdditives: summaryHasAdditives ?? this.summaryHasAdditives,
    scannedAt: scannedAt ?? this.scannedAt,
    imagePath: imagePath ?? this.imagePath,
  );

  Map<String, dynamic> toJson() => {
    'scanId': scanId,
    'productName': productName,
    if (normalizedBrand != null) 'brand': normalizedBrand,
    'ingredients': ingredients,
    'additives': additives,
    'warnings': warnings,
    'allergenEvidence': {
      'containsStatements': containsStatements,
      'mayContainStatements': mayContainStatements,
      'status': allergenEvidenceStatus,
    },
    'nutrition': nutrition,
    if (structuredNutrition.isNotEmpty)
      'structuredNutrition': structuredNutrition.map((row) => row.toJson()).toList(),
    if (servingSizeLabel != null) 'servingSizeLabel': servingSizeLabel,
    if (novaGroup != null) 'novaGroup': novaGroup,
    if (healthRating != null) 'healthRating': healthRating,
    if (ratingValue != null) 'ratingValue': ratingValue,
    'isFixture': isFixture,
    if (isLocalImport) 'isLocalImport': true,
    if (isSummary) 'isSummary': true,
    if (isSummary && summaryIngredientCount != null) 'summaryIngredientCount': summaryIngredientCount,
    if (isSummary && summaryWarningCount != null) 'summaryWarningCount': summaryWarningCount,
    if (isSummary && summaryHasAdditives != null) 'summaryHasAdditives': summaryHasAdditives,
    'scannedAt': scannedAt.toIso8601String(),
    if (imagePath != null) 'imagePath': imagePath,
  };

  factory FoodScanResult.fromJson(Map<String, dynamic> j) {
    final scanId = j['scanId'];
    if (scanId is! String || !RegExp(r'^[a-f0-9]{64}$').hasMatch(scanId)) {
      throw const FormatException('Invalid scan identifier.');
    }
    final evidence = j['allergenEvidence'] is Map ? j['allergenEvidence'] as Map : const {};
    final rawRows = j['structuredNutrition'] is List ? j['structuredNutrition'] as List : const [];
    final structuredRows = <FoodNutritionRow>[
      for (final row in rawRows)
        if (row is Map<String, dynamic> && (row['nutrient']?.toString().isNotEmpty ?? false))
          FoodNutritionRow.fromJson(row),
    ];
    final parsedRating = j['ratingValue'] is num ? (j['ratingValue'] as num).toDouble() : null;
    final healthRating = j['healthRating'] as String?;
    final rawBrand = j['brand']?.toString().trim();
    return FoodScanResult(
      scanId: scanId,
      productName: j['productName'] as String? ?? 'Unknown Product',
      brand: (rawBrand == null || rawBrand.isEmpty) ? null : rawBrand,
      ingredients: (j['ingredients'] as List<dynamic>?)?.map((e) => e.toString()).toList() ?? const [],
      additives: (j['additives'] as List<dynamic>?)?.map((e) => e.toString()).toList() ?? const [],
      warnings: (j['warnings'] as List<dynamic>?)?.map((e) => e.toString()).toList() ?? const [],
      containsStatements:
          (evidence['containsStatements'] as List?)?.map((e) => e.toString()).toList() ?? const [],
      mayContainStatements:
          (evidence['mayContainStatements'] as List?)?.map((e) => e.toString()).toList() ?? const [],
      allergenEvidenceStatus: evidence['status'] as String? ?? 'not_assessed',
      nutrition:
          (j['nutrition'] as Map<String, dynamic>?)?.map((k, v) => MapEntry(k, v.toString())) ?? const {},
      structuredNutrition: structuredRows,
      servingSizeLabel: j['servingSizeLabel'] as String?,
      novaGroup: (j['novaGroup'] as num?)?.toInt(),
      healthRating: healthRating,
      ratingValue:
          parsedRating ??
          (healthRating == null ? null : double.tryParse(healthRating.split('/').first.trim())),
      isFixture: j['isFixture'] as bool? ?? false,
      isLocalImport: j['isLocalImport'] as bool? ?? false,
      isSummary: j['isSummary'] as bool? ?? false,
      summaryIngredientCount: (j['summaryIngredientCount'] as num?)?.toInt(),
      summaryWarningCount: (j['summaryWarningCount'] as num?)?.toInt(),
      summaryHasAdditives: j['summaryHasAdditives'] is bool ? j['summaryHasAdditives'] as bool : null,
      scannedAt: DateTime.tryParse(j['scannedAt'] as String? ?? '') ?? DateTime.now(),
      imagePath: j['imagePath'] as String?,
    );
  }
}

/// Food milestone model for inline Passport achievements.
class FoodMilestone {
  const FoodMilestone({
    required this.id,
    required this.title,
    required this.description,
    required this.icon,
    this.isEarned = false,
    this.earnedAt,
  });

  final String id;
  final String title;
  final String description;
  final IconData icon;
  final bool isEarned;
  final DateTime? earnedAt;

  FoodMilestone copyWith({bool? isEarned, DateTime? earnedAt}) {
    return FoodMilestone(
      id: id,
      title: title,
      description: description,
      icon: icon,
      isEarned: isEarned ?? this.isEarned,
      earnedAt: earnedAt ?? this.earnedAt,
    );
  }

  String localizedTitle(AppLocalizations l10n) => switch (id) {
    'welcome' => l10n.foodMilestoneWelcomeTitle,
    'first_scan' => l10n.foodMilestoneFirstScanTitle,
    'additive_detective' => l10n.foodMilestoneAdditiveTitle,
    'label_master' => l10n.foodMilestoneLabelMasterTitle,
    _ => title,
  };

  String localizedDescription(AppLocalizations l10n) => switch (id) {
    'welcome' => l10n.foodMilestoneWelcomeDesc,
    'first_scan' => l10n.foodMilestoneFirstScanDesc,
    'additive_detective' => l10n.foodMilestoneAdditiveDesc,
    'label_master' => l10n.foodMilestoneLabelMasterDesc,
    _ => description,
  };

  static const List<FoodMilestone> catalog = [
    FoodMilestone(
      id: 'welcome',
      title: 'Welcome',
      description: 'Started your EatInformed Food Passport.',
      icon: PhosphorIconsRegular.sparkle,
    ),
    FoodMilestone(
      id: 'first_scan',
      title: 'First Scan',
      description: 'Scanned your first food label.',
      icon: PhosphorIconsRegular.scan,
    ),
    FoodMilestone(
      id: 'additive_detective',
      title: 'Additive Detective',
      description: 'Identify an additive in a completed label analysis.',
      icon: PhosphorIconsRegular.magnifyingGlass,
    ),
    FoodMilestone(
      id: 'label_master',
      title: 'Label Master',
      description: 'Logged 5 verified food label analyses.',
      icon: PhosphorIconsRegular.medal,
    ),
  ];
}

/// Account-scoped repository providing unified projections across History, Home, and Passport.
class FoodRepository extends ChangeNotifier {
  FoodRepository._();
  static final FoodRepository instance = FoodRepository._();

  final List<FoodScanResult> _scans = [];
  final Map<String, DateTime> _earnedMilestones = {};
  FoodAllergies _allergies = const FoodAllergies();
  bool _allergiesEdited = false;
  FoodAccount _account = FoodAccount.defaultGuest;
  int _accountGeneration = 0;
  int? _serverTotalScans;
  int? _serverLifetimeScans;
  bool _accountOnboarded = false;
  Object? _welcomePersistenceError;
  String? _storagePersistenceError;
  final ValueNotifier<FoodMilestone?> milestoneUnlockNotifier = ValueNotifier<FoodMilestone?>(null);
  Future<void>? _storageWrites;
  String _key(String name, String uid) => '${name}_$uid';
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

  List<FoodScanResult> get scans => List.unmodifiable(_scans);
  FoodAllergies get allergies => _allergies;
  bool get allergiesEdited => _allergiesEdited;
  FoodAccount get account => _account;
  int get accountGeneration => _accountGeneration;
  int? get serverTotalScans => _serverTotalScans;
  int? get serverLifetimeScans => _serverLifetimeScans;
  bool get isCurrentAccountOnboarded => _accountOnboarded || _earnedMilestones.containsKey('welcome');
  Object? get welcomePersistenceError => _welcomePersistenceError;
  String? get storagePersistenceError => _storagePersistenceError;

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

  void _trimInMemoryScans() {
    if (_scans.length <= _maxCachedScans) return;
    _scans.removeRange(_maxCachedScans, _scans.length);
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
    if (!result.isFixture && RegExp(r'^[a-f0-9]{64}$').hasMatch(result.scanId)) {
      _scans.removeWhere((s) => s.scanId == result.scanId);
      _scans.insert(0, result.copyWith(isLocalImport: false, isSummary: false));
      _scans.sort((a, b) => b.scannedAt.compareTo(a.scannedAt));
      _trimInMemoryScans();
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
        }
      });
    }
    _persistAll();
    notifyListeners();
    return true;
  }

  Future<void> persistLocalSnapshot() {
    final uid = _account.uid;
    final generation = _accountGeneration;
    _trimInMemoryScans();
    final scansJson = jsonEncode(_scans.map((scan) => scan.toJson()).toList());
    final stateJson = _encodeAccountStateSnapshot(
      allergies: _allergies,
      allergiesEdited: _allergiesEdited,
      onboarded: _accountOnboarded,
      milestones: _earnedMilestones,
    );
    return _queueStorage(() async {
      final prefs = await SharedPreferences.getInstance();
      if (!await prefs.setString(_key('food_scans', uid), scansJson) ||
          !await prefs.setString(_key('food_account_state', uid), stateJson)) {
        throw StateError('Local device storage declined the save.');
      }
      if (generation == _accountGeneration && _storagePersistenceError != null) {
        _storagePersistenceError = null;
        notifyListeners();
      }
    });
  }

  void _loadAccountStateMap(Map<String, dynamic> state) {
    if (state['allergies'] is Map<String, dynamic>) {
      _allergies = FoodAllergies.fromJson(state['allergies'] as Map<String, dynamic>);
    }
    if (state['allergiesEdited'] is bool) _allergiesEdited = state['allergiesEdited'] as bool;
    if (state['onboarded'] is bool) _accountOnboarded = state['onboarded'] as bool;
    if (state['milestones'] is Map<String, dynamic>) {
      (state['milestones'] as Map<String, dynamic>).forEach((k, v) {
        final dt = DateTime.tryParse(v.toString());
        if (dt != null) _earnedMilestones[_canonicalMilestoneId(k)] = dt;
      });
    }
  }

  Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final userRaw = prefs.getString('auth_user');
      if (userRaw != null && userRaw.isNotEmpty) {
        _account = FoodAccount.fromJson(jsonDecode(userRaw) as Map<String, dynamic>);
      }
      final stateRaw = prefs.getString(_key('food_account_state', _account.uid));
      if (stateRaw != null && stateRaw.isNotEmpty) {
        _loadAccountStateMap(jsonDecode(stateRaw) as Map<String, dynamic>);
      } else {
        final allergiesRaw = prefs.getString(_key('food_allergies', _account.uid));
        _allergiesEdited = prefs.getBool(_key('food_allergies_edited', _account.uid)) ?? false;
        _accountOnboarded = prefs.getBool(_key('food_onboarded', _account.uid)) ?? false;
        if (allergiesRaw != null && allergiesRaw.isNotEmpty) {
          _allergies = FoodAllergies.fromJson(jsonDecode(allergiesRaw) as Map<String, dynamic>);
        }
        final milestonesRaw = prefs.getString(_key('food_milestones', _account.uid));
        if (milestonesRaw != null && milestonesRaw.isNotEmpty) {
          final map = jsonDecode(milestonesRaw) as Map<String, dynamic>;
          _earnedMilestones.clear();
          map.forEach((k, v) {
            final dt = DateTime.tryParse(v.toString());
            if (dt != null) _earnedMilestones[_canonicalMilestoneId(k)] = dt;
          });
        }
      }
      final scansRaw = prefs.getString(_key('food_scans', _account.uid));
      if (scansRaw != null && scansRaw.isNotEmpty) {
        final list = jsonDecode(scansRaw) as List<dynamic>;
        _scans.clear();
        for (final item in list) {
          if (item is Map<String, dynamic>) {
            try {
              final scan = FoodScanResult.fromJson(item);
              if (!scan.isFixture && RegExp(r'^[a-f0-9]{64}$').hasMatch(scan.scanId)) _scans.add(scan);
            } catch (error) {
              debugPrint('Skipping corrupt saved scan: $error');
            }
          }
        }
        _trimInMemoryScans();
      }
      _evaluateMilestones();
      notifyListeners();
    } catch (e) {
      debugPrint('FoodRepository.load error: $e');
    }
  }

  static const int _maxCachedScans = 250;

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

  void _persistScans() {
    final uid = _account.uid;
    final generation = _accountGeneration;
    _trimInMemoryScans();
    final scansJson = jsonEncode(_scans.map((s) => s.toJson()).toList());
    _queueStorage(() async {
      final prefs = await SharedPreferences.getInstance();
      if (!await prefs.setString(_key('food_scans', uid), scansJson)) {
        throw StateError('Local device storage declined the save.');
      }
      if (generation == _accountGeneration && _storagePersistenceError != null) {
        _storagePersistenceError = null;
        notifyListeners();
      }
    }).catchError((Object _) {
      if (generation == _accountGeneration && _storagePersistenceError == null) {
        _storagePersistenceError = 'Could not save scan cache locally on this device.';
        notifyListeners();
      }
    });
  }

  void _persistAll() {
    _persistScans();
    _persistAccountState();
  }

  Future<void> setAccount(FoodAccount acc) async {
    final changed = _account.uid != acc.uid;
    _account = acc;
    final generation = ++_accountGeneration;
    if (changed) {
      _scans.clear();
      _serverTotalScans = null;
      _serverLifetimeScans = null;
      _earnedMilestones.clear();
      _allergies = const FoodAllergies();
      _allergiesEdited = false;
      _accountOnboarded = false;
      _welcomePersistenceError = null;
      _storagePersistenceError = null;
      milestoneUnlockNotifier.value = null;
    }
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    if (generation != _accountGeneration) return;
    // Use distinct persistence schema for each account state (EI-017).
    if (acc.state == AccountState.signedOut) {
      await prefs.remove('auth_user');
      await prefs.remove('food_guest_profile_${acc.uid}');
    } else if (acc.isGuest) {
      await prefs.remove('auth_user');
    }
    if (!changed) return;
    final scansRaw = prefs.getString(_key('food_scans', acc.uid));
    final stateRaw = prefs.getString(_key('food_account_state', acc.uid));
    if (generation != _accountGeneration) return;
    try {
      if (scansRaw != null) {
        for (final item in jsonDecode(scansRaw) as List<dynamic>) {
          if (item is Map<String, dynamic>) {
            try {
              final scan = FoodScanResult.fromJson(item);
              if (!scan.isFixture && RegExp(r'^[a-f0-9]{64}$').hasMatch(scan.scanId)) _scans.add(scan);
            } catch (error) {
              debugPrint('Skipping corrupt account scan: $error');
            }
          }
        }
        _trimInMemoryScans();
      }
      if (stateRaw != null && stateRaw.isNotEmpty) {
        _loadAccountStateMap(jsonDecode(stateRaw) as Map<String, dynamic>);
      } else {
        final allergiesRaw = prefs.getString(_key('food_allergies', acc.uid));
        final allergiesEdited = prefs.getBool(_key('food_allergies_edited', acc.uid)) ?? false;
        final onboarded = prefs.getBool(_key('food_onboarded', acc.uid)) ?? false;
        final milestonesRaw = prefs.getString(_key('food_milestones', acc.uid));
        if (allergiesRaw != null) {
          _allergies = FoodAllergies.fromJson(jsonDecode(allergiesRaw) as Map<String, dynamic>);
        }
        _allergiesEdited = allergiesEdited;
        _accountOnboarded = onboarded;
        if (milestonesRaw != null) {
          (jsonDecode(milestonesRaw) as Map<String, dynamic>).forEach((k, v) {
            final date = DateTime.tryParse(v.toString());
            if (date != null) _earnedMilestones[_canonicalMilestoneId(k)] = date;
          });
        }
      }
      _evaluateMilestones();
      notifyListeners();
    } catch (e) {
      debugPrint('Could not load account-scoped food data: $e');
    }
  }

  void setAllergies(FoodAllergies a, {bool edited = true}) {
    final milestoneCount = _earnedMilestones.length;
    _allergies = a;
    _allergiesEdited = edited;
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
    var added = 0;
    for (final result in results) {
      if (result.isFixture || !RegExp(r'^[a-f0-9]{64}$').hasMatch(result.scanId) || !known.add(result.scanId)) {
        continue;
      }
      _scans.insert(0, result);
      added++;
    }
    if (added == 0) return 0;
    _scans.sort((a, b) => b.scannedAt.compareTo(a.scannedAt));
    _trimInMemoryScans();
    if (evaluateMilestones) _evaluateMilestones(celebrate: celebrate);
    _persistScans();
    if (_earnedMilestones.length != previousMilestones) _persistAccountState();
    notifyListeners();
    return added;
  }

  void applyServerHistoryPage(
    List<FoodScanResult> page, {
    required bool replace,
    bool hasMore = false,
    int? totalScans,
    int? lifetimeScans,
  }) {
    if (totalScans != null && totalScans >= 0) _serverTotalScans = totalScans;
    if (lifetimeScans != null && lifetimeScans >= 0) _serverLifetimeScans = lifetimeScans;
    final pageIds = <String>{
      for (final scan in page)
        if (!scan.isFixture && RegExp(r'^[a-f0-9]{64}$').hasMatch(scan.scanId)) scan.scanId,
    };
    DateTime? cutoff;
    if (replace && hasMore && page.isNotEmpty) {
      cutoff = page.map((s) => s.scannedAt).reduce((a, b) => a.isBefore(b) ? a : b);
    }
    final byId = <String, FoodScanResult>{};
    for (final scan in _scans) {
      if (replace && !scan.isLocalImport) {
        // First-page server refresh reconciles deletions down to cutoff (or entire cache if !hasMore) (EI-046).
        if (!hasMore || (cutoff != null && !scan.scannedAt.isBefore(cutoff))) {
          if (!pageIds.contains(scan.scanId)) continue;
        }
      }
      byId[scan.scanId] = scan;
    }
    for (final scan in page) {
      if (!scan.isFixture && RegExp(r'^[a-f0-9]{64}$').hasMatch(scan.scanId)) {
        final existing = byId[scan.scanId];
        // Preserve already loaded full details when a lightweight summary page refreshes (RE-030).
        if (scan.isSummary && existing != null && !existing.isSummary) {
          byId[scan.scanId] = existing.copyWith(isLocalImport: false);
        } else {
          // Server-returned records supersede any unverified local-import flag (EI-063).
          byId[scan.scanId] = scan.copyWith(isLocalImport: false);
        }
      }
    }
    final previousMilestones = _earnedMilestones.length;
    _scans
      ..clear()
      ..addAll(byId.values)
      ..sort((a, b) => b.scannedAt.compareTo(a.scannedAt));
    _trimInMemoryScans();
    _evaluateMilestones();
    _persistScans();
    if (_earnedMilestones.length != previousMilestones) _persistAccountState();
    notifyListeners();
  }

  void mergeHistoryDetail(FoodScanResult detail) {
    if (detail.isFixture || !RegExp(r'^[a-f0-9]{64}$').hasMatch(detail.scanId)) return;
    final index = _scans.indexWhere((s) => s.scanId == detail.scanId);
    final resolved = detail.copyWith(isLocalImport: false, isSummary: false);
    if (index >= 0) {
      _scans[index] = resolved;
    } else {
      _scans.insert(0, resolved);
      _scans.sort((a, b) => b.scannedAt.compareTo(a.scannedAt));
      _trimInMemoryScans();
    }
    _persistScans();
    notifyListeners();
  }

  void deleteScan(String scanId) {
    _scans.removeWhere((s) => s.scanId == scanId);
    if (_serverTotalScans != null && _serverTotalScans! > 0) _serverTotalScans = _serverTotalScans! - 1;
    _persistScans();
    notifyListeners();
  }

  void clearLocalCache() {
    _scans.clear();
    _persistScans();
    notifyListeners();
  }

  Future<void> reset() async {
    final uid = _account.uid;
    _accountGeneration++;
    _scans.clear();
    _earnedMilestones.clear();
    _allergies = const FoodAllergies();
    _allergiesEdited = false;
    _account = FoodAccount.defaultGuest;
    _accountOnboarded = false;
    _welcomePersistenceError = null;
    notifyListeners();
    await _queueStorage(() async {
      final prefs = await SharedPreferences.getInstance();
      for (final key in [
        _key('food_account_state', uid),
        _key('food_scans', uid),
        _key('food_milestones', uid),
        _key('food_allergies', uid),
        _key('food_allergies_edited', uid),
        _key('food_onboarded', uid),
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
      if (!scan.isFixture && RegExp(r'^[a-f0-9]{64}$').hasMatch(scan.scanId) && known.add(scan.scanId)) {
        _scans.add(scan);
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
    _evaluateMilestones();
    await persistLocalSnapshot();
    notifyListeners();
  }

  Future<void> markAccountOnboarded() async {
    if (_account.state == AccountState.signedOut) return;
    _accountOnboarded = true;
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
    return FoodMilestone.catalog.map((m) {
      final earned = _earnedMilestones.containsKey(m.id);
      return m.copyWith(isEarned: earned, earnedAt: earned ? _earnedMilestones[m.id] : null);
    }).toList();
  }

  Future<void> markWelcome({bool celebrate = true}) async {
    if (_account.state == AccountState.signedOut) return;
    if (_earnedMilestones.containsKey('welcome') && _welcomePersistenceError == null) return;
    _welcomePersistenceError = null;
    final earnedAt = _earnedMilestones['welcome'] ?? DateTime.now();
    _earnedMilestones['welcome'] = earnedAt;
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
    final verifiedChronological = _scans.where((s) => !s.isLocalImport).toList()
      ..sort((a, b) => a.scannedAt.compareTo(b.scannedAt));
    if (verifiedChronological.isNotEmpty && !_earnedMilestones.containsKey('first_scan')) {
      final at = verifiedChronological.first.scannedAt;
      _earnedMilestones['first_scan'] = at;
      if (celebrate) _emitCelebration('first_scan', at);
    }
    final additiveScans = verifiedChronological.where((s) => s.additives.isNotEmpty);
    if (additiveScans.isNotEmpty && !_earnedMilestones.containsKey('additive_detective')) {
      final at = additiveScans.first.scannedAt;
      _earnedMilestones['additive_detective'] = at;
      if (celebrate) _emitCelebration('additive_detective', at);
    }
    final lifetimeCount = _serverLifetimeScans ?? _serverTotalScans ?? verifiedChronological.length;
    if (lifetimeCount >= 5 && !_earnedMilestones.containsKey('label_master')) {
      final at = verifiedChronological.length >= 5 ? verifiedChronological[4].scannedAt : now;
      _earnedMilestones['label_master'] = at;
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
  }) captureInMemorySnapshot() => (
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
    }) snapshot,
  ) {
    _scans
      ..clear()
      ..addAll(snapshot.scans);
    _earnedMilestones
      ..clear()
      ..addAll(snapshot.milestones);
    _allergies = snapshot.allergies;
    _allergiesEdited = snapshot.allergiesEdited;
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
      if (!scan.isFixture && RegExp(r'^[a-f0-9]{64}$').hasMatch(scan.scanId) && known.add(scan.scanId)) {
        _scans.insert(0, scan.copyWith(isLocalImport: true));
      }
    }
    milestones.forEach((id, date) => _earnedMilestones[_canonicalMilestoneId(id)] = date);
    notifyListeners();
  }

  /// Restores milestones from backup without triggering evaluation (EI-023).
  void restoreMilestonesFromBackup(Map<String, DateTime> milestones) {
    milestones.forEach((id, date) => _earnedMilestones[_canonicalMilestoneId(id)] = date);
    _persistAccountState();
    notifyListeners();
  }
}
