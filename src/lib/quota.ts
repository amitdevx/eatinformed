import { createHash } from 'crypto';
import { Firestore, Timestamp } from 'firebase-admin/firestore';
import { adminDb } from './firebase-admin';
import { ApiError } from './api-error';
import type { Identity } from './request';
export const GUEST_QUOTA_LIMIT = 4;
export const GUEST_WINDOW_MS = 7_200_000;
export const MEMBER_QUOTA_LIMIT = Number(process.env.MEMBER_QUOTA_LIMIT || 50);
export const MEMBER_WINDOW_MS = 3_600_000;
export const OPERATION_REPLAY_TTL_MS = 24 * 60 * 60 * 1000;
type Event = { id: string; at: number };
export function quotaStatus(events: Event[], guest: boolean, now: number) {
  const limit = guest ? GUEST_QUOTA_LIMIT : MEMBER_QUOTA_LIMIT;
  if (!Number.isSafeInteger(limit) || limit < 1 || limit > 1000) throw new ApiError(503, 'quota_unavailable', 'Scan limits are unavailable.');
  const windowMs = guest ? GUEST_WINDOW_MS : MEMBER_WINDOW_MS;
  const active = events.filter(e => e.at > now - windowMs).sort((a, b) => a.at - b.at);
  const remaining = Math.max(0, limit - active.length);
  const nextAvailableAt = remaining ? null : active[active.length - limit].at + windowMs;
  return { allowed: remaining > 0, limit, remaining, windowSeconds: windowMs / 1000,
    nextAvailableAt, retryAfterSeconds: nextAvailableAt ? Math.max(1, Math.ceil((nextAvailableAt - now) / 1000)) : 0,
    isGuest: guest, windowDurationSeconds: windowMs / 1000, nextAvailableScanTimestamp: nextAvailableAt };
}
// One UID document serializes admission across instances. No disk or memory fallback.
export class ScanStore {
  constructor(private db: Firestore, private clock = Date.now) {}
  private user(uid: string) { return this.db.collection('scanAccounts').doc(uid); }
  private operation(uid: string, key: string) {
    return this.user(uid).collection('operations').doc(createHash('sha256').update(key).digest('hex'));
  }
  async inspect(identity: Identity) {
    const snapshot = await this.user(identity.uid).get();
    return quotaStatus(snapshot.data()?.events || [], identity.isGuest, this.clock());
  }
  async reserve(identity: Identity, key: string, hash: string) {
    const user = this.user(identity.uid), op = this.operation(identity.uid, key);
    return this.db.runTransaction(async tx => {
      const [account, previous] = await tx.getAll(user, op);
      if (account.data()?.deletingAt) throw new ApiError(409, 'account_deleting', 'This account is being deleted.');
      const now = this.clock();
      const retentionMs = identity.isGuest ? GUEST_WINDOW_MS : MEMBER_WINDOW_MS;
      const events: Event[] = (account.data()?.events || []).filter((e: Event) => e.at > now - retentionMs);
      const quota = quotaStatus(events, identity.isGuest, now);
      if (previous.exists) {
        const data = previous.data()!;
        if (data.hash !== hash) throw new ApiError(409, 'idempotency_conflict', 'This request key belongs to a different image.');
        if (data.state === 'pending' && now - data.createdAt >= 120000) {
          const response = { status: 'error', code: 'scan_interrupted', operationState: 'complete', error: 'This scan was interrupted. Start a new scan.', quota };
          tx.update(op, {
            state: 'complete',
            response,
            status: 504,
            expiresAt: Timestamp.fromMillis(now + OPERATION_REPLAY_TTL_MS),
          });
          return { id: op.id, quota, replay: response, status: 504 };
        }
        if (data.state === 'pending') throw new ApiError(409, 'scan_in_progress', 'This scan is still processing. Retry with the same request key.');
        if (data.status === 200 && typeof data.historyId === 'string' && !data.response) {
          const historySnap = await tx.get(user.collection('history').doc(data.historyId));
          const historyData = historySnap.exists ? (historySnap.data()?.data as Record<string, unknown> | undefined) : undefined;
          if (historyData) {
            return { id: op.id, quota, replay: { ...historyData, operationState: 'complete' }, status: 200 };
          }
          return {
            id: op.id,
            quota,
            replay: { status: 'error', code: 'scan_deleted', operationState: 'complete', error: 'This scan was deleted.' },
            status: 410,
          };
        }
        return { id: op.id, quota, replay: { ...data.response, operationState: 'complete' }, status: data.status as number };
      }
      if (!quota.allowed) return { id: op.id, quota, status: 429, replay: null };
      events.push({ id: op.id, at: now });
      tx.set(user, { events }, { merge: true });
      tx.create(op, {
        hash,
        state: 'pending',
        createdAt: now,
        expiresAt: Timestamp.fromMillis(now + OPERATION_REPLAY_TTL_MS),
      });
      return { id: op.id, quota: quotaStatus(events, identity.isGuest, now), replay: null, status: 202 };
    });
  }
  async finish(identity: Identity, key: string, response: Record<string, unknown>, status: number) {
    const user = this.user(identity.uid), op = this.operation(identity.uid, key);
    const profileRef = this.db.collection('profiles').doc(identity.uid);
    return this.db.runTransaction(async tx => {
      const [account, operation, profile] = await tx.getAll(user, op, profileRef);
      if (account.data()?.deletingAt || profile.data()?.deletingAt) {
        throw new ApiError(409, 'account_deleting', 'This account is being deleted.');
      }
      if (operation.data()?.state !== 'pending') throw new ApiError(409, 'operation_completed', 'This scan has already completed.');
      // Accepted expensive work counts even on failure, preventing retry-based spending abuse.
      const quota = quotaStatus(account.data()?.events || [], identity.isGuest, this.clock());
      const nextTotalScans = (account.data()?.totalScans || 0) + (status === 200 ? 1 : 0);
      const nextLifetimeScans = (account.data()?.lifetimeScans ?? account.data()?.totalScans ?? 0) + (status === 200 ? 1 : 0);
      const scannedAtIso = new Date(operation.data()!.createdAt).toISOString();
      const completed = JSON.parse(JSON.stringify({
        ...response,
        operationState: 'complete',
        quota,
        totalScans: nextTotalScans,
        lifetimeScans: nextLifetimeScans,
        scannedAt: scannedAtIso,
      }));
      const operationData = operation.data()!;
      const expiresAt = typeof operationData.createdAt === 'number'
        ? operationData.createdAt + OPERATION_REPLAY_TTL_MS
        : this.clock() + OPERATION_REPLAY_TTL_MS;
      // Keep canonical payload once in history for 200 OK and point operations to it (EI-118).
      if (status === 200) {
        tx.update(op, {
          state: 'complete',
          historyId: op.id,
          status,
          expiresAt: Timestamp.fromMillis(expiresAt),
        });
        tx.create(user.collection('history').doc(op.id), { id: op.id, timestamp: operation.data()!.createdAt,
          schemaVersion: 1, productName: response.productName ?? '', brand: response.brand ?? '',
          rating: response.rating ?? null, novaGroup: response.novaGroup ?? null, data: completed });
        tx.set(user, { totalScans: nextTotalScans, lifetimeScans: nextLifetimeScans }, { merge: true });
        const existingMilestones = (profile.data()?.milestones as Record<string, string> | undefined) || {};
        const nextMilestones: Record<string, string> = { ...existingMilestones };
        let milestoneUpdated = false;
        if (!nextMilestones.first_scan) {
          nextMilestones.first_scan = scannedAtIso;
          milestoneUpdated = true;
        }
        if (nextLifetimeScans >= 5 && !nextMilestones.label_master) {
          nextMilestones.label_master = scannedAtIso;
          milestoneUpdated = true;
        }
        if (milestoneUpdated) {
          tx.set(profileRef, { milestones: nextMilestones }, { merge: true });
        }
      } else {
        tx.update(op, {
          state: 'complete',
          response: completed,
          status,
          expiresAt: Timestamp.fromMillis(expiresAt),
        });
      }
      return completed;
    });
  }
  // Settle abandoned pending scan leases without requiring a same-key client replay (EI-117).
  async reconcileStalePending(uid: string): Promise<number> {
    const user = this.user(uid);
    const pending = await user.collection('operations').where('state', '==', 'pending').limit(20).get();
    if (pending.empty) return 0;
    const now = this.clock();
    const stale = pending.docs.filter(doc => {
      const createdAt = doc.data().createdAt;
      return typeof createdAt === 'number' && now - createdAt >= 120_000;
    });
    if (!stale.length) return 0;
    let reconciled = 0;
    await this.db.runTransaction(async tx => {
      const snapshots = await tx.getAll(...stale.map(doc => doc.ref));
      for (const snap of snapshots) {
        const data = snap.data();
        if (!snap.exists || data?.state !== 'pending' || typeof data.createdAt !== 'number' || now - data.createdAt < 120_000) {
          continue;
        }
        tx.update(snap.ref, {
          state: 'complete',
          status: 504,
          response: { status: 'error', code: 'scan_interrupted', operationState: 'complete', error: 'This scan was interrupted. Start a new scan.' },
          expiresAt: Timestamp.fromMillis(now + OPERATION_REPLAY_TTL_MS),
        });
        reconciled++;
      }
    });
    return reconciled;
  }
}
export function getScanStore() {
  if (!adminDb) throw new ApiError(503, 'store_unavailable', 'Scan storage is temporarily unavailable.');
  return new ScanStore(adminDb);
}
