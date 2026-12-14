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
  return cloud.copyWith(
    scanId: local.scanId,
    scannedAt: local.scannedAt,
    imagePath: local.imagePath,
    analysisEngine: 'hybrid',
    storageOrigin: 'device',
    remoteScanId: cloud.scanId,
    catalogVersion: local.catalogVersion,
    ingredients: cloud.ingredients.isNotEmpty ? cloud.ingredients : local.ingredients,
    labelDetails: {
      ...?cloud.labelDetails,
      'localObservedEvidence': local.labelDetails,
      'hybridStatus': 'enhanced',
      'fieldProvenance': {
        'local': ['ocrLines', 'observedBarcode', 'catalogReference'],
        'cloud': ['analysis', 'nutrition', 'allergens', 'additives'],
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
