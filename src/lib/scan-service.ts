import { createHash, randomUUID } from 'crypto';
import { NextRequest, NextResponse } from 'next/server';
import { z } from 'zod';
import { authenticate, checkOrigin, readJson, type Identity } from './request';
import { ApiError } from './api-error';
import { getScanStore } from './quota';
import { inspectAdditives } from './additives';
import { prevalidateImageUri, validateImagePayload } from './image-validation';
import { adminDb } from './firebase-admin';
import { enrichAnalysisWithLabelDetails } from './label/build-label-details';
import { isNimConfigured } from '@/ai/nim';
import { ProductAnalysisOutputSchema } from '@/ai/flows/product-analysis-types';
import { analyzeProduct } from '@/ai/flows/product-analysis';
import { requireGuestAbuseSignal } from './abuse-signal';

export type RetryDisposition = 'same_key' | 'new_attempt' | 'wait_quota' | 'reauth';

export function classifyRetryDisposition(status: number, code: string, stage?: string): RetryDisposition {
  if (status === 401) return 'reauth';
  if (status === 429) return 'wait_quota';
  if (status === 409 && (code === 'scan_in_progress' || code === 'operation_completed')) return 'same_key';
  if (stage === 'persistence' && code !== 'account_deleting') return 'same_key';
  if (code === 'internal_error' || code === 'store_unavailable') return 'same_key';
  return 'new_attempt';
}

export function apiFailure(
  error: unknown,
  requestId: string,
  options: { stage?: string; retryDispositionOverride?: RetryDisposition } = {},
) {
  const known = error instanceof ApiError;
  const status = known ? error.status : 500;
  const code = known ? error.code : 'internal_error';
  return NextResponse.json({
    status: 'error',
    schemaVersion: 1,
    requestId,
    code,
    retryDisposition: options.retryDispositionOverride ?? classifyRetryDisposition(status, code, options.stage),
    error: known ? error.message : 'The service could not complete this request. Please try again.',
  }, { status, headers: { 'Cache-Control': 'no-store' } });
}

