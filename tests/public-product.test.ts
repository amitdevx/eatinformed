import assert from 'node:assert/strict';
import test from 'node:test';
import { NextRequest } from 'next/server';
import { GET } from '../src/app/api/products/route';
import { lookupPublicProduct, normalizeGtin } from '../src/lib/public-product';

test('public barcode validation accepts GTIN-8/12/13/14 and rejects bad checksums', () => {
  for (const code of ['96385074', '012345678905', '3017624010701', '10012345000017']) {
    assert.equal(normalizeGtin(code), code);
  }
  for (const code of ['', '1234567', '12345678', '3017624010702', 'abcd12345678', '１２３４５６７８']) {
    assert.equal(normalizeGtin(code), null);
  }
});

test('public lookup bounds fields and returns only source-tagged product facts', async () => {
  let target = '';
  let userAgent = '';
  const product = await lookupPublicProduct('3017624010701', async (input, init) => {
    target = String(input);
    userAgent = new Headers(init?.headers).get('User-Agent') ?? '';
    return Response.json({
      code: '3017624010701', status: 'success', product: {
        code: '3017624010701', product_name: '<b>Nutella</b>', brands: 'Ferrero', quantity: '400 g',
        ingredients_text: 'Sugar, hazelnuts', allergens_tags: ['en:milk'], additives_tags: ['en:e322'],
        nutrition_grades: 'e', nutriments: { 'energy-kcal_100g': 539, 'proteins_100g': 6.3, malicious: 999 },
        image_front_small_url: 'https://static.openfoodfacts.org/images/products/test.jpg',
        image_ingredients_url: 'javascript:alert(1)',
      },
    });
  });
  assert.match(target, /fields=code%2Cproduct_name/);
  assert.match(target, /product_type=food/);
  assert.match(userAgent, /^EatInformed\//);
  assert.equal(product?.name, '<b>Nutella</b>');
  assert.deepEqual(product?.nutritionPer100g, { 'energy-kcal_100g': 539, 'proteins_100g': 6.3 });
  assert.equal(product?.imageUrl, 'https://static.openfoodfacts.org/images/products/test.jpg');
  assert.equal(product?.sourceUrl, 'https://world.openfoodfacts.org/product/3017624010701');
});

test('public lookup reports missing product and upstream failures without caching them', async () => {
  assert.equal(await lookupPublicProduct('3017624010701', async () => Response.json({ status: 0 })), null);
  assert.equal(await lookupPublicProduct('0000000000000', async () => new Response('{"status":"failure"}', { status: 404 })), null);
  await assert.rejects(
    lookupPublicProduct('3017624010701', async () => new Response('unavailable', { status: 503 })),
    /returned 503/,
  );
});

test('public product endpoint rejects invalid input before contacting the provider', async () => {
  const response = await GET(new NextRequest('https://eatinformed.amitdevx.me/api/products?barcode=12345678'));
  assert.equal(response.status, 400);
  assert.equal((await response.json()).code, 'invalid_barcode');
});
