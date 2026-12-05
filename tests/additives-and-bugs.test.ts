import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import type { Firestore } from 'firebase-admin/firestore';
import { ApiError } from '../src/lib/api-error';
import { inspectAdditives, extractExplicitDisplayCodes } from '../src/lib/additives';
import { structuredPreferenceMatches, preferenceWarnings } from '../src/lib/allergens';
import { analyzeProduct } from '../src/ai/flows/product-analysis';
import { resetNimHealthForTests, getNimHealth } from '../src/ai/nim';
import { ScanStore } from '../src/lib/quota';

// Minimal in-memory Firestore mock supporting ScanStore transactions and queries.
function createInMemoryFirestore() {
  const docs = new Map<string, Record<string, unknown>>();
  const clone = <T>(v: T): T => (v === undefined ? v : JSON.parse(JSON.stringify(v)));

  const makeDocRef = (docPath: string): any => ({
    id: docPath.split('/').pop()!,
    path: docPath,
    collection: (name: string) => makeColRef(`${docPath}/${name}`),
    get: async () => {
      const data = docs.get(docPath);
      return {
        id: docPath.split('/').pop()!,
        exists: data !== undefined,
        ref: makeDocRef(docPath),
        data: () => clone(data),
      };
    },
    update: async (patch: Record<string, unknown>) => {
      const cur = docs.get(docPath) || {};
      docs.set(docPath, { ...cur, ...clone(patch) });
    },
  });

  const makeColRef = (colPath: string): any => ({
    doc: (id: string) => makeDocRef(`${colPath}/${id}`),
    where: (field: string, op: string, value: unknown) => ({
      limit: (n: number) => ({
        get: async () => {
          const prefix = `${colPath}/`;
          const matched: any[] = [];
          for (const [k, v] of docs.entries()) {
            if (!k.startsWith(prefix)) continue;
            const rest = k.slice(prefix.length);
            if (rest.includes('/')) continue;
            if (op === '==' && v[field] === value) {
              matched.push({
                id: rest,
                exists: true,
                ref: makeDocRef(k),
                data: () => clone(v),
              });
              if (matched.length >= n) break;
            }
          }
          return { empty: matched.length === 0, docs: matched, size: matched.length };
        },
      }),
    }),
  });

  const db: any = {
    collection: (name: string) => makeColRef(name),
    runTransaction: async (fn: (tx: any) => Promise<any>) => {
      const staged = new Map<string, Record<string, unknown>>();
      const tx = {
        get: async (ref: any) => {
          const val = staged.has(ref.path) ? staged.get(ref.path) : docs.get(ref.path);
          return {
            id: ref.id,
            exists: val !== undefined,
            ref,
            data: () => clone(val),
          };
        },
        getAll: async (...refs: any[]) => Promise.all(refs.map(r => tx.get(r))),
        set: (ref: any, data: Record<string, unknown>, opts?: { merge?: boolean }) => {
          const prev = staged.has(ref.path) ? staged.get(ref.path) : docs.get(ref.path);
          staged.set(ref.path, opts?.merge && prev ? { ...clone(prev), ...clone(data) } : clone(data));
        },
        create: (ref: any, data: Record<string, unknown>) => {
          if (docs.has(ref.path) || staged.has(ref.path)) throw new Error('Already exists');
          staged.set(ref.path, clone(data));
        },
        update: (ref: any, data: Record<string, unknown>) => {
          const prev = staged.has(ref.path) ? staged.get(ref.path) : docs.get(ref.path);
          staged.set(ref.path, { ...(clone(prev) || {}), ...clone(data) });
        },
      };
      const result = await fn(tx);
      for (const [k, v] of staged.entries()) docs.set(k, v);
      return result;
    },
  };
  return { db: db as Firestore, docs };
}

test('shared additives catalog matches mobile/assets/data/additives.json identically', () => {
  const webJson = JSON.parse(fs.readFileSync(path.resolve('src/data/additives.json'), 'utf8'));
  const mobileJson = JSON.parse(fs.readFileSync(path.resolve('mobile/assets/data/additives.json'), 'utf8'));
  assert.deepEqual(webJson, mobileJson);
});

