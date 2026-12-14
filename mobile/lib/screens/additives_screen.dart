import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import '../app/app_shell.dart';
import '../l10n/l10n.dart';
import '../services/food_scan_service.dart';
import '../services/catalog_lookup.dart';
import '../state/app_settings.dart';
import '../theme/app_colors.dart';
import '../theme/app_theme.dart';
import '../widgets/entrance.dart';
import '../widgets/sheet_page.dart';
import '../widgets/additive_detail_sheet.dart';
import '../widgets/ui_kit.dart';

/// A label reference, independent of the legacy exercise catalogue.
class AdditivesScreen extends StatefulWidget {
  const AdditivesScreen({super.key});
  @override
  State<AdditivesScreen> createState() => _AdditivesScreenState();
}

class _AdditivesScreenState extends State<AdditivesScreen> {
  final TextEditingController _searchController = TextEditingController();
  late Future<List<AdditiveCatalogEntry>> _items = FoodScanService.getAdditiveCatalog();
  String _query = '';
  Future<List<Map<String, dynamic>>>? _aliasMatches;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final gc = context.gc;
    return RiseScope(
      id: 'additives',
      child: SheetPage(
        title: t.foodAdditives,
        eyebrow: 'EATINFORMED',
        onBack: appSettings.goHome,
        slivers: [
          SliverToBoxAdapter(
            child: Text(
              t.foodAdditivesIntro,
              style: AppTheme.body(14, color: gc.textSecondary, height: 1.5),
            ),
          ),
          const SliverToBoxAdapter(child: SizedBox(height: 16)),
          SliverToBoxAdapter(
            child: SearchField(
              controller: _searchController,
              hint: t.foodSearchAdditives,
              semanticsLabel: t.foodSearchAdditives,
              onChanged: (value) {
                final query = value.trim().toLowerCase();
                setState(() {
                  _query = query;
                  _aliasMatches = query.isEmpty ? null : CatalogLookup.instance.alias(query);
                });
              },
            ),
          ),
          const SliverToBoxAdapter(child: SizedBox(height: 16)),
          FutureBuilder<List<AdditiveCatalogEntry>>(
            future: _items,
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return SliverToBoxAdapter(
                  child: SoftCard(
                    radius: 20,
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Center(
                          child: ExcludeSemantics(
                            child: Image.asset('assets/img/ux-network-retry.webp', width: 56, height: 56),
                          ),
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Icon(PhosphorIconsRegular.warningCircle, size: 20, color: gc.warn),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                t.foodAdditivesLoadError,
                                style: AppTheme.body(14, weight: FontWeight.w600, color: gc.text),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        GhostButton(
                          label: 'Retry',
                          icon: PhosphorIconsRegular.arrowClockwise,
                          onTap: () => setState(() => _items = FoodScanService.getAdditiveCatalog()),
                        ),
                      ],
                    ),
                  ),
                );
              }
              if (!snapshot.hasData) {
                return SliverToBoxAdapter(
                  child: SoftCard(
                    radius: 20,
                    padding: const EdgeInsets.all(24),
                    child: Center(child: CircularProgressIndicator(color: gc.accent)),
                  ),
                );
              }
              final items = snapshot.data!
                  .where((item) => FoodScanService.matchesAdditiveSearchQuery(item, _query))
                  .toList();
              if (items.isEmpty) {
                return SliverToBoxAdapter(
                  child: FutureBuilder<List<Map<String, dynamic>>>(
                    key: ValueKey(_query),
                    future: _aliasMatches,
                    builder: (context, candidates) {
                      final matches = candidates.data?.where((entry) =>
                          entry['matchStatus'] != 'blocked_numeric').take(5).toList() ?? const <Map<String, dynamic>>[];
                      if (matches.isNotEmpty) {
                        return SoftCard(
                          radius: 20,
                          padding: const EdgeInsets.all(20),
                          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                            Text('Ingredient reference candidates',
                                style: AppTheme.f(15, weight: FontWeight.w700, color: gc.text)),
                            const SizedBox(height: 6),
                            Text('These catalog names may match your search. Check the package; they do not establish allergen safety.',
                                style: AppTheme.body(12, color: gc.textSecondary)),
                            for (final match in matches)
                              Padding(
                                padding: const EdgeInsets.only(top: 10),
                                child: Text(match['name']?.toString() ?? _query,
                                    style: AppTheme.body(14, color: gc.text)),
                              ),
                          ]),
                        );
                      }
                      return SoftCard(
                    radius: 20,
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Center(
                          child: ExcludeSemantics(
                            child: Image.asset('assets/img/ux-ingredient-search.webp', width: 56, height: 56),
                          ),
                        ),
                        const SizedBox(height: 12),
                        Text(
                          t.foodNoMatchingAdditives,
                          textAlign: TextAlign.center,
                          style: AppTheme.body(14, weight: FontWeight.w600, color: gc.textSecondary),
                        ),
                        if (_query.isNotEmpty) ...[
                          const SizedBox(height: 14),
                          GhostButton(
                            label: 'Clear search',
                            icon: PhosphorIconsRegular.x,
                            onTap: () {
                              _searchController.clear();
                              setState(() { _query = ''; _aliasMatches = null; });
                            },
                          ),
                        ],
                      ],
                    ),
                  );
                    },
                  ),
                );
              }
              return SliverList.builder(
                itemCount: items.length,
                itemBuilder: (context, index) {
                  final item = items[index];
                  final name = item.name;
                  final code = item.code.isEmpty ? null : item.code;
                  final category = item.category.isEmpty ? null : item.category;
                  final subtitle = [code, category].whereType<String>().where((v) => v.isNotEmpty).join(' · ');
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Semantics(
                      button: true,
                      label: '$name, $subtitle',
                      child: Material(
                        color: gc.bgRaised,
                        borderRadius: BorderRadius.circular(20),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(20),
                          onTap: () => showAdditiveDetail(
                            context,
                            name: name,
                            code: code,
                            category: category,
                          ),
                          child: Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(18),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(20),
                              border: Border.all(color: gc.border),
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        name,
                                        style: AppTheme.f(16, weight: FontWeight.w700, color: gc.text, height: 1.25),
                                      ),
                                      if (subtitle.isNotEmpty) ...[
                                        const SizedBox(height: 6),
                                        Text(
                                          subtitle,
                                          style: AppTheme.body(13, color: gc.textSecondary, height: 1.35),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Icon(PhosphorIconsRegular.caretRight, size: 16, color: gc.textSecondary),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  );
                },
              );
            },
          ),
          SliverToBoxAdapter(child: SizedBox(height: AppShell.contentBottomInset(context))),
        ],
      ),
    );
  }
}
