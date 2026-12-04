import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/food_contracts.dart';
import 'native_google_auth.dart';
import 'food_account_media.dart';

typedef MobileAuthHandler =
    Future<Map<String, dynamic>> Function(Map<String, dynamic> body, {String? guestToken});
typedef ProfileHandler =
    Future<Map<String, dynamic>> Function(String method, String token, Map<String, dynamic>? body);
typedef GoogleChallengeHandler = Future<String> Function(String? guestToken);

class FoodAuthService {
  FoodAuthService._();
  static final FoodAuthService instance = FoodAuthService._();

  static const String defaultApiOrigin = String.fromEnvironment(
    'EATINFORMED_API_ORIGIN',
    defaultValue: 'https://eatinformed.amitdevx.tech',
  );

  /// Test hook to simulate backend responses in unit tests without network.
  MobileAuthHandler? testHandler;
  ProfileHandler? testProfileHandler;
  GoogleChallengeHandler? testChallengeHandler;
  static const _secure = FlutterSecureStorage();
  Future<String?>? _refreshInFlight;
  Future<String>? _guestInFlight;
  Future<void>? _sessionWrite;
  int _authGeneration = 0;

  void _checkGeneration(int generation) {
    if (generation != _authGeneration) throw Exception('Account changed. Please retry.');
  }

  Future<void> _enqueueSessionWrite(Future<void> Function() write) {
    final operation = (_sessionWrite ?? Future<void>.value()).then((_) => write());
    final settled = operation.catchError((Object _) {});
    _sessionWrite = settled;
    settled.then((_) {
      if (identical(_sessionWrite, settled)) _sessionWrite = null;
    });
    return operation;
  }

  Future<String?> getSessionToken() async {
    // Try new session envelope first (EI-008).
    final sessionRaw = await _secure.read(key: 'auth_session');
    if (sessionRaw != null && sessionRaw.isNotEmpty) {
      try {
        final session = jsonDecode(sessionRaw) as Map<String, dynamic>;
        if (session['v'] != 1 ||
            session['uid'] is! String ||
            (session['uid'] as String).isEmpty ||
            session['isGuest'] is! bool) return null;
        final token = session['token'] as String?;
        final expires = session['expiresAt'] as int?;
        if (token != null &&
            token.isNotEmpty &&
            expires != null &&
            expires > DateTime.now().millisecondsSinceEpoch + 60000) {
          return token;
        }
        final refresh = session['refreshToken'] as String?;
        if (refresh != null && refresh.isNotEmpty) {
          _refreshInFlight ??= _refreshSession(refresh);
          try {
            return await _refreshInFlight;
          } finally {
            _refreshInFlight = null;
          }
        }
      } on FormatException {
        // An envelope supersedes legacy credentials, even when damaged.
        return null;
      } on TypeError {
        return null;
      }
      return null;
    }
    // Legacy fallback.
    final token = await _secure.read(key: 'auth_token');
    if (token == null || token.isEmpty) return null;
    final expires = int.tryParse(await _secure.read(key: 'auth_expires_at') ?? '') ?? 0;
    if (expires > DateTime.now().millisecondsSinceEpoch + 60000) return token;
    final refresh = await _secure.read(key: 'auth_refresh_token');
    if (refresh == null || refresh.isEmpty) return null;
    _refreshInFlight ??= _refreshSession(refresh);
    try {
      return await _refreshInFlight;
    } finally {
      _refreshInFlight = null;
    }
  }

  Future<String?> _refreshSession(String refresh) async {
    final generation = _authGeneration;
    final data = testHandler != null
        ? await testHandler!({'type': 'refresh', 'refreshToken': refresh})
        : await _postMobileAuth({
            'type': 'refresh',
            'refreshToken': refresh,
          }).timeout(const Duration(seconds: 30));
    _checkGeneration(generation);
    if (data['status'] != 'success') return null;
    final user = data['user'];
    final currentUid = await _secure.read(key: 'auth_uid');
    if (user is! Map || user['uid'] is! String || (currentUid != null && user['uid'] != currentUid)) {
      return null;
    }
    final prefs = await SharedPreferences.getInstance();
    final cached = prefs.getString('auth_user');
    if (cached != null && user['uid'] != (jsonDecode(cached) as Map<String, dynamic>)['uid']) {
      return null;
    }
    final next = data['token'];
    if (next is! String || next.isEmpty) return null;
    await _storeSession(data, generation);
    return next;
  }

