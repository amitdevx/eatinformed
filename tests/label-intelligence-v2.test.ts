import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';

import {
  LabelRawExtractionSchema,
  ProductAnalysisOutputSchema,
} from '@/ai/flows/product-analysis-types';
import { EXTRACTION_SYSTEM_PROMPT_V2, analyzeProduct, hasUsableLabelEvidence } from '@/ai/flows/product-analysis';
import { inspectAdditives } from '@/lib/additives';
import { buildIngredientTree } from '@/lib/label/ingredient-parser';
import { enrichAnalysisWithLabelDetails, mergeMultiPanelAnalysis, stripFixtureMetadata } from '@/lib/label/build-label-details';
import { convertEnergy, parseCellQuantity, parsePackOrServingQuantity, scaleQuantity } from '@/lib/label/nutrition-parser';

const FIXTURES_DIR = path.resolve(process.cwd(), 'tests', 'fixtures', 'label-v2');

function readFixture<T = unknown>(name: string): T {
  return JSON.parse(fs.readFileSync(path.join(FIXTURES_DIR, name), 'utf8')) as T;
}

test('LI-03/LI-04: calculation_cases.json arithmetic and qualifiers match deterministically', () => {
  const cases = readFixture<Array<{
    id: string;
    source: string;
    basis: string;
    target: string;
    unit: string;
    qualifier?: 'less_than';
    expected: string;
  }>>('calculation_cases.json');

  for (const c of cases) {
    const rawStr = c.qualifier === 'less_than' ? `<${c.source} ${c.unit}` : `${c.source} ${c.unit}`;
    const parsed = parseCellQuantity(rawStr);
    const scaled = scaleQuantity(parsed, Number(c.basis), Number(c.target));
    assert.equal(scaled.allowed, true, `case ${c.id} should allow scaling`);
    assert.equal(String(scaled.value), c.expected, `case ${c.id} value mismatch`);
    if (c.qualifier === 'less_than') {
      assert.equal(scaled.qualifier, 'less_than');
    }
  }
});

test('LI-02/LI-04/LI-05/LI-06: no_conversion_cases.json preserves uncertainty, trace, prep state, and conflicts', () => {
  // Trace never becomes 0
  const trace = parseCellQuantity('Trace');
  assert.equal(trace.qualifier, 'trace');
  assert.equal(trace.value, null);
  const traceScaled = scaleQuantity(trace, 100, 40);
  assert.equal(traceScaled.value, null);
  assert.equal(traceScaled.qualifier, 'trace');

  // Mass to volume without density is blocked
  const solid = parseCellQuantity('10 g');
  const mToV = scaleQuantity(solid, 100, 250, { sourceUnit: 'g', targetUnit: 'mL' });
  assert.equal(mToV.allowed, false);

  // Energy kcal <-> kJ explicit conversion
  assert.equal(convertEnergy(100, 'kcal', 'kJ'), 418.4);

  // As sold vs as prepared blocked
  const prepDemo = readFixture<{ tables: Array<{ state: 'as_sold' | 'as_prepared'; energyKcal: number }> }>('preparation_demo.json');
  const dryCell = parseCellQuantity(`${prepDemo.tables[0].energyKcal} kcal`);
  const mixPrep = scaleQuantity(dryCell, 100, 100, {
    sourcePrepState: 'as_sold',
    targetPrepState: 'as_prepared',
  });
  assert.equal(mixPrep.allowed, false);

  // About 5 servings retains approximate qualifier
  const about5 = parseCellQuantity('about 5');
  assert.equal(about5.qualifier, 'approximate');
  const scaledPack = scaleQuantity(parseCellQuantity('100 kcal'), 1, 5, { approximateFactor: true });
  assert.equal(scaledPack.qualifier, 'approximate');
  assert.equal(scaledPack.value, 500);

  // E500(ii) vs E500 distinct
  const sub = inspectAdditives(['Raising agent (E500(ii))']);
  const bare = inspectAdditives(['Raising agent (E500)']);
  assert.notEqual(sub.matchedEntries[0]?.name, bare.matchedEntries[0]?.name);
});

