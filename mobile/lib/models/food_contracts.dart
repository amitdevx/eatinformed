import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';

import '../l10n/app_localizations.dart';

export 'food_repository.dart';
export 'food_scan_result.dart';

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

  /// Returns true if the account is signed out.
  bool get isSignedOut => state == AccountState.signedOut || uid == 'signed-out';

  /// An explicitly created device profile has no Firebase or NIM identity.
  bool get isLocalOnly => isGuest && RegExp(r'^local-[a-f0-9]{32}$').hasMatch(uid);

  /// Returns true if the account session has expired or needs reauth.
  bool get isExpired => state == AccountState.expired;

  /// Returns true if the account is a signed-in non-guest member.
  bool get isSignedInMember => !isGuest && !isSignedOut && !isExpired && uid.isNotEmpty;

  /// Returns true if there is an active guest or member session.
  bool get isActiveSession =>
      state == AccountState.guest || state == AccountState.signedIn || state == AccountState.offline;

  /// Returns true if the account is a guest or signed-out (not eligible for achievements).
  bool get isGuestOrSignedOut => isGuest || isSignedOut || isExpired;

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
  const FoodNutritionRow({required this.nutrient, this.perServing, this.per100g, this.per100mL});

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

/// Account-scoped user annotations and non-destructive label corrections (R15, R16).
class FoodScanAnnotation {
  const FoodScanAnnotation({
    required this.scanId,
    this.isFavorite = false,
    this.userNote = '',
    this.correctedProductName,
    this.correctedBrand,
    this.correctedIngredientsRaw,
    this.correctedServingSize,
    this.correctionHistory = const [],
    this.updatedAt,
  });

  final String scanId;
  final bool isFavorite;
  final String userNote;
  final String? correctedProductName;
  final String? correctedBrand;
  final String? correctedIngredientsRaw;
  final String? correctedServingSize;
  final List<Map<String, dynamic>> correctionHistory;
  final DateTime? updatedAt;

  bool get hasCorrections =>
      (correctedProductName?.isNotEmpty ?? false) ||
      (correctedBrand?.isNotEmpty ?? false) ||
      (correctedIngredientsRaw?.isNotEmpty ?? false) ||
      (correctedServingSize?.isNotEmpty ?? false);

  FoodScanAnnotation copyWith({
    bool? isFavorite,
    String? userNote,
    String? correctedProductName,
    bool clearProductName = false,
    String? correctedBrand,
    bool clearBrand = false,
    String? correctedIngredientsRaw,
    bool clearIngredients = false,
    String? correctedServingSize,
    bool clearServingSize = false,
    List<Map<String, dynamic>>? correctionHistory,
    DateTime? updatedAt,
  }) => FoodScanAnnotation(
    scanId: scanId,
    isFavorite: isFavorite ?? this.isFavorite,
    userNote: userNote ?? this.userNote,
    correctedProductName: clearProductName ? null : (correctedProductName ?? this.correctedProductName),
    correctedBrand: clearBrand ? null : (correctedBrand ?? this.correctedBrand),
    correctedIngredientsRaw: clearIngredients
        ? null
        : (correctedIngredientsRaw ?? this.correctedIngredientsRaw),
    correctedServingSize: clearServingSize ? null : (correctedServingSize ?? this.correctedServingSize),
    correctionHistory: correctionHistory ?? this.correctionHistory,
    updatedAt: updatedAt ?? this.updatedAt,
  );

  Map<String, dynamic> toJson() => {
    'scanId': scanId,
    'isFavorite': isFavorite,
    if (userNote.isNotEmpty) 'userNote': userNote,
    if (correctedProductName != null) 'correctedProductName': correctedProductName,
    if (correctedBrand != null) 'correctedBrand': correctedBrand,
    if (correctedIngredientsRaw != null) 'correctedIngredientsRaw': correctedIngredientsRaw,
    if (correctedServingSize != null) 'correctedServingSize': correctedServingSize,
    if (correctionHistory.isNotEmpty) 'correctionHistory': correctionHistory,
    if (updatedAt != null) 'updatedAt': updatedAt!.toIso8601String(),
  };

  factory FoodScanAnnotation.fromJson(Map<String, dynamic> j) => FoodScanAnnotation(
    scanId: j['scanId']?.toString() ?? '',
    isFavorite: j['isFavorite'] == true,
    userNote: j['userNote']?.toString() ?? '',
    correctedProductName: j['correctedProductName']?.toString(),
    correctedBrand: j['correctedBrand']?.toString(),
    correctedIngredientsRaw: j['correctedIngredientsRaw']?.toString(),
    correctedServingSize: j['correctedServingSize']?.toString(),
    correctionHistory: [
      for (final item in (j['correctionHistory'] as List?) ?? const [])
        if (item is Map) Map<String, dynamic>.from(item),
    ],
    updatedAt: j['updatedAt'] is String ? DateTime.tryParse(j['updatedAt'] as String) : null,
  );
}