  Future<String> ensureGuestSession() async {
    final pending = _guestInFlight;
    if (pending != null) return pending;
    final operation = _ensureGuestSession(_authGeneration);
    _guestInFlight = operation;
    try {
      return await operation;
    } finally {
      if (identical(_guestInFlight, operation)) _guestInFlight = null;
    }
  }

  Future<String> _ensureGuestSession(int generation) async {
    if (FoodRepository.instance.account.state == AccountState.signedOut) {
      throw Exception('Choose Continue as guest before starting a guest session.');
    }
    final existing = await getSessionToken();
    _checkGeneration(generation);
    if (existing != null) {
      final uid = await _secure.read(key: 'auth_uid');
      final isGuest = await _secure.read(key: 'auth_is_guest');
      _checkGeneration(generation);
      if (uid != null && isGuest == 'true') await _adoptGuestIdentity(uid, generation);
      return existing;
    }
    final storedUid = await _secure.read(key: 'auth_uid');
    final storedGuest = await _secure.read(key: 'auth_is_guest');
    final currentAcc = FoodRepository.instance.account;
    if (!currentAcc.isGuest || (storedUid != null && storedGuest != 'true')) {
      throw Exception('Your account session expired. Sign in again before scanning.');
    }
    final data = testHandler != null
        ? await testHandler!({'type': 'guest'})
        : await _postMobileAuth({'type': 'guest'}).timeout(const Duration(seconds: 30));
    final user = data['user'];
    if (data['status'] != 'success' ||
        user is! Map ||
        user['isAnonymous'] != true ||
        user['uid'] is! String ||
        (user['uid'] as String).isEmpty) {
      throw Exception('Guest session unavailable. Please retry.');
    }
    await _storeSession(
      data,
      generation,
      afterWrite: () => _adoptGuestIdentity(user['uid'] as String, generation),
    );
    _checkGeneration(generation);
    return data['token'] as String;
  }

  Future<String> createGoogleChallenge({String? guestToken}) async {
    if (testChallengeHandler != null) return testChallengeHandler!(guestToken);
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
    try {
      final request = await client
          .postUrl(Uri.parse('$defaultApiOrigin/api/auth/challenge'))
          .timeout(const Duration(seconds: 15));
      request.headers.set('Content-Type', 'application/json');
      request.headers.set('Accept', 'application/json');
      if (guestToken != null && guestToken.isNotEmpty) {
        request.headers.set('Authorization', 'Bearer $guestToken');
      }
      request.add(utf8.encode('{}'));
      final response = await request.close().timeout(const Duration(seconds: 15));
      final body = await response.transform(utf8.decoder).join().timeout(const Duration(seconds: 15));
      final decoded = jsonDecode(body);
      if (response.statusCode != 200 || decoded is! Map<String, dynamic>) {
        throw Exception(
          decoded is Map && decoded['error'] is String
              ? decoded['error'] as String
              : 'Could not start Google sign-in. Please retry.',
        );
      }
      final nonce = decoded['nonce'];
      if (nonce is! String || !RegExp(r'^[a-f0-9]{64}$').hasMatch(nonce)) {
        throw Exception('The server returned an invalid Google sign-in challenge.');
      }
      return nonce;
    } finally {
      client.close(force: true);
    }
  }

  Future<void> syncAllergiesBeforeScan(String token) async {
    final repo = FoodRepository.instance;
    final uid = repo.account.uid;
    if (await _secure.read(key: 'auth_uid') != uid) {
      throw Exception('Account changed. Please retry the scan.');
    }
    if (repo.allergiesEdited) {
      final items = repo.allergies.items;
      final response = testProfileHandler != null
          ? await testProfileHandler!('PATCH', token, {'allergens': items})
          : await _profileRequest('PATCH', token, {'allergens': items});
      if (response['status'] != 'success') {
        throw Exception('Could not save allergy preferences. Retry the scan.');
      }
      if (repo.account.uid != uid) throw Exception('Account changed. Please retry the scan.');
      if (listEquals(items, repo.allergies.items)) {
        repo.setAllergies(repo.allergies, edited: false);
      }
    } else {
      final response = testProfileHandler != null
          ? await testProfileHandler!('GET', token, null)
          : await _profileRequest('GET', token, null);
      if (repo.account.uid != uid) throw Exception('Account changed. Please retry the scan.');
      final profile = response['profile'];
      final raw = profile is Map ? profile['allergens'] : null;
      if (raw is List && !repo.allergiesEdited) {
        repo.setAllergies(
          FoodAllergies(items: FoodAllergies.normalize(raw.map((e) => e.toString()))),
          edited: false,
        );
      }
    }
  }

