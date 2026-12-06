import type {
  ColumnBasis,
  ColumnKind,
  PreparationState,
  RawNutritionTableSchema,
  RawPackSchema,
  RawServingDefinitionSchema,
  ReferenceSystem,
} from '@/ai/flows/product-analysis-types';
import { z } from 'zod';

export type ValueQualifier =
  | 'exact'
  | 'less_than'
  | 'less_equal'
  | 'greater_than'
  | 'approximate'
  | 'range'
  | 'trace'
  | 'unknown';

export type CanonicalUnit = 'kcal' | 'kJ' | 'g' | 'mg' | 'ug' | 'mL' | 'L' | '%' | 'IU' | 'other';

export interface ParsedQuantity {
  raw: string | null;
  qualifier: ValueQualifier;
  value: number | null;
  minValue: number | null;
  maxValue: number | null;
  unit: CanonicalUnit | null;
  unitRaw: string | null;
  ambiguousNumber: boolean;
  caveat: string | null;
}

export interface NormalizedNutritionCell extends ParsedQuantity {
  columnId: string;
  basis: ColumnBasis;
  kind: ColumnKind;
  reference: ReferenceSystem | null;
  prepState: PreparationState;
  derived: boolean;
  provenance: 'printed' | 'calculated' | 'unavailable';
}

export interface NormalizedNutritionRow {
  id: string;
  rawName: string;
  canonicalId: string | null;
  parentRowId: string | null;
  unitRaw: string | null;
  cells: Record<string, NormalizedNutritionCell>;
}

export interface NutritionConflict {
  id: string;
  kind: 'subset_exceeds_total' | 'basis_mismatch' | 'pack_math_mismatch' | 'serving_pack_mismatch' | 'unit_ambiguity';
  prepState: PreparationState;
  message: string;
  printedValues: string[];
  computedValue?: string;
}

export interface NormalizedPackInfo {
  netQuantity: ParsedQuantity | null;
  drainedQuantity: ParsedQuantity | null;
  unitCount: ParsedQuantity | null;
  multipackUnitQuantity: ParsedQuantity | null;
  servingsPerContainer: ParsedQuantity | null;
}

export interface NormalizedServingDef {
  id: string;
  raw: string;
  householdMeasureRaw: string | null;
  metricQuantity: ParsedQuantity | null;
  countQuantity: ParsedQuantity | null;
  servingsPerContainer: ParsedQuantity | null;
  prepState: PreparationState;
}

export interface NormalizedNutritionTable {
  id: string;
  panelId: string | null;
  rawHeader: string | null;
  state: PreparationState;
  columns: z.infer<typeof RawNutritionTableSchema>['columns'];
  rows: NormalizedNutritionRow[];
  footnotes: string[];
}

export interface NormalizedNutritionBundle {
  tables: NormalizedNutritionTable[];
  conflicts: NutritionConflict[];
  packInfo: NormalizedPackInfo;
  servings: NormalizedServingDef[];
}

const CANONICAL_NUTRIENT_MAP: Array<[RegExp, string]> = [
  [/^(?:energy|calories?|kcal|kj|energy value)$/i, 'energy'],
  [/^(?:proteins?|total protein)$/i, 'protein'],
  [/^(?:total\s+)?carbohydrates?(?:\s*\(.*\))?$/i, 'carbohydrates'],
  [/^(?:total\s+)?sugars?$/i, 'total_sugar'],
  [/^added\s+sugars?$/i, 'added_sugar'],
  [/^(?:dietary\s+)?fibr(?:e|er)s?(?:\s*\(.*\))?$/i, 'dietary_fiber'],
  [/^(?:total\s+)?fat$/i, 'total_fat'],
  [/^saturated\s+fat(?:ty\s+acids)?$/i, 'saturated_fat'],
  [/^trans\s+fat(?:ty\s+acids)?$/i, 'trans_fat'],
  [/^mono[\s-]?unsaturated\s+fat(?:ty\s+acids)?$/i, 'monounsaturated_fat'],
  [/^poly[\s-]?unsaturated\s+fat(?:ty\s+acids)?$/i, 'polyunsaturated_fat'],
  [/^cholesterol$/i, 'cholesterol'],
  [/^sodium$/i, 'sodium'],
  [/^salt(?:\s+equivalent)?$/i, 'salt'],
  [/^potassium$/i, 'potassium'],
  [/^calcium$/i, 'calcium'],
  [/^iron$/i, 'iron'],
  [/^vitamin\s+a$/i, 'vitamin_a'],
  [/^vitamin\s+c$/i, 'vitamin_c'],
  [/^vitamin\s+d$/i, 'vitamin_d'],
];

