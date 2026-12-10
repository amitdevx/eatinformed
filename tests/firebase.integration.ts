import test from 'node:test';
import assert from 'node:assert/strict';
import { randomUUID } from 'node:crypto';
import { execFileSync } from 'node:child_process';
import sharp from 'sharp';
import { DocumentReference } from 'firebase-admin/firestore';
import { NextRequest } from 'next/server';
import { deleteApp, initializeApp } from 'firebase/app';
import {
  connectAuthEmulator, EmailAuthProvider, getAuth, linkWithCredential,
  signInAnonymously, signInWithEmailAndPassword, signOut,
} from 'firebase/auth';
import { adminAuth, adminDb } from '../src/lib/firebase-admin';
import { authenticate } from '../src/lib/request';
import { ScanStore } from '../src/lib/quota';
import { createScanHandler } from '../src/lib/scan-service';
import { createEnrichHandler } from '../src/lib/scan-enrich-service';
import { ProductAnalysisOutputSchema } from '../src/ai/flows/product-analysis-types';
import { POST as authPost, GET as authGet } from '../src/app/api/auth/[...action]/route';
import { GET as historyGet, DELETE as historyDelete } from '../src/app/api/history/route';
import { GET as profileGet, PATCH as profilePatch, PUT as profilePut, POST as profileExport, DELETE as profileDelete } from '../src/app/api/profile/route';
import { GET as scanGet } from '../src/app/api/scan/route';
import { ApiError } from '../src/lib/api-error';
import { executeProfileDeletion } from '../src/lib/account-deletion';
import { consumeGoogleAuthChallenge, issueGoogleAuthChallenge } from '../src/lib/google-auth-challenges';
import { ensureGoogleProfile } from '../src/lib/google-profile';
import { DEFAULT_GOOGLE_WEB_CLIENT_ID } from '../src/lib/google-auth';
if (!process.env.FIRESTORE_EMULATOR_HOST || !process.env.FIREBASE_AUTH_EMULATOR_HOST || !process.env.GCLOUD_PROJECT?.startsWith('demo-')) throw new Error('Integration tests require isolated demo emulators.');
process.env.BRIDGE_ENCRYPTION_KEY ??= 'integration-test-bridge-key-with-32-bytes';
const origin = 'http://localhost';
test('Firestore deny-all rules reject direct client reads and writes', async () => {
  const project = process.env.GCLOUD_PROJECT!;
  const base = `http://${process.env.FIRESTORE_EMULATOR_HOST}/v1/projects/${project}/databases/(default)/documents/profiles/rules-test`;
  const read = await fetch(base);
  assert.equal(read.status, 403, await read.text());
  const write = await fetch(`${base}?updateMask.fieldPaths=name`, {
    method: 'PATCH',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ fields: { name: { stringValue: 'unauthorized' } } }),
  });
  assert.equal(write.status, 403, await write.text());
});
test('history cursors survive deletion of the cursor record and stop at the last page', async () => {
  const guest = await login();
  const history = adminDb!.collection('scanAccounts').doc(guest.user.uid).collection('history');
  const batch = adminDb!.batch();
  for (let i = 0; i < 101; i++) {
    const id = i.toString().padStart(64, '0');
    batch.set(history.doc(id), { id, timestamp: 1_800_000_000_000 - i, productName: `Product ${i}` });
  }
  await batch.commit();
  const first = await historyGet(req('/api/history', guest.token, undefined, 'GET'));
  const page = await first.json();
  assert.equal(page.items.length, 100);
  assert.ok(page.nextCursor);
  await history.doc(page.items[99].id).delete();
  const second = await historyGet(req(`/api/history?cursor=${encodeURIComponent(page.nextCursor)}`, guest.token, undefined, 'GET'));
  assert.equal(second.status, 200);
  assert.equal((await second.json()).items.length, 1);
});
test('a history cursor issued before bulk deletion cannot page through new history', async () => {
  const guest = await login();
  const account = adminDb!.collection('scanAccounts').doc(guest.user.uid);
  const history = account.collection('history');
  await history.doc('a'.repeat(64)).set({ timestamp: 20 });
  await history.doc('b'.repeat(64)).set({ timestamp: 10 });
  const first = await historyGet(req('/api/history?limit=1', guest.token, undefined, 'GET'));
  const page = await first.json();
  assert.equal(first.status, 200);
  assert.ok(page.nextCursor);

  const clear = await historyDelete(req('/api/history?all=true', guest.token, undefined, 'DELETE'));
  assert.equal(clear.status, 200);
  await history.doc('c'.repeat(64)).set({ timestamp: 30 });

  const stale = await historyGet(req(`/api/history?cursor=${encodeURIComponent(page.nextCursor)}`, guest.token, undefined, 'GET'));
  assert.equal(stale.status, 409);
  assert.equal((await stale.json()).code, 'history_changed');
  const refreshed = await historyGet(req('/api/history?limit=1', guest.token, undefined, 'GET'));
  assert.equal(refreshed.status, 200);
  assert.equal((await refreshed.json()).items[0].timestamp, 30);
});

function req(path: string, token?: string, body?: unknown, method = 'POST', extra: Record<string,string> = {}) {
  return new NextRequest(origin + path, { method, headers: { ...(token ? { authorization: `Bearer ${token}` } : {}), ...(body ? { 'content-type': 'application/json' } : {}), ...extra }, ...(body ? { body: JSON.stringify(body) } : {}) });
}
async function login(member = false) {
  const result = await authPost(req('/api/auth/mobile', undefined, member ? { type: 'signUp', email: `${randomUUID()}@example.test`, password: 'test-password-123' } : { type: 'guest' }, 'POST', { 'x-real-ip': `integration-${randomUUID()}` }), { params: Promise.resolve({ action: ['mobile'] }) });
  assert.equal(result.status, 200, JSON.stringify(await result.clone().json()));
  return await result.json();
}
test('guest creation requests are atomically rate-limited per client address', async () => {
  const address = `integration-${randomUUID()}`;
  const responses = await Promise.all(
    Array.from({ length: 6 }, () => authPost(
      req('/api/auth/mobile', undefined, { type: 'guest' }, 'POST', { 'x-real-ip': address }),
      { params: Promise.resolve({ action: ['mobile'] }) },
    )),
  );
  assert.equal(responses.filter(response => response.status === 200).length, 5);
  const limited = responses.find(response => response.status === 429);
  assert.ok(limited);
  assert.equal((await limited.json()).code, 'too_many_requests');
});
function alter(token: string, patch: Record<string, unknown>) {
  const parts = token.split('.');
  parts[1] = Buffer.from(JSON.stringify({ ...JSON.parse(Buffer.from(parts[1], 'base64url').toString()), ...patch })).toString('base64url');
  return parts.join('.');
}
test('HTTP-success provider conflicts and incomplete sessions never become verified login', async () => {
  const originalFetch = globalThis.fetch;
  try {
    for (const [provider, status, code] of [
      [{ needConfirmation: true }, 409, 'account_exists'],
      [{ errorMessage: 'FEDERATED_USER_ID_ALREADY_LINKED' }, 409, 'account_exists'],
      [{ mfaPendingCredential: 'test-only' }, 409, 'additional_verification_required'],
      [{}, 502, 'invalid_provider_response'],
    ] as const) {
      globalThis.fetch = async () => new Response(JSON.stringify(provider), { status: 200 });
      const response = await authPost(req('/api/auth/mobile', undefined, { type: 'refresh', refreshToken: 'test-only' }), { params: Promise.resolve({ action: ['mobile'] }) });
      assert.equal(response.status, status);
      const body = await response.json();
      assert.equal(body.code, code);
      assert.equal(body.token, undefined);
    }
  } finally {
    globalThis.fetch = originalFetch;
  }
});
for (const conflict of [{ errorMessage: 'FEDERATED_USER_ID_ALREADY_LINKED' }, { needConfirmation: true }, { error: { message: 'EMAIL_EXISTS : credential conflict' } }]) {
test(`Google link conflict ${JSON.stringify(conflict)} signs into the verified existing account without moving guest data`, async () => {
  const guest = await login();
  const member = await login(true);
  await adminDb!.collection('profiles').doc(guest.user.uid).set({ allergens: ['Milk'] });
  const nonce = await issueGoogleAuthChallenge(adminDb!, { uid: guest.user.uid, isGuest: true });
  const googleToken = [
    { alg: 'RS256', typ: 'JWT' },
    { aud: DEFAULT_GOOGLE_WEB_CLIENT_ID, iss: 'https://accounts.google.com', sub: 'test-google', exp: Math.floor(Date.now() / 1000) + 3600, nonce },
  ].map(value => Buffer.from(JSON.stringify(value)).toString('base64url')).join('.') + '.test-signature';
  const originalFetch = globalThis.fetch;
  const payloads: Record<string, unknown>[] = [];
  try {
    globalThis.fetch = async (url, init) => {
      if (!String(url).includes('accounts:signInWithIdp')) return originalFetch(url, init);
      payloads.push(JSON.parse(String(init?.body)));
      return new Response(JSON.stringify(payloads.length === 1
        ? conflict
        : { idToken: member.token, refreshToken: member.refreshToken, expiresIn: '3600' }), { status: 200 });
    };
    const response = await authPost(req('/api/auth/mobile', guest.token, { type: 'google', idToken: googleToken, nonce }), { params: Promise.resolve({ action: ['mobile'] }) });
    assert.equal(response.status, 200);
    assert.equal((await response.json()).user.uid, member.user.uid);
    assert.equal(payloads.length, 2);
    assert.equal(payloads[0].idToken, guest.token);
    assert.equal(payloads[1].idToken, undefined);
    assert.equal(payloads[1].postBody, payloads[0].postBody);
    assert.deepEqual((await adminDb!.collection('profiles').doc(guest.user.uid).get()).data()?.allergens, ['Milk']);
  } finally {
    globalThis.fetch = originalFetch;
  }
});
}

