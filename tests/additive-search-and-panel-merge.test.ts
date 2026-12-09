import test from 'node:test';
import assert from 'node:assert/strict';

import { ApiError } from '@/lib/api-error';
import { inspectAdditives } from '@/lib/additives';
import {
  MAX_PANELS_PER_SCAN,
  MAX_SERVINGS_PER_SCAN,
  MAX_TABLES_PER_SCAN,
  enrichAnalysisWithLabelDetails,
  mergeMultiPanelAnalysis,
} from '@/lib/label/build-label-details';
import { ProductAnalysisOutputSchema, type ProductAnalysisOutput } from '@/ai/flows/product-analysis-types';

test('MF-005: backend additive inspector matches sodium bicarbonate & soy lecithin aliases without false nutrient hits', () => {
  const bicarb = inspectAdditives(['Wheat Flour', 'Sodium Bicarbonate', 'Vitamin E (Tocopherol)']);
  assert.ok(bicarb.matchedEntries.some(e => e.name.includes('Sodium Hydrogen Carbonate')));
  assert.equal(bicarb.matchedEntries.some(e => e.code === 'E300'), false);

  const lecithin = inspectAdditives(['Sugar', 'Soy Lecithin', 'Cocoa Butter']);
  assert.ok(lecithin.matchedEntries.some(e => e.name.includes('Lecithin') && e.code === 'E322'));
});

test('D7-018: multi-panel enrichment remaps colliding servingId references on incoming nutrition columns', () => {
  const baseAnalysis = ProductAnalysisOutputSchema.parse({
    status: 'partial',
    productName: 'Greek Yogurt',
    ingredients: ['Pasteurized Milk', 'Live Cultures'],
    rawExtraction: {
      coverage: {
        ingredients: 'readable',
        nutrition: 'readable',
        allergens: 'readable',
        identity: 'readable',
        pack: 'readable',
        metadata: 'not_seen',
      },
      servingDefinitions: [
        {
          id: 's1',
          raw: '150 g container',
          metricRaw: '150 g',
          servingsPerContainerRaw: '1',
          prepState: 'as_sold',
        },
      ],
      nutritionTables: [
        {
          id: 't1',
          state: 'as_sold',
          columns: [{ id: 'c1', rawHeader: 'Per 150 g', basis: 'serving', kind: 'amount', servingId: 's1' }],
          rows: [{ id: 'r1', name: 'Protein', unitRaw: 'g', cells: { c1: '15 g' } }],
        },
      ],
    },
  });
  const baseEnriched = enrichAnalysisWithLabelDetails(baseAnalysis) as ProductAnalysisOutput;

  const incomingAnalysis = ProductAnalysisOutputSchema.parse({
    status: 'partial',
    productName: 'Greek Yogurt',
    rawExtraction: {
      coverage: {
        ingredients: 'not_seen',
        nutrition: 'readable',
        allergens: 'not_seen',
        identity: 'readable',
        pack: 'readable',
        metadata: 'not_seen',
      },
      servingDefinitions: [
        {
          id: 's1',
          raw: '300 g tub',
          metricRaw: '300 g',
          servingsPerContainerRaw: '2',
          prepState: 'as_sold',
        },
      ],
      nutritionTables: [
        {
          id: 't1',
          state: 'as_sold',
          columns: [{ id: 'c1', rawHeader: 'Per 300 g', basis: 'serving', kind: 'amount', servingId: 's1' }],
          rows: [{ id: 'r1', name: 'Calcium', unitRaw: 'mg', cells: { c1: '360 mg' } }],
        },
      ],
    },
  });

  const merged = mergeMultiPanelAnalysis(baseEnriched, incomingAnalysis, {
    panelType: 'nutrition',
    panelId: 'panel_2',
  });
  assert.equal(merged.labelDetails!.sourcePanels.at(-1)?.quarantined ?? false, false);
  const servingIds = merged.labelDetails!.servingDefinitions.map(s => s.id);
  assert.equal(new Set(servingIds).size, 2);
  const incomingCol = merged.labelDetails!.nutritionTables[1].columns[0];
  assert.notEqual(incomingCol.servingId, 's1');
  assert.ok(servingIds.includes(incomingCol.servingId!));
});

