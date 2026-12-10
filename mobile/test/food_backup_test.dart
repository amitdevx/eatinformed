import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:eatinformed/services/backup_zip.dart';
import 'package:eatinformed/services/media_store.dart';
import 'package:eatinformed/state/moments_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';
import 'package:eatinformed/models/food_contracts.dart';
import 'package:eatinformed/services/food_backup.dart';

class _FailingWritePrefsStore extends SharedPreferencesStorePlatform {
  _FailingWritePrefsStore(this.delegate);
  final SharedPreferencesStorePlatform delegate;

  @override
  Future<bool> clear() => delegate.clear();

  @override
  Future<Map<String, Object>> getAll() => delegate.getAll();

  @override
  Future<bool> remove(String key) => delegate.remove(key);

  @override
  Future<bool> setValue(String valueType, String key, Object value) async => false;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('portable backups strip local evidence paths on export and import', () async {
    SharedPreferences.setMockInitialValues({});
    final repository = FoodRepository.instance;
    await repository.setAccount(const FoodAccount(uid: 'panel-backup-owner', isGuest: true));
    final scan = FoodScanResult(
      scanId: 'b' * 64,
      productName: 'Test label',
      scannedAt: DateTime(2026, 11, 30),
      imagePath: '/another-owner/primary.jpg',
      labelDetails: {
        'sourcePanels': [{'panelId': 'primary'}],
        'localPanelImages': {'primary': {'path': '/another-owner/panel.jpg'}},
      },
    );
    repository.addScan(scan);

    final backup = exportFoodBackup(repository);
    final exported = (backup['scans'] as List).single as Map;
    expect(exported.containsKey('imagePath'), isFalse);
    expect((exported['labelDetails'] as Map).containsKey('localPanelImages'), isFalse);
    expect(scan.labelDetails!['localPanelImages'], isNotNull);

    final imported = validateFoodBackup({...backup, 'scans': [scan.toJson()]}, repository.account.uid).single;
    expect(imported.imagePath, isNull);
    expect(imported.labelDetails!['localPanelImages'], isNull);
    expect(imported.labelDetails!['sourcePanels'], scan.labelDetails!['sourcePanels']);
  });

  test('invalid milestone metadata rejects the whole backup before editing preferences', () async {
    SharedPreferences.setMockInitialValues({});
    final repo = FoodRepository.instance;
    await repo.setAccount(const FoodAccount(uid: 'validation-owner', isGuest: true));
    repo.setAllergies(const FoodAllergies(items: ['Milk']));
    for (final milestone in [
      {'id': 'invented_award', 'earnedAt': '2026-01-01T00:00:00Z'},
      {'id': 'welcome', 'earnedAt': 'not-a-date'},
      {'id': 'welcome', 'earnedAt': '2999-01-01T00:00:00Z'},
    ]) {
      final backup = {
        'version': 2,
        'ownerUid': repo.account.uid,
        'scans': <dynamic>[],
        'allergies': {
          'items': ['Soy'],
        },
        'milestones': [milestone],
      };
      await expectLater(restoreFoodBackup(backup, repo), throwsFormatException);
      expect(repo.allergies.items, ['Milk']);
      expect(repo.getMilestones().every((m) => !m.isEarned), isTrue);
    }
  });
  test('food backup roundtrip preserves preferences without restoring identity', () async {
    SharedPreferences.setMockInitialValues({});
    final repository = FoodRepository.instance;
    await repository.setAccount(const FoodAccount(uid: 'backup-owner', isGuest: true));
    repository.setAllergies(
      FoodAllergies.fromJson({
        'items': ['Milk'],
      }),
    );
    repository.addScan(
      FoodScanResult(scanId: 'a' * 64, productName: 'Test label', scannedAt: DateTime(2026, 11, 30)),
    );
    final backup = exportFoodBackup(repository);
    expect(backup.containsKey('token'), isFalse);
    expect(backup.containsKey('account'), isFalse);
    await restoreFoodBackup(backup, repository);
    expect(repository.account.uid, 'backup-owner');
    expect(repository.allergies.items, ['Milk']);
    expect(repository.scans.length, 1);
    await repository.setAccount(const FoodAccount(uid: 'different-owner', isGuest: true));
    await expectLater(restoreFoodBackup(backup, repository), throwsFormatException);
    expect(repository.scans, isEmpty);
  });

