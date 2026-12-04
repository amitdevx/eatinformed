import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

class GoogleAuthResult {
  const GoogleAuthResult({
    required this.idToken,
    required this.email,
    this.displayName,
    this.givenName,
    this.familyName,
    this.photoUrl,
  });

  final String idToken;
  final String email;
  final String? displayName;
  final String? givenName;
  final String? familyName;
  final String? photoUrl;
}

class NativeGoogleAuthException implements Exception {
  const NativeGoogleAuthException(this.code, this.message, [this.details]);
  final String code;
  final String message;
  final dynamic details;

  @override
  String toString() => 'NativeGoogleAuthException($code): $message';
}

class NativeGoogleAuth {
  NativeGoogleAuth._();
  static final NativeGoogleAuth instance = NativeGoogleAuth._();

  @visibleForTesting
  Future<GoogleAuthResult?> Function({String? serverClientId, String? nonce, bool forcePicker})? testHandler;

  bool get isSupported => testHandler != null || defaultTargetPlatform == TargetPlatform.android;

  static const MethodChannel _channel = MethodChannel('com.eatinformed.app/auth');

  static const String defaultServerClientId = String.fromEnvironment(
    'GOOGLE_WEB_CLIENT_ID',
    defaultValue: '20642821475-tfi0hq1mdfq90obkon5v1pf55pmr2m8j.apps.googleusercontent.com',
  );

  Future<GoogleAuthResult?>? _signInInFlight;

  /// Performs native Google Sign-in via Android Credential Manager.
  /// First tries authorized accounts silently; if none found, prompts user with full picker.
  Future<GoogleAuthResult?> signIn({String? serverClientId, String? nonce, bool forcePicker = false}) async {
    if (_signInInFlight != null) return null;
    final operation = _performSignIn(serverClientId: serverClientId, nonce: nonce, forcePicker: forcePicker);
    _signInInFlight = operation;
    try {
      return await operation;
    } finally {
      if (identical(_signInInFlight, operation)) _signInInFlight = null;
    }
  }

  Future<GoogleAuthResult?> _performSignIn({
    String? serverClientId,
    String? nonce,
    bool forcePicker = false,
  }) async {
    final injected = testHandler;
    if (injected != null) {
      return injected(serverClientId: serverClientId, nonce: nonce, forcePicker: forcePicker);
    }
    final clientId = (serverClientId != null && serverClientId.isNotEmpty)
        ? serverClientId
        : defaultServerClientId;

    if (!isSupported) {
      throw UnsupportedError('Native Google Credential Manager is currently supported on Android.');
    }

    // Explicit account switching must display the full account chooser.
    if (!forcePicker) {
      try {
        final raw = await _channel.invokeMapMethod<String, dynamic>('signInWithGoogle', {
          'serverClientId': clientId,
          'nonce': nonce,
          'filterAuthorized': true,
        });
        if (raw != null) return _parse(raw);
      } on PlatformException catch (e) {
        if (e.code == 'canceled') return null;
        if (e.code != 'no_credentials') {
          throw NativeGoogleAuthException(e.code, e.message ?? 'Authentication failed', e.details);
        }
      }
    }

    // 2. Retry with full account chooser if no authorized credentials
    try {
      final raw = await _channel.invokeMapMethod<String, dynamic>('signInWithGoogle', {
        'serverClientId': clientId,
        'nonce': nonce,
        'filterAuthorized': false,
      });
      if (raw != null) return _parse(raw);
    } on PlatformException catch (e) {
      if (e.code == 'canceled') return null;
      throw NativeGoogleAuthException(e.code, e.message ?? 'Authentication failed', e.details);
    }
    return null;
  }

  /// Clears active Credential Manager state.
  Future<void> signOut() async {
    if (defaultTargetPlatform == TargetPlatform.android) {
      try {
        await _channel.invokeMethod('signOut');
      } catch (_) {}
    }
  }

  GoogleAuthResult _parse(Map<String, dynamic> map) {
    return GoogleAuthResult(
      idToken: map['idToken'] as String? ?? '',
      email: map['id'] as String? ?? '',
      displayName: map['displayName'] as String?,
      givenName: map['givenName'] as String?,
      familyName: map['familyName'] as String?,
      photoUrl: map['profilePictureUri'] as String?,
    );
  }
}
