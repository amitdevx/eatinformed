import { NextResponse, type NextRequest } from 'next/server';
import { PRODUCTION_SITE_URL } from './lib/constants';

export function proxy(request: NextRequest) {
  if (request.method !== 'GET' && request.method !== 'HEAD') return NextResponse.next();

  const destination = new URL(PRODUCTION_SITE_URL);
  destination.pathname = request.nextUrl.pathname;
  destination.search = request.nextUrl.search;
  return NextResponse.redirect(destination, 308);
}

export const config = {
  matcher: [{
    // The old hostname must be a regular alias so installed APKs and OAuth callbacks still reach the backend.
    source: '/((?!api(?:/|$)|__|_next|(?:legacy-guest|mobile-auth)(?:/|$)).*)',
    has: [{ type: 'host', value: 'eatinformed\\.amitdevx\\.tech' }],
  }],
};
