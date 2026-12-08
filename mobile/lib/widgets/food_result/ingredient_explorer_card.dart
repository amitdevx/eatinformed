import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';

import '../../l10n/l10n.dart';
import '../../models/food_contracts.dart';
import '../../services/label_intelligence.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import '../ui_kit.dart';

enum _IngredientFilter { all, withPercent, additives, allergenTerms }

/// Interactive Ingredient Explorer: retains exact label order and compound nesting ({}, [], ()),
/// search/filter chips, expandable compound children (SectionExpand), and toggleable raw label text.
class IngredientExplorerCard extends StatefulWidget {
  const IngredientExplorerCard({
    super.key,
    required this.result,
    required this.tree,
    this.correctedRawText,
  });

  final FoodScanResult result;
  final LabelIngredientTree tree;
  final String? correctedRawText;

  @override
  State<IngredientExplorerCard> createState() => _IngredientExplorerCardState();
}

class _IngredientExplorerCardState extends State<IngredientExplorerCard> {
  bool _showRawText = false;
  bool _showSearch = false;
  String _query = '';
  _IngredientFilter _filter = _IngredientFilter.all;
  final Set<String> _expandedIds = {};
  final TextEditingController _searchCtrl = TextEditingController();

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  bool _matchesSelfFilterOnly(LabelIngredientNode node) => switch (_filter) {
    _IngredientFilter.all => true,
    _IngredientFilter.withPercent => node.percent != null,
    _IngredientFilter.additives =>
      node.additiveCodes.isNotEmpty || node.categories.contains('Additives & Flavourings'),
    _IngredientFilter.allergenTerms =>
      node.categories.contains('Dairy, Soy & Egg') ||
          node.categories.contains('Fruits, Nuts & Seeds') ||
          RegExp(
            r'\b(wheat|barley|oats|rye|soy|milk|egg|peanut|almond|sesame|mustard|fish|shellfish)\b',
            caseSensitive: false,
          ).hasMatch(node.rawText),
  };

  bool _nodeOrDescendantMatches(LabelIngredientNode node) {
    final queryOk = _query.isEmpty || node.rawText.toLowerCase().contains(_query);
    final filterOk = _matchesSelfFilterOnly(node);
    if (queryOk && filterOk) return true;
    return node.children.any(_nodeOrDescendantMatches);
  }

  bool _hasMatchingDescendant(LabelIngredientNode node) =>
      node.children.any(_nodeOrDescendantMatches);

  bool _matchesFilter(LabelIngredientNode node) => _nodeOrDescendantMatches(node);

  @override
  Widget build(BuildContext context) {
    final gc = context.gc;
    final tree = widget.tree;
    final rawText = widget.correctedRawText?.isNotEmpty == true
        ? widget.correctedRawText!
        : (tree.rawText ?? widget.result.ingredients.join(', '));
    final visibleNodes = [
      for (final node in tree.nodes)
        if (_matchesFilter(node)) node,
    ];
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: gc.bgRaised,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: gc.border, width: 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 6,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                t.foodDeclaredIngredientsTitle,
                style: AppTheme.label(14.5, color: gc.text),
              ),
              if (rawText.isNotEmpty)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Semantics(
                      button: true,
                      label: _showSearch ? 'Hide ingredient search' : 'Search ingredients',
                      child: InkWell(
                        borderRadius: BorderRadius.circular(10),
                        onTap: () => setState(() {
                          _showSearch = !_showSearch;
                          if (!_showSearch) {
                            _query = '';
                            _searchCtrl.clear();
                          }
                        }),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                          child: Icon(
                            PhosphorIconsRegular.magnifyingGlass,
                            size: 16,
                            color: _showSearch ? gc.accent : gc.textSecondary,
                          ),
                        ),
                      ),
                    ),
                    Flexible(
                      child: Semantics(
                        button: true,
                        label: _showRawText ? 'Show structured ingredients' : 'View raw extracted text',
                        child: InkWell(
                          borderRadius: BorderRadius.circular(10),
                          onTap: () => setState(() => _showRawText = !_showRawText),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                            child: Text(
                              _showRawText ? 'Structured view' : 'Raw text',
                              softWrap: true,
                              style: AppTheme.f(12.5, weight: FontWeight.w700, color: gc.accent),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
            ],
          ),
          if (widget.correctedRawText?.isNotEmpty == true) ...[
            const SizedBox(height: 6),
            Text(
              'Displaying your local ingredient note correction. Switch to Raw text or Evidence to view original extraction.',
              style: AppTheme.caption(11.5, color: gc.info),
            ),
          ],
          const SizedBox(height: 10),
          if (rawText.isEmpty)
            Text(
              'No ingredient text was extracted from this photo.',
              style: AppTheme.body(13.5, color: gc.textSecondary),
            )
          else if (_showRawText)
            SelectableText(
              rawText,
              style: AppTheme.body(13.5, color: gc.text, height: 1.5),
            )
          else ...[
            if (_showSearch) ...[
              TextField(
                controller: _searchCtrl,
                style: AppTheme.f(13.5, color: gc.text),
                decoration: InputDecoration(
                  isDense: true,
                  hintText: 'Filter ingredients...',
                  hintStyle: AppTheme.body(12.5, color: gc.textSecondary),
                  prefixIcon: Icon(PhosphorIconsRegular.magnifyingGlass, size: 16, color: gc.textSecondary),
                  filled: true,
                  fillColor: gc.bgRaised2,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(color: gc.border),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(color: gc.border),
                  ),
                ),
                onChanged: (v) => setState(() => _query = v.trim().toLowerCase()),
              ),
              const SizedBox(height: 10),
            ],
            if (tree.nodes.length > 2) ...[
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  _FilterChip(
                    label: 'All (${tree.nodes.length})',
                    selected: _filter == _IngredientFilter.all,
                    gc: gc,
                    onTap: () => setState(() => _filter = _IngredientFilter.all),
                  ),
                  if (tree.nodes.any((n) => n.percent != null))
                    _FilterChip(
                      label: 'With %',
                      selected: _filter == _IngredientFilter.withPercent,
                      gc: gc,
                      onTap: () => setState(() => _filter = _IngredientFilter.withPercent),
                    ),
                  _FilterChip(
                    label: 'Additives',
                    selected: _filter == _IngredientFilter.additives,
                    gc: gc,
                    onTap: () => setState(() => _filter = _IngredientFilter.additives),
                  ),
                  _FilterChip(
                    label: 'Allergen terms',
                    selected: _filter == _IngredientFilter.allergenTerms,
                    gc: gc,
                    onTap: () => setState(() => _filter = _IngredientFilter.allergenTerms),
                  ),
                ],
              ),
              const SizedBox(height: 12),
            ],
            if (visibleNodes.isEmpty)
              Text(
                'No ingredients match this filter.',
                style: AppTheme.body(13, color: gc.textSecondary),
              )
            else
              for (var i = 0; i < visibleNodes.length; i++)
                _IngredientNodeRow(
                  node: visibleNodes[i],
                  expanded:
                      _expandedIds.contains(visibleNodes[i].id) ||
                      ((_query.isNotEmpty || _filter != _IngredientFilter.all) &&
                          _hasMatchingDescendant(visibleNodes[i])),
                  reduceMotion: reduceMotion,
                  gc: gc,
                  onToggle: visibleNodes[i].children.isEmpty
                      ? null
                      : () => setState(() {
                            if (!_expandedIds.remove(visibleNodes[i].id)) {
                              _expandedIds.add(visibleNodes[i].id);
                            }
                          }),
                ),
          ],
        ],
      ),
    );
  }
}

