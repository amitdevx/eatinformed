import { NextRequest } from 'next/server';
import { ApiError } from './api-error';
import { SITE_URL } from './constants';
import { adminAuth } from './firebase-admin';
export interface Identity { uid: string; isGuest: boolean; email?: string }
export interface AuthenticatedIdentity extends Identity { authTime?: number }

function trustedProductionOrigins(): Set<string> {
  const origins = new Set<string>();
  const add = (value?: string | null) => {
    const trimmed = value?.trim();
    if (!trimmed) return;
    try { origins.add(new URL(trimmed.includes('://') ? trimmed : `https://${trimmed}`).origin); } catch { /* ignore malformed env host */ }
  };
  for (const item of (process.env.APP_ORIGIN || '').split(',')) add(item);
  add(SITE_URL);
  add(process.env.VERCEL_PROJECT_PRODUCTION_URL);
  add(process.env.VERCEL_URL);
  add(process.env.VERCEL_BRANCH_URL);
  return origins;
}

export function checkOrigin(request: NextRequest) {
  const origin = request.headers.get('origin');
  if (request.headers.get('sec-fetch-site') === 'cross-site') {
    throw new ApiError(403, 'origin_denied', 'This request origin is not permitted.');
  }
  if (!origin) return;
  if (process.env.NODE_ENV === 'production') {
    if (!trustedProductionOrigins().has(origin)) {
      throw new ApiError(403, 'origin_denied', 'This request origin is not permitted.');
    }
    return;
  }
  const expected = process.env.APP_ORIGIN?.trim() || request.nextUrl.origin;
  if (origin !== expected) {
    throw new ApiError(403, 'origin_denied', 'This request origin is not permitted.');
  }
}
export async function authenticate(request: NextRequest): Promise<Identity> {
  const { authTime: _authTime, ...identity } = await authenticateWithAuthTime(request);
  return identity;
}

export async function authenticateWithAuthTime(request: NextRequest): Promise<AuthenticatedIdentity> {
  const authorization = request.headers.get('authorization');
  const cookie = request.cookies.get('session')?.value;
  if (!authorization && !cookie) throw new ApiError(401, 'auth_required', 'Please sign in to continue.');
  if (!adminAuth) throw new ApiError(503, 'auth_unavailable', 'Authentication is temporarily unavailable.');
  if (!authorization) checkOrigin(request);
  try {
    const claims = authorization
      ? await adminAuth.verifyIdToken(/^Bearer ([^\s]+)$/i.exec(authorization)?.[1] || '', true)
      : await adminAuth.verifySessionCookie(cookie!, true);
    const email =
      typeof claims.email === 'string' && claims.email.trim() ? claims.email.trim() : undefined;
    const authTime = typeof claims.auth_time === 'number' && Number.isFinite(claims.auth_time) ? claims.auth_time : undefined;
    return {
      uid: claims.uid,
      isGuest: claims.firebase?.sign_in_provider === 'anonymous',
      ...(email ? { email } : {}),
      ...(authTime !== undefined ? { authTime } : {}),
    };
  } catch (error) {
    const code = error && typeof error === 'object' && 'code' in error ? String(error.code) : '';
    if ([
      'auth/argument-error',
      'auth/id-token-expired',
      'auth/id-token-revoked',
      'auth/invalid-id-token',
      'auth/session-cookie-expired',
      'auth/session-cookie-revoked',
      'auth/user-disabled',
      'auth/user-not-found',
    ].includes(code)) {
      throw new ApiError(401, 'invalid_credentials', 'Your session is invalid or expired. Please sign in again.');
    }
    throw new ApiError(503, 'auth_unavailable', 'Authentication is temporarily unavailable. Please retry.');
  }
}
export async function readJson(request: NextRequest, limit = 4 * 1024 * 1024, deadlineMs = 15_000): Promise<unknown> {
  if (request.headers.get('content-type')?.split(';')[0].trim() !== 'application/json') {
    throw new ApiError(415, 'unsupported_media', 'Send an application/json request.');
  }
  const reader = request.body?.getReader();
  if (!reader) throw new ApiError(400, 'invalid_json', 'A JSON body is required.');
  const chunks: Uint8Array[] = [];
  let size = 0;
  const deadline = Date.now() + deadlineMs;
  try {
    while (true) {
      const remaining = deadline - Date.now();
      if (remaining <= 0) throw new ApiError(408, 'request_timeout', 'The upload took too long. Please retry.');
      let timer: ReturnType<typeof setTimeout> | undefined;
      const result = await Promise.race([
        reader.read(),
        new Promise<never>((_, reject) => {
          timer = setTimeout(() => reject(new ApiError(408, 'request_timeout', 'The upload took too long. Please retry.')), remaining);
        }),
      ]).finally(() => { if (timer) clearTimeout(timer); });
      const { done, value } = result;
      if (done) break;
      size += value.byteLength;
      if (size > limit) {
        await reader.cancel();
        throw new ApiError(413, 'payload_too_large', 'The upload is too large. Choose a smaller image.');
      }
      chunks.push(value);
    }
    try { return JSON.parse(Buffer.concat(chunks).toString('utf8')); }
    catch { throw new ApiError(400, 'invalid_json', 'The request body is not valid JSON.'); }
  } catch (error) {
    await reader.cancel().catch(() => {});
    throw error;
  } finally { reader.releaseLock(); }
}
