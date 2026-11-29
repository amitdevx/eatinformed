import test from 'node:test';
import assert from 'node:assert/strict';
import { validateGoogleIdToken, DEFAULT_GOOGLE_WEB_CLIENT_ID } from '../src/lib/google-auth';

function makeMockJwt(payload: Record<string, unknown>, header: Record<string, unknown> = { alg: 'RS256', typ: 'JWT' }): string {
  const h = Buffer.from(JSON.stringify(header)).toString('base64url');
  const body = Buffer.from(JSON.stringify(payload)).toString('base64url');
  const sig = Buffer.from('mock-sig').toString('base64url');
  return `${h}.${body}.${sig}`;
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
    nonce: 'expected-challenge-nonce',
  });
  const claims = validateGoogleIdToken(validToken, DEFAULT_GOOGLE_WEB_CLIENT_ID, 'expected-challenge-nonce');
  assert.equal(claims.sub, 'google-user-12345');
  assert.equal(claims.email, 'shopper@example.com');
  assert.equal(claims.name, 'Alex Shopper');
  assert.equal(claims.nonce, 'expected-challenge-nonce');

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

  // 5. Missing expiration throws 401 missing_expiration
  const noExpToken = makeMockJwt({
    iss: 'https://accounts.google.com',
    aud: DEFAULT_GOOGLE_WEB_CLIENT_ID,
    sub: '12345',
  });
  assert.throws(() => validateGoogleIdToken(noExpToken), { status: 401, code: 'missing_expiration' });

  // 6. Non-numeric expiration throws 401 missing_expiration
  const stringExpToken = makeMockJwt({
    iss: 'https://accounts.google.com',
    aud: DEFAULT_GOOGLE_WEB_CLIENT_ID,
    exp: 'never-expires',
    sub: '12345',
  });
  assert.throws(() => validateGoogleIdToken(stringExpToken), { status: 401, code: 'missing_expiration' });

  // 7. Missing or empty subject throws 401 invalid_subject
  const emptySubToken = makeMockJwt({
    iss: 'https://accounts.google.com',
    aud: DEFAULT_GOOGLE_WEB_CLIENT_ID,
    exp: Math.floor(Date.now() / 1000) + 3600,
    sub: '   ',
  });
  assert.throws(() => validateGoogleIdToken(emptySubToken), { status: 401, code: 'invalid_subject' });

  // 8. Nonce mismatch throws 401 invalid_nonce
  assert.throws(
    () => validateGoogleIdToken(validToken, DEFAULT_GOOGLE_WEB_CLIENT_ID, 'different-nonce'),
    { status: 401, code: 'invalid_nonce' }
  );

  // 9. Invalid signature algorithm (e.g. HS256) throws 401 invalid_signature_algorithm
  const hs256Token = makeMockJwt(
    {
      iss: 'https://accounts.google.com',
      aud: DEFAULT_GOOGLE_WEB_CLIENT_ID,
      exp: Math.floor(Date.now() / 1000) + 3600,
      sub: '12345',
    },
    { alg: 'HS256', typ: 'JWT' }
  );
  assert.throws(() => validateGoogleIdToken(hs256Token), { status: 401, code: 'invalid_signature_algorithm' });

  // 10. Malformed format throws 400 invalid_token
  assert.throws(() => validateGoogleIdToken('not-a-jwt'), { status: 400, code: 'invalid_token' });
});
