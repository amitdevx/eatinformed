import assert from 'node:assert/strict';
import test from 'node:test';
import { unstable_doesMiddlewareMatch } from 'next/experimental/testing/server';
import { NextRequest } from 'next/server';
import { PRODUCTION_SITE_URL } from '../src/lib/constants';
import { config, proxy } from '../src/proxy';

const legacyHost = 'eatinformed.amitdevx.tech';
const matches = (url: string, host = legacyHost) =>
  unstable_doesMiddlewareMatch({ config, nextConfig: {}, url, headers: { host } });

test('Legacy public reads redirect to the canonical host with their path and query', () => {
  for (const path of ['/', '/support?topic=scan', '/robots.txt', '/sitemap.xml']) {
    assert.equal(matches(path), true, path);
    for (const method of ['GET', 'HEAD']) {
      const response = proxy(new NextRequest(`https://${legacyHost}${path}`, { method }));
      assert.equal(response.status, 308);
      assert.equal(response.headers.get('location'), PRODUCTION_SITE_URL + path);
    }
    assert.equal(matches(path, new URL(PRODUCTION_SITE_URL).host), false, path);
  }
  assert.equal(matches('/', 'eatinformedXamitdevx.tech'), false);
});

test('Legacy API and auth callbacks stay on their original host', () => {
  for (const path of ['/api', '/api/history', '/__/auth/handler', '/__/auth/iframe', '/mobile-auth', '/legacy-guest', '/_next/static/app.js']) {
    assert.equal(matches(path), false, path);
  }
  for (const method of ['POST', 'DELETE', 'OPTIONS']) {
    assert.equal(proxy(new NextRequest(`https://${legacyHost}/support`, { method })).headers.get('location'), null);
  }
});
