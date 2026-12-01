import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';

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
    isGuest: true,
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
    this.allergenEvidenceStatus = 'not_seen',
    this.nutrition = const {},
    this.novaGroup,
    this.healthRating,
    this.isFixture = false,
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
  final int? novaGroup; // 1 to 4
  final String? healthRating; // e.g. 'A', 'B', 'C', 'D', 'E'
  final bool isFixture;
  final DateTime scannedAt;
  final String? imagePath;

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
    int? novaGroup,
    String? healthRating,
    bool? isFixture,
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
    novaGroup: novaGroup ?? this.novaGroup,
    healthRating: healthRating ?? this.healthRating,
    isFixture: isFixture ?? this.isFixture,
    scannedAt: scannedAt ?? this.scannedAt,
    imagePath: imagePath ?? this.imagePath,
  );

  Map<String, dynamic> toJson() => {
    'scanId': scanId,
    'productName': productName,
    if (brand != null) 'brand': brand,
    'ingredients': ingredients,
    'additives': additives,
    'warnings': warnings,
    'allergenEvidence': {
      'containsStatements': containsStatements,
      'mayContainStatements': mayContainStatements,
      'status': allergenEvidenceStatus,
    },
    'nutrition': nutrition,
    if (novaGroup != null) 'novaGroup': novaGroup,
    if (healthRating != null) 'healthRating': healthRating,
    'isFixture': isFixture,
    'scannedAt': scannedAt.toIso8601String(),
    if (imagePath != null) 'imagePath': imagePath,
  };

  factory FoodScanResult.fromJson(Map<String, dynamic> j) {
    final evidence = j['allergenEvidence'] is Map ? j['allergenEvidence'] as Map : const {};
    return FoodScanResult(
      scanId: j['scanId'] as String? ?? 'scan-${DateTime.now().millisecondsSinceEpoch}',
      productName: j['productName'] as String? ?? 'Unknown Product',
      brand: j['brand'] as String?,
      ingredients: (j['ingredients'] as List<dynamic>?)?.map((e) => e.toString()).toList() ?? const [],
      additives: (j['additives'] as List<dynamic>?)?.map((e) => e.toString()).toList() ?? const [],
      warnings: (j['warnings'] as List<dynamic>?)?.map((e) => e.toString()).toList() ?? const [],
      containsStatements:
          (evidence['containsStatements'] as List?)?.map((e) => e.toString()).toList() ?? const [],
      mayContainStatements:
          (evidence['mayContainStatements'] as List?)?.map((e) => e.toString()).toList() ?? const [],
      allergenEvidenceStatus: evidence['status'] as String? ?? 'not_seen',
      nutrition:
          (j['nutrition'] as Map<String, dynamic>?)?.map((k, v) => MapEntry(k, v.toString())) ?? const {},
      novaGroup: (j['novaGroup'] as num?)?.toInt(),
      healthRating: j['healthRating'] as String?,
      isFixture: j['isFixture'] as bool? ?? false,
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
      id: 'grocery_pro',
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
  Future<void> _storageWrites = Future<void>.value();
  String _key(String name, String uid) => '${name}_$uid';

  Future<void> _queueStorage(Future<void> Function() write) {
    final next = _storageWrites.then((_) => write());
    _storageWrites = next.catchError((Object _) {});
    return next;
  }

  List<FoodScanResult> get scans => List.unmodifiable(_scans);
  FoodAllergies get allergies => _allergies;
  bool get allergiesEdited => _allergiesEdited;
  FoodAccount get account => _account;

  Future<void> persistLocalSnapshot() {
    final uid = _account.uid;
    final snapshot = {
      _key('food_scans', uid): jsonEncode(_scans.map((scan) => scan.toJson()).toList()),
      _key('food_allergies', uid): jsonEncode(_allergies.toJson()),
      _key('food_milestones', uid): jsonEncode(
        _earnedMilestones.map((key, value) => MapEntry(key, value.toIso8601String())),
      ),
    };
    final edited = _allergiesEdited;
    return _queueStorage(() async {
      final prefs = await SharedPreferences.getInstance();
      for (final entry in snapshot.entries) {
        if (!await prefs.setString(entry.key, entry.value)) {
          throw StateError('Could not save restored food data.');
        }
      }
      if (!await prefs.setBool(_key('food_allergies_edited', uid), edited)) {
        throw StateError('Could not save restored allergy preferences.');
      }
    });
  }

  Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final userRaw = prefs.getString('auth_user');
      if (userRaw != null && userRaw.isNotEmpty) {
        _account = FoodAccount.fromJson(jsonDecode(userRaw) as Map<String, dynamic>);
      }
      final allergiesRaw = prefs.getString(_key('food_allergies', _account.uid));
      _allergiesEdited = prefs.getBool(_key('food_allergies_edited', _account.uid)) ?? false;
      if (allergiesRaw != null && allergiesRaw.isNotEmpty) {
        _allergies = FoodAllergies.fromJson(jsonDecode(allergiesRaw) as Map<String, dynamic>);
      }
      final scansRaw = prefs.getString(_key('food_scans', _account.uid));
      if (scansRaw != null && scansRaw.isNotEmpty) {
        final list = jsonDecode(scansRaw) as List<dynamic>;
        _scans.clear();
        for (final item in list) {
          if (item is Map<String, dynamic>) {
            final scan = FoodScanResult.fromJson(item);
            if (!scan.isFixture && RegExp(r'^[a-f0-9]{64}$').hasMatch(scan.scanId)) _scans.add(scan);
          }
        }
      }
      final milestonesRaw = prefs.getString(_key('food_milestones', _account.uid));
      if (milestonesRaw != null && milestonesRaw.isNotEmpty) {
        final map = jsonDecode(milestonesRaw) as Map<String, dynamic>;
        _earnedMilestones.clear();
        map.forEach((k, v) {
          final dt = DateTime.tryParse(v.toString());
          if (dt != null) _earnedMilestones[k] = dt;
        });
      }
      _evaluateMilestones();
      notifyListeners();
    } catch (e) {
      debugPrint('FoodRepository.load error: $e');
    }
  }

  void _persistScans() {
    final uid = _account.uid;
    final scansJson = jsonEncode(_scans.map((s) => s.toJson()).toList());
    final milestonesJson = jsonEncode(_earnedMilestones.map((k, v) => MapEntry(k, v.toIso8601String())));
    _queueStorage(() async {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_key('food_scans', uid), scansJson);
      await prefs.setString(_key('food_milestones', uid), milestonesJson);
    }).catchError((Object _) {});
  }

  Future<void> setAccount(FoodAccount acc) async {
    final changed = _account.uid != acc.uid;
    _account = acc;
    final generation = ++_accountGeneration;
    if (changed) {
      _scans.clear();
      _earnedMilestones.clear();
      _allergies = const FoodAllergies();
      _allergiesEdited = false;
    }
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    if (generation != _accountGeneration) return;
    if (acc.isGuest) {
      await prefs.remove('auth_user');
    }
    if (!changed) return;
    final scansRaw = prefs.getString(_key('food_scans', acc.uid));
    final allergiesRaw = prefs.getString(_key('food_allergies', acc.uid));
    final allergiesEdited = prefs.getBool(_key('food_allergies_edited', acc.uid)) ?? false;
    final milestonesRaw = prefs.getString(_key('food_milestones', acc.uid));
    if (generation != _accountGeneration) return;
    try {
      if (scansRaw != null) {
        for (final item in jsonDecode(scansRaw) as List<dynamic>) {
          if (item is Map<String, dynamic>) {
            final scan = FoodScanResult.fromJson(item);
            if (!scan.isFixture && RegExp(r'^[a-f0-9]{64}$').hasMatch(scan.scanId)) _scans.add(scan);
          }
        }
      }
      if (allergiesRaw != null) {
        _allergies = FoodAllergies.fromJson(jsonDecode(allergiesRaw) as Map<String, dynamic>);
      }
      _allergiesEdited = allergiesEdited;
      if (milestonesRaw != null) {
        (jsonDecode(milestonesRaw) as Map<String, dynamic>).forEach((k, v) {
          final date = DateTime.tryParse(v.toString());
          if (date != null) _earnedMilestones[k] = date;
        });
      }
      _evaluateMilestones();
      notifyListeners();
    } catch (e) {
      debugPrint('Could not load account-scoped food data: $e');
    }
  }

  void setAllergies(FoodAllergies a, {bool edited = true}) {
    final uid = _account.uid;
    _allergies = a;
    _allergiesEdited = edited;
    _evaluateMilestones();
    notifyListeners();
    final allergiesJson = jsonEncode(a.toJson());
    final milestonesJson = jsonEncode(_earnedMilestones.map((k, v) => MapEntry(k, v.toIso8601String())));
    _queueStorage(() async {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_key('food_allergies', uid), allergiesJson);
      await prefs.setBool(_key('food_allergies_edited', uid), edited);
      await prefs.setString(_key('food_milestones', uid), milestonesJson);
    }).catchError((Object _) {});
  }

  bool addScan(FoodScanResult result) {
    if (result.isFixture || !RegExp(r'^[a-f0-9]{64}$').hasMatch(result.scanId)) return false;
    if (_scans.any((s) => s.scanId == result.scanId)) {
      return false;
    }
    _scans.insert(0, result);
    _evaluateMilestones();
    _persistScans();
    notifyListeners();
    return true;
  }

  void applyServerHistoryPage(List<FoodScanResult> page, {required bool replace}) {
    final byId = <String, FoodScanResult>{
      if (!replace)
        for (final scan in _scans) scan.scanId: scan,
    };
    for (final scan in page) {
      if (!scan.isFixture && RegExp(r'^[a-f0-9]{64}$').hasMatch(scan.scanId)) {
        byId[scan.scanId] = scan;
      }
    }
    _scans
      ..clear()
      ..addAll(byId.values)
      ..sort((a, b) => b.scannedAt.compareTo(a.scannedAt));
    _evaluateMilestones();
    _persistScans();
    notifyListeners();
  }

  void deleteScan(String scanId) {
    _scans.removeWhere((s) => s.scanId == scanId);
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
    notifyListeners();
    await _queueStorage(() async {
      final prefs = await SharedPreferences.getInstance();
      for (final key in [
        _key('food_scans', uid),
        _key('food_milestones', uid),
        _key('food_allergies', uid),
        _key('food_allergies_edited', uid),
        'food_scans',
        'food_milestones',
        'food_allergies',
        'auth_user',
      ]) {
        if (!await prefs.remove(key)) throw StateError('Could not clear local food data.');
      }
    });
  }

  List<FoodMilestone> getMilestones() {
    return FoodMilestone.catalog.map((m) {
      final earned = _earnedMilestones.containsKey(m.id);
      return m.copyWith(isEarned: earned, earnedAt: earned ? _earnedMilestones[m.id] : null);
    }).toList();
  }

  Future<void> markWelcome() async {
    if (_earnedMilestones.containsKey('welcome')) return;
    final earnedAt = DateTime.now();
    _earnedMilestones['welcome'] = earnedAt;
    notifyListeners();
    final uid = _account.uid;
    final json = jsonEncode(_earnedMilestones.map((key, value) => MapEntry(key, value.toIso8601String())));
    try {
      await _queueStorage(() async {
        final prefs = await SharedPreferences.getInstance();
        if (!await prefs.setString(_key('food_milestones', uid), json)) {
          throw StateError('Could not save Welcome achievement.');
        }
      });
    } catch (_) {
      if (_account.uid == uid && _earnedMilestones['welcome'] == earnedAt) {
        _earnedMilestones.remove('welcome');
        notifyListeners();
      }
      rethrow;
    }
  }

  void _evaluateMilestones() {
    final now = DateTime.now();
    if (_scans.isNotEmpty && !_earnedMilestones.containsKey('first_scan')) {
      _earnedMilestones['first_scan'] = now;
    }
    if (_scans.any((s) => s.additives.isNotEmpty) && !_earnedMilestones.containsKey('additive_detective')) {
      _earnedMilestones['additive_detective'] = now;
    }
    if (_scans.length >= 5 && !_earnedMilestones.containsKey('grocery_pro')) {
      _earnedMilestones['grocery_pro'] = now;
    }
  }
}
