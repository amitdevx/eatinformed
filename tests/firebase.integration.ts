import test from 'node:test';
import assert from 'node:assert/strict';
import { randomUUID } from 'node:crypto';
import { execFileSync } from 'node:child_process';
import sharp from 'sharp';
import { NextRequest } from 'next/server';
import { adminAuth, adminDb } from '../src/lib/firebase-admin';
import { authenticate } from '../src/lib/request';
import { ScanStore } from '../src/lib/quota';
import { createScanHandler } from '../src/lib/scan-service';
import { ProductAnalysisOutputSchema } from '../src/ai/flows/product-analysis-types';
import { POST as authPost } from '../src/app/api/auth/[...action]/route';
import { GET as historyGet, DELETE as historyDelete } from '../src/app/api/history/route';
import { PATCH as profilePatch } from '../src/app/api/profile/route';
import { ApiError } from '../src/lib/api-error';
import { consumeGoogleAuthChallenge, issueGoogleAuthChallenge } from '../src/lib/google-auth-challenges';
import { ensureGoogleProfile } from '../src/lib/google-profile';
import { DEFAULT_GOOGLE_WEB_CLIENT_ID } from '../src/lib/google-auth';
if (!process.env.FIRESTORE_EMULATOR_HOST || !process.env.FIREBASE_AUTH_EMULATOR_HOST || !process.env.GCLOUD_PROJECT?.startsWith('demo-')) throw new Error('Integration tests require isolated demo emulators.');
const origin = 'http://localhost';
function req(path: string, token?: string, body?: unknown, method = 'POST', extra: Record<string,string> = {}) {
  return new NextRequest(origin + path, { method, headers: { ...(token ? { authorization: `Bearer ${token}` } : {}), ...(body ? { 'content-type': 'application/json' } : {}), ...extra }, ...(body ? { body: JSON.stringify(body) } : {}) });
}
async function login(member = false) {
  const result = await authPost(req('/api/auth/mobile', undefined, member ? { type: 'signUp', email: `${randomUUID()}@example.test`, password: 'test-password-123' } : { type: 'guest' }), { params: Promise.resolve({ action: ['mobile'] }) });
  assert.equal(result.status, 200, JSON.stringify(await result.clone().json()));
  return await result.json();
}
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

  const expired = await issueGoogleAuthChallenge(adminDb!, null, 1000);
  await assert.rejects(consumeGoogleAuthChallenge(adminDb!, expired, null, 301001), { code: 'invalid_nonce' });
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
  const invalid = await handler(req('/api/scan', guest.token, { image: 'invalid' }, 'POST', headers));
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
  assert.equal((await handler(req('/api/scan',guest.token,{image},'POST',headers))).status,410);
  assert.equal((await handler(req('/api/scan',guest.token,{image},'POST',{...headers,origin:'https://attacker.test'}))).status,403);
});
test('payload-bound pending keys, exact failure accounting, rolling time and account upgrade',async()=>{
  const identity={uid:randomUUID(),isGuest:true}; let now=10_000_000; const store=new ScanStore(adminDb!,()=>now);
  const key=randomUUID(); await store.reserve(identity,key,'a');
  await assert.rejects(store.reserve(identity,key,'b'),{code:'idempotency_conflict'});
  await assert.rejects(store.reserve(identity,key,'a'),{code:'scan_in_progress'});
  await store.finish(identity,key,{status:'error',error:'Provider unavailable'},503);
  assert.equal((await store.reserve(identity,key,'a')).status,503);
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
  assert.equal(replay.quota.remaining, 3);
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
  const wrong = await authPost(req('/api/auth/bridge', undefined, { mode: 'exchange', code, verifier: 'x'.repeat(64) }), context);
  assert.equal(wrong.status, 401);
  const exchanged = await authPost(req('/api/auth/bridge', undefined, { mode: 'exchange', code, verifier }), context);
  assert.equal(exchanged.status, 200);
  assert.equal((await exchanged.json()).user.uid, account.user.uid);
  assert.equal((await authPost(req('/api/auth/bridge', undefined, { mode: 'exchange', code, verifier }), context)).status, 401);
});
