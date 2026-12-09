import { ApiError } from '@/lib/api-error';
import {
  LABEL_PROMPT_VERSION,
  LabelRawExtractionSchema,
  type LabelCoverage,
  type LabelDetailsV2,
  type LabelRawExtraction,
  type ProductAnalysisOutput,
  type SectionCoverageStatus,
} from '@/ai/flows/product-analysis-types';
import { inspectAdditives } from '@/lib/additives';
import { structuredPreferenceMatches, preferenceWarnings } from '@/lib/allergens';
import { buildIngredientTree, splitBalancedList } from './ingredient-parser';
import { filterMeasurementColumns, normalizeNutritionBundle, parsePackOrServingQuantity, pruneTableRowsToColumns } from './nutrition-parser';

/** Strips test-harness metadata keys (synthetic, description) before strict model validation. */
export function stripFixtureMetadata<T extends Record<string, unknown>>(raw: T): Record<string, unknown> {
  const copy: Record<string, unknown> = {};
  for (const [k, v] of Object.entries(raw)) {
    if (k === 'synthetic' || k === 'description') continue;
    copy[k] = v;
  }
  return copy;
}

function buildRawFromV1(analysis: ProductAnalysisOutput): LabelRawExtraction {
  const existing = analysis.labelDetails;
  if (existing && existing.version === 2) {
    const rawFromExisting: Record<string, unknown> = {
      coverage: existing.coverage,
      identity: existing.identity,
      pack: existing.pack,
      servingDefinitions: existing.servingDefinitions,
      nutritionTables: existing.nutritionTables,
      ingredientsRaw: existing.ingredientsRaw,
      ingredientsBasisRaw: existing.ingredientTree?.basis ?? 'unknown',
      ingredientsBasisText: existing.ingredientTree?.basisVerified ? 'by final product mass' : null,
      ingredientsFootnotes: existing.ingredientTree?.footnotesResolved ? ['resolved'] : [],
      containsStatements: analysis.allergenEvidence.containsStatements,
      mayContainStatements: analysis.allergenEvidence.mayContainStatements,
      otherAllergenStatements: Array.isArray(existing.allergenSummary?.otherStatements)
        ? existing.allergenSummary.otherStatements
        : [],
      additiveTokens: [
        ...(analysis.additives ?? []),
        ...(Array.isArray(existing.additiveProvenance?.unrecognizedCodes)
          ? existing.additiveProvenance.unrecognizedCodes
          : []),
      ],
      metadata: {
        storageRaw: existing.metadataNormalized?.storage ?? null,
        dateRaw: existing.metadataNormalized?.dateRaw ?? null,
        batchRaw: existing.metadataNormalized?.batch ?? null,
        licenseRaw: existing.metadataNormalized?.license ?? null,
        manufacturerRaw: existing.metadataNormalized?.manufacturer ?? null,
        originRaw: existing.metadataNormalized?.origin ?? null,
        mrpRaw: existing.metadataNormalized?.mrp ?? null,
        preparationRaw: existing.metadataNormalized?.preparation ?? null,
        claimsRaw: Array.isArray(existing.metadataNormalized?.claims) ? existing.metadataNormalized.claims : [],
      },
      warnings: [],
      status: analysis.status,
    };
    return LabelRawExtractionSchema.parse(rawFromExisting);
  }
  const hasIngredients = analysis.ingredients.some(i => i.trim().length > 0);
  const hasNutrition =
    analysis.nutrition.rawText.trim().length > 0 ||
    analysis.nutrition.nutrients.some(n => Boolean(n.perServing || n.per100g || n.per100mL));

  const columns: LabelRawExtraction['nutritionTables'][number]['columns'] = [];
  const sampleNutrients = analysis.nutrition.nutrients;
  const hasPer100g = sampleNutrients.some(n => Boolean(n.per100g?.trim()));
  const hasPer100mL = sampleNutrients.some(n => Boolean(n.per100mL?.trim()));
  const hasPerServing = sampleNutrients.some(n => Boolean(n.perServing?.trim()));

  if (hasPer100g) {
    columns.push({
      id: 'c_100g',
      rawHeader: 'Per 100 g',
      basis: 'per100g',
      basisQuantityRaw: '100',
      basisUnitRaw: 'g',
      servingId: null,
      kind: 'amount',
      reference: null,
      referencePopulationRaw: null,
    });
  }
  if (hasPer100mL) {
    columns.push({
      id: 'c_100ml',
      rawHeader: 'Per 100 mL',
      basis: 'per100mL',
      basisQuantityRaw: '100',
      basisUnitRaw: 'mL',
      servingId: null,
      kind: 'amount',
      reference: null,
      referencePopulationRaw: null,
    });
  }
  if (hasPerServing) {
    columns.push({
      id: 'c_serving',
      rawHeader: analysis.nutrition.servingSizeLabel ? `Per ${analysis.nutrition.servingSizeLabel}` : 'Per serving',
      basis: 'serving',
      basisQuantityRaw: null,
      basisUnitRaw: null,
      servingId: analysis.nutrition.servingSizeLabel ? 's1' : null,
      kind: 'amount',
      reference: null,
      referencePopulationRaw: null,
    });
  }

  const nutritionTables: LabelRawExtraction['nutritionTables'] = columns.length
    ? [
        {
          id: 't1',
          panelId: null,
          rawHeader: analysis.nutrition.servingSizeLabel ?? null,
          state: 'unknown',
          columns,
          rows: sampleNutrients.map((n, idx) => ({
            id: `r${idx + 1}`,
            name: n.nutrient,
            parentRowId: null,
            unitRaw: null,
            cells: {
              ...(hasPer100g ? { c_100g: n.per100g ?? null } : {}),
              ...(hasPer100mL ? { c_100ml: n.per100mL ?? null } : {}),
              ...(hasPerServing ? { c_serving: n.perServing ?? null } : {}),
            },
          })),
          footnotes: [],
        },
      ]
    : [];

  return LabelRawExtractionSchema.parse({
    coverage: {
      ingredients: hasIngredients ? 'readable' : 'not_assessed',
      nutrition: hasNutrition ? 'readable' : 'not_assessed',
      allergens: analysis.allergenEvidence.status,
      identity: analysis.productName.trim() ? 'readable' : 'not_assessed',
      pack: 'not_assessed',
      metadata: 'not_assessed',
    },
    identity: {
      productName: analysis.productName || null,
      brand: analysis.brand || null,
      variant: null,
      claims: [],
      symbols: [],
      barcodeRaw: null,
    },
    pack: {
      netQuantityRaw: null,
      drainedQuantityRaw: null,
      unitCountRaw: null,
      multipackUnitQuantityRaw: null,
      servingsPerContainerRaw: null,
    },
    servingDefinitions: analysis.nutrition.servingSizeLabel
      ? [
          {
            id: 's1',
            raw: analysis.nutrition.servingSizeLabel,
            householdMeasureRaw: null,
            countRaw: null,
            unitRaw: null,
            metricRaw: analysis.nutrition.servingSizeLabel,
            servingsPerContainerRaw: null,
            prepState: 'unknown',
            source: 'v1_nutrition',
          },
        ]
      : [],
    nutritionTables,
    ingredientsRaw: hasIngredients ? analysis.ingredients.join(', ') : null,
    ingredientsBasisRaw: 'unknown',
    ingredientsBasisText: null,
    ingredientsFootnotes: [],
    containsStatements: analysis.allergenEvidence.containsStatements,
    mayContainStatements: analysis.allergenEvidence.mayContainStatements,
    otherAllergenStatements: [],
    additiveTokens: analysis.additives ?? [],
    metadata: {
      storageRaw: null,
      dateRaw: null,
      batchRaw: null,
      licenseRaw: null,
      manufacturerRaw: null,
      originRaw: null,
      mrpRaw: null,
      preparationRaw: null,
      claimsRaw: [],
    },
    warnings: [],
    status: analysis.status,
  });
}

