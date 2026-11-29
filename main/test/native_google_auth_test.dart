import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:eatinformed/services/native_google_auth.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('com.eatinformed.app/auth');
  final log = <MethodCall>[];

  setUp(() {
    log.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      log.add(call);
      if (call.method == 'signInWithGoogle') {
        final filter = call.arguments['filterAuthorized'] as bool? ?? false;
        if (filter) {
          throw PlatformException(code: 'no_credentials', message: 'No credential');
        }
        return {
          'idToken': 'mock-id-token-abc',
          'id': 'shopper@example.com',
          'displayName': 'Alex Shopper',
          'profilePictureUri': 'https://example.com/avatar.png',
        };
      } else if (call.method == 'signOut') {
        return true;
      }
      return null;
    });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  test('NativeGoogleAuth falls back to full picker when authorized-only returns no_credentials', () async {
    final result = await NativeGoogleAuth.instance.signIn(serverClientId: 'web-client-id-123');

    expect(result, isNotNull);
    expect(result!.idToken, 'mock-id-token-abc');
    expect(result.email, 'shopper@example.com');
    expect(result.displayName, 'Alex Shopper');

    // Verify ordering: first called with filterAuthorized: true, then filterAuthorized: false
    expect(log.length, 2);
    expect(log[0].arguments['filterAuthorized'], isTrue);
    expect(log[1].arguments['filterAuthorized'], isFalse);
  });

  test('NativeGoogleAuth handles user cancellation without throwing', () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      throw PlatformException(code: 'canceled', message: 'User canceled');
    });

    final result = await NativeGoogleAuth.instance.signIn(serverClientId: 'web-client-id-123');
    expect(result, isNull);
  });
}
