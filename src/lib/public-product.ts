const OFF_BASE = 'https://world.openfoodfacts.org';
const OFF_FIELDS = [
  'code', 'product_name', 'product_name_en', 'brands', 'quantity',
  'ingredients_text', 'ingredients_text_en', 'allergens_tags', 'additives_tags',
  'nutrition_grades', 'nutriments', 'image_front_small_url', 'url',
].join(',');

export function normalizeGtin(value: string): string | null {
  const code = value.trim();
  if (!/^(?:\d{8}|\d{12}|\d{13}|\d{14})$/.test(code)) return null;
  const digits = [...code].map(Number);
  const check = digits.pop()!;
  let sum = 0;
  for (let i = digits.length - 1, weight = 3; i >= 0; i--, weight = weight === 3 ? 1 : 3) {
    sum += digits[i] * weight;
  }
  return (10 - (sum % 10)) % 10 === check ? code : null;
}

function shortText(value: unknown, max = 240): string | null {
  if (typeof value !== 'string') return null;
  const text = value.replace(/[\u0000-\u001f\u007f]/g, ' ').trim().slice(0, max);
  return text || null;
}

function safeImage(value: unknown): string | null {
  if (typeof value !== 'string') return null;
  try {
    const url = new URL(value);
    return url.protocol === 'https:' && url.hostname.endsWith('.openfoodfacts.org') ? url.href : null;
  } catch {
    return null;
  }
}

function tagList(value: unknown): string[] {
  return Array.isArray(value)
    ? value.filter((item): item is string => typeof item === 'string').slice(0, 30).map(item => item.slice(0, 80))
    : [];
}

function nutritionValues(value: unknown): Record<string, number> {
  if (!value || typeof value !== 'object' || Array.isArray(value)) return {};
  const source = value as Record<string, unknown>;
  const fields = [
    'energy-kcal_100g', 'fat_100g', 'saturated-fat_100g', 'carbohydrates_100g',
    'sugars_100g', 'fiber_100g', 'proteins_100g', 'salt_100g',
  ];
  return Object.fromEntries(fields.flatMap(field => {
    const amount = source[field];
    return typeof amount === 'number' && Number.isFinite(amount) && amount >= 0 && amount <= 100000
      ? [[field, amount]]
      : [];
  }));
}

export type PublicProduct = {
  barcode: string;
  name: string | null;
  brand: string | null;
  quantity: string | null;
  ingredients: string | null;
  allergens: string[];
  additives: string[];
  nutritionGrade: string | null;
  nutritionPer100g: Record<string, number>;
  imageUrl: string | null;
  sourceUrl: string;
};

export async function lookupPublicProduct(
  barcode: string,
  fetcher: typeof fetch = fetch,
): Promise<PublicProduct | null> {
  const url = new URL(`/api/v3/product/${encodeURIComponent(barcode)}`, OFF_BASE);
  url.searchParams.set('fields', OFF_FIELDS);
  url.searchParams.set('product_type', 'food');
  const response = await fetcher(url, {
    headers: {
      Accept: 'application/json',
      'User-Agent': 'EatInformed/2.3 (https://eatinformed.amitdevx.me)',
    },
    signal: AbortSignal.timeout(8000),
    cache: 'no-store',
  });
  if (response.status === 404) return null;
  if (!response.ok) throw new Error(`Product reference service returned ${response.status}.`);
  const length = Number(response.headers.get('content-length'));
  if (Number.isFinite(length) && length > 256 * 1024) throw new Error('Product reference response was too large.');
  const payload = await response.json() as Record<string, unknown>;
  if (payload.status !== 'success' || !payload.product || typeof payload.product !== 'object') return null;
  const product = payload.product as Record<string, unknown>;
  if (String(product.code ?? payload.code ?? '') !== barcode) return null;
  const sourceUrl = `https://world.openfoodfacts.org/product/${barcode}`;
  const grade = shortText(product.nutrition_grades, 1)?.toLowerCase() ?? null;
  return {
    barcode,
    name: shortText(product.product_name_en) ?? shortText(product.product_name),
    brand: shortText(product.brands),
    quantity: shortText(product.quantity, 100),
    ingredients: shortText(product.ingredients_text_en) ?? shortText(product.ingredients_text, 1600),
    allergens: tagList(product.allergens_tags),
    additives: tagList(product.additives_tags),
    nutritionGrade: grade && /^[a-e]$/.test(grade) ? grade : null,
    nutritionPer100g: nutritionValues(product.nutriments),
    imageUrl: safeImage(product.image_front_small_url),
    sourceUrl,
  };
}