function summarizeCompleteness(coverage: LabelCoverage, hasIngredients: boolean, hasNutrition: boolean) {
  const entries = Object.entries(coverage) as Array<[keyof LabelCoverage, SectionCoverageStatus]>;
  const readableSections = entries.filter(([, s]) => s === 'readable').map(([k]) => k);
  const partialSections = entries.filter(([, s]) => s === 'partial').map(([k]) => k);
  const missingSections = entries
    .filter(([, s]) => s === 'not_seen' || s === 'unreadable' || s === 'not_assessed')
    .map(([k]) => k);

  let overallStatus: 'no_data' | 'unreadable' | 'partial' | 'success' = 'success';
  if (!hasIngredients && !hasNutrition && readableSections.length === 0 && partialSections.length === 0) {
    overallStatus = entries.some(([, s]) => s === 'unreadable') ? 'unreadable' : 'no_data';
  } else if (partialSections.length > 0 || !hasIngredients || !hasNutrition) {
    overallStatus = 'partial';
  }

  return {
    overallStatus,
    readableSections,
    partialSections,
    missingSections,
    missingNutritionPanel: !hasNutrition,
    missingIngredients: !hasIngredients,
  };
}

/** Parses unambiguous ISO date strings without guessing day/month order when ambiguous. */
export function parseUnambiguousDate(raw: string | null): string | null {
  if (!raw) return null;
  const trimmed = raw.trim();
  const isoMatch = /\b(20\d{2})[-/](0[1-9]|1[0-2])[-/](0[1-9]|[12]\d|3[01])\b/.exec(trimmed);
  if (isoMatch) return `${isoMatch[1]}-${isoMatch[2]}-${isoMatch[3]}`;
  const monthNames = /\b(0?[1-9]|[12]\d|3[01])\s+(jan|feb|mar|apr|may|jun|jul|aug|sep|sept|oct|nov|dec)[a-z]*\s+(20\d{2})\b/i.exec(
    trimmed,
  );
  if (monthNames) {
    const months: Record<string, string> = {
      jan: '01', feb: '02', mar: '03', apr: '04', may: '05', jun: '06',
      jul: '07', aug: '08', sep: '09', sept: '09', oct: '10', nov: '11', dec: '12',
    };
    const m = months[monthNames[2].toLowerCase()];
    const d = monthNames[1].padStart(2, '0');
    if (m) return `${monthNames[3]}-${m}-${d}`;
  }
  return null;
}

