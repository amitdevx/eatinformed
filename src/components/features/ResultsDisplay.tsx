'use client';

import { useRef, useCallback, useMemo, useState } from 'react';
import html2canvas from 'html2canvas';
import { useToast } from '@/hooks/use-toast';
import { type ProductAnalysisOutput } from '@/ai/flows/product-analysis-types';
import { Card, CardContent, CardFooter, CardHeader, CardTitle } from '@/components/ui/card';
import { Star, AlertTriangle, ListChecks, FileText, CheckCircle, XCircle, Share2, Download, Copy, Twitter, FlaskConical } from 'lucide-react';
import { Button } from '../ui/button';
import NutritionChart from './NutritionChart';
import LabelCompositionChart from './LabelCompositionChart';
import { DropdownMenu, DropdownMenuContent, DropdownMenuItem, DropdownMenuSeparator, DropdownMenuTrigger } from '../ui/dropdown-menu';
import { Accordion, AccordionContent, AccordionItem, AccordionTrigger } from '@/components/ui/accordion';
import { Badge } from '@/components/ui/badge';
import Image from 'next/image';
import { SITE_URL } from '@/lib/constants';
import { inspectAdditives } from '@/lib/additives';
import { enrichAnalysisWithLabelDetails } from '@/lib/label/build-label-details';
import { cn } from '@/lib/utils';
import { motion, useReducedMotion } from 'framer-motion';

interface ResultsDisplayProps {
  data?: ProductAnalysisOutput | null;
  ingredientsData?: ProductAnalysisOutput | null;
  assessmentData?: ProductAnalysisOutput | null;
  imagePreviewUrl?: string | null;
  comparableScans?: Array<{ id: string; productName: string; data: ProductAnalysisOutput }>;
  onEnrichPanel?: (panelType: 'nutrition' | 'ingredients') => void;
}

const containerVariants = {
  hidden: { opacity: 0 },
  show: {
    opacity: 1,
    transition: {
      staggerChildren: 0.08,
    },
  },
};

const itemVariants = {
  hidden: { opacity: 0, y: 12 },
  show: { opacity: 1, y: 0, transition: { type: 'spring' as const, stiffness: 280, damping: 28 } },
};

const ResultSection = ({
  title,
  icon,
  children,
  hidden = false,
}: {
  title: string;
  icon: React.ReactNode;
  children: React.ReactNode;
  hidden?: boolean;
}) => {
  if (hidden) return null;
  return (
    <motion.div variants={itemVariants} className="py-5 bg-card p-6 rounded-2xl border border-border shadow-sm">
      <h3 className="text-base font-semibold flex items-center mb-3 text-foreground">
        <div className="p-2 bg-primary/10 rounded-xl mr-3 text-primary shrink-0">
          {icon}
        </div>
        <span>{title}</span>
      </h3>
      <div className="text-xs sm:text-sm text-foreground/90">{children}</div>
    </motion.div>
  );
};

const BulletList = ({
  items,
  variant,
}: {
  items: string[];
  variant: 'pros' | 'cons' | 'warnings' | 'suitability';
}) => {
  const iconMap = {
    pros: <CheckCircle className="h-4 w-4 text-emerald-600 dark:text-emerald-400 shrink-0" />,
    cons: <XCircle className="h-4 w-4 text-rose-600 dark:text-rose-400 shrink-0" />,
    warnings: <AlertTriangle className="h-4 w-4 text-amber-600 dark:text-amber-400 shrink-0" />,
    suitability: <CheckCircle className="h-4 w-4 text-emerald-600 dark:text-emerald-400 shrink-0" />,
  };

  return (
    <ul className="space-y-2.5">
      {items.map((item, index) => (
        <li key={index} className="flex items-start gap-2.5 text-xs sm:text-sm text-foreground">
          <div className="mt-0.5 shrink-0">{iconMap[variant]}</div>
          <span className="leading-relaxed">{item}</span>
        </li>
      ))}
    </ul>
  );
};

const WhatsAppIcon = (props: React.SVGProps<SVGSVGElement>) => (
  <svg
    aria-hidden="true"
    focusable="false"
    role="img"
    xmlns="http://www.w3.org/2000/svg"
    viewBox="0 0 448 512"
    {...props}
  >
    <path
      fill="currentColor"
      d="M380.9 97.1C346.6 62.8 298.7 44 249.9 44c-104.7 0-190 85.3-190 190 0 33.6 8.7 65.4 24.8 93.6L44.8 464.1l102.7-27.1c27.1 15.3 57.9 24.2 89.8 24.2 104.7 0 190-85.3 190-190 0-48.8-18.8-96.7-52.8-131zM249.9 414c-28.7 0-56.3-9.7-80.3-26.8l-5.7-3.4-59.9 15.8 16.1-58.6-3.8-6c-18.2-28.7-29.1-62.5-29.1-98.4 0-82.8 67.2-150 150-150 40.8 0 79.2 16.1 108.3 45.2 29.1 29.1 45.2 67.5 45.2 108.3.1 82.8-67.1 150-149.9 150zm74.6-96.6c-3.9-2-22.9-11.3-26.5-12.6-3.6-1.3-6.2-2-8.8 2-2.6 4-10 12.6-12.3 15.2-2.3 2.6-4.5 2.9-8.4 1-3.9-1.9-16.4-6.1-31.2-19.2-11.5-10.1-19.5-22.6-21.8-26.5-2.3-4-0.2-6.1 1.8-8.1 1.8-1.8 3.9-4.5 5.9-6.8 2-2.3 2.6-3.9 3.9-6.5 1.3-2.6 0.7-4.9-0.3-6.8-1-1.9-8.8-21.1-12-28.9-3.1-7.8-6.3-6.7-8.8-6.8-2.3-0.1-4.9-0.1-7.5-0.1-2.6 0-6.8 1-10.5 4.9-3.7 3.9-14.2 13.9-14.2 33.9 0 20 14.5 39.3 16.5 41.8 2 2.6 28.7 46.2 69.8 61.1 9.8 3.6 18.6 5.8 25.1 7.5 9.7 2.5 18.6 2.2 25.6 1.3 7.8-0.9 22.9-9.4 26.2-18.5 3.3-9.1 3.3-17.1 2.3-18.5-1-1.4-3.6-2.3-7.5-4.3z"
    />
  </svg>
);

