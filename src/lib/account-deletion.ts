import { createHash, randomBytes, timingSafeEqual } from 'crypto';
import type { Auth } from 'firebase-admin/auth';
import type { Firestore, Query } from 'firebase-admin/firestore';
import { ApiError } from './api-error';
import type { AuthenticatedIdentity } from './request';

export const ACCOUNT_DELETE_RECENT_AUTH_SECONDS = 600;

export interface DeletionHooks {
  onBeforeMarkerCommit?: () => Promise<void> | void;
  onBeforeHandleClear?: () => Promise<void> | void;
  onBeforeCollectionsClear?: () => Promise<void> | void;
  onBeforeProfileRemove?: () => Promise<void> | void;
  onBeforeAuthDisable?: () => Promise<void> | void;
  onBeforeAuthDelete?: () => Promise<void> | void;
  onAfterAuthDelete?: () => Promise<void> | void;
}

export interface ProfileDeletionResult {
  status: 'complete' | 'pending';
  uid: string;
  deletionReceipt?: string;
  stages: {
    handleCleared: boolean;
    collectionsCleared: boolean;
    profileRemoved: boolean;
    authDeleted: boolean;
  };
  error?: string;
}

function hashReceipt(receipt: string): string {
  return createHash('sha256').update(receipt).digest('hex');
}

function receiptsMatch(providedReceipt: string, storedHash: string): boolean {
  const providedBuf = Buffer.from(hashReceipt(providedReceipt), 'utf8');
  const storedBuf = Buffer.from(storedHash, 'utf8');
  if (providedBuf.length !== storedBuf.length) return false;
  return timingSafeEqual(providedBuf, storedBuf);
}

async function deleteQueryInBatches(db: Firestore, query: Query) {
  while (true) {
    const snap = await query.limit(200).get();
    if (snap.empty) return;
    const batch = db.batch();
    snap.docs.forEach(doc => batch.delete(doc.ref));
    await batch.commit();
  }
}

function isUserNotFoundError(err: unknown): boolean {
  const code = err && typeof err === 'object' && 'code' in err ? String(err.code) : '';
  return code === 'auth/user-not-found';
}

/**
 * Resolves the target UID and validates authority either via active Firebase credentials
 * (with recent-auth check for member-initiated deletion) or an unguessable deletion receipt
 * issued when a multi-stage deletion interrupted before completion (UF-027, UF-028, AUD-004).
 */
