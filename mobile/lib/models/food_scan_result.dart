import 'food_contracts.dart';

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
    this.labelDetails,
    this.labelDetailsSummary,
    this.revision = 1,
    this.isFixture = false,
    this.isLocalImport = false,
    this.analysisEngine = 'cloud',
    this.storageOrigin = 'remote',
    this.remoteScanId,
    this.catalogVersion,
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
  final Map<String, dynamic>? labelDetails;
  final Map<String, dynamic>? labelDetailsSummary;
  final int revision;
  final bool isFixture;
  final bool isLocalImport;
  /// Analysis route and storage location are independent; imported backups stay distinct.
  final String analysisEngine;
  final String storageOrigin;
  final String? remoteScanId;
  final String? catalogVersion;
  bool get isDeviceOnly => isLocalImport || storageOrigin != 'remote';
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

  int get effectiveIngredientCount =>
      ingredients.isNotEmpty ? ingredients.length : (summaryIngredientCount ?? 0);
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
    Map<String, dynamic>? labelDetails,
    Map<String, dynamic>? labelDetailsSummary,
    int? revision,
    bool? isFixture,
    bool? isLocalImport,
    String? analysisEngine,
    String? storageOrigin,
    String? remoteScanId,
    bool clearRemoteScanId = false,
    String? catalogVersion,
    bool? isSummary,
    int? summaryIngredientCount,
    int? summaryWarningCount,
    bool? summaryHasAdditives,
    DateTime? scannedAt,
    String? imagePath,
    bool clearImagePath = false,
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
    labelDetails: labelDetails ?? this.labelDetails,
    labelDetailsSummary: labelDetailsSummary ?? this.labelDetailsSummary,
    revision: revision ?? this.revision,
    isFixture: isFixture ?? this.isFixture,
    isLocalImport: isLocalImport ?? this.isLocalImport,
    analysisEngine: analysisEngine ?? this.analysisEngine,
    storageOrigin: storageOrigin ?? this.storageOrigin,
    remoteScanId: clearRemoteScanId ? null : remoteScanId ?? this.remoteScanId,
    catalogVersion: catalogVersion ?? this.catalogVersion,
    isSummary: isSummary ?? this.isSummary,
    summaryIngredientCount: summaryIngredientCount ?? this.summaryIngredientCount,
    summaryWarningCount: summaryWarningCount ?? this.summaryWarningCount,
    summaryHasAdditives: summaryHasAdditives ?? this.summaryHasAdditives,
    scannedAt: scannedAt ?? this.scannedAt,
    imagePath: clearImagePath ? null : imagePath ?? this.imagePath,
  );

  /// Compact index representation written once per index update so list loads
  /// avoid decoding full `labelDetails` / ingredient arrays for every scan.
  Map<String, dynamic> toIndexSummaryJson() => {
    'scanId': scanId,
    'productName': productName,
    if (normalizedBrand != null) 'brand': normalizedBrand,
    'scannedAt': scannedAt.toIso8601String(),
    if (healthRating != null) 'healthRating': healthRating,
    if (ratingValue != null) 'ratingValue': ratingValue,
    if (novaGroup != null) 'novaGroup': novaGroup,
    if (allergenEvidenceStatus != 'not_assessed') 'allergenEvidenceStatus': allergenEvidenceStatus,
    if (additives.isNotEmpty) 'additives': additives,
    if (warnings.isNotEmpty) 'warnings': warnings,
    if (labelDetailsSummary != null) 'labelDetailsSummary': labelDetailsSummary,
    if (revision != 1) 'revision': revision,
    if (isLocalImport) 'isLocalImport': true,
    if (analysisEngine != 'cloud') 'analysisEngine': analysisEngine,
    if (storageOrigin != 'remote') 'storageOrigin': storageOrigin,
    if (remoteScanId != null) 'remoteScanId': remoteScanId,
    if (catalogVersion != null) 'catalogVersion': catalogVersion,
    if (isSummary) 'isSummary': true,
    'summaryIngredientCount': effectiveIngredientCount,
    'summaryWarningCount': effectiveWarningCount,
    if (effectiveHasAdditives) 'summaryHasAdditives': true,
  };

  /// Canonical signature used to detect whether compact index metadata changed.
  String indexSignature() =>
      '$scanId|$productName|${normalizedBrand ?? ''}|${scannedAt.toIso8601String()}|'
      '${healthRating ?? ''}|${ratingValue ?? ''}|${novaGroup ?? ''}|$allergenEvidenceStatus|'
      '$effectiveIngredientCount|$effectiveWarningCount|${effectiveHasAdditives ? 1 : 0}|'
      '${isLocalImport ? 1 : 0}|$analysisEngine|$storageOrigin|${remoteScanId ?? ''}|${catalogVersion ?? ''}|${isSummary ? 1 : 0}|$revision';

  factory FoodScanResult.fromIndexSummaryJson(Map<String, dynamic> j) {
    final scanId = j['scanId'];
    if (scanId is! String || !RegExp(r'^[a-f0-9]{64}$').hasMatch(scanId)) {
      throw const FormatException('Invalid scan identifier.');
    }
    final parsedRating = j['ratingValue'] is num ? (j['ratingValue'] as num).toDouble() : null;
    final healthRating = j['healthRating'] as String?;
    final rawBrand = j['brand']?.toString().trim();
    return FoodScanResult(
      scanId: scanId,
      productName: j['productName'] as String? ?? 'Unknown Product',
      brand: (rawBrand == null || rawBrand.isEmpty) ? null : rawBrand,
      additives: (j['additives'] as List<dynamic>?)?.map((e) => e.toString()).toList() ?? const [],
      warnings: (j['warnings'] as List<dynamic>?)?.map((e) => e.toString()).toList() ?? const [],
      allergenEvidenceStatus: j['allergenEvidenceStatus'] as String? ?? 'not_assessed',
      novaGroup: (j['novaGroup'] as num?)?.toInt(),
      healthRating: healthRating,
      ratingValue:
          parsedRating ??
          (healthRating == null ? null : double.tryParse(healthRating.split('/').first.trim())),
      labelDetailsSummary: j['labelDetailsSummary'] is Map
          ? Map<String, dynamic>.from(j['labelDetailsSummary'] as Map)
          : null,
      revision: (j['revision'] as num?)?.toInt() ?? 1,
      isLocalImport: j['isLocalImport'] as bool? ?? false,
      analysisEngine: _engine(j['analysisEngine']),
      storageOrigin: _origin(j),
      remoteScanId: j['remoteScanId'] is String ? j['remoteScanId'] as String : null,
      catalogVersion: j['catalogVersion'] is String ? j['catalogVersion'] as String : null,
      isSummary: j['isSummary'] as bool? ?? false,
      summaryIngredientCount: (j['summaryIngredientCount'] as num?)?.toInt(),
      summaryWarningCount: (j['summaryWarningCount'] as num?)?.toInt(),
      summaryHasAdditives: j['summaryHasAdditives'] is bool ? j['summaryHasAdditives'] as bool : null,
      scannedAt: DateTime.tryParse(j['scannedAt'] as String? ?? '') ?? DateTime.now(),
    );
  }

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
    if (labelDetails != null) 'labelDetails': labelDetails,
    if (labelDetailsSummary != null) 'labelDetailsSummary': labelDetailsSummary,
    if (revision != 1) 'revision': revision,
    'isFixture': isFixture,
    if (isLocalImport) 'isLocalImport': true,
    if (analysisEngine != 'cloud') 'analysisEngine': analysisEngine,
    if (storageOrigin != 'remote') 'storageOrigin': storageOrigin,
    if (remoteScanId != null) 'remoteScanId': remoteScanId,
    if (catalogVersion != null) 'catalogVersion': catalogVersion,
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
      labelDetails: j['labelDetails'] is Map ? Map<String, dynamic>.from(j['labelDetails'] as Map) : null,
      labelDetailsSummary: j['labelDetailsSummary'] is Map
          ? Map<String, dynamic>.from(j['labelDetailsSummary'] as Map)
          : null,
      revision: (j['revision'] as num?)?.toInt() ?? 1,
      isFixture: j['isFixture'] as bool? ?? false,
      isLocalImport: j['isLocalImport'] as bool? ?? false,
      analysisEngine: _engine(j['analysisEngine']),
      storageOrigin: _origin(j),
      remoteScanId: j['remoteScanId'] is String ? j['remoteScanId'] as String : null,
      catalogVersion: j['catalogVersion'] is String ? j['catalogVersion'] as String : null,
      isSummary: j['isSummary'] as bool? ?? false,
      summaryIngredientCount: (j['summaryIngredientCount'] as num?)?.toInt(),
      summaryWarningCount: (j['summaryWarningCount'] as num?)?.toInt(),
      summaryHasAdditives: j['summaryHasAdditives'] is bool ? j['summaryHasAdditives'] as bool : null,
      scannedAt: DateTime.tryParse(j['scannedAt'] as String? ?? '') ?? DateTime.now(),
      imagePath: j['imagePath'] as String?,
    );
  }

  static String _engine(Object? raw) => const {'local', 'cloud', 'hybrid'}.contains(raw) ? raw as String : 'cloud';

  static String _origin(Map<String, dynamic> json) {
    if (json['isLocalImport'] == true) return 'imported';
    final raw = json['storageOrigin'];
    return const {'remote', 'device', 'imported'}.contains(raw) ? raw as String : 'remote';
  }
}
