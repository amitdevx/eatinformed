import { createHash } from 'crypto';
import { Firestore, Timestamp } from 'firebase-admin/firestore';
import { adminDb } from './firebase-admin';
import { ApiError } from './api-error';
import { inspectAdditives } from './additives';
import { mergeMultiPanelAnalysis } from './label/build-label-details';
import { ProductAnalysisOutputSchema } from '@/ai/flows/product-analysis-types';
import type { Identity } from './request';
export const GUEST_QUOTA_LIMIT = 4;
export const GUEST_WINDOW_MS = 3_600_000;
const configuredMemberLimit = process.env.MEMBER_QUOTA_LIMIT;
const parsedMemberLimit = configuredMemberLimit === undefined ? 50 : Number(configuredMemberLimit);
if (!Number.isSafeInteger(parsedMemberLimit) || parsedMemberLimit < 1 || parsedMemberLimit > 1000) {
  throw new Error('MEMBER_QUOTA_LIMIT must be an integer between 1 and 1000.');
}
export const MEMBER_QUOTA_LIMIT = parsedMemberLimit;
export const MEMBER_WINDOW_MS = 86_400_000;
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
  const isGuest = Boolean(guest);
  const limit = customLimit ?? (isGuest ? GUEST_QUOTA_LIMIT : MEMBER_QUOTA_LIMIT);
  if (!Number.isSafeInteger(limit) || limit < 1 || limit > 1000) throw new ApiError(503, 'quota_unavailable', 'Scan limits are unavailable.');
  const windowMs = isGuest ? GUEST_WINDOW_MS : MEMBER_WINDOW_MS;
  const active = events.filter(e => e.at > now - windowMs).sort((a, b) => a.at - b.at);
  const remaining = Math.max(0, limit - active.length);
  const nextAvailableAt = remaining ? null : active[active.length - limit].at + windowMs;
  return { allowed: remaining > 0, limit, remaining, windowSeconds: windowMs / 1000,
    nextAvailableAt, retryAfterSeconds: nextAvailableAt ? Math.max(1, Math.ceil((nextAvailableAt - now) / 1000)) : 0,
    isGuest, windowDurationSeconds: windowMs / 1000, nextAvailableScanTimestamp: nextAvailableAt };
}

export function toAttemptThrottle(attemptQuota: ReturnType<typeof quotaStatus>) {
  return {
    blocked: !attemptQuota.allowed,
    retryAfterSeconds: attemptQuota.retryAfterSeconds,
    nextAvailableAt: attemptQuota.nextAvailableAt,
    limit: attemptQuota.limit,
    remaining: attemptQuota.remaining,
  };
}

