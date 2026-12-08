import { z } from 'zod';

// ponytail: safely coerce nulls from LLM outputs to empty string or undefined
const nullToUndefinedString = z.string().max(300).nullable().optional().transform((v) => v ?? undefined);
const boundedNullableString = (max = 300) =>
  z.string().max(max).nullable().optional().transform((v) => (v == null || v.trim() === '' ? null : v.trim()));

export const LABEL_PROMPT_VERSION = 'v2.0.0';

function normalizeCoverageStatus(v: unknown): unknown {
  if (typeof v !== 'string') return v;
  const s = v.trim().toLowerCase().replace(/[\s-]+/g, '_');
  if (s === 'readable' || s === 'partial' || s === 'unreadable' || s === 'not_seen' || s === 'not_assessed') return s;
  if (s === 'partially_readable' || s === 'incomplete' || s === 'cropped') return 'partial';
  if (s === 'illegible' || s === 'blurry') return 'unreadable';
  if (s === 'missing' || s === 'absent' || s === 'none' || s === 'not_visible') return 'not_seen';
  if (s === 'unknown' || s === '') return 'not_assessed';
  return v;
}

export const SectionCoverageStatusSchema = z.preprocess(
  normalizeCoverageStatus,
  z.enum([
    'readable',
    'partial',
    'unreadable',
    'not_seen',
    'not_assessed',
  ]),
);
export type SectionCoverageStatus = z.infer<typeof SectionCoverageStatusSchema>;

export const PreparationStateSchema = z.enum(['as_sold', 'as_prepared', 'unknown']);
export type PreparationState = z.infer<typeof PreparationStateSchema>;

export const ColumnBasisSchema = z.enum([
  'per100g',
  'per100mL',
  'serving',
  'pack',
  'unit',
  'other',
  'unknown',
]);
export type ColumnBasis = z.infer<typeof ColumnBasisSchema>;

export const ColumnKindSchema = z.enum(['amount', 'reference_percent']);
export type ColumnKind = z.infer<typeof ColumnKindSchema>;

export const ReferenceSystemSchema = z.enum(['RDA', 'DV', 'RI', 'unknown']);
export type ReferenceSystem = z.infer<typeof ReferenceSystemSchema>;

export const IngredientBasisSchema = z.enum([
  'product',
  'compound',
  'manufacturing',
  'volume',
  'unknown',
]);
export type IngredientBasis = z.infer<typeof IngredientBasisSchema>;

export const LabelCoverageSchema = z.object({
  ingredients: SectionCoverageStatusSchema.nullable().optional().transform(v => v ?? 'not_assessed'),
  nutrition: SectionCoverageStatusSchema.nullable().optional().transform(v => v ?? 'not_assessed'),
  allergens: SectionCoverageStatusSchema.nullable().optional().transform(v => v ?? 'not_assessed'),
  identity: SectionCoverageStatusSchema.nullable().optional().transform(v => v ?? 'not_assessed'),
  pack: SectionCoverageStatusSchema.nullable().optional().transform(v => v ?? 'not_assessed'),
  metadata: SectionCoverageStatusSchema.nullable().optional().transform(v => v ?? 'not_assessed'),
});
export type LabelCoverage = z.infer<typeof LabelCoverageSchema>;

export const RawNutritionColumnSchema = z.object({
  id: z.string().min(1).max(32),
  rawHeader: z.string().max(120).nullable().optional().transform(v => (v ?? '').trim()),
  basis: ColumnBasisSchema.nullable().optional().transform(v => v ?? 'unknown'),
  basisQuantityRaw: boundedNullableString(80),
  basisUnitRaw: boundedNullableString(40),
  servingId: boundedNullableString(32),
  kind: ColumnKindSchema.nullable().optional().transform(v => v ?? 'amount'),
  reference: ReferenceSystemSchema.nullable().optional().transform(v => v ?? null),
  referencePopulationRaw: boundedNullableString(120),
});

export const RawNutritionRowSchema = z.object({
  id: z.string().min(1).max(32),
  name: z.string().max(120).nullable().optional().transform(v => (v ?? '').trim()),
  parentRowId: boundedNullableString(32),
  unitRaw: boundedNullableString(32),
  cells: z.record(z.string().max(32), z.string().max(80).nullable()).nullable().optional().transform(v => v ?? {}),
});

