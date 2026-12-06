import type { IngredientBasis } from '@/ai/flows/product-analysis-types';
import { extractExplicitDisplayCodes, inspectAdditives } from '@/lib/additives';

export interface ParsedPercent {
  raw: string;
  value: number | null;
  minValue: number | null;
  maxValue: number | null;
  qualifier: 'exact' | 'approximate' | 'less_than' | 'less_equal' | 'greater_than' | 'range' | 'unknown';
  basis: 'product' | 'compound' | 'unknown';
  footnoteMarker: string | null;
}

export interface IngredientNode {
  id: string;
  order: number;
  rawText: string;
  name: string;
  percent: ParsedPercent | null;
  basis: 'product' | 'compound' | 'unknown';
  children: IngredientNode[];
  additiveCodes: string[];
  categories: string[];
}

export interface CategoryCountItem {
  category: string;
  count: number;
}

export interface IngredientTreeSummary {
  rawText: string | null;
  basis: IngredientBasis;
  basisVerified: boolean;
  footnotesResolved: boolean;
  hasUnresolvedMarkers: boolean;
  nodes: IngredientNode[];
  declaredTopLevelSum: number | null;
  unspecifiedResidual: number | null;
  donutEligible: boolean;
  donutIneligibleReason: string | null;
  categoryCounts: {
    scope: 'top_level_items';
    isWeightEstimate: false;
    note: string;
    items: CategoryCountItem[];
  };
}

/**
 * Splits a comma/semicolon list outside balanced (), [], and {} groups,
 * without splitting decimal commas like "12,5%" inside tokens.
 */
export function splitBalancedList(raw: string): string[] {
  const out: string[] = [];
  const stack: string[] = [];
  let buf = '';
  for (let i = 0; i < raw.length; i++) {
    const ch = raw[i];
    if (ch === '(' || ch === '[' || ch === '{') {
      stack.push(ch);
      buf += ch;
      continue;
    }
    if (ch === ')' || ch === ']' || ch === '}') {
      const expected = ch === ')' ? '(' : ch === ']' ? '[' : '{';
      if (stack.length > 0 && stack[stack.length - 1] === expected) {
        stack.pop();
      } else {
        const idx = stack.lastIndexOf(expected);
        if (idx >= 0) stack.splice(idx);
      }
      buf += ch;
      continue;
    }
    const prev = i > 0 ? raw[i - 1] : '';
    const next = i + 1 < raw.length ? raw[i + 1] : '';
    const isDecimalComma = ch === ',' && /\d/.test(prev) && /\d/.test(next);
    if ((ch === ',' || ch === ';') && !isDecimalComma && stack.length === 0) {
      const cleaned = buf.replace(/\s+/g, ' ').trim();
      if (cleaned) out.push(cleaned);
      buf = '';
    } else {
      buf += ch;
    }
  }
  const tail = buf.replace(/\s+/g, ' ').trim();
  if (tail) out.push(tail);
  return out;
}

