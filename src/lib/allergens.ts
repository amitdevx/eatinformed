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

export function preferenceWarnings(
  ingredients: string[],
  preferences: string[],
  containsStatements: string[] = [],
  mayContainStatements: string[] = [],
): string[] {
  return preferences.flatMap(preference => {
    const raw = preference.trim().toLowerCase();
    const singular = raw.endsWith('s') && !raw.endsWith('ss') ? raw.slice(0, -1) : raw;
    const aliasList = aliases[raw] ?? aliases[singular] ?? [raw];
    const warnings: string[] = [];
    const ingredientMatches = matchedTerms(ingredients, aliasList);
    const containsMatches = matchedTerms(containsStatements, aliasList);
    const mayContainMatches = matchedTerms(mayContainStatements, aliasList);
    if (ingredientMatches.length) warnings.push(`Your ${preference} preference: possible ingredient match (${ingredientMatches.join(', ')}). Check the label and manufacturer; this is not an allergy-safety assessment.`);
    if (containsMatches.length) warnings.push(`A contains statement mentions your ${preference} preference (${containsMatches.join(', ')}). Check the package.`);
    if (mayContainMatches.length) warnings.push(`A may-contain or cross-contact statement mentions your ${preference} preference (${mayContainMatches.join(', ')}). Check the package.`);
    return warnings;
  });
}
