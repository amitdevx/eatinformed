import '../l10n/l10n.dart';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../state/fit_state.dart';
import '../theme/app_colors.dart';
import '../theme/app_theme.dart';
import '../widgets/entrance.dart';
import '../widgets/sheet_page.dart';
import '../widgets/additive_detail_sheet.dart';

/// A label reference, independent of the legacy exercise catalogue.
class AdditivesScreen extends StatefulWidget {
  const AdditivesScreen({super.key});
  @override
  State<AdditivesScreen> createState() => _AdditivesScreenState();
}

class _AdditivesScreenState extends State<AdditivesScreen> {
  late Future<List<Map<String, dynamic>>> _items = _load();
  String _query = '';

  Future<List<Map<String, dynamic>>> _load() async {
    final text = await rootBundle.loadString('assets/data/additives.json');
    return (jsonDecode(text) as List).cast<Map<String, dynamic>>();
  }

  @override
  Widget build(BuildContext context) {
    final gc = context.gc;
    return RiseScope(
      id: 'additives',
      child: SheetPage(
        title: t.foodAdditives,
        eyebrow: 'EATINFORMED',
        onBack: fit.goHome,
        slivers: [
          SliverToBoxAdapter(
            child: Text(
              t.foodAdditivesIntro,
              style: AppTheme.f(14, color: gc.textSecondary, height: 1.5),
            ),
          ),
          const SliverToBoxAdapter(child: SizedBox(height: 18)),
          SliverToBoxAdapter(
            child: TextField(
              onChanged: (value) => setState(() => _query = value.trim().toLowerCase()),
              decoration: InputDecoration(
                labelText: t.foodSearchAdditives,
                prefixIcon: const Icon(Icons.search),
              ),
            ),
          ),
          const SliverToBoxAdapter(child: SizedBox(height: 18)),
          FutureBuilder<List<Map<String, dynamic>>>(
            future: _items,
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return SliverToBoxAdapter(
                  child: TextButton(
                    onPressed: () => setState(() => _items = _load()),
                    child: Text(t.foodAdditivesLoadError),
                  ),
                );
              }
              if (!snapshot.hasData) {
                return const SliverToBoxAdapter(child: Center(child: CircularProgressIndicator()));
              }
              final wordAndDigitFilter = RegExp(r'[^\p{L}\p{N}]', unicode: true);
              final compactQuery = _query.replaceAll(wordAndDigitFilter, '');
              final items = snapshot.data!.where((item) {
                if (_query.isEmpty) return true;
                final haystack = '${item['name']} ${item['code'] ?? ''} ${item['category']}'.toLowerCase();
                final compactHaystack = haystack.replaceAll(wordAndDigitFilter, '');
                return haystack.contains(_query) ||
                    (compactQuery.isNotEmpty && compactHaystack.contains(compactQuery));
              }).toList();
              if (items.isEmpty) return SliverToBoxAdapter(child: Text(t.foodNoMatchingAdditives));
              return SliverList.builder(
                itemCount: items.length,
                itemBuilder: (context, index) {
                  final item = items[index];
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Material(
                      color: gc.bgRaised,
                      borderRadius: BorderRadius.circular(20),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(20),
                        onTap: () => showAdditiveDetail(
                          context,
                          name: item['name'] as String,
                          code: item['code'] as String?,
                          category: item['category'] as String?,
                        ),
                        child: Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(18),
                          decoration: BoxDecoration(borderRadius: BorderRadius.circular(20)),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                item['name'] as String,
                                style: AppTheme.f(16, weight: FontWeight.w700, color: gc.text),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                [item['code'], item['category']].whereType<String>().join(' · '),
                                style: AppTheme.f(13, color: gc.textSecondary),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                },
              );
            },
          ),
          const SliverToBoxAdapter(child: SizedBox(height: 100)),
        ],
      ),
    );
  }
}
