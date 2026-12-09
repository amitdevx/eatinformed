import { expect, test } from '@playwright/test';
import { interceptGuestSignIn } from './guest-auth-fixture';

test('UF-015: Navbar sign out surfaces partial cookie failure while redirecting cleanly to login', async ({ page }) => {
  const uid = 'navbar-logout-partial';
  await interceptGuestSignIn(page, uid);
  await page.route('**/api/auth/login', route =>
    route.fulfill({ json: { status: 'success' } }),
  );
  await page.route('**/api/auth/logout', route =>
    route.fulfill({ status: 503, json: { error: 'Logout service unavailable' } }),
  );
  await page.route('**/api/profile', route =>
    route.fulfill({ json: { profile: { name: 'Partial Logout Tester', allergens: [] } } }),
  );
  await page.route('**/api/history?*', route =>
    route.fulfill({ json: { items: [], nextCursor: null, totalScans: 0, historyEpoch: 0 } }),
  );
  await page.route('**/api/scan?quota=true', route =>
    route.fulfill({ json: { status: 'success', quota: { remaining: 5, limit: 5 } } }),
  );

  await page.goto('/login');
  await page.getByRole('button', { name: 'Continue as Guest' }).click();
  await expect(page).toHaveURL(/\/check$/);

  await page.locator('header').getByRole('button').last().click();
  await page.getByRole('menuitem', { name: 'Sign out' }).click();

  await expect(page).toHaveURL(/\/login\?logout_partial=1$/);
  await expect(page.getByText(/server session cleanup could not finish/i)).toBeVisible();
});

test('D7-019: Web panel enrichment displays quarantined status rather than false merged toast', async ({ page }) => {
  const uid = 'web-quarantine-user';
  const baseScanId = 'c'.repeat(64);
  await interceptGuestSignIn(page, uid);
  await page.route('**/api/auth/login', route =>
    route.fulfill({ json: { status: 'success' } }),
  );
  await page.route('**/api/profile', route =>
    route.fulfill({ json: { profile: { name: 'Quarantine Check', allergens: [] } } }),
  );
  await page.route('**/api/scan?quota=true', route =>
    route.fulfill({ json: { status: 'success', quota: { remaining: 5, limit: 5 } } }),
  );
  await page.route('**/api/history?*', async route => {
    const url = new URL(route.request().url());
    if (url.searchParams.get('id') === baseScanId) {
      await route.fulfill({
        json: {
          item: {
            id: baseScanId,
            scanId: baseScanId,
            timestamp: 1_800_000_000_000,
            status: 'partial',
            productName: 'Oat Cereal',
            ingredients: ['Oats'],
            pros: [],
            cons: [],
            warnings: [],
            rating: 4,
            novaGroup: 1,
            labelDetails: {
              version: 2,
              revision: 1,
              completeness: { missingNutritionPanel: true, missingIngredients: false },
              coverage: { ingredients: 'readable', nutrition: 'not_seen', allergens: 'not_assessed', identity: 'readable', pack: 'not_seen', metadata: 'not_seen' },
              sourcePanels: [{ panelId: 'p1', panelType: 'primary', revision: 1, imageStorage: 'local_only' }],
              nutritionTables: [],
              servingDefinitions: [],
            },
          },
        },
      });
      return;
    }
    await route.fulfill({
      json: {
        items: [{ id: baseScanId, productName: 'Oat Cereal', timestamp: 1_800_000_000_000, rating: 4, isSummary: true }],
        nextCursor: null,
        totalScans: 1,
        historyEpoch: 0,
      },
    });
  });
  await page.route('**/api/scan/enrich', route =>
    route.fulfill({
      json: {
        status: 'success',
        scanId: baseScanId,
        productName: 'Oat Cereal',
        ingredients: ['Oats'],
        pros: [],
        cons: [],
        warnings: ['Additional nutrition panel did not match this product identity or pack size and was quarantined without merging its values.'],
        rating: 4,
        novaGroup: 1,
        revision: 2,
        panelQuarantined: true,
        labelDetails: {
          version: 2,
          revision: 2,
          completeness: { missingNutritionPanel: true, missingIngredients: false },
          coverage: { ingredients: 'readable', nutrition: 'not_seen', allergens: 'not_assessed', identity: 'readable', pack: 'not_seen', metadata: 'not_seen' },
          sourcePanels: [
            { panelId: 'p1', panelType: 'primary', revision: 1, imageStorage: 'local_only' },
            { panelId: 'p2', panelType: 'nutrition', revision: 2, imageStorage: 'local_only', quarantined: true },
          ],
          multiPanelConflicts: [
            { field: 'productName', previousValue: 'Oat Cereal', incomingValue: 'Chocolate Bar', panelId: 'p2', quarantined: true },
          ],
          nutritionTables: [],
          servingDefinitions: [],
        },
      },
    }),
  );

  await page.goto('/login');
  await page.getByRole('button', { name: 'Continue as Guest' }).click();
  await expect(page).toHaveURL(/\/check$/);
  await page.getByRole('button', { name: /^Oat Cereal/ }).click();
  await expect(page.getByRole('button', { name: /Add nutrition panel photo/i })).toBeVisible();

  const fileChooserPromise = page.waitForEvent('filechooser');
  await page.getByRole('button', { name: /Add nutrition panel photo/i }).click();
  const fileChooser = await fileChooserPromise;
  await fileChooser.setFiles('public/apple-touch-icon.png');

  await expect(page.getByText('Panel Quarantined', { exact: true })).toBeVisible();
  await expect(page.getByText('Panel Added', { exact: true })).toHaveCount(0);
});
