import catalogData from '@/data/additives.json';

export const ADDITIVE_CATALOG_VERSION = 1;

export interface AdditiveCatalogEntry {
  name: string;
  code: string;
  category: string;
  foldedName: string;
  nameAliases: string[];
  normalizedCodes: string[];
}

export interface DetectedAdditiveEntry {
  name: string;
  code: string;
  category: string;
}

export interface AdditiveInspection {
  matchedEntries: DetectedAdditiveEntry[];
  unrecognizedCodes: string[];
  additives: string[];
  hasAdditives: boolean;
  catalogVersion: number;
}

const FOLD_FROM = 'áàâäãåąéèêëęíìîïıóòôöõőøúùûüűñńçćčłśşšźżžğýÿёيكةأإآ';
const FOLD_TO = 'aaaaaaaeeeeeiiiiiooooooouuuuunnccclssszzzgyyеیکهااا';

export function foldAdditiveText(input: string): string {
  let out = '';
  for (const ch of input.toLowerCase()) {
    const idx = FOLD_FROM.indexOf(ch);
    out += idx < 0 ? ch : FOLD_TO[idx];
  }
  return out;
}

/**
 * Matches explicit E-number and INS codes including parenthesized/spaced subtypes
 * such as E500(ii), INS 500ii, INS 500 iii, and E160a(i), while enforcing
 * full-token boundaries without truncating parenthesized suffixes (R3-012).
 */
const EXPLICIT_CODE_RE =
  /(?<![a-z0-9])(e|ins)[\s\-]*([0-9]{3,4}(?:(?:\s*\([ivx]+\)|[ivx]{1,4}|\s+[ivx]{1,4})|[a-z](?:\s*\([ivx]+\)|\s+[ivx]{1,4}|[ivx]{1,4})?)?)(?![a-z0-9])/gi;

/** Normalizes "INS 500ii", "E500(ii)", "E 320", "INS-320" -> "500ii" / "320". */
export function normalizeAdditiveCodeCore(raw: string): string {
  const cleaned = raw.toLowerCase().replace(/[\s\-()]/g, '');
  return cleaned.replace(/^(?:ins|e)/, '');
}

function isPrecededByVitaminWord(text: string, matchIndex: number, prefix: string): boolean {
  if (prefix.toLowerCase() !== 'e' || matchIndex <= 0) return false;
  return /\bvitamin\s*$/i.test(text.slice(0, matchIndex));
}

export function extractExplicitDisplayCodes(text: string): Array<{ display: string; core: string }> {
  const seen = new Set<string>();
  const out: Array<{ display: string; core: string }> = [];
  EXPLICIT_CODE_RE.lastIndex = 0;
  let m: RegExpExecArray | null;
  while ((m = EXPLICIT_CODE_RE.exec(text)) !== null) {
    const prefix = m[1].toUpperCase();
    if (isPrecededByVitaminWord(text, m.index, prefix)) continue;
    const suffix = m[2].replace(/\s+/g, '');
    const core = normalizeAdditiveCodeCore(`${prefix}${suffix}`);
    if (core && !seen.has(core)) {
      seen.add(core);
      out.push({ display: `${prefix} ${suffix}`, core });
    }
  }
  return out;
}

export function extractNormalizedAdditiveCodes(text: string): Set<string> {
  return new Set(extractExplicitDisplayCodes(text).map(t => t.core));
}

