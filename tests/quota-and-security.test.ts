import http from 'node:http';
import test from 'node:test';
import assert from 'node:assert/strict';
import sharp from 'sharp';
import { NextRequest } from 'next/server';
import { quotaStatus } from '../src/lib/quota';
import { authenticate, checkOrigin, readJson } from '../src/lib/request';
import { prevalidateImageUri, validateImagePayload } from '../src/lib/image-validation';
import { buildVisionRequestBody, callVisionAttempt, getNimHealth, parseNIMResponse, recordNimFailure, recordNimSuccess, recordNimTransportSuccess, resetNimClientForTests, resetNimHealthForTests } from '../src/ai/nim';
import { ProductAnalysisOutputSchema } from '../src/ai/flows/product-analysis-types';
import { analyzeProduct, isRetryableAnalysisError } from '../src/ai/flows/product-analysis';
import { ApiError } from '../src/lib/api-error';
import { classifyRetryDisposition } from '../src/lib/scan-service';
import { POST } from '../src/app/api/scan/route';
import { trustedClientAbuseSignal } from '../src/lib/abuse-signal';

test('abuse signal uses only a trusted proxy address and a server key', () => {
  const mutableEnv = process.env as Record<string, string | undefined>;
  const before = { vercel: mutableEnv.VERCEL, key: mutableEnv.ABUSE_SIGNAL_KEY };
  const request = new NextRequest('https://eatinformed.amitdevx.me/api/scan', {
    headers: { 'x-forwarded-for': '203.0.113.10, 10.0.0.1', 'x-real-ip': '198.51.100.2' },
  });
  try {
    mutableEnv.ABUSE_SIGNAL_KEY = 'test-only-32-byte-server-abuse-signal-key';
    delete mutableEnv.VERCEL;
    assert.equal(trustedClientAbuseSignal(request), null);
    mutableEnv.VERCEL = '1';
    const signal = trustedClientAbuseSignal(request);
    assert.match(signal || '', /^[a-f0-9]{64}$/);
    assert.ok(!signal?.includes('203.0.113.10'));
    const other = new NextRequest('https://eatinformed.amitdevx.me/api/scan', {
      headers: { 'x-forwarded-for': '203.0.113.11', 'x-real-ip': '203.0.113.10' },
    });
    assert.notEqual(trustedClientAbuseSignal(other), signal);
    mutableEnv.ABUSE_SIGNAL_KEY = 'too-short';
    assert.equal(trustedClientAbuseSignal(request), null);
  } finally {
    if (before.vercel === undefined) delete mutableEnv.VERCEL;
    else mutableEnv.VERCEL = before.vercel;
    if (before.key === undefined) delete mutableEnv.ABUSE_SIGNAL_KEY;
    else mutableEnv.ABUSE_SIGNAL_KEY = before.key;
  }
});

