import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/food_contracts.dart';
import 'native_google_auth.dart';
import 'food_account_media.dart';
import 'food_http_client.dart';

typedef MobileAuthHandler =
    Future<Map<String, dynamic>> Function(Map<String, dynamic> body, {String? guestToken});
typedef ProfileHandler =
    Future<Map<String, dynamic>> Function(String method, String token, Map<String, dynamic>? body);
typedef GoogleChallengeHandler = Future<String> Function(String? guestToken);

/// Outcome classification for startup session restoration (V3 readiness contract).
enum AuthRestoreStatus { restored, noSession, storageFailure }

/// Explicit typed result distinguishing valid offline/online accounts, absence
/// of any prior session, and unreadable local storage (never treated as guest).
class AuthRestoreResult {
  const AuthRestoreResult._({required this.status, this.account, this.error, this.wasRevoked = false});

  const AuthRestoreResult.restored(FoodAccount account, {bool wasRevoked = false})
    : this._(status: AuthRestoreStatus.restored, account: account, wasRevoked: wasRevoked);

  const AuthRestoreResult.noSession({bool wasRevoked = false})
    : this._(status: AuthRestoreStatus.noSession, wasRevoked: wasRevoked);

  const AuthRestoreResult.storageFailure(Object error)
    : this._(status: AuthRestoreStatus.storageFailure, error: error);

  final AuthRestoreStatus status;
  final FoodAccount? account;
  final Object? error;
  final bool wasRevoked;
}

/// Typed HTTP auth response error distinguishing revocation (401/403) from
/// transient failures (429/5xx) so offline/5xx never wipe cached sessions.
class MobileAuthHttpException implements Exception {
  const MobileAuthHttpException(this.statusCode, this.message);

  final int statusCode;
  final String message;

  bool get isRevoked => statusCode == 401 || statusCode == 403;

  @override
  String toString() => 'MobileAuthHttpException($statusCode): $message';
}

class PendingAllergyConflict {
  const PendingAllergyConflict({
    required this.guestUid,
    required this.memberUid,
    required this.guestAllergies,
    required this.memberAllergies,
  });

  final String guestUid;
  final String memberUid;
  final FoodAllergies guestAllergies;
  final FoodAllergies memberAllergies;
}

class _SessionSnapshot {
  const _SessionSnapshot({
    required this.present,
    required this.valid,
    required this.fromEnvelope,
    this.uid,
    this.isGuest,
    this.token,
    this.expiresAt,
    this.refreshToken,
  });