  Future<Map<String, dynamic>> _profileRequest(
    String method,
    String token,
    Map<String, dynamic>? payload,
  ) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
    try {
      final uri = Uri.parse('$defaultApiOrigin/api/profile');
      final request = await client.openUrl(method, uri).timeout(const Duration(seconds: 15));
      request.headers.set('Authorization', 'Bearer $token');
      request.headers.set('Accept', 'application/json');
      if (method == 'PATCH') {
        request.headers.set('Content-Type', 'application/json');
        request.add(utf8.encode(jsonEncode(payload ?? const {})));
      }
      final response = await request.close().timeout(const Duration(seconds: 15));
      final responseBody = await response.transform(utf8.decoder).join().timeout(const Duration(seconds: 15));
      final decoded = jsonDecode(responseBody);
      if (decoded is! Map<String, dynamic>) throw Exception('Invalid preference response.');
      if (response.statusCode != 200) {
        throw Exception(
          decoded['error'] is String ? decoded['error'] as String : 'Could not sync allergy preferences.',
        );
      }
      return decoded;
    } finally {
      client.close(force: true);
    }
  }

  Future<FoodAccount> saveProfile({required String name, required String handle}) async {
    final normalizedName = name.trim();
    final normalizedHandle = handle.trim().toLowerCase();
    if (normalizedName.isEmpty ||
        normalizedName.length > 80 ||
        !RegExp(r'^[a-z0-9_]{3,20}$').hasMatch(normalizedHandle)) {
      throw Exception(
        'Enter a name up to 80 characters and a handle with 3–20 letters, numbers, or underscores.',
      );
    }
    final repo = FoodRepository.instance;
    final current = repo.account;
    final generation = _authGeneration;
    if (current.isGuest) {
      final updated = current.copyWith(name: normalizedName, handle: normalizedHandle);
      await _enqueueSessionWrite(() async {
        _checkGeneration(generation);
        if (repo.account.uid != current.uid) throw Exception('Account changed. Please retry.');
        final prefs = await SharedPreferences.getInstance();
        if (!await prefs.setString('food_guest_profile_${current.uid}', jsonEncode(updated.toJson()))) {
          throw Exception('Could not save profile changes. Please retry.');
        }
        _checkGeneration(generation);
        if (repo.account.uid != current.uid) throw Exception('Account changed. Please retry.');
        await repo.setAccount(updated);
      });
      return updated;
    }
    final token = await getSessionToken();
    if (token == null) throw Exception('Your session expired. Sign in again before saving profile changes.');
    final body = {'name': normalizedName, 'handle': normalizedHandle, 'allergens': repo.allergies.items};
    final response = testProfileHandler != null
        ? await testProfileHandler!('PATCH', token, body)
        : await _profileRequest('PATCH', token, body);
    _checkGeneration(generation);
    if (repo.account.uid != current.uid) throw Exception('Account changed. Please retry.');
    if (response['status'] != 'success') {
      throw Exception(
        response['error'] is String ? response['error'] as String : 'Could not save profile changes.',
      );
    }
    final saved = response['profile'] is Map ? response['profile'] as Map : body;
    final updated = current.copyWith(
      name: saved['name'] is String ? saved['name'] as String : normalizedName,
      handle: saved['handle'] is String ? saved['handle'] as String : normalizedHandle,
    );
    final prefs = await SharedPreferences.getInstance();
    await _enqueueSessionWrite(() async {
      _checkGeneration(generation);
      if (repo.account.uid != current.uid) throw Exception('Account changed. Please retry.');
      await repo.setAccount(updated);
      _checkGeneration(generation);
      if (listEquals(body['allergens'] as List<String>, repo.allergies.items)) {
        repo.setAllergies(repo.allergies, edited: false);
      }
      if (!await prefs.setString('auth_user', jsonEncode(updated.toJson()))) {
        throw Exception('Could not save profile changes. Please retry.');
      }
      _checkGeneration(generation);
    });
    return updated;
  }

  Future<void> _adoptGuestIdentity(String uid, int generation) async {
    _checkGeneration(generation);
    final repo = FoodRepository.instance;
    if (!repo.account.isGuest || repo.account.uid == uid) return;
    final previousUid = repo.account.uid;
    final localMilestones = <String, DateTime>{};
    if (previousUid == 'guest-local') {
      for (final milestone in repo.getMilestones()) {
        if (milestone.isEarned && milestone.earnedAt != null) {
          localMilestones[milestone.id] = milestone.earnedAt!;
        }
      }
    }
    // Preserve guest profile (EI-010).
    final guestProfile = {
      'name': repo.account.name,
      'handle': repo.account.handle,
      'photoUrl': repo.account.photoUrl,
    };
    final localDraft = repo.account.uid == 'guest-local' ? repo.allergies : const FoodAllergies();
    final localScans = previousUid == 'guest-local'
        ? List<FoodScanResult>.of(repo.scans)
        : const <FoodScanResult>[];
    if (previousUid == 'guest-local') await FoodAccountMedia.reassignGuest(previousUid, uid);
    _checkGeneration(generation);
    await repo.setAccount(
      FoodAccount(
        uid: uid,
        isGuest: true,
        name: guestProfile['name']!,
        handle: guestProfile['handle']!,
        photoUrl: guestProfile['photoUrl']!,
      ),
    );
    // A verified same-device local guest may retain local records during its
    // first backend adoption; never copy data from another Firebase UID.
    repo.addScans(localScans);
    if (localMilestones.isNotEmpty) repo.restoreMilestonesFromBackup(localMilestones);
    // Store durable guest profile (EI-010).
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('food_guest_profile_$uid', jsonEncode(guestProfile));
    _checkGeneration(generation);
    if (repo.allergies.items.isEmpty && localDraft.items.isNotEmpty) repo.setAllergies(localDraft);
  }

  Future<void> _storeSession(
    Map<String, dynamic> data,
    int generation, {
    Future<void> Function()? afterWrite,
  }) {
    return _enqueueSessionWrite(() async {
      _checkGeneration(generation);
      await _writeSession(data);
      _checkGeneration(generation);
      await afterWrite?.call();
    });
  }

  Future<void> _writeSession(Map<String, dynamic> data) async {
    final token = data['token'];
    final expires = data['expiresAt'];
    final user = data['user'];
    if (token is! String ||
        token.isEmpty ||
        expires is! num ||
        expires.toInt() <= DateTime.now().millisecondsSinceEpoch ||
        user is! Map ||
        user['uid'] is! String ||
        (user['uid'] as String).isEmpty) {
      throw Exception('Server did not return a valid session.');
    }
    // Atomic session envelope (EI-008): write all session data as single versioned blob.
    final refresh = data['refreshToken'];
    final sessionEnvelope = {
      'v': 1,
      'token': token,
      'expiresAt': expires.toInt(),
      'uid': user['uid'] as String,
      'isGuest': user['isAnonymous'] == true,
    };
    if (refresh is String && refresh.isNotEmpty) {
      sessionEnvelope['refreshToken'] = refresh;
    }
    await _secure.write(key: 'auth_session', value: jsonEncode(sessionEnvelope));
    // Also write legacy keys for backward compatibility (tests and existing users).
    if (refresh is String && refresh.isNotEmpty) {
      await _secure.write(key: 'auth_refresh_token', value: refresh);
    } else {
      await _secure.delete(key: 'auth_refresh_token');
    }
    await _secure.write(key: 'auth_expires_at', value: expires.toInt().toString());
    await _secure.write(key: 'auth_uid', value: user['uid'] as String);
    await _secure.write(key: 'auth_is_guest', value: (user['isAnonymous'] == true).toString());
    await _secure.write(key: 'auth_token', value: token);
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('auth_token');
    await prefs.remove('auth_refresh_token');
    await prefs.remove('explicit_signed_out');
  }

  /// Retrieves previously persisted account on app startup, if available.
  Future<FoodAccount?> getRestoredAccount() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final userRaw = prefs.getString('auth_user');
      if (userRaw != null && userRaw.isNotEmpty) {
        final decoded = jsonDecode(userRaw) as Map<String, dynamic>;
        final acc = FoodAccount.fromJson(decoded);
        if (!acc.isGuest) {
          String? token;
          try {
            token = await getSessionToken();
          } catch (_) {
            return acc.copyWith(state: AccountState.offline, isVerified: false);
          }
          if (token == null || token.isEmpty) {
            await _secure.delete(key: 'auth_token');
            await _secure.delete(key: 'auth_refresh_token');
            await _secure.delete(key: 'auth_expires_at');
            await _secure.delete(key: 'auth_uid');
            await _secure.delete(key: 'auth_is_guest');
            await _secure.delete(key: 'auth_session');
            await prefs.remove('auth_user');
            return null;
          }
          // Never pair one user's cached profile with another user's token.
          final sessionRaw = await _secure.read(key: 'auth_session');
          final sessionUid = sessionRaw == null
              ? await _secure.read(key: 'auth_uid')
              : (jsonDecode(sessionRaw) as Map<String, dynamic>)['uid'];
          if (sessionUid != acc.uid) {
            for (final key in ['auth_session', 'auth_token', 'auth_refresh_token',
              'auth_expires_at', 'auth_uid', 'auth_is_guest']) {
              await _secure.delete(key: key);
            }
            await prefs.remove('auth_user');
            return null;
          }
        }
        return acc;
      }
      // Check new session envelope for guest sessions (EI-008).
      final sessionRaw = await _secure.read(key: 'auth_session');
      if (sessionRaw != null && sessionRaw.isNotEmpty) {
        try {
          final session = jsonDecode(sessionRaw) as Map<String, dynamic>;
          final uid = session['uid'] as String?;
          final isGuest = session['isGuest'] as bool? ?? false;
          if (uid != null && isGuest) {
            if (await getSessionToken() != null) {
              // Restore durable guest profile (EI-010).
              final prefs = await SharedPreferences.getInstance();
              final guestProfileRaw = prefs.getString('food_guest_profile_$uid');
              if (guestProfileRaw != null) {
                try {
                  final guestProfile = jsonDecode(guestProfileRaw) as Map<String, dynamic>;
                  return FoodAccount(
                    uid: uid,
                    isGuest: true,
                    name: guestProfile['name'] as String? ?? 'Shopper',
                    handle: guestProfile['handle'] as String? ?? 'shopper',
                    photoUrl: guestProfile['photoUrl'] as String? ?? '',
                    state: AccountState.guest,
                  );
                } catch (_) {}
              }
              return FoodAccount(uid: uid, isGuest: true);
            }
          }
        } catch (_) {}
      }
      // Legacy fallback.
      final uid = await _secure.read(key: 'auth_uid');
      if (uid != null && await _secure.read(key: 'auth_is_guest') == 'true') {
        try {
          if (await getSessionToken() != null) {
            // Restore durable guest profile (EI-010).
            final prefs = await SharedPreferences.getInstance();
            final guestProfileRaw = prefs.getString('food_guest_profile_$uid');
            if (guestProfileRaw != null) {
              try {
                final guestProfile = jsonDecode(guestProfileRaw) as Map<String, dynamic>;
                return FoodAccount(
                  uid: uid,
                  isGuest: true,
                  name: guestProfile['name'] as String? ?? 'Shopper',
                  handle: guestProfile['handle'] as String? ?? 'shopper',
                  photoUrl: guestProfile['photoUrl'] as String? ?? '',
                  state: AccountState.guest,
                );
              } catch (_) {}
            }
            return FoodAccount(uid: uid, isGuest: true);
          }
        } catch (_) {
          return FoodAccount(uid: uid, isGuest: true, state: AccountState.offline);
        }
      }
      if (uid != null) {
        await _secure.delete(key: 'auth_token');
        await _secure.delete(key: 'auth_refresh_token');
        await _secure.delete(key: 'auth_expires_at');
        await _secure.delete(key: 'auth_uid');
        await _secure.delete(key: 'auth_is_guest');
      }
      if (prefs.getBool('explicit_signed_out') == true) return FoodAccount.signedOut;
    } catch (e) {
      debugPrint('Failed to restore auth account: $e');
    }
    return null;
  }

  /// Authenticates with backend using Google ID token, saves session, and updates FoodAccount.
  Future<FoodAccount> authenticateWithGoogle(
    GoogleAuthResult googleResult, {
    String? currentGuestToken,
    required String nonce,
  }) async {
    final generation = ++_authGeneration;
    final Map<String, dynamic> data;
    if (testHandler != null) {
      data = await testHandler!({
        'type': 'google',
        'idToken': googleResult.idToken,
        'nonce': nonce,
      }, guestToken: currentGuestToken).timeout(const Duration(seconds: 30));
    } else {
      data = await _postMobileAuth({
        'type': 'google',
        'idToken': googleResult.idToken,
        'nonce': nonce,
      }, guestToken: currentGuestToken).timeout(const Duration(seconds: 30));
    }

    _checkGeneration(generation);
    if (data['status'] != 'success') {
      final msg = data['error'] as String? ?? data['message'] as String? ?? 'Authentication failed';
      throw Exception(msg);
    }

    final token = data['token'] as String?;
    final user = (data['user'] as Map<String, dynamic>?) ?? {};
    final uid = user['uid'] as String?;
    if (token == null || token.isEmpty || uid == null || uid.isEmpty || user['isAnonymous'] == true) {
      throw Exception('Server did not return a valid authenticated session');
    }

    final name = (user['name'] as String?)?.isNotEmpty == true
        ? user['name'] as String
        : (googleResult.displayName?.isNotEmpty == true
              ? googleResult.displayName!
              : googleResult.email.split('@').first);
    final email = user['email'] as String? ?? googleResult.email;
    final photoUrl = user['photoUrl'] as String? ?? googleResult.photoUrl ?? '';
    final handle = (user['handle'] as String?)?.isNotEmpty == true ? user['handle'] as String : 'shopper';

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
    final repository = FoodRepository.instance;
    final pendingGuestAllergies =
        currentGuestToken != null &&
            repository.account.isGuest &&
            repository.account.uid == uid &&
            repository.allergiesEdited
        ? repository.allergies
        : null;

    await _storeSession(
      data,
      generation,
      afterWrite: () async {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString('auth_user', jsonEncode(account.toJson()));
        final repo = FoodRepository.instance;
        await repo.setAccount(account);
        final serverAllergies = user['allergens'];
        if (serverAllergies is List) {
          final remote = serverAllergies.map((item) => item.toString());
          final merged = pendingGuestAllergies == null
              ? FoodAllergies.normalize(remote)
              : FoodAllergies.normalize([...remote, ...pendingGuestAllergies.items]);
          repo.setAllergies(FoodAllergies(items: merged), edited: pendingGuestAllergies != null);
        } else if (pendingGuestAllergies != null) {
          repo.setAllergies(pendingGuestAllergies, edited: true);
        }
      },
    );
    _checkGeneration(generation);

    return account;
  }

  /// Removes the current device guest profile and its local food data.
  /// Note: This is a LOCAL reset only. It does not delete the Firebase Auth
  /// identity, server scan history, profile, quota, or operations (EI-016).
  /// Server-side guest deletion requires a backend endpoint (EI-112).
  Future<void> resetGuestProfile() async {
    if (!FoodRepository.instance.account.isGuest) {
      throw StateError('Only a guest profile can be reset.');
    }
    // Clear the current guest UID before signOut switches the repository to
    // signed-out. Otherwise reset would remove the signed-out cache instead.
    await FoodRepository.instance.reset();
    await FoodAccountMedia.clearCurrent();
    await signOut();
  }

  /// Clears stored session tokens and signs out.
  Future<void> signOut() async {
    ++_authGeneration;
    _guestInFlight = null;
    _refreshInFlight = null;
    await _enqueueSessionWrite(_clearSession);
    await NativeGoogleAuth.instance.signOut();
  }

  Future<void> _clearSession() async {
    final prefs = await SharedPreferences.getInstance();
    await _secure.delete(key: 'auth_token');
    await _secure.delete(key: 'auth_refresh_token');
    await _secure.delete(key: 'auth_expires_at');
    await _secure.delete(key: 'auth_uid');
    await _secure.delete(key: 'auth_is_guest');
    await _secure.delete(key: 'auth_session');
    await prefs.remove('auth_token');
    await prefs.remove('auth_refresh_token');
    await prefs.remove('auth_user');
    await prefs.setBool('explicit_signed_out', true);
    await FoodRepository.instance.setAccount(FoodAccount.signedOut);
  }

  Future<Map<String, dynamic>> _postMobileAuth(Map<String, dynamic> body, {String? guestToken}) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
    try {
      final uri = Uri.parse('$defaultApiOrigin/api/auth/mobile');
      final request = await client.postUrl(uri).timeout(const Duration(seconds: 15));
      request.headers.set('Content-Type', 'application/json');
      request.headers.set('Accept', 'application/json');
      if (guestToken != null && guestToken.isNotEmpty) {
        request.headers.set('Authorization', 'Bearer $guestToken');
      }
      request.add(utf8.encode(jsonEncode(body)));
      final response = await request.close().timeout(const Duration(seconds: 15));
      final resBody = await response.transform(utf8.decoder).join().timeout(const Duration(seconds: 15));
      final dynamic decoded = jsonDecode(resBody);
      if (decoded is! Map<String, dynamic>) {
        throw Exception('Invalid server response format');
      }
      if (response.statusCode != 200) {
        final err =
            decoded['error'] as String? ??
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
