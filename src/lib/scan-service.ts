import { createHash, randomUUID } from 'crypto';
import { NextRequest, NextResponse } from 'next/server';
import { z } from 'zod';
import { authenticate, checkOrigin, readJson } from './request';
import { ApiError } from './api-error';
import { getScanStore } from './quota';
import { prevalidateImageUri, validateImagePayload } from './image-validation';
import { adminDb } from './firebase-admin';
import { preferenceWarnings } from './allergens';
import { isNimConfigured } from '@/ai/nim';
import { ProductAnalysisOutputSchema } from '@/ai/flows/product-analysis-types';
import { analyzeProduct } from '@/ai/flows/product-analysis';

export type RetryDisposition = 'same_key' | 'new_attempt' | 'wait_quota' | 'reauth';

export function classifyRetryDisposition(status: number, code: string): RetryDisposition {
  if (status === 401) return 'reauth';
  if (status === 429) return 'wait_quota';
  if (status === 409 && code === 'scan_in_progress') return 'same_key';
  return 'new_attempt';
}

export function apiFailure(error: unknown, requestId: string) {
  const known = error instanceof ApiError;
  const status = known ? error.status : 500;
  const code = known ? error.code : 'internal_error';
  return NextResponse.json({
    status: 'error',
    schemaVersion: 1,
    requestId,
    code,
    retryDisposition: classifyRetryDisposition(status, code),
    error: known ? error.message : 'The service could not complete this request. Please try again.',
  }, { status, headers: { 'Cache-Control': 'no-store' } });
}

// Dependencies are supplied only in isolated tests, never selected from a request.
export function createScanHandler(analyze = analyzeProduct) {
  return async (request: NextRequest) => {
    const requestId = randomUUID(), started = Date.now();
    let stage = 'authentication';
    try {
      checkOrigin(request);
      const identity = await authenticate(request);
      stage = 'validation';
      const parsed = z.object({ image: z.string() }).strict().safeParse(await readJson(request));
      if (!parsed.success) throw new ApiError(400, 'invalid_input', 'Provide exactly one image.');
      const key = request.headers.get('idempotency-key');
      if (!key || !/^[a-zA-Z0-9_-]{16,128}$/.test(key)) throw new ApiError(400, 'invalid_idempotency_key', 'A valid Idempotency-Key is required.');
      if (analyze === analyzeProduct && !isNimConfigured()) throw new ApiError(503, 'ai_offline', 'Food analysis is temporarily unavailable.');
      const store = getScanStore();
      // Cheap URI/base64 bounds check before debiting customer quota or running Sharp pixel decode (RE-010).
      const pre = prevalidateImageUri(parsed.data.image);
      if (!pre.valid) {
        const rejected = await store.recordRejectedAttempt(identity, key);
        if (!rejected.allowed) {
          return NextResponse.json(
            {
              status: 'error',
              schemaVersion: 1,
              code: 'quota_limit_reached',
              retryDisposition: 'wait_quota',
              error: 'Too many invalid scan attempts. Please wait before trying again.',
              requestId,
              quota: rejected.quota,
              ...rejected.attemptQuota,
            },
            { status: 429, headers: { 'Retry-After': String(rejected.attemptQuota.retryAfterSeconds), 'Cache-Control': 'no-store' } },
          );
        }
        throw new ApiError(pre.httpStatus, pre.code, pre.error);
      }
      stage = 'quota';
      const reservation = await store.reserve(identity, key, createHash('sha256').update(parsed.data.image).digest('hex'));
      if (reservation.replay) return NextResponse.json({ ...reservation.replay, quota: reservation.quota, requestId, idempotentReplay: true }, { status: reservation.status, headers: { 'Cache-Control': 'no-store' } });
      if (reservation.status === 429) return NextResponse.json({ status: 'error', schemaVersion: 1, code: 'quota_limit_reached', retryDisposition: 'wait_quota', error: 'Your scan allowance is exhausted. Please wait before trying again.', requestId, quota: reservation.quota, ...reservation.quota }, { status: 429, headers: { 'Retry-After': String(reservation.quota.retryAfterSeconds), 'Cache-Control': 'no-store' } });
      stage = 'analysis';
      let result: Record<string, unknown>, status = 200;
      try {
        // A known failure after reservation must also finalize the attempt.
        const profile = await adminDb!.collection('profiles').doc(identity.uid).get();
        const allergens = profile.data()?.allergens || [];
        // Full Sharp pixel decoding runs only after admission and rate-limit reservation.
        const image = await validateImagePayload(parsed.data.image, false);
        if (!image.valid) throw new ApiError(image.httpStatus || 400, image.code || 'invalid_image', image.error || 'Invalid image.');
        // Reserve ~8s of the 60s route budget for pre-work and final Firestore persistence (EI-124, RE-004).
        const validated = ProductAnalysisOutputSchema.safeParse(await analyze(image.normalized!, { requestId, deadline: started + 52_000 }));
        if (!validated.success) throw new ApiError(502, 'invalid_ai_output', 'The analysis response was invalid.');
        const analysis = validated.data;
        if (analysis.status !== 'success') throw new ApiError(422, analysis.status === 'unreadable' ? 'label_unreadable' : 'no_food_data', 'No readable ingredients or nutrition panel were found. Try a clearer label photo.');
        analysis.warnings = [...analysis.warnings, ...preferenceWarnings(
          analysis.ingredients,
          allergens,
          analysis.allergenEvidence.containsStatements,
          analysis.allergenEvidence.mayContainStatements,
        )];
        result = { ...analysis, schemaVersion: 1, scanId: reservation.id, requestId };
      } catch (error) {
        const failure = apiFailure(error, requestId);
        status = failure.status;
        result = await failure.json();
      }
      stage = 'persistence';
      const completed = await store.finish(identity, key, result, status);
      console.info(JSON.stringify({ event: 'scan_complete', requestId, status, code: status === 200 ? 'success' : result.code, stage: status === 200 ? 'persistence' : 'analysis', durationMs: Date.now() - started }));
      return NextResponse.json(completed, { status, headers: { 'Cache-Control': 'no-store' } });
    } catch (error) {
      console.warn(JSON.stringify({ event: 'scan_failed', requestId, stage, code: error instanceof ApiError ? error.code : 'internal_error', durationMs: Date.now() - started }));
      return apiFailure(error, requestId);
    }
  };
}
