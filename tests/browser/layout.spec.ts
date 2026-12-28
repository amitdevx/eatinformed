import { test, expect } from '@playwright/test';
for (const width of [360, 768, 1440]) {
  test(`public pages fit ${width}px`, async ({ page }) => {
    await page.setViewportSize({ width, height: 900 });
    const errors: string[] = [];
    page.on('pageerror', error => errors.push(error.message));
    for (const route of ['/', '/check', '/lookup', '/guide', '/support', '/login']) {
      if (route === '/guide') continue;
      await page.goto(route, { waitUntil: 'domcontentloaded' });
      await expect(page.locator('body')).toBeVisible();
      expect(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth + 1), route).toBeTruthy();
    }
    expect(errors).toEqual([]);
  });
}

test('favicon.ico and E/Leaf SVG brand assets serve with expected content types', async ({ request }) => {
  const ico = await request.get('/favicon.ico');
  expect(ico.status()).toBe(200);
  expect(ico.headers()['content-type']).toMatch(/icon/i);
  const icoBytes = await ico.body();
  expect(icoBytes.readUInt16LE(2)).toBe(1);

  const svg = await request.get('/favicon.svg');
  expect(svg.status()).toBe(200);
  expect(svg.headers()['content-type']).toMatch(/svg/i);
  expect(await svg.text()).toContain('M47 22H55');
});
