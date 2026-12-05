// Whole-word label matching only. No match is not evidence of allergy safety.
const aliases: Record<string, string[]> = {
  milk: ['milk', 'whey', 'casein', 'caseinate', 'butter', 'cream'],
  egg: ['egg', 'eggs', 'albumen'],
  peanut: ['peanut', 'peanuts', 'groundnut', 'groundnuts'],
  'tree nut': ['almond', 'almonds', 'cashew', 'cashews', 'walnut', 'walnuts', 'hazelnut', 'hazelnuts', 'pistachio', 'pistachios'],
  soy: ['soy', 'soya', 'soybean', 'soybeans'],
  wheat: ['wheat', 'semolina', 'durum', 'spelt'],
  fish: ['fish', 'anchovy', 'anchovies', 'salmon', 'tuna'],
  shellfish: ['shrimp', 'prawn', 'prawns', 'crab', 'lobster'],
  sesame: ['sesame', 'tahini'],
};

export type AllergenEvidenceCategory = 'ingredient' | 'contains' | 'may_contain';

export interface StructuredPreferenceMatch {
  preference: string;
  key: string;
  category: AllergenEvidenceCategory;
  matchedTerms: string[];
  message: string;
}

// Multi-word phrase matcher for custom allergens (EI-127).
function matchPhrase(tokens: string[], phrase: string): boolean {
  const phraseTokens = phrase.normalize('NFKC').toLowerCase().split(/[^\p{L}\p{N}]+/u).filter(t => t.length > 0);
  if (phraseTokens.length === 0) return false;
  for (let i = 0; i <= tokens.length - phraseTokens.length; i++) {
    let match = true;
    for (let j = 0; j < phraseTokens.length; j++) {
      if (tokens[i + j] !== phraseTokens[j]) { match = false; break; }
    }
    if (match) return true;
  }
  return false;
}

function matchedTerms(text: string[], aliasesToMatch: string[]): string[] {
  const tokens = text.join(' ').normalize('NFKC').toLowerCase().split(/[^\p{L}\p{N}]+/u).filter(t => t.length > 0);
  const tokenSet = new Set(tokens);
  return [...new Set(aliasesToMatch.filter(alias =>
    alias.includes(' ') ? matchPhrase(tokens, alias) : tokenSet.has(alias),
  ))];
}

function normalizePreferenceKey(preference: string): { raw: string; canonical: string; aliasList: string[] } {
  const raw = preference.trim().toLowerCase();
  const singular = raw.endsWith('s') && !raw.endsWith('ss') ? raw.slice(0, -1) : raw;
  const canonical = aliases[raw] ? raw : aliases[singular] ? singular : raw;
  const aliasList = aliases[raw] ?? aliases[singular] ?? [raw];
  return { raw, canonical, aliasList };
}

/**
 * Produces structured, deduplicated preference matches keyed by allergen and evidence
 * category (ingredient, contains, may_contain) without collapsing distinct declaration tiers (R3-014).
 */
export function structuredPreferenceMatches(
  ingredients: string[],
  preferences: string[],
  containsStatements: string[] = [],
  mayContainStatements: string[] = [],
): StructuredPreferenceMatch[] {
  const deduped = new Map<string, { preference: string; key: string; category: AllergenEvidenceCategory; terms: Set<string> }>();

  for (const preference of preferences) {
    const { raw, canonical, aliasList } = normalizePreferenceKey(preference);
    if (!raw) continue;
    const checks: Array<{ category: AllergenEvidenceCategory; source: string[] }> = [
      { category: 'ingredient', source: ingredients },
      { category: 'contains', source: containsStatements },
      { category: 'may_contain', source: mayContainStatements },
    ];
    for (const { category, source } of checks) {
      const terms = matchedTerms(source, aliasList);
      if (!terms.length) continue;
      const mapKey = `${canonical}:${category}`;
      let entry = deduped.get(mapKey);
      if (!entry) {
        entry = { preference: preference.trim(), key: canonical, category, terms: new Set() };
        deduped.set(mapKey, entry);
      }
      for (const term of terms) entry.terms.add(term);
    }
  }

  return Array.from(deduped.values()).map(entry => {
    const terms = Array.from(entry.terms);
    const joined = terms.join(', ');
    const message =
      entry.category === 'ingredient'
        ? `Your ${entry.preference} preference: possible ingredient match (${joined}). Check the label and manufacturer; this is not an allergy-safety assessment.`
        : entry.category === 'contains'
        ? `A contains statement mentions your ${entry.preference} preference (${joined}). Check the package.`
        : `A may-contain or cross-contact statement mentions your ${entry.preference} preference (${joined}). Check the package.`;
    return {
      preference: entry.preference,
      key: entry.key,
      category: entry.category,
      matchedTerms: terms,
      message,
    };
  });
}

export function preferenceWarnings(
  ingredients: string[],
  preferences: string[],
  containsStatements: string[] = [],
  mayContainStatements: string[] = [],
): string[] {
  return structuredPreferenceMatches(ingredients, preferences, containsStatements, mayContainStatements).map(
    match => match.message,
  );
}
