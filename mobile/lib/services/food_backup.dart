import '../models/food_contracts.dart';

/// A local snapshot, never a credential or a server-history upload.
Map<String, dynamic> exportFoodBackup(FoodRepository repository) => {
  'version': 1,
  'ownerUid': repository.account.uid,
  'allergies': repository.allergies.toJson(),
  'scans': repository.scans.map((scan) => scan.toJson()..remove('imagePath')).toList(),
};

List<FoodScanResult> validateFoodBackup(Map<String, dynamic> data, String uid) {
  if (data['version'] != 1 || data['ownerUid'] != uid) {
    throw const FormatException('Sign in to the account that created this backup.');
  }
  final raw = data['scans'];
  if (raw is! List || raw.length > 10000 || data['allergies'] is! Map<String, dynamic>) {
    throw const FormatException('Invalid food backup.');
  }
  FoodAllergies.fromJson(data['allergies'] as Map<String, dynamic>);
  return raw.map((item) {
    if (item is! Map<String, dynamic>) throw const FormatException('Invalid scan.');
    final json = Map<String, dynamic>.from(item)..remove('imagePath');
    final scan = FoodScanResult.fromJson(json);
    if (scan.isFixture || !RegExp(r'^[a-f0-9]{64}$').hasMatch(scan.scanId)) {
      throw const FormatException('Invalid scan identifier.');
    }
    return scan;
  }).toList();
}

Future<void> restoreFoodBackup(Map<String, dynamic> data, FoodRepository repository) async {
  final scans = validateFoodBackup(data, repository.account.uid);
  repository.setAllergies(FoodAllergies.fromJson(data['allergies'] as Map<String, dynamic>));
  for (final scan in scans) {
    repository.addScan(scan);
  }
  await repository.persistLocalSnapshot();
}