export function extractPercentFromSegment(text: string): {
  percent: ParsedPercent | null;
  cleanedName: string;
} {
  // Match expressions like "(40%)", "(24%^)", "(12% of product)", "(~10%)", "(<1%)", "25.1%"
  const parenPctRe =
    /\(\s*([~≈<>≤≥]*\s*\d+(?:[.,]\d+)?(?:\s*[-–]\s*\d+(?:[.,]\d+)?)?\s*%(?:\s*(?:of\s+(?:the\s+)?product|of\s+compound|w\/w|v\/v))?(?:\s*[\^*†‡]+)?)\s*\)/i;
  const trailingPctRe =
    /\s+([~≈<>≤≥]*\s*\d+(?:[.,]\d+)?(?:\s*[-–]\s*\d+(?:[.,]\d+)?)?\s*%(?:\s*(?:of\s+(?:the\s+)?product|of\s+compound|w\/w|v\/v))?(?:\s*[\^*†‡]+)?)\s*$/i;

  let match = parenPctRe.exec(text);
  let matchedRaw: string | null = null;
  let stripped = text;

  if (match) {
    matchedRaw = match[1].trim();
    stripped = (text.slice(0, match.index) + text.slice(match.index + match[0].length))
      .replace(/\s+/g, ' ')
      .trim();
  } else {
    match = trailingPctRe.exec(text);
    if (match) {
      matchedRaw = match[1].trim();
      stripped = text.slice(0, match.index).replace(/\s+/g, ' ').trim();
    }
  }

  if (!matchedRaw) {
    return { percent: null, cleanedName: text.trim() };
  }

  const markerMatch = /([\^*†‡]+)\s*$/.exec(matchedRaw);
  const footnoteMarker = markerMatch ? markerMatch[1] : null;
  const basis: 'product' | 'compound' | 'unknown' = /of\s+(?:the\s+)?product/i.test(matchedRaw)
    ? 'product'
    : /of\s+compound/i.test(matchedRaw)
      ? 'compound'
      : 'unknown';

  const core = matchedRaw
    .replace(/([\^*†‡]+)\s*$/, '')
    .replace(/of\s+(?:the\s+)?product|of\s+compound|w\/w|v\/v/gi, '')
    .replace(/%/g, '')
    .trim();

  let qualifier: ParsedPercent['qualifier'] = 'exact';
  let body = core;
  if (/^[~≈]/.test(body)) {
    qualifier = 'approximate';
    body = body.slice(1).trim();
  } else if (/^(?:<=|≤)/.test(body)) {
    qualifier = 'less_equal';
    body = body.replace(/^(?:<=|≤)\s*/, '');
  } else if (/^</.test(body)) {
    qualifier = 'less_than';
    body = body.slice(1).trim();
  } else if (/^(?:>=|≥|>)/.test(body)) {
    qualifier = 'greater_than';
    body = body.replace(/^(?:>=|≥|>)\s*/, '');
  }

  const rangeMatch = /^(\d+(?:[.,]\d+)?)\s*[-–]\s*(\d+(?:[.,]\d+)?)$/.exec(body);
  if (rangeMatch) {
    const minValue = Number(rangeMatch[1].replace(',', '.'));
    const maxValue = Number(rangeMatch[2].replace(',', '.'));
    return {
      percent: {
        raw: matchedRaw,
        value: null,
        minValue: Number.isFinite(minValue) ? minValue : null,
        maxValue: Number.isFinite(maxValue) ? maxValue : null,
        qualifier: 'range',
        basis,
        footnoteMarker,
      },
      cleanedName: stripped || text.trim(),
    };
  }

  const num = Number(body.replace(',', '.'));
  return {
    percent: {
      raw: matchedRaw,
      value: Number.isFinite(num) ? num : null,
      minValue: null,
      maxValue: null,
      qualifier: Number.isFinite(num) ? qualifier : 'unknown',
      basis,
      footnoteMarker,
    },
    cleanedName: stripped || text.trim(),
  };
}

function splitNameAndBraceChildren(segment: string): { head: string; childBlock: string | null } {
  // Look for balanced {...} compound sub-list anywhere at the end (or after heading).
  const firstBrace = segment.indexOf('{');
  if (firstBrace >= 0) {
    let depth = 0;
    for (let i = firstBrace; i < segment.length; i++) {
      if (segment[i] === '{') depth++;
      else if (segment[i] === '}') {
        depth--;
        if (depth === 0) {
          const inner = segment.slice(firstBrace + 1, i).trim();
          const head = (segment.slice(0, firstBrace) + segment.slice(i + 1)).replace(/\s+/g, ' ').trim();
          return { head, childBlock: inner || null };
        }
      }
    }
  }
  return { head: segment, childBlock: null };
}