export function canonicalNutrientId(rawName: string): string | null {
  const trimmed = rawName.replace(/\s+/g, ' ').trim();
  for (const [re, id] of CANONICAL_NUTRIENT_MAP) {
    if (re.test(trimmed)) return id;
  }
  return null;
}

export function normalizeUnit(unitRaw: string | null | undefined): CanonicalUnit | null {
  if (!unitRaw) return null;
  const u = unitRaw.trim();
  if (!u) return null;
  const lower = u.toLowerCase();
  if (lower === 'kcal' || lower === 'cal' || lower === 'calories') return 'kcal';
  if (lower === 'kj') return 'kJ';
  if (lower === 'g' || lower === 'gm' || lower === 'gms' || lower === 'grams' || lower === 'gram') return 'g';
  if (lower === 'mg') return 'mg';
  if (lower === 'ug' || lower === 'µg' || lower === 'μg' || lower === 'mcg') return 'ug';
  if (lower === 'ml' || lower === 'milliliter' || lower === 'millilitre') return 'mL';
  if (lower === 'l' || lower === 'liter' || lower === 'litre') return 'L';
  if (lower === '%' || lower === 'pct' || lower === 'percent') return '%';
  if (lower === 'iu') return 'IU';
  return 'other';
}

export function isMassUnit(u: CanonicalUnit | null): u is 'g' | 'mg' | 'ug' {
  return u === 'g' || u === 'mg' || u === 'ug';
}

export function isVolumeUnit(u: CanonicalUnit | null): u is 'mL' | 'L' {
  return u === 'mL' || u === 'L';
}

export function isEnergyUnit(u: CanonicalUnit | null): u is 'kcal' | 'kJ' {
  return u === 'kcal' || u === 'kJ';
}

export function massToGrams(value: number, unit: 'g' | 'mg' | 'ug'): number {
  if (unit === 'g') return value;
  if (unit === 'mg') return value / 1000;
  return value / 1_000_000;
}

export function gramsToUnit(grams: number, unit: 'g' | 'mg' | 'ug'): number {
  if (unit === 'g') return grams;
  if (unit === 'mg') return grams * 1000;
  return grams * 1_000_000;
}

export function volumeToMl(value: number, unit: 'mL' | 'L'): number {
  return unit === 'L' ? value * 1000 : value;
}

export function mlToUnit(ml: number, unit: 'mL' | 'L'): number {
  return unit === 'L' ? ml / 1000 : ml;
}

/**
 * Unambiguously parses numeric tokens without conflating US thousands separators
 * when fractional intent is ambiguous (DATA_CONTRACT: decimal/rational certainty).
 */
function parseNumberToken(rawToken: string): { value: number | null; ambiguous: boolean } {
  const compact = rawToken.replace(/\u00a0/g, ' ').trim();
  if (!compact) return { value: null, ambiguous: false };
  // Space-grouped thousands e.g. "1 200" or "1 200,5"
  let normalized = compact.replace(/(\d)\s+(?=\d{3}(?:[^\d]|$))/g, '$1');
  if (/^\d{1,3}(?:,\d{3})+$/.test(normalized)) {
    // e.g. "1,234" could be 1.234 in comma-decimal locales vs 1234 in dot locales -> flag if 3 trailing digits without unit context? Still standard integer thousands vs European decimal:
    // Mark ambiguous if single comma followed by exact 3 digits and no dot, unless integer >= 1000 context.
    return { value: Number(normalized.replace(/,/g, '')), ambiguous: true };
  }
  if (/^\d+,\d+$/.test(normalized)) {
    normalized = normalized.replace(',', '.');
  } else if (/^\d{1,3}(?:,\d{3})+\.\d+$/.test(normalized)) {
    normalized = normalized.replace(/,/g, '');
  } else if (/^\d{1,3}(?:\.\d{3})+,\d+$/.test(normalized)) {
    normalized = normalized.replace(/\./g, '').replace(',', '.');
  }
  const parsed = Number(normalized);
  if (!Number.isFinite(parsed)) return { value: null, ambiguous: true };
  return { value: parsed, ambiguous: false };
}