test('Google nonce challenges are identity-bound, expire, and can only be consumed once', async () => {
  const guest = await login();
  const member = await login(true);
  const nonce = await issueGoogleAuthChallenge(adminDb!, { uid: guest.user.uid, isGuest: true });
  await assert.rejects(
    consumeGoogleAuthChallenge(adminDb!, nonce, { uid: member.user.uid, isGuest: false }),
    { code: 'challenge_identity_mismatch' },
  );
  await consumeGoogleAuthChallenge(adminDb!, nonce, { uid: guest.user.uid, isGuest: true });
  await assert.rejects(
    consumeGoogleAuthChallenge(adminDb!, nonce, { uid: guest.user.uid, isGuest: true }),
    { code: 'invalid_nonce' },
  );

  const expired = await issueGoogleAuthChallenge(adminDb!, null, null, 1000);
  await assert.rejects(consumeGoogleAuthChallenge(adminDb!, expired, null, 301001), { code: 'invalid_nonce' });
  const unbound = await issueGoogleAuthChallenge(adminDb!, null);
  await assert.rejects(consumeGoogleAuthChallenge(adminDb!, unbound, { uid: guest.user.uid, isGuest: true }), { code: 'challenge_identity_mismatch' });
  await consumeGoogleAuthChallenge(adminDb!, unbound, null);
});

test('Google challenge rate limit is atomic across concurrent requests and client scoped', async () => {
  const clientKey = `integration-${randomUUID()}`;
  const attempts = await Promise.allSettled(
    Array.from({ length: 12 }, () => issueGoogleAuthChallenge(adminDb!, null, clientKey)),
  );
  assert.equal(attempts.filter(result => result.status === 'fulfilled').length, 10);
  assert.equal(
    attempts.filter(result => result.status === 'rejected' && (result.reason as { code?: string }).code === 'too_many_challenges').length,
    2,
  );
  const otherClientChallenge = await issueGoogleAuthChallenge(adminDb!, null, `${clientKey}-other`);
  assert.match(otherClientChallenge, /^[a-f0-9]{64}$/);
});
test('mobile challenge endpoint returns a no-store nonce bound to the authenticated guest', async () => {
  const guest = await login();
  const member = await login(true);
  const response = await authPost(
    req('/api/auth/challenge', guest.token, {}),
    { params: Promise.resolve({ action: ['challenge'] }) },
  );
  assert.equal(response.status, 200);
  assert.equal(response.headers.get('cache-control'), 'no-store');
  const { nonce } = await response.json();
  assert.match(nonce, /^[a-f0-9]{64}$/);
  await assert.rejects(
    consumeGoogleAuthChallenge(adminDb!, nonce, { uid: member.user.uid, isGuest: false }),
    { code: 'challenge_identity_mismatch' },
  );
  await consumeGoogleAuthChallenge(adminDb!, nonce, { uid: guest.user.uid, isGuest: true });
});
test('Google profile claims a collision-safe normalized handle and preserves profile data', async () => {
  const uid = `google-${randomUUID()}`;
  const collision = 'ada';
  await adminDb!.collection('handles').doc(collision).set({ uid: 'another-user' });
  await adminDb!.collection('profiles').doc(uid).set({ allergens: ['Milk'], customPhoto: 'kept' });
  const [first, concurrent] = await Promise.all([
    ensureGoogleProfile(adminDb!, uid, 'Ada@example.test', 'Ada Brown'),
    ensureGoogleProfile(adminDb!, uid, 'Ada@example.test', 'Ada Brown'),
  ]);
  assert.equal(first.handle, `ada_${uid.slice(0, 6)}`);
  assert.equal(concurrent.handle, first.handle);
  assert.equal(first.name, 'Ada Brown');
  assert.deepEqual(first.allergens, ['Milk']);
  assert.equal(first.customPhoto, 'kept');
  assert.equal((await adminDb!.collection('handles').doc(first.handle).get()).data()?.uid, uid);
  assert.equal((await adminDb!.collection('handles').doc(collision).get()).data()?.uid, 'another-user');
});
test('Firebase identities, invalid/expired/wrong-project tokens, disabled account and distinct session cookies', async () => {
  const guest = await login(), member = await login(true);
  assert.deepEqual(await authenticate(req('/api/scan', guest.token)), { uid: guest.user.uid, isGuest: true });
  assert.equal((await authenticate(req('/api/scan', member.token))).isGuest, false);
  for (const token of ['', 'guest_forged', 'test_member', alter(member.token, { exp: 1 }), alter(member.token, { aud: 'another-project' })]) await assert.rejects(authenticate(req('/api/scan', token || ' ')), { status: 401 });
  const session = await adminAuth!.createSessionCookie(member.token, { expiresIn: 86400000 });
  assert.equal((await authenticate(req('/api/scan', undefined, undefined, 'GET', { cookie: `session=${session}` }))).uid, member.user.uid);
  await assert.rejects(authenticate(req('/api/scan', session)), { status: 401 });
  await assert.rejects(authenticate(req('/api/scan', undefined, undefined, 'GET', { cookie: `session=${member.token}` })), { status: 401 });
  await adminAuth!.updateUser(member.user.uid, { disabled: true });
  await assert.rejects(authenticate(req('/api/scan', member.token)), { status: 401 });
  await assert.rejects(authenticate(req('/api/scan', undefined, undefined, 'GET', { cookie: `session=${session}` })), { status: 401 });
});
test('revoked tokens are rejected and refresh preserves guest UID', async () => {
  const guest = await login();
  const refreshed = await authPost(req('/api/auth/mobile', undefined, { type: 'refresh', refreshToken: guest.refreshToken }), { params: Promise.resolve({ action: ['mobile'] }) });
  assert.equal((await refreshed.json()).user.uid, guest.user.uid);
  await adminAuth!.updateUser(guest.user.uid, { tokensValidAfterTime: new Date(Date.now() + 10000).toISOString() } as any);
  await adminAuth!.revokeRefreshTokens(guest.user.uid);
  const oldAuth = alter(guest.token, { auth_time: 1 });
  await assert.rejects(authenticate(req('/api/scan', oldAuth)), { status: 401 });
});
test('real Firestore admission admits exactly one concurrent final slot across store instances', async () => {
  const guest = await login(), identity = { uid: guest.user.uid, isGuest: true };
  const first = new ScanStore(adminDb!), second = new ScanStore(adminDb!);
  for (let i=0; i<3; i++) assert.equal((await first.reserve(identity, randomUUID(), 'image')).status, 202);
  const results = await Promise.all(Array.from({length:8}, (_,i) => (i%2 ? first : second).reserve(identity, randomUUID(), 'image')));
  assert.equal(results.filter(r => r.status === 202).length, 1);
  assert.equal((await new ScanStore(adminDb!).inspect(identity)).remaining, 0);
  assert.equal(execFileSync(process.execPath, ['--import', 'tsx', 'tests/helpers/inspect-quota.ts', identity.uid], { encoding: 'utf8', env: process.env }).trim(), '0');
});
test('route validation, headers, idempotency, persistence, deletion and account isolation', async () => {
  const guest = await login(), other = await login();
  let calls = 0;
  // Deterministic fixture models extracted evidence, not live AI accuracy.
  const fixture = ProductAnalysisOutputSchema.parse({ status: 'success', productName: 'Test oats label', ingredients: ['oats'], nutrition: { rawText: 'Energy 150 kcal per serving', nutrients: [{ nutrient: 'Energy', perServing: '150 kcal' }] } });
  const handler = createScanHandler(async () => { calls++; return fixture; });
  const jpeg = await sharp({create:{width:64,height:64,channels:3,background:'white'}}).jpeg().toBuffer();
  const image = `data:image/jpeg;base64,${jpeg.toString('base64')}`;
  const key = randomUUID(), headers = { 'idempotency-key': key, 'x-eatinformed-client': 'test' };
  const invalid = await handler(req('/api/scan', guest.token, { image: 'invalid' }, 'POST', { 'idempotency-key': randomUUID() }));
  // Malformed URI/MIME rejects before debiting customer scan credits (RE-010).
  assert.equal(invalid.status, 415); assert.equal((await new ScanStore(adminDb!).inspect({uid:guest.user.uid,isGuest:true})).remaining,4);
  const first = await handler(req('/api/scan',guest.token,{image},'POST',headers));
  assert.equal(first.status,200); const data=await first.json(); assert.equal(data.rating,null);
  const replay=await handler(req('/api/scan',guest.token,{image},'POST',headers));
  assert.equal((await replay.json()).idempotentReplay,true); assert.equal(calls,1);
  const ownerHistory=await historyGet(req('/api/history',guest.token,undefined,'GET'));
  assert.equal((await ownerHistory.json()).totalScans,1);
  const otherHistory=await historyGet(req('/api/history',other.token,undefined,'GET')); assert.equal((await otherHistory.json()).items.length,0);
  assert.equal((await historyDelete(req(`/api/history?id=${data.scanId}`,other.token,undefined,'DELETE'))).status,404);
  assert.equal((await historyDelete(req(`/api/history?id=${data.scanId}`,guest.token,undefined,'DELETE'))).status,200);
  assert.equal((await historyDelete(req(`/api/history?id=${data.scanId}`,guest.token,undefined,'DELETE'))).status,200);
  assert.equal((await handler(req('/api/scan',guest.token,{image},'POST',headers))).status,410);
  const another = await handler(req('/api/scan', guest.token, { image }, 'POST', { 'idempotency-key': randomUUID() }));
  assert.equal(another.status, 200);
  assert.equal((await historyDelete(req('/api/history?all=true', guest.token, undefined, 'DELETE'))).status, 200);
  assert.deepEqual((await (await historyGet(req('/api/history', guest.token, undefined, 'GET'))).json()).items, []);
  assert.equal((await handler(req('/api/scan',guest.token,{image},'POST',{...headers,origin:'https://attacker.test'}))).status,403);
});
test('payload-bound pending keys, exact failure accounting, rolling time and account upgrade',async()=>{
  const identity={uid:randomUUID(),isGuest:true}; let now=10_000_000; const store=new ScanStore(adminDb!,()=>now);
  const key=randomUUID(); await store.reserve(identity,key,'a');
  await assert.rejects(store.reserve(identity,key,'b'),{code:'idempotency_conflict'});
  await assert.rejects(store.reserve(identity,key,'a'),{code:'scan_in_progress'});
  const failed = await store.finish(identity,key,{status:'error',code:'provider_unavailable',error:'Provider unavailable'},503);
  assert.equal(failed.operationState, 'complete');
  assert.equal(failed.retryDisposition, 'new_attempt');
  assert.equal(failed.quota.remaining, 4);
  const failedReplay = await store.reserve(identity,key,'a');
  assert.equal(failedReplay.status,503);
  assert.equal(failedReplay.replay.operationState, 'complete');
  // Customer credit refunded on 503 failure, while internal attempt event remains recorded (RE-009).
  assert.equal((await store.inspect(identity)).remaining,4);
  assert.equal((await store.inspectAttempts(identity)).remaining,11);
  const okKey = randomUUID();
  await store.reserve(identity, okKey, 'img-ok');
  await store.finish(identity, okKey, { status: 'success', productName: 'Beans', ingredients: ['Beans'] }, 200);
  assert.equal((await store.inspect(identity)).remaining,3);
  assert.equal((await store.inspect({...identity,isGuest:false})).remaining,49);
  now+=7200000; assert.equal((await store.inspect(identity)).remaining,4);
});
test('provider error remains 503, never unreadable; profile handles enforce ownership', async()=>{
  const guest=await login(); const jpeg=await sharp({create:{width:32,height:32,channels:3,background:'white'}}).jpeg().toBuffer();
  const response=await createScanHandler(async()=>{throw new ApiError(503,'provider_authentication','Service unavailable');})(req('/api/scan',guest.token,{image:`data:image/jpeg;base64,${jpeg.toString('base64')}`},'POST',{'idempotency-key':randomUUID()}));
  assert.equal(response.status,503); assert.equal((await response.json()).code,'provider_authentication');
  const other=await login(),handle='h'+randomUUID().replaceAll('-','').slice(0,12);
  assert.equal((await profilePatch(req('/api/profile',guest.token,{handle},'PATCH'))).status,200);
  assert.equal((await profilePatch(req('/api/profile',other.token,{handle},'PATCH'))).status,409);
  assert.equal((await profilePatch(req('/api/profile',other.token,{uid:guest.user.uid,name:'intruder'},'PATCH'))).status,400);
});

