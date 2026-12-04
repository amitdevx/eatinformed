import { createHash } from 'crypto';
import { Firestore, Timestamp } from 'firebase-admin/firestore';
import { adminDb } from './firebase-admin';
import { ApiError } from './api-error';
import type { Identity } from './request';
export const GUEST_QUOTA_LIMIT = 4;
export const GUEST_WINDOW_MS = 7_200_000;
export const MEMBER_QUOTA_LIMIT = Number(process.env.MEMBER_QUOTA_LIMIT || 50);
export const MEMBER_WINDOW_MS = 3_600_000;
export const GUEST_ATTEMPT_LIMIT = 12;
export const MEMBER_ATTEMPT_LIMIT = Math.max(MEMBER_QUOTA_LIMIT * 2, 100);
export const OPERATION_REPLAY_TTL_MS = 24 * 60 * 60 * 1000;
type Event = { id: string; at: number };

export function attemptQuotaLimit(guest: boolean) {
  return guest ? GUEST_ATTEMPT_LIMIT : MEMBER_ATTEMPT_LIMIT;
}

export function isServiceFailureRefundable(status: number) {
  // Service/provider/timeout failures (5xx, 408) refund customer credit while keeping attempt abuse throttle active.
  // Valid label evaluations (200) and non-food/unreadable VLM rejections (422) remain counted.
  return status >= 500 || status === 408;
}