test('R3-012: explicit E/INS parser handles parenthesized subtypes without truncating', () => {
  const ins320 = inspectAdditives(['Antioxidant (INS 320)']);
  assert.deepEqual(ins320.matchedEntries.map(e => e.name), ['Butylated Hydroxyanisole (BHA)']);
  assert.deepEqual(ins320.unrecognizedCodes, []);

  const e320 = inspectAdditives(['E320']);
  assert.deepEqual(e320.matchedEntries.map(e => e.name), ['Butylated Hydroxyanisole (BHA)']);

  // E500(ii) and INS 500ii must match Baking Soda ONLY, never bare Sodium Carbonates.
  const e500ii = inspectAdditives(['Raising Agent (E500(ii))']);
  assert.deepEqual(e500ii.matchedEntries.map(e => e.name), ['Sodium Hydrogen Carbonate (Baking Soda)']);
  assert.deepEqual(e500ii.unrecognizedCodes, []);

  const ins500ii = inspectAdditives(['INS 500ii']);
  assert.deepEqual(ins500ii.matchedEntries.map(e => e.name), ['Sodium Hydrogen Carbonate (Baking Soda)']);

  // Bare E500 must match Sodium Carbonates ONLY, never invent sodium bicarbonate subtype.
  const bareE500 = inspectAdditives(['Raising Agent (E500)']);
  assert.deepEqual(bareE500.matchedEntries.map(e => e.name), ['Sodium Carbonates']);

  // E160a(i) must retain full subtype instead of truncating to 160a.
  const e160ai = extractExplicitDisplayCodes('Color E160a(i)');
  assert.deepEqual(e160ai, [{ display: 'E 160a(i)', core: '160ai' }]);

  // Spaced roman numeral INS 500 iii and non-additive Vitamin E / weight grams.
  assert.deepEqual(extractExplicitDisplayCodes('INS 500 iii'), [{ display: 'INS 500iii', core: '500iii' }]);
  assert.equal(inspectAdditives(['Net weight 320g', 'Vitamin E 300 mg']).hasAdditives, false);
});

test('R3-011: analyzeProduct validates nonblank label evidence inside retry loop and fails over to secondary', async () => {
  const mutableEnv = process.env as Record<string, string | undefined>;
  const origPrimary = mutableEnv.NVIDIA_VISION_MODEL;
  const origFallback = mutableEnv.NVIDIA_VISION_FALLBACK_MODEL;
  const origKey = mutableEnv.NVIDIA_API_KEY;
  try {
    mutableEnv.NVIDIA_API_KEY = 'test-key';
    mutableEnv.NVIDIA_VISION_MODEL = 'primary-vlm';
    mutableEnv.NVIDIA_VISION_FALLBACK_MODEL = 'fallback-vlm';
    resetNimHealthForTests();

    const calls: string[] = [];
    const clock = 100_000;
    const res = await analyzeProduct('data:image/jpeg;base64,aGVsbG8=', {
      deadline: clock + 52_000,
      deps: {
        now: () => clock,
        callAttempt: async (model) => {
          calls.push(model);
          if (calls.length === 1) {
            return JSON.stringify({
              status: 'success',
              productName: 'Empty Snack',
              ingredients: ['   ', ''],
              nutrition: { rawText: '  ', nutrients: [{ nutrient: '   ', perServing: ' ' }] },
            });
          }
          return JSON.stringify({
            status: 'success',
            productName: 'Real Oats',
            ingredients: ['Rolled oats', '  '],
            nutrition: { rawText: '', nutrients: [] },
          });
        },
      },
    });
    assert.deepEqual(calls, ['primary-vlm', 'fallback-vlm']);
    assert.deepEqual(res.ingredients, ['Rolled oats']);
    assert.equal(getNimHealth(clock).operational, 'healthy');

    // Without alternate model, blank evidence fails cleanly with missing_label_evidence and marks degraded.
    delete mutableEnv.NVIDIA_VISION_FALLBACK_MODEL;
    await assert.rejects(
      analyzeProduct('data:image/jpeg;base64,aGVsbG8=', {
        deadline: clock + 52_000,
        deps: {
          now: () => clock,
          callAttempt: async () =>
            JSON.stringify({
              status: 'success',
              ingredients: ['   '],
              nutrition: { rawText: '', nutrients: [] },
            }),
        },
      }),
      (err: unknown) => err instanceof ApiError && err.code === 'missing_label_evidence',
    );
    assert.equal(getNimHealth(clock).operational, 'degraded');
    assert.equal(getNimHealth(clock).lastFailureCode, 'missing_label_evidence');
  } finally {
    resetNimHealthForTests();
    if (origPrimary === undefined) delete mutableEnv.NVIDIA_VISION_MODEL;
    else mutableEnv.NVIDIA_VISION_MODEL = origPrimary;
    if (origFallback === undefined) delete mutableEnv.NVIDIA_VISION_FALLBACK_MODEL;
    else mutableEnv.NVIDIA_VISION_FALLBACK_MODEL = origFallback;
    if (origKey === undefined) delete mutableEnv.NVIDIA_API_KEY;
    else mutableEnv.NVIDIA_API_KEY = origKey;
  }
});