test('profile read failure finalizes the reserved attempt without calling AI', async (t) => {
  const guest = await login();
  const key = randomUUID();
  const originalGet = DocumentReference.prototype.get;
  t.mock.method(DocumentReference.prototype, 'get', function(this: DocumentReference) {
    if (this.path === `profiles/${guest.user.uid}`) {
      return Promise.reject(new ApiError(503, 'profile_unavailable', 'Profile unavailable.'));
    }
    return originalGet.call(this);
  });
  let calls = 0;
  const handler = createScanHandler(async () => {
    calls++;
    return ProductAnalysisOutputSchema.parse({ status: 'success', ingredients: ['Oats'] });
  });
  const jpeg = await sharp({ create: { width: 16, height: 16, channels: 3, background: 'white' } }).jpeg().toBuffer();
  const validDataUri = `data:image/jpeg;base64,${jpeg.toString('base64')}`;
  const headers = { 'idempotency-key': key };
  const first = await handler(req('/api/scan', guest.token, { image: validDataUri }, 'POST', headers));
  assert.equal(first.status, 503);
  assert.equal((await first.json()).operationState, 'complete');
  const replay = await handler(req('/api/scan', guest.token, { image: validDataUri }, 'POST', headers));
  assert.equal(replay.status, 503);
  assert.equal((await replay.json()).idempotentReplay, true);
  assert.equal(calls, 0);
});

test('profile update never removes a handle claim owned by another account', async () => {
  const account = await login();
  const legacyHandle = `old_${randomUUID().replaceAll('-', '').slice(0, 10)}`;
  const nextHandle = `new_${randomUUID().replaceAll('-', '').slice(0, 10)}`;
  await adminDb!.collection('profiles').doc(account.user.uid).set({ handle: legacyHandle });
  await adminDb!.collection('handles').doc(legacyHandle).set({ uid: 'different-account' });

  const response = await profilePatch(req('/api/profile', account.token, { handle: nextHandle }, 'PATCH'));

  assert.equal(response.status, 200);
  assert.equal((await adminDb!.collection('handles').doc(legacyHandle).get()).data()?.uid, 'different-account');
  assert.equal((await adminDb!.collection('handles').doc(nextHandle).get()).data()?.uid, account.user.uid);
});

test('profile PATCH returns the full canonical profile after a partial update', async () => {
  const account = await login();
  const profileRef = adminDb!.collection('profiles').doc(account.user.uid);
  await profileRef.set({ name: 'Canonical User', handle: `user_${randomUUID().replaceAll('-', '').slice(0, 10)}`, allergens: ['Milk'] });
  const response = await profilePatch(req('/api/profile', account.token, { allergens: [' Peanuts ', 'peanuts', 'Soy'] }, 'PATCH'));
  const body = await response.json();

  assert.equal(response.status, 200);
  assert.equal(body.profile.name, 'Canonical User');
  assert.equal(body.profile.handle, (await profileRef.get()).data()?.handle);
  assert.deepEqual(body.profile.allergens, ['Peanuts', 'Soy']);
  assert.equal(body.profile.revision, 1);
});

test('Firebase email linking preserves the guest UID, profile and history across sign-in', async () => {
  const name = randomUUID();
  const app = initializeApp({ apiKey: 'demo-key', projectId: process.env.GCLOUD_PROJECT }, name);
  const auth = getAuth(app);
  connectAuthEmulator(auth, `http://${process.env.FIREBASE_AUTH_EMULATOR_HOST}`, { disableWarnings: true });
  try {
    const guest = (await signInAnonymously(auth)).user;
    const uid = guest.uid;
    const scanId = 'a'.repeat(64);
    await adminDb!.collection('profiles').doc(uid).set({ name: 'Guest profile' });
    await adminDb!.collection('scanAccounts').doc(uid).collection('history').doc(scanId).set({
      id: scanId, timestamp: Date.now(), productName: 'Guest scan',
    });

    const email = `${name}@example.test`;
    const password = 'test-password-123';
    const linked = await linkWithCredential(guest, EmailAuthProvider.credential(email, password));
    assert.equal(linked.user.uid, uid);
    await signOut(auth);

    const member = (await signInWithEmailAndPassword(auth, email, password)).user;
    assert.equal(member.uid, uid);
    const token = await member.getIdToken();
    const profile = await profileGet(req('/api/profile', token, undefined, 'GET'));
    const history = await historyGet(req('/api/history', token, undefined, 'GET'));
    assert.equal(profile.status, 200);
    assert.equal(history.status, 200);
    assert.deepEqual(await profile.json(), { uid, isGuest: false, profile: { name: 'Guest profile' } });
    assert.equal((await history.json()).items[0].id, scanId);
  } finally {
    await deleteApp(app);
  }
});

test('account export and deletion cover the canonical per-account scan collections', async () => {
  const account = await login(true);
  const uid = account.user.uid;
  const id = 'a'.repeat(64);
  const profile = adminDb!.collection('profiles').doc(uid);
  const scans = adminDb!.collection('scanAccounts').doc(uid);
  await profile.set({ name: 'Export User', handle: 'export_user', allergens: ['Milk'] });
  await adminDb!.collection('handles').doc('export_user').set({ uid });
  await scans.set({ totalScans: 1, events: [{ id, at: Date.now() }] });
  await scans.collection('history').doc(id).set({ id, productName: 'Oats', data: { ingredients: ['oats'] } });
  await scans.collection('operations').doc(id).set({ hash: 'image-hash', state: 'complete', response: { ingredients: ['oats'] } });

  const exported = await profileExport(req('/api/profile', account.token, {}, 'POST'));
  assert.equal(exported.status, 200);
  const data = await exported.json();
  assert.equal(data.profile.name, 'Export User');
  assert.equal(data.history.length, 1);
  assert.equal(data.operations.length, 1);

  const deleted = await profileDelete(req('/api/profile', account.token, undefined, 'DELETE'));
  assert.equal(deleted.status, 200);
  assert.equal((await profile.get()).exists, false);
  assert.equal((await scans.get()).exists, false);
  assert.equal((await scans.collection('history').doc(id).get()).exists, false);
  assert.equal((await scans.collection('operations').doc(id).get()).exists, false);
  assert.equal((await adminDb!.collection('handles').doc('export_user').get()).exists, false);
  await assert.rejects(adminAuth!.getUser(uid));
});

test('crashed scans settle as interrupted without a second provider execution or quota charge', async () => {
  const identity = { uid: randomUUID(), isGuest: true };
  let now = 10_000_000;
  const store = new ScanStore(adminDb!, () => now);
  const key = randomUUID();
  assert.equal((await store.reserve(identity, key, 'image')).status, 202);
  now += 120000;
  const replay = await store.reserve(identity, key, 'image');
  assert.equal(replay.status, 504);
  assert.equal(replay.replay.code, 'scan_interrupted');
  assert.equal(replay.replay.operationState, 'complete');
  assert.equal(replay.quota.remaining, 4);
  assert.equal((await store.inspectAttempts(identity)).remaining, 11);
  assert.equal((await store.reserve(identity, key, 'image')).status, 504);
  await assert.rejects(store.finish(identity, key, { status: 'success' }, 200), { code: 'operation_completed' });
});

