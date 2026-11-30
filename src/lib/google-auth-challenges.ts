import { createHash, randomBytes } from 'crypto';
import type { Firestore } from 'firebase-admin/firestore';
import { ApiError } from './api-error';

const CHALLENGE_TTL_MS = 5 * 60 * 1000;
const challengeId = (nonce: string) => createHash('sha256').update(nonce).digest('hex');

export async function issueGoogleAuthChallenge(
  db: Firestore,
  identity: { uid: string; isGuest: boolean } | null,
  now = Date.now(),
) {
  const expired = await db.collection('googleAuthChallenges').where('expiresAt', '<=', now).limit(100).get();
  if (!expired.empty) {
    const cleanup = db.batch();
    for (const document of expired.docs) cleanup.delete(document.ref);
    await cleanup.commit();
  }
  const nonce = randomBytes(32).toString('hex');
  const ref = db.collection('googleAuthChallenges').doc(challengeId(nonce));
  await ref.create({
    nonceHash: challengeId(nonce),
    uid: identity?.uid ?? null,
    isGuest: identity?.isGuest ?? null,
    expiresAt: now + CHALLENGE_TTL_MS,
    createdAt: now,
  });
  return nonce;
}

export async function consumeGoogleAuthChallenge(
  db: Firestore,
  nonce: string,
  identity: { uid: string; isGuest: boolean } | null,
  now = Date.now(),
) {
  if (!/^[a-f0-9]{64}$/.test(nonce)) throw new ApiError(401, 'invalid_nonce', 'Google sign-in expired. Please try again.');
  const ref = db.collection('googleAuthChallenges').doc(challengeId(nonce));
  await db.runTransaction(async (tx) => {
    const snapshot = await tx.get(ref);
    const data = snapshot.data();
    if (!data || data.nonceHash !== challengeId(nonce) || data.expiresAt <= now) {
      throw new ApiError(401, 'invalid_nonce', 'Google sign-in expired. Please try again.');
    }
    if (data.uid && (!identity || identity.uid !== data.uid || identity.isGuest !== data.isGuest)) {
      throw new ApiError(401, 'challenge_identity_mismatch', 'The account changed during Google sign-in. Please retry.');
    }
    tx.delete(ref);
  });
}
