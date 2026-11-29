import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Account view state for food scanner users.
enum AccountState {
  restoring,
  signedOut,
  guest,
  preparing,
  signedIn,
  expired,
  offline,
  error,
}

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
        state: AccountState.values.firstWhere(
          (s) => s.name == j['state'],
          orElse: () => AccountState.guest,
        ),
      );

  static const FoodAccount defaultGuest = FoodAccount(
    uid: 'guest-local',
    isGuest: true,
    name: 'Shopper',
    handle: 'shopper',
    state: AccountState.guest,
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
    Map<String, String>? nutrition,
    int? novaGroup,
    String? healthRating,
    bool? isFixture,
    DateTime? scannedAt,
    String? imagePath,
  }) =>
      FoodScanResult(
        scanId: scanId ?? this.scanId,
        productName: productName ?? this.productName,
        brand: brand ?? this.brand,
        ingredients: ingredients ?? this.ingredients,
        additives: additives ?? this.additives,
        warnings: warnings ?? this.warnings,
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
        'nutrition': nutrition,
        if (novaGroup != null) 'novaGroup': novaGroup,
        if (healthRating != null) 'healthRating': healthRating,
        'isFixture': isFixture,
        'scannedAt': scannedAt.toIso8601String(),
        if (imagePath != null) 'imagePath': imagePath,
      };

  factory FoodScanResult.fromJson(Map<String, dynamic> j) => FoodScanResult(
        scanId: j['scanId'] as String? ?? 'scan-${DateTime.now().millisecondsSinceEpoch}',
        productName: j['productName'] as String? ?? 'Unknown Product',
        brand: j['brand'] as String?,
        ingredients: (j['ingredients'] as List<dynamic>?)?.map((e) => e.toString()).toList() ?? const [],
        additives: (j['additives'] as List<dynamic>?)?.map((e) => e.toString()).toList() ?? const [],
        warnings: (j['warnings'] as List<dynamic>?)?.map((e) => e.toString()).toList() ?? const [],
        nutrition: (j['nutrition'] as Map<String, dynamic>?)?.map((k, v) => MapEntry(k, v.toString())) ?? const {},
        novaGroup: (j['novaGroup'] as num?)?.toInt(),
        healthRating: j['healthRating'] as String?,
        isFixture: j['isFixture'] as bool? ?? false,
        scannedAt: DateTime.tryParse(j['scannedAt'] as String? ?? '') ?? DateTime.now(),
        imagePath: j['imagePath'] as String?,
      );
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

  FoodMilestone copyWith({
    bool? isEarned,
    DateTime? earnedAt,
  }) {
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
      id: 'first_scan',
      title: 'First Scan',
      description: 'Scanned your first food label.',
      icon: PhosphorIconsRegular.scan,
    ),
    FoodMilestone(
      id: 'clean_label',
      title: 'Clean Explorer',
      description: 'Found a whole-food item free of synthetic additives.',
      icon: PhosphorIconsRegular.leaf,
    ),
    FoodMilestone(
      id: 'additive_detective',
      title: 'Additive Detective',
      description: 'Identified additives and checked E-number safety.',
      icon: PhosphorIconsRegular.magnifyingGlass,
    ),
    FoodMilestone(
      id: 'allergen_shield',
      title: 'Allergen Shield',
      description: 'Configured your allergen guard and verified label safety.',
      icon: PhosphorIconsRegular.shieldCheck,
    ),
    FoodMilestone(
      id: 'grocery_pro',
      title: 'Label Master',
      description: 'Logged 5 verified food label analyses.',
      icon: PhosphorIconsRegular.medal,
    ),
  ];
}

/// Singleton/fixture repository providing unified projections across History, Home, and Passport.
class FoodFixtureRepository extends ChangeNotifier {
  FoodFixtureRepository._();
  static final FoodFixtureRepository instance = FoodFixtureRepository._();

  final List<FoodScanResult> _scans = [];
  final Map<String, DateTime> _earnedMilestones = {};
  FoodAllergies _allergies = const FoodAllergies();
  FoodAccount _account = FoodAccount.defaultGuest;