test('R3-014: structuredPreferenceMatches dedupes per allergen and evidence category while preserving distinct declaration tiers', () => {
  const matches = structuredPreferenceMatches(
    ['Wheat flour', 'Whole wheat'],
    ['Wheat', 'wheat'],
    ['Contains: Wheat'],
    ['May contain wheat and barley'],
  );
  assert.deepEqual(
    matches.map(m => `${m.key}:${m.category}`),
    ['wheat:ingredient', 'wheat:contains', 'wheat:may_contain'],
  );
  const warnings = preferenceWarnings(
    ['Wheat flour'],
    ['Wheat', 'wheat'],
    ['Contains: Wheat'],
    ['May contain wheat'],
  );
  assert.equal(warnings.length, 3);
});

test('R3-003/004/006/007/009: ScanStore separates customerQuota vs attemptThrottle, reconciles stale leases, returns milestones, and uses canonical additive evidence', async () => {
  const { db, docs } = createInMemoryFirestore();
  let now = 1_760_000_000_000;
  const store = new ScanStore(db, () => now);
  const guest = { uid: 'guest-u1', isGuest: true };

  // R3-009: Pre-provider corrupt image refund leaves customer quota untouched while incrementing attempts.
  const rCorrupt = await store.reserve(guest, 'corrupt-key-1', 'hash-corrupt');
  assert.equal(rCorrupt.status, 202);
  const finishedCorrupt = await store.finish(
    guest,
    'corrupt-key-1',
    { status: 'error', code: 'corrupted_image', error: 'Damaged image.' },
    400,
    { refundCredit: true },
  );
  assert.equal(finishedCorrupt.quota.remaining, 4);
  assert.equal((await store.inspectAttempts(guest)).remaining, 11);

  // R3-007: Abandoned pending lease reconciles on inspect / new-key reserve after 120s without freeing attempt quota.
  const staleRes = await store.reserve(guest, 'stale-key-1', 'hash-stale');
  assert.equal(staleRes.status, 202);
  assert.equal((await store.inspect(guest)).remaining, 3);
  now += 125_000;
  const afterTimeoutStatus = await store.inspectStatus(guest);
  assert.equal(afterTimeoutStatus.customerQuota.remaining, 4);
  assert.equal(afterTimeoutStatus.attemptThrottle.remaining, 10);

  // R3-006: Exhaust remaining 10 guest attempts -> throttledBy attempt_throttle keeps quota.limit === 4 and remaining === 4.
  for (let i = 0; i < 10; i++) {
    const rej = await store.recordRejectedAttempt(guest, `rej-${i}`);
    assert.equal(rej.allowed, true);
  }
  const blocked = await store.reserve(guest, 'blocked-after-12', 'hash-blocked');
  assert.equal(blocked.status, 429);
  assert.equal(blocked.throttledBy, 'attempt_throttle');
  assert.equal(blocked.quota.limit, 4);
  assert.equal(blocked.quota.remaining, 4);
  assert.equal(blocked.attemptThrottle.blocked, true);

  // R3-003 & R3-004: Generic warning alone does NOT award additive_detective; INS 320 DOES award and returns milestones on finish and replay.
  const member = { uid: 'member-u1', isGuest: false };
  const k1 = 'member-key-1-000001';
  await store.reserve(member, k1, 'hash-m1');
  const d1 = await store.finish(
    member,
    k1,
    {
      status: 'success',
      productName: 'Plain Oats',
      ingredients: ['Rolled oats'],
      warnings: ['Possible additive warning mentioned in generic prose'],
    },
    200,
  );
  assert.ok(d1.milestones.first_scan);
  assert.equal(d1.milestones.additive_detective, undefined);
  assert.equal(d1.hasAdditives, false);

  const k2 = 'member-key-2-000002';
  await store.reserve(member, k2, 'hash-m2');
  const d2 = await store.finish(
    member,
    k2,
    {
      status: 'success',
      productName: 'Crackers',
      ingredients: ['Flour', 'Antioxidant (INS 320)'],
      warnings: [],
    },
    200,
  );
  assert.ok(d2.milestones.additive_detective);
  assert.equal(d2.hasAdditives, true);
  assert.deepEqual(d2.additives, ['Butylated Hydroxyanisole (BHA)']);

  // Replay same key k2 returns authoritative milestones too.
  const replay2 = await store.reserve(member, k2, 'hash-m2');
  assert.equal(replay2.status, 200);
  assert.equal(replay2.replay.milestones.additive_detective, d2.milestones.additive_detective);
  assert.ok(docs.size > 0);
});