test('D7-019: incompatible product identity or pack size quarantines enrichment even when a legacy client confirms', () => {
  const baseAnalysis = ProductAnalysisOutputSchema.parse({
    status: 'success',
    productName: 'Dark Chocolate Bar',
    ingredients: ['Cocoa Mass', 'Cane Sugar'],
    rawExtraction: {
      coverage: {
        ingredients: 'readable',
        nutrition: 'not_seen',
        allergens: 'readable',
        identity: 'readable',
        pack: 'readable',
        metadata: 'not_seen',
      },
      pack: { netQuantityRaw: '100 g', drainedQuantityRaw: null, unitCountRaw: null, multipackUnitQuantityRaw: null, servingsPerContainerRaw: null },
    },
  });

  const wrongProductPanel = ProductAnalysisOutputSchema.parse({
    status: 'success',
    productName: 'Salted Potato Chips',
    ingredients: ['Potatoes', 'Sunflower Oil', 'Sea Salt'],
    rawExtraction: {
      coverage: {
        ingredients: 'readable',
        nutrition: 'readable',
        allergens: 'readable',
        identity: 'readable',
        pack: 'readable',
        metadata: 'not_seen',
      },
      pack: { netQuantityRaw: '250 g', drainedQuantityRaw: null, unitCountRaw: null, multipackUnitQuantityRaw: null, servingsPerContainerRaw: null },
    },
  });

  const quarantined = mergeMultiPanelAnalysis(baseAnalysis, wrongProductPanel, {
    panelType: 'nutrition',
    panelId: 'panel_wrong',
  });
  assert.equal(quarantined.labelDetails!.sourcePanels.at(-1)?.quarantined, true);
  assert.equal(quarantined.productName, 'Dark Chocolate Bar');

  const forced = mergeMultiPanelAnalysis(baseAnalysis, wrongProductPanel, {
    panelType: 'nutrition',
    panelId: 'panel_legacy_override',
    confirmConflict: true,
  });
  assert.equal(forced.labelDetails!.sourcePanels.at(-1)?.quarantined, true);
  assert.deepEqual(forced.ingredients, baseAnalysis.ingredients);
  assert.deepEqual(forced.labelDetails!.nutritionTables, quarantined.labelDetails!.nutritionTables);
  assert.ok(forced.labelDetails!.multiPanelConflicts?.some(c => c.field === 'productName'));

  const differentVariant = mergeMultiPanelAnalysis(baseAnalysis, {
    ...wrongProductPanel,
    productName: 'Dark Chocolate Bar With Almonds',
    rawExtraction: { ...wrongProductPanel.rawExtraction!, pack: baseAnalysis.rawExtraction!.pack },
  }, { panelType: 'ingredients', panelId: 'panel_variant' });
  assert.equal(differentVariant.labelDetails!.sourcePanels.at(-1)?.quarantined, true);
  assert.deepEqual(differentVariant.ingredients, baseAnalysis.ingredients);
});

test('D7-020: mergeMultiPanelAnalysis enforces bounded panels, tables, and servings limits', () => {
  const base = enrichAnalysisWithLabelDetails(
    ProductAnalysisOutputSchema.parse({
      status: 'success',
      productName: 'Crackers',
      ingredients: ['Wheat Flour'],
    }),
  ) as ProductAnalysisOutput;
  base.labelDetails!.sourcePanels = Array.from({ length: MAX_PANELS_PER_SCAN }, (_, i) => ({
    panelId: `p${i + 1}`,
    panelType: 'nutrition' as const,
    revision: 1,
    imageStorage: 'local_only' as const,
    coverage: { ...base.labelDetails!.coverage },
  }));
  base.labelDetails!.servingDefinitions = Array.from({ length: MAX_SERVINGS_PER_SCAN }, (_, i) => ({
    id: `s${i + 1}`,
    raw: '10 g',
    metricRaw: '10 g',
    servingsPerContainerRaw: null,
    householdMeasureRaw: null,
    countRaw: null,
    unitRaw: null,
    prepState: 'as_sold' as const,
    source: null,
  }));
  base.labelDetails!.nutritionTables = Array.from({ length: MAX_TABLES_PER_SCAN }, (_, i) => ({
    id: `t${i + 1}`,
    panelId: null,
    rawHeader: null,
    state: 'as_sold' as const,
    columns: [{ id: 'c1', rawHeader: 'Per 100 g', basis: 'per100g' as const, kind: 'amount' as const, basisQuantityRaw: null, basisUnitRaw: null, servingId: null, reference: null, referencePopulationRaw: null }],
    rows: [],
    footnotes: [],
  }));

  const extraPanel = ProductAnalysisOutputSchema.parse({
    status: 'success',
    productName: 'Crackers',
  });
  assert.throws(
    () =>
      mergeMultiPanelAnalysis(base, extraPanel, {
        panelType: 'other',
        panelId: 'p11',
      }),
    (err: unknown) => err instanceof ApiError && err.code === 'panel_limit_reached',
  );
});