export function enrichAnalysisWithLabelDetails(
  analysis: ProductAnalysisOutput,
  options: {
    allergens?: string[];
    panelId?: string;
    panelType?: 'primary' | 'nutrition' | 'ingredients' | 'pack' | 'other';
    imageStorage?: 'local_only' | 'none';
    capturedAt?: string;
    revision?: number;
  } = {},
): ProductAnalysisOutput {
  const fromRaw = Boolean(analysis.rawExtraction) || analysis.labelDetails?.backfilledFromV1 === false || (Boolean(analysis.labelDetails) && !analysis.labelDetails?.backfilledFromV1);
  const raw = analysis.rawExtraction ?? buildRawFromV1(analysis);

  // Project v1 ingredients from ingredientsRaw only if v1 ingredients array is empty
  const projectedIngredients =
    analysis.ingredients.length > 0
      ? analysis.ingredients
      : raw.ingredientsRaw
        ? splitBalancedList(raw.ingredientsRaw.replace(/\.\s*percentages?\s+are\s+by\s+[^.]+\.?$/i, '').trim())
        : [];

  const ingredientTree = buildIngredientTree({
    ingredientsRaw: raw.ingredientsRaw,
    ingredientsList: projectedIngredients,
    basisHint: raw.ingredientsBasisRaw,
    basisText: raw.ingredientsBasisText,
    footnotes: raw.ingredientsFootnotes,
  });

  const nutritionTablesWithPanel = raw.nutritionTables.map(t => {
    const columns = filterMeasurementColumns(t.columns, t.rows);
    return {
      ...t,
      columns,
      rows: pruneTableRowsToColumns(columns, t.rows),
      panelId: t.panelId ?? options.panelId ?? 'panel_1',
    };
  });

  const nutritionNormalized = normalizeNutritionBundle({
    tables: nutritionTablesWithPanel,
    pack: raw.pack,
    servings: raw.servingDefinitions,
  });

  // Project flat v1 nutrition rows if model left v1 nutrition.nutrients empty
  const firstTable = nutritionNormalized.tables[0];
  const projectedNutrients =
    analysis.nutrition.nutrients.length > 0
      ? analysis.nutrition.nutrients
      : firstTable
        ? firstTable.rows.map(row => {
            const perServingCol = firstTable.columns.find(c => c.basis === 'serving' && c.kind === 'amount');
            const per100gCol = firstTable.columns.find(c => c.basis === 'per100g' && c.kind === 'amount');
            const per100mLCol = firstTable.columns.find(c => c.basis === 'per100mL' && c.kind === 'amount');
            return {
              nutrient: row.rawName,
              perServing: perServingCol ? row.cells[perServingCol.id]?.raw ?? undefined : undefined,
              per100g: per100gCol ? row.cells[per100gCol.id]?.raw ?? undefined : undefined,
              per100mL: per100mLCol ? row.cells[per100mLCol.id]?.raw ?? undefined : undefined,
            };
          })
        : [];

  const projectedServingLabel =
    analysis.nutrition.servingSizeLabel ??
    raw.servingDefinitions[0]?.metricRaw ??
    raw.servingDefinitions[0]?.raw ??
    undefined;

  const containsStatements =
    analysis.allergenEvidence.containsStatements.length > 0
      ? analysis.allergenEvidence.containsStatements
      : raw.containsStatements;
  const mayContainStatements =
    analysis.allergenEvidence.mayContainStatements.length > 0
      ? analysis.allergenEvidence.mayContainStatements
      : raw.mayContainStatements;
  const allergenStatus =
    analysis.allergenEvidence.status !== 'not_assessed'
      ? analysis.allergenEvidence.status
      : raw.coverage.allergens;

  const additiveInspection = inspectAdditives(projectedIngredients, [
    ...(analysis.additives ?? []),
    ...raw.additiveTokens,
  ]);

  const userAllergens = options.allergens ?? [];
  const prefMatches = userAllergens.length
    ? structuredPreferenceMatches(projectedIngredients, userAllergens, containsStatements, mayContainStatements)
    : [];
  const prefWarnStrings = userAllergens.length
    ? preferenceWarnings(projectedIngredients, userAllergens, containsStatements, mayContainStatements)
    : [];

  const conflictWarnings = nutritionNormalized.conflicts.map(c => c.message);
  const combinedWarnings = Array.from(
    new Set([
      ...analysis.warnings,
      ...raw.warnings,
      ...prefWarnStrings,
      ...conflictWarnings,
    ]),
  );

  const hasIngredients = projectedIngredients.length > 0 || Boolean(raw.ingredientsRaw?.trim());
  const hasNutrition =
    nutritionTablesWithPanel.length > 0 ||
    projectedNutrients.length > 0 ||
    analysis.nutrition.rawText.trim().length > 0;

  const completeness = summarizeCompleteness(raw.coverage, hasIngredients, hasNutrition);

  const labelDetails: LabelDetailsV2 = {
    version: 2,
    promptVersion: LABEL_PROMPT_VERSION,
    ...(fromRaw ? {} : { backfilledFromV1: true }),
    revision: options.revision ?? 1,
    sourcePanels: [
      {
        panelId: options.panelId ?? 'panel_1',
        panelType: options.panelType ?? 'primary',
        revision: options.revision ?? 1,
        imageStorage: options.imageStorage ?? 'local_only',
        coverage: raw.coverage,
        ...(options.capturedAt ? { capturedAt: options.capturedAt } : {}),
      },
    ],
    coverage: raw.coverage,
    identity: {
      ...raw.identity,
      productName: raw.identity.productName ?? (analysis.productName.trim() || null),
      brand: raw.identity.brand ?? (analysis.brand.trim() || null),
    },
    pack: raw.pack,
    servingDefinitions: raw.servingDefinitions,
    nutritionTables: nutritionTablesWithPanel,
    ingredientsRaw: raw.ingredientsRaw,
    ingredientTree,
    nutritionNormalized,
    allergenSummary: {
      contains: containsStatements,
      mayContain: mayContainStatements,
      otherStatements: raw.otherAllergenStatements,
      coverage: allergenStatus,
      preferenceMatches: prefMatches,
    },
    additiveProvenance: {
      matchedEntries: additiveInspection.matchedEntries,
      unrecognizedCodes: additiveInspection.unrecognizedCodes,
      catalogVersion: additiveInspection.catalogVersion,
    },
    metadataNormalized: {
      storage: raw.metadata.storageRaw,
      dateRaw: raw.metadata.dateRaw,
      parsedIsoDate: parseUnambiguousDate(raw.metadata.dateRaw),
      batch: raw.metadata.batchRaw,
      license: raw.metadata.licenseRaw,
      manufacturer: raw.metadata.manufacturerRaw,
      origin: raw.metadata.originRaw,
      mrp: raw.metadata.mrpRaw,
      preparation: raw.metadata.preparationRaw,
      claims: raw.metadata.claimsRaw.length > 0 ? raw.metadata.claimsRaw : raw.identity.claims,
    },
    completeness,
  };

  return {
    ...analysis,
    productName: analysis.productName || raw.identity.productName || '',
    brand: analysis.brand || raw.identity.brand || '',
    ingredients: projectedIngredients,
    nutrition: {
      rawText: analysis.nutrition.rawText,
      servingSizeLabel: projectedServingLabel,
      nutrients: projectedNutrients,
    },
    allergenEvidence: {
      containsStatements,
      mayContainStatements,
      status: allergenStatus,
    },
    additives: additiveInspection.additives,
    additiveDetails: {
      matchedEntries: additiveInspection.matchedEntries,
      unrecognizedCodes: additiveInspection.unrecognizedCodes,
      catalogVersion: additiveInspection.catalogVersion,
    },
    hasAdditives: additiveInspection.hasAdditives,
    warnings: combinedWarnings,
    rawExtraction: undefined,
    labelDetails,
  };
}