class _IngredientNodeRow extends StatelessWidget {
  const _IngredientNodeRow({
    required this.node,
    required this.expanded,
    required this.reduceMotion,
    required this.gc,
    this.onToggle,
  });

  final LabelIngredientNode node;
  final bool expanded;
  final bool reduceMotion;
  final AppColors gc;
  final VoidCallback? onToggle;

  @override
  Widget build(BuildContext context) {
    final hasChildren = node.children.isNotEmpty;
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: onToggle,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 24,
                    child: Text(
                      '${node.order}.',
                      style: AppTheme.caption(12, weight: FontWeight.w700, color: gc.textSecondary),
                    ),
                  ),
                  Expanded(
                    child: Text(
                      node.rawText,
                      style: AppTheme.body(13.5, weight: FontWeight.w500, color: gc.text),
                    ),
                  ),
                  if (node.percent != null) ...[
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                      decoration: BoxDecoration(
                        color: node.percent!.footnoteMarker != null ? gc.warn.withValues(alpha: 0.14) : gc.bgRaised2,
                        borderRadius: BorderRadius.circular(7),
                        border: Border.all(
                          color: node.percent!.footnoteMarker != null ? gc.warn.withValues(alpha: 0.45) : gc.border,
                        ),
                      ),
                      child: Text(
                        node.percent!.raw,
                        style: AppTheme.f(
                          11.5,
                          weight: FontWeight.w700,
                          color: node.percent!.footnoteMarker != null ? gc.warn : gc.text,
                        ),
                      ),
                    ),
                  ],
                  if (hasChildren) ...[
                    const SizedBox(width: 6),
                    Icon(
                      expanded ? PhosphorIconsRegular.caretUp : PhosphorIconsRegular.caretDown,
                      size: 16,
                      color: gc.textSecondary,
                    ),
                  ],
                ],
              ),
            ),
          ),
          if (hasChildren)
            AnimatedSwitcher(
              duration: reduceMotion
                  ? Duration.zero
                  : Duration(milliseconds: expanded ? 260 : 200),
              switchInCurve: Curves.easeOutCubic,
              switchOutCurve: Curves.easeInCubic,
              transitionBuilder: (child, animation) =>
                  SizeTransition(sizeFactor: animation, axisAlignment: -1.0, child: child),
              child: expanded
                  ? Container(
                      key: ValueKey('${node.id}:expanded'),
                      margin: const EdgeInsetsDirectional.only(start: 24, top: 4, bottom: 4),
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: gc.bgRaised2,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: gc.border),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'COMPOUND SUB-INGREDIENTS (NESTED)',
                            style: AppTheme.label(10, color: gc.textSecondary),
                          ),
                          const SizedBox(height: 6),
                          for (final child in node.children)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 4),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      child.rawText,
                                      style: AppTheme.body(12.5, color: gc.text),
                                    ),
                                  ),
                                  if (child.percent != null)
                                    Text(
                                      '${child.percent!.raw} (${child.basis})',
                                      style: AppTheme.caption(11.5, weight: FontWeight.w700, color: gc.textSecondary),
                                    ),
                                ],
                              ),
                            ),
                        ],
                      ),
                    )
                  : const SizedBox.shrink(key: ValueKey('collapsed')),
            ),
        ],
      ),
    );
  }
}

class _FilterChip extends StatelessWidget {
  const _FilterChip({
    required this.label,
    required this.selected,
    required this.gc,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final AppColors gc;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: Pressable(
        onTap: onTap,
        child: AnimatedContainer(
          duration: reduce ? Duration.zero : const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: selected ? gc.accentSoft : gc.bgRaised2,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: selected ? gc.accent : gc.border),
          ),
          child: Text(
            label,
            style: AppTheme.f(
              11.5,
              weight: FontWeight.w700,
              color: selected ? gc.accent : gc.textSecondary,
            ),
          ),
        ),
      ),
    );
  }
}