export const RawNutritionTableSchema = z.object({
  id: z.string().min(1).max(32),
  panelId: boundedNullableString(64),
  rawHeader: boundedNullableString(200),
  state: PreparationStateSchema.nullable().optional().transform(v => v ?? 'unknown'),
  columns: z.array(RawNutritionColumnSchema).max(16),
  rows: z.array(RawNutritionRowSchema).max(100),
  footnotes: z.array(z.string().max(300)).max(20).nullable().optional().transform(v => v ?? []),
}).superRefine((table, ctx) => {
  const colIds = new Set<string>();
  for (const col of table.columns) {
    if (colIds.has(col.id)) {
      ctx.addIssue({ code: z.ZodIssueCode.custom, message: `Duplicate column id: ${col.id}`, path: ['columns'] });
    }
    colIds.add(col.id);
  }
  const rowIds = new Set<string>();
  for (const row of table.rows) {
    if (rowIds.has(row.id)) {
      ctx.addIssue({ code: z.ZodIssueCode.custom, message: `Duplicate row id: ${row.id}`, path: ['rows'] });
    }
    rowIds.add(row.id);
  }
  for (const row of table.rows) {
    if (row.parentRowId) {
      if (row.parentRowId === row.id || !rowIds.has(row.parentRowId)) {
        ctx.addIssue({ code: z.ZodIssueCode.custom, message: `Invalid parentRowId: ${row.parentRowId}`, path: ['rows'] });
      }
    }
    for (const colKey of Object.keys(row.cells)) {
      if (!colIds.has(colKey)) {
        ctx.addIssue({ code: z.ZodIssueCode.custom, message: `Dangling cell column id: ${colKey}`, path: ['rows'] });
      }
    }
  }
}).transform(table => ({
  ...table,
  rows: table.rows.filter(r => r.name.length > 0),
}));

export const RawServingDefinitionSchema = z.object({
  id: z.string().min(1).max(32),
  raw: z.string().max(200).nullable().optional().transform(v => (v ?? '').trim()),
  householdMeasureRaw: boundedNullableString(120),
  countRaw: boundedNullableString(60),
  unitRaw: boundedNullableString(40),
  metricRaw: boundedNullableString(60),
  servingsPerContainerRaw: boundedNullableString(80),
  prepState: PreparationStateSchema.nullable().optional().transform(v => v ?? 'unknown'),
  source: boundedNullableString(60),
});

export const RawPackSchema = z.object({
  netQuantityRaw: boundedNullableString(80),
  drainedQuantityRaw: boundedNullableString(80),
  unitCountRaw: boundedNullableString(60),
  multipackUnitQuantityRaw: boundedNullableString(80),
  servingsPerContainerRaw: boundedNullableString(80),
});

export const RawIdentitySchema = z.object({
  productName: boundedNullableString(200),
  brand: boundedNullableString(200),
  variant: boundedNullableString(160),
  claims: z.array(z.string().max(120)).max(30).nullable().optional().transform(v => v ?? []),
  symbols: z.array(z.string().max(120)).max(30).nullable().optional().transform(v => v ?? []),
  barcodeRaw: boundedNullableString(64),
});

export const RawMetadataSchema = z.object({
  storageRaw: boundedNullableString(300),
  dateRaw: boundedNullableString(160),
  batchRaw: boundedNullableString(120),
  licenseRaw: boundedNullableString(160),
  manufacturerRaw: boundedNullableString(300),
  originRaw: boundedNullableString(160),
  mrpRaw: boundedNullableString(120),
  preparationRaw: boundedNullableString(400),
  claimsRaw: z.array(z.string().max(160)).max(30).nullable().optional().transform(v => v ?? []),
});

