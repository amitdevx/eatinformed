'use client';

import { useMemo, useState } from 'react';
import { Cell, Pie, PieChart, ResponsiveContainer, Tooltip } from 'recharts';
import { useReducedMotion } from 'framer-motion';
import { buildIngredientTree, type IngredientTreeSummary } from '@/lib/label/ingredient-parser';
import { cn } from '@/lib/utils';
import { Button } from '@/components/ui/button';

const SERIES_COLORS_LIGHT = ['#2B6E43', '#3268A0', '#805710', '#674B8A'];
const SERIES_COLORS_DARK = ['#8FBC78', '#86A9D5', '#D9A441', '#A58ABF'];
const RESIDUAL_LIGHT = '#6E655D';
const RESIDUAL_DARK = '#777777';

interface LabelCompositionChartProps {
  ingredients: string[];
  ingredientsRaw?: string | null;
  precomputedTree?: IngredientTreeSummary | null;
}

export default function LabelCompositionChart({
  ingredients,
  ingredientsRaw,
  precomputedTree,
}: LabelCompositionChartProps) {
  const prefersReducedMotion = useReducedMotion();
  const [showTable, setShowTable] = useState(false);
  const [selectedName, setSelectedName] = useState<string | null>(null);

  const tree = useMemo<IngredientTreeSummary>(() => {
    if (precomputedTree && Array.isArray(precomputedTree.nodes)) {
      return precomputedTree;
    }
    return buildIngredientTree({
      ingredientsRaw: ingredientsRaw ?? null,
      ingredientsList: ingredients,
    });
  }, [precomputedTree, ingredientsRaw, ingredients]);

  const isDark =
    typeof document !== 'undefined' && document.documentElement.classList.contains('dark');
  const palette = isDark ? SERIES_COLORS_DARK : SERIES_COLORS_LIGHT;
  const residualColor = isDark ? RESIDUAL_DARK : RESIDUAL_LIGHT;

  const quantified = useMemo(
    () => tree.nodes.filter(n => n.percent !== null),
    [tree.nodes],
  );

  const donutData = useMemo(() => {
    if (!tree.donutEligible) return [];
    const items = quantified
      .filter(n => (n.percent?.value ?? 0) > 0)
      .map((n, idx) => ({
        name: n.name,
        value: n.percent!.value!,
        raw: n.percent!.raw,
        color: palette[idx % palette.length],
        isResidual: false,
      }));
    if ((tree.unspecifiedResidual ?? 0) > 0.01) {
      items.push({
        name: 'Unspecified ingredients',
        value: tree.unspecifiedResidual!,
        raw: `${tree.unspecifiedResidual}%`,
        color: residualColor,
        isResidual: true,
      });
    }
    return items;
  }, [tree, quantified, palette, residualColor]);

  if (tree.nodes.length === 0) return null;

  return (
    <section
      aria-label="Ingredient composition"
      className="rounded-2xl border border-border bg-card p-5 space-y-4"
      onKeyDown={e => {
        if (e.key === 'Escape') setSelectedName(null);
      }}
    >
      <div className="flex flex-wrap items-center justify-between gap-2">
        <div>
          <h4 className="text-sm font-semibold text-foreground">Composition &amp; Ingredient Mix</h4>
          <p className="text-xs text-muted-foreground mt-0.5">
            {tree.donutEligible
              ? `Whole-product mass basis verified (${tree.declaredTopLevelSum ?? 0}% declared, ${tree.unspecifiedResidual ?? 0}% unspecified residual).`
              : (tree.donutIneligibleReason ?? 'Composition incomplete / basis unverified.')}
          </p>
        </div>
        <Button
          type="button"
          variant="outline"
          size="sm"
          className="text-xs rounded-xl"
          onClick={() => setShowTable(v => !v)}
        >
          {showTable ? 'Visual view' : 'Data table'}
        </Button>
      </div>

      {!tree.donutEligible && quantified.length > 0 && (
        <div className="rounded-xl border border-amber-500/40 bg-amber-500/10 px-3 py-2 text-xs text-foreground">
          Composition donut omitted: {tree.donutIneligibleReason || 'percentage basis unverified'}. Only declared label values are plotted below.
        </div>
      )}

      {showTable ? (
        <div className="overflow-x-auto rounded-xl border border-border">
          <table className="w-full text-xs">
            <thead className="bg-muted/50 border-b border-border text-left">
              <tr>
                <th className="p-2.5 font-semibold">Order</th>
                <th className="p-2.5 font-semibold">Ingredient</th>
                <th className="p-2.5 font-semibold text-right">Declared %</th>
                <th className="p-2.5 font-semibold text-right">Basis</th>
              </tr>
            </thead>
            <tbody>
              {tree.nodes.map(node => (
                <tr key={node.id} className="border-b border-border last:border-0">
                  <td className="p-2.5 text-muted-foreground">{node.order}</td>
                  <td className="p-2.5 font-medium text-foreground">{node.name}</td>
                  <td className="p-2.5 text-right font-semibold">{node.percent?.raw ?? 'Not stated'}</td>
                  <td className="p-2.5 text-right text-muted-foreground">
                    {node.percent?.footnoteMarker
                      ? `Unresolved (${node.percent.footnoteMarker})`
                      : node.percent
                        ? node.basis
                        : '—'}
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      ) : (
        <div className="space-y-4">
          {tree.donutEligible && donutData.length > 0 && (
            <div className="grid grid-cols-1 sm:grid-cols-2 gap-4 items-center">
              <div className="h-44 w-full min-w-0">
                <ResponsiveContainer width="100%" height="100%">
                  <PieChart>
                    <Pie
                      data={donutData}
                      dataKey="value"
                      nameKey="name"
                      cx="50%"
                      cy="50%"
                      innerRadius={44}
                      outerRadius={68}
                      startAngle={90}
                      endAngle={-270}
                      isAnimationActive={!prefersReducedMotion}
                      onClick={(entry: { name?: string }) =>
                        setSelectedName(prev => (prev === entry?.name ? null : entry?.name ?? null))
                      }
                    >
                      {donutData.map(entry => (
                        <Cell
                          key={entry.name}
                          fill={entry.color}
                          fillOpacity={selectedName && selectedName !== entry.name ? 0.35 : 1}
                          className="cursor-pointer outline-none"
                        />
                      ))}
                    </Pie>
                    <Tooltip formatter={value => `${value}%`} />
                  </PieChart>
                </ResponsiveContainer>
              </div>
              <ul className="space-y-1.5 text-xs">
                {donutData.map(item => (
                  <li key={item.name}>
                    <button
                      type="button"
                      onClick={() => setSelectedName(prev => (prev === item.name ? null : item.name))}
                      className={cn(
                        'w-full flex items-center justify-between gap-2 rounded-lg px-2 py-1 text-left transition-colors',
                        selectedName === item.name ? 'bg-muted font-semibold' : 'hover:bg-muted/50',
                      )}
                    >
                      <span className="flex items-center gap-2 min-w-0">
                        <span
                          className="h-2.5 w-2.5 rounded-full shrink-0"
                          style={{ backgroundColor: item.color }}
                        />
                        <span className="truncate text-foreground">{item.name}</span>
                      </span>
                      <span className="font-semibold text-muted-foreground shrink-0">{item.raw}</span>
                    </button>
                  </li>
                ))}
              </ul>
            </div>
          )}

          {quantified.length > 0 && (
            <div className="space-y-2">
              <div className="text-[11px] font-semibold uppercase tracking-wider text-muted-foreground">
                Declared Percentages (0–100% Scale)
              </div>
              {quantified.map((node, idx) => {
                const val = Math.max(0, Math.min(100, node.percent?.value ?? node.percent?.maxValue ?? 0));
                const unresolved = Boolean(node.percent?.footnoteMarker) || node.percent?.basis === 'compound';
                return (
                  <div key={node.id} className="space-y-1">
                    <div className="flex justify-between text-xs gap-2">
                      <span className="font-medium text-foreground">{node.name}</span>
                      <span className={cn('font-semibold shrink-0', unresolved ? 'text-amber-600 dark:text-amber-400' : 'text-foreground')}>
                        {node.percent?.raw}
                      </span>
                    </div>
                    <div className="h-2 w-full rounded-full bg-muted overflow-hidden">
                      <div
                        className="h-full rounded-full transition-all duration-500"
                        style={{
                          width: `${val}%`,
                          backgroundColor: unresolved ? '#D9A441' : palette[idx % palette.length],
                        }}
                      />
                    </div>
                  </div>
                );
              })}
            </div>
          )}

          {tree.categoryCounts.items.length > 0 && (
            <div className="space-y-1.5 pt-1">
              <div className="text-[11px] font-semibold uppercase tracking-wider text-muted-foreground">
                Ingredient Item Counts (By Category · Not Product Weight)
              </div>
              <div className="flex flex-wrap gap-1.5">
                {tree.categoryCounts.items.map(cat => (
                  <span
                    key={cat.category}
                    className="rounded-lg border border-border bg-muted/40 px-2.5 py-1 text-[11px] text-muted-foreground"
                  >
                    {cat.category}: <strong className="text-foreground">{cat.count}</strong>
                  </span>
                ))}
              </div>
            </div>
          )}
        </div>
      )}
    </section>
  );
}
