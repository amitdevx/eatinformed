import { expect, test } from '@playwright/test';
import { interceptGuestSignIn } from './guest-auth-fixture';

test('Guest recovery keeps the original Firebase account when linking an email', async ({ page }) => {
  const uid = 'legacy-guest-browser-fixture';
  await interceptGuestSignIn(page, uid);
  await page.route('**/api/profile', route => route.fulfill({ json: { profile: {} } }));
  let linkingAttempts = 0;
  let firstGuestToken: string | undefined;

  await page.route('https://identitytoolkit.googleapis.com/**/accounts:signUp*', async route => {
    const body = route.request().postDataJSON();
    if (!body.idToken) return route.fallback();
    expect(body.email).toBe(linkingAttempts === 0 ? 'used@example.test' : 'recovery@example.test');
    expect(typeof body.idToken).toBe('string');
    const claims = JSON.parse(Buffer.from(body.idToken.split('.')[1], 'base64url').toString());
    expect(claims.sub).toBe(uid);
    linkingAttempts++;
    if (!firstGuestToken) {
      firstGuestToken = body.idToken;
      await route.fulfill({ status: 400, json: { error: { code: 400, message: 'EMAIL_EXISTS' } } });
      return;
    }
    expect(body.idToken).toBe(firstGuestToken);
    await route.fulfill({
      json: { localId: uid, idToken: body.idToken, refreshToken: 'browser-fixture', expiresIn: '3600' },
    });
  });

  await page.goto('/legacy-guest');
  await expect(page.getByText(/No guest session was found/)).toBeVisible();
  await expect(page.getByRole('button', { name: 'Save guest account' })).toHaveCount(0);
  await page.goto('/login');
  const recoveryLink = page.getByRole('link', { name: 'Recover a guest account from the old site' });
  await expect(recoveryLink).toHaveAttribute('href', 'https://eatinformed.amitdevx.tech/legacy-guest');
  await page.getByRole('button', { name: 'Continue as Guest' }).click();
  await expect(page).toHaveURL(/\/check$/);

  await page.goto('/legacy-guest');
  await page.getByLabel('Email', { exact: true }).fill('used@example.test');
  await page.getByLabel('Password', { exact: true }).fill('guest-recovery-password');
  const save = page.getByRole('button', { name: 'Save guest account' });
  await save.click();
  await expect(page.getByText(/email is already in use/)).toBeVisible();
  await page.getByLabel('Email', { exact: true }).fill('recovery@example.test');
  await save.click();
  await expect(page.getByRole('status')).toHaveText(/guest account is linked/);
  await expect(page.getByRole('link', { name: 'Sign in on the new site' })).toHaveAttribute('href', 'https://eatinformed.amitdevx.me/login');
  expect(linkingAttempts).toBe(2);
});
