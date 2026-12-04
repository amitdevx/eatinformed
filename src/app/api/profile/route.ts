import { randomUUID } from 'crypto';
import { NextRequest, NextResponse } from 'next/server';
import { z } from 'zod';
import { adminDb, adminAuth } from '@/lib/firebase-admin';
import { authenticate, checkOrigin, readJson } from '@/lib/request';
import { apiFailure } from '@/lib/scan-service';
import { ApiError } from '@/lib/api-error';
export const dynamic = 'force-dynamic';
const profileSchema = z.object({
  name: z.string().trim().min(1).max(80).optional(),
  handle: z.string().regex(/^[a-z0-9_]{3,20}$/).optional(),
  allergens: z.array(z.string().trim().min(1).max(40)).max(20).optional()
    .transform(items => items?.filter((item, index) =>
      items.findIndex(candidate => candidate.toLowerCase() === item.toLowerCase()) === index,
    )),
}).strict();
export async function GET(request: NextRequest) {
  try {
    const identity = await authenticate(request);
    if (!adminDb) throw new ApiError(503, 'store_unavailable', 'Profile storage is unavailable.');
    const record = await adminDb.collection('profiles').doc(identity.uid).get();
    return NextResponse.json({ profile: record.data() || {}, uid: identity.uid, isGuest: identity.isGuest }, { headers: { 'Cache-Control': 'no-store' } });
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
      const next = {
        ...oldData,
        ...parsed.data,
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
// Account export endpoint (EI-112).
export async function POST(request: NextRequest) {
  try {
    checkOrigin(request);
    const identity = await authenticate(request);
    if (!adminDb) throw new ApiError(503, 'store_unavailable', 'Profile storage is unavailable.');
    const profile = await adminDb.collection('profiles').doc(identity.uid).get();
    const account = adminDb.collection('scanAccounts').doc(identity.uid);
    const [history, operations] = await Promise.all([
      account.collection('history').get(),
      account.collection('operations').get(),
    ]);
    const exportData = {
      profile: profile.data() || {},
      history: history.docs.map(d => ({ id: d.id, ...d.data() })),
      operations: operations.docs.map(d => ({ id: d.id, ...d.data() })),
      exportedAt: new Date().toISOString(),
      version: 1,
    };
    return NextResponse.json(exportData, { headers: { 'Content-Disposition': `attachment; filename="eatinformed-export-${Date.now()}.json"` } });
  } catch (error) { return apiFailure(error, randomUUID()); }
}
// Account deletion endpoint (EI-112).
export async function DELETE(request: NextRequest) {
  try {
    checkOrigin(request);
    const identity = await authenticate(request);
    if (!adminDb || !adminAuth) throw new ApiError(503, 'store_unavailable', 'Account deletion unavailable.');
    const profileRef = adminDb.collection('profiles').doc(identity.uid);
    const accountRef = adminDb.collection('scanAccounts').doc(identity.uid);
    const [profile, history, operations, exchanges, challenges] = await Promise.all([
      profileRef.get(),
      accountRef.collection('history').get(),
      accountRef.collection('operations').get(),
      adminDb.collection('authExchanges').where('uid', '==', identity.uid).get(),
      adminDb.collection('googleAuthChallenges').where('uid', '==', identity.uid).get(),
    ]);
    const refs = [profileRef, accountRef, ...history.docs.map(d => d.ref),
      ...operations.docs.map(d => d.ref), ...exchanges.docs.map(d => d.ref),
      ...challenges.docs.map(d => d.ref)];
    const handle = profile.data()?.handle;
    if (typeof handle === 'string') {
      const handleRef = adminDb.collection('handles').doc(handle);
      const claim = await handleRef.get();
      if (claim.data()?.uid === identity.uid) refs.push(handleRef);
    }
    // Firestore batches are limited to 500 writes; keep headroom for SDK limits.
    for (let i = 0; i < refs.length; i += 400) {
      const batch = adminDb.batch();
      refs.slice(i, i + 400).forEach(ref => batch.delete(ref));
      await batch.commit();
    }
    // Delete Firebase Auth user.
    await adminAuth.deleteUser(identity.uid);
    return NextResponse.json({ status: 'success' });
  } catch (error) { return apiFailure(error, randomUUID()); }
}