test('guest hour and member day expire each event independently', () => {
  const now = 10_000_000;
  const events = [0, 1000, 2000, 3000].map((delta, i) => ({ id: String(i), at: now - 3600000 + delta }));
  assert.equal(quotaStatus(events, true, now - 1).remaining, 0);
  assert.equal(quotaStatus(events, true, now).remaining, 1);
  assert.equal(quotaStatus(events, true, now + 1000).remaining, 2);
  assert.equal(quotaStatus(events, false, now).limit, 50);
  const memberEvents = Array.from({ length: 50 }, (_, i) => ({ id: String(i), at: now - 86_400_000 + i * 1000 }));
  assert.equal(quotaStatus(memberEvents, false, now - 1).remaining, 0);
  assert.equal(quotaStatus(memberEvents, false, now).remaining, 1);
});
test('quota reset time uses the earliest active event even when stored events are out of order', () => {
  const now = 10_000_000;
  const events = [4000, 1000, 3000, 2000].map((delta, i) => ({ id: String(i), at: now - delta }));
  assert.equal(quotaStatus(events, true, now).nextAvailableAt, now - 4000 + 3_600_000);
});
test('malformed and truncated JSON is never repaired into success', () => {
  for (const raw of ['', '{"ingredients":["milk"', '{"rating":2,}', '<think>{"status":"success"}', 'prefix {"status":"success"}', '[]']) assert.throws(() => parseNIMResponse(raw));
  assert.deepEqual(parseNIMResponse('```json\n{"status":"no_data"}\n```'), { status: 'no_data' });
  assert.deepEqual(parseNIMResponse('<think>analysis steps</think>\n{"status":"no_data"}'), { status: 'no_data' });
  const nemotronBody = buildVisionRequestBody('nvidia/nemotron-3.5-super-vl-120b-a12b', []);
  assert.deepEqual(nemotronBody.chat_template_kwargs, { enable_thinking: false });
  const otherBody = buildVisionRequestBody('custom/other-vlm', []);
  assert.equal('chat_template_kwargs' in otherBody, false);
});
test('unknown remains null; strings and invalid assessment ranges fail', () => {
  const result = ProductAnalysisOutputSchema.parse({ status: 'success', ingredients: ['oats'] });
  assert.deepEqual(result.allergenEvidence, { containsStatements: [], mayContainStatements: [], status: 'not_assessed' });
  assert.deepEqual(ProductAnalysisOutputSchema.parse({ status: 'success', allergenEvidence: {
    containsStatements: ['Contains milk.'], mayContainStatements: ['May contain soy.'], status: 'partial',
  }}).allergenEvidence, { containsStatements: ['Contains milk.'], mayContainStatements: ['May contain soy.'], status: 'partial' });
  assert.equal(result.rating, null); assert.equal(result.novaGroup, null); assert.equal(result.dietaryInfo.isVegan, null);
  for (const data of [{ rating: '' }, { rating: 6 }, { novaGroup: 1.5 }, { dietaryInfo: { isVegan: 'false' } }, { ingredientAnalysis: [{ ingredient: 'oats', isAllergen: 'false' }] }]) assert.equal(ProductAnalysisOutputSchema.safeParse({ status: 'success', ...data }).success, false);
  assert.equal(ProductAnalysisOutputSchema.safeParse({ ingredients: ['oats'] }).success, false);
});
test('provider arrays and text fields have bounded sizes', () => {
  assert.equal(ProductAnalysisOutputSchema.safeParse({ status: 'success', ingredients: ['x'.repeat(301)] }).success, false);
  assert.equal(ProductAnalysisOutputSchema.safeParse({ status: 'success', ingredients: Array(201).fill('ingredient') }).success, false);
  assert.equal(ProductAnalysisOutputSchema.safeParse({ status: 'success', warnings: ['x'.repeat(501)] }).success, false);
  assert.equal(ProductAnalysisOutputSchema.safeParse({ status: 'success', nutrition: { nutrients: Array(101).fill({ nutrient: 'Energy' }) } }).success, false);
});
test('decoder accepts real pixels, rejects MIME mismatch, damaged data and oversized dimensions', async () => {
  const jpeg = await sharp({ create: { width: 64, height: 64, channels: 3, background: 'white' } }).jpeg().toBuffer();
  assert.equal((await validateImagePayload(`data:image/jpeg;base64,${jpeg.toString('base64')}`)).valid, true);
  assert.equal((await validateImagePayload(`data:image/png;base64,${jpeg.toString('base64')}`)).valid, false);
  assert.equal((await validateImagePayload(`data:image/jpeg;base64,${jpeg.subarray(0, 150).toString('base64')}`)).valid, false);
  assert.equal((await validateImagePayload('data:image/jpeg;base64,%%%%')).valid, false);
  const huge = await sharp({ create: { width: 6001, height: 1, channels: 3, background: 'white' } }).png().toBuffer();
  assert.equal((await validateImagePayload(`data:image/png;base64,${huge.toString('base64')}`)).valid, false);
});
test('body limits work without Content-Length', async () => {
  const req = new NextRequest('http://localhost/api/scan', { method: 'POST', headers: { 'content-type': 'application/json' }, body: JSON.stringify({ image: 'x'.repeat(100) }) });
  await assert.rejects(readJson(req, 20), { status: 413 });
});
test('request body reader times out when the client stops sending data', async () => {
  const body = new ReadableStream<Uint8Array>({ pull: () => new Promise<void>(() => {}) });
  const req = new NextRequest('http://localhost/api/scan', { method: 'POST', headers: { 'content-type': 'application/json' }, body });
  await assert.rejects(readJson(req, 100, 10), { status: 408 });
});
test('missing auth and public test headers never grant access', async () => {
  await assert.rejects(authenticate(new NextRequest('http://localhost/api/scan')), { status: 401 });
  const response = await POST(new NextRequest('http://localhost/api/scan', { method: 'POST', headers: { 'x-eatinformed-client': 'test', 'content-type': 'application/json' }, body: '{}' }));
  assert.equal(response.status, 401);
});
test('missing Admin configuration fails closed for forged legacy guest token', async () => {
  if (process.env.FIREBASE_AUTH_EMULATOR_HOST) return;
  await assert.rejects(authenticate(new NextRequest('http://localhost/api/scan', { headers: { authorization: 'Bearer guest_public_signed_token' } })), { status: 503 });
});