test('web account can sign in on mobile while the browser session stays signed in', async () => {
  const email = `${randomUUID()}@example.test`, password = 'test-password-123';
  const signup = await authPost(req('/api/auth/mobile', undefined, { type: 'signUp', email, password }), { params: Promise.resolve({ action: ['mobile'] }) });
  assert.equal(signup.status, 200);
  const account = await signup.json();
  const browserSession = await adminAuth!.createSessionCookie(account.token, { expiresIn: 86400000 });
  const signin = await authPost(req('/api/auth/mobile', undefined, { type: 'signIn', email, password }, 'POST', { cookie: `session=${browserSession}` }), { params: Promise.resolve({ action: ['mobile'] }) });
  assert.equal(signin.status, 200);
  assert.equal((await signin.json()).user.uid, account.user.uid);
  const duplicate = await authPost(req('/api/auth/mobile', undefined, { type: 'signUp', email, password }), { params: Promise.resolve({ action: ['mobile'] }) });
  assert.equal(duplicate.status, 409);
  assert.equal((await duplicate.json()).code, 'account_exists');
  assert.equal((await authenticate(req('/api/scan', undefined, undefined, 'GET', { cookie: `session=${browserSession}` }))).uid, account.user.uid);
});

test('browser-to-app exchange uses the same UID and is verifier-protected and single-use', async () => {
  const { createHash } = await import('node:crypto');
  const account = await login(true), verifier = randomUUID() + randomUUID();
  const challenge = createHash('sha256').update(verifier).digest('hex');
  const context = { params: Promise.resolve({ action: ['bridge'] }) };
  const created = await authPost(req('/api/auth/bridge', undefined, { mode: 'create', idToken: account.token, refreshToken: account.refreshToken, challenge }), context);
  assert.equal(created.status, 200);
  const { code } = await created.json();
  const stored = await adminDb!.collection('authExchanges').doc(code).get();
  assert.notEqual(stored.data()?.refreshToken, account.refreshToken);
  const wrong = await authPost(req('/api/auth/bridge', undefined, { mode: 'exchange', code, verifier: 'x'.repeat(64) }), context);
  assert.equal(wrong.status, 401);
  const exchanged = await authPost(req('/api/auth/bridge', undefined, { mode: 'exchange', code, verifier }), context);
  assert.equal(exchanged.status, 200);
  assert.equal((await exchanged.json()).user.uid, account.user.uid);
  assert.equal((await authPost(req('/api/auth/bridge', undefined, { mode: 'exchange', code, verifier }), context)).status, 401);

  const other = await login(true), mismatchVerifier = randomUUID() + randomUUID();
  const mismatchChallenge = createHash('sha256').update(mismatchVerifier).digest('hex');
  const mismatchCreated = await authPost(req('/api/auth/bridge', undefined, {
    mode: 'create', idToken: account.token, refreshToken: other.refreshToken, challenge: mismatchChallenge,
  }), context);
  const mismatchCode = (await mismatchCreated.json()).code;
  const mismatch = await authPost(req('/api/auth/bridge', undefined, {
    mode: 'exchange', code: mismatchCode, verifier: mismatchVerifier,
  }), context);
  assert.equal(mismatch.status, 401);
});

test('lifetimeScans and cloud milestones survive history deletion', async () => {
  const account = await login(true);
  const uid = account.user.uid;
  const store = new ScanStore(adminDb!);
  for (let i = 0; i < 5; i++) {
    const key = `lifetime-${uid}-${i}-${randomUUID()}`;
    const res = await store.reserve({ uid, isGuest: false }, key, `hash-${i}`);
    assert.equal(res.status, 202);
    const done = await store.finish({ uid, isGuest: false }, key, {
      status: 'success',
      productName: `Product ${i}`,
      brand: 'Test Brand',
      rating: 4,
      novaGroup: 1,
      ingredients: ['Oats'],
      warnings: [],
    }, 200);
    assert.equal(done.lifetimeScans, i + 1);
  }
  const firstPage = await (await historyGet(req('/api/history', account.token, undefined, 'GET'))).json();
  assert.equal(firstPage.totalScans, 5);
  assert.equal(firstPage.lifetimeScans, 5);
  const del = await historyDelete(req(`/api/history?id=${firstPage.items[0].id}`, account.token, undefined, 'DELETE'));
  assert.equal(del.status, 200);
  const afterDel = await (await historyGet(req('/api/history', account.token, undefined, 'GET'))).json();
  assert.equal(afterDel.totalScans, 4);
  assert.equal(afterDel.lifetimeScans, 5);
  const profile = (await adminDb!.collection('profiles').doc(uid).get()).data();
  assert.ok(profile?.milestones?.first_scan);
  assert.ok(profile?.milestones?.label_master);
});

test('concurrent PUT /api/profile calls initialize handle once without overwriting profile', async () => {
  const account = await login(true);
  const [first, second] = await Promise.all([
    profilePut(req('/api/profile', account.token, { name: 'Concurrent User', email: 'concurrent@example.com' }, 'PUT')),
    profilePut(req('/api/profile', account.token, { name: 'Other Tab Name', email: 'concurrent@example.com' }, 'PUT')),
  ]);
  assert.equal(first.status, 200);
  assert.equal(second.status, 200);
  const firstJson = await first.json();
  const secondJson = await second.json();
  assert.ok(firstJson.profile?.handle);
  assert.equal(secondJson.profile?.handle, firstJson.profile?.handle);
  assert.equal(secondJson.profile?.name, firstJson.profile?.name);
});

test('ensureGoogleProfile rechecks existing handle ownership and repairs stale claim (EI-108)', async () => {
  const uid = `handle-recheck-${randomUUID()}`;
  const otherUid = `other-${randomUUID()}`;
  await adminDb!.collection('profiles').doc(uid).set({ name: 'Existing User', handle: 'stolen_handle' });
  await adminDb!.collection('handles').doc('stolen_handle').set({ uid: otherUid });
  const repaired = await ensureGoogleProfile(adminDb!, uid, 'recheck@example.com', 'Existing User');
  assert.notEqual(repaired.handle, 'stolen_handle');
  const claim = (await adminDb!.collection('handles').doc(repaired.handle as string).get()).data();
  assert.equal(claim?.uid, uid);
});

test('operations store canonical pointer instead of duplicating 200 payload, and stale pending reconciles (EI-117, EI-118)', async () => {
  const account = await login(true);
  const uid = account.user.uid;
  const clock = { now: 1_760_000_000_000 };
  const store = new ScanStore(adminDb!, () => clock.now);

  const key = `dedupe-${randomUUID()}`;
  const res = await store.reserve({ uid, isGuest: false }, key, 'hash-dedupe');
  assert.equal(res.status, 202);
  await store.finish({ uid, isGuest: false }, key, {
    status: 'success', productName: 'Yogurt', brand: 'Farm', rating: 4.5, novaGroup: 1,
    ingredients: ['Milk'], warnings: [],
  }, 200);
  const opDoc = (await adminDb!.collection('scanAccounts').doc(uid).collection('operations').doc(res.id).get()).data();
  assert.equal(opDoc?.response, undefined);
  assert.equal(opDoc?.historyId, res.id);
  const replay = await store.reserve({ uid, isGuest: false }, key, 'hash-dedupe');
  assert.equal(replay.status, 200);
  assert.equal(replay.replay?.productName, 'Yogurt');

  const staleKey = `stale-${randomUUID()}`;
  const staleRes = await store.reserve({ uid, isGuest: false }, staleKey, 'hash-stale');
  assert.equal(staleRes.status, 202);
  // Simulate abandoned pending op older than 120s settled by GET /api/history without same-key replay.
  await adminDb!.collection('scanAccounts').doc(uid).collection('operations').doc(staleRes.id).update({
    createdAt: Date.now() - 180_000,
  });
  const histResp = await historyGet(req('/api/history', account.token, undefined, 'GET'));
  assert.equal(histResp.status, 200);
  const settled = (await adminDb!.collection('scanAccounts').doc(uid).collection('operations').doc(staleRes.id).get()).data();
  assert.equal(settled?.state, 'complete');
  assert.equal(settled?.status, 504);
  assert.equal(settled?.response?.code, 'scan_interrupted');
  // Settled interrupted pending lease refunds the reserved customer credit (RE-009).
  assert.equal((await store.inspect({ uid, isGuest: false })).remaining, 49);
});

