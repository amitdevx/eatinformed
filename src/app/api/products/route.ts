import { NextRequest, NextResponse } from 'next/server';
import { lookupPublicProduct, normalizeGtin } from '@/lib/public-product';

export const runtime = 'nodejs';
export const dynamic = 'force-dynamic';

export async function GET(request: NextRequest) {
  const raw = request.nextUrl.searchParams.get('barcode') ?? '';
  const barcode = normalizeGtin(raw);
  if (!barcode) {
    return NextResponse.json({ code: 'invalid_barcode', error: 'Enter a valid 8, 12, 13, or 14 digit product barcode.' }, { status: 400 });
  }
  try {
    const product = await lookupPublicProduct(barcode);
    if (!product) {
      return NextResponse.json({ code: 'product_not_found', error: 'No public product reference was found for this barcode.' }, { status: 404 });
    }
    return NextResponse.json(
      { status: 'success', product, source: 'Open Food Facts', fetchedAt: new Date().toISOString() },
      { headers: { 'Cache-Control': 'public, max-age=0, s-maxage=300, stale-while-revalidate=3600' } },
    );
  } catch (error) {
    const timedOut = error instanceof DOMException && error.name === 'TimeoutError';
    return NextResponse.json(
      { code: timedOut ? 'product_lookup_timeout' : 'product_lookup_unavailable', error: 'Public product lookup is temporarily unavailable. You can still scan the label.' },
      { status: 503, headers: { 'Cache-Control': 'no-store', 'Retry-After': '10' } },
    );
  }
}