const novaColors: Record<number, string> = {
  1: 'bg-emerald-500/10 text-emerald-700 dark:text-emerald-400 border-emerald-500/25',
  2: 'bg-sky-500/10 text-sky-700 dark:text-sky-400 border-sky-500/25',
  3: 'bg-amber-500/10 text-amber-700 dark:text-amber-400 border-amber-500/25',
  4: 'bg-rose-500/10 text-rose-700 dark:text-rose-400 border-rose-500/25',
};

const novaLabels: Record<number, string> = {
  1: 'NOVA 1: Whole Food',
  2: 'NOVA 2: Culinary Base',
  3: 'NOVA 3: Processed Food',
  4: 'NOVA 4: Ultra-Processed',
};

export default function ResultsDisplay(props: ResultsDisplayProps) {
  const rawAnalysis = props.data || props.assessmentData || props.ingredientsData;
  const analysisData = useMemo(() => {
    if (!rawAnalysis) return null;
    if (rawAnalysis.labelDetails?.version === 2) return rawAnalysis;
    return enrichAnalysisWithLabelDetails(rawAnalysis);
  }, [rawAnalysis]);
  const { imagePreviewUrl } = props;
  const resultsCardRef = useRef<HTMLDivElement>(null);
  const { toast } = useToast();
  const prefersReducedMotion = useReducedMotion();
  const [compareId, setCompareId] = useState<string>('');

  const additiveInspection = useMemo(() => {
    if (!analysisData) return { matchedEntries: [], unrecognizedCodes: [], additives: [], hasAdditives: false, catalogVersion: 1 };
    const serverDetails = analysisData.additiveDetails;
    if (serverDetails && Array.isArray(serverDetails.matchedEntries) && Array.isArray(serverDetails.unrecognizedCodes)) {
      return {
        matchedEntries: serverDetails.matchedEntries,
        unrecognizedCodes: serverDetails.unrecognizedCodes,
        additives: [...serverDetails.matchedEntries.map(e => e.name), ...serverDetails.unrecognizedCodes],
        hasAdditives: serverDetails.matchedEntries.length > 0 || serverDetails.unrecognizedCodes.length > 0,
        catalogVersion: serverDetails.catalogVersion ?? 1,
      };
    }
    return inspectAdditives(analysisData.ingredients || [], analysisData.additives || []);
  }, [analysisData]);

  const totalDetectedAdditives =
    additiveInspection.matchedEntries.length + additiveInspection.unrecognizedCodes.length;

  const generateSummaryText = useCallback(() => {
    if (!analysisData) return '';
    const { rating, pros, cons } = analysisData;
    const url = typeof window !== 'undefined' ? window.location.origin : SITE_URL;
    const scoreStr = typeof rating === 'number' && !isNaN(rating) ? `${rating.toFixed(1)}/5` : 'N/A';
    const truncate = (s: string, len: number) => (s.length > len ? s.slice(0, len - 1) + '...' : s);
    const pro = pros && pros.length > 0 ? `Pro: ${truncate(pros[0], 60)}` : '';
    const con = cons && cons.length > 0 ? `Con: ${truncate(cons[0], 60)}` : '';

    return `Food Analysis: ${analysisData.productName || 'Scanned Product'} - Health Score: ${scoreStr}. ${pro} ${con} Analyzed with EatInformed: ${url}`;
  }, [analysisData]);

  const mergedIngredientAnalysis = useMemo(() => {
    const rawList = analysisData?.ingredientAnalysis || [];
    const ingStrings = analysisData?.ingredients || [];
    if (!ingStrings.length) return rawList;

    const matched = new Set<number>();
    return ingStrings.map((ing) => {
      const norm = ing.toLowerCase().trim();
      const existingIdx = rawList.findIndex(
        (item, idx) =>
          !matched.has(idx) &&
          item?.ingredient &&
          (item.ingredient.toLowerCase().trim() === norm ||
            norm.includes(item.ingredient.toLowerCase().trim()) ||
            item.ingredient.toLowerCase().trim().includes(norm))
      );
      if (existingIdx !== -1) {
        matched.add(existingIdx);
        return rawList[existingIdx];
      }
      const isSweetener = /sugar|syrup|honey|dextrose|fructose|maltose|sucrose/i.test(ing);
      const isOil = /\boil\b|fat|butter|shortening|palm/i.test(ing);
      const isSalt = /\bsalt\b|sodium/i.test(ing);
      return {
        ingredient: ing,
        description: isSweetener
          ? 'Caloric sweetener contributing to product sweetness and texture.'
          : isOil
          ? 'Dietary lipid used for moisture, cooking, or mouthfeel.'
          : isSalt
          ? 'Sodium mineral seasoning used for flavor and preservation.'
          : 'Declared food ingredient extracted from packaging label.',
        purpose: isSweetener
          ? 'Sweetener'
          : isOil
          ? 'Lipid / Texture Base'
          : isSalt
          ? 'Seasoning & Preservative'
          : 'Formulation Ingredient',
        isAllergen: /milk|dairy|whey|casein|soy|wheat|gluten|peanut|nut|coconut|egg|fish|sesame/i.test(ing),
        isControversial: inspectAdditives([ing]).hasAdditives || /artificial|dye|high-fructose/i.test(ing),
      };
    });
  }, [analysisData?.ingredientAnalysis, analysisData?.ingredients]);

  const captureCardCanvas = async (): Promise<HTMLCanvasElement | null> => {
    if (!resultsCardRef.current) return null;
    const isDark = typeof document !== 'undefined' && document.documentElement.classList.contains('dark');
    return await html2canvas(resultsCardRef.current, {
      useCORS: true,
      scale: 2,
      logging: false,
      backgroundColor: isDark ? '#161618' : '#ffffff',
    });
  };

  const handleDownloadImage = useCallback(async () => {
    try {
      const canvas = await captureCardCanvas();
      if (!canvas) return;
      const imageUri = canvas.toDataURL('image/png');
      const link = document.createElement('a');
      link.download = `eatinformed-${(analysisData?.productName || 'result').toLowerCase().replace(/\s+/g, '-')}.png`;
      link.href = imageUri;
      link.click();
      toast({ title: 'Report Saved', description: 'Analysis card downloaded.' });
    } catch (e) {
      console.error(e);
      toast({ variant: 'destructive', title: 'Export Failed', description: 'Could not export image.' });
    }
  }, [analysisData, toast]);

  const handleCopySummary = useCallback(() => {
    const summaryText = generateSummaryText();
    navigator.clipboard.writeText(summaryText).then(() => {
      toast({ title: 'Copied', description: 'Summary copied to clipboard.' });
    });
  }, [generateSummaryText, toast]);

  const handleCopyMarkdown = useCallback(() => {
    if (!analysisData) return;
    const ratingDisplay = typeof analysisData.rating === 'number' && Number.isFinite(analysisData.rating)
      ? `${analysisData.rating.toFixed(1)} / 5.0`
      : 'Rating unavailable';
    const novaDisplay = analysisData.novaGroup !== null ? `NOVA ${analysisData.novaGroup}` : 'Unknown';
    const contains = analysisData.allergenEvidence?.containsStatements || [];
    const mayContain = analysisData.allergenEvidence?.mayContainStatements || [];
    const evidenceStatus = analysisData.allergenEvidence?.status || 'not_assessed';
    const warnings = analysisData.warnings || [];
    const pros = analysisData.pros || [];
    const cons = analysisData.cons || [];
    const md = [
      `# EatInformed Food Analysis Report: ${analysisData.productName || 'Product'}`,
      '',
      `**Brand:** ${analysisData.brand || 'N/A'}`,
      `**Rating:** ${ratingDisplay}`,
      `**NOVA Group:** ${novaDisplay}`,
      '',
      '## Allergen Evidence',
      `- Statement assessment: ${evidenceStatus}`,
      ...(contains.length ? [`- Contains: ${contains.join('; ')}`] : []),
      ...(mayContain.length ? [`- May contain / shared equipment: ${mayContain.join('; ')}`] : []),
      ...(warnings.length ? ['', '## Warnings', ...warnings.map(w => `- ${w}`)] : []),
      ...(pros.length ? ['', '## Highlights', ...pros.map(p => `- ${p}`)] : []),
      ...(cons.length ? ['', '## Concerns', ...cons.map(c => `- ${c}`)] : []),
      '',
      '## Ingredients',
      ...(analysisData.ingredients.length ? analysisData.ingredients.map(ing => `- ${ing}`) : ['- None extracted']),
      '',
      '_Caution: Automated label analysis is informational only and not medical advice. Always read the physical package before consuming._',
    ].join('\n');
    navigator.clipboard.writeText(md).then(() => {
      toast({ title: 'Copied', description: 'Markdown report copied.' });
    });
  }, [analysisData, toast]);

  const handleCopyIngredients = useCallback(() => {
    if (!analysisData?.ingredients?.length) return;
    navigator.clipboard.writeText(analysisData.ingredients.join(', ')).then(() => {
      toast({ title: 'Copied', description: 'Ingredients list copied.' });
    });
  }, [analysisData, toast]);

  const handleCopyRedactedJson = useCallback(() => {
    if (!analysisData) return;
    const redacted = {
      productName: analysisData.productName,
      brand: analysisData.brand,
      novaGroup: analysisData.novaGroup,
      ingredients: analysisData.ingredients,
      nutrition: analysisData.nutrition,
      allergenEvidence: analysisData.allergenEvidence,
      additives: analysisData.additives,
      labelDetails: analysisData.labelDetails
        ? {
            version: analysisData.labelDetails.version,
            revision: analysisData.labelDetails.revision,
            coverage: analysisData.labelDetails.coverage,
            pack: analysisData.labelDetails.pack,
            nutritionTables: analysisData.labelDetails.nutritionTables,
            metadataNormalized: analysisData.labelDetails.metadataNormalized,
          }
        : undefined,
    };
    navigator.clipboard.writeText(JSON.stringify(redacted, null, 2)).then(() => {
      toast({ title: 'Copied', description: 'Redacted JSON report copied (no photo/account data).' });
    });
  }, [analysisData, toast]);

  const handleShare = useCallback(
    async (platform: 'twitter' | 'whatsapp') => {
      const summaryText = generateSummaryText();
      const text = encodeURIComponent(summaryText);
      let shareUrl = '';

      if (platform === 'twitter') {
        shareUrl = `https://twitter.com/intent/tweet?text=${text}`;
      } else if (platform === 'whatsapp') {
        shareUrl = `https://api.whatsapp.com/send?text=${text}`;
      }

      if (shareUrl) {
        window.open(shareUrl, '_blank', 'noopener,noreferrer');
      }
    },
    [generateSummaryText]
  );

  if (!analysisData) {
    return null;
  }

  const isZeroRatingScenario = analysisData.rating == null;
  const dietInfo = analysisData.dietaryInfo;
  const allergenEvidence = analysisData.allergenEvidence ?? {
    containsStatements: [], mayContainStatements: [], status: 'not_assessed' as const,
  };
  const nutrition = analysisData.nutrition;
  const hasStructuredNutrition = nutrition?.nutrients && nutrition.nutrients.length > 0;

  const renderStars = (rating: number | null | undefined) => {
    if (rating == null) return <span className="text-muted-foreground">Rating unavailable</span>;
    const validRating = typeof rating === 'number' && !isNaN(rating) ? rating : 0;
    return (
      <div className="flex items-center gap-1.5">
        {[1, 2, 3, 4, 5].map((index) => {
          const isFilled = validRating >= index;
          return (
            <Star
              key={index}
              className={cn(
                'h-5 w-5',
                isFilled ? 'text-amber-400 fill-amber-400' : 'text-muted-foreground/30'
              )}
            />
          );
        })}
        <span className="ml-2 text-2xl font-bold text-foreground">
          {validRating.toFixed(1)} / 5.0
        </span>
      </div>
    );
  };

  return (
    <motion.div
      variants={prefersReducedMotion ? undefined : containerVariants}
      initial={prefersReducedMotion ? false : 'hidden'}
      animate="show"
    >
      <Card ref={resultsCardRef} className="w-full max-w-3xl mx-auto bg-card border-border shadow-sm rounded-3xl mt-6">
        <CardHeader className="text-center p-6 sm:p-8 border-b border-border">
          {imagePreviewUrl && (
            <motion.div variants={itemVariants} className="mb-5 flex justify-center">
              <Image
                src={imagePreviewUrl}
                alt="Scanned product label"
                width={200}
                height={200}
                className="max-h-52 w-auto rounded-2xl border border-border shadow-sm object-contain bg-muted"
              />
            </motion.div>
          )}
          <motion.div variants={itemVariants}>
            {analysisData.brand && (
              <span className="text-xs font-semibold tracking-wider uppercase text-primary mb-1 block">
                {analysisData.brand}
              </span>
            )}
            <CardTitle className="text-2xl sm:text-3xl font-semibold text-foreground tracking-tight">
              {analysisData.productName || (isZeroRatingScenario ? 'Analysis Incomplete' : 'Product Analysis')}
            </CardTitle>
            <div className="mt-4 flex flex-col items-center gap-2 bg-muted/40 p-4 rounded-2xl border border-border w-fit mx-auto">
              {renderStars(analysisData.rating)}
              {analysisData.novaGroup && (
                <Badge
                  variant="outline"
                  className={cn(
                    'px-3 py-0.5 font-semibold text-xs border rounded-full mt-0.5',
                    novaColors[analysisData.novaGroup] || 'text-muted-foreground'
                  )}
                >
                  {novaLabels[analysisData.novaGroup] || `NOVA ${analysisData.novaGroup}`}
                </Badge>
              )}
            </div>
          </motion.div>
        </CardHeader>
        <CardContent className="space-y-5 p-6 sm:p-8">
          <motion.div variants={containerVariants} className="grid grid-cols-1 md:grid-cols-2 gap-5">
            <ResultSection
              title="Dietary Compatibility"
              icon={<ListChecks className="h-4 w-4" />}
              hidden={!dietInfo || (!dietInfo.suitability?.length && !dietInfo.isVegetarian && !dietInfo.isVegan && !dietInfo.isGlutenFree && !dietInfo.summary)}
            >
              <div className="space-y-3">
                {(dietInfo?.isVegetarian || dietInfo?.isVegan || dietInfo?.isGlutenFree) && (
                  <div className="flex flex-wrap gap-1.5">
                    {dietInfo?.isVegetarian && (
                      <Badge variant="outline" className="text-[11px] border-emerald-500/30 bg-emerald-500/10 text-emerald-700 dark:text-emerald-400">
                        Vegetarian
                      </Badge>
                    )}
                    {dietInfo?.isVegan && (
                      <Badge variant="outline" className="text-[11px] border-emerald-500/30 bg-emerald-500/10 text-emerald-700 dark:text-emerald-400">
                        Vegan
                      </Badge>
                    )}
                    {dietInfo?.isGlutenFree && (
                      <Badge variant="outline" className="text-[11px] border-emerald-500/30 bg-emerald-500/10 text-emerald-700 dark:text-emerald-400">
                        Gluten-Free
                      </Badge>
                    )}
                  </div>
                )}
                {dietInfo?.summary && (
                  <p className="text-xs text-muted-foreground leading-relaxed">
                    {dietInfo.summary}
                  </p>
                )}
                {dietInfo?.suitability && dietInfo.suitability.length > 0 && (
                  <BulletList items={dietInfo.suitability} variant="suitability" />
                )}
              </div>
            </ResultSection>

            <ResultSection
              title="Health Alerts"
              icon={<AlertTriangle className="h-4 w-4 text-amber-500" />}
              hidden={
                !analysisData.warnings ||
                analysisData.warnings.length === 0 ||
                (isZeroRatingScenario && analysisData.warnings[0]?.includes('Unable to evaluate'))
              }
            >
              <BulletList items={analysisData.warnings} variant="warnings" />
            </ResultSection>

            <ResultSection
              title="Key Benefits"
              icon={<CheckCircle className="h-4 w-4 text-emerald-500" />}
              hidden={!analysisData.pros || analysisData.pros.length === 0 || isZeroRatingScenario}
            >
              <BulletList items={analysisData.pros} variant="pros" />
            </ResultSection>

            <ResultSection
              title="Things to Note"
              icon={<XCircle className="h-4 w-4 text-rose-500" />}
              hidden={!analysisData.cons || analysisData.cons.length === 0 || isZeroRatingScenario}
            >
              <BulletList items={analysisData.cons} variant="cons" />
            </ResultSection>
          </motion.div>

          <ResultSection title="Label allergen statements" icon={<AlertTriangle className="h-4 w-4 text-amber-500" />}>
            {allergenEvidence.containsStatements.length === 0 && allergenEvidence.mayContainStatements.length === 0 ? (
              <p className="text-xs sm:text-sm text-muted-foreground">
                {allergenEvidence.status === 'not_seen'
                  ? 'No contains or may-contain statement was visible in the label area assessed. Check the full package.'
                  : 'The allergen-statement area was not assessed or could not be read. This does not mean the label has none.'}
              </p>
            ) : (
              <div className="space-y-2">
                {allergenEvidence.containsStatements.map((statement, index) => (
                  <p key={`contains-${index}`} className="font-medium text-xs sm:text-sm text-foreground bg-amber-500/10 p-3.5 rounded-xl border border-amber-500/20">
                    Contains: <span className="font-semibold">{statement}</span>
                  </p>
                ))}
                {allergenEvidence.mayContainStatements.map((statement, index) => (
                  <p key={`may-contain-${index}`} className="font-medium text-xs sm:text-sm text-foreground bg-amber-500/10 p-3.5 rounded-xl border border-amber-500/20">
                    May contain / shared equipment: <span className="font-semibold">{statement}</span>
                  </p>
                ))}
              </div>
            )}
            {(allergenEvidence.status === 'partial' || allergenEvidence.status === 'unreadable') && (
              <p className="mt-2 text-xs text-amber-700 dark:text-amber-300">The statement area was not fully readable. Check the package.</p>
            )}
            <p className="mt-2 text-xs text-muted-foreground">Extracted statements are not a complete allergen or cross-contact assessment.</p>
          </ResultSection>

          <ResultSection
            title="Additives & INS / E-Numbers"
            icon={<FlaskConical className="h-4 w-4" />}
          >
            <div className="flex items-center justify-between gap-2 mb-3">
              <p className="text-xs text-muted-foreground">
                Matched against canonical INS / E-number and additive reference rules.
              </p>
              <Badge variant="outline" className="text-[11px] shrink-0">
                {totalDetectedAdditives === 1 ? '1 detected' : `${totalDetectedAdditives} detected`}
              </Badge>
            </div>
            {totalDetectedAdditives === 0 ? (
              <p className="text-xs sm:text-sm text-muted-foreground">
                {!analysisData.ingredients?.length
                  ? 'Additive data is not available because no ingredients were extracted.'
                  : 'No recognized additive names or INS/E codes were found in the extracted ingredients. Automated extraction may be incomplete.'}
              </p>
            ) : (
              <div className="flex flex-wrap gap-2">
                {additiveInspection.matchedEntries.map((entry, idx) => (
                  <div
                    key={`additive-entry-${idx}`}
                    className="rounded-xl border border-border bg-muted/40 px-3 py-2 text-xs"
                  >
                    <div className="font-semibold text-foreground">{entry.name}</div>
                    <div className="text-[11px] text-muted-foreground mt-0.5">
                      {[entry.code, entry.category].filter(Boolean).join(' · ')}
                    </div>
                  </div>
                ))}
                {additiveInspection.unrecognizedCodes.map((code, idx) => (
                  <div
                    key={`additive-unknown-${idx}`}
                    className="rounded-xl border border-amber-500/40 bg-amber-500/10 px-3 py-2 text-xs"
                  >
                    <div className="font-semibold text-foreground">{code}</div>
                    <div className="text-[11px] text-muted-foreground mt-0.5">
                      Code visible on label · Not in catalog
                    </div>
                  </div>
                ))}
              </div>
            )}
          </ResultSection>

          <ResultSection
            title="Ingredient Deconstruction"
            icon={<ListChecks className="h-4 w-4" />}
            hidden={!mergedIngredientAnalysis || mergedIngredientAnalysis.length === 0}
          >
            <p className="mb-3 text-xs text-muted-foreground">Ingredient notes and term labels are automated interpretations of readable text, not a safety or medical assessment.</p>
            <Accordion type="single" collapsible className="w-full bg-muted/30 rounded-2xl border border-border p-2">
              {mergedIngredientAnalysis.map((item, index) => (
                <AccordionItem value={`item-${index}`} key={index} className="border-b-border last:border-0">
                  <AccordionTrigger className="text-xs sm:text-sm font-medium hover:no-underline px-3 py-2.5 rounded-xl hover:bg-muted/60 text-foreground">
                    <div className="flex items-center justify-between w-full pr-3 gap-2">
                      <span className="text-left font-medium">{item.ingredient}</span>
                      <div className="flex items-center gap-1.5 shrink-0">
                        {item.isAllergen && (
                          <Badge variant="outline" className="text-[10px] border-rose-500/30 bg-rose-500/10 text-rose-600 dark:text-rose-400">
                            Possible allergen term
                          </Badge>
                        )}
                        {item.isControversial && (
                          <Badge variant="outline" className="text-[10px] border-amber-500/30 bg-amber-500/10 text-amber-600 dark:text-amber-400">
                            Possible additive term
                          </Badge>
                        )}
                      </div>
                    </div>
                  </AccordionTrigger>
                  <AccordionContent className="text-muted-foreground text-xs space-y-2 p-3 bg-card rounded-xl mt-1 border border-border">
                    <p>
                      <span className="font-semibold text-foreground">What it is:</span> {item.description}
                    </p>
                    <p>
                      <span className="font-semibold text-foreground">Purpose:</span> {item.purpose}
                    </p>
                  </AccordionContent>
                </AccordionItem>
              ))}
            </Accordion>
          </ResultSection>

          <ResultSection
            title="Nutritional Panel & Serving Calculator"
            icon={<FileText className="h-4 w-4" />}
            hidden={!nutrition || (!hasStructuredNutrition && !nutrition.rawText && !(analysisData.labelDetails?.nutritionTables?.length))}
          >
            {hasStructuredNutrition || (analysisData.labelDetails?.nutritionTables?.length ?? 0) > 0 ? (
              <NutritionChart
                data={nutrition?.nutrients ?? []}
                servingSizeLabel={nutrition?.servingSizeLabel}
                analysis={analysisData}
              />
            ) : (
              <div className="bg-muted/30 p-4 rounded-2xl border border-border">
                <p className="text-xs text-muted-foreground whitespace-pre-wrap leading-relaxed">{nutrition?.rawText}</p>
              </div>
            )}
          </ResultSection>

          {(analysisData.ingredients?.length > 0 || Boolean(analysisData.labelDetails?.ingredientsRaw)) && (
            <ResultSection title="Composition & Ingredient Mix" icon={<ListChecks className="h-4 w-4" />}>
              <LabelCompositionChart
                ingredients={analysisData.ingredients ?? []}
                ingredientsRaw={analysisData.labelDetails?.ingredientsRaw}
                precomputedTree={analysisData.labelDetails?.ingredientTree}
              />
            </ResultSection>
          )}

          {analysisData.labelDetails && (
            <ResultSection title="Label Evidence, Pack & Coverage" icon={<FileText className="h-4 w-4" />}>
              <div className="space-y-3 text-xs">
                <div className="flex flex-wrap gap-1.5">
                  {Object.entries(analysisData.labelDetails.coverage).map(([section, status]) => (
                    <Badge key={section} variant="outline" className="text-[11px] capitalize">
                      {section}: {String(status).replace(/_/g, ' ')}
                    </Badge>
                  ))}
                  <Badge variant="outline" className="text-[11px]">
                    Rev {analysisData.labelDetails.revision ?? 1} · {analysisData.labelDetails.sourcePanels?.length ?? 1} panel(s)
                  </Badge>
                </div>
                {analysisData.labelDetails.ingredientsRaw && (
                  <div className="rounded-xl border border-border bg-muted/30 p-3">
                    <div className="font-semibold text-foreground mb-1">Exact Extracted Ingredient Text</div>
                    <p className="text-muted-foreground leading-relaxed">{analysisData.labelDetails.ingredientsRaw}</p>
                  </div>
                )}
                <div className="grid grid-cols-1 sm:grid-cols-2 gap-2 text-muted-foreground">
                  {analysisData.labelDetails.pack?.netQuantityRaw && (
                    <div><strong className="text-foreground">Net quantity:</strong> {analysisData.labelDetails.pack.netQuantityRaw}</div>
                  )}
                  {analysisData.labelDetails.pack?.servingsPerContainerRaw && (
                    <div><strong className="text-foreground">Servings/pack:</strong> {analysisData.labelDetails.pack.servingsPerContainerRaw}</div>
                  )}
                  {analysisData.labelDetails.metadataNormalized?.storage && (
                    <div><strong className="text-foreground">Storage:</strong> {analysisData.labelDetails.metadataNormalized.storage}</div>
                  )}
                  {analysisData.labelDetails.metadataNormalized?.dateRaw && (
                    <div>
                      <strong className="text-foreground">Date:</strong> {analysisData.labelDetails.metadataNormalized.dateRaw}
                      {analysisData.labelDetails.metadataNormalized.parsedIsoDate
                        ? ` (${analysisData.labelDetails.metadataNormalized.parsedIsoDate})`
                        : ''}
                    </div>
                  )}
                  {analysisData.labelDetails.metadataNormalized?.batch && (
                    <div><strong className="text-foreground">Batch:</strong> {analysisData.labelDetails.metadataNormalized.batch}</div>
                  )}
                  {analysisData.labelDetails.metadataNormalized?.manufacturer && (
                    <div><strong className="text-foreground">Manufacturer:</strong> {analysisData.labelDetails.metadataNormalized.manufacturer}</div>
                  )}
                </div>
                {!imagePreviewUrl && (
                  <p className="text-[11px] text-muted-foreground">
                    Source photo is stored only on the device session that captured it; history records retain extracted label text for privacy.
                  </p>
                )}
                {Array.isArray(analysisData.labelDetails.multiPanelConflicts) && analysisData.labelDetails.multiPanelConflicts.length > 0 && (
                  <div className="rounded-xl border border-amber-500/30 bg-amber-500/10 p-3 space-y-1">
                    <div className="font-semibold text-amber-700 dark:text-amber-300">Multi-panel review notes</div>
                    {analysisData.labelDetails.multiPanelConflicts.map((c, idx) => (
                      <p key={`${c.panelId}-${c.field}-${idx}`} className="text-[11px] text-amber-800 dark:text-amber-200">
                        {c.quarantined ? 'Quarantined mismatch' : 'Conflict'} on {c.field}: kept &ldquo;{c.previousValue}&rdquo;, saw &ldquo;{c.incomingValue}&rdquo;.
                      </p>
                    ))}
                  </div>
                )}
                {props.onEnrichPanel && (analysisData.labelDetails.completeness?.missingNutritionPanel || analysisData.labelDetails.completeness?.missingIngredients) && (
                  <div className="pt-1 flex flex-wrap gap-2">
                    {analysisData.labelDetails.completeness?.missingNutritionPanel && (
                      <Button
                        type="button"
                        variant="outline"
                        size="sm"
                        className="rounded-xl text-xs"
                        onClick={() => props.onEnrichPanel?.('nutrition')}
                      >
                        Add nutrition panel photo (uses 1 scan credit)
                      </Button>
                    )}
                    {analysisData.labelDetails.completeness?.missingIngredients && (
                      <Button
                        type="button"
                        variant="outline"
                        size="sm"
                        className="rounded-xl text-xs"
                        onClick={() => props.onEnrichPanel?.('ingredients')}
                      >
                        Add ingredients panel photo (uses 1 scan credit)
                      </Button>
                    )}
                  </div>
                )}
              </div>
            </ResultSection>
          )}

          {props.comparableScans && props.comparableScans.length > 0 && (
            <ResultSection title="Compare With Saved Scan" icon={<ListChecks className="h-4 w-4" />}>
              <div className="space-y-3 text-xs">
                <div className="flex flex-wrap gap-1.5">
                  {props.comparableScans.slice(0, 6).map(item => (
                    <Button
                      key={item.id}
                      type="button"
                      size="sm"
                      variant={compareId === item.id ? 'default' : 'outline'}
                      className="rounded-xl text-xs h-7"
                      onClick={() => setCompareId(prev => (prev === item.id ? '' : item.id))}
                    >
                      {item.productName}
                    </Button>
                  ))}
                </div>
                {compareId && (() => {
                  const chosen = props.comparableScans?.find(c => c.id === compareId);
                  if (!chosen) return null;
                  const b = chosen.data.labelDetails?.version === 2 ? chosen.data : enrichAnalysisWithLabelDetails(chosen.data);
                  const tA = analysisData.labelDetails?.nutritionTables?.[0];
                  const tB = b.labelDetails?.nutritionTables?.[0];
                  if (!tA || !tB) {
                    return <p className="text-muted-foreground">Selected scan has no structured nutrition table.</p>;
                  }
                  if (tA.state !== 'unknown' && tB.state !== 'unknown' && tA.state !== tB.state) {
                    return <p className="text-amber-600 dark:text-amber-400">Cannot compare as-sold against as-prepared nutrition tables.</p>;
                  }
                  const cA = tA.columns.find(c => (c.basis === 'per100g' || c.basis === 'per100mL') && c.kind === 'amount');
                  const cB = tB.columns.find(c => c.basis === cA?.basis && c.kind === 'amount');
                  if (!cA || !cB) {
                    return <p className="text-muted-foreground">No shared per 100 g or per 100 mL basis between these two scans.</p>;
                  }
                  return (
                    <div className="rounded-xl border border-border overflow-hidden">
                      <table className="w-full text-xs">
                        <thead className="bg-muted/50 border-b border-border">
                          <tr>
                            <th className="p-2 text-left">Nutrient ({cA.rawHeader})</th>
                            <th className="p-2 text-right">{analysisData.productName || 'Current'}</th>
                            <th className="p-2 text-right">{chosen.productName}</th>
                          </tr>
                        </thead>
                        <tbody>
                          {tA.rows.map(rA => {
                            const rB = tB.rows.find(r => r.name.toLowerCase() === rA.name.toLowerCase());
                            return (
                              <tr key={rA.id} className="border-b border-border last:border-0">
                                <td className="p-2 font-medium">{rA.name}</td>
                                <td className="p-2 text-right">{rA.cells[cA.id] ?? '—'}</td>
                                <td className="p-2 text-right">{rB?.cells[cB.id] ?? '—'}</td>
                              </tr>
                            );
                          })}
                        </tbody>
                      </table>
                    </div>
                  );
                })()}
              </div>
            </ResultSection>
          )}
        </CardContent>
        <CardFooter className="flex flex-col items-center space-y-4 p-6 sm:p-8 bg-muted/20 rounded-b-3xl border-t border-border">
          <motion.div variants={itemVariants} className="flex flex-wrap gap-2.5 justify-center">
            <DropdownMenu>
              <DropdownMenuTrigger asChild>
                <Button variant="outline" className="rounded-full text-xs font-semibold border-border bg-card hover:bg-muted">
                  <Share2 className="mr-1.5 h-3.5 w-3.5" /> Share Report
                </Button>
              </DropdownMenuTrigger>
              <DropdownMenuContent align="end" className="w-52 bg-card border-border text-foreground rounded-2xl p-1.5">
                <DropdownMenuItem onClick={handleDownloadImage} className="cursor-pointer hover:bg-muted rounded-xl text-xs">
                  <Download className="mr-2 h-3.5 w-3.5 shrink-0" />
                  <span>Download Image</span>
                </DropdownMenuItem>
                <DropdownMenuItem onClick={handleCopySummary} className="cursor-pointer hover:bg-muted rounded-xl text-xs">
                  <Copy className="mr-2 h-3.5 w-3.5 shrink-0" />
                  <span>Copy Summary</span>
                </DropdownMenuItem>
                <DropdownMenuItem onClick={handleCopyMarkdown} className="cursor-pointer hover:bg-muted rounded-xl text-xs">
                  <FileText className="mr-2 h-3.5 w-3.5 shrink-0" />
                  <span>Copy Markdown</span>
                </DropdownMenuItem>
                <DropdownMenuItem onClick={handleCopyIngredients} className="cursor-pointer hover:bg-muted rounded-xl text-xs">
                  <ListChecks className="mr-2 h-3.5 w-3.5 shrink-0" />
                  <span>Copy Ingredients</span>
                </DropdownMenuItem>
                <DropdownMenuItem onClick={handleCopyRedactedJson} className="cursor-pointer hover:bg-muted rounded-xl text-xs">
                  <Copy className="mr-2 h-3.5 w-3.5 shrink-0" />
                  <span>Copy JSON (Redacted)</span>
                </DropdownMenuItem>
                <DropdownMenuSeparator className="bg-border" />
                <DropdownMenuItem onClick={() => handleShare('twitter')} className="cursor-pointer hover:bg-muted rounded-xl text-xs">
                  <Twitter className="mr-2 h-3.5 w-3.5 shrink-0" />
                  <span>Share on X</span>
                </DropdownMenuItem>
                <DropdownMenuItem onClick={() => handleShare('whatsapp')} className="cursor-pointer hover:bg-muted rounded-xl text-xs">
                  <WhatsAppIcon className="mr-2 h-3.5 w-3.5 shrink-0 align-middle inline-block" />
                  <span>Share on WhatsApp</span>
                </DropdownMenuItem>
              </DropdownMenuContent>
            </DropdownMenu>
          </motion.div>
          <motion.p variants={itemVariants} className="text-[11px] text-muted-foreground/70 px-4 text-center max-w-lg leading-relaxed">
            Information provided by EatInformed is for general consumer transparency. Always verify critical packaging details on physical containers.
          </motion.p>
        </CardFooter>
      </Card>
    </motion.div>
  );
}
