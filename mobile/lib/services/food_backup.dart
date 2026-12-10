import '../models/food_contracts.dart';

/// A local snapshot, never a credential or a server-history upload.
Map<String, dynamic> exportFoodBackup(FoodRepository repository) => {
  'version': 2,
  'ownerUid': repository.account.uid,
  'allergies': repository.allergies.toJson(),
  'scans': repository.scans.map((scan) => _portableScan(scan.toJson())).toList(),
  // Include earned milestones with timestamps (EI-023).
  'milestones': repository
      .getMilestones()
      .where((m) => m.isEarned)
      .map((m) => {'id': m.id, 'earnedAt': m.earnedAt!.toIso8601String()})
      .toList(),
};

Map<String, dynamic> _portableScan(Map<String, dynamic> source) {
  final scan = Map<String, dynamic>.of(source)..remove('imagePath');
  final details = scan['labelDetails'];
  if (details is Map) {
    scan['labelDetails'] = Map<String, dynamic>.from(details)..remove('localPanelImages');
  }
  return scan;
}

List<FoodScanResult> validateFoodBackup(Map<String, dynamic> data, String uid) {
  if (data['version'] != 1 && data['version'] != 2 || data['ownerUid'] != uid) {
    throw const FormatException('Sign in to the account that created this backup.');
  }
  final raw = data['scans'];
  if (raw is! List || raw.length > 10000 || data['allergies'] is! Map<String, dynamic>) {
    throw const FormatException('Invalid food backup.');
  }
  FoodAllergies.fromJson(data['allergies'] as Map<String, dynamic>);
  return raw.map((item) {
    if (item is! Map<String, dynamic>) throw const FormatException('Invalid scan.');
    final scan = FoodScanResult.fromJson(_portableScan(item));
    if (scan.isFixture || !RegExp(r'^[a-f0-9]{64}$').hasMatch(scan.scanId)) {
      throw const FormatException('Invalid scan identifier.');
    }
    return scan;
  }).toList();
}

Future<void> restoreFoodBackup(Map<String, dynamic> data, FoodRepository repository) async {
  final generation = repository.accountGeneration;
  final scans = validateFoodBackup(data, repository.account.uid);
  final earned = _validateMilestones(data);
  final allergies = FoodAllergies.fromJson(data['allergies'] as Map<String, dynamic>);
  final previous = repository.captureInMemorySnapshot();
  repository.stageBackupRestore(allergies: allergies, importedScans: scans, milestones: earned);
  try {
    await repository.persistLocalSnapshot();
  } catch (_) {
    if (generation == repository.accountGeneration) repository.restoreInMemorySnapshot(previous);
    rethrow;
  }
}

Map<String, DateTime> _validateMilestones(Map<String, dynamic> data) {
  final raw = data['milestones'];
  if (raw == null && data['version'] == 1) return {};
  if (raw is! List || raw.length > FoodMilestone.catalog.length) {
    throw const FormatException('Invalid milestone metadata.');
  }
  final supported = FoodMilestone.catalog.map((m) => m.id).toSet();
  final result = <String, DateTime>{};
  final now = DateTime.now();
  for (final item in raw) {
    if (item is! Map || item['id'] is! String || item['earnedAt'] is! String) {
      throw const FormatException('Invalid milestone metadata.');
    }
    final id = item['id'] == 'grocery_pro' ? 'label_master' : item['id'] as String;
    final date = DateTime.tryParse(item['earnedAt'] as String);
    if (!supported.contains(id) ||
        result.containsKey(id) ||
        date == null ||
        date.isAfter(now) ||
        date.millisecondsSinceEpoch < 0) {
      throw const FormatException('Invalid milestone metadata.');
    }
    result[id] = date;
  }
  return result;
}