import { preferenceWarnings, structuredPreferenceMatches } from '../src/lib/allergens';
test('allergen aliases use whole words and never promise safety', () => {
  assert.equal(preferenceWarnings(['nutmeg', 'coconut', 'eggplant'], ['egg', 'tree nut']).length, 0);
  assert.equal(preferenceWarnings(['whey powder', 'groundnuts'], ['milk', 'peanut']).length, 2);
  assert.equal(preferenceWarnings(['coconut oil'], ['coconut oil']).length, 1);
  assert.equal(preferenceWarnings(['coco oil'], ['coconut oil']).length, 0);
  assert.equal(preferenceWarnings([], ['peanut'], ['May contain peanuts.']).length, 1);
  const crossContact = preferenceWarnings([], ['peanut'], [], ['May contain peanuts.']);
  assert.equal(crossContact.length, 1);
  assert.match(crossContact[0], /cross-contact/i);
});

import { parseServiceAccount } from '../src/lib/firebase-credentials';
test('service-account serialization supports escaped PEM, camel case and double-encoded JSON', () => {
  const source = { project_id: 'demo-test', client_email: 'test@example.test', private_key: 'line1\\nline2' };
  assert.equal(parseServiceAccount(JSON.stringify(source)).privateKey, 'line1\nline2');
  assert.equal(parseServiceAccount(JSON.stringify(JSON.stringify(source))).projectId, 'demo-test');
  assert.equal(parseServiceAccount(JSON.stringify({ projectId: source.project_id, clientEmail: source.client_email, privateKey: source.private_key })).clientEmail, source.client_email);
  assert.throws(() => parseServiceAccount('{}'));
  assert.throws(() => parseServiceAccount('not json'));
});

test('image payload exact boundary rejects oversized base64 URI and binary buffer', async () => {
  const overUri = `data:image/jpeg;base64,${'A'.repeat(4 * 1024 * 1024)}`;
  assert.equal((await validateImagePayload(overUri)).valid, false);
  const justOver3MbBinary = Buffer.alloc(3 * 1024 * 1024 + 1, 0xff);
  const b64 = `data:image/jpeg;base64,${justOver3MbBinary.toString('base64')}`;
  const res = await validateImagePayload(b64);
  assert.equal(res.valid, false);
  assert.equal(res.httpStatus, 413);
});

test('allergen matching normalizes Unicode NFKC phrases', () => {
  assert.equal(preferenceWarnings(['Ｃｏｃｏｎｕｔ　ｏｉｌ'], ['coconut oil']).length, 1);
  assert.equal(preferenceWarnings(['Contains: tree nuts'], ['almond']).length, 0);
  assert.equal(preferenceWarnings([], ['tree nut'], ['Contains almonds']).length, 1);
});

test('custom allergen phrases stay within one evidence entry and retain statement tiers', () => {
  const separated = structuredPreferenceMatches(
    ['Coconut', 'Oil'], ['coconut oil'], ['Contains coconut', 'Oil'], ['May contain coconut-oil'],
  );
  assert.deepEqual(separated.map(match => match.category), ['may_contain']);
  const both = structuredPreferenceMatches(
    [], ['Ｃｏｃｏｎｕｔ－ｏｉｌ'], ['Contains coconut oil'], ['May contain coconut oil'],
  );
  assert.deepEqual(both.map(match => match.category), ['contains', 'may_contain']);
  assert.equal(ProductAnalysisOutputSchema.parse({ status: 'partial' }).allergenEvidence.status, 'not_assessed');
});

test('checkOrigin allows configured production site without APP_ORIGIN and rejects forged origins', () => {
  const mutableEnv = process.env as Record<string, string | undefined>;
  const origEnv = mutableEnv.NODE_ENV;
  const origAppOrigin = mutableEnv.APP_ORIGIN;
  try {
    mutableEnv.NODE_ENV = 'production';
    delete mutableEnv.APP_ORIGIN;

    assert.doesNotThrow(() =>
      checkOrigin(new NextRequest('https://eatinformed.amitdevx.me/api/auth/login', {
        method: 'POST',
        headers: { origin: 'https://eatinformed.amitdevx.me' },
      })),
    );

    assert.throws(
      () => checkOrigin(new NextRequest('https://evil.example/api/auth/login', {
        method: 'POST',
        headers: { host: 'evil.example', origin: 'https://evil.example' },
      })),
      { status: 403, code: 'origin_denied' },
    );

    assert.throws(
      () => checkOrigin(new NextRequest('https://eatinformed.amitdevx.me/api/auth/logout', {
        method: 'POST',
        headers: { 'sec-fetch-site': 'cross-site' },
      })),
      { status: 403, code: 'origin_denied' },
    );
  } finally {
    mutableEnv.NODE_ENV = origEnv;
    if (origAppOrigin === undefined) delete mutableEnv.APP_ORIGIN;
    else mutableEnv.APP_ORIGIN = origAppOrigin;
  }
});