export function roundClean(n: number, maxDecimals = 4): number {
  if (!Number.isFinite(n)) return n;
  const factor = 10 ** maxDecimals;
  const rounded = Math.round((n + Number.EPSILON) * factor) / factor;
  return Object.is(rounded, -0) ? 0 : rounded;
}

export function formatCleanNumber(n: number): string {
  const r = roundClean(n, 4);
  if (Number.isInteger(r)) return String(r);
  return String(r);
}

export function parseCellQuantity(rawInput: string | null | undefined, fallbackUnitRaw?: string | null): ParsedQuantity {
  const raw = rawInput?.trim() ?? null;
  const fallbackUnit = normalizeUnit(fallbackUnitRaw);
  if (!raw || raw === '-' || raw === '—' || raw === '–' || /^n\/?a$/i.test(raw) || raw === '?') {
    return {
      raw,
      qualifier: 'unknown',
      value: null,
      minValue: null,
      maxValue: null,
      unit: fallbackUnit,
      unitRaw: fallbackUnitRaw?.trim() || null,
      ambiguousNumber: false,
      caveat: null,
    };
  }

  if (/^(?:trace|tr\.?|negligible|nil)$/i.test(raw)) {
    return {
      raw,
      qualifier: 'trace',
      value: null,
      minValue: null,
      maxValue: null,
      unit: fallbackUnit,
      unitRaw: fallbackUnitRaw?.trim() || null,
      ambiguousNumber: false,
      caveat: 'Printed as trace/negligible; not treated as 0.',
    };
  }

  const approxPrefix = /^(?:~|≈|about|approx\.?|ca\.?)\s*/i;
  let working = raw;
  let isApprox = false;
  if (approxPrefix.test(working)) {
    isApprox = true;
    working = working.replace(approxPrefix, '').trim();
  }

  // Range: e.g. "10 - 12 g" or "4–5"
  const rangeMatch = /^(\d[\d\s.,]*)\s*[-–—~]\s*(\d[\d\s.,]*)\s*([a-zA-Zµμ%]+)?$/.exec(working);
  if (rangeMatch) {
    const a = parseNumberToken(rangeMatch[1]);
    const b = parseNumberToken(rangeMatch[2]);
    const unitStr = rangeMatch[3]?.trim() || fallbackUnitRaw?.trim() || null;
    const unit = normalizeUnit(unitStr) ?? fallbackUnit;
    if (a.value !== null && b.value !== null) {
      const minV = Math.min(a.value, b.value);
      const maxV = Math.max(a.value, b.value);
      return {
        raw,
        qualifier: 'range',
        value: null,
        minValue: minV,
        maxValue: maxV,
        unit,
        unitRaw: unitStr,
        ambiguousNumber: a.ambiguous || b.ambiguous,
        caveat: 'Printed as a range; exact point value not assumed.',
      };
    }
  }

  let qualifier: ValueQualifier = isApprox ? 'approximate' : 'exact';
  if (/^<=|^≤/.test(working)) {
    qualifier = 'less_equal';
    working = working.replace(/^(?:<=|≤)\s*/, '').trim();
  } else if (/^<|^less\s+than/i.test(working)) {
    qualifier = 'less_than';
    working = working.replace(/^(?:<|less\s+than)\s*/i, '').trim();
  } else if (/^>=|^≥|^>|^more\s+than/i.test(working)) {
    qualifier = 'greater_than';
    working = working.replace(/^(?:>=|≥|>|more\s+than)\s*/i, '').trim();
  }

  const singleMatch = /^(\d[\d\s.,]*)\s*([a-zA-Zµμ%]+)?$/.exec(working);
  if (!singleMatch) {
    return {
      raw,
      qualifier: 'unknown',
      value: null,
      minValue: null,
      maxValue: null,
      unit: fallbackUnit,
      unitRaw: fallbackUnitRaw?.trim() || null,
      ambiguousNumber: true,
      caveat: 'Unparsed label notation preserved as raw text.',
    };
  }

  const parsedNum = parseNumberToken(singleMatch[1]);
  const unitStr = singleMatch[2]?.trim() || fallbackUnitRaw?.trim() || null;
  const unit = normalizeUnit(unitStr) ?? fallbackUnit;
  if (parsedNum.value === null) {
    return {
      raw,
      qualifier: 'unknown',
      value: null,
      minValue: null,
      maxValue: null,
      unit,
      unitRaw: unitStr,
      ambiguousNumber: true,
      caveat: null,
    };
  }

  const caveat =
    parsedNum.value === 0 && qualifier === 'exact'
      ? 'Explicitly declared 0 on label (subject to label rounding rules).'
      : parsedNum.ambiguous
        ? 'Number formatting may be locale-dependent.'
        : null;

  return {
    raw,
    qualifier,
    value: parsedNum.value,
    minValue: null,
    maxValue: null,
    unit,
    unitRaw: unitStr,
    ambiguousNumber: parsedNum.ambiguous,
    caveat,
  };
}