function classifyIngredientCategories(name: string, rawSegment: string): string[] {
  const lower = name.toLowerCase();
  const cats: string[] = [];
  if (/\b(?:oat|oats|wheat|rice|barley|corn|maize|rye|millet|quinoa|flour|bran|semolina|maida)\b/.test(lower)) {
    cats.push('Grains & Cereals');
  }
  if (/\b(?:sugar|glucose|dextrose|fructose|sucrose|honey|syrup|molasses|maltodextrin|jaggery)\b/.test(lower)) {
    cats.push('Sugars & Sweeteners');
  }
  if (/\b(?:almond|almonds|cashew|walnut|hazelnut|pistachio|peanut|cranberry|raisin|date|fruit|berry|nut|seed|sesame|flax|chia|coconut)\b/.test(lower)) {
    cats.push('Fruits, Nuts & Seeds');
  }
  if (/\b(?:oil|fat|butter|ghee|margarine|palmolein|lecithin|shortening)\b/.test(lower)) {
    cats.push('Fats & Oils');
  }
  if (/\b(?:milk|whey|casein|cream|yogurt|cheese|soy|soya|egg|gluten)\b/.test(lower)) {
    cats.push('Dairy, Soy & Egg');
  }
  if (/\b(?:salt|iodized salt|sodium|vitamin|mineral|calcium|iron|zinc)\b/.test(lower)) {
    cats.push('Salt & Fortificants');
  }
  const additiveCheck = inspectAdditives([rawSegment]);
  if (
    additiveCheck.hasAdditives ||
    /\b(?:emulsifier|stabilizer|stabiliser|preservative|antioxidant|raising agent|acidity regulator|thickener|flavour|flavouring|flavor|colour|color)\b/.test(
      lower,
    )
  ) {
    cats.push('Additives & Flavourings');
  }
  if (cats.length === 0) cats.push('Other');
  return cats;
}

function buildNodes(
  segments: string[],
  prefix: string,
  defaultBasis: 'product' | 'compound' | 'unknown',
): IngredientNode[] {
  return segments.map((seg, idx) => {
    const id = `${prefix}${idx + 1}`;
    const { head, childBlock } = splitNameAndBraceChildren(seg);
    const { percent, cleanedName } = extractPercentFromSegment(head);
    const children = childBlock
      ? buildNodes(splitBalancedList(childBlock), `${id}.`, percent?.basis === 'product' ? 'product' : 'unknown')
      : [];
    const nodeBasis = percent?.basis && percent.basis !== 'unknown' ? percent.basis : defaultBasis;
    const codes = extractExplicitDisplayCodes(seg).map(c => c.display);
    return {
      id,
      order: idx + 1,
      rawText: seg,
      name: cleanedName,
      percent,
      basis: nodeBasis,
      children,
      additiveCodes: codes,
      categories: classifyIngredientCategories(cleanedName, seg),
    };
  });
}