export const MAX_PANELS_PER_SCAN = 10;
export const MAX_TABLES_PER_SCAN = 6;
export const MAX_SERVINGS_PER_SCAN = 12;

function normalizeIdentityPhrase(raw: string): string {
  return raw.toLowerCase().replace(/[^a-z0-9]+/g, ' ').trim();
}

function areIncompatiblePackQuantities(aRaw?: string | null, bRaw?: string | null): boolean {
  if (!aRaw?.trim() || !bRaw?.trim()) return false;
  const a = parsePackOrServingQuantity(aRaw);
  const b = parsePackOrServingQuantity(bRaw);
  if (a.value == null || b.value == null || !a.unit || !b.unit) {
    return aRaw.trim().toLowerCase() !== bRaw.trim().toLowerCase();
  }
  if (a.unit !== b.unit) return true;
  return Math.abs(a.value - b.value) > Math.max(1e-6, Math.max(a.value, b.value) * 0.05);
}

/**
 * Merges a sequential same-product extra-panel extraction into an existing persisted scan record
 * without overwriting conflicting evidence or creating duplicate scan records (R20-R22, LI-11, D7-018..020).
 */
export function mergeMultiPanelAnalysis(
  baseRaw: ProductAnalysisOutput,
  incomingRaw: ProductAnalysisOutput,
  options: {
    panelId: string;
    panelType: 'nutrition' | 'ingredients' | 'pack' | 'other';
    capturedAt?: string;
    allergens?: string[];
    /** Accepted for compatibility with older enrichment clients. */
    confirmConflict?: boolean;
  },
): ProductAnalysisOutput {
  const base = baseRaw.labelDetails?.version === 2 ? baseRaw : enrichAnalysisWithLabelDetails(baseRaw);
  const incoming = incomingRaw.labelDetails?.version === 2 ? incomingRaw : enrichAnalysisWithLabelDetails(incomingRaw);
  const baseDetails = base.labelDetails!;
  const incDetails = incoming.labelDetails!;
  if (baseDetails.sourcePanels.length >= MAX_PANELS_PER_SCAN) {
    throw new ApiError(422, 'panel_limit_reached', `A scan can attach at most ${MAX_PANELS_PER_SCAN} panels.`);
  }

  const nextRevision = (baseDetails.revision ?? 1) + 1;
  const conflicts: NonNullable<LabelDetailsV2['multiPanelConflicts']> = [
    ...(baseDetails.multiPanelConflicts ?? []),
  ];

  // Product & pack identity conflict check (D7-019)
  const baseName = (base.productName ?? '').trim();
  const incName = (incoming.productName ?? '').trim();
  const normBaseName = normalizeIdentityPhrase(baseName);
  const normIncName = normalizeIdentityPhrase(incName);
  const nameDiffers = Boolean(baseName && incName && baseName.toLowerCase() !== incName.toLowerCase());
  const incompatibleName = Boolean(
    normBaseName &&
      normIncName &&
      normBaseName !== normIncName &&
      !normBaseName.includes(normIncName) &&
      !normIncName.includes(normBaseName),
  );
  const incompatiblePack = areIncompatiblePackQuantities(
    baseDetails.pack.netQuantityRaw,
    incDetails.pack.netQuantityRaw,
  );
  const shouldQuarantine = incompatibleName || incompatiblePack;

  if (nameDiffers) {
    conflicts.push({
      field: 'productName',
      previousValue: baseName,
      incomingValue: incName,
      panelId: options.panelId,
      ...(incompatibleName ? { quarantined: shouldQuarantine } : {}),
    });
  }
  if (incompatiblePack) {
    conflicts.push({
      field: 'netQuantityRaw',
      previousValue: baseDetails.pack.netQuantityRaw ?? '',
      incomingValue: incDetails.pack.netQuantityRaw ?? '',
      panelId: options.panelId,
      quarantined: shouldQuarantine,
    });
  }

  if (shouldQuarantine) {
    const quarantinedPanels = [
      ...baseDetails.sourcePanels,
      {
        panelId: options.panelId,
        panelType: options.panelType,
        revision: nextRevision,
        imageStorage: 'local_only' as const,
        coverage: incDetails.coverage,
        ...(options.capturedAt ? { capturedAt: options.capturedAt } : {}),
        quarantined: true,
      },
    ];
    return {
      ...base,
      warnings: Array.from(
        new Set([
          ...base.warnings,
          `Additional ${options.panelType} panel did not match this product identity or pack size and was quarantined without merging its values.`,
        ]),
      ),
      labelDetails: {
        ...baseDetails,
        revision: nextRevision,
        sourcePanels: quarantinedPanels,
        multiPanelConflicts: conflicts,
      },
    };
  }

  // Merge coverage choosing best readable evidence per section
  const rank: Record<SectionCoverageStatus, number> = {
    readable: 4,
    partial: 3,
    unreadable: 2,
    not_seen: 1,
    not_assessed: 0,
  };
  const pickCov = (a: SectionCoverageStatus, b: SectionCoverageStatus): SectionCoverageStatus =>
    rank[b] > rank[a] ? b : a;

  const mergedCoverage: LabelCoverage = {
    ingredients: pickCov(baseDetails.coverage.ingredients, incDetails.coverage.ingredients),
    nutrition: pickCov(baseDetails.coverage.nutrition, incDetails.coverage.nutrition),
    allergens: pickCov(baseDetails.coverage.allergens, incDetails.coverage.allergens),
    identity: pickCov(baseDetails.coverage.identity, incDetails.coverage.identity),
    pack: pickCov(baseDetails.coverage.pack, incDetails.coverage.pack),
    metadata: pickCov(baseDetails.coverage.metadata, incDetails.coverage.metadata),
  };

  // Merge ingredients carefully: fill if missing; flag conflict if both have differing non-empty lists
  let mergedIngredients = base.ingredients;
  let mergedIngredientsRaw = baseDetails.ingredientsRaw;
  if (base.ingredients.length === 0 && incoming.ingredients.length > 0) {
    mergedIngredients = incoming.ingredients;
    mergedIngredientsRaw = incDetails.ingredientsRaw;
  } else if (
    baseDetails.ingredientsRaw &&
    incDetails.ingredientsRaw &&
    baseDetails.ingredientsRaw.trim().toLowerCase() !== incDetails.ingredientsRaw.trim().toLowerCase() &&
    options.panelType === 'ingredients'
  ) {
    conflicts.push({
      field: 'ingredientsRaw',
      previousValue: baseDetails.ingredientsRaw,
      incomingValue: incDetails.ingredientsRaw,
      panelId: options.panelId,
    });
  }

  // Build serving ID remap map before normalizing incoming nutrition table columns (D7-018)
  const existingServingIds = new Set(baseDetails.servingDefinitions.map(s => s.id));
  const servingIdMap = new Map<string, string>();
  const remappedIncomingServings = incDetails.servingDefinitions.map((s, idx) => {
    const oldId = s.id;
    let id = oldId;
    let counter = baseDetails.servingDefinitions.length + idx + 1;
    while (existingServingIds.has(id)) id = `s${counter++}`;
    existingServingIds.add(id);
    servingIdMap.set(oldId, id);
    return { ...s, id };
  });
  const mergedServings = [...baseDetails.servingDefinitions, ...remappedIncomingServings];
  if (mergedServings.length > MAX_SERVINGS_PER_SCAN) {
    throw new ApiError(422, 'panel_limit_reached', `A scan can store at most ${MAX_SERVINGS_PER_SCAN} serving definitions.`);
  }

  // Merge nutrition tables: preserve distinct tables or add new ones with unique IDs & remapped servingId references
  const existingTableIds = new Set(baseDetails.nutritionTables.map(t => t.id));
  const incomingTables = incDetails.nutritionTables.map((t, idx) => {
    let nextId = t.id;
    let suffix = baseDetails.nutritionTables.length + idx + 1;
    while (existingTableIds.has(nextId)) {
      nextId = `t${suffix++}`;
    }
    existingTableIds.add(nextId);
    const remappedCols = t.columns.map(col => {
      if (!col.servingId) return col;
      const mappedServingId = servingIdMap.get(col.servingId);
      if (col.basis === 'serving' && !mappedServingId) {
        return { ...col, servingId: null };
      }
      return { ...col, servingId: mappedServingId ?? col.servingId };
    });
    return { ...t, id: nextId, panelId: options.panelId, columns: remappedCols };
  });

  if (baseDetails.nutritionTables.length > 0 && incomingTables.length > 0) {
    conflicts.push({
      field: 'nutritionTables',
      previousValue: `${baseDetails.nutritionTables.length} table(s) in earlier panel`,
      incomingValue: `${incomingTables.length} table(s) added from ${options.panelType} panel`,
      panelId: options.panelId,
    });
  }

  const mergedTables = [...baseDetails.nutritionTables, ...incomingTables];
  if (mergedTables.length > MAX_TABLES_PER_SCAN) {
    throw new ApiError(422, 'panel_limit_reached', `A scan can store at most ${MAX_TABLES_PER_SCAN} nutrition tables.`);
  }

  const mergedPack = {
    netQuantityRaw: baseDetails.pack.netQuantityRaw ?? incDetails.pack.netQuantityRaw,
    drainedQuantityRaw: baseDetails.pack.drainedQuantityRaw ?? incDetails.pack.drainedQuantityRaw,
    unitCountRaw: baseDetails.pack.unitCountRaw ?? incDetails.pack.unitCountRaw,
    multipackUnitQuantityRaw: baseDetails.pack.multipackUnitQuantityRaw ?? incDetails.pack.multipackUnitQuantityRaw,
    servingsPerContainerRaw: baseDetails.pack.servingsPerContainerRaw ?? incDetails.pack.servingsPerContainerRaw,
  };

  const mergedContains = Array.from(
    new Set([...base.allergenEvidence.containsStatements, ...incoming.allergenEvidence.containsStatements]),
  );
  const mergedMayContain = Array.from(
    new Set([...base.allergenEvidence.mayContainStatements, ...incoming.allergenEvidence.mayContainStatements]),
  );

  const combinedInput: ProductAnalysisOutput = {
    ...base,
    productName: baseName || incName,
    brand: base.brand || incoming.brand,
    novaGroup: base.novaGroup ?? incoming.novaGroup,
    rating: base.rating ?? incoming.rating,
    ingredients: mergedIngredients,
    nutrition: {
      rawText: [base.nutrition.rawText, incoming.nutrition.rawText].filter(Boolean).join('\n'),
      servingSizeLabel: base.nutrition.servingSizeLabel ?? incoming.nutrition.servingSizeLabel,
      nutrients: base.nutrition.nutrients.length > 0 ? base.nutrition.nutrients : incoming.nutrition.nutrients,
    },
    allergenEvidence: {
      containsStatements: mergedContains,
      mayContainStatements: mergedMayContain,
      status: pickCov(base.allergenEvidence.status, incoming.allergenEvidence.status),
    },
    warnings: Array.from(
      new Set([
        ...base.warnings,
        ...incoming.warnings,
        ...(conflicts.length > (baseDetails.multiPanelConflicts?.length ?? 0)
          ? [`Additional ${options.panelType} panel had differing values — review preserved values before relying on merged fields.`]
          : []),
      ]),
    ),
    labelDetails: {
      ...baseDetails,
      revision: nextRevision,
      coverage: mergedCoverage,
      pack: mergedPack,
      servingDefinitions: mergedServings,
      nutritionTables: mergedTables,
      ingredientsRaw: mergedIngredientsRaw,
      metadataNormalized: {
        storage: baseDetails.metadataNormalized?.storage ?? incDetails.metadataNormalized?.storage ?? null,
        dateRaw: baseDetails.metadataNormalized?.dateRaw ?? incDetails.metadataNormalized?.dateRaw ?? null,
        parsedIsoDate: baseDetails.metadataNormalized?.parsedIsoDate ?? incDetails.metadataNormalized?.parsedIsoDate ?? null,
        batch: baseDetails.metadataNormalized?.batch ?? incDetails.metadataNormalized?.batch ?? null,
        license: baseDetails.metadataNormalized?.license ?? incDetails.metadataNormalized?.license ?? null,
        manufacturer: baseDetails.metadataNormalized?.manufacturer ?? incDetails.metadataNormalized?.manufacturer ?? null,
        origin: baseDetails.metadataNormalized?.origin ?? incDetails.metadataNormalized?.origin ?? null,
        mrp: baseDetails.metadataNormalized?.mrp ?? incDetails.metadataNormalized?.mrp ?? null,
        preparation: baseDetails.metadataNormalized?.preparation ?? incDetails.metadataNormalized?.preparation ?? null,
        claims: Array.from(new Set([...(baseDetails.metadataNormalized?.claims ?? []), ...(incDetails.metadataNormalized?.claims ?? [])])),
      },
      sourcePanels: [
        ...baseDetails.sourcePanels,
        {
          panelId: options.panelId,
          panelType: options.panelType,
          revision: nextRevision,
          imageStorage: 'local_only' as const,
          coverage: incDetails.coverage,
          ...(options.capturedAt ? { capturedAt: options.capturedAt } : {}),
        },
      ],
      multiPanelConflicts: conflicts,
    },
  };

  const reEnriched = enrichAnalysisWithLabelDetails(combinedInput, {
    allergens: options.allergens,
    revision: nextRevision,
  });

  if (reEnriched.labelDetails) {
    reEnriched.labelDetails.sourcePanels = combinedInput.labelDetails!.sourcePanels;
    reEnriched.labelDetails.multiPanelConflicts = conflicts;
  }
  return reEnriched;
}
