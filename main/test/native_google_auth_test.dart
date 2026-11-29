import 'dart:convert';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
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
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
    FoodAuthService.instance.testHandler = null;
    FoodFixtureRepository.instance.reset();
  });

  group('NativeGoogleAuth Platform Channel', () {
    test('succeeds immediately when authorized account is found', () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        log.add(call);
        return {
          'idToken': 'token-auth-1',
          'id': 'auth@example.com',
          'displayName': 'Auth User',
        };
      });

      final result = await NativeGoogleAuth.instance.signIn();
      expect(result, isNotNull);
      expect(result!.idToken, 'token-auth-1');
      expect(result.email, 'auth@example.com');
      expect(log.length, 1);
      expect(log[0].arguments['filterAuthorized'], isTrue);
    });

    test('falls back to full picker when authorized-only returns no_credentials', () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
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
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        log.add(call);
        throw PlatformException(code: 'canceled', message: 'User canceled');
      });

      final result = await NativeGoogleAuth.instance.signIn();
      expect(result, isNull);
    });

    test('throws NativeGoogleAuthException on configuration error', () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        log.add(call);
        throw PlatformException(code: 'configuration_error', message: 'DEVELOPER_ERROR 10');
      });

      expect(
        () => NativeGoogleAuth.instance.signIn(),
        throwsA(isA<NativeGoogleAuthException>().having((e) => e.code, 'code', 'configuration_error')),
      );
    });

    test('throws NativeGoogleAuthException on network error', () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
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

      final account = await FoodAuthService.instance.authenticateWithGoogle(googleResult);
      expect(account.uid, 'server-uid-789');
      expect(account.isGuest, isFalse);
      expect(account.state, AccountState.signedIn);
      expect(account.name, 'Canonical Alex');
      expect(account.email, 'shopper@eatinformed.test');

      // Verify persistent storage
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('auth_token'), 'server-session-jwt-123');
      expect(prefs.getString('auth_refresh_token'), 'refresh-token-456');
      final storedUser = jsonDecode(prefs.getString('auth_user')!) as Map<String, dynamic>;
      expect(storedUser['uid'], 'server-uid-789');
      expect(storedUser['state'], 'signedIn');
    });

    test('throws exception and does not persist session on server rejection', () async {
      FoodAuthService.instance.testHandler = (body, {guestToken}) async {
        return {
          'status': 'failure',
          'message': 'Token signature verification failed',
        };
      };

      const googleResult = GoogleAuthResult(
        idToken: 'invalid-token',
        email: 'fake@example.com',
      );

      expect(
        () => FoodAuthService.instance.authenticateWithGoogle(googleResult),
        throwsA(isA<Exception>()),
      );

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('auth_token'), isNull);
    });

    test('signOut clears stored session tokens', () async {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('auth_token', 'active-token');
      await prefs.setString('auth_refresh_token', 'active-refresh');
      await prefs.setString('auth_user', '{"uid":"123"}');

      await FoodAuthService.instance.signOut();

      expect(prefs.getString('auth_token'), isNull);
      expect(prefs.getString('auth_refresh_token'), isNull);
      expect(prefs.getString('auth_user'), isNull);
    });
  });
}