test('two 504 failures + one 200 consume 1 customer credit and 3 internal attempts; rejected attempts throttle without charging credits (RE-009, RE-010)', async () => {
  const member = await login(true);
  const uid = member.user.uid;
  const store = new ScanStore(adminDb!);
  const jpeg = await sharp({ create: { width: 24, height: 24, channels: 3, background: 'white' } }).jpeg().toBuffer();
  const validImage = `data:image/jpeg;base64,${jpeg.toString('base64')}`;
  let callIndex = 0;
  const handler = createScanHandler(async () => {
    callIndex++;
    if (callIndex <= 2) throw new ApiError(504, 'upstream_timeout', 'Food analysis timed out.');
    return ProductAnalysisOutputSchema.parse({
      status: 'success',
      productName: 'Almond Breeze',
      ingredients: ['Almonds', 'Soy lecithin', 'Carrageenan'],
      allergenEvidence: { containsStatements: ['CONTAINS: ALMONDS AND SOY.'], mayContainStatements: [], status: 'readable' },
    });
  });

  const k1 = `timeout-1-${randomUUID()}`;
  const r1 = await handler(req('/api/scan', member.token, { image: validImage }, 'POST', { 'idempotency-key': k1 }));
  assert.equal(r1.status, 504);
  assert.equal((await r1.json()).quota.remaining, 50);

  const replay1 = await handler(req('/api/scan', member.token, { image: validImage }, 'POST', { 'idempotency-key': k1 }));
  assert.equal(replay1.status, 504);
  assert.equal((await store.inspect({ uid, isGuest: false })).remaining, 50);

  const k2 = `timeout-2-${randomUUID()}`;
  const r2 = await handler(req('/api/scan', member.token, { image: validImage }, 'POST', { 'idempotency-key': k2 }));
  assert.equal(r2.status, 504);
  assert.equal((await store.inspect({ uid, isGuest: false })).remaining, 50);

  const k3 = `success-3-${randomUUID()}`;
  const r3 = await handler(req('/api/scan', member.token, { image: validImage }, 'POST', { 'idempotency-key': k3 }));
  assert.equal(r3.status, 200);
  const body3 = await r3.json();
  assert.equal(body3.quota.remaining, 49);
  assert.equal(body3.lifetimeScans, 1);
  assert.equal((await store.inspectAttempts({ uid, isGuest: false })).remaining, 97);

  // Server derives additive_detective milestone on ingredient/additive match (RE-021).
  const profileSnap = await adminDb!.collection('profiles').doc(uid).get();
  assert.ok(typeof profileSnap.data()?.milestones?.first_scan === 'string');
  assert.ok(typeof profileSnap.data()?.milestones?.additive_detective === 'string');

  // Exhausting guest attempt budget with malformed strings keeps customer credits intact (4/4) and triggers 429 before Sharp.
  const guest = await login(false);
  for (let i = 0; i < 12; i++) {
    const bad = await handler(req('/api/scan', guest.token, { image: 'not-a-uri' }, 'POST', { 'idempotency-key': `bad-${i}-${randomUUID()}` }));
    assert.equal(bad.status, 415);
  }
  const throttled = await handler(req('/api/scan', guest.token, { image: 'not-a-uri' }, 'POST', { 'idempotency-key': `bad-13-${randomUUID()}` }));
  assert.equal(throttled.status, 429);
  const throttledJson = await throttled.json();
  assert.equal(throttledJson.code, 'attempt_throttled');
  assert.equal(throttledJson.quota.limit, 4);
  assert.equal(throttledJson.quota.remaining, 4);
  assert.equal(throttledJson.attemptThrottle.blocked, true);
  assert.equal((await store.inspect({ uid: guest.user.uid, isGuest: true })).remaining, 4);

  // R3-006: GET /api/scan?quota=true reports customerQuota (4/4) AND attemptThrottle.blocked = true.
  const quotaGetResp = await scanGet(req('/api/scan?quota=true', guest.token, undefined, 'GET'));
  assert.equal(quotaGetResp.status, 200);
  const quotaGetJson = await quotaGetResp.json();
  assert.equal(quotaGetJson.quota.limit, 4);
  assert.equal(quotaGetJson.quota.remaining, 4);
  assert.equal(quotaGetJson.attemptThrottle.blocked, true);
});

test('deletion tombstone blocks concurrent writers, auth status reports capabilities, and logout can revoke (EI-104, EI-107, EI-112)', async () => {
  const statusResp = await authGet(req('/api/auth/status', undefined, undefined, 'GET'), { params: Promise.resolve({ action: ['status'] }) });
  assert.equal(statusResp.status, 200);
  const statusJson = await statusResp.json();
  assert.equal(statusJson.capabilities?.auth, true);
  assert.equal(statusJson.capabilities?.legacyBridge, true);

  const account = await login(true);
  const uid = account.user.uid;
  await adminDb!.collection('profiles').doc(uid).set({ name: 'Deleting User', deletingAt: Date.now() }, { merge: true });
  await adminDb!.collection('scanAccounts').doc(uid).set({ deletingAt: Date.now() }, { merge: true });

  const blockedPatch = await profilePatch(req('/api/profile', account.token, { name: 'Race' }, 'PATCH'));
  assert.equal(blockedPatch.status, 409);
  const store = new ScanStore(adminDb!);
  await assert.rejects(
    () => store.reserve({ uid, isGuest: false }, `race-${randomUUID()}`, 'hash-race'),
    (err: unknown) => err instanceof ApiError && err.code === 'account_deleting',
  );

  const delResp = await profileDelete(req('/api/profile', account.token, undefined, 'DELETE'));
  assert.equal(delResp.status, 200);
  await assert.rejects(() => adminAuth!.getUser(uid));

  const logoutAccount = await login(true);
  const logoutResp = await authPost(
    req('/api/auth/logout', logoutAccount.token, { revokeAll: true }, 'POST'),
    { params: Promise.resolve({ action: ['logout'] }) },
  );
  assert.equal(logoutResp.status, 200);
  assert.equal((await logoutResp.json()).revokedTokens, true);
});

test('GET /api/history?view=summary returns lightweight records without nested payloads (EI-133)', async () => {
  const account = await login(true);
  const store = new ScanStore(adminDb!);
  const key = `summary-${randomUUID()}`;
  await store.reserve({ uid: account.user.uid, isGuest: false }, key, 'hash-summary');
  await store.finish({ uid: account.user.uid, isGuest: false }, key, {
    status: 'success',
    productName: 'Oat Milk',
    brand: 'GrainCo',
    rating: 4,
    novaGroup: 3,
    ingredients: ['Water', 'Oats'],
    warnings: [],
  }, 200);
  const resp = await historyGet(req('/api/history?view=summary', account.token, undefined, 'GET'));
  assert.equal(resp.status, 200);
  const json = await resp.json();
  assert.equal(json.items.length, 1);
  assert.equal(json.items[0].productName, 'Oat Milk');
  assert.equal(json.items[0].ingredientCount, 2);
  assert.equal(json.items[0].isSummary, true);
  assert.equal(json.items[0].data, undefined);

  // RE-030: Single detail fetch by scan ID returns complete record.
  const detailResp = await historyGet(req(`/api/history?id=${json.items[0].id}`, account.token, undefined, 'GET'));
  assert.equal(detailResp.status, 200);
  assert.deepEqual((await detailResp.json()).item.ingredients, ['Water', 'Oats']);

  // RE-033: History GET stays available if stale reconciliation throws; DELETE stays idempotent after op TTL expires.
  await historyDelete(req(`/api/history?id=${json.items[0].id}`, account.token, undefined, 'DELETE'));
  await adminDb!.collection('scanAccounts').doc(account.user.uid).collection('operations').doc(json.items[0].id).delete();
  const repeatAfterTtl = await historyDelete(req(`/api/history?id=${json.items[0].id}`, account.token, undefined, 'DELETE'));
  assert.equal(repeatAfterTtl.status, 200);
});

test('POST /api/profile export accepts both historyCursor and operationsCursor (RE-034)', async () => {
  const member = await login(true);
  const res = await profileExport(
    req('/api/profile', member.token, { historyCursor: null, operationsCursor: null }, 'POST'),
  );
  assert.equal(res.status, 200);
  const body = await res.json();
  assert.equal(body.version, 2);
  assert.ok('nextHistoryCursor' in body);
  assert.ok('nextOperationsCursor' in body);
});

test('PATCH rejects forged verified milestones, PUT ignores mismatched email, and DELETE durable tombstone blocks resurrection (RE-025, RE-035, RE-036)', async () => {
  const member = await login(true);
  const uid = member.user.uid;
  const authRecord = await adminAuth!.getUser(uid);
  const realLocalPrefix = (authRecord.email || '').split('@')[0].replace(/[^a-z0-9_]/g, '').slice(0, 12);

  // RE-025: Forged scan/additive milestones or future welcome timestamps are rejected with 400.
  const forged = await profilePatch(req('/api/profile', member.token, {
    milestones: { first_scan: new Date().toISOString() },
  }, 'PATCH'));
  assert.equal(forged.status, 400);
  const futureWelcome = await profilePatch(req('/api/profile', member.token, {
    milestones: { welcome: new Date(Date.now() + 3_600_000).toISOString() },
  }, 'PATCH'));
  assert.equal(futureWelcome.status, 400);
  const okWelcome = await profilePatch(req('/api/profile', member.token, {
    milestones: { welcome: new Date(Date.now() - 1000).toISOString() },
  }, 'PATCH'));
  assert.equal(okWelcome.status, 200);

  // RE-036: PUT ignores client-submitted email and derives handle strictly from verified claim email.
  const putResp = await profilePut(req('/api/profile', member.token, {
    name: 'Real User',
    email: 'spoofed_attacker@evil.test',
  }, 'PUT'));
  assert.equal(putResp.status, 200);
  const putBody = await putResp.json();
  assert.ok(String(putBody.profile?.handle || '').startsWith(realLocalPrefix.slice(0, 6)));
  assert.ok(!String(putBody.profile?.handle || '').includes('spoofed'));

  // RE-035: After DELETE /api/profile, durable deletedAccounts/{uid} blocks resurrection even after profile doc is removed.
  const delResp = await profileDelete(req('/api/profile', member.token, undefined, 'DELETE'));
  assert.equal(delResp.status, 200);
  assert.equal((await adminDb!.collection('deletedAccounts').doc(uid).get()).exists, true);
  await assert.rejects(
    () => ensureGoogleProfile(adminDb!, uid, authRecord.email || '', 'Zombie'),
    (err: unknown) => err instanceof ApiError && err.code === 'account_deleting',
  );
  await assert.rejects(
    () => new ScanStore(adminDb!).reserve({ uid, isGuest: false }, `post-del-${randomUUID()}`, 'hash-post-del'),
    (err: unknown) => err instanceof ApiError && err.code === 'account_deleting',
  );
});

