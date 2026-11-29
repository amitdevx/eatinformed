import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/food_contracts.dart';
import 'native_google_auth.dart';

typedef MobileAuthHandler = Future<Map<String, dynamic>> Function(Map<String, dynamic> body, {String? guestToken});

class FoodAuthService {
  FoodAuthService._();
  static final FoodAuthService instance = FoodAuthService._();

  static const String defaultApiOrigin = String.fromEnvironment(
    'EATINFORMED_API_ORIGIN',
    defaultValue: 'https://eatinformed.amitdevx.tech',
  );

  /// Test hook to simulate backend responses in unit tests without network.
  MobileAuthHandler? testHandler;

  /// Retrieves previously persisted account on app startup, if available.
  Future<FoodAccount?> getRestoredAccount() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final userRaw = prefs.getString('auth_user');
      if (userRaw != null && userRaw.isNotEmpty) {
        final decoded = jsonDecode(userRaw) as Map<String, dynamic>;
        return FoodAccount.fromJson(decoded);
      }
    } catch (e) {
      debugPrint('Failed to restore auth account: $e');
    }
    return null;
  }

  /// Authenticates with backend using Google ID token, saves session, and updates FoodAccount.
  Future<FoodAccount> authenticateWithGoogle(
    GoogleAuthResult googleResult, {
    String? currentGuestToken,
  }) async {
    final Map<String, dynamic> data;
    if (testHandler != null) {
      data = await testHandler!(
        {'type': 'google', 'idToken': googleResult.idToken},
        guestToken: currentGuestToken,
      );
    } else {
      data = await _postMobileAuth({
        'type': 'google',
        'idToken': googleResult.idToken,
      }, guestToken: currentGuestToken);
    }

    if (data['status'] != 'success') {
      final msg = data['error'] as String? ??
          data['message'] as String? ??
          'Authentication failed';
      throw Exception(msg);
    }

    final user = (data['user'] as Map<String, dynamic>?) ?? {};
    final uid = user['uid'] as String? ?? 'user-${googleResult.email}';
    final name = (user['name'] as String?)?.isNotEmpty == true
        ? user['name'] as String
        : (googleResult.displayName?.isNotEmpty == true
            ? googleResult.displayName!
            : googleResult.email.split('@').first);
    final email = user['email'] as String? ?? googleResult.email;
    final photoUrl = user['photoUrl'] as String? ?? googleResult.photoUrl ?? '';
    final defaultHandle = googleResult.email.split('@').first.replaceAll(RegExp(r'[^a-zA-Z0-9_]'), '');
    final handle = (user['handle'] as String?)?.isNotEmpty == true
        ? user['handle'] as String
        : (defaultHandle.isNotEmpty ? defaultHandle : 'shopper');

    final account = FoodAccount(
      uid: uid,
      isGuest: false,
      name: name,
      email: email,
      handle: handle,
      photoUrl: photoUrl,
      isVerified: true,
      state: AccountState.signedIn,
    );

    // Persist session tokens securely
    final prefs = await SharedPreferences.getInstance();
    if (data['token'] != null) {
      await prefs.setString('auth_token', data['token'] as String);
    }
    if (data['refreshToken'] != null) {
      await prefs.setString('auth_refresh_token', data['refreshToken'] as String);
    }
    await prefs.setString('auth_user', jsonEncode(account.toJson()));

    return account;
  }

  /// Clears stored session tokens and signs out.
  Future<void> signOut() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('auth_token');
    await prefs.remove('auth_refresh_token');
    await prefs.remove('auth_user');
    await NativeGoogleAuth.instance.signOut();
  }

  Future<Map<String, dynamic>> _postMobileAuth(
    Map<String, dynamic> body, {
    String? guestToken,
  }) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
    try {
      final uri = Uri.parse('$defaultApiOrigin/api/auth/mobile');
      final request = await client.postUrl(uri);
      request.headers.set('Content-Type', 'application/json');
      request.headers.set('Accept', 'application/json');
      if (guestToken != null && guestToken.isNotEmpty) {
        request.headers.set('Authorization', 'Bearer $guestToken');
      }
      request.add(utf8.encode(jsonEncode(body)));
      final response = await request.close();
      final resBody = await response.transform(utf8.decoder).join();
      final dynamic decoded = jsonDecode(resBody);
      if (decoded is! Map<String, dynamic>) {
        throw Exception('Invalid server response format');
      }
      if (response.statusCode != 200) {
        final err = decoded['error'] as String? ??
            decoded['message'] as String? ??
            'Server returned ${response.statusCode}';
        throw Exception(err);
      }
      return decoded;
    } finally {
      client.close();
    }
  }
}
