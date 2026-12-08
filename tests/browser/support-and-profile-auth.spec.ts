import { test, expect } from '@playwright/test';

test.describe('Support, login and profile access', () => {
  test('Support and Check pages render and Login shows the email field', async ({
    page,
  }) => {
    const errors: string[] = [];
    page.on('pageerror', err => errors.push(err.message));

    await page.goto('/', { waitUntil: 'domcontentloaded' });
    await page.getByRole('navigation').getByRole('link', { name: 'Support' }).click();
    await expect(page).toHaveURL(/support$/);
    await expect(page.getByRole('heading', { name: 'Support & Community' })).toBeVisible();
    await page.goto('/login', { waitUntil: 'domcontentloaded' });
    await expect(page.locator('body')).toBeVisible();
    await expect(page.locator('input[type="email"]')).toBeVisible();

    await page.goto('/check', { waitUntil: 'domcontentloaded' });
    await expect(page.locator('body')).toBeVisible();
    expect(errors).toEqual([]);
  });

  test('Signed-out profile requests return a structured 401 response', async ({ request }) => {
    const res = await request.get('/api/profile');
    expect(res.status()).toBe(401);
    const json = await res.json();
    expect(json.code).toBe('auth_required');
  });
});
