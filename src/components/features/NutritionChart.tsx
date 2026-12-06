'use client';

import { useMemo, useState } from 'react';
import { Bar, BarChart, CartesianGrid, ResponsiveContainer, Tooltip, XAxis, YAxis } from 'recharts';
import { useReducedMotion } from 'framer-motion';
import type { ProductAnalysisOutput } from '@/ai/flows/product-analysis-types';
import { enrichAnalysisWithLabelDetails } from '@/lib/label/build-label-details';
import {
  formatCleanNumber,
  isMassUnit,
  isVolumeUnit,
  massToGrams,
  parseCellQuantity,
  roundClean,
  scaleQuantity,
  volumeToMl,
  type NormalizedNutritionTable,
  type NormalizedPackInfo,
  type NormalizedServingDef,
} from '@/lib/label/nutrition-parser';
import { Button } from '@/components/ui/button';
import { Input } from '@/components/ui/input';
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from '@/components/ui/table';
import { cn } from '@/lib/utils';

interface NutrientItem {
  nutrient: string;
  perServing?: string;
  per100g?: string;
  per100mL?: string;
}

interface NutritionChartProps {
  data: NutrientItem[];
  servingSizeLabel?: string;
  analysis?: ProductAnalysisOutput | null;
}

type CalcMode = 'printed' | 'custom_mass' | 'servings' | 'full_pack';