/**
 * Parses prefixed pack/serving phrases (e.g. "Net quantity 200 g", "Servings per pack 5")
 * while keeping exact raw text intact.
 */
export function parsePackOrServingQuantity(
  rawInput: string | null | undefined,
  fallbackUnitRaw?: string | null,
): ParsedQuantity {
  const direct = parseCellQuantity(rawInput, fallbackUnitRaw);
  if (direct.qualifier !== 'unknown' || !rawInput) return direct;
  const trimmed = rawInput.trim();
  const stripped = trimmed
    .replace(
      /^(?:net\s*(?:qty|quantity|weight|wt\.?|vol(?:ume)?|contents?)|servings?\s*(?:per\s*(?:pack(?:age)?|container|box|bottle|bag))?|serving\s*size|portion\s*size|drained\s*(?:wt\.?|weight)|pack(?:age)?\s*size)\s*[:=-]?\s*/i,
      '',
    )
    .replace(/\s*(?:servings?|portions?|packs?)\s*$/i, '')
    .trim();
  if (!stripped || stripped === trimmed) return direct;
  const reparsed = parseCellQuantity(stripped, fallbackUnitRaw);
  if (reparsed.qualifier === 'unknown') return direct;
  return {
    ...reparsed,
    raw: trimmed,
  };
}

/**
 * Drops purely non-numeric row-label header columns (e.g. VLM-emitted "Nutrient" label column)
 * without ever discarding genuine measurement or reference columns.
 */
export function filterMeasurementColumns<
  TCol extends z.infer<typeof RawNutritionTableSchema>['columns'][number],
  TRow extends z.infer<typeof RawNutritionTableSchema>['rows'][number],
>(columns: TCol[], rows: TRow[]): TCol[] {
  const filtered = columns.filter(col => {
    const isLabelHeader =
      col.basis === 'other' &&
      col.kind === 'amount' &&
      /^(?:nutrients?|nutrition(?:\s+facts|\s+information)?|components?|items?)$/i.test(col.rawHeader.trim());
    if (!isLabelHeader) return true;
    // Keep if any cell contains a genuine parsed numeric/trace measurement
    return rows.some(row => {
      const cell = row.cells[col.id];
      if (!cell) return false;
      return parseCellQuantity(cell).qualifier !== 'unknown';
    });
  });
  return filtered.length > 0 ? filtered : columns;
}

/** Strips dropped column IDs from row cells so table column/cell invariants stay strict. */
export function pruneTableRowsToColumns<
  TCol extends { id: string },
  TRow extends z.infer<typeof RawNutritionTableSchema>['rows'][number],
>(columns: TCol[], rows: TRow[]): TRow[] {
  const allowedIds = new Set(columns.map(c => c.id));
  return rows.map(row => {
    const nextCells: Record<string, string | null> = {};
    for (const [k, v] of Object.entries(row.cells)) {
      if (allowedIds.has(k)) nextCells[k] = v;
    }
    return { ...row, cells: nextCells };
  });
}

export interface ScaleResult {
  allowed: boolean;
  reason?: string;
  qualifier: ValueQualifier;
  value: number | null;
  minValue: number | null;
  maxValue: number | null;
  unit: CanonicalUnit | null;
  formatted: string | null;
  derived: boolean;
}