test('analyzeProduct fails over from timeout or model_unavailable to distinct fallback within budget (RE-002..RE-008)', async () => {
  const mutableEnv = process.env as Record<string, string | undefined>;
  const origPrimary = mutableEnv.NVIDIA_VISION_MODEL;
  const origFallback = mutableEnv.NVIDIA_VISION_FALLBACK_MODEL;
  try {
    mutableEnv.NVIDIA_VISION_MODEL = 'nvidia/nemotron-3.5-super-vl-120b-a12b';
    mutableEnv.NVIDIA_VISION_FALLBACK_MODEL = 'google/gemma-3-12b-it';

    // 1. Primary timeout triggers distinct secondary model and succeeds cleanly
    const calls1: Array<{ model: string; logicalAttempt?: number; attemptTimeoutMs?: number }> = [];
    let clock = 100_000;
    const okJson = JSON.stringify({
      status: 'success',
      productName: 'Almond Milk',
      brand: 'Silk',
      ingredients: ['Almonds', 'Soy lecithin'],
      nutrition: { rawText: 'Calories 60', nutrients: [] },
      allergenEvidence: { containsStatements: ['CONTAINS: ALMONDS AND SOY.'], mayContainStatements: [], status: 'readable' },
    });
    const res1 = await analyzeProduct('data:image/jpeg;base64,aGVsbG8=', {
      requestId: 'req-1',
      deadline: clock + 52_000,
      deps: {
        now: () => clock,
        callAttempt: async (model, _msgs, opts) => {
          calls1.push({ model, logicalAttempt: opts?.logicalAttempt, attemptTimeoutMs: opts?.attemptTimeoutMs });
          if (calls1.length === 1) {
            clock += 24_000;
            throw new ApiError(504, 'upstream_timeout', 'Food analysis timed out.');
          }
          return okJson;
        },
      },
    });
    assert.equal(calls1.length, 2);
    assert.equal(calls1[0].model, 'nvidia/nemotron-3.5-super-vl-120b-a12b');
    assert.equal(calls1[0].logicalAttempt, 1);
    assert.ok((calls1[0].attemptTimeoutMs ?? 0) <= 24_000, 'Primary reserves time for fallback');
    assert.equal(calls1[1].model, 'google/gemma-3-12b-it');
    assert.equal(calls1[1].logicalAttempt, 2);
    assert.equal(res1.status, 'success');

    // 2. Model-specific 404 (model_unavailable) fails over cleanly; auth/payload config does not retry
    const calls2: string[] = [];
    clock = 200_000;
    await analyzeProduct('data:image/jpeg;base64,aGVsbG8=', {
      deadline: clock + 52_000,
      deps: {
        now: () => clock,
        callAttempt: async (model) => {
          calls2.push(model);
          if (calls2.length === 1) throw new ApiError(503, 'model_unavailable', 'Model missing');
          return okJson;
        },
      },
    });
    assert.deepEqual(calls2, ['nvidia/nemotron-3.5-super-vl-120b-a12b', 'google/gemma-3-12b-it']);

    const callsAuth: string[] = [];
    await assert.rejects(
      analyzeProduct('data:image/jpeg;base64,aGVsbG8=', {
        deps: {
          callAttempt: async (model) => {
            callsAuth.push(model);
            throw new ApiError(503, 'provider_authentication', 'Bad API key');
          },
        },
      }),
      { code: 'provider_authentication' },
    );
    assert.deepEqual(callsAuth, ['nvidia/nemotron-3.5-super-vl-120b-a12b']);

    // 3. Without distinct alternate, upstream_timeout does not waste budget retrying the same model
    delete mutableEnv.NVIDIA_VISION_FALLBACK_MODEL;
    const callsNoAlt: string[] = [];
    await assert.rejects(
      analyzeProduct('data:image/jpeg;base64,aGVsbG8=', {
        deps: {
          callAttempt: async (model) => {
            callsNoAlt.push(model);
            throw new ApiError(504, 'upstream_timeout', 'Timed out');
          },
        },
      }),
      { code: 'upstream_timeout' },
    );
    assert.deepEqual(callsNoAlt, ['nvidia/nemotron-3.5-super-vl-120b-a12b']);
    assert.equal(isRetryableAnalysisError('upstream_timeout', false), false);
    assert.equal(isRetryableAnalysisError('upstream_timeout', true), true);
  } finally {
    if (origPrimary === undefined) delete mutableEnv.NVIDIA_VISION_MODEL;
    else mutableEnv.NVIDIA_VISION_MODEL = origPrimary;
    if (origFallback === undefined) delete mutableEnv.NVIDIA_VISION_FALLBACK_MODEL;
    else mutableEnv.NVIDIA_VISION_FALLBACK_MODEL = origFallback;
  }
});

