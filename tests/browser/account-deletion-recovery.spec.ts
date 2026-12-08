import { expect, test } from '@playwright/test';
import { interceptGuestSignIn } from './guest-auth-fixture';

test('Account deletion resumes after a lost response and protects history when cookie clearing fails', async ({ page }) => {
  const uid = 'deletion-browser-fixture';
  await interceptGuestSignIn(page, uid);
  await page.route('**/api/auth/login', route => route.fulfill({
    headers: { 'set-cookie': 'session=deletion-browser-fixture; HttpOnly; SameSite=Lax; Path=/' },
    json: { status: 'success' },
  }));
  let cookieClearAttempts = 0;
  await page.route('**/api/auth/logout', async route => {
    cookieClearAttempts++;
    await route.abort('failed');
  });
  let savedKey: string | undefined;
  let resumed = false;
  let historyRequests = 0;
  await page.route('**/api/history?*', async route => {
    historyRequests++;
    await route.fulfill({
      json: {
        items: [{
          id: 'a'.repeat(64),
          productName: 'Private scan from deleted account',
          timestamp: 1_800_000_000_000,
          rating: null,
        }],
        nextCursor: null,
      },
    });
  });
  await page.route('**/api/profile', async route => {
    if (route.request().method() !== 'DELETE') {
      await route.fulfill({ json: { profile: {} } });
      return;
    }
    const headers = route.request().headers();
    expect(headers['x-deletion-uid']).toBe(uid);
    if (!savedKey) {
      savedKey = headers['x-deletion-key'];
      expect(savedKey).toMatch(/^[a-f0-9]{32}$/);
      expect(headers.authorization).toMatch(/^Bearer /);
      await route.abort('failed');
      return;
    }
    expect(headers['x-deletion-receipt']).toBe(savedKey);
    expect(headers.authorization).toBeUndefined();
    resumed = true;
    await route.fulfill({ json: { status: 'success', uid } });
  });

  await page.goto('/login');
  await page.getByRole('button', { name: 'Continue as Guest' }).click();
  await expect(page).toHaveURL(/\/check$/);
  const privateScan = page.getByRole('button', { name: /^Private scan from deleted account/ });
  await expect(privateScan).toBeVisible();
  await page.goto('/support');
  await page.getByRole('button', { name: 'Delete Account', exact: true }).click();
  await page.getByRole('button', { name: 'Confirm Permanent Deletion' }).click();
  const resume = page.getByRole('button', { name: 'Resume Account Deletion' });
  await expect(resume).toBeEnabled();
  await page.reload();
  await resume.click();
  await expect(page).toHaveURL(/\/login\?deleted=1$/);
  expect(resumed).toBe(true);
  expect(cookieClearAttempts).toBe(1);
  const retainedCookies = await page.context().cookies();
  expect(retainedCookies).toEqual(expect.arrayContaining([
    expect.objectContaining({ name: 'session', value: 'deletion-browser-fixture', httpOnly: true }),
  ]));
  const requestsBeforeBack = historyRequests;
  await page.goBack();
  await expect(page).toHaveURL(/\/check$/);
  await expect(page.getByRole('button', { name: 'Sign in', exact: true })).toBeVisible();
  await expect(privateScan).toHaveCount(0);
  expect(historyRequests).toBe(requestsBeforeBack);
  await page.goto('/support');
  await expect(resume).toHaveCount(0);
  await expect(page.getByRole('button', { name: 'Delete Account', exact: true })).toBeDisabled();
});