  List<FoodScanResult> get scans => List.unmodifiable(_scans);
  FoodAllergies get allergies => _allergies;
  FoodAccount get account => _account;

  Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final userRaw = prefs.getString('auth_user');
      if (userRaw != null && userRaw.isNotEmpty) {
        _account = FoodAccount.fromJson(jsonDecode(userRaw) as Map<String, dynamic>);
      }
      final allergiesRaw = prefs.getString('food_allergies');
      if (allergiesRaw != null && allergiesRaw.isNotEmpty) {
        _allergies = FoodAllergies.fromJson(jsonDecode(allergiesRaw) as Map<String, dynamic>);
      }
      final scansRaw = prefs.getString('food_scans');
      if (scansRaw != null && scansRaw.isNotEmpty) {
        final list = jsonDecode(scansRaw) as List<dynamic>;
        _scans.clear();
        for (final item in list) {
          if (item is Map<String, dynamic>) {
            _scans.add(FoodScanResult.fromJson(item));
          }
        }
      }
      final milestonesRaw = prefs.getString('food_milestones');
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
      debugPrint('FoodFixtureRepository.load error: $e');
    }
  }

  void _persistScans() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('food_scans', jsonEncode(_scans.map((s) => s.toJson()).toList()));
      final msMap = _earnedMilestones.map((k, v) => MapEntry(k, v.toIso8601String()));
      await prefs.setString('food_milestones', jsonEncode(msMap));
    } catch (_) {}
  }

  void setAccount(FoodAccount acc) {
    _account = acc;
    notifyListeners();
    SharedPreferences.getInstance().then((prefs) {
      if (acc.isGuest) {
        prefs.remove('auth_user');
      } else {
        prefs.setString('auth_user', jsonEncode(acc.toJson()));
      }
    }).catchError((_) {});
  }

  void setAllergies(FoodAllergies a) {
    _allergies = a;
    _evaluateMilestones();
    notifyListeners();
    SharedPreferences.getInstance().then((prefs) {
      prefs.setString('food_allergies', jsonEncode(a.toJson()));
      final msMap = _earnedMilestones.map((k, v) => MapEntry(k, v.toIso8601String()));
      prefs.setString('food_milestones', jsonEncode(msMap));
    }).catchError((_) {});
  }

  bool addScan(FoodScanResult result) {
    if (_scans.any((s) => s.scanId == result.scanId)) {
      return false;
    }
    _scans.insert(0, result);
    _evaluateMilestones();
    _persistScans();
    notifyListeners();
    return true;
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

  void reset() {
    _scans.clear();
    _earnedMilestones.clear();
    _allergies = const FoodAllergies();
    _account = FoodAccount.defaultGuest;
    SharedPreferences.getInstance().then((prefs) {
      prefs.remove('food_scans');
      prefs.remove('food_milestones');
      prefs.remove('food_allergies');
      prefs.remove('auth_user');
    }).catchError((_) {});
    notifyListeners();
  }

  List<FoodMilestone> getMilestones() {
    return FoodMilestone.catalog.map((m) {
      final earned = _earnedMilestones.containsKey(m.id);
      return m.copyWith(
        isEarned: earned,
        earnedAt: earned ? _earnedMilestones[m.id] : null,
      );
    }).toList();
  }

  void _evaluateMilestones() {
    final now = DateTime.now();
    if (_scans.isNotEmpty && !_earnedMilestones.containsKey('first_scan')) {
      _earnedMilestones['first_scan'] = now;
    }
    if (_scans.any((s) => s.additives.isEmpty) && !_earnedMilestones.containsKey('clean_label')) {
      _earnedMilestones['clean_label'] = now;
    }
    if (_scans.any((s) => s.additives.isNotEmpty) && !_earnedMilestones.containsKey('additive_detective')) {
      _earnedMilestones['additive_detective'] = now;
    }
    if (_allergies.items.isNotEmpty && !_earnedMilestones.containsKey('allergen_shield')) {
      _earnedMilestones['allergen_shield'] = now;
    }
    if (_scans.length >= 5 && !_earnedMilestones.containsKey('grocery_pro')) {
      _earnedMilestones['grocery_pro'] = now;
    }
  }

  /// Inject standard sample fixture for tests / previews
  static final FoodScanResult sampleCleanOats = FoodScanResult(
    scanId: 'fixture-oats-101',
    productName: 'Organic Rolled Oats',
    brand: 'Pure Harvest',
    ingredients: ['100% Whole Grain Rolled Oats'],
    additives: const [],
    warnings: const [],
    nutrition: const {
      'Serving Size': '40g',
      'Calories': '150 kcal',
      'Total Fat': '3g',
      'Carbohydrates': '27g',
      'Fiber': '4g',
      'Sugars': '1g',
      'Protein': '5g',
      'Sodium': '0mg',
    },
    novaGroup: 1,
    healthRating: 'A',
    isFixture: true,
    scannedAt: DateTime.now().subtract(const Duration(minutes: 15)),
  );

  static final FoodScanResult sampleAllergenCereal = FoodScanResult(
    scanId: 'fixture-cereal-202',
    productName: 'Crunchy Nut Granola',
    brand: 'Morning Crunch',
    ingredients: [
      'Rolled Oats',
      'Sugar',
      'Palm Oil',
      'Roasted Peanuts (8%)',
      'Almonds (4%)',
      'High-Fructose Corn Syrup',
      'Soy Lecithin',
      'Allura Red (E129)',
      'Natural Flavouring',
    ],
    additives: const ['E129 (Allura Red)', 'Soy Lecithin (E322)'],
    warnings: const [
      'Contains Peanuts',
      'Contains Tree Nuts (Almonds)',
      'Contains Soy',
      'Artificial Food Dye Detected (E129)',
    ],
    nutrition: const {
      'Serving Size': '50g',
      'Calories': '230 kcal',
      'Total Fat': '11g',
      'Carbohydrates': '28g',
      'Fiber': '3g',
      'Sugars': '12g',
      'Protein': '6g',
      'Sodium': '85mg',
    },
    novaGroup: 4,
    healthRating: 'D',
    isFixture: true,
    scannedAt: DateTime.now().subtract(const Duration(hours: 2)),
  );
}
