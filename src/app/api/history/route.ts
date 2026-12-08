import { randomUUID } from 'crypto';
import { NextRequest, NextResponse } from 'next/server';
import { FieldPath, Timestamp } from 'firebase-admin/firestore';
import { adminDb } from '@/lib/firebase-admin';
import { getScanStore } from '@/lib/quota';
import { inspectAdditives } from '@/lib/additives';
import { authenticate, checkOrigin } from '@/lib/request';
import { apiFailure } from '@/lib/scan-service';
import { ApiError } from '@/lib/api-error';
export const dynamic = 'force-dynamic';
export async function GET(request: NextRequest) {
  try {
    const identity = await authenticate(request);
    if (!adminDb) throw new ApiError(503, 'store_unavailable', 'History is temporarily unavailable.');
    const user = adminDb.collection('scanAccounts').doc(identity.uid);
    const deletedRef = adminDb.collection('deletedAccounts').doc(identity.uid);
    const readBoundary = async () => {
      const [account, deleted] = await adminDb!.getAll(user, deletedRef);
      if (deleted.exists || account.get('deletingAt')) {
        throw new ApiError(409, 'account_deleting', 'This account is being deleted.');
      }
      if (account.get('clearingHistory')) {
        throw new ApiError(409, 'history_clear_pending', 'History is being cleared. Retry to complete the deletion.');
      }
      return account;
    };
    const initialAccount = await readBoundary();
    const checkBoundary = async () => {
      const current = await readBoundary();
      if ((current.get('historyEpoch') ?? 0) !== (initialAccount.get('historyEpoch') ?? 0)) {
        throw new ApiError(409, 'history_changed', 'History changed. Refresh the list.');
      }
      return current;
    };
    const singleId = request.nextUrl.searchParams.get('id');
    if (singleId) {
      if (!/^[a-f0-9]{64}$/.test(singleId)) throw new ApiError(400, 'invalid_id', 'Choose a valid scan record.');
      const doc = await user.collection('history').doc(singleId).get();
      await checkBoundary();
      if (!doc.exists) throw new ApiError(404, 'not_found', 'Scan record not found.');
      const row = doc.data()!;
      const payload = row.data && typeof row.data === 'object' ? (row.data as Record<string, unknown>) : row;
      const ingredientsList = Array.isArray(payload.ingredients)
        ? payload.ingredients.filter((x): x is string => typeof x === 'string')
        : [];
      const persistedAdditives = Array.isArray(payload.additives)
        ? payload.additives.filter((x): x is string => typeof x === 'string')
        : [];
      const enriched = payload.additiveDetails
        ? payload
        : (() => {
            const inspection = inspectAdditives(ingredientsList, persistedAdditives);
            return {
              ...payload,
              additives: Array.from(new Set([...persistedAdditives, ...inspection.additives])),
              additiveDetails: {
                matchedEntries: inspection.matchedEntries,
                unrecognizedCodes: inspection.unrecognizedCodes,
                catalogVersion: inspection.catalogVersion,
              },
              hasAdditives: typeof payload.hasAdditives === 'boolean' ? payload.hasAdditives : inspection.hasAdditives,
            };
          })();
      return NextResponse.json({ item: { id: row.id ?? doc.id, timestamp: row.timestamp, ...enriched } }, { headers: { 'Cache-Control': 'no-store' } });
    }
    const rawLimit = Number(request.nextUrl.searchParams.get('limit') || 100);
    const pageLimit = Number.isInteger(rawLimit) && rawLimit >= 1 && rawLimit <= 100 ? rawLimit : 100;
    let query = user.collection('history').orderBy('timestamp', 'desc').orderBy(FieldPath.documentId(), 'desc').limit(pageLimit + 1);
    const cursor = request.nextUrl.searchParams.get('cursor');
    if (cursor) {
      if (/^[a-f0-9]{64}$/.test(cursor)) {
        // Accept cursors issued by the previous app version.
        const last = await user.collection('history').doc(cursor).get();
        if (!last.exists) throw new ApiError(400, 'invalid_cursor', 'History changed. Refresh the list.');
        query = query.startAfter(last);
      } else {
        try {
          const [timestamp, id, cursorEpoch] = JSON.parse(Buffer.from(cursor, 'base64url').toString('utf8'));
          if (!Number.isSafeInteger(timestamp) || typeof id !== 'string' || !/^[a-f0-9]{64}$/.test(id)) throw new Error();
          if (cursorEpoch !== undefined && (!Number.isSafeInteger(cursorEpoch) || cursorEpoch < 0)) throw new Error();
          if (cursorEpoch !== undefined && cursorEpoch !== (initialAccount.get('historyEpoch') ?? 0)) {
            throw new ApiError(409, 'history_changed', 'History changed. Refresh the list.');
          }
          query = query.startAfter(timestamp, id);
        } catch (error) {
          if (error instanceof ApiError) throw error;
          throw new ApiError(400, 'invalid_cursor', 'Invalid history cursor.');
        }
      }
    }
    const records = await query.get();
    await getScanStore().reconcileStalePending(identity.uid).catch(err => {
      console.warn(JSON.stringify({ event: 'stale_pending_reconcile_failed', uid: identity.uid, error: err instanceof Error ? err.message : 'unknown' }));
    });
    const account = await checkBoundary();
    const totalScans = account.data()?.totalScans || 0;
    const lifetimeScans = account.data()?.lifetimeScans ?? totalScans;
    const historyEpoch = Number(account.data()?.historyEpoch || 0);
    const summaryOnly = request.nextUrl.searchParams.get('view') === 'summary';
    const items = records.docs.slice(0, pageLimit).map(d => {
      const row = d.data();
      if (!summaryOnly) return row;
      const nested = row.data && typeof row.data === 'object' ? (row.data as Record<string, unknown>) : row;
      const evidence =
        nested.allergenEvidence && typeof nested.allergenEvidence === 'object'
          ? (nested.allergenEvidence as Record<string, unknown>)
          : null;
      const ingredientsList = Array.isArray(nested.ingredients)
        ? nested.ingredients.filter((x): x is string => typeof x === 'string')
        : [];
      const persistedFlag = typeof row.hasAdditives === 'boolean'
        ? row.hasAdditives
        : (typeof nested.hasAdditives === 'boolean' ? nested.hasAdditives : null);
      const hasAdditives: boolean | null =
        persistedFlag !== null
          ? persistedFlag
          : ingredientsList.length > 0
          ? inspectAdditives(ingredientsList).hasAdditives
          : (Array.isArray(nested.additives) && nested.additives.length > 0 ? true : null);
      const nestedDetails =
        nested.labelDetails && typeof nested.labelDetails === 'object'
          ? (nested.labelDetails as Record<string, unknown>)
          : null;
      const nestedCompleteness =
        nestedDetails?.completeness && typeof nestedDetails.completeness === 'object'
          ? (nestedDetails.completeness as Record<string, unknown>)
          : null;
      const revision = Number(nestedDetails?.revision ?? nested.revision ?? 1);
      return {
        id: row.id ?? d.id,
        timestamp: row.timestamp,
        schemaVersion: row.schemaVersion ?? 1,
        status: nested.status ?? 'success',
        productName: nested.productName ?? '',
        brand: nested.brand ?? '',
        rating: nested.rating ?? null,
        novaGroup: nested.novaGroup ?? null,
        revision: Number.isSafeInteger(revision) && revision >= 1 ? revision : 1,
        ingredientCount: ingredientsList.length,
        warningCount: Array.isArray(nested.warnings) ? nested.warnings.length : 0,
        allergenEvidenceStatus: typeof evidence?.status === 'string' ? evidence.status : 'not_assessed',
        hasAdditives,
        ...(nestedDetails ? {
          labelDetailsSummary: {
            version: nestedDetails.version ?? 2,
            revision: Number.isSafeInteger(revision) && revision >= 1 ? revision : 1,
            missingNutritionPanel: nestedCompleteness?.missingNutritionPanel ?? false,
            panelCount: Array.isArray(nestedDetails.sourcePanels) ? nestedDetails.sourcePanels.length : 1,
          },
        } : {}),
        isSummary: true,
      };
    });
    return NextResponse.json({ items, totalScans, lifetimeScans, historyEpoch,
      nextCursor: records.size > pageLimit
        ? Buffer.from(JSON.stringify([records.docs[pageLimit - 1].get('timestamp'), records.docs[pageLimit - 1].id, historyEpoch])).toString('base64url')
        : null }, { headers: { 'Cache-Control': 'no-store' } });
  } catch (error) { return apiFailure(error, randomUUID()); }
}
export async function DELETE(request: NextRequest) {
  try {
    checkOrigin(request);
    const identity = await authenticate(request);
    if (!adminDb) throw new ApiError(503, 'store_unavailable', 'History is temporarily unavailable.');
    const id = request.nextUrl.searchParams.get('id');
    if (request.nextUrl.searchParams.get('all') === 'true') {
      const user = adminDb.collection('scanAccounts').doc(identity.uid);
      const history = user.collection('history');
      const operations = user.collection('operations');
      const deletedAccountRef = adminDb.collection('deletedAccounts').doc(identity.uid);

      // Transactionally advance historyEpoch FIRST to fence in-flight scans/enrichments (UF-021, AUD-005).
      const nextEpoch = await adminDb.runTransaction(async tx => {
        const [accountSnap, deletedSnap] = await tx.getAll(user, deletedAccountRef);
        if (deletedSnap.exists || accountSnap.data()?.deletingAt) {
          throw new ApiError(409, 'account_deleting', 'This account is being deleted.');
        }
        const data = accountSnap.data();
        const currentEpoch = Number(data?.historyEpoch || 0);
        if (data?.clearingHistory) return currentEpoch;
        const bumped = currentEpoch + 1;
        tx.set(user, {
          historyEpoch: bumped,
          totalScans: 0,
          lifetimeScans: data?.lifetimeScans ?? data?.totalScans ?? 0,
          clearingHistory: true,
          clearedAt: Date.now(),
        }, { merge: true });
        return bumped;
      });

      for (let page = 0; page < 100; page++) {
        // A history record can require three writes in the transaction.
        const records = await history.limit(150).get();
        if (records.empty) {
          const totalScans = await adminDb.runTransaction(async tx => {
            const [account, deleted] = await tx.getAll(user, deletedAccountRef);
            if (deleted.exists || account.get('deletingAt')) {
              throw new ApiError(409, 'account_deleting', 'This account is being deleted.');
            }
            if (account.get('historyEpoch') === nextEpoch && account.get('clearingHistory')) {
              tx.update(user, { clearingHistory: false });
            }
            return account.get('totalScans') ?? 0;
          });
          return NextResponse.json({ status: 'success', historyEpoch: nextEpoch, totalScans });
        }
        const didClear = await adminDb.runTransaction(async tx => {
          const refs = records.docs.flatMap(record => [
            record.ref,
            operations.doc(record.id),
            user.collection('deletedHistory').doc(record.id),
          ]);
          const snapshots = await tx.getAll(...refs, user, deletedAccountRef);
          const account = snapshots[snapshots.length - 2];
          const deletedSnap = snapshots[snapshots.length - 1];
          if (deletedSnap.exists || account.data()?.deletingAt) {
            throw new ApiError(409, 'account_deleting', 'This account is being deleted.');
          }
          if (account.get('historyEpoch') !== nextEpoch || !account.get('clearingHistory')) return false;
          const deletedAt = Date.now();
          for (let i = 0; i < records.size; i++) {
            if (!snapshots[i * 3].exists) continue;
            tx.delete(records.docs[i].ref);
            tx.set(user.collection('deletedHistory').doc(records.docs[i].id), {
              deletedAt,
              expiresAt: Timestamp.fromMillis(deletedAt + 30 * 24 * 60 * 60 * 1000),
            });
            if (snapshots[i * 3 + 1].exists) {
              tx.update(operations.doc(records.docs[i].id), {
                response: { status: 'error', code: 'scan_deleted', error: 'This scan was deleted.' },
                status: 410,
                expiresAt: Timestamp.fromMillis(deletedAt + 24 * 60 * 60 * 1000),
              });
            }
          }
          return true;
        });
        if (!didClear) {
          const latest = await user.get();
          return NextResponse.json({ status: 'success', historyEpoch: nextEpoch, totalScans: latest.get('totalScans') ?? 0 });
        }
      }
      throw new ApiError(503, 'history_clear_incomplete', 'History is large. Retry to finish clearing it.');
    }
    if (!id || !/^[a-f0-9]{64}$/.test(id)) throw new ApiError(400, 'invalid_id', 'Choose a valid scan record.');
    const user = adminDb.collection('scanAccounts').doc(identity.uid);
    const nextTotal = await adminDb.runTransaction(async tx => {
      const ref = user.collection('history').doc(id);
      const operationRef = user.collection('operations').doc(id);
      const tombstoneRef = user.collection('deletedHistory').doc(id);
      const deletedRef = adminDb!.collection('deletedAccounts').doc(identity.uid);
      const [record, account, operation, tombstone, deletedAccount] = await tx.getAll(ref, user, operationRef, tombstoneRef, deletedRef);
      if (deletedAccount.exists || account.data()?.deletingAt) throw new ApiError(409, 'account_deleting', 'This account is being deleted.');
      if (account.get('clearingHistory')) {
        throw new ApiError(409, 'history_clear_pending', 'History is being cleared. Retry to complete the deletion.');
      }
      const currentTotal = account.data()?.totalScans || 0;
      if (!record.exists) {
        if (operation.data()?.response?.code === 'scan_deleted' || tombstone.exists) return currentTotal;
        throw new ApiError(404, 'not_found', 'Scan record not found.');
      }
      const deletedAt = Date.now();
      tx.delete(ref);
      tx.set(tombstoneRef, { deletedAt, expiresAt: Timestamp.fromMillis(deletedAt + 30 * 24 * 60 * 60 * 1000) });
      // Remove retained product data from replay storage but keep the key tombstone.
      if (operation.exists) {
        tx.update(operationRef, {
          response: { status: 'error', code: 'scan_deleted', error: 'This scan was deleted.' },
          status: 410,
          expiresAt: Timestamp.fromMillis(deletedAt + 24 * 60 * 60 * 1000),
        });
      }
      const updatedTotal = Math.max(0, currentTotal - 1);
      tx.set(user, { totalScans: updatedTotal, lifetimeScans: account.get('lifetimeScans') ?? currentTotal }, { merge: true });
      return updatedTotal;
    });
    return NextResponse.json({ status: 'success', totalScans: nextTotal });
  } catch (error) { return apiFailure(error, randomUUID()); }
}
