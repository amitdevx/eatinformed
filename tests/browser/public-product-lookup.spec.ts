import { expect, test } from '@playwright/test';

test('Public product lookup works without authentication and marks the result as a reference', async ({ page }) => {
  let requestHeaders: Record<string, string> | null = null;
  await page.route('**/api/products?barcode=3017624010701', async route => {
    requestHeaders = route.request().headers();
    await route.fulfill({ json: {
      status: 'success',
      product: {
        barcode: '3017624010701', name: 'Example spread', brand: 'Example foods', quantity: '400 g',
        ingredients: 'Sugar, hazelnuts', allergens: ['en:milk'], additives: [], nutritionGrade: 'e',
        nutritionPer100g: {}, imageUrl: null,
        sourceUrl: 'https://world.openfoodfacts.org/product/3017624010701',
      },
    } });
  });
  await page.goto('/lookup');
  await expect(page.getByRole('heading', { name: 'Look up a barcode' })).toBeVisible();
  await page.getByLabel('Product barcode').fill('3017624010701');
  await page.getByRole('button', { name: 'Look up' }).click();
  await expect(page.getByRole('heading', { name: 'Example spread' })).toBeVisible();
  await expect(page.getByText(/does not verify the package in your hand/)).toBeVisible();
  expect(requestHeaders?.authorization).toBeUndefined();
  expect(requestHeaders?.cookie).toBeUndefined();
});