test('R3-003/007/009/015: milestones returned on scan+replay, corrupt image refunds credit, history summary computes canonical hasAdditives', async () => {
  const member = await login(true);
  const uid = member.user.uid;
  const jpeg = await sharp({ create: { width: 24, height: 24, channels: 3, background: 'white' } }).jpeg().toBuffer();
  const validImage = `data:image/jpeg;base64,${jpeg.toString('base64')}`;
  const corruptImage = `data:image/jpeg;base64,${Buffer.from('not-real-jpeg-bytes').toString('base64')}`;

  const handler = createScanHandler(async () =>
    ProductAnalysisOutputSchema.parse({
      status: 'success',
      productName: 'INS 320 Snack',
      ingredients: ['Wheat Flour', 'Antioxidant (INS 320)'],
      allergenEvidence: { containsStatements: ['Contains: Wheat'], mayContainStatements: [], status: 'readable' },
    }),
  );

  // Corrupt JPEG after reservation increments attempt quota, keeps customer credits at 50.
  const corruptResp = await handler(req('/api/scan', member.token, { image: corruptImage }, 'POST', { 'idempotency-key': `corrupt-${randomUUID()}` }));
  assert.equal(corruptResp.status, 400);
  const quotaAfterCorrupt = await (await scanGet(req('/api/scan?quota=true', member.token, undefined, 'GET'))).json();
  assert.equal(quotaAfterCorrupt.quota.remaining, 50);
  assert.equal(quotaAfterCorrupt.attemptThrottle.remaining, 99);

  // Completed scan returns authoritative milestones + canonical additives; replay agrees.
  const scanKey = `ins320-${randomUUID()}`;
  const okResp = await handler(req('/api/scan', member.token, { image: validImage }, 'POST', { 'idempotency-key': scanKey }));
  assert.equal(okResp.status, 200);
  const okJson = await okResp.json();
  assert.ok(okJson.milestones?.first_scan);
  assert.ok(okJson.milestones?.additive_detective);
  assert.deepEqual(okJson.additives, ['Butylated Hydroxyanisole (BHA)']);
  assert.equal(okJson.hasAdditives, true);

  const replayResp = await handler(req('/api/scan', member.token, { image: validImage }, 'POST', { 'idempotency-key': scanKey }));
  assert.equal(replayResp.status, 200);
  const replayJson = await replayResp.json();
  assert.equal(replayJson.milestones?.additive_detective, okJson.milestones?.additive_detective);

  // History summary reports hasAdditives: true for INS 320 scan, and null for legacy record without ingredients/hasAdditives.
  await adminDb!.collection('scanAccounts').doc(uid).collection('history').doc('a'.repeat(64)).set({
    id: 'a'.repeat(64),
    timestamp: Date.now() - 10_000,
    schemaVersion: 1,
    data: { status: 'success', productName: 'Legacy Minimal', brand: '' },
  });
  const summaryResp = await historyGet(req('/api/history?view=summary', member.token, undefined, 'GET'));
  assert.equal(summaryResp.status, 200);
  const summaryItems = (await summaryResp.json()).items as Array<Record<string, unknown>>;
  const insItem = summaryItems.find(i => i.productName === 'INS 320 Snack');
  const legacyItem = summaryItems.find(i => i.productName === 'Legacy Minimal');
  assert.equal(insItem?.hasAdditives, true);
  assert.equal(legacyItem?.hasAdditives, null);
});

test('LI-11: multi-panel enrichment merges atomically, preserves conflicts, replays cleanly, and isolates owners', async () => {
  const owner = await login(true);
  const attacker = await login(true);
  const jpeg = await sharp({ create: { width: 24, height: 24, channels: 3, background: 'white' } }).jpeg().toBuffer();
  const validImage = `data:image/jpeg;base64,${jpeg.toString('base64')}`;

  const scanHandler = createScanHandler(async () =>
    ProductAnalysisOutputSchema.parse({
      status: 'partial',
      productName: 'Oat Cereal',
      ingredients: ['Rolled oats (100%)'],
      allergenEvidence: { containsStatements: ['Contains: Oats'], mayContainStatements: [], status: 'readable' },
      rawExtraction: {
        coverage: { ingredients: 'readable', nutrition: 'not_seen', allergens: 'readable', identity: 'readable', pack: 'not_seen', metadata: 'not_seen' },
        ingredientsRaw: 'Rolled oats (100%)',
        ingredientsBasisRaw: 'product',
        ingredientsBasisText: 'by final product mass',
      },
    }),
  );

  const initKey = `enrich-init-${randomUUID()}`;
  const initResp = await scanHandler(req('/api/scan', owner.token, { image: validImage }, 'POST', { 'idempotency-key': initKey }));
  assert.equal(initResp.status, 200);
  const initJson = await initResp.json();
  const baseScanId = String(initJson.scanId);
  assert.equal(initJson.labelDetails?.completeness?.missingNutritionPanel, true);
  assert.equal(initJson.totalScans, 1);

  const enrichHandler = createEnrichHandler(async () =>
    ProductAnalysisOutputSchema.parse({
      status: 'partial',
      productName: 'Oat-Cereal',
      rawExtraction: {
        coverage: { ingredients: 'not_seen', nutrition: 'readable', allergens: 'not_seen', identity: 'readable', pack: 'readable', metadata: 'not_seen' },
        pack: { netQuantityRaw: '200 g', drainedQuantityRaw: null, unitCountRaw: null, multipackUnitQuantityRaw: null, servingsPerContainerRaw: '5' },
        servingDefinitions: [{ id: 's1', raw: '40 g', householdMeasureRaw: null, countRaw: null, unitRaw: null, metricRaw: '40 g', servingsPerContainerRaw: '5', prepState: 'as_sold', source: null }],
        nutritionTables: [
          {
            id: 't1',
            state: 'as_sold',
            columns: [{ id: 'c1', rawHeader: 'Per 100 g', basis: 'per100g', kind: 'amount' }],
            rows: [{ id: 'r1', name: 'Energy', unitRaw: 'kcal', cells: { c1: '420 kcal' } }],
          },
        ],
      },
    }),
  );

  // Cross-account enrichment attempt fails 404 and refunds attacker credit.
  const attackResp = await enrichHandler(
    req('/api/scan/enrich', attacker.token, { baseScanId, panelType: 'nutrition', image: validImage }, 'POST', { 'idempotency-key': `atk-${randomUUID()}` }),
  );
  assert.equal(attackResp.status, 404);
  const attackerQuota = await (await scanGet(req('/api/scan?quota=true', attacker.token, undefined, 'GET'))).json();
  assert.equal(attackerQuota.quota.remaining, 50);

  // Owner enrichment consumes 1 credit, bumps revision to 2, records name conflict, preserves single history record.
  const enrichKey = `enrich-nut-${randomUUID()}`;
  const enrichResp = await enrichHandler(
    req('/api/scan/enrich', owner.token, { baseScanId, panelType: 'nutrition', image: validImage }, 'POST', { 'idempotency-key': enrichKey }),
  );
  assert.equal(enrichResp.status, 200);
  const enrichJson = await enrichResp.json();
  assert.equal(enrichJson.scanId, baseScanId);
  assert.equal(enrichJson.revision, 2);
  assert.equal(enrichJson.labelDetails?.sourcePanels?.length, 2);
  assert.equal(enrichJson.labelDetails?.completeness?.missingNutritionPanel, false);
  assert.ok(enrichJson.labelDetails?.multiPanelConflicts?.some((c: { field: string }) => c.field === 'productName'));
  assert.equal(enrichJson.totalScans, 1);

  // Same-key replay returns exact revision without double charging
  const replayResp = await enrichHandler(
    req('/api/scan/enrich', owner.token, { baseScanId, panelType: 'nutrition', image: validImage }, 'POST', { 'idempotency-key': enrichKey }),
  );
  assert.equal(replayResp.status, 200);
  const ownerQuota = await (await scanGet(req('/api/scan?quota=true', owner.token, undefined, 'GET'))).json();
  assert.equal(ownerQuota.quota.remaining, 48);

  const histDocs = await adminDb!.collection('scanAccounts').doc(owner.user.uid).collection('history').get();
  assert.equal(histDocs.size, 1);
});

test('UF-021/UF-022/AUD-005/D7-023: bulk history clear bumps historyEpoch, creates tombstones, fences in-flight scans, and exposes revision/epoch summary', async () => {
  const user = await login(true);
  const jpeg = await sharp({ create: { width: 24, height: 24, channels: 3, background: 'white' } }).jpeg().toBuffer();
  const validImage = `data:image/jpeg;base64,${jpeg.toString('base64')}`;

  const scanHandler = createScanHandler(async () =>
    ProductAnalysisOutputSchema.parse({
      status: 'success',
      productName: 'Bulk Clear Oats',
      ingredients: ['Oats'],
      allergenEvidence: { containsStatements: [], mayContainStatements: [], status: 'readable' },
    }),
  );

  // 1. Complete a scan before bulk clear.
  const k1 = `bulk-1-${randomUUID()}`;
  const r1 = await scanHandler(req('/api/scan', user.token, { image: validImage }, 'POST', { 'idempotency-key': k1 }));
  assert.equal(r1.status, 200);
  const j1 = await r1.json();

  // Check summary includes revision & historyEpoch
  const summaryResp = await historyGet(req('/api/history?view=summary&limit=25', user.token, undefined, 'GET'));
  assert.equal(summaryResp.status, 200);
  const summaryJson = await summaryResp.json();
  assert.equal(typeof summaryJson.historyEpoch, 'number');
  assert.equal(summaryJson.items[0].revision, 1);

  // 2. Simulate pre-clear ScanStore reservation racing a bulk delete.
  const store = new ScanStore(adminDb!);
  const inflightKey = `inflight-${randomUUID()}`;
  const memberIdentity = { uid: user.user.uid, isGuest: false };
  const reserveRes = await store.reserve(memberIdentity, inflightKey, 'dummy-hash');
  assert.equal(reserveRes.status, 202);

  // Bulk delete all history
  const bulkResp = await historyDelete(req('/api/history?all=true', user.token, undefined, 'DELETE'));
  assert.equal(bulkResp.status, 200);
  const bulkJson = await bulkResp.json();
  assert.equal(bulkJson.totalScans, 0);
  assert.ok(bulkJson.historyEpoch > summaryJson.historyEpoch);

  // DeletedHistory tombstone exists for j1.scanId
  const tombstone = await adminDb!
    .collection('scanAccounts')
    .doc(user.user.uid)
    .collection('deletedHistory')
    .doc(j1.scanId)
    .get();
  assert.equal(tombstone.exists, true);

  // Replaying pre-clear key k1 returns 410 scan_deleted (never recreates).
  const staleReplay = await scanHandler(req('/api/scan', user.token, { image: validImage }, 'POST', { 'idempotency-key': k1 }));
  assert.equal(staleReplay.status, 410);

  // Completing pre-clear reserved operation fences write (`history_cleared_during_scan`) and refunds credit!
  const fenced = await store.finish(
    memberIdentity,
    inflightKey,
    {
      status: 'success',
      scanId: `${inflightKey}-scan`.padEnd(64, '0').slice(0, 64),
      timestamp: Date.now(),
      productName: 'Race Item',
      ingredients: ['Oats'],
    },
    200,
  );
  assert.equal((fenced as { code?: string }).code, 'history_cleared_during_scan');
  assert.equal(typeof profileGet, 'function');

  // Post-clear scan still works cleanly!
  const k2 = `bulk-post-${randomUUID()}`;
  const r2 = await scanHandler(req('/api/scan', user.token, { image: validImage }, 'POST', { 'idempotency-key': k2 }));
  assert.equal(r2.status, 200);
});

