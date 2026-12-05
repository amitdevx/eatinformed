import { z } from 'zod';

// ponytail: safely coerce nulls from LLM outputs to empty string or undefined
const nullToUndefinedString = z.string().max(300).nullable().optional().transform((v) => v ?? undefined);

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
    suitability: z.array(z.string().max(100)).max(50).nullable().optional().transform((v) => v ?? []),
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
    status: z.enum(['readable', 'partial', 'unreadable', 'not_seen', 'not_assessed']).nullable().optional().transform(v => v ?? 'not_assessed'),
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
  status: z.enum(['success', 'no_data', 'unreadable']),
});

export type ProductAnalysisOutput = z.infer<typeof ProductAnalysisOutputSchema>;
