import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:eatinformed/app/eatinformed_app.dart';
import 'package:eatinformed/models/food_contracts.dart';
import 'package:eatinformed/l10n/l10n.dart';
import 'package:eatinformed/screens/onboarding_screen.dart';
import 'package:eatinformed/screens/profile_screen.dart';
import 'package:eatinformed/screens/scan_history_screen.dart';
import 'package:eatinformed/screens/settings_screen.dart';
import 'package:eatinformed/services/food_account_media.dart';
import 'package:eatinformed/services/food_auth_service.dart';
import 'package:eatinformed/services/food_scan_service.dart';
import 'package:eatinformed/services/label_intelligence.dart';
import 'package:eatinformed/services/legacy_migration.dart';
import 'package:eatinformed/services/local_store.dart';
import 'package:eatinformed/services/media_store.dart';
import 'package:eatinformed/state/app_settings.dart';
import 'package:eatinformed/state/moments_store.dart';
import 'package:eatinformed/theme/app_theme.dart';
import 'package:eatinformed/widgets/allergy_editor.dart';
import 'package:eatinformed/widgets/food_result/ingredient_explorer_card.dart';
import 'package:eatinformed/widgets/food_result/nutrition_calculator_section.dart';
import 'package:eatinformed/widgets/ui_kit.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('Final server history page evicts unseen older cache and retains refreshed records', () async {
    final repo = FoodRepository.instance;
    const owner = FoodAccount(
      uid: 'history-reconciliation-owner',
      isGuest: false,
      state: AccountState.signedIn,
    );
    await repo.setAccount(owner);
    final latest = FoodScanResult(
      scanId: 'a' * 64,
      productName: 'Latest scan',
      scannedAt: DateTime.utc(2026),
    );
    final older = FoodScanResult(scanId: 'b' * 64, productName: 'Older scan', scannedAt: DateTime.utc(2025));
    final removed = FoodScanResult(
      scanId: 'c' * 64,
      productName: 'Removed scan',
      scannedAt: DateTime.utc(2024),
    );
    repo.applyServerHistoryPage([latest, older, removed], replace: true, historyEpoch: 1);
    await repo.persistLocalSnapshot();
    repo.applyServerHistoryPage([latest], replace: true, hasMore: true, historyEpoch: 1);
    expect(repo.scans.map((scan) => scan.scanId), contains(removed.scanId));

    repo.applyServerHistoryPage(
      [older.copyWith(productName: 'Updated scan', revision: 2, isSummary: true)],
      replace: false,
      historyEpoch: 1,
    );
    expect(repo.scans.map((scan) => scan.productName), ['Latest scan', 'Updated scan']);
    await repo.persistLocalSnapshot();
    await repo.setAccount(FoodAccount.signedOut);
    await repo.setAccount(owner);
    expect(repo.scans.map((scan) => scan.productName), ['Latest scan', 'Updated scan']);
    final detail = await repo.ensureScanDetailLoaded(older.scanId);
    expect(detail?.revision, 2);
    expect(detail?.isSummary, isTrue);
  });

  test('New server history epoch evicts older remote cache while keeping local imports', () async {
    final repo = FoodRepository.instance;
    final old = FoodScanResult(scanId: 'a' * 64, productName: 'Old scan', scannedAt: DateTime.utc(2025));
    final current = FoodScanResult(scanId: 'b' * 64, productName: 'New scan', scannedAt: DateTime.utc(2026));
    final imported = FoodScanResult(
      scanId: 'c' * 64,
      productName: 'Local import',
      scannedAt: DateTime.utc(2024),
      isLocalImport: true,
    );
    const owner = FoodAccount(uid: 'epoch-test-owner', isGuest: false, state: AccountState.signedIn);
    await repo.setAccount(owner);
    repo.addScan(imported);
    repo.applyServerHistoryPage([old], replace: true, historyEpoch: 1);
    await repo.persistLocalSnapshot();
    await repo.setAccount(FoodAccount.signedOut);
    await repo.setAccount(owner);
    expect(repo.historyEpoch, 1);
    expect(repo.scans.map((scan) => scan.scanId), contains(old.scanId));
    repo.applyServerHistoryPage([current], replace: true, hasMore: true, historyEpoch: 2);
    expect(repo.scans.map((scan) => scan.scanId), unorderedEquals([current.scanId, imported.scanId]));
  });

  setUpAll(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    const docsChannel = MethodChannel('plugins.flutter.io/path_provider');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      docsChannel,
      (_) async => Directory.systemTemp.path,
    );
    const authChannel = MethodChannel('com.eatinformed.app/auth');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      authChannel,
      (_) async => null,
    );
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    await Store.instance.init();
    await FoodRepository.instance.reset();
    FoodAccountMedia.resetInMemoryStateForTest();
    momentsStore.resetForTest();
    FoodAuthService.instance.testHandler = null;
    FoodAuthService.instance.testProfileHandler = null;
    FoodScanService.instance.testHistoryHandler = null;
    appSettings.resetRoute('home');
    appSettings.setThemePref('system');
    appSettings.setCalmMotion(false);
    appSettings.onboarded = true;
    appSettings.lowEndAsked = true;
  });

  tearDown(() {
    FoodAuthService.instance.testHandler = null;
    FoodAuthService.instance.testProfileHandler = null;
    FoodScanService.instance.testHistoryHandler = null;
  });

  testWidgets('History clear can be canceled or retried and ignores a late page', (tester) async {
    const owner = FoodAccount(uid: 'history-clear-owner', isGuest: false, state: AccountState.signedIn);
    final repo = FoodRepository.instance;
    await repo.setAccount(owner);
    await const FlutterSecureStorage().write(
      key: 'auth_session',
      value: jsonEncode({
        'v': 1,
        'token': 'fixture-token',
        'uid': owner.uid,
        'isGuest': false,
        'expiresAt': DateTime.now().add(const Duration(hours: 1)).millisecondsSinceEpoch,
      }),
    );
    const remoteId = 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';
    var attempts = 0;
    final latePage = Completer<Map<String, dynamic>>();
    var requestedOlderPage = false;
    FoodScanService.instance.testHistoryHandler = (method, {cursor, id}) async {
      if (method == 'DELETE') {
        expect(id, 'ALL');
        if (++attempts == 1) throw StateError('History service unavailable');
        return {'historyEpoch': 2, 'totalScans': 0};
      }
      if (cursor != null) {
        requestedOlderPage = true;
        return latePage.future;
      }
      return {
        'nextCursor': 'older-page',
        'items': [
          {'id': remoteId, 'productName': 'Saved scan', 'timestamp': 1800000000000, 'isSummary': true},
        ],
        'historyEpoch': 1,
      };
    };

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark,
        home: const Scaffold(body: ScanHistoryScreen()),
      ),
    );
    await tester.pumpAndSettle();
    final clear = find.bySemanticsLabel('Delete all server history');
    await tester.tap(clear);
    await tester.pumpAndSettle();
    await tester.tap(find.text(t.cancel));
    await tester.pumpAndSettle();
    expect(attempts, 0);
    expect(find.text('Saved scan'), findsOneWidget);

    for (var attempt = 1; attempt <= 2; attempt++) {
      if (attempt == 2) {
        final older = find.text(t.foodLoadMoreScans);
        await tester.ensureVisible(older);
        await tester.tap(older);
        await tester.pump();
        expect(requestedOlderPage, isTrue);
      }
      await tester.tap(clear);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      await tester.tap(find.text('Delete All'));
      await tester.pumpAndSettle();
      expect(attempts, attempt);
      expect(find.text('Saved scan'), attempt == 1 ? findsOneWidget : findsNothing);
    }
    latePage.complete({
      'items': [
        {'id': 'b' * 64, 'productName': 'Late scan', 'timestamp': 1700000000000, 'isSummary': true},
      ],
      'nextCursor': 'another-old-page',
      'historyEpoch': 1,
    });
    await tester.pumpAndSettle();
    expect(find.text('Late scan'), findsNothing);
    expect(find.text(t.foodLoadMoreScans), findsNothing);
    expect(repo.scans, isEmpty);
    expect(repo.historyEpoch, 2);
    expect(repo.serverTotalScans, 0);
    await tester.pumpWidget(const SizedBox.shrink());
    await repo.setAccount(FoodAccount.signedOut);
    await repo.setAccount(owner);
    expect(repo.scans, isEmpty);
    expect(repo.historyEpoch, 2);
  });

  for (final cacheOnly in [false, true]) {
    testWidgets('Late history page cannot undo ${cacheOnly ? 'cache clearing' : 'single-scan deletion'}', (
      tester,
    ) async {
      const owner = FoodAccount(uid: 'history-mutation-owner', isGuest: false, state: AccountState.signedIn);
      final repo = FoodRepository.instance;
      await repo.setAccount(owner);
      await const FlutterSecureStorage().write(
        key: 'auth_session',
        value: jsonEncode({
          'v': 1,
          'token': 'fixture-token',
          'uid': owner.uid,
          'isGuest': false,
          'expiresAt': DateTime.now().add(const Duration(hours: 1)).millisecondsSinceEpoch,
        }),
      );
      final scanId = 'a' * 64;
      final scan = {'id': scanId, 'productName': 'Saved scan', 'timestamp': 1800000000000, 'isSummary': true};
      final latePage = Completer<Map<String, dynamic>>();
      final deletes = <String?>[];
      var requestedOlderPage = false;
      FoodScanService.instance.testHistoryHandler = (method, {cursor, id}) async {
        if (method == 'DELETE') {
          deletes.add(id);
          return {'totalScans': 0};
        }
        if (cursor != null) {
          requestedOlderPage = true;
          return latePage.future;
        }
        return {
          'items': [scan],
          'historyEpoch': 1,
          'totalScans': 1,
          'nextCursor': 'older',
        };
      };
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark,
          home: const Scaffold(body: ScanHistoryScreen()),
        ),
      );
      await tester.pumpAndSettle();
      final older = find.text(t.foodLoadMoreScans);
      await tester.ensureVisible(older);
      await tester.tap(older);
      await tester.pump();
      expect(requestedOlderPage, isTrue);

      final action = cacheOnly
          ? find.bySemanticsLabel(t.foodClearCache)
          : find.byTooltip('Delete scan from server history');
      await tester.ensureVisible(action);
      await tester.tap(action);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      await tester.tap(find.text(cacheOnly ? 'Clear Cache' : t.delete));
      await tester.pumpAndSettle();
      expect(deletes, cacheOnly ? isEmpty : [scanId]);

      latePage.complete({
        'items': [scan],
        'historyEpoch': 1,
        'totalScans': 1,
        'nextCursor': 'late-cursor',
      });
      await tester.pumpAndSettle();
      expect(find.text('Saved scan'), findsNothing);
      expect(repo.serverTotalScans, cacheOnly ? 1 : 0);
      await tester.pumpWidget(const SizedBox.shrink());
      await repo.setAccount(FoodAccount.signedOut);
      await repo.setAccount(owner);
      expect(repo.scans, isEmpty);
    });
  }

  testWidgets('Expired history cursor reloads the first page and drops stale scans', (tester) async {
    await FoodRepository.instance.setAccount(
      const FoodAccount(uid: 'history-cursor-owner', isGuest: false, state: AccountState.signedIn),
    );
    final requests = <String?>[];
    FoodScanService.instance.testHistoryHandler = (method, {cursor, id}) async {
      requests.add(cursor);
      if (cursor != null) throw const FoodHistoryChanged();
      final refreshed = requests.length > 1;
      return {
        'items': [
          {
            'id': (refreshed ? 'b' : 'a') * 64,
            'productName': refreshed ? 'Current scan' : 'Cleared scan',
            'timestamp': DateTime.utc(2026).millisecondsSinceEpoch,
            'isSummary': true,
          },
        ],
        'historyEpoch': refreshed ? 2 : 1,
        'nextCursor': refreshed ? null : 'expired-cursor',
      };
    };

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark,
        home: const Scaffold(body: ScanHistoryScreen()),
      ),
    );
    await tester.pumpAndSettle();
    final loadMore = find.text(t.foodLoadMoreScans);
    await tester.ensureVisible(loadMore);
    await tester.tap(loadMore);
    await tester.pumpAndSettle();

    expect(requests, [null, 'expired-cursor', null]);
    expect(find.text('Current scan'), findsOneWidget);
    expect(find.text('Cleared scan'), findsNothing);
    expect(loadMore, findsNothing);
  });

  testWidgets(
    'AUD-001/UF-005: member & guest logout routes to onboarding auth step and preserves device settings',
    (tester) async {
      appSettings.setThemePref('amoled');
      appSettings.setCalmMotion(true);
      await FoodRepository.instance.setAccount(
        const FoodAccount(uid: 'member-1', isGuest: false, name: 'Member', state: AccountState.signedIn),
      );
      await FoodRepository.instance.markAccountOnboarded();

      await tester.pumpWidget(const EatInformedApp());
      await tester.pumpAndSettle();

      expect(find.byType(OnboardingScreen), findsNothing);
      await tester.runAsync(() async {
        await FoodAuthService.instance.signOut();
      });
      appSettings.clearProfileForSignOut();
      await tester.pumpAndSettle();

      expect(find.byType(OnboardingScreen), findsOneWidget);
      final onboard = tester.widget<OnboardingScreen>(find.byType(OnboardingScreen));
      expect(onboard.initialStep, 1);
      expect(appSettings.themePref, 'amoled');
      expect(appSettings.calmMotion, isTrue);

      await tester.runAsync(() async {
        await FoodAuthService.instance.startLocalGuestSession();
        await FoodRepository.instance.markAccountOnboarded();
      });
      await tester.pumpAndSettle();
      expect(find.byType(OnboardingScreen), findsNothing);

      await tester.runAsync(() async {
        await FoodAuthService.instance.resetGuestProfile();
      });
      appSettings.clearProfileForSignOut();
      await tester.pumpAndSettle();
      expect(find.byType(OnboardingScreen), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  test(
    'AUD-002/AUD-008/UF-027: account deletion captures deleted UID, supports pending resume, and isolates unrelated UIDs',
    () async {
      final deletedUid = 'user-to-delete';
      final unrelatedUid = '${deletedUid}_other-member';
      SharedPreferences.setMockInitialValues({
        'food_scan_item_${unrelatedUid}_${'d' * 64}': 'unrelated cached scan',
        'food_scans_$unrelatedUid':
            '[{"scanId":"${'d' * 64}","productName":"Safe","scannedAt":"2026-01-01T00:00:00Z"}]',
        MomentsStore.scopedStorageKey(unrelatedUid): '[{"d":"2026-01-01T00:00:00Z","f":"other.jpg"}]',
      });
      await FoodRepository.instance.setAccount(
        FoodAccount(uid: deletedUid, isGuest: false, state: AccountState.signedIn),
      );
      FoodRepository.instance.addScan(
        FoodScanResult(scanId: 'a' * 64, productName: 'Oats', scannedAt: DateTime.utc(2026, 12, 1)),
      );
      await FoodRepository.instance.persistLocalSnapshot();

      final expiry = DateTime.now().add(const Duration(hours: 1)).millisecondsSinceEpoch;
      await FlutterSecureStorage().write(
        key: 'auth_session',
        value: jsonEncode({'v': 1, 'token': 'tok', 'expiresAt': expiry, 'uid': deletedUid, 'isGuest': false}),
      );

      var attempts = 0;
      String? savedReceipt;
      FoodAuthService.instance.testProfileHandler = (method, token, body) async {
        attempts++;
        if (method == 'DELETE' && attempts == 1) {
          savedReceipt = body?['key'] as String;
          expect(savedReceipt, hasLength(32));
          throw const MobileAuthHttpException(
            503,
            'Interrupted cleanup',
            code: 'deletion_incomplete',
            uid: 'user-to-delete',
          );
        }
        if (method == 'DELETE' && attempts == 2) {
          expect(token, isEmpty);
          expect(body?['uid'], deletedUid);
          expect(body?['receipt'], savedReceipt);
          return {'status': 'success', 'uid': deletedUid};
        }
        return {'status': 'success'};
      };

      await expectLater(
        FoodAuthService.instance.deleteAccountOnServer(),
        throwsA(
          isA<MobileAuthHttpException>().having(
            (e) => e.isDeletionIncomplete,
            'isDeletionIncomplete',
            isTrue,
          ),
        ),
      );

      final pending = await FoodAuthService.instance.getPendingDeletionReceipt();
      expect(pending?.uid, deletedUid);
      expect(pending?.receipt, savedReceipt);

      expect(FoodRepository.instance.account.state, AccountState.signedOut);
      await FoodRepository.instance.setAccount(
        FoodAccount(uid: unrelatedUid, isGuest: false, state: AccountState.signedIn),
      );
      await FlutterSecureStorage().write(
        key: 'auth_session',
        value: jsonEncode({
          'v': 1,
          'token': 'other-session-token',
          'expiresAt': expiry,
          'uid': unrelatedUid,
          'isGuest': false,
        }),
      );

      final completedUid = await FoodAuthService.instance.deleteAccountOnServer();
      expect(completedUid, deletedUid);
      expect(FoodRepository.instance.account.uid, unrelatedUid);
      expect(FoodRepository.instance.account.state, AccountState.signedIn);
      expect(await FoodAuthService.instance.getSessionToken(), 'other-session-token');
      expect(await FoodAuthService.instance.getPendingDeletionReceipt(), isNull);

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('food_scan_index_$deletedUid'), isNull);
      expect(prefs.getString(MomentsStore.scopedStorageKey(deletedUid)), isNull);
      expect(prefs.getString('food_scan_index_$unrelatedUid'), isNotNull);
      expect(FoodRepository.instance.scans.single.productName, 'Safe');
      expect(prefs.getString('food_scan_item_${unrelatedUid}_${'d' * 64}'), isNotNull);
      expect(prefs.getString(MomentsStore.scopedStorageKey(unrelatedUid)), isNotNull);
    },
  );

  test('UF-027: failed local media purge retains the deletion receipt for retry', () async {
    const uid = 'deleted-member-with-photo';
    const receipt = '0123456789abcdef0123456789abcdef';
    const filename = 'deleted-member-photo.jpg';
    final key = MomentsStore.scopedStorageKey(uid);
    SharedPreferences.setMockInitialValues({key: '[{"d":"2026-01-01T00:00:00Z","f":"$filename"}]'});
    await FlutterSecureStorage().write(
      key: 'pending_account_deletion',
      value: jsonEncode({'uid': uid, 'receipt': receipt}),
    );
    var deletionRequests = 0;
    FoodAuthService.instance.testProfileHandler = (method, token, body) async {
      expect(method, 'DELETE');
      expect(token, isEmpty);
      expect(body?['uid'], uid);
      expect(body?['receipt'], receipt);
      deletionRequests++;
      return {'status': 'success', 'uid': uid};
    };

    final mediaDirectory = await Directory.systemTemp.createTemp('account-deletion-');
    addTearDown(() async {
      MediaStore.directory = null;
      await mediaDirectory.delete(recursive: true);
    });
    final photo = await File('${mediaDirectory.path}/$filename').create();
    MediaStore.directory = null;

    await expectLater(FoodAuthService.instance.deleteAccountOnServer(), throwsStateError);
    final prefs = await SharedPreferences.getInstance();
    expect(await FoodAuthService.instance.getPendingDeletionReceipt(), isNotNull);
    expect(prefs.getString(key), isNotNull);
    expect(await photo.exists(), isTrue);

    MediaStore.directory = mediaDirectory.path;
    expect(await FoodAuthService.instance.deleteAccountOnServer(), uid);
    expect(deletionRequests, 2);
    expect(await photo.exists(), isFalse);
    expect(prefs.getString(key), isNull);
    expect(await FoodAuthService.instance.getPendingDeletionReceipt(), isNull);
  });

  test('UF-029: restoreAccount detects online 409 account_deleting revocation', () async {
    final expiry = DateTime.now().add(const Duration(hours: 1)).millisecondsSinceEpoch;
    FlutterSecureStorage.setMockInitialValues({
      'auth_session': jsonEncode({
        'v': 1,
        'token': 'live-tok',
        'expiresAt': expiry,
        'uid': 'revoked-u',
        'isGuest': false,
      }),
    });
    SharedPreferences.setMockInitialValues({
      'auth_user': jsonEncode(
        const FoodAccount(uid: 'revoked-u', isGuest: false, state: AccountState.signedIn).toJson(),
      ),
    });
    FoodAuthService.instance.testProfileHandler = (method, token, body) async {
      throw const MobileAuthHttpException(409, 'Deleting', code: 'account_deleting');
    };

    final res = await FoodAuthService.instance.restoreAccount();
    expect(res.status, AuthRestoreStatus.noSession);
    expect(res.wasRevoked, isTrue);
  });

  test(
    'D7-012/D7-013/D7-023/D7-028/UF-025: monolithic migration, index delete, annotation preservation, and revision fencing',
    () async {
      final id1 = '1' * 64;
      final id2 = '2' * 64;
      SharedPreferences.setMockInitialValues({
        'food_scans_u1': jsonEncode([
          FoodScanResult(
            scanId: id1,
            productName: 'Cereal',
            revision: 1,
            scannedAt: DateTime.utc(2026, 12, 1),
          ).toJson(),
          FoodScanResult(
            scanId: id2,
            productName: 'Bars',
            revision: 2,
            scannedAt: DateTime.utc(2026, 12, 2),
          ).toJson(),
        ]),
        'food_annotations_u1': jsonEncode({
          id1: FoodScanAnnotation(scanId: id1, isFavorite: true, userNote: 'Keep note').toJson(),
        }),
      });
      await FoodRepository.instance.setAccount(
        const FoodAccount(uid: 'u1', isGuest: false, state: AccountState.signedIn),
      );
      await FoodRepository.instance.ensureHistoryLoaded();

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('food_scan_index_u1'), isNotNull);
      expect(prefs.getString('food_scan_item_u1_$id1'), isNotNull);
      expect(prefs.getString('food_scan_item_u1_$id2'), isNotNull);
      expect(prefs.getString('food_scans_u1'), isNull);
      expect(prefs.getString('food_ann_index_u1'), isNotNull);
      expect(prefs.getString('food_annotations_u1'), isNull);

      // Clear downloaded scan cache -> drops scan items & index, preserves user annotations (UF-025/D7-028).
      await FoodRepository.instance.clearLocalCache();
      expect(FoodRepository.instance.scans, isEmpty);
      expect(FoodRepository.instance.annotationFor(id1).isFavorite, isTrue);
      expect(FoodRepository.instance.annotationFor(id1).userNote, 'Keep note');

      // Detail revision gating (D7-023): rev3 accepted, stale rev2 ignored.
      FoodRepository.instance.mergeHistoryDetail(
        FoodScanResult(
          scanId: id1,
          productName: 'Cereal Rev3',
          revision: 3,
          scannedAt: DateTime.utc(2026, 12, 1),
        ),
      );
      FoodRepository.instance.mergeHistoryDetail(
        FoodScanResult(
          scanId: id1,
          productName: 'Stale Rev2',
          revision: 2,
          scannedAt: DateTime.utc(2026, 12, 1),
        ),
      );
      expect(FoodRepository.instance.scans.single.productName, 'Cereal Rev3');

      // deleteScan updates persisted index immediately (D7-013).
      FoodRepository.instance.deleteScan(id1);
      await FoodRepository.instance.persistLocalSnapshot();
      expect(FoodRepository.instance.scans, isEmpty);
    },
  );

  test('Back-to-back annotation edits retain both index entries on reload', () async {
    final repo = FoodRepository.instance;
    final owner = const FoodAccount(uid: 'annotation-owner', isGuest: false, state: AccountState.signedIn);
    await repo.setAccount(owner);
    repo.toggleFavorite('a' * 64);
    repo.toggleFavorite('b' * 64);
    await repo.persistLocalSnapshot();
    await repo.setAccount(FoodAccount.signedOut);
    await repo.setAccount(owner);
    expect(repo.annotationFor('a' * 64).isFavorite, isTrue);
    expect(repo.annotationFor('b' * 64).isFavorite, isTrue);
  });

  testWidgets(
    'D7-001/D7-003/D7-027: MomentsStore UID scoping & populated ProfileScreen photo fan render cleanly at 320px 2x textScale and cancel pull safely',
    (tester) async {
      await tester.runAsync(() async {
        await FoodRepository.instance.setAccount(const FoodAccount(uid: 'moments-u1', isGuest: true));
        final tmpImg = File('${Directory.systemTemp.path}/mega_fix_moment.png')
          ..writeAsBytesSync(const [
            0x89,
            0x50,
            0x4E,
            0x47,
            0x0D,
            0x0A,
            0x1A,
            0x0A,
            0x00,
            0x00,
            0x00,
            0x0D,
            0x49,
            0x48,
            0x44,
            0x52,
            0x00,
            0x00,
            0x00,
            0x01,
            0x00,
            0x00,
            0x00,
            0x01,
            0x08,
            0x06,
            0x00,
            0x00,
            0x00,
            0x1F,
            0x15,
            0xC4,
            0x89,
            0x00,
            0x00,
            0x00,
            0x0A,
            0x49,
            0x44,
            0x41,
            0x54,
            0x78,
            0x9C,
            0x63,
            0x00,
            0x01,
            0x00,
            0x00,
            0x05,
            0x00,
            0x01,
            0x0D,
            0x0A,
            0x2D,
            0xB4,
            0x00,
            0x00,
            0x00,
            0x00,
            0x49,
            0x45,
            0x4E,
            0x44,
            0xAE,
            0x42,
            0x60,
            0x82,
          ]);
        MediaStore.directory = Directory.systemTemp.path;
        await momentsStore.addMoment(tmpImg.path, note: 'Lunch');
      });
      expect(momentsStore.momentCount, 1);

      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 2.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark,
          home: const Scaffold(body: ProfileScreen()),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('1'), findsWidgets);

      // D7-027: PointerCancel during downward pull does not open edit profile sheet.
      final gesture = await tester.startGesture(const Offset(160, 120));
      await gesture.moveBy(const Offset(0, 260));
      await gesture.cancel();
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'D7-002/MF-001/MF-007/MF-008/MF-011: shared embedded inputs avoid inner outlines, preserve SearchField height, keep empty Settings search non-blank',
    (tester) async {
      final searchCtrl = TextEditingController();
      final allergyCtrl = TextEditingController();
      addTearDown(() {
        searchCtrl.dispose();
        allergyCtrl.dispose();
      });

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark,
          home: Scaffold(
            body: Column(
              children: [
                SearchField(controller: searchCtrl, hint: 'Search scans', onChanged: (_) {}),
                AllergyEditor(allergies: const FoodAllergies(), onChanged: (_) {}),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final searchBoxFinder = find.byType(SearchField);
      final beforeHeight = tester.getSize(searchBoxFinder).height;
      final tf = tester.widget<TextField>(
        find.descendant(of: searchBoxFinder, matching: find.byType(TextField)),
      );
      expect(tf.decoration?.filled, isFalse);
      expect(tf.decoration?.enabledBorder, InputBorder.none);
      expect(tf.decoration?.focusedBorder, InputBorder.none);

      await tester.enterText(find.descendant(of: searchBoxFinder, matching: find.byType(TextField)), 'oats');
      await tester.pumpAndSettle();
      final afterHeight = tester.getSize(searchBoxFinder).height;
      expect(afterHeight, beforeHeight);

      // MF-007: Focusing Settings search without a query keeps setting categories visible.
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark,
          home: const Scaffold(body: SettingsScreen()),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byType(TextField));
      await tester.pumpAndSettle();
      expect(find.text('Account & Identity'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('Settings search opens the Calm Motion control without changing it', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark,
        home: const Scaffold(body: SettingsScreen()),
      ),
    );
    await tester.pumpAndSettle();
    final previous = appSettings.calmMotion;
    await tester.enterText(find.byType(TextField), 'reduce animation');
    await tester.pumpAndSettle();
    final result = find.text(t.calmMotionSetting);
    expect(result, findsOneWidget);
    await tester.tap(result);
    await tester.pumpAndSettle();
    expect(find.text(t.calmMotionSetting).hitTestable(), findsOneWidget);
    expect(find.byType(AppSheet), findsOneWidget);
    expect(appSettings.calmMotion, previous);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  test(
    'MF-005/MF-015: additive search matches aliases without false hits and empty gymmane_v1 migrates cleanly',
    () async {
      await FoodScanService.ensureAdditiveCatalogLoaded();
      final catalog = await FoodScanService.getAdditiveCatalog();
      final bicarbMatches = catalog
          .where((e) => FoodScanService.matchesAdditiveSearchQuery(e, 'sodium bicarbonate'))
          .toList();
      final soyLecithinMatches = catalog
          .where((e) => FoodScanService.matchesAdditiveSearchQuery(e, 'soy lecithin'))
          .toList();
      final vitaminEMatches = catalog
          .where((e) => FoodScanService.matchesAdditiveSearchQuery(e, 'vitamin e'))
          .toList();
      expect(bicarbMatches.any((e) => e.name.contains('Sodium Hydrogen Carbonate')), isTrue);
      expect(soyLecithinMatches.any((e) => e.name.contains('Lecithin')), isTrue);
      expect(vitaminEMatches, isEmpty);

      SharedPreferences.setMockInitialValues({LegacyMigration.legacyGymManeKey: '{}'});
      final prefs = await SharedPreferences.getInstance();
      await LegacyMigration.migrateIfNeeded(prefs);
      expect(prefs.getString(LegacyMigration.journalKey), 'done:${LegacyMigration.currentVersion}');
      expect(prefs.getString(LegacyMigration.legacyGymManeKey), isNull);
    },
  );

  testWidgets(
    'MF-006/MF-010: recursive nested ingredient search reveals compound match & custom serving validates invalid entry',
    (tester) async {
      final result = FoodScanResult(
        scanId: '9' * 64,
        productName: 'Layered Bar',
        ingredients: ['Oat Blend {Rolled Oats, Caramel E150a}', 'Sugar'],
        nutrition: const {'Energy': '180 kcal'},
        scannedAt: DateTime.utc(2026, 12, 1),
        labelDetails: {
          'version': 2,
          'coverage': {'ingredients': 'readable', 'nutrition': 'readable', 'allergens': 'not_seen'},
          'ingredientsRaw': 'Oat Blend {Rolled Oats, Caramel E150a}, Sugar',
          'nutritionTables': [
            {
              'id': 't1',
              'state': 'as_sold',
              'columns': [
                {'id': 'c1', 'rawHeader': 'Per 100 g', 'basis': 'per100g', 'kind': 'amount'},
              ],
              'rows': [
                {
                  'id': 'r1',
                  'name': 'Energy',
                  'unitRaw': 'kcal',
                  'cells': {'c1': '400 kcal'},
                },
              ],
            },
          ],
        },
      );
      final details = ParsedLabelDetails.fromResult(result);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark,
          home: Scaffold(
            body: SingleChildScrollView(
              child: Column(
                children: [
                  IngredientExplorerCard(result: result, tree: details.ingredientTree),
                  NutritionCalculatorSection(scanKey: 'k1', result: result, details: details),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.bySemanticsLabel('Search ingredients'));
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextField, 'Filter ingredients...'), 'E150a');
      await tester.pumpAndSettle();
      expect(find.textContaining('COMPOUND SUB-INGREDIENTS (NESTED)'), findsOneWidget);

      final customAmountField = find.byType(TextField).last;
      await tester.ensureVisible(customAmountField);
      await tester.enterText(customAmountField, 'abc');
      await tester.pumpAndSettle();
      expect(find.textContaining('Enter a valid amount between 0.1 and 10,000'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  test('MF-012: opening History as pure local guest never triggers network guest creation', () async {
    var guestRequests = 0;
    FoodAuthService.instance.testHandler = (body, {guestToken}) async {
      if (body['type'] == 'guest') guestRequests++;
      return {
        'status': 'success',
        'token': 'tok',
        'expiresAt': DateTime.now().add(const Duration(hours: 1)).millisecondsSinceEpoch,
        'user': {'uid': 'g1', 'isAnonymous': true},
      };
    };
    await FoodAuthService.instance.startLocalGuestSession();
    final page = await FoodScanService.instance.loadHistory();
    expect(page.scans, isEmpty);
    expect(guestRequests, 0);
  });
}
