import '../models/food_contracts.dart';

/// Cloud assistance is offered for observed information that local reading could not assess.
/// A rating is never treated as a gap because local mode does not invent one.
bool hasUsefulHybridGap(FoodScanResult local) {
  final coverage = local.labelDetails?['coverage'];
  final lines = local.labelDetails?['ocrLines'];
  if (coverage is! Map || lines is! List || lines.isEmpty) return false;
  // A different, unphotographed panel needs a new photo. Only offer a
  // second reading of evidence that was present but could not be resolved.
  return local.labelDetails?['unreadableNutritionRows'] == true ||
      local.labelDetails?['unreadableIngredientRows'] == true ||
      const ['ingredients', 'nutrition', 'allergens']
          .any((field) => coverage[field] == 'unreadable');
}

String? _barcode(FoodScanResult result) {
  final identity = result.labelDetails?['identity'];
  if (identity is! Map) return null;
  final value = identity['barcodeRaw']?.toString();
  return value != null && RegExp(r'^\d{8,14}$').hasMatch(value) ? value : null;
}

Set<String> _nutritionBasis(FoodScanResult result) {
  final tables = result.labelDetails?['nutritionTables'];
  if (tables is! List) return {};
  return {
    for (final table in tables.whereType<Map>())
      for (final column in (table['columns'] is List ? table['columns'] as List : const []).whereType<Map>())
        if (column['basis'] is String && column['basis'] != 'unknown')
          '${table['state'] ?? 'unknown'}:${column['basis']}',
  };
}

bool _conflicts(FoodScanResult local, FoodScanResult cloud) {
  final localBarcode = _barcode(local);
  final cloudBarcode = _barcode(cloud);
  if (localBarcode != null && cloudBarcode != null &&
      localBarcode.padLeft(14, '0') != cloudBarcode.padLeft(14, '0')) {
    return true;
  }
  final localBasis = _nutritionBasis(local);
  final cloudBasis = _nutritionBasis(cloud);
  if (localBasis.isNotEmpty && cloudBasis.isNotEmpty &&
      (localBasis.length != cloudBasis.length || !localBasis.containsAll(cloudBasis))) {
    return true;
  }
  if (localBasis.any((basis) => basis.endsWith(':serving')) && cloudBasis.isNotEmpty) {
    String? metric(FoodScanResult result) {
      final definitions = result.labelDetails?['servingDefinitions'];
      if (definitions is! List || definitions.length != 1 || definitions.single is! Map) return null;
      return (definitions.single as Map)['metricRaw']?.toString().toLowerCase().replaceAll(RegExp(r'\s+'), '');
    }
    final size = metric(local);
    if (size == null || size.isEmpty || metric(cloud) != size) return true;
  }
  final localCatalogName = local.labelDetails?['catalogReferenceOnly'] == true
      ? local.productName.trim().toLowerCase() : '';
  final cloudName = cloud.productName.trim().toLowerCase();
  return localCatalogName.isNotEmpty && cloudName.isNotEmpty &&
      localCatalogName != cloudName && (localBarcode == null || cloudBarcode == null);
}

/// Keeps the photographed local evidence and local ID while attaching a remote analysis.
FoodScanResult mergeHybridResult(FoodScanResult local, FoodScanResult cloud) {
  if (local.storageOrigin != 'device' || cloud.storageOrigin != 'remote' ||
      local.scanId == cloud.scanId) {
    throw ArgumentError('Hybrid merge requires distinct local and remote scans.');
  }
  if (_conflicts(local, cloud)) {
    return local.copyWith(
      analysisEngine: 'hybrid',
      remoteScanId: cloud.scanId,
      labelDetails: {
        ...?local.labelDetails,
        'hybridStatus': 'conflict_review',
        'cloudCandidate': {
          'productName': cloud.productName,
          'barcodeRaw': _barcode(cloud),
          'nutritionBasis': _nutritionBasis(cloud).toList(),
        },
      },
    );
  }
  final localTables = local.labelDetails?['nutritionTables'];
  final keepLocalTables = localTables is List && localTables.isNotEmpty;
  final keepLocalNutrition = keepLocalTables ||
      (cloud.nutrition.isEmpty && local.nutrition.isNotEmpty);
  return cloud.copyWith(
    scanId: local.scanId,
    scannedAt: local.scannedAt,
    imagePath: local.imagePath,
    analysisEngine: 'hybrid',
    storageOrigin: 'device',
    remoteScanId: cloud.scanId,
    catalogVersion: local.catalogVersion,
    ingredients: cloud.ingredients.isNotEmpty ? cloud.ingredients : local.ingredients,
    additives: cloud.additives.isNotEmpty ? cloud.additives : local.additives,
    warnings: {...local.warnings, ...cloud.warnings}.toList(),
    containsStatements: {...local.containsStatements, ...cloud.containsStatements}.toList(),
    mayContainStatements: {...local.mayContainStatements, ...cloud.mayContainStatements}.toList(),
    allergenEvidenceStatus: cloud.allergenEvidenceStatus != 'not_assessed'
        ? cloud.allergenEvidenceStatus : local.allergenEvidenceStatus,
    nutrition: keepLocalNutrition ? local.nutrition :
        cloud.nutrition.isNotEmpty ? cloud.nutrition : local.nutrition,
    structuredNutrition: keepLocalNutrition ? local.structuredNutrition :
        cloud.structuredNutrition.isNotEmpty
        ? cloud.structuredNutrition : local.structuredNutrition,
    labelDetails: {
      ...?cloud.labelDetails,
      if (keepLocalTables) ...{
        'nutritionTables': localTables,
        if (local.labelDetails?['unreadableNutritionRows'] == true) 'unreadableNutritionRows': true,
        'nutritionCellProvenance': local.labelDetails?['nutritionCellProvenance'],
        'servingDefinitions': local.labelDetails?['servingDefinitions'] ?? const [],
        'nutritionNormalized': local.labelDetails?['nutritionNormalized'],
      },
      if (cloud.ingredients.isEmpty) ...{
        'ingredientTreeFromObservedList': true,
        'ingredientTree': null,
        'ingredientsRaw': local.labelDetails?['ingredientsRaw'],
      },
      'localObservedEvidence': local.labelDetails,
      'hybridStatus': 'enhanced',
      'fieldProvenance': {
        'local': ['ocrLines', 'observedBarcode', 'catalogReference',
          if (keepLocalNutrition) 'nutrition'],
        'cloud': ['analysis', if (!keepLocalNutrition) 'nutrition',
          if (cloud.allergenEvidenceStatus != 'not_assessed') 'allergens',
          if (cloud.additives.isNotEmpty) 'additives'],
      },
      if (local.labelDetails?['localPanelImages'] != null)
        'localPanelImages': local.labelDetails!['localPanelImages'],
    },
  );
}

FoodScanResult withHybridStatus(FoodScanResult local, String status, {int? nextAvailableAt}) =>
    local.copyWith(labelDetails: {
      ...?local.labelDetails,
      'hybridStatus': status,
      'hybridNextAvailableAt': ?nextAvailableAt,
    });
