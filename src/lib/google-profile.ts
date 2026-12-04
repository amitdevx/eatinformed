import type { DocumentData, Firestore } from 'firebase-admin/firestore';
import { ApiError } from './api-error';

export async function ensureGoogleProfile(
  db: Firestore,
  uid: string,
  email: string,
  displayName: string,
): Promise<DocumentData> {
  const profileRef = db.collection('profiles').doc(uid);
  const deletedRef = db.collection('deletedAccounts').doc(uid);
  return db.runTransaction(async tx => {
    const [old, deletedSnap] = await tx.getAll(profileRef, deletedRef);
    const oldData = old.data() || {};
    if (deletedSnap.exists || oldData.deletingAt) throw new ApiError(409, 'account_deleting', 'This account is being deleted.');
    if (typeof oldData.handle === 'string' && oldData.handle.length > 0) {
      const currentClaim = await tx.get(db.collection('handles').doc(oldData.handle));
      if (!currentClaim.exists) {
        tx.set(currentClaim.ref, { uid });
        return oldData;
      }
      if (currentClaim.data()?.uid === uid) return oldData;
    }

    const localPart = email.split('@')[0].toLowerCase().replace(/[^a-z0-9_]/g, '').slice(0, 12);
    const base = localPart.length >= 3 ? localPart : 'shopper';
    const candidates = [base, `${base}_${uid.slice(0, 6)}`, `shopper_${uid.slice(0, 8)}`];
    const claims = await Promise.all(candidates.map(handle => tx.get(db.collection('handles').doc(handle))));
    const selected = candidates.find((_, index) => !claims[index].exists || claims[index].data()?.uid === uid);
    if (!selected) throw new ApiError(503, 'profile_unavailable', 'Could not create your profile. Please retry.');
    tx.set(db.collection('handles').doc(selected), { uid });
    const next = {
      ...oldData,
      name: typeof oldData.name === 'string' && oldData.name.trim() ? oldData.name : displayName,
      handle: selected,
      createdAt: oldData.createdAt || Date.now(),
    };
    tx.set(profileRef, next, { merge: true });
    return next;
  });
}
