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
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, null);
    FoodAuthService.instance.testHandler = null;
    FoodAuthService.instance.testProfileHandler = null;
    FoodRepository.instance.reset();
  });

  group('NativeGoogleAuth Platform Channel', () {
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
      expect(await secure.read(key: 'auth_token'), 'server-session-jwt-123');
      expect(await secure.read(key: 'auth_refresh_token'), 'refresh-token-456');
      expect(prefs.getString('auth_token'), isNull);
      final storedUser = jsonDecode(prefs.getString('auth_user')!) as Map<String, dynamic>;
      expect(storedUser['uid'], 'server-uid-789');
      expect(storedUser['state'], 'signedIn');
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
  });
}
