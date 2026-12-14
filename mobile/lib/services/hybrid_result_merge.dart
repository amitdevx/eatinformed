import '../models/food_contracts.dart';

/// Cloud assistance is offered for observed information that local reading could not assess.
/// A rating is never treated as a gap because local mode does not invent one.
bool hasUsefulHybridGap(FoodScanResult local) {
  final coverage = local.labelDetails?['coverage'];
  if (coverage is! Map) return false;
  return const ['ingredients', 'nutrition', 'allergens'].any((field) {
    final value = coverage[field];
    return value == 'partial' || value == 'not_assessed' || value == 'unreadable';
  });
}

/// Keeps the photographed local evidence and local ID while attaching a remote analysis.
FoodScanResult mergeHybridResult(FoodScanResult local, FoodScanResult cloud) {
  if (local.storageOrigin != 'device' || cloud.storageOrigin != 'remote' ||
      local.scanId == cloud.scanId) {
    throw ArgumentError('Hybrid merge requires distinct local and remote scans.');
  }
  final cloudTables = cloud.labelDetails?['nutritionTables'];
  final localTables = local.labelDetails?['nutritionTables'];
  final keepLocalTables = (cloudTables is! List || cloudTables.isEmpty) &&
      localTables is List && localTables.isNotEmpty;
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
    nutrition: cloud.nutrition.isNotEmpty ? cloud.nutrition : local.nutrition,
    structuredNutrition: cloud.structuredNutrition.isNotEmpty
        ? cloud.structuredNutrition : local.structuredNutrition,
    labelDetails: {
      ...?cloud.labelDetails,
      if (keepLocalTables) 'nutritionTables': localTables,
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
      if (nextAvailableAt != null) 'hybridNextAvailableAt': nextAvailableAt,
    });