export function buildIngredientTree(input: {
  ingredientsRaw?: string | null;
  ingredientsList?: string[];
  basisHint?: IngredientBasis | null;
  basisText?: string | null;
  footnotes?: string[];
}): IngredientTreeSummary {
  const rawJoined =
    input.ingredientsRaw?.trim() ||
    (input.ingredientsList && input.ingredientsList.length > 0 ? input.ingredientsList.join(', ') : null);

  if (!rawJoined) {
    return {
      rawText: null,
      basis: input.basisHint ?? 'unknown',
      basisVerified: false,
      footnotesResolved: false,
      hasUnresolvedMarkers: false,
      nodes: [],
      declaredTopLevelSum: null,
      unspecifiedResidual: null,
      donutEligible: false,
      donutIneligibleReason: 'No ingredient list was extracted.',
      categoryCounts: {
        scope: 'top_level_items',
        isWeightEstimate: false,
        note: 'Counts represent ingredient items, not product weight.',
        items: [],
      },
    };
  }

  // Strip optional trailing basis sentences after period if distinct from last item?
  // Detect explicit product-mass basis in rawText or basisText!
  const combinedBasisText = `${input.basisText ?? ''} ${rawJoined} ${(input.footnotes ?? []).join(' ')}`.toLowerCase();
  const explicitProductBasis =
    input.basisHint === 'product' ||
    /\b(?:final\s+product\s+mass|by\s+(?:final\s+)?product\s+weight|of\s+(?:the\s+)?product)\b/.test(combinedBasisText);

  const basis: IngredientBasis = explicitProductBasis
    ? 'product'
    : input.basisHint ?? 'unknown';

  // Extract segments from ingredientsRaw; drop trailing sentence like "Percentages are by final product mass."
  const cleanedRawForSplit = rawJoined
    .replace(/\.\s*percentages?\s+are\s+by\s+[^.]+\.?$/i, '')
    .replace(/\.\s*$/i, '')
    .trim();

  const topSegments = splitBalancedList(cleanedRawForSplit);
  const nodes = buildNodes(topSegments, 'i', basis === 'product' ? 'product' : 'unknown');

  const hasUnresolvedMarkers = nodes.some(
    n =>
      Boolean(n.percent?.footnoteMarker) ||
      n.children.some(c => Boolean(c.percent?.footnoteMarker)),
  ) && (input.footnotes?.length ?? 0) === 0;

  // Footnotes resolved only when there are no dangling markers without footnote explanations.
  const footnotesResolved = !hasUnresolvedMarkers;
  const basisVerified = basis === 'product' && footnotesResolved;

  let topLevelExactSum = 0;
  let hasQuantifiedTop = false;
  let hasNonPointTop = false;

  for (const node of nodes) {
    const pct = node.percent;
    if (!pct) continue;
    hasQuantifiedTop = true;
    if (pct.qualifier !== 'exact' || pct.value === null || Boolean(pct.footnoteMarker && !footnotesResolved)) {
      hasNonPointTop = true;
    } else {
      topLevelExactSum += pct.value;
    }
  }

  const roundedSum = hasQuantifiedTop ? Math.round(topLevelExactSum * 100) / 100 : null;
  let donutEligible = false;
  let donutIneligibleReason: string | null = null;
  let unspecifiedResidual: number | null = null;

  if (!hasQuantifiedTop) {
    donutIneligibleReason = 'No declared ingredient percentages were found on the label.';
  } else if (hasUnresolvedMarkers) {
    donutIneligibleReason = 'Composition basis includes unresolved footnote markers (e.g. ^) without verified product-weight clarification.';
  } else if (basis !== 'product') {
    donutIneligibleReason = 'Ingredient percentage basis is not verified against whole final product mass.';
  } else if (hasNonPointTop) {
    donutIneligibleReason = 'Some ingredient percentages use ranges or qualifiers rather than exact point values.';
  } else if (roundedSum !== null && roundedSum > 100.5) {
    donutIneligibleReason = `Declared percentages sum to ${roundedSum}%, exceeding 100%. Review label.`;
  } else if (roundedSum !== null) {
    donutEligible = true;
    unspecifiedResidual = Math.max(0, Math.round((100 - roundedSum) * 100) / 100);
  }

  const counts = new Map<string, number>();
  for (const node of nodes) {
    // Use primary category for exclusive overview or allow multi-tag? DATA_CONTRACT: clearly state count rule.
    const primary = node.categories[0] ?? 'Other';
    counts.set(primary, (counts.get(primary) ?? 0) + 1);
  }

  return {
    rawText: rawJoined,
    basis,
    basisVerified,
    footnotesResolved,
    hasUnresolvedMarkers,
    nodes,
    declaredTopLevelSum: roundedSum,
    unspecifiedResidual,
    donutEligible,
    donutIneligibleReason,
    categoryCounts: {
      scope: 'top_level_items',
      isWeightEstimate: false,
      note: 'Top-level ingredient item counts by primary classification (not product weight).',
      items: Array.from(counts.entries()).map(([category, count]) => ({ category, count })),
    },
  };
}