/**
 * Scales a parsed quantity from `sourceBasisAmount` to `targetBasisAmount`
 * enforcing same prep-state and unit-family integrity (`calculation_cases.json` & `no_conversion_cases.json`).
 */
export function scaleQuantity(
  parsed: ParsedQuantity,
  sourceBasisAmount: number,
  targetBasisAmount: number,
  options: {
    sourcePrepState?: PreparationState;
    targetPrepState?: PreparationState;
    sourceUnit?: CanonicalUnit | null;
    targetUnit?: CanonicalUnit | null;
    densityGPerMl?: number | null;
    approximateFactor?: boolean;
    allowEnergyConversion?: boolean;
  } = {},
): ScaleResult {
  if (
    options.sourcePrepState &&
    options.targetPrepState &&
    options.sourcePrepState !== 'unknown' &&
    options.targetPrepState !== 'unknown' &&
    options.sourcePrepState !== options.targetPrepState
  ) {
    return {
      allowed: false,
      reason: 'Cannot convert between as_sold and as_prepared states.',
      qualifier: 'unknown',
      value: null,
      minValue: null,
      maxValue: null,
      unit: parsed.unit,
      formatted: null,
      derived: false,
    };
  }
  if (!Number.isFinite(sourceBasisAmount) || !Number.isFinite(targetBasisAmount) || sourceBasisAmount <= 0 || targetBasisAmount < 0) {
    return {
      allowed: false,
      reason: 'Invalid basis quantity.',
      qualifier: 'unknown',
      value: null,
      minValue: null,
      maxValue: null,
      unit: parsed.unit,
      formatted: null,
      derived: false,
    };
  }

  let effectiveSourceQty = sourceBasisAmount;
  let effectiveTargetQty = targetBasisAmount;
  const sUnit = options.sourceUnit ?? null;
  const tUnit = options.targetUnit ?? sUnit;

  if (sUnit && tUnit && sUnit !== tUnit) {
    if (isMassUnit(sUnit) && isMassUnit(tUnit)) {
      effectiveSourceQty = massToGrams(sourceBasisAmount, sUnit);
      effectiveTargetQty = massToGrams(targetBasisAmount, tUnit);
    } else if (isVolumeUnit(sUnit) && isVolumeUnit(tUnit)) {
      effectiveSourceQty = volumeToMl(sourceBasisAmount, sUnit);
      effectiveTargetQty = volumeToMl(targetBasisAmount, tUnit);
    } else if (options.densityGPerMl && options.densityGPerMl > 0) {
      if (isMassUnit(sUnit) && isVolumeUnit(tUnit)) {
        effectiveSourceQty = massToGrams(sourceBasisAmount, sUnit);
        effectiveTargetQty = volumeToMl(targetBasisAmount, tUnit) * options.densityGPerMl;
      } else if (isVolumeUnit(sUnit) && isMassUnit(tUnit)) {
        effectiveSourceQty = volumeToMl(sourceBasisAmount, sUnit) * options.densityGPerMl;
        effectiveTargetQty = massToGrams(targetBasisAmount, tUnit);
      } else {
        return {
          allowed: false,
          reason: 'Incompatible basis units.',
          qualifier: 'unknown',
          value: null,
          minValue: null,
          maxValue: null,
          unit: parsed.unit,
          formatted: null,
          derived: false,
        };
      }
    } else {
      return {
        allowed: false,
        reason: 'Mass and volume cannot be converted without verified product density.',
        qualifier: 'unknown',
        value: null,
        minValue: null,
        maxValue: null,
        unit: parsed.unit,
        formatted: null,
        derived: false,
      };
    }
  }

  if (parsed.qualifier === 'unknown' || parsed.qualifier === 'trace') {
    return {
      allowed: parsed.qualifier === 'trace',
      reason: parsed.qualifier === 'trace' ? 'Trace amount has no numeric point value.' : 'Missing or unknown value.',
      qualifier: parsed.qualifier,
      value: null,
      minValue: null,
      maxValue: null,
      unit: parsed.unit,
      formatted: parsed.qualifier === 'trace' ? 'Trace' : null,
      derived: false,
    };
  }

  const ratio = effectiveTargetQty / effectiveSourceQty;
  const qualifier: ValueQualifier =
    options.approximateFactor && parsed.qualifier === 'exact' ? 'approximate' : parsed.qualifier;

  const prefix =
    qualifier === 'less_than'
      ? '<'
      : qualifier === 'less_equal'
        ? '<='
        : qualifier === 'greater_than'
          ? '>'
          : qualifier === 'approximate'
            ? '~'
            : '';

  if (parsed.qualifier === 'range' && parsed.minValue !== null && parsed.maxValue !== null) {
    const minV = roundClean(parsed.minValue * ratio, 4);
    const maxV = roundClean(parsed.maxValue * ratio, 4);
    const unitLabel = parsed.unitRaw ?? parsed.unit ?? '';
    return {
      allowed: true,
      qualifier,
      value: null,
      minValue: minV,
      maxValue: maxV,
      unit: parsed.unit,
      formatted: `${formatCleanNumber(minV)}–${formatCleanNumber(maxV)}${unitLabel ? ` ${unitLabel}` : ''}`,
      derived: true,
    };
  }

  if (parsed.value === null) {
    return {
      allowed: false,
      reason: 'Missing numeric value.',
      qualifier: 'unknown',
      value: null,
      minValue: null,
      maxValue: null,
      unit: parsed.unit,
      formatted: null,
      derived: false,
    };
  }

  const scaled = roundClean(parsed.value * ratio, 4);
  const unitLabel = parsed.unitRaw ?? parsed.unit ?? '';
  return {
    allowed: true,
    qualifier,
    value: scaled,
    minValue: null,
    maxValue: null,
    unit: parsed.unit,
    formatted: `${prefix}${formatCleanNumber(scaled)}${unitLabel ? ` ${unitLabel}` : ''}`,
    derived: Math.abs(ratio - 1) > 1e-9,
  };
}