test('Member deletion expires the browser session cookie and remote guest deletion completes', async () => {
  // Fresh member can delete their account & triggers deletedAccounts marker + auth removal.
  const member = await login(true);
  await profilePatch(req('/api/profile', member.token, { name: 'Delete Me', handle: `del_${randomUUID().slice(0, 8)}` }, 'PATCH'));

  const loginResponse = await authPost(req('/api/auth/login', undefined, { idToken: member.token }), {
    params: Promise.resolve({ action: ['login'] }),
  });
  assert.equal(loginResponse.status, 200);
  const session = loginResponse.cookies.get('session');
  assert.ok(session?.value);
  const delResp = await profileDelete(req('/api/profile', undefined, undefined, 'DELETE', {
    cookie: `session=${session.value}`,
  }));
  assert.equal(delResp.status, 200);
  assert.equal(delResp.cookies.get('session')?.maxAge, 0);
  assert.equal(delResp.cookies.get('session')?.path, '/');
  assert.equal(delResp.headers.get('cache-control'), 'no-store');
  const staleCookie = { cookie: `session=${session.value}` };
  const profileAfterDeletion = await profileGet(req('/api/profile', undefined, undefined, 'GET', staleCookie));
  assert.equal(profileAfterDeletion.status, 401);
  const historyAfterDeletion = await historyGet(req('/api/history', undefined, undefined, 'GET', staleCookie));
  assert.equal(historyAfterDeletion.status, 401);
  const delJson = await delResp.json();
  assert.equal(delJson.uid, member.user.uid);

  const marker = await adminDb!.collection('deletedAccounts').doc(member.user.uid).get();
  assert.equal(marker.exists, true);
  assert.equal(marker.data()?.status, 'complete');

  // Guest account deletion is also supported cleanly (AUD-008).
  const guest = await login(false);
  const guestDel = await profileDelete(req('/api/profile', guest.token, undefined, 'DELETE'));
  assert.equal(guestDel.status, 200);
});

test('A persisted deletion key resumes cleanup after Auth is disabled and replays completion', async () => {
  const member = await login(true);
  const uid = member.user.uid;
  const receipt = randomUUID().replaceAll('-', '');
  const options = { db: adminDb!, auth: adminAuth!, initialReceipt: receipt };
  const identity = { uid, isGuest: false, authTime: Math.floor(Date.now() / 1000) };

  await assert.rejects(
    executeProfileDeletion({ ...options, identity: { ...identity, authTime: identity.authTime - 601 } }),
    (error: unknown) => error instanceof ApiError && error.code === 'recent_login_required',
  );
  const mismatch = await profileDelete(req('/api/profile', member.token, undefined, 'DELETE', {
    'x-deletion-uid': 'different-owner',
    'x-deletion-key': receipt,
  }));
  assert.equal(mismatch.status, 403);

  const interrupted = await executeProfileDeletion({
    ...options,
    identity,
    hooks: { onBeforeAuthDelete: () => { throw new Error('Injected interruption'); } },
  });
  assert.equal(interrupted.status, 'pending');
  assert.equal((await adminAuth!.getUser(uid)).disabled, true);

  const otherAccount = await login(false);
  const otherSession = await adminAuth!.createSessionCookie(otherAccount.token, { expiresIn: 86400000 });
  const sendReceipt = (key: string) => profileDelete(req('/api/profile', undefined, undefined, 'DELETE', {
    'x-deletion-uid': uid,
    'x-deletion-receipt': key,
    cookie: `session=${otherSession}`,
  }));
  assert.equal((await sendReceipt(randomUUID())).status, 401);
  for (let i = 0; i < 2; i++) {
    const resumed = await sendReceipt(receipt);
    assert.equal(resumed.status, 200);
    assert.equal(resumed.headers.has('set-cookie'), false);
    assert.equal((await resumed.json()).uid, uid);
  }
  assert.equal((await adminAuth!.verifySessionCookie(otherSession, true)).uid, otherAccount.user.uid);
  await assert.rejects(adminAuth!.getUser(uid), { code: 'auth/user-not-found' });
  await assert.rejects(
    new ScanStore(adminDb!).recordRejectedAttempt(identity, 'late-invalid-upload'),
    (error: unknown) => error instanceof ApiError && error.code === 'account_deleting',
  );
  assert.equal((await adminDb!.collection('scanAccounts').doc(uid).get()).exists, false);
});

test('Deletion marker commit failure leaves the account active and allows authenticated retry', async () => {
  const member = await login(true);
  const uid = member.user.uid;
  const receipt = randomUUID().replaceAll('-', '');
  const identity = { uid, isGuest: false, authTime: Math.floor(Date.now() / 1000) };
  const profile = adminDb!.collection('profiles').doc(uid);
  const scanAccount = adminDb!.collection('scanAccounts').doc(uid);
  const marker = adminDb!.collection('deletedAccounts').doc(uid);
  await profile.set({ name: 'Member' });
  await scanAccount.set({ lifetimeScans: 1 });

  await assert.rejects(executeProfileDeletion({
    db: adminDb!,
    auth: adminAuth!,
    identity,
    initialReceipt: receipt,
    hooks: { onBeforeMarkerCommit: () => { throw new Error('Injected marker write failure'); } },
  }), /Injected marker write failure/);
  assert.equal((await marker.get()).exists, false);
  assert.deepEqual((await profile.get()).data(), { name: 'Member' });
  assert.deepEqual((await scanAccount.get()).data(), { lifetimeScans: 1 });
  assert.equal((await adminAuth!.getUser(uid)).disabled, false);
  assert.equal((await profileGet(req('/api/profile', member.token, undefined, 'GET'))).status, 200);

  const receiptOnly = await profileDelete(req('/api/profile', undefined, undefined, 'DELETE', {
    'x-deletion-uid': uid,
    'x-deletion-receipt': receipt,
  }));
  assert.equal(receiptOnly.status, 401);
  assert.equal((await receiptOnly.json()).code, 'invalid_deletion_receipt');

  const retry = await profileDelete(req('/api/profile', member.token, undefined, 'DELETE', {
    'x-deletion-uid': uid,
    'x-deletion-key': receipt,
  }));
  assert.equal(retry.status, 200);
  assert.equal((await retry.json()).uid, uid);
  assert.equal((await marker.get()).get('status'), 'complete');
  assert.equal((await profile.get()).exists, false);
  assert.equal((await scanAccount.get()).exists, false);
  await assert.rejects(adminAuth!.getUser(uid), { code: 'auth/user-not-found' });
});

for (const [stage, phase] of Object.entries({
  onBeforeHandleClear: 'before releasing the handle',
  onBeforeCollectionsClear: 'before clearing account collections',
  onBeforeProfileRemove: 'before removing the profile',
  onBeforeAuthDisable: 'before disabling authentication',
  onAfterAuthDelete: 'after deleting the Auth user but before recording completion',
})) {
  test(`Account deletion resumes if interrupted ${phase}`, async () => {
    const member = await login(true);
    const uid = member.user.uid;
    const handle = `del_${randomUUID().slice(0, 8)}`;
    const receipt = randomUUID().replaceAll('-', '');
    const profile = adminDb!.collection('profiles').doc(uid);
    const scanAccount = adminDb!.collection('scanAccounts').doc(uid);
    const marker = adminDb!.collection('deletedAccounts').doc(uid);
    const claim = adminDb!.collection('handles').doc(handle);
    assert.equal((await profilePatch(req('/api/profile', member.token, { name: 'Delete Me', handle }, 'PATCH'))).status, 200);
    await scanAccount.collection('history').doc('fixture').set({ timestamp: Date.now() });

    const interrupted = await executeProfileDeletion({
      db: adminDb!,
      auth: adminAuth!,
      identity: { uid, isGuest: false, authTime: Math.floor(Date.now() / 1000) },
      initialReceipt: receipt,
      hooks: { [stage]: () => { throw new Error('Injected interruption'); } },
    });
    assert.equal(interrupted.status, 'pending');
    assert.equal((await marker.get()).get('status'), 'pending');
    const profileUpdate = await profilePatch(req('/api/profile', member.token, { name: 'New Name' }, 'PATCH'));
    if (stage === 'onAfterAuthDelete') {
      await assert.rejects(adminAuth!.getUser(uid), { code: 'auth/user-not-found' });
      assert.equal(profileUpdate.status, 401);
    } else {
      assert.equal(profileUpdate.status, 409);
    }

    const resumed = await profileDelete(req('/api/profile', undefined, undefined, 'DELETE', {
      'x-deletion-uid': uid,
      'x-deletion-receipt': receipt,
    }));
    assert.equal(resumed.status, 200);
    assert.equal((await marker.get()).get('status'), 'complete');
    assert.equal((await profile.get()).exists, false);
    assert.equal((await claim.get()).exists, false);
    assert.equal((await scanAccount.collection('history').limit(1).get()).empty, true);
    await assert.rejects(adminAuth!.getUser(uid), { code: 'auth/user-not-found' });
  });
}

