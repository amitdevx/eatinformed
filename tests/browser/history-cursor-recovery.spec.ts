import { expect, test } from '@playwright/test';

import { interceptGuestSignIn } from './guest-auth-fixture';

test.beforeEach(async ({ page }) => {
  await interceptGuestSignIn(page, 'history-browser-fixture');
  await page.route('**/api/profile', route => route.fulfill({ json: { profile: {} } }));
});

test('Guest History reloads its first page after another session clears history', async ({ page }) => {
  let cleared = false;
  const requests: (string | null)[] = [];
  await page.route('**/api/history?*', async route => {
    const cursor = new URL(route.request().url()).searchParams.get('cursor');
    requests.push(cursor);
    if (cursor !== null) {
      cleared = true;
      await route.fulfill({ status: 409, json: { code: 'history_changed' } });
      return;
    }
    await route.fulfill({
      json: {
        items: [{
          id: (cleared ? 'b' : 'a').repeat(64),
          productName: cleared ? 'Current scan' : 'Cleared scan',
          timestamp: 1_800_000_000_000,
          rating: null,
        }],
        nextCursor: cleared ? null : 'stale-cursor',
      },
    });
  });

  await page.goto('/login');
  await page.getByRole('button', { name: 'Continue as Guest' }).click();
  await expect(page.getByRole('button', { name: /^Cleared scan/ })).toBeVisible();
  await page.getByRole('button', { name: 'Load older scans' }).click();
  await expect(page.getByRole('button', { name: /^Current scan/ })).toBeVisible();
  await expect(page.getByRole('button', { name: /^Cleared scan/ })).toHaveCount(0);
  await expect(page.getByRole('button', { name: 'Load older scans' })).toHaveCount(0);
  expect(requests.slice(-2)).toEqual(['stale-cursor', null]);
});

test('History delete requires confirmation and preserves records when bulk deletion fails', async ({ page }) => {
  const scan = { id: 'a'.repeat(64), productName: 'Saved scan', timestamp: 1_800_000_000_000, rating: null };
  const secondScan = { ...scan, id: 'b'.repeat(64), productName: 'Another scan' };
  let items = [scan, secondScan];
  let failBulk = true;
  const deletes: string[] = [];
  await page.route('**/api/history?*', async route => {
    if (route.request().method() !== 'DELETE') {
      await route.fulfill({ json: { items, nextCursor: null } });
      return;
    }
    const query = new URL(route.request().url()).search;
    deletes.push(query);
    if (query === '?all=true' && failBulk) {
      await route.fulfill({ status: 503, json: { code: 'store_unavailable' } });
    } else {
      items = query === '?all=true' ? [] : items.filter(item => query !== `?id=${item.id}`);
      await route.fulfill({ json: { status: 'success' } });
    }
  });

  await page.goto('/login');
  await page.getByRole('button', { name: 'Continue as Guest' }).click();
  const savedScan = page.getByRole('button', { name: /^Saved scan/ });
  const deleteAll = page.getByRole('button', { name: 'Delete all history', exact: true });
  const dialog = page.getByRole('dialog');
  await expect(savedScan).toBeVisible();
  await deleteAll.click();
  await expect(dialog.getByText(/cannot be undone/)).toBeVisible();
  await dialog.getByRole('button', { name: 'Cancel' }).click();
  await expect(savedScan).toBeVisible();
  expect(deletes).toEqual([]);

  await deleteAll.click();
  await dialog.getByRole('button', { name: 'Delete All History' }).click();
  await expect(page.getByText('Could not clear history', { exact: true })).toBeVisible();
  await expect(savedScan).toBeVisible();
  await expect(deleteAll).toBeEnabled();
  expect(deletes).toEqual(['?all=true']);

  await page.getByRole('button', { name: 'Delete Saved scan', exact: true }).click();
  await dialog.getByRole('button', { name: 'Delete Scan', exact: true }).click();
  await expect(savedScan).toHaveCount(0);
  const anotherScan = page.getByRole('button', { name: /^Another scan/ });
  await expect(anotherScan).toBeVisible();
  failBulk = false;
  await deleteAll.click();
  await dialog.getByRole('button', { name: 'Delete All History' }).click();
  await expect(anotherScan).toHaveCount(0);
  expect(deletes).toEqual(['?all=true', `?id=${scan.id}`, '?all=true']);
});