export const LabelRawExtractionSchema = z.object({
  coverage: LabelCoverageSchema.optional().transform((v): LabelCoverage => v ?? {
    ingredients: 'not_assessed' as const,
    nutrition: 'not_assessed' as const,
    allergens: 'not_assessed' as const,
    identity: 'not_assessed' as const,
    pack: 'not_assessed' as const,
    metadata: 'not_assessed' as const,
  }),
  identity: RawIdentitySchema.optional().transform(v => v ?? {
    productName: null, brand: null, variant: null, claims: [], symbols: [], barcodeRaw: null,
  }),
  pack: RawPackSchema.optional().transform(v => v ?? {
    netQuantityRaw: null, drainedQuantityRaw: null, unitCountRaw: null, multipackUnitQuantityRaw: null, servingsPerContainerRaw: null,
  }),
  servingDefinitions: z.array(RawServingDefinitionSchema).max(12).nullable().optional().transform(v => v ?? []),
  nutritionTables: z.array(RawNutritionTableSchema).max(6).nullable().optional().transform(v => v ?? []),
  ingredientsRaw: boundedNullableString(12000),
  ingredientsBasisRaw: IngredientBasisSchema.nullable().optional().transform(v => v ?? 'unknown'),
  ingredientsBasisText: boundedNullableString(240),
  ingredientsFootnotes: z.array(z.string().max(300)).max(20).nullable().optional().transform(v => v ?? []),
  containsStatements: z.array(z.string().max(1000)).max(20).nullable().optional().transform(v => v ?? []),
  mayContainStatements: z.array(z.string().max(1000)).max(20).nullable().optional().transform(v => v ?? []),
  otherAllergenStatements: z.array(z.string().max(1000)).max(20).nullable().optional().transform(v => v ?? []),
  additiveTokens: z.array(z.string().max(120)).max(100).nullable().optional().transform(v => v ?? []),
  metadata: RawMetadataSchema.optional().transform(v => v ?? {
    storageRaw: null,
    dateRaw: null,
    batchRaw: null,
    licenseRaw: null,
    manufacturerRaw: null,
    originRaw: null,
    mrpRaw: null,
    preparationRaw: null,
    claimsRaw: [],
  }),
  warnings: z.array(z.string().max(500)).max(30).nullable().optional().transform(v => v ?? []),
  status: z.enum(['no_data', 'unreadable', 'partial', 'success']).optional(),
}).superRefine((raw, ctx) => {
  const tableIds = new Set<string>();
  for (const t of raw.nutritionTables) {
    if (tableIds.has(t.id)) {
      ctx.addIssue({ code: z.ZodIssueCode.custom, message: `Duplicate nutrition table id: ${t.id}`, path: ['nutritionTables'] });
    }
    tableIds.add(t.id);
  }
  const servingIds = new Set<string>();
  for (const s of raw.servingDefinitions) {
    if (servingIds.has(s.id)) {
      ctx.addIssue({ code: z.ZodIssueCode.custom, message: `Duplicate serving id: ${s.id}`, path: ['servingDefinitions'] });
    }
    servingIds.add(s.id);
  }
}).transform(raw => ({
  ...raw,
  servingDefinitions: raw.servingDefinitions.filter(s => Boolean(s.raw || s.metricRaw || s.householdMeasureRaw)),
  nutritionTables: raw.nutritionTables.filter(t => t.columns.length > 0 && t.rows.length > 0),
}));

export type LabelRawExtraction = z.infer<typeof LabelRawExtractionSchema>;

/** Server-computed / persisted Result Intelligence V2 block inside `labelDetails` (while top-level schemaVersion stays 1). */
export const LabelDetailsV2Schema = z.object({
  version: z.literal(2),
  promptVersion: z.string().max(40),
  backfilledFromV1: z.boolean().optional(),
  revision: z.number().int().min(1).default(1),
  sourcePanels: z.array(z.object({
    panelId: z.string().min(1).max(64),
    panelType: z.enum(['primary', 'nutrition', 'ingredients', 'pack', 'other']),
    revision: z.number().int().min(1),
    imageStorage: z.enum(['local_only', 'none']),
    coverage: LabelCoverageSchema,
    capturedAt: z.string().max(64).optional(),
    quarantined: z.boolean().optional(),
  })).max(10),
  rawExtraction: LabelRawExtractionSchema.optional(),
  coverage: LabelCoverageSchema,
  identity: RawIdentitySchema,
  pack: RawPackSchema,
  servingDefinitions: z.array(RawServingDefinitionSchema).max(12),
  nutritionTables: z.array(RawNutritionTableSchema).max(6),
  ingredientsRaw: z.string().max(12000).nullable(),
  ingredientTree: z.any().optional(),
  nutritionNormalized: z.any().optional(),
  allergenSummary: z.any().optional(),
  additiveProvenance: z.any().optional(),
  metadataNormalized: z.any().optional(),
  completeness: z.object({
    overallStatus: z.enum(['no_data', 'unreadable', 'partial', 'success']),
    readableSections: z.array(z.string().max(40)).max(12),
    partialSections: z.array(z.string().max(40)).max(12),
    missingSections: z.array(z.string().max(40)).max(12),
    missingNutritionPanel: z.boolean(),
    missingIngredients: z.boolean(),
  }).optional(),
  multiPanelConflicts: z.array(z.object({
    field: z.string().max(120),
    previousValue: z.string().max(500),
    incomingValue: z.string().max(500),
    panelId: z.string().max(64),
    quarantined: z.boolean().optional(),
  })).max(30).optional(),
});
export type LabelDetailsV2 = z.infer<typeof LabelDetailsV2Schema>;