// Dependencies are supplied only in isolated tests, never selected from a request.
export function createScanHandler(analyze = analyzeProduct) {
  return async (request: NextRequest) => {
    const requestId = randomUUID(), started = Date.now();
    const stageMs: Record<string, number> = {};
    let stageStarted = performance.now();
    const mark = (name: string) => {
      const now = performance.now();
      stageMs[name] = Math.round(now - stageStarted);
      stageStarted = now;
    };
    let stage = 'authentication';
    let identity: Identity | null = null;
    let key: string | null = null;
    let store: ReturnType<typeof getScanStore> | null = null;
    try {
      checkOrigin(request);
      identity = await authenticate(request);
      if (identity.isGuest) requireGuestAbuseSignal(request);
      mark('authentication');
      stage = 'validation';
      const parsed = z.object({ image: z.string() }).strict().safeParse(await readJson(request));
      if (!parsed.success) throw new ApiError(400, 'invalid_input', 'Provide exactly one image.');
      key = request.headers.get('idempotency-key');
      if (!key || !/^[a-zA-Z0-9_-]{16,128}$/.test(key)) throw new ApiError(400, 'invalid_idempotency_key', 'A valid Idempotency-Key is required.');
      if (analyze === analyzeProduct && !isNimConfigured()) throw new ApiError(503, 'ai_offline', 'Food analysis is temporarily unavailable.');
      store = getScanStore();
      // Cheap URI/base64 bounds check before debiting customer quota or running Sharp pixel decode (RE-010).
      const pre = prevalidateImageUri(parsed.data.image);
      if (!pre.valid) {
        const rejected = await store.recordRejectedAttempt(identity, key);
        if (!rejected.allowed) {
          return NextResponse.json(
            {
              status: 'error',
              schemaVersion: 1,
              code: 'attempt_throttled',
              retryDisposition: 'wait_quota',
              error: 'Too many invalid scan attempts. Please wait before trying again.',
              requestId,
              quota: rejected.quota,
              customerQuota: rejected.quota,
              attemptThrottle: rejected.attemptThrottle,
              retryAfterSeconds: rejected.attemptThrottle.retryAfterSeconds,
              nextAvailableAt: rejected.attemptThrottle.nextAvailableAt,
            },
            { status: 429, headers: { 'Retry-After': String(rejected.attemptThrottle.retryAfterSeconds), 'Cache-Control': 'no-store' } },
          );
        }
        throw new ApiError(pre.httpStatus, pre.code, pre.error);
      }
      mark('validation');
      stage = 'quota';
      const reservation = await store.reserve(identity, key,
        createHash('sha256').update(parsed.data.image).digest('hex'));
      mark('quota');
      if (reservation.replay) {
        return NextResponse.json(
          {
            ...reservation.replay,
            quota: reservation.quota,
            customerQuota: reservation.quota,
            attemptThrottle: reservation.attemptThrottle,
            requestId,
            idempotentReplay: true,
          },
          { status: reservation.status, headers: { 'Cache-Control': 'no-store' } },
        );
      }
      if (reservation.status === 429) {
        const isAttemptThrottle = reservation.throttledBy === 'attempt_throttle';
        const retryAfterSeconds = isAttemptThrottle
          ? reservation.attemptThrottle.retryAfterSeconds
          : reservation.quota.retryAfterSeconds;
        const nextAvailableAt = isAttemptThrottle
          ? reservation.attemptThrottle.nextAvailableAt
          : reservation.quota.nextAvailableAt;
        return NextResponse.json(
          {
            status: 'error',
            schemaVersion: 1,
            code: isAttemptThrottle ? 'attempt_throttled' : 'quota_limit_reached',
            retryDisposition: 'wait_quota',
            error: isAttemptThrottle
              ? 'Too many scan attempts in a short period. Please wait before trying again.'
              : 'Your scan allowance is exhausted. Please wait before trying again.',
            requestId,
            quota: reservation.quota,
            customerQuota: reservation.quota,
            attemptThrottle: reservation.attemptThrottle,
            retryAfterSeconds,
            nextAvailableAt,
          },
          { status: 429, headers: { 'Retry-After': String(retryAfterSeconds), 'Cache-Control': 'no-store' } },
        );
      }
      stage = 'analysis';
      let result: Record<string, unknown>, status = 200;
      let preProviderValidationFailure = false;
      try {
        // A known failure after reservation must also finalize the attempt.
        const profile = await adminDb!.collection('profiles').doc(identity.uid).get();
        const allergens = profile.data()?.allergens || [];
        mark('profile');
        // Full Sharp pixel decoding runs only after admission and rate-limit reservation.
        const image = await validateImagePayload(parsed.data.image, false);
        mark('decode');
        if (!image.valid) {
          preProviderValidationFailure = true;
          throw new ApiError(image.httpStatus || 400, image.code || 'invalid_image', image.error || 'Invalid image.');
        }
        // Reserve ~8s of the 60s route budget for pre-work and final Firestore persistence (EI-124, RE-004).
        const validated = ProductAnalysisOutputSchema.safeParse(await analyze(image.normalized!, { requestId, deadline: started + 52_000 }));
        mark('provider');
        if (!validated.success) throw new ApiError(502, 'invalid_ai_output', 'The analysis response was invalid.');
        const baseAnalysis = validated.data;
        if (baseAnalysis.status !== 'success') throw new ApiError(422, baseAnalysis.status === 'unreadable' ? 'label_unreadable' : 'no_food_data', 'No readable ingredients or nutrition panel were found. Try a clearer label photo.');
        const analysis = enrichAnalysisWithLabelDetails(baseAnalysis, {
          allergens,
          panelId: reservation.id,
          panelType: 'primary',
          imageStorage: 'local_only',
          capturedAt: new Date(started).toISOString(),
        });
        const additiveInspection = inspectAdditives(analysis.ingredients, analysis.additives ?? []);
        result = {
          ...analysis,
          additives: additiveInspection.additives,
          additiveDetails: {
            matchedEntries: additiveInspection.matchedEntries,
            unrecognizedCodes: additiveInspection.unrecognizedCodes,
            catalogVersion: additiveInspection.catalogVersion,
          },
          hasAdditives: additiveInspection.hasAdditives,
          schemaVersion: 1,
          scanId: reservation.id,
          requestId,
        };
      } catch (error) {
        const failure = apiFailure(error, requestId);
        status = failure.status;
        result = await failure.json();
      }
      mark('analysis');
      stage = 'persistence';
      const completed = await store.finish(identity, key, result, status, { refundCredit: preProviderValidationFailure });
      mark('persistence');
      console.info(JSON.stringify({ event: 'scan_complete', requestId, status, code: status === 200 ? 'success' : result.code, stage: status === 200 ? 'persistence' : 'analysis', durationMs: Date.now() - started, stageMs }));
      return NextResponse.json(completed, { status, headers: { 'Cache-Control': 'no-store' } });
    } catch (error) {
      if (stage === 'persistence' && store && identity && key) {
        const recovered = await store.lookupOperation(identity, key).catch(() => null);
        if (recovered) {
          return NextResponse.json(
            { ...recovered.payload, requestId, idempotentReplay: true },
            { status: recovered.status, headers: { 'Cache-Control': 'no-store' } },
          );
        }
      }
      console.warn(JSON.stringify({ event: 'scan_failed', requestId, stage, code: error instanceof ApiError ? error.code : 'internal_error', durationMs: Date.now() - started, stageMs }));
      return apiFailure(error, requestId, { stage });
    }
  };
}
