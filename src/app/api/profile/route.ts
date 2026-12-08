import { randomUUID } from 'crypto';
import { NextRequest, NextResponse } from 'next/server';
import { FieldPath } from 'firebase-admin/firestore';
import { z } from 'zod';
import { adminDb, adminAuth } from '@/lib/firebase-admin';
import { executeProfileDeletion } from '@/lib/account-deletion';
import { authenticate, authenticateWithAuthTime, checkOrigin, readJson, type AuthenticatedIdentity } from '@/lib/request';
import { ensureGoogleProfile } from '@/lib/google-profile';
import { apiFailure } from '@/lib/scan-service';
import { ApiError } from '@/lib/api-error';
export const dynamic = 'force-dynamic';
const clientWritableMilestoneSchema = z.enum(['welcome']);
const profileSchema = z.object({
  name: z.string().trim().min(1).max(80).optional(),
  handle: z.string().regex(/^[a-z0-9_]{3,20}$/).optional(),
  allergens: z.array(z.string().trim().min(1).max(40)).max(20).optional()
    .transform(items => items?.filter((item, index) =>
      items.findIndex(candidate => candidate.toLowerCase() === item.toLowerCase()) === index,
    )),
  milestones: z.record(clientWritableMilestoneSchema, z.string().datetime()).optional(),
}).strict();
export async function GET(request: NextRequest) {
  try {
    const identity = await authenticate(request);
    if (!adminDb) throw new ApiError(503, 'store_unavailable', 'Profile storage is unavailable.');
    const [record, deletedSnap] = await Promise.all([
      adminDb.collection('profiles').doc(identity.uid).get(),
      adminDb.collection('deletedAccounts').doc(identity.uid).get(),
    ]);
    if (deletedSnap.exists || record.data()?.deletingAt) {
      throw new ApiError(409, 'account_deleting', 'This account has been deleted.');
    }
    return NextResponse.json({ profile: record.data() || {}, uid: identity.uid, isGuest: identity.isGuest }, { headers: { 'Cache-Control': 'no-store' } });
  } catch (error) { return apiFailure(error, randomUUID()); }
}
const ensureProfileSchema = z.object({
  name: z.string().trim().min(1).max(80).optional(),
  email: z.string().email().max(254).optional(),
}).strict();
// Idempotent profile creation safe against concurrent sign-in tabs (EI-149).
export async function PUT(request: NextRequest) {
  try {
    checkOrigin(request);
    const identity = await authenticate(request);
    if (!adminDb) throw new ApiError(503, 'store_unavailable', 'Profile storage is unavailable.');
    const parsed = ensureProfileSchema.safeParse(await readJson(request, 2048));
    if (!parsed.success) throw new ApiError(400, 'invalid_profile', 'Check your name and email values.');
    const verifiedEmail = identity.email || '';
    const displayName = parsed.data.name || verifiedEmail.split('@')[0] || 'User';
    // Never trust client-supplied email for profile identity or handle generation (RE-036).
    const profile = await ensureGoogleProfile(adminDb, identity.uid, verifiedEmail, displayName);
    return NextResponse.json({ status: 'success', profile });
  } catch (error) { return apiFailure(error, randomUUID()); }
}
export async function PATCH(request: NextRequest) {
  try {
    checkOrigin(request);
    const identity = await authenticate(request);
    if (!adminDb) throw new ApiError(503, 'store_unavailable', 'Profile storage is unavailable.');
    const parsed = profileSchema.safeParse(await readJson(request, 4096));
    if (!parsed.success) throw new ApiError(400, 'invalid_profile', 'Check your name, handle and allergen choices.');
    const ref = adminDb.collection('profiles').doc(identity.uid);
    const deletedRef = adminDb.collection('deletedAccounts').doc(identity.uid);
    const profile = await adminDb.runTransaction(async tx => {
      const [old, deletedSnap] = await tx.getAll(ref, deletedRef);
      const oldData = old.data() || {};
      if (deletedSnap.exists || oldData.deletingAt) throw new ApiError(409, 'account_deleting', 'This account is being deleted.');
      const handle = parsed.data.handle;
      const claim = handle ? adminDb!.collection('handles').doc(handle) : null;
      const oldHandle = old.data()?.handle;
      const oldClaim = typeof oldHandle === 'string' && oldHandle !== handle
        ? await tx.get(adminDb!.collection('handles').doc(oldHandle))
        : null;
      const existing = claim ? await tx.get(claim) : null;
      if (existing?.exists && existing.data()?.uid !== identity.uid) throw new ApiError(409, 'handle_taken', 'That handle is already in use.');
      if (claim) {
        tx.set(claim, { uid: identity.uid });
        if (oldClaim?.data()?.uid === identity.uid) tx.delete(oldClaim.ref);
      }
      const existingMilestones = (oldData.milestones as Record<string, string> | undefined) || {};
      const mergedMilestones: Record<string, string> = { ...existingMilestones };
      const { milestones: submittedMilestones, ...mutableFields } = parsed.data;
      if (submittedMilestones) {
        const now = Date.now();
        for (const [id, iso] of Object.entries(submittedMilestones)) {
          const parsedMs = Date.parse(iso);
          if (!Number.isFinite(parsedMs) || parsedMs < 0 || parsedMs > now + 60_000) {
            throw new ApiError(400, 'invalid_profile', 'Check your milestone timestamp values.');
          }
          const prevMs = mergedMilestones[id] ? Date.parse(mergedMilestones[id]) : Infinity;
          if (!Number.isFinite(prevMs) || parsedMs < prevMs) mergedMilestones[id] = new Date(parsedMs).toISOString();
        }
      }
      const next = {
        ...oldData,
        ...mutableFields,
        ...(Object.keys(mergedMilestones).length ? { milestones: mergedMilestones } : {}),
        createdAt: oldData.createdAt || Date.now(),
        updatedAt: Date.now(),
        revision: Number.isSafeInteger(oldData.revision) ? oldData.revision + 1 : 1,
      };
      tx.set(ref, next, { merge: true });
      return next;
    });
    return NextResponse.json({ status: 'success', profile });
  } catch (error) { return apiFailure(error, randomUUID()); }
}
// Bounded paginated account export across both history and operations (EI-112, RE-034). Avatar/cover media are intentionally device-local (EI-113).
export async function POST(request: NextRequest) {
  try {
    checkOrigin(request);
    const identity = await authenticate(request);
    if (!adminDb) throw new ApiError(503, 'store_unavailable', 'Profile storage is unavailable.');
    const account = adminDb.collection('scanAccounts').doc(identity.uid);
    const deletedRef = adminDb.collection('deletedAccounts').doc(identity.uid);
    const exportEpoch = async () => {
      const [scanState, deleted] = await adminDb!.getAll(account, deletedRef);
      if (deleted.exists || scanState.get('deletingAt')) {
        throw new ApiError(409, 'account_deleting', 'This account is being deleted.');
      }
      if (scanState.get('clearingHistory')) {
        throw new ApiError(409, 'history_clear_pending', 'History is being cleared. Try the export again when it finishes.');
      }
      return scanState.get('historyEpoch') ?? 0;
    };
    const epoch = await exportEpoch();
    const expectedEpoch = request.nextUrl.searchParams.get('historyEpoch');
    if (expectedEpoch !== null && expectedEpoch !== String(epoch)) {
      throw new ApiError(409, 'history_changed', 'History changed. Restart the account export.');
    }
    const cursor = request.nextUrl.searchParams.get('historyCursor');
    const opsCursor = request.nextUrl.searchParams.get('operationsCursor');
    const historyDone = request.nextUrl.searchParams.get('historyDone') === 'true';
    const opsDone = request.nextUrl.searchParams.get('operationsDone') === 'true';
    if (cursor && !/^[a-f0-9]{64}$/.test(cursor)) {
      throw new ApiError(400, 'invalid_cursor', 'Invalid export cursor.');
    }
    if (opsCursor && !/^[a-f0-9]{64}$/.test(opsCursor)) {
      throw new ApiError(400, 'invalid_cursor', 'Invalid operations export cursor.');
    }
    const profile = await adminDb.collection('profiles').doc(identity.uid).get();
    let historyQuery = account.collection('history').orderBy(FieldPath.documentId()).limit(501);
    if (cursor) historyQuery = historyQuery.startAfter(cursor);
    let opsQuery = account.collection('operations').orderBy(FieldPath.documentId()).limit(501);
    if (opsCursor) opsQuery = opsQuery.startAfter(opsCursor);
    const [history, operations] = await Promise.all([
      historyDone ? Promise.resolve(null) : historyQuery.get(),
      opsDone ? Promise.resolve(null) : opsQuery.get(),
    ]);
    if (await exportEpoch() !== epoch) {
      throw new ApiError(409, 'history_changed', 'History changed. Restart the account export.');
    }
    const historySlice = history ? history.docs.slice(0, 500) : [];
    const operationsSlice = operations ? operations.docs.slice(0, 500) : [];
    const nextHistoryCursor = history && history.size > 500 ? historySlice[historySlice.length - 1].id : null;
    const nextOperationsCursor = operations && operations.size > 500 ? operationsSlice[operationsSlice.length - 1].id : null;
    const exportData = {
      profile: profile.data() || {},
      history: historySlice.map(d => ({ id: d.id, ...d.data() })),
      operations: operationsSlice.map(d => ({ id: d.id, ...d.data() })),
      nextHistoryCursor,
      nextOperationsCursor,
      historyEpoch: epoch,
      historyDone: nextHistoryCursor === null,
      operationsDone: nextOperationsCursor === null,
      truncated: Boolean(nextHistoryCursor || nextOperationsCursor),
      mediaStoragePolicy: 'local_device_only',
      retentionPolicy: 'Completed scans remain until deleted; operations replay records retain 24h TTL.',
      exportedAt: new Date().toISOString(),
      version: 2,
    };
    return NextResponse.json(exportData, { headers: { 'Cache-Control': 'no-store', 'Content-Disposition': `attachment; filename="eatinformed-export-${Date.now()}.json"` } });
  } catch (error) { return apiFailure(error, randomUUID()); }
}
// Durable resumable account deletion endpoint (EI-112, RE-035, UF-027, UF-028, AUD-004):
// recent-auth enforcement, atomic deletedAccounts/{uid} marker, handle & collection cleanup before Auth disable/delete,
// plus cryptographic deletion receipt allowing deterministic resume if interrupted after Auth disable.
export async function DELETE(request: NextRequest) {
  try {
    checkOrigin(request);
    if (!adminDb || !adminAuth) throw new ApiError(503, 'store_unavailable', 'Account deletion unavailable.');
    const receiptUid = request.headers.get('x-deletion-uid')?.trim() || null;
    const deletionReceipt = request.headers.get('x-deletion-receipt')?.trim() || null;
    let identity: AuthenticatedIdentity | null = null;
    if (!(receiptUid && deletionReceipt)) {
      identity = await authenticateWithAuthTime(request);
      if (receiptUid && identity.uid !== receiptUid) {
        throw new ApiError(403, 'deletion_owner_mismatch', 'The authenticated account has changed.');
      }
    }
    const result = await executeProfileDeletion({
      db: adminDb,
      auth: adminAuth,
      identity,
      receiptUid,
      deletionReceipt,
      initialReceipt: identity ? request.headers.get('x-deletion-key') : null,
    });
    if (result.status === 'pending') {
      const resp = NextResponse.json(
        {
          status: 'error',
          code: 'deletion_incomplete',
          retryDisposition: 'same_key',
          deletionPending: true,
          uid: result.uid,
          ...(result.deletionReceipt ? { deletionReceipt: result.deletionReceipt } : {}),
          stages: result.stages,
          error: result.error || 'Account deletion was interrupted. Retry to finish.',
        },
        { status: 503, headers: { 'Cache-Control': 'no-store' } },
      );
      if (identity) resp.cookies.set('session', '', { httpOnly: true, secure: process.env.NODE_ENV === 'production', sameSite: 'lax', path: '/', maxAge: 0 });
      return resp;
    }
    const response = NextResponse.json({ status: 'success', uid: result.uid, stages: result.stages }, { headers: { 'Cache-Control': 'no-store' } });
    if (identity) response.cookies.set('session', '', { httpOnly: true, secure: process.env.NODE_ENV === 'production', sameSite: 'lax', path: '/', maxAge: 0 });
    return response;
  } catch (error) { return apiFailure(error, randomUUID()); }
}
