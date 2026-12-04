import { createHash, randomBytes } from 'crypto';
import { Timestamp, type Firestore } from 'firebase-admin/firestore';
import { ApiError } from './api-error';

const CHALLENGE_TTL_MS = 5 * 60 * 1000;
const CHALLENGE_WINDOW_MS = 15 * 60 * 1000; // 15 minutes
const MAX_CHALLENGES_PER_WINDOW = 10;
const challengeId = (nonce: string) => createHash('sha256').update(nonce).digest('hex');

async function checkChallengeRateLimit(
  db: Firestore,
  identity: { uid: string; isGuest: boolean } | null,
  clientKey: string | null,
  now = Date.now(),
) {
  const keys = new Set<string>();
  if (clientKey) keys.add(`client:${clientKey}`);
  if (identity) keys.add(`uid:${identity.uid}`);
  if (!keys.size) keys.add('anonymous');
  const refs = [...keys].map(key =>
    db.collection('challengeRateLimits').doc(createHash('sha256').update(key).digest('hex')),
  );
  const windowStart = now - CHALLENGE_WINDOW_MS;
  await db.runTransaction(async tx => {
    const snapshots = await tx.getAll(...refs);
    const recentByRef = snapshots.map(snapshot => {
      const timestamps = snapshot.data()?.timestamps;
      return (Array.isArray(timestamps) ? timestamps : []).filter(
        (time): time is number => typeof time === 'number' && Number.isFinite(time) && time > windowStart,
      );
    });
    if (recentByRef.some(recent => recent.length >= MAX_CHALLENGES_PER_WINDOW)) {
      throw new ApiError(429, 'too_many_challenges', 'Too many sign-in attempts. Please wait before trying again.');
    }
    refs.forEach((ref, index) => {
      tx.set(ref, {
        timestamps: [...recentByRef[index], now],
        expiresAt: Timestamp.fromMillis(now + CHALLENGE_WINDOW_MS),
      });
    });
  });
}

export async function issueGoogleAuthChallenge(
  db: Firestore,
  identity: { uid: string; isGuest: boolean } | null,
  clientKey: string | null = null,
  now = Date.now(),
) {
  if (identity) {
    const [profileSnap, deletedSnap] = await Promise.all([
      db.collection('profiles').doc(identity.uid).get(),
      db.collection('deletedAccounts').doc(identity.uid).get(),
    ]);
    if (deletedSnap.exists || profileSnap.data()?.deletingAt) {
      throw new ApiError(409, 'account_deleting', 'This account is being deleted.');
    }
  }
  // Rate limit challenge issuance to prevent Firestore abuse (EI-099).
  await checkChallengeRateLimit(db, identity, clientKey, now);
  const nonce = randomBytes(32).toString('hex');
  const ref = db.collection('googleAuthChallenges').doc(challengeId(nonce));
  await ref.create({
    nonceHash: challengeId(nonce),
    uid: identity?.uid ?? null,
    isGuest: identity?.isGuest ?? null,
    expiresAt: Timestamp.fromMillis(now + CHALLENGE_TTL_MS),
    createdAt: Timestamp.fromMillis(now),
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
    const expiresAt = data?.expiresAt instanceof Timestamp ? data.expiresAt.toMillis() : Number(data?.expiresAt);
    if (!data || data.nonceHash !== challengeId(nonce) || !Number.isFinite(expiresAt) || expiresAt <= now) {
      throw new ApiError(401, 'invalid_nonce', 'Google sign-in expired. Please try again.');
    }
    if ((data.uid === null) !== (identity === null) ||
        (data.uid !== null && (!identity || identity.uid !== data.uid || identity.isGuest !== data.isGuest))) {
      throw new ApiError(401, 'challenge_identity_mismatch', 'The account changed during Google sign-in. Please retry.');
    }
    tx.delete(ref);
  });
}