  test('Restoring a scoped ZIP preserves another owner’s files and persists restored Moments', () async {
    final dir = await Directory.systemTemp.createTemp('food-backup-owners-');
    addTearDown(() async {
      MediaStore.directory = null;
      await dir.delete(recursive: true);
    });
    MediaStore.directory = dir.path;
    final unrelated = await File('${dir.path}/moment-other.jpg').writeAsBytes([1, 2, 3]);
    final repo = FoodRepository.instance;
    const owner = FoodAccount(uid: 'zip-owner', isGuest: true);
    SharedPreferences.setMockInitialValues({
      MomentsStore.storageKey: '[{"d":"2026-01-01","f":"moment-other.jpg"}]',
    });
    await repo.setAccount(owner);
    await momentsStore.ensureLoaded();
    expect(momentsStore.moments, isEmpty);

    final archive = Archive()
      ..addFile(
        ArchiveFile.string(
          kBackupJsonEntry,
          jsonEncode({
            'foodAccountData': {
              'version': 2,
              'ownerUid': owner.uid,
              'milestones': [],
              'scans': [],
              'allergies': {'items': []},
            },
            'moments': [
              {'d': '2026-01-01', 'f': 'backup-photo.jpg'},
            ],
            'momentMedia': {'backup-photo.jpg': 'moments/photo.jpg'},
          }),
        ),
      )
      ..addFile(ArchiveFile.noCompress('moments/photo.jpg', 3, Uint8List.fromList([4, 5, 6])));
    final zip = ZipEncoder().encodeBytes(archive);
    expect(await restoreBackupZip(zip), isTrue);
    final imported = momentsStore.moments.single.file;
    expect(await MediaStore.readBytes(imported), [4, 5, 6]);
    expect(await unrelated.readAsBytes(), [1, 2, 3]);

    await repo.setAccount(FoodAccount.signedOut);
    await repo.setAccount(owner);
    await momentsStore.ensureLoaded();
    expect(momentsStore.moments.single.file, imported);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(MomentsStore.storageKey), contains('moment-other.jpg'));
  });

  test(
    'imported backup scans do not unlock verified-only scan achievements or leak on failed commit',
    () async {
      SharedPreferences.setMockInitialValues({});
      final repo = FoodRepository.instance;
      await repo.setAccount(const FoodAccount(uid: 'backup-rollback-owner', isGuest: true));
      repo.setAllergies(const FoodAllergies(items: ['Milk']));

      final backup = {
        'version': 2,
        'ownerUid': repo.account.uid,
        'allergies': {
          'items': ['Soy'],
        },
        'scans': [
          FoodScanResult(
            scanId: 'f' * 64,
            productName: 'Imported Snack',
            additives: const ['Citric Acid'],
            scannedAt: DateTime(2025, 1, 1),
          ).toJson(),
        ],
        'milestones': [
          {'id': 'grocery_pro', 'earnedAt': '2025-02-01T00:00:00.000Z'},
        ],
      };

      await restoreFoodBackup(backup, repo);
      expect(repo.scans.single.isLocalImport, isTrue);
      expect(repo.getMilestones().firstWhere((m) => m.id == 'first_scan').isEarned, isFalse);
      expect(repo.getMilestones().firstWhere((m) => m.id == 'additive_detective').isEarned, isFalse);
      expect(repo.getMilestones().firstWhere((m) => m.id == 'label_master').isEarned, isTrue);

      final originalStore = SharedPreferencesStorePlatform.instance;
      SharedPreferencesStorePlatform.instance = _FailingWritePrefsStore(originalStore);
      addTearDown(() => SharedPreferencesStorePlatform.instance = originalStore);
      final nextBackup = {
        'version': 2,
        'ownerUid': repo.account.uid,
        'allergies': {
          'items': ['Eggs'],
        },
        'scans': <dynamic>[],
        'milestones': <dynamic>[],
      };
      await expectLater(restoreFoodBackup(nextBackup, repo), throwsStateError);
      expect(repo.allergies.items, ['Soy']);
      expect(repo.scans, hasLength(1));
    },
  );
}