export const ProductAnalysisOutputSchema = z.object({
  productName: z.string().max(200).nullable().optional().transform((v) => v ?? ''),
  brand: z.string().max(200).nullable().optional().transform((v) => v ?? ''),
  novaGroup: z.number().int().min(1).max(4).nullable().optional().transform((v) => v ?? null),
  ingredients: z.array(z.string().max(300)).max(200).nullable().optional().transform((v) => v ?? []),
  nutrition: z.object({
    rawText: z.string().max(10000).nullable().optional().transform((v) => v ?? ''),
    servingSizeLabel: nullToUndefinedString,
    nutrients: z.array(z.object({
      nutrient: z.string().max(100),
      perServing: nullToUndefinedString,
      per100mL: nullToUndefinedString,
      per100g: nullToUndefinedString,
    })).max(100).nullable().optional().transform((v) => v ?? []),
  }).nullable().optional().transform((v) => v ?? { rawText: '', servingSizeLabel: undefined, nutrients: [] }),
  rating: z.number().min(0).max(5).nullable().optional().transform((v) => v ?? null),
  pros: z.array(z.string().max(500)).max(50).nullable().optional().transform((v) => v ?? []),
  cons: z.array(z.string().max(500)).max(50).nullable().optional().transform((v) => v ?? []),
  warnings: z.array(z.string().max(500)).max(50).nullable().optional().transform((v) => v ?? []),
  ingredientAnalysis: z.array(z.object({
    ingredient: z.string().max(300),
    description: z.string().max(1000).nullable().optional().transform((v) => v ?? ''),
    purpose: z.string().max(500).nullable().optional().transform((v) => v ?? ''),
    isAllergen: z.boolean().nullable().optional().transform((v) => v ?? null),
    isControversial: z.boolean().nullable().optional().transform((v) => v ?? null),
  })).max(200).nullable().optional().transform((v) => v ?? []),
  dietaryInfo: z.object({
    allergens: z.array(z.string().max(100)).max(50).nullable().optional().transform((v) => v ?? []),
    suitability: z.union([
      z.array(z.string().max(100).nullable()).max(50).transform(arr => arr.filter((s): s is string => typeof s === 'string' && s.trim().length > 0)),
      z.string().max(500).transform(s => s.split(',').map(x => x.trim()).filter(Boolean)),
    ]).nullable().optional().transform((v) => v ?? []),
    isVegetarian: z.boolean().nullable().optional().transform((v) => v ?? null),
    isVegan: z.boolean().nullable().optional().transform((v) => v ?? null),
    isGlutenFree: z.boolean().nullable().optional().transform((v) => v ?? null),
    summary: z.string().max(1000).nullable().optional().transform((v) => v ?? ''),
  }).nullable().optional().transform((v) => v ?? {
    allergens: [],
    suitability: [],
    isVegetarian: null,
    isVegan: null,
    isGlutenFree: null,
    summary: '',
  }),
  allergenEvidence: z.object({
    containsStatements: z.array(z.string().max(1000)).max(20).nullable().optional().transform(v => v ?? []),
    mayContainStatements: z.array(z.string().max(1000)).max(20).nullable().optional().transform(v => v ?? []),
    status: SectionCoverageStatusSchema.nullable().optional().transform(v => v ?? 'not_assessed'),
  }).nullable().optional().transform(v => v ?? {
    containsStatements: [], mayContainStatements: [], status: 'not_assessed' as const,
  }),
  additives: z.array(z.string().max(200)).max(200).optional(),
  additiveDetails: z.object({
    matchedEntries: z.array(z.object({
      name: z.string().max(200),
      code: z.string().max(100),
      category: z.string().max(200),
    })).max(200),
    unrecognizedCodes: z.array(z.string().max(100)).max(200),
    catalogVersion: z.number().int().min(1),
  }).optional(),
  hasAdditives: z.boolean().optional(),
  rawExtraction: LabelRawExtractionSchema.nullable().optional().transform(v => v ?? undefined),
  labelDetails: LabelDetailsV2Schema.nullable().optional().transform(v => v ?? undefined),
  status: z.enum(['success', 'no_data', 'unreadable', 'partial']).transform(s => s === 'partial' ? 'success' : s),
});

export type ProductAnalysisOutput = z.infer<typeof ProductAnalysisOutputSchema>;