export default function NutritionChart({ data, servingSizeLabel, analysis }: NutritionChartProps) {
  const prefersReducedMotion = useReducedMotion();
  const [tableIdx, setTableIdx] = useState(0);
  const [selectedColId, setSelectedColId] = useState<string | null>(null);
  const [mode, setMode] = useState<CalcMode>('printed');
  const [customAmount, setCustomAmount] = useState<number>(100);
  const [servingCount, setServingCount] = useState<number>(1);
  const [showKj, setShowKj] = useState(false);

  const normalizedBundle = useMemo(() => {
    if (analysis?.labelDetails?.nutritionNormalized?.tables?.length) {
      return analysis.labelDetails.nutritionNormalized as {
        tables: NormalizedNutritionTable[];
        conflicts: Array<{ id: string; message: string }>;
        packInfo: NormalizedPackInfo;
        servings: NormalizedServingDef[];
      };
    }
    const baseAnalysis: ProductAnalysisOutput = analysis ?? {
      productName: '',
      brand: '',
      novaGroup: null,
      ingredients: [],
      nutrition: { rawText: '', servingSizeLabel, nutrients: data },
      rating: null,
      pros: [],
      cons: [],
      warnings: [],
      ingredientAnalysis: [],
      dietaryInfo: {
        allergens: [],
        suitability: [],
        isVegetarian: null,
        isVegan: null,
        isGlutenFree: null,
        summary: '',
      },
      allergenEvidence: { containsStatements: [], mayContainStatements: [], status: 'not_assessed' },
      status: 'success',
    };
    const enriched = enrichAnalysisWithLabelDetails(baseAnalysis);
    return (enriched.labelDetails?.nutritionNormalized ?? {
      tables: [],
      conflicts: [],
      packInfo: {
        netQuantity: null,
        drainedQuantity: null,
        unitCount: null,
        multipackUnitQuantity: null,
        servingsPerContainer: null,
      },
      servings: [],
    }) as {
      tables: NormalizedNutritionTable[];
      conflicts: Array<{ id: string; message: string }>;
      packInfo: NormalizedPackInfo;
      servings: NormalizedServingDef[];
    };
  }, [analysis, data, servingSizeLabel]);

  const tables = normalizedBundle.tables;
  const activeTable = tables[Math.min(tableIdx, Math.max(0, tables.length - 1))];

  const visibleColumns = useMemo(() => {
    if (!activeTable?.columns?.length) return [];
    const filtered = activeTable.columns.filter(col => {
      const isLabelHeader =
        col.basis === 'other' &&
        col.kind === 'amount' &&
        /^(?:nutrients?|nutrition(?:\s+facts|\s+information)?|components?|items?)$/i.test(col.rawHeader.trim());
      if (!isLabelHeader) return true;
      return activeTable.rows.some(row => row.cells[col.id] && row.cells[col.id].qualifier !== 'unknown');
    });
    return filtered.length > 0 ? filtered : activeTable.columns;
  }, [activeTable]);

  const activeColumn = (() => {
    if (!visibleColumns.length) return null;
    if (selectedColId) {
      const found = visibleColumns.find(c => c.id === selectedColId);
      if (found) return found;
    }
    return (
      visibleColumns.find(c => c.kind === 'amount' && (c.basis === 'per100g' || c.basis === 'per100mL' || c.basis === 'serving' || c.basis === 'pack')) ??
      visibleColumns.find(c => c.kind === 'amount') ??
      visibleColumns[0]
    );
  })();

  const compatibleSource = (() => {
    if (!activeTable) return null;
    for (const col of activeTable.columns) {
      if (col.kind !== 'amount') continue;
      if (col.basis === 'per100g') return { qty: 100, unit: 'g' as const, col };
      if (col.basis === 'per100mL') return { qty: 100, unit: 'mL' as const, col };
      if (col.basis === 'serving') {
        const def = col.servingId
          ? normalizedBundle.servings.find(s => s.id === col.servingId)
          : normalizedBundle.servings[0];
        const m = def?.metricQuantity;
        if (m?.value && (isMassUnit(m.unit) || isVolumeUnit(m.unit))) {
          return {
            qty: isMassUnit(m.unit) ? massToGrams(m.value, m.unit) : volumeToMl(m.value, m.unit),
            unit: (isMassUnit(m.unit) ? 'g' : 'mL') as 'g' | 'mL',
            col,
          };
        }
      }
    }
    return null;
  })();

  const servingCol = activeTable?.columns.find(c => c.basis === 'serving' && c.kind === 'amount') ?? null;
  const packCol = activeTable?.columns.find(c => c.basis === 'pack' && c.kind === 'amount') ?? null;
  const netQty = normalizedBundle.packInfo.netQuantity;
  const packMass = (() => {
    if (!netQty?.value || !compatibleSource) return null;
    if (isMassUnit(netQty.unit) && compatibleSource.unit === 'g') return massToGrams(netQty.value, netQty.unit);
    if (isVolumeUnit(netQty.unit) && compatibleSource.unit === 'mL') return volumeToMl(netQty.value, netQty.unit);
    return null;
  })();

  const refCols = activeTable?.columns.filter(c => c.kind === 'reference_percent') ?? [];

  const computedRows = (() => {
    if (!activeTable || !activeColumn) return [];
    const isApproxPack = normalizedBundle.packInfo.servingsPerContainer?.qualifier === 'approximate';
    return activeTable.rows.map(row => {
      let display = '—';
      let provenance = '';
      if (mode === 'printed') {
        const cell = row.cells[activeColumn.id];
        if (cell && cell.qualifier !== 'unknown') {
          if (showKj && row.canonicalId === 'energy' && cell.unit === 'kcal' && cell.value != null) {
            display = `${formatCleanNumber(roundClean(cell.value * 4.184, 1))} kJ`;
            provenance = 'Calculated from kcal';
          } else {
            display = cell.raw ?? '—';
            provenance = activeColumn.kind === 'reference_percent' ? `${activeColumn.reference ?? 'Ref'} %` : 'Printed';
          }
        }
      } else if (mode === 'custom_mass' && compatibleSource) {
        const src = row.cells[compatibleSource.col.id];
        if (src) {
          const scaled = scaleQuantity(src, compatibleSource.qty, customAmount, {
            sourcePrepState: activeTable.state,
            targetPrepState: activeTable.state,
          });
          if (scaled.allowed && scaled.formatted) {
            display = scaled.formatted;
            provenance = scaled.derived ? 'Calculated' : 'Printed';
          }
        }
      } else if (mode === 'servings' && servingCol) {
        const src = row.cells[servingCol.id];
        if (src) {
          const scaled = scaleQuantity(src, 1, servingCount);
          if (scaled.allowed && scaled.formatted) {
            display = scaled.formatted;
            provenance = servingCount === 1 ? 'Printed' : 'Calculated';
          }
        }
      } else if (mode === 'full_pack') {
        if (packCol && row.cells[packCol.id]?.raw) {
          display = row.cells[packCol.id].raw!;
          provenance = 'Printed pack';
        } else if (compatibleSource && packMass != null) {
          const src = row.cells[compatibleSource.col.id];
          if (src) {
            const scaled = scaleQuantity(src, compatibleSource.qty, packMass, {
              approximateFactor: isApproxPack,
            });
            if (scaled.allowed && scaled.formatted) {
              display = scaled.formatted;
              provenance = isApproxPack ? 'Approx. calculated' : 'Calculated';
            }
          }
        }
      }
      const refCell = refCols.length ? row.cells[refCols[0].id] : null;
      return {
        row,
        display,
        provenance,
        refPercent: refCell?.value ?? null,
        refLabel: refCols[0]?.reference ?? '% ref',
      };
    });
  })();

  const chartValues = computedRows.flatMap(({ row, display }) => {
    if (!constMacroName(row.rawName)) return [];
    const parsed = parseCellQuantity(display);
    if ((parsed.qualifier === 'exact' || parsed.qualifier === 'approximate') && parsed.unit === 'g' && parsed.value != null) {
      return [{ name: row.rawName, grams: parsed.value }];
    }
    return [];
  });

  if (!tables.length && !data.length) return null;

  return (
    <section className="mt-4 space-y-4 min-w-0">
      {tables.length > 1 && (
        <div className="flex flex-wrap gap-2 items-center">
          <span className="text-[11px] font-semibold uppercase tracking-wider text-muted-foreground">
            Preparation state (separate tables):
          </span>
          {tables.map((t, idx) => (
            <Button
              key={t.id}
              type="button"
              size="sm"
              variant={idx === tableIdx ? 'default' : 'outline'}
              className="rounded-xl text-xs h-7"
              onClick={() => {
                setTableIdx(idx);
                setSelectedColId(null);
                setMode('printed');
              }}
            >
              {t.state === 'as_sold' ? 'As sold' : t.state === 'as_prepared' ? 'As prepared' : 'Declared'}
            </Button>
          ))}
        </div>
      )}

      {activeTable && (
        <>
          <div className="flex flex-wrap items-center justify-between gap-2">
            <div className="flex flex-wrap gap-1.5">
              {visibleColumns.map(col => (
                <Button
                  key={col.id}
                  type="button"
                  size="sm"
                  variant={mode === 'printed' && activeColumn?.id === col.id ? 'default' : 'outline'}
                  className="rounded-xl text-xs h-7"
                  onClick={() => {
                    setSelectedColId(col.id);
                    setMode('printed');
                  }}
                >
                  {col.rawHeader || col.basis}
                </Button>
              ))}
            </div>
            <Button
              type="button"
              size="sm"
              variant="outline"
              className="rounded-xl text-xs h-7"
              onClick={() => setShowKj(v => !v)}
            >
              {showKj ? 'Show kcal' : 'kcal → kJ'}
            </Button>
          </div>

          <div className="rounded-xl border border-border bg-muted/30 p-3 space-y-2.5">
            <div className="text-[11px] font-semibold uppercase tracking-wider text-muted-foreground">
              Serving View (Offline Calculation)
            </div>
            <div className="flex flex-wrap gap-1.5 items-center">
              {compatibleSource && (
                <Button
                  type="button"
                  size="sm"
                  variant={mode === 'custom_mass' && customAmount === 100 ? 'default' : 'outline'}
                  className="rounded-xl text-xs h-7"
                  onClick={() => {
                    setMode('custom_mass');
                    setCustomAmount(100);
                  }}
                >
                  100 {compatibleSource.unit}
                </Button>
              )}
              {servingCol && (
                <>
                  <Button
                    type="button"
                    size="sm"
                    variant={mode === 'servings' && servingCount === 1 ? 'default' : 'outline'}
                    className="rounded-xl text-xs h-7"
                    onClick={() => {
                      setMode('servings');
                      setServingCount(1);
                    }}
                  >
                    1 serving
                  </Button>
                  <Button
                    type="button"
                    size="sm"
                    variant={mode === 'servings' && servingCount === 2 ? 'default' : 'outline'}
                    className="rounded-xl text-xs h-7"
                    onClick={() => {
                      setMode('servings');
                      setServingCount(2);
                    }}
                  >
                    2 servings
                  </Button>
                </>
              )}
              {(packCol || (compatibleSource && packMass != null)) && (
                <Button
                  type="button"
                  size="sm"
                  variant={mode === 'full_pack' ? 'default' : 'outline'}
                  className="rounded-xl text-xs h-7"
                  onClick={() => setMode('full_pack')}
                >
                  Full pack
                </Button>
              )}
              {compatibleSource && (
                <Input
                  type="number"
                  min={1}
                  max={10000}
                  aria-label={`Custom quantity in ${compatibleSource.unit}`}
                  placeholder={`Custom ${compatibleSource.unit}`}
                  className="h-7 w-28 text-xs rounded-xl bg-background"
                  onChange={e => {
                    const n = Number(e.target.value);
                    if (Number.isFinite(n) && n > 0 && n <= 10000) {
                      setMode('custom_mass');
                      setCustomAmount(n);
                    }
                  }}
                />
              )}
            </div>
            {!compatibleSource && servingCol && (
              <p className="text-[11px] text-muted-foreground">
                Serving metric weight is absent; count-based serving multiples only.
              </p>
            )}
          </div>

          {normalizedBundle.conflicts.length > 0 && (
            <div className="rounded-xl border border-amber-500/40 bg-amber-500/10 p-3 space-y-1">
              {normalizedBundle.conflicts.map(c => (
                <p key={c.id} className="text-xs text-foreground">
                  {c.message}
                </p>
              ))}
            </div>
          )}

          <div className="overflow-hidden rounded-2xl border border-border bg-card">
            <Table>
              <TableHeader className="bg-muted/50 border-b border-border">
                <TableRow className="border-b-border">
                  <TableHead className="font-semibold text-xs">Nutrient</TableHead>
                  <TableHead className="text-right font-semibold text-xs">Amount &amp; Provenance</TableHead>
                </TableRow>
              </TableHeader>
              <TableBody>
                {computedRows.map(({ row, display, provenance, refPercent, refLabel }) => (
                  <TableRow key={row.id} className="border-b-border">
                    <TableCell className={cn('text-xs sm:text-sm', row.parentRowId ? 'pl-6 text-muted-foreground' : 'font-medium text-foreground')}>
                      {row.parentRowId ? `↳ ${row.rawName}` : row.rawName}
                      {refPercent != null && mode === 'printed' && activeColumn?.kind === 'amount' && (
                        <div className="mt-1 flex items-center gap-2">
                          <div className="h-1.5 w-24 rounded-full bg-muted overflow-hidden">
                            <div
                              className={cn('h-full rounded-full', refPercent > 100 ? 'bg-amber-500' : 'bg-primary')}
                              style={{ width: `${Math.min(100, Math.max(0, refPercent))}%` }}
                            />
                          </div>
                          <span className="text-[10px] text-muted-foreground">
                            {formatCleanNumber(refPercent)}% {refLabel}
                          </span>
                        </div>
                      )}
                    </TableCell>
                    <TableCell className="text-right">
                      <div className="text-xs sm:text-sm font-semibold text-foreground">{display}</div>
                      {provenance && <div className="text-[10px] text-muted-foreground">{provenance}</div>}
                    </TableCell>
                  </TableRow>
                ))}
              </TableBody>
            </Table>
          </div>
        </>
      )}

      {chartValues.length > 0 && (
        <div className="rounded-2xl border border-border p-4 min-w-0">
          <h4 className="font-semibold text-sm">Macro profile (explicit gram rows)</h4>
          <p className="text-xs text-muted-foreground mb-2">
            {servingSizeLabel || 'Current selected basis'}. Missing or trace amounts are not plotted as zero.
          </p>
          <div className="h-56 w-full min-w-0">
            <ResponsiveContainer width="100%" height="100%">
              <BarChart data={chartValues} layout="vertical" margin={{ left: 10, right: 20 }}>
                <CartesianGrid strokeDasharray="3 3" />
                <XAxis type="number" unit=" g" />
                <YAxis type="category" dataKey="name" width={110} />
                <Tooltip formatter={value => `${value} g`} />
                <Bar dataKey="grams" fill="hsl(var(--primary))" isAnimationActive={!prefersReducedMotion} />
              </BarChart>
            </ResponsiveContainer>
          </div>
        </div>
      )}
    </section>
  );
}

function constMacroName(name: string): boolean {
  return /^(protein|total fat|fat|carbohydrates?|total carbohydrates?|dietary fib(?:er|re)|fib(?:er|re)|total sugar|added sugar)$/i.test(
    name.trim(),
  );
}