// One UID document serializes admission across instances. No disk or memory fallback.
export class ScanStore {
  constructor(private db: Firestore, private clock = Date.now) {}
  private user(uid: string) { return this.db.collection('scanAccounts').doc(uid); }
  private operation(uid: string, key: string) {
    return this.user(uid).collection('operations').doc(createHash('sha256').update(key).digest('hex'));
  }
  async inspect(identity: Identity) {
    await this.reconcileStalePending(identity.uid).catch(() => 0);
    const snapshot = await this.user(identity.uid).get();
    return quotaStatus(snapshot.data()?.events || [], identity.isGuest, this.clock());
  }
  async inspectAttempts(identity: Identity) {
    await this.reconcileStalePending(identity.uid).catch(() => 0);
    const snapshot = await this.user(identity.uid).get();
    return quotaStatus(snapshot.data()?.attemptEvents || snapshot.data()?.events || [], identity.isGuest, this.clock(), attemptQuotaLimit(identity.isGuest));
  }
  async inspectStatus(identity: Identity) {
    await this.reconcileStalePending(identity.uid).catch(() => 0);
    const snapshot = await this.user(identity.uid).get();
    const now = this.clock();
    const quota = quotaStatus(snapshot.data()?.events || [], identity.isGuest, now);
    const attemptQuota = quotaStatus(
      snapshot.data()?.attemptEvents || snapshot.data()?.events || [],
      identity.isGuest,
      now,
      attemptQuotaLimit(identity.isGuest),
    );
    return {
      quota,
      customerQuota: quota,
      attemptThrottle: toAttemptThrottle(attemptQuota),
    };
  }
  async recordRejectedAttempt(identity: Identity, key: string) {
    const user = this.user(identity.uid);
    const deletedRef = this.db.collection('deletedAccounts').doc(identity.uid);
    return this.db.runTransaction(async tx => {
      const [account, deleted] = await tx.getAll(user, deletedRef);
      if (deleted.exists || account.data()?.deletingAt) {
        throw new ApiError(409, 'account_deleting', 'This account is being deleted.');
      }
      const now = this.clock();
      const retentionMs = identity.isGuest ? GUEST_WINDOW_MS : MEMBER_WINDOW_MS;
      const attemptEvents: Event[] = (account.data()?.attemptEvents || account.data()?.events || []).filter((e: Event) => e.at > now - retentionMs);
      const attemptQuota = quotaStatus(attemptEvents, identity.isGuest, now, attemptQuotaLimit(identity.isGuest));
      const quota = quotaStatus(account.data()?.events || [], identity.isGuest, now);
      if (!attemptQuota.allowed) {
        return { allowed: false as const, attemptQuota, attemptThrottle: toAttemptThrottle(attemptQuota), quota };
      }
      attemptEvents.push({ id: `rejected:${key}:${now}`, at: now });
      tx.set(user, { attemptEvents }, { merge: true });
      const nextAttemptQuota = quotaStatus(attemptEvents, identity.isGuest, now, attemptQuotaLimit(identity.isGuest));
      return { allowed: true as const, attemptQuota: nextAttemptQuota, attemptThrottle: toAttemptThrottle(nextAttemptQuota), quota };
    });
  }
  async reserve(identity: Identity, key: string, hash: string) {
    await this.reconcileStalePending(identity.uid).catch(() => 0);
    const user = this.user(identity.uid), op = this.operation(identity.uid, key);
    const deletedRef = this.db.collection('deletedAccounts').doc(identity.uid);
    const profileRef = this.db.collection('profiles').doc(identity.uid);
    return this.db.runTransaction(async tx => {
      const [account, previous, deletedSnap, profileSnap] = await tx.getAll(user, op, deletedRef, profileRef);
      if (deletedSnap.exists || account.data()?.deletingAt) throw new ApiError(409, 'account_deleting', 'This account is being deleted.');
      if (account.data()?.clearingHistory) {
        throw new ApiError(409, 'history_clear_pending', 'Wait for history deletion to finish before scanning.');
      }
      const now = this.clock();
      const currentHistoryEpoch = Number(account.data()?.historyEpoch || 0);
      const retentionMs = identity.isGuest ? GUEST_WINDOW_MS : MEMBER_WINDOW_MS;
      let events: Event[] = (account.data()?.events || []).filter((e: Event) => e.at > now - retentionMs);
      const attemptEvents: Event[] = (account.data()?.attemptEvents || account.data()?.events || []).filter((e: Event) => e.at > now - retentionMs);
      const quota = quotaStatus(events, identity.isGuest, now);
      const attemptQuota = quotaStatus(attemptEvents, identity.isGuest, now, attemptQuotaLimit(identity.isGuest));
      const attemptThrottle = toAttemptThrottle(attemptQuota);
      const profileMilestones = (profileSnap.data()?.milestones as Record<string, string> | undefined) || undefined;
      if (previous.exists) {
        const data = previous.data()!;
        if (data.hash !== hash) throw new ApiError(409, 'idempotency_conflict', 'This request key belongs to a different image.');
        if (data.state === 'pending' && now - data.createdAt >= 120000) {
          events = events.filter(e => e.id !== op.id);
          tx.set(user, { events }, { merge: true });
          const nextQuota = quotaStatus(events, identity.isGuest, now);
          const response = { status: 'error', code: 'scan_interrupted', operationState: 'complete', retryDisposition: 'new_attempt', error: 'This scan was interrupted. Start a new scan.', quota: nextQuota, customerQuota: nextQuota };
          tx.update(op, {
            state: 'complete',
            response,
            status: 504,
            expiresAt: Timestamp.fromMillis(now + OPERATION_REPLAY_TTL_MS),
          });
          return { id: op.id, quota: nextQuota, attemptQuota, attemptThrottle, throttledBy: null, replay: response, status: 504 };
        }
        if (data.state === 'pending') throw new ApiError(409, 'scan_in_progress', 'This scan is still processing. Retry with the same request key.');
        const opEpoch = Number(data.historyEpoch || 0);
        if (data.status === 200 && opEpoch < currentHistoryEpoch) {
          return {
            id: op.id,
            quota,
            attemptQuota,
            attemptThrottle,
            throttledBy: null,
            replay: { status: 'error', code: 'scan_deleted', operationState: 'complete', retryDisposition: 'new_attempt', error: 'This scan was deleted.' },
            status: 410,
          };
        }
        if (data.status === 200 && typeof data.historyId === 'string' && !data.response) {
          const historySnap = await tx.get(user.collection('history').doc(data.historyId));
          const historyData = historySnap.exists ? (historySnap.data()?.data as Record<string, unknown> | undefined) : undefined;
          if (historyData) {
            return {
              id: op.id,
              quota,
              attemptQuota,
              attemptThrottle,
              throttledBy: null,
              replay: {
                ...historyData,
                ...(profileMilestones ? { milestones: profileMilestones } : {}),
                operationState: 'complete',
              },
              status: 200,
            };
          }
          return {
            id: op.id,
            quota,
            attemptQuota,
            attemptThrottle,
            throttledBy: null,
            replay: { status: 'error', code: 'scan_deleted', operationState: 'complete', retryDisposition: 'new_attempt', error: 'This scan was deleted.' },
            status: 410,
          };
        }
        return {
          id: op.id,
          quota,
          attemptQuota,
          attemptThrottle,
          throttledBy: null,
          replay: {
            ...data.response,
            ...(data.status === 200 && profileMilestones ? { milestones: profileMilestones } : {}),
            operationState: 'complete',
          },
          status: data.status as number,
        };
      }
      if (!quota.allowed) {
        return { id: op.id, quota, attemptQuota, attemptThrottle, throttledBy: 'customer_quota' as const, status: 429, replay: null };
      }
      if (!attemptQuota.allowed) {
        return { id: op.id, quota, attemptQuota, attemptThrottle, throttledBy: 'attempt_throttle' as const, status: 429, replay: null };
      }
      events.push({ id: op.id, at: now });
      attemptEvents.push({ id: op.id, at: now });
      tx.set(user, { events, attemptEvents }, { merge: true });
      tx.create(op, {
        hash,
        state: 'pending',
        createdAt: now,
        historyEpoch: currentHistoryEpoch,
        expiresAt: Timestamp.fromMillis(now + OPERATION_REPLAY_TTL_MS),
      });
      const nextCustomerQuota = quotaStatus(events, identity.isGuest, now);
      const nextAttemptQuota = quotaStatus(attemptEvents, identity.isGuest, now, attemptQuotaLimit(identity.isGuest));
      return {
        id: op.id,
        quota: nextCustomerQuota,
        attemptQuota: nextAttemptQuota,
        attemptThrottle: toAttemptThrottle(nextAttemptQuota),
        throttledBy: null,
        replay: null,
        status: 202,
      };
    });
  }
  async lookupOperation(identity: Identity, key: string) {
    const user = this.user(identity.uid), op = this.operation(identity.uid, key);
    const profileRef = this.db.collection('profiles').doc(identity.uid);
    const [accountSnap, opSnap, profileSnap] = await Promise.all([user.get(), op.get(), profileRef.get()]);
    if (!opSnap.exists) return null;
    const data = opSnap.data()!;
    if (data.state !== 'complete') return null;
    const now = this.clock();
    const currentHistoryEpoch = Number(accountSnap.data()?.historyEpoch || 0);
    const opEpoch = Number(data.historyEpoch || 0);
    const quota = quotaStatus(accountSnap.data()?.events || [], identity.isGuest, now);
    const profileMilestones = (profileSnap.data()?.milestones as Record<string, string> | undefined) || undefined;
    if (data.status === 200 && opEpoch < currentHistoryEpoch) {
      return {
        status: 410,
        payload: {
          status: 'error',
          code: 'scan_deleted',
          operationState: 'complete',
          retryDisposition: 'new_attempt',
          error: 'This scan was deleted.',
          quota,
          customerQuota: quota,
        },
      };
    }
    if (data.status === 200 && typeof data.historyId === 'string' && !data.response) {
      const historySnap = await user.collection('history').doc(data.historyId).get();
      const historyData = historySnap.exists ? (historySnap.data()?.data as Record<string, unknown> | undefined) : undefined;
      if (historyData) {
        return {
          status: 200,
          payload: {
            ...historyData,
            ...(profileMilestones ? { milestones: profileMilestones } : {}),
            quota,
            customerQuota: quota,
            operationState: 'complete',
          },
        };
      }
      return {
        status: 410,
        payload: {
          status: 'error',
          code: 'scan_deleted',
          operationState: 'complete',
          retryDisposition: 'new_attempt',
          error: 'This scan was deleted.',
          quota,
          customerQuota: quota,
        },
      };
    }
    return {
      status: data.status as number,
      payload: {
        ...data.response,
        ...(data.status === 200 && profileMilestones ? { milestones: profileMilestones } : {}),
        quota,
        customerQuota: quota,
        operationState: 'complete',
      },
    };
  }
  async finish(
    identity: Identity,
    key: string,
    response: Record<string, unknown>,
    status: number,
    options: { refundCredit?: boolean } = {},
  ) {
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
      const operationData = operation.data()!;
      const currentHistoryEpoch = Number(account.data()?.historyEpoch || 0);
      const opEpoch = Number(operationData.historyEpoch || 0);
      const expiresAt = typeof operationData.createdAt === 'number'
        ? operationData.createdAt + OPERATION_REPLAY_TTL_MS
        : now + OPERATION_REPLAY_TTL_MS;

      if (status === 200 && opEpoch !== currentHistoryEpoch) {
        const refundedEvents = (account.data()?.events || []).filter((e: Event) => e.at > now - retentionMs && e.id !== op.id);
        tx.set(user, { events: refundedEvents }, { merge: true });
        const clearedQuota = quotaStatus(refundedEvents, identity.isGuest, now);
        const fencedPayload = {
          status: 'error',
          schemaVersion: 1,
          code: 'history_cleared_during_scan',
          error: 'Scan history was cleared while this analysis ran. Start a new scan.',
          retryDisposition: 'new_attempt',
          operationState: 'complete',
          quota: clearedQuota,
          customerQuota: clearedQuota,
          historyEpoch: currentHistoryEpoch,
        };
        tx.update(op, {
          state: 'complete',
          response: fencedPayload,
          status: 409,
          expiresAt: Timestamp.fromMillis(expiresAt),
        });
        return fencedPayload;
      }

      const refundCredit = options.refundCredit === true || isServiceFailureRefundable(status);
      let nextEvents: Event[] = (account.data()?.events || []).filter((e: Event) => e.at > now - retentionMs);
      if (refundCredit) {
        nextEvents = nextEvents.filter(e => e.id !== op.id);
        tx.set(user, { events: nextEvents }, { merge: true });
      }
      const quota = quotaStatus(nextEvents, identity.isGuest, now);
      const nextTotalScans = (account.data()?.totalScans || 0) + (status === 200 ? 1 : 0);
      const nextLifetimeScans = (account.data()?.lifetimeScans ?? account.data()?.totalScans ?? 0) + (status === 200 ? 1 : 0);
      const scannedAtIso = new Date(operation.data()!.createdAt).toISOString();

      let nextMilestones = { ...((profile.data()?.milestones as Record<string, string> | undefined) || {}) };
      let canonicalAdditivePayload: Record<string, unknown> = {};
      if (status === 200) {
        const ingredientsList = Array.isArray(response.ingredients)
          ? response.ingredients.filter((item): item is string => typeof item === 'string')
          : [];
        const additiveInspection = inspectAdditives(ingredientsList);
        canonicalAdditivePayload = {
          additives: additiveInspection.additives,
          additiveDetails: {
            matchedEntries: additiveInspection.matchedEntries,
            unrecognizedCodes: additiveInspection.unrecognizedCodes,
            catalogVersion: additiveInspection.catalogVersion,
          },
          hasAdditives: additiveInspection.hasAdditives,
        };
        let milestoneUpdated = false;
        if (!nextMilestones.first_scan) {
          nextMilestones.first_scan = scannedAtIso;
          milestoneUpdated = true;
        }
        if (nextLifetimeScans >= 5 && !nextMilestones.label_master) {
          nextMilestones.label_master = scannedAtIso;
          milestoneUpdated = true;
        }
        if (!nextMilestones.additive_detective && additiveInspection.hasAdditives) {
          nextMilestones.additive_detective = scannedAtIso;
          milestoneUpdated = true;
        }
        if (milestoneUpdated) {
          tx.set(profileRef, { milestones: nextMilestones }, { merge: true });
        }
      }

      const completed = JSON.parse(JSON.stringify({
        ...response,
        ...canonicalAdditivePayload,
        ...(status === 200 ? { milestones: nextMilestones } : {}),
        operationState: 'complete',
        ...(status === 200 ? {} : { retryDisposition: response.retryDisposition ?? 'new_attempt' }),
        quota,
        customerQuota: quota,
        totalScans: nextTotalScans,
        lifetimeScans: nextLifetimeScans,
        scannedAt: scannedAtIso,
      }));

      // Keep canonical payload once in history for 200 OK and point operations to it (EI-118).
      if (status === 200) {
        tx.update(op, {
          state: 'complete',
          historyId: op.id,
          status,
          expiresAt: Timestamp.fromMillis(expiresAt),
        });
        tx.create(user.collection('history').doc(op.id), {
          id: op.id,
          timestamp: operation.data()!.createdAt,
          schemaVersion: 1,
          productName: response.productName ?? '',
          brand: response.brand ?? '',
          rating: response.rating ?? null,
          novaGroup: response.novaGroup ?? null,
          hasAdditives: canonicalAdditivePayload.hasAdditives ?? false,
          data: completed,
        });
        tx.set(user, { totalScans: nextTotalScans, lifetimeScans: nextLifetimeScans }, { merge: true });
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
  /** Atomically merges a multi-panel extraction into an existing owner-scoped history record (R21). */
  async finishEnrichment(
    identity: Identity,
    key: string,
    options: {
      baseScanId: string;
      panelType: 'nutrition' | 'ingredients' | 'pack' | 'other';
      response: Record<string, unknown>;
      status: number;
      refundCredit?: boolean;
      allergens?: string[];
      confirmConflict?: boolean;
    },
  ) {
    const user = this.user(identity.uid), op = this.operation(identity.uid, key);
    const profileRef = this.db.collection('profiles').doc(identity.uid);
    const deletedRef = this.db.collection('deletedAccounts').doc(identity.uid);
    const baseHistoryRef = user.collection('history').doc(options.baseScanId);
    return this.db.runTransaction(async tx => {
      const [account, operation, profile, deletedSnap, baseHistorySnap] = await tx.getAll(
        user,
        op,
        profileRef,
        deletedRef,
        baseHistoryRef,
      );
      if (deletedSnap.exists || account.data()?.deletingAt || profile.data()?.deletingAt) {
        throw new ApiError(409, 'account_deleting', 'This account is being deleted.');
      }
      if (operation.data()?.state !== 'pending') {
        throw new ApiError(409, 'operation_completed', 'This enrichment has already completed.');
      }
      const now = this.clock();
      const retentionMs = identity.isGuest ? GUEST_WINDOW_MS : MEMBER_WINDOW_MS;
      const operationData = operation.data()!;
      const currentHistoryEpoch = Number(account.data()?.historyEpoch || 0);
      const opEpoch = Number(operationData.historyEpoch || 0);
      const expiresAt = typeof operationData.createdAt === 'number'
        ? operationData.createdAt + OPERATION_REPLAY_TTL_MS
        : now + OPERATION_REPLAY_TTL_MS;

      if (opEpoch !== currentHistoryEpoch) {
        const refundedEvents = (account.data()?.events || []).filter((e: Event) => e.at > now - retentionMs && e.id !== op.id);
        tx.set(user, { events: refundedEvents }, { merge: true });
        const clearedQuota = quotaStatus(refundedEvents, identity.isGuest, now);
        const fencedPayload = {
          status: 'error',
          schemaVersion: 1,
          code: 'history_cleared_during_scan',
          error: 'Scan history was cleared while this enrichment ran.',
          retryDisposition: 'new_attempt',
          operationState: 'complete',
          quota: clearedQuota,
          customerQuota: clearedQuota,
          historyEpoch: currentHistoryEpoch,
        };
        tx.update(op, {
          state: 'complete',
          response: fencedPayload,
          status: 409,
          expiresAt: Timestamp.fromMillis(expiresAt),
        });
        return { status: 409, payload: fencedPayload };
      }

      if (!baseHistorySnap.exists) {
        const refundedEvents = (account.data()?.events || []).filter((e: Event) => e.at > now - retentionMs && e.id !== op.id);
        tx.set(user, { events: refundedEvents }, { merge: true });
        const quota = quotaStatus(refundedEvents, identity.isGuest, now);
        const notFoundPayload = {
          status: 'error',
          schemaVersion: 1,
          code: 'not_found',
          error: 'Original scan record no longer exists.',
          retryDisposition: 'new_attempt',
          operationState: 'complete',
          quota,
          customerQuota: quota,
        };
        tx.update(op, {
          state: 'complete',
          response: notFoundPayload,
          status: 404,
          expiresAt: Timestamp.fromMillis(expiresAt),
        });
        return { status: 404, payload: notFoundPayload };
      }

      const refundCredit = options.refundCredit === true || isServiceFailureRefundable(options.status);
      let nextEvents: Event[] = (account.data()?.events || []).filter((e: Event) => e.at > now - retentionMs);
      if (refundCredit) {
        nextEvents = nextEvents.filter(e => e.id !== op.id);
        tx.set(user, { events: nextEvents }, { merge: true });
      }
      const quota = quotaStatus(nextEvents, identity.isGuest, now);

      if (options.status !== 200) {
        const failed = JSON.parse(JSON.stringify({
          ...options.response,
          operationState: 'complete',
          retryDisposition: options.response.retryDisposition ?? 'new_attempt',
          quota,
          customerQuota: quota,
        }));
        tx.update(op, {
          state: 'complete',
          response: failed,
          status: options.status,
          expiresAt: Timestamp.fromMillis(expiresAt),
        });
        return { status: options.status, payload: failed };
      }

      const existingRow = baseHistorySnap.data()!;
      const existingData = (existingRow.data && typeof existingRow.data === 'object' ? existingRow.data : existingRow) as Record<string, unknown>;
      const parsedBase = ProductAnalysisOutputSchema.parse(existingData);
      const parsedIncoming = ProductAnalysisOutputSchema.parse(options.response);
      let merged: ReturnType<typeof mergeMultiPanelAnalysis>;
      try {
        merged = mergeMultiPanelAnalysis(parsedBase, parsedIncoming, {
          panelId: op.id,
          panelType: options.panelType,
          capturedAt: new Date(operationData.createdAt || now).toISOString(),
          allergens: options.allergens,
          confirmConflict: options.confirmConflict,
        });
      } catch (err) {
        if (err instanceof ApiError && err.code === 'panel_limit_reached') {
          const refundedEvents = (account.data()?.events || []).filter((e: Event) => e.at > now - retentionMs && e.id !== op.id);
          tx.set(user, { events: refundedEvents }, { merge: true });
          const limitQuota = quotaStatus(refundedEvents, identity.isGuest, now);
          const limitPayload = {
            status: 'error',
            schemaVersion: 1,
            code: 'panel_limit_reached',
            error: err.message,
            retryDisposition: 'new_attempt',
            operationState: 'complete',
            quota: limitQuota,
            customerQuota: limitQuota,
          };
          tx.update(op, {
            state: 'complete',
            response: limitPayload,
            status: 422,
            expiresAt: Timestamp.fromMillis(expiresAt),
          });
          return { status: 422, payload: limitPayload };
        }
        throw err;
      }

      const nextMilestones = { ...((profile.data()?.milestones as Record<string, string> | undefined) || {}) };
      if (!nextMilestones.additive_detective && merged.hasAdditives) {
        nextMilestones.additive_detective = new Date(now).toISOString();
        tx.set(profileRef, { milestones: nextMilestones }, { merge: true });
      }

      const panelQuarantined =
        merged.labelDetails?.sourcePanels?.some(panel => panel.panelId === op.id && panel.quarantined === true) ??
        false;
      const completed = JSON.parse(JSON.stringify({
        ...existingData,
        ...merged,
        schemaVersion: 1,
        scanId: options.baseScanId,
        revision: merged.labelDetails?.revision ?? 2,
        panelQuarantined,
        milestones: nextMilestones,
        operationState: 'complete',
        quota,
        customerQuota: quota,
        totalScans: account.data()?.totalScans || 0,
        lifetimeScans: account.data()?.lifetimeScans ?? account.data()?.totalScans ?? 0,
        scannedAt: existingData.scannedAt ?? new Date(existingRow.timestamp || now).toISOString(),
      }));

      tx.update(baseHistoryRef, {
        productName: merged.productName,
        brand: merged.brand,
        rating: merged.rating,
        novaGroup: merged.novaGroup,
        hasAdditives: merged.hasAdditives ?? false,
        data: completed,
      });
      tx.update(op, {
        state: 'complete',
        historyId: options.baseScanId,
        status: 200,
        expiresAt: Timestamp.fromMillis(expiresAt),
      });
      return { status: 200, payload: completed };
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