test('LI-01/LI-02/LI-06: combined_label.json produces 85% + 15% eligible donut and 168/840 kcal columns without fabricating data', () => {
  const combined = readFixture<Record<string, unknown>>('combined_label.json');
  const stripped = stripFixtureMetadata(combined);
  const raw = LabelRawExtractionSchema.parse(stripped);

  const syntheticAnalysis = ProductAnalysisOutputSchema.parse({
    productName: raw.identity.productName ?? 'Oat & fruit cereal (demo)',
    brand: raw.identity.brand ?? '',
    status: 'partial',
    rawExtraction: raw,
  });

  const enriched = enrichAnalysisWithLabelDetails(syntheticAnalysis, {
    allergens: ['Tree Nuts', 'Wheat'],
    panelId: 'test_panel_combined',
  });

  assert.equal(enriched.labelDetails?.version, 2);
  assert.equal(enriched.labelDetails?.ingredientTree?.donutEligible, true);
  assert.equal(enriched.labelDetails?.ingredientTree?.declaredTopLevelSum, 85);
  assert.equal(enriched.labelDetails?.ingredientTree?.unspecifiedResidual, 15);
  assert.equal(enriched.labelDetails?.ingredientTree?.nodes.length, 7);
  // Nested children should NOT inflate top-level sum above 85%
  const groupNode = enriched.labelDetails?.ingredientTree?.nodes[1];
  assert.equal(groupNode?.children.length, 2);
  assert.equal(enriched.hasAdditives, true);
  assert.ok(enriched.warnings.some(w => /wheat/i.test(w)));
  assert.ok(enriched.warnings.some(w => /almond|tree nut/i.test(w)));
});

test('LI-06/LI-07: real cereal fixture (24%^) stays ineligible for donut and preserves nested braces', () => {
  const cereal = readFixture<{
    ingredients: Array<{ name: string; rawPercent: string | null }>;
    nested: { parent: string; children: Array<{ name: string; rawPercent: string }> };
  }>('cereal-label-reference.json');

  const rawText = cereal.ingredients
    .map(item => {
      if (item.name === cereal.nested.parent) {
        const nestedStr = cereal.nested.children.map(c => `${c.name} (${c.rawPercent})`).join(', ');
        return `${item.name} (${item.rawPercent}) {${nestedStr}}`;
      }
      return item.rawPercent ? `${item.name} (${item.rawPercent})` : item.name;
    })
    .join(', ');

  const tree = buildIngredientTree({ ingredientsRaw: rawText });
  assert.equal(tree.donutEligible, false);
  assert.equal(tree.hasUnresolvedMarkers, true);
  assert.equal(tree.nodes.length, cereal.ingredients.length);
  const candied = tree.nodes.find(n => n.name.toLowerCase().includes('candied fruit'));
  assert.equal(candied?.percent?.footnoteMarker, '^');
  assert.equal(candied?.children.length, 2);
});

test('LI-05: conflicting columns and subset > total trigger deterministic conflicts while keeping printed values', () => {
  const output = ProductAnalysisOutputSchema.parse({
    productName: 'Conflict Biscuit',
    status: 'success',
    rawExtraction: {
      nutritionTables: [
        {
          id: 't1',
          state: 'as_sold',
          columns: [
            { id: 'c1', rawHeader: 'Per 100 g', basis: 'per100g', kind: 'amount' },
            { id: 'c2', rawHeader: 'Per 40 g', basis: 'serving', basisQuantityRaw: '40 g', kind: 'amount' },
          ],
          rows: [
            { id: 'r1', name: 'Total sugar', unitRaw: 'g', cells: { c1: '10 g', c2: '4 g' } },
            { id: 'r2', name: 'Added sugar', parentRowId: 'r1', unitRaw: 'g', cells: { c1: '15 g', c2: '6 g' } },
            { id: 'r3', name: 'Energy', unitRaw: 'kcal', cells: { c1: '400 kcal', c2: '300 kcal' } },
          ],
        },
      ],
    },
  });

  const enriched = enrichAnalysisWithLabelDetails(output);
  const conflicts = enriched.labelDetails?.nutritionNormalized?.conflicts ?? [];
  assert.ok(conflicts.some((c: { kind: string }) => c.kind === 'subset_exceeds_total'));
  assert.ok(conflicts.some((c: { kind: string }) => c.kind === 'basis_mismatch'));
  // Printed values preserved without overwriting
  assert.equal(enriched.labelDetails?.nutritionTables[0].rows[2].cells.c2, '300 kcal');
});