export function convertEnergy(value: number, fromUnit: 'kcal' | 'kJ', toUnit: 'kcal' | 'kJ'): number {
  if (fromUnit === toUnit) return value;
  return fromUnit === 'kcal' ? roundClean(value * 4.184, 2) : roundClean(value / 4.184, 2);
}

function getMassBasisFromColumn(
  col: z.infer<typeof RawNutritionTableSchema>['columns'][number],
  servings: NormalizedServingDef[],
  pack: NormalizedPackInfo,
): { qty: number; unit: CanonicalUnit; approximate: boolean } | null {
  if (col.basis === 'per100g') return { qty: 100, unit: 'g', approximate: false };
  if (col.basis === 'per100mL') return { qty: 100, unit: 'mL', approximate: false };
  if (col.basisQuantityRaw) {
    const q = parseCellQuantity(col.basisQuantityRaw, col.basisUnitRaw);
    if (q.value && q.unit && (isMassUnit(q.unit) || isVolumeUnit(q.unit))) {
      return { qty: q.value, unit: q.unit, approximate: q.qualifier === 'approximate' };
    }
  }
  if (col.basis === 'serving') {
    const def = col.servingId ? servings.find(s => s.id === col.servingId) : servings[0];
    if (def?.metricQuantity?.value && def.metricQuantity.unit) {
      return {
        qty: def.metricQuantity.value,
        unit: def.metricQuantity.unit,
        approximate: def.metricQuantity.qualifier === 'approximate',
      };
    }
  }
  if (col.basis === 'pack' && pack.netQuantity?.value && pack.netQuantity.unit) {
    return {
      qty: pack.netQuantity.value,
      unit: pack.netQuantity.unit,
      approximate: pack.netQuantity.qualifier === 'approximate',
    };
  }
  return null;
}

