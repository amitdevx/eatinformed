import { randomUUID } from 'crypto';
import { NextRequest, NextResponse } from 'next/server';
import { FieldPath, Timestamp } from 'firebase-admin/firestore';
import { adminDb } from '@/lib/firebase-admin';
import { getScanStore } from '@/lib/quota';
import { authenticate, checkOrigin } from '@/lib/request';
import { apiFailure } from '@/lib/scan-service';
import { ApiError } from '@/lib/api-error';
export const dynamic = 'force-dynamic';
export async function GET(request: NextRequest) {
  try {
    const identity = await authenticate(request);
    if (!adminDb) throw new ApiError(503, 'store_unavailable', 'History is temporarily unavailable.');
    const user = adminDb.collection('scanAccounts').doc(identity.uid);
    let query = user.collection('history').orderBy('timestamp', 'desc').orderBy(FieldPath.documentId(), 'desc').limit(101);
    const cursor = request.nextUrl.searchParams.get('cursor');
    if (cursor) {
      if (/^[a-f0-9]{64}$/.test(cursor)) {
        // Accept cursors issued by the previous app version.
        const last = await user.collection('history').doc(cursor).get();
        if (!last.exists) throw new ApiError(400, 'invalid_cursor', 'History changed. Refresh the list.');
        query = query.startAfter(last);
      } else {
        try {
          const [timestamp, id] = JSON.parse(Buffer.from(cursor, 'base64url').toString('utf8'));
          if (!Number.isSafeInteger(timestamp) || typeof id !== 'string' || !/^[a-f0-9]{64}$/.test(id)) throw new Error();
          query = query.startAfter(timestamp, id);
        } catch {
          throw new ApiError(400, 'invalid_cursor', 'Invalid history cursor.');
        }
      }
    }
    const [records, account] = await Promise.all([query.get(), user.get()]);
    await getScanStore().reconcileStalePending(identity.uid);
    const totalScans = account.data()?.totalScans || 0;
    const lifetimeScans = account.data()?.lifetimeScans ?? totalScans;
    const summaryOnly = request.nextUrl.searchParams.get('view') === 'summary';
    const items = records.docs.slice(0, 100).map(d => {
      const row = d.data();
      if (!summaryOnly) return row;
      return {
        id: row.id ?? d.id,
        timestamp: row.timestamp,
        schemaVersion: row.schemaVersion ?? 1,
        productName: row.productName ?? '',
        brand: row.brand ?? '',
        rating: row.rating ?? null,
        novaGroup: row.novaGroup ?? null,
      };
    });
    return NextResponse.json({ items, totalScans, lifetimeScans,
      nextCursor: records.size > 100
        ? Buffer.from(JSON.stringify([records.docs[99].get('timestamp'), records.docs[99].id])).toString('base64url')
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
      for (let page = 0; page < 100; page++) {
        const records = await history.limit(200).get();
        if (records.empty) return NextResponse.json({ status: 'success' });
        await adminDb.runTransaction(async tx => {
          const refs = records.docs.flatMap(record => [record.ref, operations.doc(record.id)]);
          const snapshots = await tx.getAll(...refs, user);
          const account = snapshots[snapshots.length - 1];
          if (account.data()?.deletingAt) throw new ApiError(409, 'account_deleting', 'This account is being deleted.');
          let removed = 0;
          for (let i = 0; i < records.size; i++) {
            if (!snapshots[i * 2].exists) continue;
            tx.delete(records.docs[i].ref);
            if (snapshots[i * 2 + 1].exists) {
              tx.update(operations.doc(records.docs[i].id), {
                response: { status: 'error', code: 'scan_deleted', error: 'This scan was deleted.' },
                status: 410,
                expiresAt: Timestamp.fromMillis(Date.now() + 24 * 60 * 60 * 1000),
              });
            }
            removed++;
          }
          if (removed > 0) {
            tx.set(user, { totalScans: Math.max(0, (account.data()?.totalScans || 0) - removed) }, { merge: true });
          }
        });
      }
      throw new ApiError(503, 'history_clear_incomplete', 'History is large. Retry to finish clearing it.');
    }
    if (!id || !/^[a-f0-9]{64}$/.test(id)) throw new ApiError(400, 'invalid_id', 'Choose a valid scan record.');
    const user = adminDb.collection('scanAccounts').doc(identity.uid);
    await adminDb.runTransaction(async tx => {
      const ref = user.collection('history').doc(id);
      const operationRef = user.collection('operations').doc(id);
      const [record, account, operation] = await tx.getAll(ref, user, operationRef);
      if (account.data()?.deletingAt) throw new ApiError(409, 'account_deleting', 'This account is being deleted.');
      if (!record.exists) {
        if (operation.data()?.response?.code === 'scan_deleted') return;
        throw new ApiError(404, 'not_found', 'Scan record not found.');
      }
      tx.delete(ref);
      // Remove retained product data from replay storage but keep the key tombstone.
      if (operation.exists) {
        tx.update(operationRef, {
          response: { status: 'error', code: 'scan_deleted', error: 'This scan was deleted.' },
          status: 410,
          expiresAt: Timestamp.fromMillis(Date.now() + 24 * 60 * 60 * 1000),
        });
      }
      tx.set(user, { totalScans: Math.max(0, (account.data()?.totalScans || 0) - 1) }, { merge: true });
    });
    return NextResponse.json({ status: 'success' });
  } catch (error) { return apiFailure(error, randomUUID()); }
}
