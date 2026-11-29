import test from 'node:test';
import assert from 'node:assert/strict';
import { validateGoogleIdToken, DEFAULT_GOOGLE_WEB_CLIENT_ID } from '../src/lib/google-auth';

function makeMockJwt(payload: Record<string, unknown>): string {
  const header = Buffer.from(JSON.stringify({ alg: 'RS256', typ: 'JWT' })).toString('base64url');
  const body = Buffer.from(JSON.stringify(payload)).toString('base64url');
  const sig = Buffer.from('mock-sig').toString('base64url');
  return `${header}.${body}.${sig}`;
}

test('validateGoogleIdToken enforces valid audience, issuer, expiry, and subject', () => {
  // 1. Valid token passes and returns parsed claims
  const validToken = makeMockJwt({
    iss: 'https://accounts.google.com',
    aud: DEFAULT_GOOGLE_WEB_CLIENT_ID,
    exp: Math.floor(Date.now() / 1000) + 3600,
    sub: 'google-user-12345',
    email: 'shopper@example.com',
    email_verified: true,
    name: 'Alex Shopper',
  });
  const claims = validateGoogleIdToken(validToken);
  assert.equal(claims.sub, 'google-user-12345');
  assert.equal(claims.email, 'shopper@example.com');
  assert.equal(claims.name, 'Alex Shopper');

  // 2. Wrong audience throws 401 audience_mismatch
  const wrongAudToken = makeMockJwt({
    iss: 'https://accounts.google.com',
    aud: 'wrong-audience.apps.googleusercontent.com',
    exp: Math.floor(Date.now() / 1000) + 3600,
    sub: '12345',
  });
  assert.throws(() => validateGoogleIdToken(wrongAudToken), { status: 401, code: 'audience_mismatch' });

  // 3. Invalid issuer throws 401 invalid_issuer
  const wrongIssToken = makeMockJwt({
    iss: 'https://evil.com',
    aud: DEFAULT_GOOGLE_WEB_CLIENT_ID,
    exp: Math.floor(Date.now() / 1000) + 3600,
    sub: '12345',
  });
  assert.throws(() => validateGoogleIdToken(wrongIssToken), { status: 401, code: 'invalid_issuer' });

  // 4. Expired token throws 401 token_expired
  const expiredToken = makeMockJwt({
    iss: 'https://accounts.google.com',
    aud: DEFAULT_GOOGLE_WEB_CLIENT_ID,
    exp: Math.floor(Date.now() / 1000) - 1000,
    sub: '12345',
  });
  assert.throws(() => validateGoogleIdToken(expiredToken), { status: 401, code: 'token_expired' });

  // 5. Malformed format throws 400 invalid_token
  assert.throws(() => validateGoogleIdToken('not-a-jwt'), { status: 400, code: 'invalid_token' });
});