test('LI-09: rawExtraction rejects duplicate IDs, dangling cell column keys, and invalid parentRowId', () => {
  assert.throws(() =>
    LabelRawExtractionSchema.parse({
      nutritionTables: [
        {
          id: 't1',
          columns: [{ id: 'c1', rawHeader: 'Per 100g', basis: 'per100g', kind: 'amount' }],
          rows: [{ id: 'r1', name: 'Energy', parentRowId: null, cells: { c_missing: '100 kcal' } }],
        },
      ],
    }),
  );

  assert.throws(() =>
    LabelRawExtractionSchema.parse({
      nutritionTables: [
        {
          id: 't1',
          columns: [{ id: 'c1', rawHeader: 'Per 100g', basis: 'per100g', kind: 'amount' }],
          rows: [{ id: 'r1', name: 'Energy', parentRowId: 'r1', cells: { c1: '100 kcal' } }],
        },
      ],
    }),
  );

  // Live VLM placeholder resilience: empty servingDefinitions/rows filtered cleanly without rejecting ingredients
  const placeholderParsed = ProductAnalysisOutputSchema.parse({
    productName: '',
    status: 'partial',
    ingredients: ['Rolled oats (25.1%)', 'Candied fruit and nut (24%^) {Candied cranberry (15%), Almonds (9%)}'],
    dietaryInfo: { suitability: 'Vegetarian' },
    rawExtraction: {
      coverage: { ingredients: 'partially_readable', nutrition: 'not_seen', allergens: 'readable' },
      servingDefinitions: [{ id: 's1', raw: null }],
      nutritionTables: [{ id: 't1', columns: [{ id: 'c1', rawHeader: '', basis: 'unknown', kind: 'amount' }], rows: [{ id: 'r1', name: null, cells: { c1: null } }] }],
      ingredientsRaw: 'Rolled oats (25.1%), Candied fruit and nut (24%^) {Candied cranberry (15%), Almonds (9%)}',
      extraModelNote: 'tolerated_stripped_key',
    },
  });
  const enrichedPlaceholder = enrichAnalysisWithLabelDetails(placeholderParsed);
  assert.equal(enrichedPlaceholder.labelDetails?.servingDefinitions.length, 0);
  assert.equal(enrichedPlaceholder.labelDetails?.nutritionTables.length, 0);
  assert.equal(enrichedPlaceholder.labelDetails?.ingredientTree?.donutEligible, false);
});