export function quotaStatus(events: Event[], guest: boolean, now: number, customLimit?: number) {
  const limit = customLimit ?? (guest ? GUEST_QUOTA_LIMIT : MEMBER_QUOTA_LIMIT);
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
  async inspectAttempts(identity: Identity) {
    const snapshot = await this.user(identity.uid).get();
    return quotaStatus(snapshot.data()?.attemptEvents || snapshot.data()?.events || [], identity.isGuest, this.clock(), attemptQuotaLimit(identity.isGuest));
  }
  async recordRejectedAttempt(identity: Identity, key: string) {
    const user = this.user(identity.uid);
    return this.db.runTransaction(async tx => {
      const account = await tx.get(user);
      if (account.data()?.deletingAt) throw new ApiError(409, 'account_deleting', 'This account is being deleted.');
      const now = this.clock();
      const retentionMs = identity.isGuest ? GUEST_WINDOW_MS : MEMBER_WINDOW_MS;
      const attemptEvents: Event[] = (account.data()?.attemptEvents || account.data()?.events || []).filter((e: Event) => e.at > now - retentionMs);
      const attemptQuota = quotaStatus(attemptEvents, identity.isGuest, now, attemptQuotaLimit(identity.isGuest));
      if (!attemptQuota.allowed) {
        return { allowed: false as const, attemptQuota, quota: quotaStatus(account.data()?.events || [], identity.isGuest, now) };
      }
      attemptEvents.push({ id: `rejected:${key}:${now}`, at: now });
      tx.set(user, { attemptEvents }, { merge: true });
      return { allowed: true as const, attemptQuota: quotaStatus(attemptEvents, identity.isGuest, now, attemptQuotaLimit(identity.isGuest)), quota: quotaStatus(account.data()?.events || [], identity.isGuest, now) };
    });
  }
  async reserve(identity: Identity, key: string, hash: string) {
    const user = this.user(identity.uid), op = this.operation(identity.uid, key);
    const deletedRef = this.db.collection('deletedAccounts').doc(identity.uid);
    return this.db.runTransaction(async tx => {
      const [account, previous, deletedSnap] = await tx.getAll(user, op, deletedRef);
      if (deletedSnap.exists || account.data()?.deletingAt) throw new ApiError(409, 'account_deleting', 'This account is being deleted.');
      const now = this.clock();
      const retentionMs = identity.isGuest ? GUEST_WINDOW_MS : MEMBER_WINDOW_MS;
      let events: Event[] = (account.data()?.events || []).filter((e: Event) => e.at > now - retentionMs);
      const attemptEvents: Event[] = (account.data()?.attemptEvents || account.data()?.events || []).filter((e: Event) => e.at > now - retentionMs);
      const quota = quotaStatus(events, identity.isGuest, now);
      const attemptQuota = quotaStatus(attemptEvents, identity.isGuest, now, attemptQuotaLimit(identity.isGuest));
      if (previous.exists) {
        const data = previous.data()!;
        if (data.hash !== hash) throw new ApiError(409, 'idempotency_conflict', 'This request key belongs to a different image.');
        if (data.state === 'pending' && now - data.createdAt >= 120000) {
          events = events.filter(e => e.id !== op.id);
          tx.set(user, { events }, { merge: true });
          const nextQuota = quotaStatus(events, identity.isGuest, now);
          const response = { status: 'error', code: 'scan_interrupted', operationState: 'complete', retryDisposition: 'new_attempt', error: 'This scan was interrupted. Start a new scan.', quota: nextQuota };
          tx.update(op, {
            state: 'complete',
            response,
            status: 504,
            expiresAt: Timestamp.fromMillis(now + OPERATION_REPLAY_TTL_MS),
          });
          return { id: op.id, quota: nextQuota, replay: response, status: 504 };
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
            replay: { status: 'error', code: 'scan_deleted', operationState: 'complete', retryDisposition: 'new_attempt', error: 'This scan was deleted.' },
            status: 410,
          };
        }
        return { id: op.id, quota, replay: { ...data.response, operationState: 'complete' }, status: data.status as number };
      }
      if (!quota.allowed) return { id: op.id, quota, status: 429, replay: null };
      if (!attemptQuota.allowed) return { id: op.id, quota: attemptQuota, status: 429, replay: null };
      events.push({ id: op.id, at: now });
      attemptEvents.push({ id: op.id, at: now });
      tx.set(user, { events, attemptEvents }, { merge: true });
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
    const deletedRef = this.db.collection('deletedAccounts').doc(identity.uid);
    return this.db.runTransaction(async tx => {
      const [account, operation, profile, deletedSnap] = await tx.getAll(user, op, profileRef, deletedRef);
      if (deletedSnap.exists || account.data()?.deletingAt || profile.data()?.deletingAt) {
        throw new ApiError(409, 'account_deleting', 'This account is being deleted.');
      }
      if (operation.data()?.state !== 'pending') throw new ApiError(409, 'operation_completed', 'This scan has already completed.');
      const now = this.clock();
      const retentionMs = identity.isGuest ? GUEST_WINDOW_MS : MEMBER_WINDOW_MS;
      const refundCredit = isServiceFailureRefundable(status);
      let nextEvents: Event[] = (account.data()?.events || []).filter((e: Event) => e.at > now - retentionMs);
      if (refundCredit) {
        nextEvents = nextEvents.filter(e => e.id !== op.id);
        tx.set(user, { events: nextEvents }, { merge: true });
      }
      const quota = quotaStatus(nextEvents, identity.isGuest, now);
      const nextTotalScans = (account.data()?.totalScans || 0) + (status === 200 ? 1 : 0);
      const nextLifetimeScans = (account.data()?.lifetimeScans ?? account.data()?.totalScans ?? 0) + (status === 200 ? 1 : 0);
      const scannedAtIso = new Date(operation.data()!.createdAt).toISOString();
      const completed = JSON.parse(JSON.stringify({
        ...response,
        operationState: 'complete',
        ...(status === 200 ? {} : { retryDisposition: response.retryDisposition ?? 'new_attempt' }),
        quota,
        totalScans: nextTotalScans,
        lifetimeScans: nextLifetimeScans,
        scannedAt: scannedAtIso,
      }));
      const operationData = operation.data()!;
      const expiresAt = typeof operationData.createdAt === 'number'
        ? operationData.createdAt + OPERATION_REPLAY_TTL_MS
        : now + OPERATION_REPLAY_TTL_MS;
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
        const allergensList = Array.isArray(response.allergens)
          ? response.allergens
          : (response.dietaryInfo && typeof response.dietaryInfo === 'object' && Array.isArray((response.dietaryInfo as Record<string, unknown>).allergens)
              ? (response.dietaryInfo as Record<string, unknown>).allergens as unknown[]
              : []);
        const containsList = response.allergenEvidence && typeof response.allergenEvidence === 'object' && Array.isArray((response.allergenEvidence as Record<string, unknown>).containsStatements)
          ? (response.allergenEvidence as Record<string, unknown>).containsStatements as unknown[]
          : [];
        const ingredientsList = Array.isArray(response.ingredients) ? response.ingredients : [];
        if (!nextMilestones.additive_detective && (allergensList.length > 0 || containsList.length > 0 || ingredientsList.length > 0)) {
          const warningsList = Array.isArray(response.warnings) ? response.warnings : [];
          const hasAdditiveNote = warningsList.some(w => typeof w === 'string' && /additive|preservative|carrageenan|gum|dye|sweetener/i.test(w));
          if (hasAdditiveNote || ingredientsList.some(item => typeof item === 'string' && /\b(E\d{3,4}[a-z]?|carrageenan|guar gum|xanthan gum|lecithin|maltodextrin|aspartame|sucralose|benzoate|sorbate|nitrite|nitrate|sulfite)\b/i.test(item))) {
            nextMilestones.additive_detective = scannedAtIso;
            milestoneUpdated = true;
          }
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
      const snapshots = await tx.getAll(user, ...stale.map(doc => doc.ref));
      const accountSnap = snapshots[0];
      const settledIds = new Set<string>();
      for (const snap of snapshots.slice(1)) {
        const data = snap.data();
        if (!snap.exists || data?.state !== 'pending' || typeof data.createdAt !== 'number' || now - data.createdAt < 120_000) {
          continue;
        }
        settledIds.add(snap.id);
        tx.update(snap.ref, {
          state: 'complete',
          status: 504,
          response: { status: 'error', code: 'scan_interrupted', operationState: 'complete', retryDisposition: 'new_attempt', error: 'This scan was interrupted. Start a new scan.' },
          expiresAt: Timestamp.fromMillis(now + OPERATION_REPLAY_TTL_MS),
        });
        reconciled++;
      }
      if (settledIds.size > 0 && accountSnap.exists) {
        const existingEvents: Event[] = accountSnap.data()?.events || [];
        const remainingEvents = existingEvents.filter(e => !settledIds.has(e.id));
        if (remainingEvents.length !== existingEvents.length) {
          tx.set(user, { events: remainingEvents }, { merge: true });
        }
      }
    });
    return reconciled;
  }
}
export function getScanStore() {
  if (!adminDb) throw new ApiError(503, 'store_unavailable', 'Scan storage is temporarily unavailable.');
  return new ScanStore(adminDb);
}
