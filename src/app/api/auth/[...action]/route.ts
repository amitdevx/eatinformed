import { randomUUID, createHash, randomBytes, createCipheriv, createDecipheriv } from 'crypto';
import { NextRequest, NextResponse } from 'next/server';
import { z } from 'zod';
import { adminAuth, adminDb } from '@/lib/firebase-admin';
import { authenticate, checkOrigin, readJson } from '@/lib/request';
import { ApiError } from '@/lib/api-error';
import { apiFailure } from '@/lib/scan-service';
import { validateGoogleIdToken, DEFAULT_GOOGLE_WEB_CLIENT_ID } from '@/lib/google-auth';
import { consumeGoogleAuthChallenge, issueGoogleAuthChallenge } from '@/lib/google-auth-challenges';
import { ensureGoogleProfile } from '@/lib/google-profile';
import { getNimHealth, isNimConfigured } from '@/ai/nim';
import { Timestamp } from 'firebase-admin/firestore';

type Context = { params: Promise<{ action?: string[] }> };
const mobileSchema = z.discriminatedUnion('type', [
  z.object({ type: z.literal('guest') }).strict(),
  z.object({ type: z.enum(['signIn', 'signUp']), email: z.string().email().max(254), password: z.string().min(6).max(256) }).strict(),
  z.object({ type: z.literal('google'), idToken: z.string().min(1).max(8192), nonce: z.string().regex(/^[a-f0-9]{64}$/) }).strict(),
  z.object({ type: z.literal('refresh'), refreshToken: z.string().min(1).max(8192) }).strict(),
  z.object({ type: z.literal('link'), email: z.string().email().max(254), password: z.string().min(6).max(256), idToken: z.string().min(1).max(8192) }).strict(),
]);
async function limitGuestCreation(request: NextRequest) {
  if (!adminDb) throw new ApiError(503, 'auth_unavailable', 'Authentication is temporarily unavailable.');
  const forwarded = request.headers.get('x-forwarded-for')?.split(',').map(value => value.trim()).filter(Boolean);
    const address = request.headers.get('x-real-ip')?.trim() || forwarded?.at(-1) || 'unknown';
  const ref = adminDb.collection('guestRateLimits').doc(createHash('sha256').update(address).digest('hex'));
  const now = Date.now(), windowMs = 15 * 60 * 1000, maxGuests = 5;
  await adminDb.runTransaction(async tx => {
    const snapshot = await tx.get(ref);
    const recent = ((snapshot.data()?.timestamps || []) as number[]).filter(time => Number.isFinite(time) && now - time < windowMs);
    if (recent.length >= maxGuests) {
      throw new ApiError(429, 'too_many_requests', 'Too many guest accounts created. Please wait before trying again.');
    }
    tx.set(ref, {
      timestamps: [...recent, now],
      expiresAt: Timestamp.fromMillis(now + windowMs * 2),
    });
  });
}
export async function POST(request: NextRequest, context: Context) {
  const requestId = randomUUID();
  let stage = 'request';
  try {
    const { action } = await context.params;
    if (action?.length !== 1) throw new ApiError(404, 'not_found', 'Not found.');
    checkOrigin(request);
    if (action[0] === 'challenge') {
      if (!adminAuth || !adminDb) throw new ApiError(503, 'auth_unavailable', 'Authentication is temporarily unavailable.');
      const input = z.object({}).strict().safeParse(await readJson(request, 1024));
      if (!input.success) throw new ApiError(400, 'invalid_input', 'Invalid Google sign-in challenge request.');
      const identity = request.headers.has('authorization') ? await authenticate(request) : null;
      const forwarded = request.headers.get('x-forwarded-for')?.split(',').map(value => value.trim()).filter(Boolean);
      const clientAddress = request.headers.get('x-real-ip')?.trim() || forwarded?.at(-1) || null;
      const nonce = await issueGoogleAuthChallenge(adminDb, identity, clientAddress);
      return NextResponse.json({ status: 'success', nonce }, { headers: { 'Cache-Control': 'no-store' } });
    }
    if (action[0] === 'logout') {
      let revokedTokens = false;
      if (adminAuth && (request.headers.has('authorization') || request.cookies.get('session')?.value)) {
        try {
          const identity = await authenticate(request);
          const payload = request.headers.get('content-type')?.includes('application/json')
            ? await readJson(request, 512).catch(() => null)
            : null;
          if (payload && typeof payload === 'object' && 'revokeAll' in payload && payload.revokeAll === true) {
            await adminAuth.revokeRefreshTokens(identity.uid);
            revokedTokens = true;
          }
        } catch {
          // Local cookie clearing must still succeed even if the caller's session already expired.
        }
      }
      const response = NextResponse.json({ status: 'success', revokedTokens, scope: revokedTokens ? 'all_sessions' : 'local_cookie' });
      response.cookies.set('session', '', { httpOnly: true, secure: process.env.NODE_ENV === 'production', sameSite: 'lax', path: '/', maxAge: 0 });
      return response;
    }
    if (!adminAuth) throw new ApiError(503, 'auth_unavailable', 'Authentication is temporarily unavailable.');
    let body = await readJson(request, 16384);
    let bridgeExpectedUid: string | null = null;
    if (action[0] === 'bridge') {
      if (!adminDb) throw new ApiError(503, 'store_unavailable', 'Sign-in is temporarily unavailable.');
      // Never encrypt long-lived credentials with a public or implicit fallback key.
      const encryptionKey = process.env.BRIDGE_ENCRYPTION_KEY;
      if (!encryptionKey || Buffer.byteLength(encryptionKey, 'utf8') < 32) {
        throw new ApiError(503, 'auth_unavailable', 'Legacy sign-in is temporarily unavailable.');
      }
      const key = createHash('sha256').update(encryptionKey).digest();
      const encrypt = (text: string) => {
        const iv = randomBytes(12);
        const cipher = createCipheriv('aes-256-gcm', key, iv);
        const encrypted = Buffer.concat([cipher.update(text, 'utf8'), cipher.final()]);
        const authTag = cipher.getAuthTag();
        return iv.toString('base64') + ':' + encrypted.toString('base64') + ':' + authTag.toString('base64');
      };
      const decrypt = (payload: string) => {
        try {
          const [ivB64, encryptedB64, authTagB64] = payload.split(':');
          const iv = Buffer.from(ivB64, 'base64');
          const encrypted = Buffer.from(encryptedB64, 'base64');
          const authTag = Buffer.from(authTagB64, 'base64');
          const decipher = createDecipheriv('aes-256-gcm', key, iv);
          decipher.setAuthTag(authTag);
          return Buffer.concat([decipher.update(encrypted), decipher.final()]).toString('utf8');
        } catch {
          throw new Error('Decryption failed');
        }
      };
      const create = z.object({ mode: z.literal('create'), idToken: z.string().max(8192), refreshToken: z.string().max(8192), challenge: z.string().regex(/^[a-f0-9]{64}$/) }).strict().safeParse(body);
      if (create.success) {
        const claims = await adminAuth.verifyIdToken(create.data.idToken, true);
        const code = randomUUID();
        const encryptedRefreshToken = encrypt(create.data.refreshToken);
        await adminDb.collection('authExchanges').doc(code).create({ uid: claims.uid, refreshToken: encryptedRefreshToken, challenge: create.data.challenge, expiresAt: Timestamp.fromMillis(Date.now() + 60000) });
        return NextResponse.json({ code }, { headers: { 'Cache-Control': 'no-store' } });
      }
      const exchange = z.object({ mode: z.literal('exchange'), code: z.string().uuid(), verifier: z.string().min(32).max(128) }).strict().safeParse(body);
      if (!exchange.success) throw new ApiError(400, 'invalid_exchange', 'Invalid sign-in exchange.');
      const ref = adminDb.collection('authExchanges').doc(exchange.data.code);
      const exchanged = await adminDb.runTransaction(async tx => {
        const record = await tx.get(ref), data = record.data();
        const expiresAt = data?.expiresAt instanceof Timestamp ? data.expiresAt.toMillis() : Number(data?.expiresAt);
        if (!data || !Number.isFinite(expiresAt) || expiresAt < Date.now() || data.challenge !== createHash('sha256').update(exchange.data.verifier).digest('hex')) throw new ApiError(401, 'invalid_exchange', 'Sign-in expired. Please try again.');
        if (typeof data.uid !== 'string' || !data.uid) throw new ApiError(401, 'invalid_exchange', 'Sign-in expired. Please try again.');
        tx.delete(ref);
        return { refreshToken: decrypt(data.refreshToken), uid: data.uid as string };
      });
      bridgeExpectedUid = exchanged.uid;
      body = { type: 'refresh', refreshToken: exchanged.refreshToken };
    }
    if (action[0] === 'login') {
      const input = z.object({ idToken: z.string().min(1).max(8192) }).strict().safeParse(body);
      if (!input.success) throw new ApiError(400, 'invalid_input', 'A Firebase ID token is required.');
      let claims;
      try { claims = await adminAuth.verifyIdToken(input.data.idToken, true); }
      catch { throw new ApiError(401, 'invalid_credentials', 'Please sign in again.'); }
      if (Date.now() / 1000 - claims.auth_time > 300) throw new ApiError(401, 'recent_login_required', 'Please sign in again.');
      const expiresIn = 14 * 86400000;
      const session = await adminAuth.createSessionCookie(input.data.idToken, { expiresIn });
      const response = NextResponse.json({ status: 'success' });
      response.cookies.set('session', session, { httpOnly: true, secure: process.env.NODE_ENV === 'production', sameSite: 'lax', path: '/', maxAge: expiresIn / 1000 });
      return response;
    }
    if (action[0] !== 'mobile' && action[0] !== 'bridge') throw new ApiError(404, 'not_found', 'Not found.');
    const input = mobileSchema.safeParse(body);
    if (!input.success) throw new ApiError(400, 'invalid_input', 'Check the authentication details and try again.');
    const data = input.data;
    // Guest creation is a mobile auth request with type=guest, not a separate route.
    // Rate limit it atomically and store only the address hash.
    if (action[0] === 'mobile' && data.type === 'guest') await limitGuestCreation(request);
    const key = process.env.NEXT_PUBLIC_FIREBASE_API_KEY || process.env.FIREBASE_API_KEY;
    if (!key) throw new ApiError(503, 'auth_unavailable', 'Authentication is temporarily unavailable.');
    if (data.type === 'link') {
      const identity = await authenticate(request);
      const claims = await adminAuth.verifyIdToken(data.idToken, true);
      if (!identity.isGuest || claims.uid !== identity.uid) throw new ApiError(403, 'link_denied', 'Only your own guest account can be upgraded.');
    }
    let googleGuestUid: string | null = null;
    if (data.type === 'google') {
      validateGoogleIdToken(data.idToken, undefined, data.nonce);
      if (!adminDb) throw new ApiError(503, 'auth_unavailable', 'Authentication is temporarily unavailable.');
      const identity = request.headers.has('authorization') ? await authenticate(request) : null;
      if (identity && !identity.isGuest) throw new ApiError(409, 'account_switch_required', 'Sign out before switching Google accounts.');
      googleGuestUid = identity?.uid ?? null;
      await consumeGoogleAuthChallenge(adminDb, data.nonce, identity);
    }
    const refresh = data.type === 'refresh';
    const isGoogle = data.type === 'google';
    const emulator = process.env.NODE_ENV !== 'production' ? process.env.FIREBASE_AUTH_EMULATOR_HOST : undefined;
    const base = emulator ? `http://${emulator}/identitytoolkit.googleapis.com/v1` : 'https://identitytoolkit.googleapis.com/v1';
    const secureBase = emulator ? `http://${emulator}/securetoken.googleapis.com/v1` : 'https://securetoken.googleapis.com/v1';
    const endpoint = refresh
      ? `${secureBase}/token`
      : isGoogle
      ? `${base}/accounts:signInWithIdp`
      : `${base}/accounts:${data.type === 'signIn' ? 'signInWithPassword' : data.type === 'link' ? 'update' : 'signUp'}`;
    const payload = refresh
      ? { grant_type: 'refresh_token', refresh_token: data.refreshToken }
      : isGoogle
      ? {
          postBody: `id_token=${encodeURIComponent(data.idToken)}&providerId=google.com`,
          requestUri: 'http://localhost',
          returnSecureToken: true,
          returnIdpCredential: true,
          // Identity Toolkit links the Google credential to this authenticated guest UID.
          ...(googleGuestUid ? { idToken: request.headers.get('authorization')!.slice('Bearer '.length) } : {}),
        }
      : data.type === 'guest'
      ? { returnSecureToken: true }
      : { email: data.email, password: data.password, returnSecureToken: true, ...(data.type === 'link' ? { idToken: data.idToken } : {}) };
    stage = 'provider_exchange';
    let upstream = await fetch(`${endpoint}?key=${encodeURIComponent(key)}`, { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify(payload), signal: AbortSignal.timeout(8000) });
    let result = await upstream.json().catch(() => ({}));
    let existingGoogleAccount = false;
    const linkError = String(result.errorMessage || result.error?.message || '').split(' : ')[0];
    if (isGoogle && googleGuestUid && (result.needConfirmation === true || ['EMAIL_EXISTS', 'FEDERATED_USER_ID_ALREADY_LINKED'].includes(linkError))) {
      // The selected Google credential proves the existing account. Sign in to
      // that account without moving or deleting the separate guest's records.
      const { idToken: _guestProof, ...signInPayload } = payload as Record<string, unknown>;
      upstream = await fetch(`${endpoint}?key=${encodeURIComponent(key)}`, { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify(signInPayload), signal: AbortSignal.timeout(8000) });
      result = await upstream.json().catch(() => ({}));
      existingGoogleAccount = true;
    }
    if (!upstream.ok) {
      const providerCode = String(result.error?.message || 'UNKNOWN').split(' : ')[0];
      console.warn(JSON.stringify({ event: 'auth_provider_failure', requestId, status: upstream.status, code: providerCode }));
      if (['OPERATION_NOT_ALLOWED', 'ADMIN_ONLY_OPERATION', 'CONFIGURATION_NOT_FOUND', 'API_KEY_INVALID', 'INVALID_API_KEY', 'PROJECT_NOT_FOUND'].includes(providerCode)) {
        throw new ApiError(503, 'auth_provider_configuration', 'This sign-in method is unavailable. Please contact support.');
      }
      if (['USER_DISABLED', 'USER_NOT_FOUND', 'INVALID_REFRESH_TOKEN', 'TOKEN_EXPIRED'].includes(providerCode)) {
        throw new ApiError(401, 'invalid_credentials', 'Your session is invalid or expired. Please sign in again.');
      }
      const conflict = providerCode === 'EMAIL_EXISTS';
      if (upstream.status >= 500) {
        // Transient upstream errors must not masquerade as 401 dead credentials (UF-006).
        throw new ApiError(
          503,
          'auth_provider_unavailable',
          isGoogle
            ? 'Google sign-in is temporarily unavailable. Start a fresh sign-in attempt.'
            : 'Authentication service is temporarily unavailable. Please retry.',
        );
      }
      throw new ApiError(conflict ? 409 : upstream.status === 429 ? 429 : 401, conflict ? 'account_exists' : 'authentication_failed', conflict ? 'This account already exists. Sign in to it; guest records will remain separate.' : 'Authentication failed. Check your details or try again later.');
    }
    if (bridgeExpectedUid && (result.localId || result.user_id) !== bridgeExpectedUid) {
      throw new ApiError(401, 'invalid_exchange', 'Sign-in expired. Please try again.');
    }
    stage = 'provider_response';
    if (result.needConfirmation || result.errorMessage === 'EMAIL_EXISTS' || result.errorMessage === 'FEDERATED_USER_ID_ALREADY_LINKED') {
      throw new ApiError(409, 'account_exists', 'This Google account already belongs to an account. Your guest data is unchanged. Sign in to the existing account separately.');
    }
    if (result.mfaPendingCredential) {
      throw new ApiError(409, 'additional_verification_required', 'This account requires additional verification. Use the website to sign in.');
    }
    const token = result.idToken || result.id_token;
    if (typeof token !== 'string' || !token || typeof (result.refreshToken || result.refresh_token) !== 'string') {
      throw new ApiError(502, 'invalid_provider_response', 'Google did not return a complete application session. Please retry.');
    }
    stage = 'verify_session';
    const claims = await adminAuth.verifyIdToken(token, true);
    if (bridgeExpectedUid && claims.uid !== bridgeExpectedUid) {
      throw new ApiError(401, 'invalid_exchange', 'Sign-in expired. Please try again.');
    }
    stage = 'load_identity';
    const user = await adminAuth.getUser(claims.uid);

    if (adminDb) {
      const deletedSnap = await adminDb.collection('deletedAccounts').doc(claims.uid).get();
      if (deletedSnap.exists) {
        throw new ApiError(409, 'account_deleting', 'This account has been deleted.');
      }
    }

    if (googleGuestUid && !existingGoogleAccount && claims.uid !== googleGuestUid) {
      throw new ApiError(409, 'account_link_failed', 'Google could not be linked to this guest account. Your guest data is unchanged; try another Google account or switch accounts explicitly.');
    }

    stage = 'profile';
    const profile = isGoogle
      ? await ensureGoogleProfile(adminDb!, claims.uid, user.email || '', user.displayName || user.email?.split('@')[0] || 'Shopper')
      : adminDb ? (await adminDb.collection('profiles').doc(claims.uid).get()).data() : undefined;
    return NextResponse.json({ status: 'success', token, refreshToken: result.refreshToken || result.refresh_token,
      expiresAt: Date.now() + Number(result.expiresIn || result.expires_in || 3600) * 1000,
      user: { uid: claims.uid, email: user.email || '', name: profile?.name || user.displayName || user.email?.split('@')[0] || 'Guest Explorer', isAnonymous: claims.firebase?.sign_in_provider === 'anonymous', photoUrl: user.photoURL || null, handle: profile?.handle, allergens: profile?.allergens || [], milestones: profile?.milestones || {} } }, { headers: { 'Cache-Control': 'no-store' } });
  } catch (error) {
    const rawCode = error && typeof error === 'object' && 'code' in error ? String(error.code) : '';
    const diagnosticCode = /^[a-zA-Z0-9/_-]{1,80}$/.test(rawCode) ? rawCode : undefined;
    console.warn(JSON.stringify({ event: 'auth_request_failed', requestId, stage, diagnosticCode, code: error instanceof ApiError ? error.code : 'internal_error', status: error instanceof ApiError ? error.status : 500 }));
    return apiFailure(error, requestId);
  }
}