test('getNimHealth distinguishes unknown, degraded, and validated healthy states; prevalidateImageUri skips Sharp; retryDisposition classifies errors (R3-010, RE-006, RE-010, RE-011)', () => {
  const mutableEnv = process.env as Record<string, string | undefined>;
  const origKey = mutableEnv.NVIDIA_API_KEY;
  try {
    mutableEnv.NVIDIA_API_KEY = 'nvapi-test-placeholder-key';
    resetNimHealthForTests();
    assert.equal(getNimHealth(1000).operational, 'unknown');
    recordNimTransportSuccess(1500);
    assert.equal(getNimHealth(1600).operational, 'unknown');
    recordNimFailure('upstream_timeout', 2000);
    assert.equal(getNimHealth(3000).operational, 'degraded');
    assert.equal(getNimHealth(3000).lastFailureCode, 'upstream_timeout');
    // Expired failure without subsequent validated success remains unknown, not healthy.
    assert.equal(getNimHealth(2000 + 6 * 60 * 1000).operational, 'unknown');
    recordNimSuccess(4000);
    assert.equal(getNimHealth(5000).operational, 'healthy');
  } finally {
    resetNimHealthForTests();
    if (origKey === undefined) delete mutableEnv.NVIDIA_API_KEY;
    else mutableEnv.NVIDIA_API_KEY = origKey;
  }

  assert.equal(prevalidateImageUri('not-an-image').httpStatus, 415);
  assert.equal(prevalidateImageUri('data:image/gif;base64,R0lGODlhAQAB').httpStatus, 415);
  assert.equal(classifyRetryDisposition(504, 'upstream_timeout'), 'new_attempt');
  assert.equal(classifyRetryDisposition(500, 'internal_error', 'persistence'), 'same_key');
  assert.equal(classifyRetryDisposition(409, 'operation_completed'), 'same_key');
  assert.equal(classifyRetryDisposition(409, 'scan_in_progress'), 'same_key');
  assert.equal(classifyRetryDisposition(429, 'quota_limit_reached'), 'wait_quota');
  assert.equal(classifyRetryDisposition(429, 'attempt_throttled'), 'wait_quota');
  assert.equal(classifyRetryDisposition(401, 'auth_required'), 'reauth');
});

test('real AbortSignal.timeout classifies OpenAI SDK abort as 504 upstream_timeout', async () => {
  const srv = http.createServer((_req, res) => {
    const t = setTimeout(() => { if (!res.writableEnded) res.end(); }, 10_000);
    res.on('close', () => clearTimeout(t));
  });
  await new Promise<void>(resolve => srv.listen(0, '127.0.0.1', () => resolve()));
  const port = (srv.address() as { port: number }).port;
  const mutableEnv = process.env as Record<string, string | undefined>;
  const origUrl = mutableEnv.NVIDIA_BASE_URL;
  const origKey = mutableEnv.NVIDIA_API_KEY;
  try {
    resetNimClientForTests();
    resetNimHealthForTests();
    mutableEnv.NVIDIA_BASE_URL = `http://127.0.0.1:${port}/v1`;
    mutableEnv.NVIDIA_API_KEY = 'timeout-test-key';
    await assert.rejects(
      callVisionAttempt(
        'nvidia/nemotron-3.5-super-vl-120b-a12b',
        [{ role: 'user', content: 'test' }],
        { attemptTimeoutMs: 1500, deadline: Date.now() + 5000, logicalAttempt: 1 },
      ),
      (err: unknown) => err instanceof ApiError && err.status === 504 && err.code === 'upstream_timeout',
    );
    assert.equal(getNimHealth().operational, 'degraded');
    assert.equal(getNimHealth().lastFailureCode, 'upstream_timeout');
  } finally {
    resetNimClientForTests();
    resetNimHealthForTests();
    if (origUrl === undefined) delete mutableEnv.NVIDIA_BASE_URL;
    else mutableEnv.NVIDIA_BASE_URL = origUrl;
    if (origKey === undefined) delete mutableEnv.NVIDIA_API_KEY;
    else mutableEnv.NVIDIA_API_KEY = origKey;
    srv.close();
  }
});
