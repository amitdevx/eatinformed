import type { Page } from '@playwright/test';

export async function interceptGuestSignIn(page: Page, uid: string) {
  const claims = { sub: uid, firebase: { sign_in_provider: 'anonymous' } };
  const token = `eyJhbGciOiJub25lIn0.${Buffer.from(JSON.stringify(claims)).toString('base64url')}.fixture`;
  await page.route('https://identitytoolkit.googleapis.com/**', async route => {
    const json = route.request().url().includes('accounts:signUp')
      ? { localId: uid, idToken: token, refreshToken: 'browser-fixture', expiresIn: '3600' }
      : { users: [{ localId: uid, providerUserInfo: [] }] };
    await route.fulfill({ json });
  });
  await page.route('**/api/auth/login', route => route.fulfill({ json: { status: 'success' } }));
}