export async function executeProfileDeletion(options: {
  db: Firestore;
  auth: Auth;
  identity?: AuthenticatedIdentity | null;
  receiptUid?: string | null;
  deletionReceipt?: string | null;
  initialReceipt?: string | null;
  nowMs?: number;
  hooks?: DeletionHooks;
}): Promise<ProfileDeletionResult> {
  const { db, auth, identity, receiptUid, deletionReceipt, initialReceipt, hooks } = options;
  const now = options.nowMs ?? Date.now();
  if (initialReceipt && !/^[A-Za-z0-9_-]{32,64}$/.test(initialReceipt)) {
    throw new ApiError(400, 'invalid_deletion_key', 'Invalid account deletion key.');
  }

  let targetUid: string;
  let resumeReceipt: string | undefined;

  if (identity) {
    targetUid = identity.uid;
  } else if (receiptUid && deletionReceipt && deletionReceipt.length >= 16) {
    const deletedSnap = await db.collection('deletedAccounts').doc(receiptUid).get();
    const storedHash = deletedSnap.data()?.receiptHash;
    if (!deletedSnap.exists || typeof storedHash !== 'string' || !receiptsMatch(deletionReceipt, storedHash)) {
      throw new ApiError(401, 'invalid_deletion_receipt', 'Deletion authorization could not be verified.');
    }
    targetUid = receiptUid;
    resumeReceipt = deletionReceipt;
  } else {
    throw new ApiError(401, 'auth_required', 'Please sign in to continue.');
  }

  const profileRef = db.collection('profiles').doc(targetUid);
  const accountRef = db.collection('scanAccounts').doc(targetUid);
  const deletedRef = db.collection('deletedAccounts').doc(targetUid);

  const txOutcome = await db.runTransaction(async tx => {
    const [profileSnap, accountSnap, deletedSnap] = await tx.getAll(profileRef, accountRef, deletedRef);
    const deletedData = deletedSnap.data();

    if (deletedSnap.exists && deletedData?.status === 'complete') {
      return {
        alreadyComplete: true,
        handle: null as string | null,
        receipt: undefined as string | undefined,
        stages: {
          handleCleared: true,
          collectionsCleared: true,
          profileRemoved: true,
          authDeleted: true,
        },
      };
    }

    if (
      identity &&
      !deletedSnap.exists &&
      !identity.isGuest &&
      (typeof identity.authTime !== 'number' ||
        Math.floor(now / 1000) - identity.authTime > ACCOUNT_DELETE_RECENT_AUTH_SECONDS)
    ) {
      throw new ApiError(
        401,
        'recent_login_required',
        'Please sign in again before permanently deleting your account.',
      );
    }

    const stages = {
      handleCleared: Boolean(deletedData?.stages?.handleCleared),
      collectionsCleared: Boolean(deletedData?.stages?.collectionsCleared),
      profileRemoved: Boolean(deletedData?.stages?.profileRemoved),
      authDeleted: Boolean(deletedData?.stages?.authDeleted),
    };
    const rawHandle = profileSnap.data()?.handle ?? deletedData?.handle;
    const handle = typeof rawHandle === 'string' && rawHandle.trim() ? rawHandle.trim() : null;

    let issuedReceipt = resumeReceipt;
    let nextReceiptHash = typeof deletedData?.receiptHash === 'string' ? deletedData.receiptHash : null;
    if (!nextReceiptHash) {
      issuedReceipt = initialReceipt ?? randomBytes(24).toString('base64url');
      nextReceiptHash = hashReceipt(issuedReceipt);
    }

    const deletingAt = typeof deletedData?.deletingAt === 'number' ? deletedData.deletingAt : now;
    tx.set(
      deletedRef,
      {
        uid: targetUid,
        status: 'pending',
        deletingAt,
        updatedAt: now,
        handle,
        receiptHash: nextReceiptHash,
        stages,
      },
      { merge: true },
    );
    if (profileSnap.exists || !deletedSnap.exists) {
      tx.set(profileRef, { deletingAt }, { merge: true });
    }
    if (accountSnap.exists || !deletedSnap.exists) {
      tx.set(accountRef, { deletingAt }, { merge: true });
    }
    await hooks?.onBeforeMarkerCommit?.();
    return { alreadyComplete: false, handle, receipt: issuedReceipt, stages };
  });

  if (txOutcome.alreadyComplete) {
    return { status: 'complete', uid: targetUid, stages: txOutcome.stages };
  }

  const stages = { ...txOutcome.stages };
  const activeReceipt = txOutcome.receipt;
  const persistStages = () => deletedRef.set({
    stages: Object.fromEntries(Object.entries(stages).filter(([, complete]) => complete)),
    updatedAt: Date.now(),
  }, { merge: true });

  try {
    // Stage 1: Release handle claim while Firestore collections are cleaned first.
    if (!stages.handleCleared) {
      await hooks?.onBeforeHandleClear?.();
      if (txOutcome.handle) {
        await db.runTransaction(async tx => {
          const handleRef = db.collection('handles').doc(txOutcome.handle!);
          const claim = await tx.get(handleRef);
          if (claim.exists && claim.data()?.uid === targetUid) tx.delete(handleRef);
        });
      }
      stages.handleCleared = true;
      await persistStages();
    }

    // Stage 2: Clean Firestore subcollections & auth challenge/exchange collections before auth disable.
    if (!stages.collectionsCleared) {
      await hooks?.onBeforeCollectionsClear?.();
      await deleteQueryInBatches(db, accountRef.collection('history'));
      await deleteQueryInBatches(db, accountRef.collection('operations'));
      await deleteQueryInBatches(db, accountRef.collection('deletedHistory'));
      await deleteQueryInBatches(db, db.collection('authExchanges').where('uid', '==', targetUid));
      await deleteQueryInBatches(db, db.collection('googleAuthChallenges').where('uid', '==', targetUid));
      stages.collectionsCleared = true;
      await persistStages();
    }

    // Stage 3: Remove primary profile and scanAccounts docs.
    if (!stages.profileRemoved) {
      await hooks?.onBeforeProfileRemove?.();
      const finalBatch = db.batch();
      finalBatch.delete(profileRef);
      finalBatch.delete(accountRef);
      await finalBatch.commit();
      stages.profileRemoved = true;
      await persistStages();
    }

    // Stage 4: Disable/revoke and delete Firebase Auth user LAST so retries via active session remain possible
    // until all Firestore cleanup finishes, while receipt-based retries handle partial Stage 4 failures.
    if (!stages.authDeleted) {
      await hooks?.onBeforeAuthDisable?.();
      await auth.updateUser(targetUid, { disabled: true }).catch(err => {
        if (!isUserNotFoundError(err)) throw err;
      });
      await auth.revokeRefreshTokens(targetUid).catch(err => {
        if (!isUserNotFoundError(err)) throw err;
      });
      await hooks?.onBeforeAuthDelete?.();
      await auth.deleteUser(targetUid).catch(err => {
        if (!isUserNotFoundError(err)) throw err;
      });
      await hooks?.onAfterAuthDelete?.();
      stages.authDeleted = true;
    }

    await deletedRef.set(
      {
        status: 'complete',
        completedAt: Date.now(),
        updatedAt: Date.now(),
        handle: null,
        stages,
      },
      { merge: true },
    );

    return { status: 'complete', uid: targetUid, stages };
  } catch (err) {
    console.error('Account deletion interrupted', err instanceof Error ? err.name : 'deletion_error');
    return {
      status: 'pending',
      uid: targetUid,
      ...(activeReceipt ? { deletionReceipt: activeReceipt } : {}),
      stages,
      error: 'Account deletion was interrupted. Retry to finish.',
    };
  }
}