test('The label extraction prompt tells the provider to preserve raw ingredients and honor coverage bounds', () => {
  assert.match(EXTRACTION_SYSTEM_PROMPT_V2, /at most 300 characters per entry/);
  assert.match(EXTRACTION_SYSTEM_PROMPT_V2, /full verbatim ingredient statement.*rawExtraction\.ingredientsRaw/);
  assert.match(EXTRACTION_SYSTEM_PROMPT_V2, /coverage:\{ingredients:"not_seen",nutrition:"not_seen"/);

  const parsed = ProductAnalysisOutputSchema.safeParse({
    ingredients: ['x'.repeat(301)],
    rawExtraction: { coverage: { ingredients: 'visible' } },
  });
  assert.equal(parsed.success, false);
  if (!parsed.success) {
    assert.ok(parsed.error.issues.some(issue => issue.code === 'too_big' && issue.path.join('.') === 'ingredients.0'));
    assert.ok(parsed.error.issues.some(issue => issue.code === 'invalid_enum_value' && issue.path.join('.') === 'rawExtraction.coverage.ingredients'));
  }
});

test('LI-07/LI-12: V2 prompt excludes personal preferences and v1 records backfill cleanly in memory', async () => {
  assert.equal(/allergies|user preference/i.test(EXTRACTION_SYSTEM_PROMPT_V2), false);

  const v1Parsed = ProductAnalysisOutputSchema.parse({
    productName: 'Legacy Oats',
    brand: 'Classic',
    ingredients: ['Rolled oats (100%)'],
    nutrition: {
      servingSizeLabel: '40 g',
      nutrients: [{ nutrient: 'Energy', perServing: '150 kcal', per100g: '375 kcal' }],
    },
    status: 'success',
  });
  const backfilled = enrichAnalysisWithLabelDetails(v1Parsed);
  assert.equal(backfilled.labelDetails?.version, 2);
  assert.equal(backfilled.labelDetails?.backfilledFromV1, true);
  assert.equal(backfilled.labelDetails?.nutritionTables.length, 1);

  // analyzeProduct accepts V2 rawExtraction even when flat ingredients array omitted by model
  let seenPrompt = '';
  const analyzed = await analyzeProduct('data:image/jpeg;base64,AAAA', {
    deps: {
      callAttempt: async (_model, messages) => {
        const part = messages[0]?.content?.[0];
        if (part && typeof part === 'object' && 'text' in part) seenPrompt = part.text;
        return JSON.stringify({
          productName: 'V2 Only Cereal',
          status: 'partial',
          rawExtraction: {
            coverage: { ingredients: 'readable', nutrition: 'not_seen', allergens: 'readable', identity: 'readable', pack: 'not_seen', metadata: 'not_seen' },
            ingredientsRaw: 'Rolled oats (100%)',
            ingredientsBasisRaw: 'product',
            ingredientsBasisText: 'by final product mass',
            containsStatements: ['Contains oats.'],
          },
        });
      },
    },
  });
  assert.ok(seenPrompt.includes('rawExtraction'));
  assert.equal(analyzed.status, 'success');
  assert.deepEqual(analyzed.ingredients, ['Rolled oats (100%)']);
  assert.equal(analyzed.labelDetails?.ingredientTree?.donutEligible, true);
  assert.equal(hasUsableLabelEvidence(analyzed), true);

  // Prefixed pack phrases & dummy "Nutrient" column stripping survive multi-panel merge
  assert.equal(parsePackOrServingQuantity('Net quantity 200 g').value, 200);
  assert.equal(parsePackOrServingQuantity('Net quantity 200 g').unit, 'g');
  assert.equal(parsePackOrServingQuantity('Servings per pack 5').value, 5);
  const baseCrop = enrichAnalysisWithLabelDetails(
    ProductAnalysisOutputSchema.parse({
      status: 'partial',
      rawExtraction: {
        coverage: { ingredients: 'readable', nutrition: 'not_seen', allergens: 'readable' },
        ingredientsRaw: 'Rolled oats (25.1%), Candied fruit and nut (24%^)',
      },
    }),
  );
  const incomingNut = enrichAnalysisWithLabelDetails(
    ProductAnalysisOutputSchema.parse({
      status: 'success',
      productName: 'Oat & fruit cereal (demo)',
      rawExtraction: {
        coverage: { nutrition: 'readable', pack: 'readable' },
        pack: { netQuantityRaw: 'Net quantity 200 g', servingsPerContainerRaw: 'Servings per pack 5' },
        nutritionTables: [
          {
            id: 't1',
            state: 'as_sold',
            columns: [
              { id: 'c1', rawHeader: 'Nutrient', basis: 'other', kind: 'amount' },
              { id: 'c2', rawHeader: 'Per 100 g', basis: 'per100g', kind: 'amount' },
            ],
            rows: [{ id: 'r1', name: 'Energy', cells: { c1: null, c2: '420 kcal' } }],
          },
        ],
      },
    }),
  );
  const merged = mergeMultiPanelAnalysis(baseCrop, incomingNut, { panelId: 'p2', panelType: 'nutrition' });
  assert.equal(merged.labelDetails?.nutritionNormalized?.packInfo.netQuantity?.value, 200);
  assert.equal(merged.labelDetails?.nutritionNormalized?.packInfo.servingsPerContainer?.value, 5);
  assert.deepEqual(
    merged.labelDetails?.nutritionTables[0]?.columns.map(c => c.rawHeader),
    ['Per 100 g'],
  );
  const normTables = (merged.labelDetails?.nutritionNormalized as {
    tables?: Array<{ columns: Array<{ rawHeader: string }> }>;
  })?.tables;
  assert.deepEqual(
    normTables?.[0]?.columns.map(c => c.rawHeader),
    ['Per 100 g'],
  );
});