test('An interrupted history clear fences reads and new scans and preserves lifetime counts on resume', async () => {
  const guest = await login(false);
  const id = 'a'.repeat(64);
  const account = adminDb!.collection('scanAccounts').doc(guest.user.uid);
  await account.set({ historyEpoch: 3, clearingHistory: true, totalScans: 0, lifetimeScans: 8 });
  await account.collection('history').doc(id).set({ id, timestamp: Date.now() });
  const history = await historyGet(req('/api/history', guest.token, undefined, 'GET'));
  assert.equal(history.status, 409);
  assert.equal((await history.json()).code, 'history_clear_pending');
  await assert.rejects(
    new ScanStore(adminDb!).reserve({ uid: guest.user.uid, isGuest: true }, 'new-scan', 'hash'),
    (error: unknown) => error instanceof ApiError && error.code === 'history_clear_pending',
  );

  const clear = await historyDelete(req('/api/history?all=true', guest.token, undefined, 'DELETE'));
  assert.equal(clear.status, 200);
  assert.equal((await clear.json()).historyEpoch, 3);
  const after = await historyGet(req('/api/history', guest.token, undefined, 'GET'));
  assert.equal(after.status, 200);
  const body = await after.json();
  assert.deepEqual(body.items, []);
  assert.equal(body.totalScans, 0);
  assert.equal(body.lifetimeScans, 8);
  const staleExport = await profileExport(req('/api/profile?historyEpoch=2', guest.token, {}, 'POST'));
  assert.equal(staleExport.status, 409);
  assert.equal((await staleExport.json()).code, 'history_changed');
});

test('UF-031: paginated /api/profile export supports historyDone and operationsDone cursors cleanly', async () => {
  const user = await login(true);
  const exportResp = await profileExport(req('/api/profile?historyDone=true&operationsDone=true', user.token, {}, 'POST'));
  assert.equal(exportResp.status, 200);
  const data = await exportResp.json();
  assert.equal(data.historyDone, true);
  assert.equal(data.operationsDone, true);
  assert.equal(data.truncated, false);
});

test('Export exhausts operation and history pages independently, then bulk clear retains quota and lifetime', async () => {
  const guest = await login(false);
  const account = adminDb!.collection('scanAccounts').doc(guest.user.uid);
  const now = Date.now();
  const events = [{ id: 'retained-usage', at: now }];
  await account.set({ totalScans: 501, lifetimeScans: 640, events });
  for (let start = 0; start < 501; start += 100) {
    const batch = adminDb!.batch();
    for (let i = start; i < Math.min(start + 100, 501); i++) {
      const id = i.toString(16).padStart(64, '0');
      batch.set(account.collection('history').doc(id), { id, timestamp: now - i });
      if (i < 499) {
        batch.set(account.collection('operations').doc(id), { status: 200, state: 'complete', historyId: id });
      }
    }
    await batch.commit();
  }

  const first = await profileExport(req('/api/profile', guest.token, {}, 'POST'));
  assert.equal(first.status, 200);
  const page = await first.json();
  assert.equal(page.history.length, 500);
  assert.equal(page.operations.length, 499);
  assert.equal(page.operationsDone, true);
  assert.equal(page.historyDone, false);
  const second = await profileExport(req(
    `/api/profile?operationsDone=true&historyEpoch=${page.historyEpoch}&historyCursor=${page.nextHistoryCursor}`,
    guest.token, {}, 'POST',
  ));
  assert.equal(second.status, 200);
  const last = await second.json();
  assert.equal(last.history.length, 1);
  assert.deepEqual(last.operations, []);
  assert.equal(last.historyDone, true);
  assert.equal(new Set([...page.history, ...last.history].map(row => row.id)).size, 501);

  const cleared = await historyDelete(req('/api/history?all=true', guest.token, undefined, 'DELETE'));
  assert.equal(cleared.status, 200);
  assert.equal((await account.collection('history').get()).empty, true);
  const after = (await account.get()).data()!;
  assert.equal(after.totalScans, 0);
  assert.equal(after.lifetimeScans, 640);
  assert.deepEqual(after.events, events);
});

test('D7-019: /api/scan/enrich quarantines mismatched panels, binds confirmConflict in requestHash, and rejects unknown fields', async () => {
  const owner = await login(true);
  const jpeg = await sharp({ create: { width: 24, height: 24, channels: 3, background: 'white' } }).jpeg().toBuffer();
  const validImage = `data:image/jpeg;base64,${jpeg.toString('base64')}`;

  const scanHandler = createScanHandler(async () =>
    ProductAnalysisOutputSchema.parse({
      status: 'partial',
      productName: 'Oat Cereal',
      ingredients: ['Rolled oats (100%)'],
      rawExtraction: {
        coverage: { ingredients: 'readable', nutrition: 'not_seen', allergens: 'not_seen', identity: 'readable', pack: 'not_seen', metadata: 'not_seen' },
        ingredientsRaw: 'Rolled oats (100%)',
        ingredientsBasisRaw: 'product',
        ingredientsBasisText: 'by final product mass',
      },
    }),
  );
  const initResp = await scanHandler(req('/api/scan', owner.token, { image: validImage }, 'POST', { 'idempotency-key': `init-${randomUUID()}` }));
  assert.equal(initResp.status, 200);
  const baseScanId = String((await initResp.json()).scanId);

  const mismatchedHandler = createEnrichHandler(async () =>
    ProductAnalysisOutputSchema.parse({
      status: 'partial',
      productName: 'Chocolate Cookie Bar',
      rawExtraction: {
        coverage: { ingredients: 'not_seen', nutrition: 'readable', allergens: 'not_seen', identity: 'readable', pack: 'readable', metadata: 'not_seen' },
        pack: { netQuantityRaw: '50 g', drainedQuantityRaw: null, unitCountRaw: null, multipackUnitQuantityRaw: null, servingsPerContainerRaw: '1' },
        servingDefinitions: [{ id: 's1', raw: '50 g', householdMeasureRaw: null, countRaw: null, unitRaw: null, metricRaw: '50 g', servingsPerContainerRaw: '1', prepState: 'as_sold', source: null }],
        nutritionTables: [{ id: 't1', state: 'as_sold', columns: [{ id: 'c1', rawHeader: 'Per 100 g', basis: 'per100g', kind: 'amount' }], rows: [{ id: 'r1', name: 'Energy', unitRaw: 'kcal', cells: { c1: '540 kcal' } }] }],
      },
    }),
  );

  // Unknown extra field still rejected by strict schema.
  const strictReject = await mismatchedHandler(
    req('/api/scan/enrich', owner.token, { baseScanId, panelType: 'nutrition', image: validImage, unexpectedField: true }, 'POST', { 'idempotency-key': `strict-${randomUUID()}` }),
  );
  assert.equal(strictReject.status, 400);
  assert.equal((await strictReject.json()).code, 'invalid_input');

  // Unconfirmed conflict quarantines values without merging.
  const qKey = `quar-${randomUUID()}`;
  const quarantinedResp = await mismatchedHandler(
    req('/api/scan/enrich', owner.token, { baseScanId, panelType: 'nutrition', image: validImage }, 'POST', { 'idempotency-key': qKey }),
  );
  assert.equal(quarantinedResp.status, 200);
  const qJson = await quarantinedResp.json();
  assert.equal(qJson.panelQuarantined, true);
  assert.equal(qJson.productName, 'Oat Cereal');
  assert.deepEqual(qJson.labelDetails.nutritionTables, []);

  // Reusing the unconfirmed idempotency key with confirmConflict=true rejects hash mismatch (409).
  const conflictKeyReuse = await mismatchedHandler(
    req('/api/scan/enrich', owner.token, { baseScanId, panelType: 'nutrition', image: validImage, confirmConflict: true }, 'POST', { 'idempotency-key': qKey }),
  );
  assert.equal(conflictKeyReuse.status, 409);

  // Legacy clients can still send the flag, but conflicting evidence stays quarantined.
  const confirmResp = await mismatchedHandler(
    req('/api/scan/enrich', owner.token, { baseScanId, panelType: 'nutrition', image: validImage, confirmConflict: true }, 'POST', { 'idempotency-key': `confirm-${randomUUID()}` }),
  );
  assert.equal(confirmResp.status, 200);
  const cJson = await confirmResp.json();
  assert.equal(cJson.panelQuarantined, true);
  assert.equal(cJson.revision, 3);
  assert.deepEqual(cJson.labelDetails.nutritionTables, []);
  assert.equal(cJson.productName, qJson.productName);
});

test('UF-006: /api/auth/mobile refresh maps upstream 502 HTML/5xx to 503 auth_provider_unavailable and INVALID_REFRESH_TOKEN to 401', async () => {
  const originalFetch = globalThis.fetch;
  try {
    let mode: 'html502' | 'revoked401' = 'html502';
    globalThis.fetch = (async (input: RequestInfo | URL, init?: RequestInit) => {
      const url = String(input);
      if (url.includes('securetoken.googleapis.com')) {
        if (mode === 'html502') {
          return new Response('<html>502 Bad Gateway</html>', { status: 502, headers: { 'content-type': 'text/html' } });
        }
        return new Response(JSON.stringify({ error: { message: 'INVALID_REFRESH_TOKEN' } }), { status: 400, headers: { 'content-type': 'application/json' } });
      }
      return originalFetch(input, init);
    }) as typeof fetch;

    const mobileCtx = { params: Promise.resolve({ action: ['mobile'] }) };
    const r502 = await authPost(req('/api/auth/mobile', undefined, { type: 'refresh', refreshToken: 'r-token-1' }, 'POST'), mobileCtx);
    assert.equal(r502.status, 503);
    assert.equal((await r502.json()).code, 'auth_provider_unavailable');

    mode = 'revoked401';
    const r401 = await authPost(req('/api/auth/mobile', undefined, { type: 'refresh', refreshToken: 'r-token-1' }, 'POST'), mobileCtx);
    assert.equal(r401.status, 401);
    assert.equal((await r401.json()).code, 'invalid_credentials');
  } finally {
    globalThis.fetch = originalFetch;
  }
});