export function detectNutritionConflicts(
  tables: NormalizedNutritionTable[],
  packInfo: NormalizedPackInfo,
  servings: NormalizedServingDef[],
): NutritionConflict[] {
  const conflicts: NutritionConflict[] = [];

  for (const table of tables) {
    // 1. Subset > total check within same column and same prep state
    const byId = new Map(table.rows.map(r => [r.canonicalId ?? r.id, r]));
    const totalSugar = byId.get('total_sugar');
    const addedSugar = byId.get('added_sugar');
    if (totalSugar && addedSugar) {
      for (const col of table.columns) {
        if (col.kind !== 'amount') continue;
        const tot = totalSugar.cells[col.id];
        const add = addedSugar.cells[col.id];
        if (tot?.value != null && add?.value != null && isMassUnit(tot.unit) && isMassUnit(add.unit)) {
          const totG = massToGrams(tot.value, tot.unit);
          const addG = massToGrams(add.value, add.unit);
          if (addG > totG + 0.5) {
            conflicts.push({
              id: `${table.id}:added_sugar:${col.id}`,
              kind: 'subset_exceeds_total',
              prepState: table.state,
              message: `Added sugar (${add.raw}) exceeds total sugar (${tot.raw}) in column "${col.rawHeader || col.basis}". Review printed label.`,
              printedValues: [tot.raw ?? '', add.raw ?? ''].filter(Boolean),
            });
          }
        }
      }
    }

    const totalFat = byId.get('total_fat');
    const satFat = byId.get('saturated_fat');
    const transFat = byId.get('trans_fat');
    if (totalFat && (satFat || transFat)) {
      for (const col of table.columns) {
        if (col.kind !== 'amount') continue;
        const tot = totalFat.cells[col.id];
        if (tot?.value == null || !isMassUnit(tot.unit)) continue;
        const sat = satFat?.cells[col.id];
        const trans = transFat?.cells[col.id];
        const sumG =
          (sat?.value != null && isMassUnit(sat.unit) ? massToGrams(sat.value, sat.unit) : 0) +
          (trans?.value != null && isMassUnit(trans.unit) ? massToGrams(trans.value, trans.unit) : 0);
        const totG = massToGrams(tot.value, tot.unit);
        if (sumG > totG + 0.5) {
          conflicts.push({
            id: `${table.id}:fat_subset:${col.id}`,
            kind: 'subset_exceeds_total',
            prepState: table.state,
            message: `Saturated + trans fat exceeds total fat (${tot.raw}) in column "${col.rawHeader || col.basis}". Preserve both printed values.`,
            printedValues: [tot.raw ?? '', sat?.raw ?? '', trans?.raw ?? ''].filter(Boolean),
          });
        }
      }
    }

    // 2. Column-to-column compatible scaling check (per 100g vs per serving vs per pack)
    const amountCols = table.columns.filter(c => c.kind === 'amount');
    if (amountCols.length >= 2) {
      const refCol = amountCols.find(c => c.basis === 'per100g' || c.basis === 'per100mL') ?? amountCols[0];
      const refBasis = getMassBasisFromColumn(refCol, servings, packInfo);
      if (refBasis) {
        for (const otherCol of amountCols) {
          if (otherCol.id === refCol.id) continue;
          const otherBasis = getMassBasisFromColumn(otherCol, servings, packInfo);
          if (!otherBasis || otherBasis.unit !== refBasis.unit) continue;
          for (const row of table.rows) {
            const cRef = row.cells[refCol.id];
            const cOther = row.cells[otherCol.id];
            if (
              cRef?.qualifier !== 'exact' ||
              cOther?.qualifier !== 'exact' ||
              cRef.value == null ||
              cOther.value == null ||
              cRef.unit !== cOther.unit
            ) {
              continue;
            }
            const expected = (cRef.value * otherBasis.qty) / refBasis.qty;
            const tol = Math.max(Math.abs(expected) * 0.08, cRef.unit === 'kcal' ? 15 : 1.0);
            if (Math.abs(expected - cOther.value) > tol) {
              conflicts.push({
                id: `${table.id}:col_mismatch:${row.id}:${refCol.id}:${otherCol.id}`,
                kind: 'basis_mismatch',
                prepState: table.state,
                message: `${row.rawName}: printed "${cOther.raw}" in "${otherCol.rawHeader || otherCol.basis}" differs from ${formatCleanNumber(expected)} ${cOther.unitRaw ?? ''} implied by "${refCol.rawHeader || refCol.basis}". Both values kept.`,
                printedValues: [cRef.raw ?? '', cOther.raw ?? ''].filter(Boolean),
                computedValue: formatCleanNumber(expected),
              });
            }
          }
        }
      }
    }
  }

  // 3. Pack net weight vs servings * serving metric mass
  if (packInfo.netQuantity?.value && packInfo.servingsPerContainer?.value && servings[0]?.metricQuantity?.value) {
    const net = packInfo.netQuantity;
    const serv = servings[0].metricQuantity;
    const count = packInfo.servingsPerContainer;
    if (net.unit && serv.unit && isMassUnit(net.unit) && isMassUnit(serv.unit) && count.qualifier === 'exact') {
      const expectedTotalG = count.value! * massToGrams(serv.value!, serv.unit);
      const netG = massToGrams(net.value!, net.unit);
      const tol = Math.max(netG * 0.1, 5);
      if (Math.abs(expectedTotalG - netG) > tol) {
        conflicts.push({
          id: 'pack:servings_net_mismatch',
          kind: 'pack_math_mismatch',
          prepState: 'unknown',
          message: `Net quantity (${net.raw}) differs from ${count.raw} servings × ${serv.raw}. Check packaging.`,
          printedValues: [net.raw ?? '', `${count.raw} × ${serv.raw}`],
          computedValue: `${formatCleanNumber(expectedTotalG)} g`,
        });
      }
    }
  }

  return conflicts;
}

