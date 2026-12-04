import { randomUUID } from 'crypto';
import { NextRequest, NextResponse } from 'next/server';
import { FieldPath, Query } from 'firebase-admin/firestore';
import { z } from 'zod';
import { adminDb, adminAuth } from '@/lib/firebase-admin';
import { authenticate, checkOrigin, readJson } from '@/lib/request';
import { ensureGoogleProfile } from '@/lib/google-profile';
import { apiFailure } from '@/lib/scan-service';
import { ApiError } from '@/lib/api-error';
export const dynamic = 'force-dynamic';
const milestoneIdSchema = z.enum(['welcome', 'first_scan', 'additive_detective', 'label_master']);
const profileSchema = z.object({
  name: z.string().trim().min(1).max(80).optional(),
  handle: z.string().regex(/^[a-z0-9_]{3,20}$/).optional(),
  allergens: z.array(z.string().trim().min(1).max(40)).max(20).optional()
    .transform(items => items?.filter((item, index) =>
      items.findIndex(candidate => candidate.toLowerCase() === item.toLowerCase()) === index,
    )),
  milestones: z.record(milestoneIdSchema, z.string().datetime()).optional(),
}).strict();
export async function GET(request: NextRequest) {
  try {
    const identity = await authenticate(request);
    if (!adminDb) throw new ApiError(503, 'store_unavailable', 'Profile storage is unavailable.');
    const record = await adminDb.collection('profiles').doc(identity.uid).get();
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
    const displayName = parsed.data.name || parsed.data.email?.split('@')[0] || 'User';
    const profile = await ensureGoogleProfile(adminDb, identity.uid, parsed.data.email || '', displayName);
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
    const profile = await adminDb.runTransaction(async tx => {
      const old = await tx.get(ref);
      const oldData = old.data() || {};
      if (oldData.deletingAt) throw new ApiError(409, 'account_deleting', 'This account is being deleted.');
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
      if (parsed.data.milestones) {
        const now = Date.now();
        for (const [id, iso] of Object.entries(parsed.data.milestones)) {
          const parsedMs = Date.parse(iso);
          if (!Number.isFinite(parsedMs) || parsedMs < 0 || parsedMs > now + 60_000) continue;
          const prevMs = mergedMilestones[id] ? Date.parse(mergedMilestones[id]) : Infinity;
          if (!Number.isFinite(prevMs) || parsedMs < prevMs) mergedMilestones[id] = new Date(parsedMs).toISOString();
        }
      }
      const next = {
        ...oldData,
        ...parsed.data,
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
// Bounded paginated account export (EI-112). Avatar/cover media are intentionally device-local (EI-113).
export async function POST(request: NextRequest) {
  try {
    checkOrigin(request);
    const identity = await authenticate(request);
    if (!adminDb) throw new ApiError(503, 'store_unavailable', 'Profile storage is unavailable.');
    const cursor = request.nextUrl.searchParams.get('historyCursor');
    if (cursor && !/^[a-f0-9]{64}$/.test(cursor)) {
      throw new ApiError(400, 'invalid_cursor', 'Invalid export cursor.');
    }
    const profile = await adminDb.collection('profiles').doc(identity.uid).get();
    const account = adminDb.collection('scanAccounts').doc(identity.uid);
    let historyQuery = account.collection('history').orderBy(FieldPath.documentId()).limit(501);
    if (cursor) historyQuery = historyQuery.startAfter(cursor);
    const [history, operations] = await Promise.all([
      historyQuery.get(),
      account.collection('operations').orderBy(FieldPath.documentId()).limit(501).get(),
    ]);
    const historySlice = history.docs.slice(0, 500);
    const operationsSlice = operations.docs.slice(0, 500);
    const nextHistoryCursor = history.size > 500 ? historySlice[historySlice.length - 1].id : null;
    const exportData = {
      profile: profile.data() || {},
      history: historySlice.map(d => ({ id: d.id, ...d.data() })),
      operations: operationsSlice.map(d => ({ id: d.id, ...d.data() })),
      nextHistoryCursor,
      truncated: Boolean(nextHistoryCursor || operations.size > 500),
      mediaStoragePolicy: 'local_device_only',
      exportedAt: new Date().toISOString(),
      version: 1,
    };
    return NextResponse.json(exportData, { headers: { 'Content-Disposition': `attachment; filename="eatinformed-export-${Date.now()}.json"` } });
  } catch (error) { return apiFailure(error, randomUUID()); }
}
async function deleteQueryInBatches(query: Query) {
  while (true) {
    const snap = await query.limit(200).get();
    if (snap.empty) return;
    const batch = adminDb!.batch();
    snap.docs.forEach(doc => batch.delete(doc.ref));
    await batch.commit();
  }
}
// Account deletion endpoint (EI-112): tombstone first to block concurrent writers,
// then delete bounded batches so failures remain resumable, and remove Auth last.
export async function DELETE(request: NextRequest) {
  try {
    checkOrigin(request);
    const identity = await authenticate(request);
    if (!adminDb || !adminAuth) throw new ApiError(503, 'store_unavailable', 'Account deletion unavailable.');
    const profileRef = adminDb.collection('profiles').doc(identity.uid);
    const accountRef = adminDb.collection('scanAccounts').doc(identity.uid);
    const deletingAt = Date.now();
    const handle = await adminDb.runTransaction(async tx => {
      const [profileSnap] = await tx.getAll(profileRef, accountRef);
      tx.set(profileRef, { deletingAt }, { merge: true });
      tx.set(accountRef, { deletingAt }, { merge: true });
      const rawHandle = profileSnap.data()?.handle;
      return typeof rawHandle === 'string' ? rawHandle : null;
    });
    if (handle) {
      await adminDb.runTransaction(async tx => {
        const handleRef = adminDb!.collection('handles').doc(handle);
        const claim = await tx.get(handleRef);
        if (claim.exists && claim.data()?.uid === identity.uid) tx.delete(handleRef);
      });
    }
    await deleteQueryInBatches(accountRef.collection('history'));
    await deleteQueryInBatches(accountRef.collection('operations'));
    await deleteQueryInBatches(adminDb.collection('authExchanges').where('uid', '==', identity.uid));
    await deleteQueryInBatches(adminDb.collection('googleAuthChallenges').where('uid', '==', identity.uid));
    const finalBatch = adminDb.batch();
    finalBatch.delete(profileRef);
    finalBatch.delete(accountRef);
    await finalBatch.commit();
    await adminAuth.deleteUser(identity.uid).catch(err => {
      const code = err && typeof err === 'object' && 'code' in err ? String(err.code) : '';
      if (code !== 'auth/user-not-found') throw err;
    });
    return NextResponse.json({ status: 'success' });
  } catch (error) { return apiFailure(error, randomUUID()); }
}