  final bool present;
  final bool valid;
  final bool fromEnvelope;
  final String? uid;
  final bool? isGuest;
  final String? token;
  final int? expiresAt;
  final String? refreshToken;
}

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
  @visibleForTesting
  Future<String?> Function(String key)? testSecureRead;
  static const _secure = FlutterSecureStorage();
  static const _legacySecureKeys = [
    'auth_token',
    'auth_refresh_token',
    'auth_expires_at',
    'auth_uid',
    'auth_is_guest',
  ];
  Future<String?>? _refreshInFlight;
  Future<String>? _guestInFlight;
  Future<void>? _sessionWrite;
  int _authGeneration = 0;
  String? _allergiesSyncedUid;
  String? _welcomeSyncedUid;
  Object? _lastMilestoneSyncError;
  PendingAllergyConflict? _pendingAllergyConflict;

  PendingAllergyConflict? get pendingAllergyConflict => _pendingAllergyConflict;
  Object? get lastMilestoneSyncError => _lastMilestoneSyncError;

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

  Future<String?> _readSecure(String key) async {
    if (testSecureRead != null) return testSecureRead!(key);
    return _secure.read(key: key);
  }

  Future<_SessionSnapshot> _readSessionSnapshot() async {
    final sessionRaw = await _readSecure('auth_session');
    if (sessionRaw != null && sessionRaw.isNotEmpty) {
      try {
        final decoded = jsonDecode(sessionRaw);
        if (decoded is! Map<String, dynamic>) {
          return const _SessionSnapshot(present: true, valid: false, fromEnvelope: true);
        }
        final v = decoded['v'];
        final uid = decoded['uid'];
        final isGuest = decoded['isGuest'];
        final token = decoded['token'];
        final expiresAt = decoded['expiresAt'];
        final refreshToken = decoded['refreshToken'];
        final hasAccess = token is String && token.isNotEmpty && expiresAt is int;
        final hasRefresh = refreshToken is String && refreshToken.isNotEmpty;
        if (v != 1 || uid is! String || uid.isEmpty || isGuest is! bool || (!hasAccess && !hasRefresh)) {
          return const _SessionSnapshot(present: true, valid: false, fromEnvelope: true);
        }
        return _SessionSnapshot(
          present: true,
          valid: true,
          fromEnvelope: true,
          uid: uid,
          isGuest: isGuest,
          token: token is String && token.isNotEmpty ? token : null,
          expiresAt: expiresAt is int ? expiresAt : null,
          refreshToken: refreshToken is String && refreshToken.isNotEmpty ? refreshToken : null,
        );
      } catch (_) {
        // Damaged envelope supersedes legacy keys and fails closed (EI-008).
        return const _SessionSnapshot(present: true, valid: false, fromEnvelope: true);
      }
    }

    final token = await _readSecure('auth_token');
    final uid = await _readSecure('auth_uid');
    final isGuestRaw = await _readSecure('auth_is_guest');
    final expiresRaw = await _readSecure('auth_expires_at');
    final refresh = await _readSecure('auth_refresh_token');
    final hasAny =
        (token != null && token.isNotEmpty) ||
        (uid != null && uid.isNotEmpty) ||
        (isGuestRaw != null && isGuestRaw.isNotEmpty) ||
        (expiresRaw != null && expiresRaw.isNotEmpty) ||
        (refresh != null && refresh.isNotEmpty);
    if (!hasAny) {
      return const _SessionSnapshot(present: false, valid: false, fromEnvelope: false);
    }
    if (isGuestRaw != null && isGuestRaw != 'true' && isGuestRaw != 'false') {
      return const _SessionSnapshot(present: true, valid: false, fromEnvelope: false);
    }
    final expiresAt = expiresRaw == null ? null : int.tryParse(expiresRaw);
    final hasAccess = token != null && token.isNotEmpty && expiresAt != null;
    final hasRefresh = refresh != null && refresh.isNotEmpty;
    if (!hasAccess && !hasRefresh) {
      return const _SessionSnapshot(present: true, valid: false, fromEnvelope: false);
    }
    return _SessionSnapshot(
      present: true,
      valid: true,
      fromEnvelope: false,
      uid: (uid != null && uid.isNotEmpty) ? uid : null,
      isGuest: isGuestRaw == null ? null : isGuestRaw == 'true',
      token: token != null && token.isNotEmpty ? token : null,
      expiresAt: expiresAt,
      refreshToken: refresh != null && refresh.isNotEmpty ? refresh : null,
    );
  }

  Future<void> _deleteAllSecureSessionKeys() async {
    await _secure.delete(key: 'auth_session');
    for (final key in _legacySecureKeys) {
      await _secure.delete(key: key);
    }
  }

  Future<String?> getSessionToken({
    Duration refreshTimeout = const Duration(seconds: 8),
    HttpRequestCancelToken? cancelToken,
  }) async {
    final snap = await _readSessionSnapshot();
    if (!snap.valid) return null;
    final now = DateTime.now().millisecondsSinceEpoch;
    if (snap.token != null && snap.expiresAt != null && snap.expiresAt! > now + 60000) {
      if (!snap.fromEnvelope && snap.uid == null) return null;
      return snap.token;
    }
    final refresh = snap.refreshToken;
    if (refresh == null || refresh.isEmpty) return null;
    _refreshInFlight ??= _refreshSession(
      refresh,
      expectedUid: snap.uid,
      timeout: refreshTimeout,
      cancelToken: cancelToken,
    );
    try {
      return await _refreshInFlight;
    } finally {
      _refreshInFlight = null;
    }
  }

  Future<String?> _refreshSession(
    String refresh, {
    String? expectedUid,
    Duration timeout = const Duration(seconds: 8),
    HttpRequestCancelToken? cancelToken,
  }) async {
    final generation = _authGeneration;
    final ownCancel = cancelToken == null ? HttpRequestCancelToken() : null;
    final effectiveCancel = cancelToken ?? ownCancel!;
    final Map<String, dynamic> data;
    try {
      data = testHandler != null
          ? await testHandler!({'type': 'refresh', 'refreshToken': refresh}).timeout(timeout)
          : await _postMobileAuth(
              {'type': 'refresh', 'refreshToken': refresh},
              timeout: timeout,
              cancelToken: effectiveCancel,
            ).timeout(timeout);
    } on TimeoutException {
      effectiveCancel.cancel();
      rethrow;
    } on MobileAuthHttpException catch (e) {
      // Only treat explicit 401/403 revocation as dead session; 429 and 5xx stay offline-capable.
      if (e.isRevoked) return null;
      rethrow;
    }
    _checkGeneration(generation);
    if (data['status'] != 'success') return null;
    final user = data['user'];
    final currentSnap = await _readSessionSnapshot();
    final currentUid = expectedUid ?? currentSnap.uid;
    if (user is! Map || user['uid'] is! String || (currentUid != null && user['uid'] != currentUid)) {
      return null;
    }
    final prefs = await SharedPreferences.getInstance();
    final cached = prefs.getString('auth_user');
    if (cached != null) {
      try {
        if (user['uid'] != (jsonDecode(cached) as Map<String, dynamic>)['uid']) return null;
      } catch (_) {
        return null;
      }
    }
    if (currentUid == null && cached == null) return null;
    final next = data['token'];
    if (next is! String || next.isEmpty) return null;
    await _storeSession(data, generation);
    return next;
  }

  /// Ensures an active authenticated session token. Only creates an anonymous
  /// guest session when [allowGuestCreation] is true and the user is not signed out.
  Future<String> ensureAuthenticatedSession({bool allowGuestCreation = false}) async {
    if (!allowGuestCreation) {
      if (FoodRepository.instance.account.state == AccountState.signedOut) {
        throw Exception('Sign in or choose Continue as guest to continue.');
      }
      final existing = await getSessionToken();
      if (existing != null) return existing;
      throw Exception('Your account session expired. Sign in again to continue.');
    }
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

  /// Explicitly creates or reuses a guest session when the user is in guest mode.
  Future<String> createGuestSession() => ensureAuthenticatedSession(allowGuestCreation: true);

  /// Requires an active non-guest member session token.
  Future<String> requireMemberSession() async {
    final acc = FoodRepository.instance.account;
    if (acc.isGuest || acc.state == AccountState.signedOut) {
      throw Exception('Sign in with Google to perform this action.');
    }
    final token = await getSessionToken();
    if (token == null) {
      throw Exception('Your account session expired. Sign in again to continue.');
    }
    return token;
  }

  Future<String> ensureGuestSession() => ensureAuthenticatedSession(allowGuestCreation: true);

  Future<String> _ensureGuestSession(int generation) async {
    if (FoodRepository.instance.account.state == AccountState.signedOut) {
      throw Exception('Choose Continue as guest before starting a guest session.');
    }
    final existing = await getSessionToken();
    _checkGeneration(generation);
    if (existing != null) {
      final snap = await _readSessionSnapshot();
      _checkGeneration(generation);
      if (snap.valid && snap.uid != null && snap.isGuest == true) {
        await _adoptGuestIdentity(snap.uid!, generation);
      }
      return existing;
    }
    final snap = await _readSessionSnapshot();
    final currentAcc = FoodRepository.instance.account;
    if (!currentAcc.isGuest || (snap.uid != null && snap.isGuest != true)) {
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
    final result = await FoodHttpClient.requestJson(
      'POST',
      Uri.parse('$defaultApiOrigin/api/auth/challenge'),
      headers: {if (guestToken != null && guestToken.isNotEmpty) 'Authorization': 'Bearer $guestToken'},
      jsonBody: const <String, dynamic>{},
    );
    final decoded = result.body;
    if (result.statusCode != 200) {
      throw Exception(
        decoded['error'] is String
            ? decoded['error'] as String
            : 'Could not start Google sign-in. Please retry.',
      );
    }
    final nonce = decoded['nonce'];
    if (nonce is! String || !RegExp(r'^[a-f0-9]{64}$').hasMatch(nonce)) {
      throw Exception('The server returned an invalid Google sign-in challenge.');
    }
    return nonce;
  }

  Future<void> syncAllergiesBeforeScan(String token, {bool forceRefresh = true}) async {
    final repo = FoodRepository.instance;
    final uid = repo.account.uid;
    final repoGen = repo.accountGeneration;
    final authGen = _authGeneration;
    final snap = await _readSessionSnapshot();
    if (!snap.valid ||
        snap.uid != uid ||
        repo.account.uid != uid ||
        repo.accountGeneration != repoGen ||
        _authGeneration != authGen) {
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
      if (repo.account.uid != uid || repo.accountGeneration != repoGen || _authGeneration != authGen) {
        throw Exception('Account changed. Please retry the scan.');
      }
      if (listEquals(items, repo.allergies.items)) {
        repo.setAllergies(repo.allergies, edited: false);
        _allergiesSyncedUid = uid;
      }
    } else if (forceRefresh || _allergiesSyncedUid != uid) {
      final response = testProfileHandler != null
          ? await testProfileHandler!('GET', token, null)
          : await _profileRequest('GET', token, null);
      if (repo.account.uid != uid || repo.accountGeneration != repoGen || _authGeneration != authGen) {
        throw Exception('Account changed. Please retry the scan.');
      }
      final profile = response['profile'];
      if (profile is Map) {
        _applyServerMilestones(profile['milestones'], expectedUid: uid, expectedGeneration: repoGen);
        final raw = profile['allergens'];
        if (raw is List && !repo.allergiesEdited) {
          repo.setAllergies(
            FoodAllergies(items: FoodAllergies.normalize(raw.map((e) => e.toString()))),
            edited: false,
          );
        }
      }
      _allergiesSyncedUid = uid;
    }
    if (_welcomeSyncedUid != uid &&
        repo.getMilestones().any((m) => m.id == 'welcome' && m.isEarned && m.earnedAt != null)) {
      unawaited(syncCurrentAccountMilestones());
    }
  }

  void _applyServerMilestones(dynamic raw, {String? expectedUid, int? expectedGeneration}) {
    if (raw is! Map) return;
    final repo = FoodRepository.instance;
    if (expectedUid != null && repo.account.uid != expectedUid) return;
    if (expectedGeneration != null && repo.accountGeneration != expectedGeneration) return;
    final parsed = <String, DateTime>{};
    raw.forEach((key, value) {
      if (key is String && value is String) {
        final date = DateTime.tryParse(value);
        if (date != null) parsed[key] = date;
      }
    });
    if (parsed.isNotEmpty) repo.applyServerMilestones(parsed);
  }

  /// Syncs client-writable welcome achievement for the current account with owner/generation guards (R3-001, R3-002).
  Future<void> syncCurrentAccountMilestones() async {
    final repo = FoodRepository.instance;
    if (repo.account.state == AccountState.signedOut) return;
    final ownerUid = repo.account.uid;
    final repoGen = repo.accountGeneration;
    final authGen = _authGeneration;
    try {
      final token = await getSessionToken();
      if (token == null || token.isEmpty) return;
      if (repo.account.uid != ownerUid || repo.accountGeneration != repoGen || _authGeneration != authGen) {
        return;
      }
      await syncMilestones(
        token,
        expectedUid: ownerUid,
        expectedRepositoryGeneration: repoGen,
        expectedAuthGeneration: authGen,
      );
    } catch (e) {
      if (repo.account.uid == ownerUid && repo.accountGeneration == repoGen && _authGeneration == authGen) {
        _lastMilestoneSyncError = e;
      }
      debugPrint('Milestone sync deferred: $e');
    }
  }

  /// Syncs only client-writable milestones ('welcome') to the authenticated cloud profile (R3-001, R3-002).
  Future<void> syncMilestones(
    String token, {
    String? expectedUid,
    int? expectedRepositoryGeneration,
    int? expectedAuthGeneration,
  }) async {
    final repo = FoodRepository.instance;
    if (repo.account.state == AccountState.signedOut) return;
    final ownerUid = expectedUid ?? repo.account.uid;
    final repoGen = expectedRepositoryGeneration ?? repo.accountGeneration;
    final authGen = expectedAuthGeneration ?? _authGeneration;

    bool isStillOwner() =>
        repo.account.state != AccountState.signedOut &&
        repo.account.uid == ownerUid &&
        repo.accountGeneration == repoGen &&
        _authGeneration == authGen;

    if (!isStillOwner()) throw Exception('Account changed. Milestone sync aborted.');

    final snap = await _readSessionSnapshot();
    if (!isStillOwner()) throw Exception('Account changed. Milestone sync aborted.');
    if (snap.present && (!snap.valid || (snap.uid != null && snap.uid != ownerUid))) {
      throw Exception('Session owner mismatch. Milestone sync aborted.');
    }

    // Only 'welcome' is client-writable; scan/additive/label_master milestones are server-owned (R3-001).
    final welcome = repo
        .getMilestones()
        .where((m) => m.id == 'welcome' && m.isEarned && m.earnedAt != null)
        .firstOrNull;
    if (welcome == null) return;
    final payload = {'welcome': welcome.earnedAt!.toUtc().toIso8601String()};

    final response = testProfileHandler != null
        ? await testProfileHandler!('PATCH', token, {'milestones': payload})
        : await _profileRequest('PATCH', token, {'milestones': payload});
    if (!isStillOwner()) throw Exception('Account changed. Milestone response ignored.');
    final profile = response['profile'];
    if (profile is Map) {
      _applyServerMilestones(profile['milestones'], expectedUid: ownerUid, expectedGeneration: repoGen);
    }
    _welcomeSyncedUid = ownerUid;
    _lastMilestoneSyncError = null;
  }

  Future<Map<String, dynamic>> _profileRequest(
    String method,
    String token,
    Map<String, dynamic>? payload,
  ) async {
    final result = await FoodHttpClient.requestJson(
      method,
      Uri.parse('$defaultApiOrigin/api/profile'),
      headers: {'Authorization': 'Bearer $token'},
      jsonBody: method == 'PATCH' ? (payload ?? const <String, dynamic>{}) : null,
    );
    final decoded = result.body;
    if (result.statusCode != 200) {
      throw Exception(
        decoded['error'] is String ? decoded['error'] as String : 'Could not sync allergy preferences.',
      );
    }
    return decoded;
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
    final localDraft = previousUid == 'guest-local' ? repo.allergies : const FoodAllergies();
    final localAllergiesEdited = previousUid == 'guest-local' && repo.allergiesEdited;
    final localOnboarded = previousUid == 'guest-local' && repo.isCurrentAccountOnboarded;
    final localScans = previousUid == 'guest-local'
        ? List<FoodScanResult>.of(repo.scans)
        : const <FoodScanResult>[];
    if (previousUid == 'guest-local') await FoodAccountMedia.reassignGuest(previousUid, uid);
    _checkGeneration(generation);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('food_guest_profile_$uid', jsonEncode(guestProfile));
    _checkGeneration(generation);
    await repo.adoptLocalGuest(
      account: FoodAccount(
        uid: uid,
        isGuest: true,
        name: guestProfile['name']!,
        handle: guestProfile['handle']!,
        photoUrl: guestProfile['photoUrl']!,
      ),
      scans: localScans,
      milestones: localMilestones,
      allergies: localDraft,
      allergiesEdited: localAllergiesEdited,
      onboarded: localOnboarded,
    );
    _checkGeneration(generation);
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
    for (final key in _legacySecureKeys) {
      await _secure.delete(key: key);
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('auth_token');
    await prefs.remove('auth_refresh_token');
    await prefs.remove('explicit_signed_out');
  }

  /// Retrieves previously persisted account with explicit distinction between
  /// valid cached/offline sessions, clean no-session installs, and storage errors.
  Future<AuthRestoreResult> restoreAccount({
    Duration refreshTimeout = const Duration(seconds: 8),
    HttpRequestCancelToken? cancelToken,
  }) async {
    final SharedPreferences prefs;
    final _SessionSnapshot snap;
    try {
      prefs = await SharedPreferences.getInstance();
      snap = await _readSessionSnapshot();
    } catch (e) {
      debugPrint('Storage failure restoring auth account: $e');
      return AuthRestoreResult.storageFailure(e);
    }

    if (snap.present && !snap.valid) {
      try {
        await _deleteAllSecureSessionKeys();
        await prefs.remove('auth_user');
      } catch (e) {
        return AuthRestoreResult.storageFailure(e);
      }
      return const AuthRestoreResult.noSession();
    }

    String? userRaw;
    try {
      userRaw = prefs.getString('auth_user');
    } catch (e) {
      return AuthRestoreResult.storageFailure(e);
    }

    if (userRaw != null && userRaw.isNotEmpty) {
      final FoodAccount acc;
      try {
        final decoded = jsonDecode(userRaw) as Map<String, dynamic>;
        acc = FoodAccount.fromJson(decoded);
      } catch (_) {
        // Damaged cached profile metadata: fail closed without guessing another user.
        try {
          await _deleteAllSecureSessionKeys();
          await prefs.remove('auth_user');
        } catch (e) {
          return AuthRestoreResult.storageFailure(e);
        }
        return const AuthRestoreResult.noSession();
      }
      if (!acc.isGuest) {
        String? token;
        try {
          token = await getSessionToken(refreshTimeout: refreshTimeout, cancelToken: cancelToken);
        } on MobileAuthHttpException catch (e) {
          if (!e.isRevoked) {
            return AuthRestoreResult.restored(acc.copyWith(state: AccountState.offline, isVerified: false));
          }
          token = null;
        } catch (_) {
          // Network, DNS, 429, 5xx, timeout, or transient read keeps cached offline session safely.
          return AuthRestoreResult.restored(acc.copyWith(state: AccountState.offline, isVerified: false));
        }
        if (token == null || token.isEmpty) {
          await _deleteAllSecureSessionKeys();
          await prefs.remove('auth_user');
          return const AuthRestoreResult.noSession(wasRevoked: true);
        }
        // Never pair one user's cached profile with another user's token.
        final currentSnap = await _readSessionSnapshot();
        if (!currentSnap.valid || currentSnap.uid != acc.uid || currentSnap.isGuest == true) {
          await _deleteAllSecureSessionKeys();
          await prefs.remove('auth_user');
          return const AuthRestoreResult.noSession(wasRevoked: true);
        }
      }
      return AuthRestoreResult.restored(acc);
    }

    if (snap.present && snap.valid && snap.isGuest == true && snap.uid != null) {
      try {
        final token = await getSessionToken(refreshTimeout: refreshTimeout, cancelToken: cancelToken);
        if (token != null) {
          final guestProfileRaw = prefs.getString('food_guest_profile_${snap.uid}');
          if (guestProfileRaw != null) {
            try {
              final guestProfile = jsonDecode(guestProfileRaw) as Map<String, dynamic>;
              return AuthRestoreResult.restored(
                FoodAccount(
                  uid: snap.uid!,
                  isGuest: true,
                  name: guestProfile['name'] as String? ?? 'Shopper',
                  handle: guestProfile['handle'] as String? ?? 'shopper',
                  photoUrl: guestProfile['photoUrl'] as String? ?? '',
                  state: AccountState.guest,
                ),
              );
            } catch (_) {}
          }
          return AuthRestoreResult.restored(FoodAccount(uid: snap.uid!, isGuest: true));
        }
      } on MobileAuthHttpException catch (e) {
        if (!e.isRevoked) {
          return AuthRestoreResult.restored(
            FoodAccount(uid: snap.uid!, isGuest: true, state: AccountState.offline),
          );
        }
      } catch (_) {
        return AuthRestoreResult.restored(
          FoodAccount(uid: snap.uid!, isGuest: true, state: AccountState.offline),
        );
      }
    }

    if (snap.present) {
      // Incomplete or member-without-metadata session cannot be restored safely.
      await _deleteAllSecureSessionKeys();
    }
    if (prefs.getBool('explicit_signed_out') == true) {
      return const AuthRestoreResult.restored(FoodAccount.signedOut);
    }
    return const AuthRestoreResult.noSession();
  }

  /// Retrieves previously persisted account on app startup, if available.
  Future<FoodAccount?> getRestoredAccount() async {
    final result = await restoreAccount();
    return result.account;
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
    final previousAccount = repository.account;
    final previousAllergies = repository.allergies;
    final previousEdited = repository.allergiesEdited;
    final previousOnboarded = repository.isCurrentAccountOnboarded;
    final pendingGuestAllergies =
        currentGuestToken != null && previousAccount.isGuest && previousAccount.uid == uid && previousEdited
        ? previousAllergies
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
        final normalizedRemote = serverAllergies is List
            ? FoodAllergies.normalize(serverAllergies.map((item) => item.toString()))
            : const <String>[];
        if (serverAllergies is List) {
          final merged = pendingGuestAllergies == null
              ? normalizedRemote
              : FoodAllergies.normalize([...normalizedRemote, ...pendingGuestAllergies.items]);
          repo.setAllergies(FoodAllergies(items: merged), edited: pendingGuestAllergies != null);
        } else if (pendingGuestAllergies != null) {
          repo.setAllergies(pendingGuestAllergies, edited: true);
        }
        _applyServerMilestones(user['milestones']);
        final hasServerProfileHistory =
            (user['milestones'] is Map && (user['milestones'] as Map).isNotEmpty) ||
            normalizedRemote.isNotEmpty ||
            (previousAccount.isGuest && previousAccount.uid == uid && previousOnboarded);
        if (hasServerProfileHistory && !repo.isCurrentAccountOnboarded) {
          await repo.markAccountOnboarded();
        }
        if (previousAccount.isGuest &&
            previousAccount.uid != uid &&
            previousEdited &&
            previousAllergies.items.isNotEmpty &&
            !listEquals(previousAllergies.items, normalizedRemote)) {
          _pendingAllergyConflict = PendingAllergyConflict(
            guestUid: previousAccount.uid,
            memberUid: uid,
            guestAllergies: previousAllergies,
            memberAllergies: FoodAllergies(items: normalizedRemote),
          );
        } else {
          _pendingAllergyConflict = null;
        }
        _allergiesSyncedUid = pendingGuestAllergies == null ? uid : null;
      },
    );
    _checkGeneration(generation);

    return account;
  }

  /// Resolves an unsynced guest allergy conflict after switching to an existing member (EI-006).
  Future<void> resolveAllergyConflict({required bool importGuest}) async {
    final conflict = _pendingAllergyConflict;
    if (conflict == null) return;
    _pendingAllergyConflict = null;
    if (!importGuest) return;
    final repo = FoodRepository.instance;
    if (repo.account.uid != conflict.memberUid) return;
    final merged = FoodAllergies.normalize([
      ...conflict.memberAllergies.items,
      ...conflict.guestAllergies.items,
    ]);
    repo.setAllergies(FoodAllergies(items: merged), edited: true);
    final token = await getSessionToken();
    if (token != null) await syncAllergiesBeforeScan(token);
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
    _allergiesSyncedUid = null;
    _welcomeSyncedUid = null;
    _lastMilestoneSyncError = null;
    _pendingAllergyConflict = null;
    await _enqueueSessionWrite(_clearSession);
    await NativeGoogleAuth.instance.signOut();
  }

  Future<void> _clearSession() async {
    final prefs = await SharedPreferences.getInstance();
    await _deleteAllSecureSessionKeys();
    await prefs.remove('auth_token');
    await prefs.remove('auth_refresh_token');
    await prefs.remove('auth_user');
    await prefs.setBool('explicit_signed_out', true);
    await FoodRepository.instance.setAccount(FoodAccount.signedOut);
  }

  Future<Map<String, dynamic>> _postMobileAuth(
    Map<String, dynamic> body, {
    String? guestToken,
    Duration timeout = const Duration(seconds: 15),
    HttpRequestCancelToken? cancelToken,
  }) async {
    final result = await FoodHttpClient.requestJson(
      'POST',
      Uri.parse('$defaultApiOrigin/api/auth/mobile'),
      headers: {if (guestToken != null && guestToken.isNotEmpty) 'Authorization': 'Bearer $guestToken'},
      jsonBody: body,
      requestTimeout: timeout,
      cancelToken: cancelToken,
    );
    final decoded = result.body;
    if (result.statusCode != 200) {
      final err =
          decoded['error'] as String? ??
          decoded['message'] as String? ??
          'Server returned ${result.statusCode}';
      throw MobileAuthHttpException(result.statusCode, err);
    }
    return decoded;
  }
}