export function normalizeNutritionBundle(input: {
  tables: Array<z.infer<typeof RawNutritionTableSchema>>;
  pack: z.infer<typeof RawPackSchema>;
  servings: Array<z.infer<typeof RawServingDefinitionSchema>>;
}): NormalizedNutritionBundle {
  const packInfo: NormalizedPackInfo = {
    netQuantity: input.pack.netQuantityRaw ? parsePackOrServingQuantity(input.pack.netQuantityRaw) : null,
    drainedQuantity: input.pack.drainedQuantityRaw ? parsePackOrServingQuantity(input.pack.drainedQuantityRaw) : null,
    unitCount: input.pack.unitCountRaw ? parsePackOrServingQuantity(input.pack.unitCountRaw) : null,
    multipackUnitQuantity: input.pack.multipackUnitQuantityRaw
      ? parsePackOrServingQuantity(input.pack.multipackUnitQuantityRaw)
      : null,
    servingsPerContainer: input.pack.servingsPerContainerRaw
      ? parsePackOrServingQuantity(input.pack.servingsPerContainerRaw)
      : null,
  };

  const servings: NormalizedServingDef[] = input.servings.map(s => ({
    id: s.id,
    raw: s.raw,
    householdMeasureRaw: s.householdMeasureRaw,
    metricQuantity: s.metricRaw ? parsePackOrServingQuantity(s.metricRaw) : null,
    countQuantity: s.countRaw ? parsePackOrServingQuantity(s.countRaw) : null,
    servingsPerContainer: s.servingsPerContainerRaw ? parsePackOrServingQuantity(s.servingsPerContainerRaw) : null,
    prepState: s.prepState,
  }));

  const tables: NormalizedNutritionTable[] = input.tables.map(t => {
    const cols = filterMeasurementColumns(t.columns, t.rows);
    return {
      id: t.id,
      panelId: t.panelId ?? null,
      rawHeader: t.rawHeader ?? null,
      state: t.state,
      columns: cols,
      footnotes: t.footnotes,
      rows: t.rows.map(r => {
        const cells: Record<string, NormalizedNutritionCell> = {};
        for (const col of cols) {
          const rawCell = Object.prototype.hasOwnProperty.call(r.cells, col.id) ? r.cells[col.id] : null;
          const parsed = parseCellQuantity(rawCell, col.kind === 'reference_percent' ? '%' : r.unitRaw);
          cells[col.id] = {
            ...parsed,
            columnId: col.id,
            basis: col.basis,
            kind: col.kind,
            reference: col.reference,
            prepState: t.state,
            derived: false,
            provenance: parsed.qualifier === 'unknown' ? 'unavailable' : 'printed',
          };
        }
        return {
          id: r.id,
          rawName: r.name,
          canonicalId: canonicalNutrientId(r.name),
          parentRowId: r.parentRowId ?? null,
          unitRaw: r.unitRaw ?? null,
          cells,
        };
      }),
    };
  });

  const conflicts = detectNutritionConflicts(tables, packInfo, servings);
  return { tables, conflicts, packInfo, servings };
}