// Public capability check; does not disclose project identifiers or credentials (EI-104).
export async function GET(_request: NextRequest, context: Context) {
  const { action } = await context.params;
  if (action?.length !== 1 || action[0] !== 'status') return NextResponse.json({ code: 'not_found' }, { status: 404 });
  const authConfigured = Boolean(adminAuth && adminDb && (process.env.NEXT_PUBLIC_FIREBASE_API_KEY || process.env.FIREBASE_API_KEY));
  const googleAudience = process.env.GOOGLE_WEB_CLIENT_ID || DEFAULT_GOOGLE_WEB_CLIENT_ID;
  const bridgeConfigured = Boolean(process.env.BRIDGE_ENCRYPTION_KEY && Buffer.byteLength(process.env.BRIDGE_ENCRYPTION_KEY, 'utf8') >= 32);
  const aiHealth = getNimHealth();
  return NextResponse.json(
    {
      status: authConfigured ? 'configured' : 'unavailable',
      capabilities: {
        auth: authConfigured,
        googleAuth: authConfigured && Boolean(googleAudience),
        aiAnalysis: isNimConfigured(),
        aiOperational: aiHealth.operational,
        legacyBridge: bridgeConfigured,
      },
      aiHealth,
    },
    { status: authConfigured ? 200 : 503, headers: { 'Cache-Control': 'no-store' } },
  );
}
