import { ApiError } from './api-error';

export const DEFAULT_GOOGLE_WEB_CLIENT_ID = '20642821475-tfi0hq1mdfq90obkon5v1pf55pmr2m8j.apps.googleusercontent.com';

export interface GoogleTokenClaims {
  sub: string;
  email?: string;
  email_verified?: boolean;
  name?: string;
  picture?: string;
  given_name?: string;
  family_name?: string;
  aud: string;
  iss: string;
  exp: number;
  nonce?: string;
}

/**
 * Pre-validates structure and claims of Google ID token before upstream
 * cryptographic signature verification via Firebase Identity Toolkit.
 */
export function validateGoogleIdToken(
  idToken: string,
  expectedAud: string = process.env.GOOGLE_WEB_CLIENT_ID || DEFAULT_GOOGLE_WEB_CLIENT_ID,
  expectedNonce?: string,
): GoogleTokenClaims {
  if (!idToken || typeof idToken !== 'string') {
    throw new ApiError(400, 'invalid_token', 'A Google ID token string is required.');
  }

  const parts = idToken.split('.');
  if (parts.length !== 3) {
    throw new ApiError(400, 'invalid_token', 'Invalid Google ID token format.');
  }

  let headerJson: Record<string, unknown>;
  let payloadJson: Record<string, unknown>;
  try {
    headerJson = JSON.parse(Buffer.from(parts[0], 'base64url').toString('utf8'));
    payloadJson = JSON.parse(Buffer.from(parts[1], 'base64url').toString('utf8'));
  } catch {
    throw new ApiError(400, 'invalid_token', 'Failed to parse Google ID token payload.');
  }

  // Google ID tokens must use RS256 algorithm
  if (headerJson.alg !== 'RS256') {
    throw new ApiError(401, 'invalid_signature_algorithm', 'Google token must use RS256 signature algorithm.');
  }

  if (payloadJson.aud !== expectedAud) {
    throw new ApiError(401, 'audience_mismatch', 'Google token audience does not match server client ID.');
  }

  if (payloadJson.iss !== 'accounts.google.com' && payloadJson.iss !== 'https://accounts.google.com') {
    throw new ApiError(401, 'invalid_issuer', 'Google token issuer is invalid.');
  }

  const nowSec = Math.floor(Date.now() / 1000);
  if (typeof payloadJson.exp !== 'number' || Number.isNaN(payloadJson.exp)) {
    throw new ApiError(401, 'missing_expiration', 'Google token is missing a valid numeric expiration claim.');
  }

  if (payloadJson.exp < nowSec - 60) {
    throw new ApiError(401, 'token_expired', 'Google token has expired.');
  }

  if (!payloadJson.sub || typeof payloadJson.sub !== 'string' || payloadJson.sub.trim() === '') {
    throw new ApiError(401, 'invalid_subject', 'Google token is missing valid subject claim.');
  }

  if (expectedNonce && payloadJson.nonce !== expectedNonce) {
    throw new ApiError(401, 'invalid_nonce', 'Google token nonce mismatch.');
  }

  return {
    sub: payloadJson.sub,
    email: typeof payloadJson.email === 'string' ? payloadJson.email : undefined,
    email_verified: Boolean(payloadJson.email_verified),
    name: typeof payloadJson.name === 'string' ? payloadJson.name : undefined,
    picture: typeof payloadJson.picture === 'string' ? payloadJson.picture : undefined,
    given_name: typeof payloadJson.given_name === 'string' ? payloadJson.given_name : undefined,
    family_name: typeof payloadJson.family_name === 'string' ? payloadJson.family_name : undefined,
    aud: String(payloadJson.aud),
    iss: String(payloadJson.iss),
    exp: payloadJson.exp,
    nonce: typeof payloadJson.nonce === 'string' ? payloadJson.nonce : undefined,
  };
}
