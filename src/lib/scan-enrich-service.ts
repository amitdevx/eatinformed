import { createHash, randomUUID } from 'crypto';
import { NextRequest, NextResponse } from 'next/server';
import { z } from 'zod';
import { analyzeProduct } from '@/ai/flows/product-analysis';
import { ProductAnalysisOutputSchema } from '@/ai/flows/product-analysis-types';
import { isNimConfigured } from '@/ai/nim';
import { ApiError } from './api-error';
import { adminDb } from './firebase-admin';
import { prevalidateImageUri, validateImagePayload } from './image-validation';
import { enrichAnalysisWithLabelDetails, MAX_PANELS_PER_SCAN, MAX_SERVINGS_PER_SCAN, MAX_TABLES_PER_SCAN } from './label/build-label-details';
import { getScanStore } from './quota';
import { authenticate, checkOrigin, readJson, type Identity } from './request';
import { apiFailure } from './scan-service';
import { requireGuestAbuseSignal } from './abuse-signal';

const EnrichRequestSchema = z.object({
  baseScanId: z.string().regex(/^[a-f0-9]{64}$/),
  panelType: z.enum(['nutrition', 'ingredients', 'pack', 'other']),
  image: z.string(),
  confirmConflict: z.boolean().optional(),
}).strict();

export function createEnrichHandler(analyze = analyzeProduct) {
  return async (request: NextRequest) => {
    const requestId = randomUUID();
    const started = Date.now();
    let stage = 'authentication';
    let identity: Identity | null = null;
    let key: string | null = null;
    let store: ReturnType<typeof getScanStore> | null = null;

    try {
      checkOrigin(request);
      identity = await authenticate(request);
      if (identity.isGuest) requireGuestAbuseSignal(request);
      stage = 'validation';
      const parsed = EnrichRequestSchema.safeParse(await readJson(request));
      if (!parsed.success) {
        throw new ApiError(400, 'invalid_input', 'Provide baseScanId, panelType, and one image.');
      }
      key = request.headers.get('idempotency-key');
      if (!key || !/^[a-zA-Z0-9_-]{16,128}$/.test(key)) {
        throw new ApiError(400, 'invalid_idempotency_key', 'A valid Idempotency-Key is required.');
      }
      if (analyze === analyzeProduct && !isNimConfigured()) {
        throw new ApiError(503, 'ai_offline', 'Food analysis is temporarily unavailable.');
      }

      store = getScanStore();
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
            {
              status: 429,
              headers: {
                'Retry-After': String(rejected.attemptThrottle.retryAfterSeconds),
                'Cache-Control': 'no-store',
              },
            },
          );
        }
        throw new ApiError(pre.httpStatus, pre.code, pre.error);
      }

      stage = 'quota';
      const requestHash = createHash('sha256')
        .update(`${parsed.data.baseScanId}:${parsed.data.panelType}:${Boolean(parsed.data.confirmConflict)}:`)
        .update(parsed.data.image)
        .digest('hex');

      const reservation = await store.reserve(identity, key, requestHash);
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
      let result: Record<string, unknown>;
      let status = 200;
      let preProviderRefund = false;
      let allergens: string[] = [];
      try {
        const userRef = adminDb!.collection('scanAccounts').doc(identity.uid);
        const [profile, baseDoc] = await Promise.all([
          adminDb!.collection('profiles').doc(identity.uid).get(),
          userRef.collection('history').doc(parsed.data.baseScanId).get(),
        ]);
        allergens = profile.data()?.allergens || [];
        if (!baseDoc.exists) {
          preProviderRefund = true;
          throw new ApiError(404, 'not_found', 'Base scan record was not found for this account.');
        }
        const existingRow = baseDoc.data()!;
        const existingData = (existingRow.data && typeof existingRow.data === 'object' ? existingRow.data : existingRow) as Record<string, unknown>;
        const existingLabel = existingData.labelDetails && typeof existingData.labelDetails === 'object'
          ? (existingData.labelDetails as Record<string, unknown>)
          : null;
        if (
          (Array.isArray(existingLabel?.sourcePanels) && existingLabel.sourcePanels.length >= MAX_PANELS_PER_SCAN) ||
          (Array.isArray(existingLabel?.nutritionTables) && existingLabel.nutritionTables.length >= MAX_TABLES_PER_SCAN) ||
          (Array.isArray(existingLabel?.servingDefinitions) && existingLabel.servingDefinitions.length >= MAX_SERVINGS_PER_SCAN)
        ) {
          preProviderRefund = true;
          throw new ApiError(422, 'panel_limit_reached', 'This scan already reached the maximum number of attached panels or nutrition tables.');
        }

        const image = await validateImagePayload(parsed.data.image, false);
        if (!image.valid) {
          preProviderRefund = true;
          throw new ApiError(image.httpStatus || 400, image.code || 'invalid_image', image.error || 'Invalid image.');
        }

        const validated = ProductAnalysisOutputSchema.safeParse(
          await analyze(image.normalized!, { requestId, deadline: started + 52_000 }),
        );
        if (!validated.success) throw new ApiError(502, 'invalid_ai_output', 'The analysis response was invalid.');
        if (validated.data.status !== 'success') {
          throw new ApiError(
            422,
            validated.data.status === 'unreadable' ? 'label_unreadable' : 'no_food_data',
            'No readable ingredients or nutrition panel were found in the additional photo.',
          );
        }
        result = enrichAnalysisWithLabelDetails(validated.data, {
          allergens,
          panelId: reservation.id,
          panelType: parsed.data.panelType,
          imageStorage: 'local_only',
          capturedAt: new Date(started).toISOString(),
        });
      } catch (error) {
        const failure = apiFailure(error, requestId);
        status = failure.status;
        result = await failure.json();
      }

      stage = 'persistence';
      const settled = await store.finishEnrichment(identity, key, {
        baseScanId: parsed.data.baseScanId,
        panelType: parsed.data.panelType,
        response: result,
        status,
        refundCredit: preProviderRefund,
        allergens,
        confirmConflict: parsed.data.confirmConflict,
      });
      return NextResponse.json(settled.payload, { status: settled.status, headers: { 'Cache-Control': 'no-store' } });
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
      return apiFailure(error, requestId, { stage });
    }
  };
}