function buildNameAliases(name: string): string[] {
  const folded = foldAdditiveText(name).trim();
  const aliases = new Set<string>();
  if (folded) aliases.add(folded);

  // Also allow matching the base name without trailing parenthetical acronym/alias
  // (e.g., "Sodium Hydrogen Carbonate" from "Sodium Hydrogen Carbonate (Baking Soda)").
  const withoutParen = folded.replace(/\s*\([^)]*\)/g, ' ').replace(/\s+/g, ' ').trim();
  if (withoutParen && withoutParen.includes('/')) {
    // e.g. "Soy / Sunflower Lecithin" -> "soy lecithin", "sunflower lecithin"
    const parts = withoutParen.split('/').map(p => p.trim()).filter(Boolean);
    const tailWords = parts[parts.length - 1]?.split(' ') ?? [];
    const sharedNoun = tailWords.length > 1 ? tailWords[tailWords.length - 1] : '';
    for (const part of parts) {
      if (part.includes(' ')) aliases.add(part);
      else if (sharedNoun) aliases.add(`${part} ${sharedNoun}`);
    }
  } else if (withoutParen && withoutParen !== folded) {
    aliases.add(withoutParen);
  }

  // Extract explicit parenthetical aliases except generic nutrient synonyms like "Vitamin C".
  const parenMatch = /\(([^)]+)\)/.exec(folded);
  if (parenMatch) {
    const inner = parenMatch[1].trim();
    if (inner && inner !== 'vitamin c') {
      aliases.add(inner);
    }
  }
  if (folded.includes('sodium hydrogen carbonate')) {
    aliases.add('sodium bicarbonate');
  }
  return Array.from(aliases);
}

const CATALOG: AdditiveCatalogEntry[] = (catalogData as Array<{ name: string; code?: string; category?: string }>).map(
  entry => ({
    name: entry.name,
    code: entry.code ?? '',
    category: entry.category ?? '',
    foldedName: foldAdditiveText(entry.name),
    nameAliases: buildNameAliases(entry.name),
    normalizedCodes: Array.from(extractNormalizedAdditiveCodes(entry.code ?? '')),
  }),
);

function escapeRegExp(value: string): string {
  return value.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
}

function containsWholePhrase(haystack: string, needle: string): boolean {
  if (!needle) return false;
  const pattern = new RegExp(`(^|[^a-z0-9])${escapeRegExp(needle)}(?=[^a-z0-9]|$)`);
  return pattern.test(haystack);
}

/**
 * Inspects extracted ingredient evidence (and optional persisted additive tags)
 * using the canonical shared catalog and explicit E/INS code rules (R3-004, R3-012, R3-015, R3-020).
 */
export function inspectAdditives(
  ingredients: readonly string[],
  persistedAdditives: readonly string[] = [],
): AdditiveInspection {
  const matchedEntries: DetectedAdditiveEntry[] = [];
  const seenNames = new Set<string>();
  const matchedCores = new Set<string>();
  const explicitTokens: Array<{ display: string; core: string }> = [];
  const seenExplicit = new Set<string>();

  for (const raw of [...ingredients, ...persistedAdditives]) {
    if (typeof raw !== 'string' || !raw.trim()) continue;
    const folded = foldAdditiveText(raw);
    for (const token of extractExplicitDisplayCodes(raw)) {
      if (!seenExplicit.has(token.core)) {
        seenExplicit.add(token.core);
        explicitTokens.push(token);
      }
    }
    const foundCodes = extractNormalizedAdditiveCodes(raw);
    for (const entry of CATALOG) {
      const nameMatch = entry.nameAliases.some(alias => containsWholePhrase(folded, alias));
      const codeMatch = entry.normalizedCodes.some(code => foundCodes.has(code));
      if (nameMatch || codeMatch) {
        if (!seenNames.has(entry.name)) {
          seenNames.add(entry.name);
          matchedEntries.push({ name: entry.name, code: entry.code, category: entry.category });
        }
        for (const c of entry.normalizedCodes) matchedCores.add(c);
      }
    }
  }

  const unrecognizedCodes = explicitTokens
    .filter(token => !matchedCores.has(token.core))
    .map(token => token.display);

  return {
    matchedEntries,
    unrecognizedCodes,
    additives: [...matchedEntries.map(e => e.name), ...unrecognizedCodes],
    hasAdditives: matchedEntries.length > 0 || unrecognizedCodes.length > 0,
    catalogVersion: ADDITIVE_CATALOG_VERSION,
  };
}
