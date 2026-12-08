import { expect, test } from '@playwright/test';

test('Upload rejects an unsupported file and lets a signed-out user discard a valid image preview', async ({ page }) => {
  const scanCalls: string[] = [];
  page.on('request', request => {
    if (request.method() === 'POST' && new URL(request.url()).pathname === '/api/scan') {
      scanCalls.push(request.url());
    }
  });
  await page.goto('/check');
  const input = page.locator('#file-upload');
  await input.setInputFiles({
    name: 'unsupported.txt',
    mimeType: 'text/plain',
    buffer: Buffer.from('Not an image'),
  });
  await expect(page.getByText('Invalid File Type', { exact: true })).toBeVisible();
  await expect(page.getByRole('img', { name: 'Selected food label preview' })).toHaveCount(0);

  await input.setInputFiles('public/apple-touch-icon.png');
  await expect(page.getByRole('img', { name: 'Selected food label preview' })).toBeVisible();
  await page.getByRole('button', { name: 'Try Again' }).click();
  await expect(page.getByText('Click to upload label image')).toBeVisible();
  await expect(page.getByRole('img', { name: 'Selected food label preview' })).toHaveCount(0);
  expect(scanCalls).toEqual([]);
});
