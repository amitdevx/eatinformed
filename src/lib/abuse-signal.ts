import { createHmac } from 'crypto';
import { isIP } from 'net';
import type { NextRequest } from 'next/server';
import { ApiError } from './api-error';

/** Vercel replaces X-Forwarded-For. Never trust a client-supplied IP header elsewhere. */
export function trustedClientAbuseSignal(request: NextRequest): string | null {
  if (process.env.VERCEL !== '1') return null;
  const key = process.env.ABUSE_SIGNAL_KEY;
  if (!key || Buffer.byteLength(key, 'utf8') < 32) return null;
  const forwarded = request.headers.get('x-forwarded-for');
  if (!forwarded || forwarded.length > 1024) return null;
  const address = forwarded.split(',')[0]?.trim();
  if (!address || !isIP(address)) return null;
  return createHmac('sha256', key).update('eatinformed-ip-abuse-v1\0').update(address).digest('hex');
}

export function requireGuestAbuseSignal(request: NextRequest): string {
  const signal = trustedClientAbuseSignal(request);
  if (signal) return signal;
  if (process.env.NODE_ENV === 'production') {
    throw new ApiError(503, 'auth_unavailable', 'Guest sign-in is temporarily unavailable.');
  }
  // Emulator tests use distinct opaque client labels. They never enter the
  // production trust path or database; keep their rate-limit buckets isolated.
  const localLabel = request.headers.get('x-real-ip')?.slice(0, 128) ||
    request.headers.get('x-forwarded-for')?.slice(0, 128) || 'development-only';
  return createHmac('sha256', 'eatinformed-local-emulator-only')
    .update(localLabel).digest('hex');
}
