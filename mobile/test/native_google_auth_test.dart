import 'dart:convert';
import 'dart:async';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:eatinformed/models/food_contracts.dart';
import 'package:eatinformed/services/food_auth_service.dart';
import 'package:eatinformed/services/native_google_auth.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('com.eatinformed.app/auth');
  final log = <MethodCall>[];

  setUp(() {
    log.clear();
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    NativeGoogleAuth.instance.testHandler = null;
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, null);
    NativeGoogleAuth.instance.testHandler = null;
    FoodAuthService.instance.testHandler = null;
    FoodAuthService.instance.testProfileHandler = null;
    FoodRepository.instance.reset();
  });

  group('NativeGoogleAuth Platform Channel', () {
    test('edited guest profile survives session restoration', () async {
      final repo = FoodRepository.instance;
      await repo.setAccount(const FoodAccount(uid: 'profile-guest', isGuest: true));
      FlutterSecureStorage.setMockInitialValues({
        'auth_token': 'guest-token',
        'auth_uid': 'profile-guest',
        'auth_is_guest': 'true',
        'auth_expires_at': '${DateTime.now().millisecondsSinceEpoch + 3600000}',
      });
      await FoodAuthService.instance.saveProfile(name: 'Local Shopper', handle: 'local_shopper');
      final restored = await FoodAuthService.instance.getRestoredAccount();
      expect(restored?.uid, 'profile-guest');
      expect(restored?.name, 'Local Shopper');
      expect(restored?.handle, 'local_shopper');
    });

    test('corrupt session envelope never falls back to stale legacy credentials', () async {
      FlutterSecureStorage.setMockInitialValues({
        'auth_session': '{broken',
        'auth_token': 'stale-token',
        'auth_uid': 'stale-user',
        'auth_expires_at': '${DateTime.now().millisecondsSinceEpoch + 3600000}',
      });
      expect(await FoodAuthService.instance.getSessionToken(), isNull);
    });

    test('complete session envelope wins over stale legacy identity', () async {
      FlutterSecureStorage.setMockInitialValues({
        'auth_session': jsonEncode({
          'v': 1,
          'token': 'new-token',
          'uid': 'new-guest',
          'isGuest': true,
          'expiresAt': DateTime.now().millisecondsSinceEpoch + 3600000,
        }),
        'auth_uid': 'old-member',
        'auth_is_guest': 'false',
      });
      expect(await FoodAuthService.instance.getSessionToken(), 'new-token');
      expect((await FoodAuthService.instance.getRestoredAccount())?.uid, 'new-guest');
      expect(await FoodAuthService.instance.ensureGuestSession(), 'new-token');
    });

    test('legacy credentials cannot restore a different cached member', () async {
      SharedPreferences.setMockInitialValues({
        'auth_user': jsonEncode(const FoodAccount(uid: 'alice', isGuest: false).toJson()),
      });
      FlutterSecureStorage.setMockInitialValues({
        'auth_token': 'bob-token',
        'auth_uid': 'bob',
        'auth_is_guest': 'false',
        'auth_expires_at': '${DateTime.now().millisecondsSinceEpoch + 3600000}',
      });
      expect(await FoodAuthService.instance.getRestoredAccount(), isNull);
      expect(await FoodAuthService.instance.getSessionToken(), isNull);
    });

    test('concurrent guest consumers share one backend session creation', () async {
      var calls = 0;
      final response = Completer<Map<String, dynamic>>();
      FoodRepository.instance.reset();
      FoodAuthService.instance.testHandler = (body, {guestToken}) {
        calls++;
        return response.future;
      };
      final first = FoodAuthService.instance.ensureGuestSession();
      final second = FoodAuthService.instance.ensureGuestSession();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      response.complete({
        'status': 'success',
        'token': 'guest-test',
        'expiresAt': DateTime.now().add(const Duration(hours: 1)).millisecondsSinceEpoch,
        'user': {'uid': 'single-guest', 'isAnonymous': true},
      });
      expect(await first, 'guest-test');
      expect(await second, 'guest-test');
      expect(calls, 1);
    });

    test('a delayed Google exchange cannot restore a session after sign-out', () async {
      final response = Completer<Map<String, dynamic>>();
      FoodAuthService.instance.testHandler = (body, {guestToken}) => response.future;
      final signingIn = FoodAuthService.instance.authenticateWithGoogle(
        const GoogleAuthResult(idToken: 'provider-test', email: 'test@example.test'),
        nonce: 'n' * 64,
      );
      final rejected = expectLater(signingIn, throwsException);
      await FoodAuthService.instance.signOut();
      response.complete({
        'status': 'success',
        'token': 'member-test',
        'refreshToken': 'refresh-test',
        'expiresAt': DateTime.now().add(const Duration(hours: 1)).millisecondsSinceEpoch,
        'user': {'uid': 'late-member', 'isAnonymous': false},
      });
      await rejected;
      expect(await const FlutterSecureStorage().read(key: 'auth_token'), isNull);
      expect((await SharedPreferences.getInstance()).getBool('explicit_signed_out'), isTrue);
    });

    test('succeeds immediately when authorized account is found', () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
        call,
      ) async {
        log.add(call);
        return {'idToken': 'token-auth-1', 'id': 'auth@example.com', 'displayName': 'Auth User'};
      });

      final result = await NativeGoogleAuth.instance.signIn();
      expect(result, isNotNull);
      expect(result!.idToken, 'token-auth-1');
      expect(result.email, 'auth@example.com');
      expect(log.length, 1);
      expect(log[0].arguments['filterAuthorized'], isTrue);
    });

    test('ignores overlapping Google sign-in attempts', () async {
      var calls = 0;
      final pending = Completer<GoogleAuthResult?>();
      NativeGoogleAuth.instance.testHandler = ({serverClientId, nonce, forcePicker = false}) {
        calls++;
        return pending.future;
      };

      final first = NativeGoogleAuth.instance.signIn();
      final second = NativeGoogleAuth.instance.signIn();
      await Future<void>.delayed(const Duration(milliseconds: 10));
      pending.complete(const GoogleAuthResult(idToken: 'token', email: 'user@example.test'));

      expect(await first, isNotNull);
      expect(await second, isNull);
      expect(calls, 1);
    });

    test('falls back to full picker when authorized-only returns no_credentials', () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
        call,
      ) async {
        log.add(call);
        if (call.arguments['filterAuthorized'] == true) {
          throw PlatformException(code: 'no_credentials', message: 'No credential');
        }
        return {
          'idToken': 'mock-id-token-abc',
          'id': 'shopper@example.com',
          'displayName': 'Alex Shopper',
          'profilePictureUri': 'https://example.com/avatar.png',
        };
      });

      final result = await NativeGoogleAuth.instance.signIn(serverClientId: 'web-client-id-123');

      expect(result, isNotNull);
      expect(result!.idToken, 'mock-id-token-abc');
      expect(result.email, 'shopper@example.com');
      expect(result.displayName, 'Alex Shopper');
      expect(log.length, 2);
      expect(log[0].arguments['filterAuthorized'], isTrue);
      expect(log[1].arguments['filterAuthorized'], isFalse);
    });

    test('returns null when user cancels sign-in prompt', () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
        call,
      ) async {
        log.add(call);
        throw PlatformException(code: 'canceled', message: 'User canceled');
      });

      final result = await NativeGoogleAuth.instance.signIn();
      expect(result, isNull);
    });

    test('throws NativeGoogleAuthException on configuration error', () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
        call,
      ) async {
        log.add(call);
        throw PlatformException(code: 'configuration_error', message: 'DEVELOPER_ERROR 10');
      });

      expect(
        () => NativeGoogleAuth.instance.signIn(),
        throwsA(isA<NativeGoogleAuthException>().having((e) => e.code, 'code', 'configuration_error')),
      );
    });

    test('throws NativeGoogleAuthException on network error', () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
        call,
      ) async {
        log.add(call);
        throw PlatformException(code: 'network_error', message: 'NETWORK_ERROR 7');
      });

      expect(
        () => NativeGoogleAuth.instance.signIn(),
        throwsA(isA<NativeGoogleAuthException>().having((e) => e.code, 'code', 'network_error')),
      );
    });
  });

  group('FoodAuthService & Session Persistence', () {
    test('local guest promotion preserves Welcome without importing another account data', () async {
      final repo = FoodRepository.instance;
      await repo.setAccount(FoodAccount.defaultGuest);
      await repo.markWelcome();
      final earnedAt = repo.getMilestones().firstWhere((milestone) => milestone.id == 'welcome').earnedAt;
      repo.setAllergies(const FoodAllergies(items: ['Peanuts']));
      repo.addScan(
        FoodScanResult(scanId: 'a' * 64, productName: 'Local guest scan', scannedAt: DateTime(2026, 1, 1)),
      );
      FoodAuthService.instance.testHandler = (body, {guestToken}) async => {
        'status': 'success',
        'token': 'promoted-guest-token',
        'expiresAt': DateTime.now().add(const Duration(hours: 1)).millisecondsSinceEpoch,
        'user': {'uid': 'promoted-guest', 'isAnonymous': true},
      };

      await FoodAuthService.instance.ensureGuestSession();

      expect(repo.account.uid, 'promoted-guest');
      expect(repo.getMilestones().firstWhere((milestone) => milestone.id == 'welcome').earnedAt, earnedAt);
      expect(repo.getMilestones().firstWhere((milestone) => milestone.id == 'first_scan').isEarned, isTrue);
      expect(repo.allergies.items, ['Peanuts']);
      expect(repo.scans.map((scan) => scan.productName), ['Local guest scan']);
    });

    test('authenticates with backend, persists session, and sets signed-in account', () async {
      FoodAuthService.instance.testHandler = (body, {guestToken}) async {
        expect(body['type'], 'google');
        expect(body['idToken'], 'google-token-xyz');
        expect(body['nonce'], 'n' * 64);
        return {
          'status': 'success',
          'token': 'server-session-jwt-123',
          'refreshToken': 'refresh-token-456',
          'expiresAt': DateTime.now().millisecondsSinceEpoch + 3600000,
          'user': {
            'uid': 'server-uid-789',
            'email': 'shopper@eatinformed.test',
            'name': 'Canonical Alex',
            'handle': 'alex_shopper',
            'photoUrl': 'https://example.com/alex.jpg',
            'isAnonymous': false,
          },
        };
      };

      const googleResult = GoogleAuthResult(
        idToken: 'google-token-xyz',
        email: 'shopper@eatinformed.test',
        displayName: 'Fallback Name',
      );

      final account = await FoodAuthService.instance.authenticateWithGoogle(googleResult, nonce: 'n' * 64);
      expect(account.uid, 'server-uid-789');
      expect(account.isGuest, isFalse);
      expect(account.state, AccountState.signedIn);
      expect(account.name, 'Canonical Alex');
      expect(account.email, 'shopper@eatinformed.test');

      // Verify persistent storage
      final prefs = await SharedPreferences.getInstance();
      const secure = FlutterSecureStorage();
      final envelope = jsonDecode((await secure.read(key: 'auth_session'))!) as Map<String, dynamic>;
      expect(envelope['token'], 'server-session-jwt-123');
      expect(envelope['refreshToken'], 'refresh-token-456');
      expect(await secure.read(key: 'auth_token'), isNull);
      expect(await secure.read(key: 'auth_refresh_token'), isNull);
      expect(prefs.getString('auth_token'), isNull);
      final storedUser = jsonDecode(prefs.getString('auth_user')!) as Map<String, dynamic>;
      expect(storedUser['uid'], 'server-uid-789');
      expect(storedUser['state'], 'signedIn');
    });

    test('existing member sign-in does not import another guest allergies', () async {
      final repo = FoodRepository.instance;
      await repo.setAccount(const FoodAccount(uid: 'separate-guest', isGuest: true));
      repo.setAllergies(const FoodAllergies(items: ['Peanuts']));
      FoodAuthService.instance.testHandler = (_, {guestToken}) async => {
        'status': 'success',
        'token': 'existing-member-token',
        'expiresAt': DateTime.now().millisecondsSinceEpoch + 3600000,
        'user': {'uid': 'existing-member', 'isAnonymous': false, 'allergens': ['Milk']},
      };
      await FoodAuthService.instance.authenticateWithGoogle(
        const GoogleAuthResult(idToken: 'google-token', email: 'member@example.test'),
        currentGuestToken: 'guest-token',
        nonce: 'n' * 64,
      );
      expect(repo.allergies.items, ['Milk']);
      expect(repo.allergiesEdited, isFalse);
      await repo.setAccount(const FoodAccount(uid: 'separate-guest', isGuest: true));
      expect(repo.allergies.items, ['Peanuts']);
    });

    test('linking a guest account merges pending local allergies with the member profile', () async {
      final repo = FoodRepository.instance;
      await repo.setAccount(const FoodAccount(uid: 'linked-member', isGuest: true));
      repo.setAllergies(const FoodAllergies(items: ['Peanuts']));
      FoodAuthService.instance.testHandler = (_, {guestToken}) async => {
        'status': 'success',
        'token': 'linked-member-token',
        'expiresAt': DateTime.now().millisecondsSinceEpoch + 3600000,
        'user': {
          'uid': 'linked-member',
          'isAnonymous': false,
          'allergens': ['Milk'],
        },
      };

      await FoodAuthService.instance.authenticateWithGoogle(
        const GoogleAuthResult(idToken: 'google-link-token', email: 'member@example.test'),
        currentGuestToken: 'guest-session-token',
        nonce: 'n' * 64,
      );

      expect(repo.allergies.items, ['Milk', 'Peanuts']);
      expect(repo.allergiesEdited, isTrue);
      final token = await FoodAuthService.instance.getSessionToken();
      FoodAuthService.instance.testProfileHandler = (method, _, body) async {
        expect(method, 'PATCH');
        expect(body, {
          'allergens': ['Milk', 'Peanuts'],
        });
        return {'status': 'success'};
      };
      await FoodAuthService.instance.syncAllergiesBeforeScan(token!);
      expect(repo.allergiesEdited, isFalse);
    });

    test('throws exception and does not persist session on server rejection', () async {
      FoodAuthService.instance.testHandler = (body, {guestToken}) async {
        return {'status': 'failure', 'message': 'Token signature verification failed'};
      };

      const googleResult = GoogleAuthResult(idToken: 'invalid-token', email: 'fake@example.com');

      expect(
        () => FoodAuthService.instance.authenticateWithGoogle(googleResult, nonce: 'n' * 64),
        throwsA(isA<Exception>()),
      );

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('auth_token'), isNull);
      expect(await const FlutterSecureStorage().read(key: 'auth_token'), isNull);
    });

    test('signOut clears stored session tokens', () async {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('auth_token', 'active-token');
      await prefs.setString('auth_refresh_token', 'active-refresh');
      await prefs.setString('auth_user', '{"uid":"123"}');
      await const FlutterSecureStorage().write(key: 'auth_token', value: 'active-token');
      await const FlutterSecureStorage().write(key: 'auth_refresh_token', value: 'active-refresh');

      await FoodAuthService.instance.signOut();

      expect(prefs.getString('auth_token'), isNull);
      expect(prefs.getString('auth_refresh_token'), isNull);
      expect(prefs.getString('auth_user'), isNull);
      expect(await const FlutterSecureStorage().read(key: 'auth_token'), isNull);
      expect((await FoodAuthService.instance.getRestoredAccount())?.state, AccountState.signedOut);
    });

    test('cached member JSON without a secure token is not restored', () async {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        'auth_user',
        jsonEncode(
          const FoodAccount(uid: 'old-member', isGuest: false, state: AccountState.signedIn).toJson(),
        ),
      );

      expect(await FoodAuthService.instance.getRestoredAccount(), isNull);
      expect(prefs.getString('auth_user'), isNull);
    });

    test('refresh cannot replace the cached account with a different UID', () async {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        'auth_user',
        jsonEncode(const FoodAccount(uid: 'alice', isGuest: false, state: AccountState.signedIn).toJson()),
      );
      const secure = FlutterSecureStorage();
      await secure.write(key: 'auth_token', value: 'expired');
      await secure.write(key: 'auth_refresh_token', value: 'refresh');
      await secure.write(key: 'auth_expires_at', value: '1');
      FoodAuthService.instance.testHandler = (_, {guestToken}) async => {
        'status': 'success',
        'token': 'wrong-account-token',
        'expiresAt': DateTime.now().millisecondsSinceEpoch + 3600000,
        'user': {'uid': 'bob', 'isAnonymous': false},
      };

      expect(await FoodAuthService.instance.getRestoredAccount(), isNull);
      expect(await secure.read(key: 'auth_token'), isNull);
    });

    test('backend guest session restores its real UID after restart', () async {
      FoodAuthService.instance.testHandler = (_, {guestToken}) async => {
        'status': 'success',
        'token': 'guest-token',
        'refreshToken': 'guest-refresh',
        'expiresAt': DateTime.now().millisecondsSinceEpoch + 3600000,
        'user': {'uid': 'firebase-guest-uid', 'isAnonymous': true},
      };

      expect(await FoodAuthService.instance.ensureGuestSession(), 'guest-token');
      expect(FoodRepository.instance.account.uid, 'firebase-guest-uid');
      final restored = await FoodAuthService.instance.getRestoredAccount();
      expect(restored?.uid, 'firebase-guest-uid');
      expect(restored?.isGuest, isTrue);
    });

    test('local allergy choices reach the server before a scan', () async {
      FoodAuthService.instance.testHandler = (_, {guestToken}) async => {
        'status': 'success',
        'token': 'guest-token',
        'expiresAt': DateTime.now().millisecondsSinceEpoch + 3600000,
        'user': {'uid': 'allergy-guest', 'isAnonymous': true},
      };
      final token = await FoodAuthService.instance.ensureGuestSession();
      FoodRepository.instance.setAllergies(const FoodAllergies(items: ['Milk']));
      FoodAuthService.instance.testProfileHandler = (method, suppliedToken, body) async {
        expect(method, 'PATCH');
        expect(suppliedToken, token);
        expect(body, {
          'allergens': ['Milk'],
        });
        return {'status': 'success'};
      };

      await FoodAuthService.instance.syncAllergiesBeforeScan(token);
      expect(FoodRepository.instance.allergiesEdited, isFalse);
    });

    test('server allergies load when this account has no local edit', () async {
      FoodAuthService.instance.testHandler = (_, {guestToken}) async => {
        'status': 'success',
        'token': 'guest-token',
        'expiresAt': DateTime.now().millisecondsSinceEpoch + 3600000,
        'user': {'uid': 'remote-allergy-guest', 'isAnonymous': true},
      };
      final token = await FoodAuthService.instance.ensureGuestSession();
      FoodAuthService.instance.testProfileHandler = (method, _, body) async {
        expect(method, 'GET');
        expect(body, isNull);
        return {
          'profile': {
            'allergens': ['Soy'],
          },
        };
      };

      await FoodAuthService.instance.syncAllergiesBeforeScan(token);
      expect(FoodRepository.instance.allergies.items, ['Soy']);
      expect(FoodRepository.instance.allergiesEdited, isFalse);
      FoodAuthService.instance.testProfileHandler = (method, _, body) async {
        expect(method, 'GET');
        return {
          'profile': {'allergens': <String>[]},
        };
      };
      await FoodAuthService.instance.syncAllergiesBeforeScan(token);
      expect(FoodRepository.instance.allergies.items, isEmpty);
    });

    test('interrupted member write without auth_user fails closed on restore', () async {
      FlutterSecureStorage.setMockInitialValues({
        'auth_session': jsonEncode({
          'v': 1,
          'token': 'member-token',
          'uid': 'partial-member',
          'isGuest': false,
          'expiresAt': DateTime.now().millisecondsSinceEpoch + 3600000,
        }),
      });
      SharedPreferences.setMockInitialValues({});

      expect(await FoodAuthService.instance.getRestoredAccount(), isNull);
      expect(await const FlutterSecureStorage().read(key: 'auth_session'), isNull);
    });

    test('delayed profile save cannot resurrect session after signOut', () async {
      final repo = FoodRepository.instance;
      await repo.setAccount(const FoodAccount(uid: 'race-member', isGuest: false, state: AccountState.signedIn));
      FlutterSecureStorage.setMockInitialValues({
        'auth_session': jsonEncode({
          'v': 1,
          'token': 'member-token',
          'uid': 'race-member',
          'isGuest': false,
          'expiresAt': DateTime.now().millisecondsSinceEpoch + 3600000,
        }),
      });
      final patchCompleter = Completer<Map<String, dynamic>>();
      FoodAuthService.instance.testProfileHandler = (method, token, body) => patchCompleter.future;

      final saving = FoodAuthService.instance.saveProfile(name: 'Updated Name', handle: 'updated_name');
      final rejected = expectLater(saving, throwsException);
      await FoodAuthService.instance.signOut();
      patchCompleter.complete({
        'status': 'success',
        'profile': {'name': 'Updated Name', 'handle': 'updated_name'},
      });
      await rejected;
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('auth_user'), isNull);
      expect(repo.account.state, AccountState.signedOut);
    });

    test('existing-member sign-in records conflict instead of cross-UID auto-merge', () async {
      final repo = FoodRepository.instance;
      await repo.setAccount(const FoodAccount(uid: 'conflict-guest', isGuest: true));
      repo.setAllergies(const FoodAllergies(items: ['Peanuts']));
      FoodAuthService.instance.testHandler = (_, {guestToken}) async => {
        'status': 'success',
        'token': 'member-token',
        'expiresAt': DateTime.now().millisecondsSinceEpoch + 3600000,
        'user': {'uid': 'existing-member-uid', 'isAnonymous': false, 'allergens': ['Milk']},
      };

      await FoodAuthService.instance.authenticateWithGoogle(
        const GoogleAuthResult(idToken: 'google-token', email: 'member@example.test'),
        currentGuestToken: 'guest-token',
        nonce: 'n' * 64,
      );

      expect(repo.allergies.items, ['Milk']);
      expect(FoodAuthService.instance.pendingAllergyConflict?.guestAllergies.items, ['Peanuts']);
      FoodAuthService.instance.testProfileHandler = (method, _, body) async {
        expect(method, 'PATCH');
        expect(body, {'allergens': ['Milk', 'Peanuts']});
        return {'status': 'success'};
      };
      await FoodAuthService.instance.resolveAllergyConflict(importGuest: true);
      expect(repo.allergies.items, ['Milk', 'Peanuts']);
      expect(FoodAuthService.instance.pendingAllergyConflict, isNull);
    });

    test('syncAllergiesBeforeScan skips redundant GET when forceRefresh is false', () async {
      var getCalls = 0;
      FoodAuthService.instance.testHandler = (_, {guestToken}) async => {
        'status': 'success',
        'token': 'guest-token',
        'expiresAt': DateTime.now().millisecondsSinceEpoch + 3600000,
        'user': {'uid': 'cache-sync-guest', 'isAnonymous': true},
      };
      final token = await FoodAuthService.instance.createGuestSession();
      FoodAuthService.instance.testProfileHandler = (method, _, body) async {
        if (method == 'GET') getCalls++;
        return {'profile': {'allergens': ['Eggs']}};
      };

      await FoodAuthService.instance.syncAllergiesBeforeScan(token, forceRefresh: false);
      await FoodAuthService.instance.syncAllergiesBeforeScan(token, forceRefresh: false);
      expect(getCalls, 1);
    });

    test('R3-001/R3-002: syncMilestones sends only welcome and guards against account switch', () async {
      final repo = FoodRepository.instance;
      await repo.setAccount(const FoodAccount(uid: 'sync-alice', isGuest: false, state: AccountState.signedIn));
      FlutterSecureStorage.setMockInitialValues({
        'auth_session': jsonEncode({
          'v': 1,
          'token': 'alice-token',
          'uid': 'sync-alice',
          'isGuest': false,
          'expiresAt': DateTime.now().millisecondsSinceEpoch + 3600000,
        }),
      });
      await repo.markWelcome();
      repo.addScan(
        FoodScanResult(
          scanId: '9' * 64,
          productName: 'Crackers',
          ingredients: const ['INS 320'],
          additives: const ['Butylated Hydroxyanisole (BHA)'],
          scannedAt: DateTime.utc(2026, 12, 1),
        ),
      );
      expect(repo.getMilestones().firstWhere((m) => m.id == 'first_scan').isEarned, isTrue);

      Map<String, dynamic>? sentBody;
      final patchCompleter = Completer<Map<String, dynamic>>();
      FoodAuthService.instance.testProfileHandler = (method, token, body) {
        expect(method, 'PATCH');
        sentBody = body;
        return patchCompleter.future;
      };

      final syncFuture = FoodAuthService.instance.syncMilestones('alice-token');
      final expectRejected = expectLater(syncFuture, throwsException);
      // Verify only 'welcome' is sent even when first_scan / additive_detective are earned locally.
      await Future<void>.delayed(Duration.zero);
      expect(sentBody, isNotNull);
      final sentMilestones = sentBody!['milestones'] as Map<String, dynamic>;
      expect(sentMilestones.keys, ['welcome']);

      // Switch to Bob while PATCH is in flight: stale response must not mutate Bob's milestones.
      await repo.setAccount(const FoodAccount(uid: 'sync-bob', isGuest: false, state: AccountState.signedIn));
      patchCompleter.complete({
        'status': 'success',
        'profile': {
          'milestones': {
            'welcome': DateTime.utc(2026, 12, 1).toIso8601String(),
            'first_scan': DateTime.utc(2026, 12, 1).toIso8601String(),
          },
        },
      });
      await expectRejected;
      expect(repo.getMilestones().where((m) => m.isEarned), isEmpty);
    });
  });
}
