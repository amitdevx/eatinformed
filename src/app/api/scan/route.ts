import { randomUUID } from 'crypto';
import { NextRequest, NextResponse } from 'next/server';
import { getNimHealth } from '@/ai/nim';
import { authenticate } from '@/lib/request';
import { getScanStore } from '@/lib/quota';
import { apiFailure, createScanHandler } from '@/lib/scan-service';
export const runtime = 'nodejs';
export const maxDuration = 60;
export const dynamic = 'force-dynamic';
export const POST = createScanHandler();
export async function GET(request: NextRequest) {
  const requestId = randomUUID();
  try {
    if (request.nextUrl.searchParams.get('quota') === 'true') {
      const identity = await authenticate(request);
      const status = await getScanStore().inspectStatus(identity);
      return NextResponse.json(
        {
          status: 'success',
          quota: status.quota,
          customerQuota: status.customerQuota,
          attemptThrottle: status.attemptThrottle,
          requestId,
        },
        { headers: { 'Cache-Control': 'no-store' } },
      );
    }
    const aiHealth = getNimHealth();
    return NextResponse.json({ status: 'ok', kind: 'liveness', aiHealth, requestId }, { headers: { 'Cache-Control': 'no-store' } });
  } catch (error) { return apiFailure(error, requestId); }
}
