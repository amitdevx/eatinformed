import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';

import '../app/desktop.dart';
import '../l10n/l10n.dart';
import '../state/fit_state.dart';
import '../theme/app_colors.dart';
import '../theme/app_theme.dart';
import '../widgets/entrance.dart';
import '../widgets/home_folder.dart';
import '../models/food_contracts.dart';
import '../widgets/scroll_away.dart';
import '../widgets/ui_kit.dart';
import 'scanner_sheet.dart';

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final gc = context.gc;
    if (DesktopScope.of(context)) return _desktop(context, gc);

    return RiseScope(
      id: 'home',
      child: SafeArea(
        bottom: false,
        child: SingleChildScrollView(
          key: const PageStorageKey('home'),
          clipBehavior: Clip.none,
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 116),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: riseAll([
              _topBar(gc),
              const SizedBox(height: 20),
              ScrollAway(radius: 26, child: _hero(context, gc)),
              const SizedBox(height: 14),
              ..._homeBlocks(context, gc),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _desktop(BuildContext context, AppColors gc) {
    final tiles = <Widget>[_hero(context, gc), ..._homeBlocks(context, gc)];
    final risen = riseAll(tiles, from: 1);
    return RiseScope(
      id: 'home',
      child: SingleChildScrollView(
        key: const PageStorageKey('home'),
        clipBehavior: Clip.none,
        padding: const EdgeInsets.fromLTRB(32, 30, 32, 48),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Rise(index: 0, child: _topBar(gc)),
            const SizedBox(height: 26),
            CardFlow(
              minColumn: 340,
              gap: 22,
              children: [for (var i = 0; i < risen.length; i++) FlowSlot(child: risen[i])],
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _homeBlocks(BuildContext context, AppColors gc) {
    final blocks = _blockMap(context, gc);
    final out = <Widget>[];
    out.addAll(blocks['folders'] ?? const <Widget>[]);
    return out;
  }

  Map<String, List<Widget>> _blockMap(BuildContext context, AppColors gc) {
    return <String, List<Widget>>{
      'folders': [
        _section(
          gc,
          'Explore EatInformed',
          null,
          ListenableBuilder(
            listenable: FoodRepository.instance,
            builder: (context, _) => Column(
              children: [
                HomeFolder(
                  title: t.foodScanHistory,
                  detail: FoodRepository.instance.serverTotalScans != null
                      ? (FoodRepository.instance.serverTotalScans == 0
                            ? 'No saved scans yet'
                            : '${FoodRepository.instance.serverTotalScans} ${FoodRepository.instance.serverTotalScans == 1 ? 'saved product' : 'saved products'}')
                      : (FoodRepository.instance.scans.isEmpty
                            ? 'Open to sync scan history'
                            : '${FoodRepository.instance.scans.length} cached locally · Open to sync'),
                  peek: const Align(
                    alignment: Alignment.topCenter,
                    child: Padding(
                      padding: EdgeInsets.only(top: 10),
                      child: Icon(PhosphorIconsRegular.clockCounterClockwise),
                    ),
                  ),
                  onTap: fit.goScanHistory,
                ),
                const SizedBox(height: 14),
                HomeFolder(
                  title: t.foodAdditives,
                  detail: 'Search ingredient names and label codes',
                  peek: const Align(
                    alignment: Alignment.topCenter,
                    child: Padding(padding: EdgeInsets.only(top: 10), child: Icon(PhosphorIconsRegular.leaf)),
                  ),
                  onTap: fit.goAdditives,
                ),
              ],
            ),
          ),
        ),
      ],
    };
  }

  Widget _away(Widget child, {double dim = 0.45}) => ScrollAway(radius: 22, dim: dim, child: child);

  Widget _section(AppColors gc, String title, VoidCallback? onMore, Widget child) => _away(
    Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _heading(gc, title, onMore: onMore),
        const SizedBox(height: 14),
        child,
      ],
    ),
    dim: 0,
  );

  Widget _topBar(AppColors gc) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                t.today.toUpperCase(),
                style: AppTheme.f(10.5, weight: FontWeight.w700, color: gc.textTertiary, letterSpacing: 1.4),
              ),
              const SizedBox(height: 3),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: AlignmentDirectional.centerStart,
                child: Text(
                  t.longDate(DateTime.now()),
                  maxLines: 1,
                  style: AppTheme.f(
                    30,
                    weight: FontWeight.w800,
                    color: gc.text,
                    letterSpacing: -0.8,
                    height: 1.1,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 12),
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: fit.goScanHistory,
          child: ListenableBuilder(
            listenable: FoodRepository.instance,
            builder: (context, _) => Semantics(
              label:
                  '${FoodRepository.instance.serverTotalScans ?? FoodRepository.instance.scans.length} saved food scans',
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 9),
                decoration: BoxDecoration(color: gc.bgRaised, borderRadius: BorderRadius.circular(100)),
                child: Row(
                  children: [
                    Icon(PhosphorIconsRegular.scan, size: 15, color: gc.accent),
                    const SizedBox(width: 6),
                    Text(
                      '${FoodRepository.instance.serverTotalScans ?? FoodRepository.instance.scans.length}',
                      style: AppTheme.f(14, weight: FontWeight.w800, color: gc.text),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _heading(AppColors gc, String title, {VoidCallback? onMore}) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onMore,
      child: Padding(
        padding: const EdgeInsetsDirectional.only(start: 4),
        child: SizedBox(
          height: 30,
          child: Row(
            children: [
              Text(
                titleCase(title),
                style: AppTheme.f(13, weight: FontWeight.w700, color: gc.textTertiary, letterSpacing: 0),
              ),
              const Spacer(),
              if (onMore != null)
                Container(
                  height: 28,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: gc.bgRaised, borderRadius: BorderRadius.circular(14)),
                  child: Text(
                    t.healthSeeAll,
                    style: AppTheme.f(12, weight: FontWeight.w700, color: gc.text),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _hero(BuildContext context, AppColors gc) {
    const label = 'EATINFORMED';
    final title = t.foodKnowYourFood;
    const subtitle =
        'Scan food packages, detect declared allergens and additives, and inspect ingredient labels.';

    return ClipRRect(
      borderRadius: BorderRadius.circular(26),
      child: Container(
        decoration: BoxDecoration(color: gc.bgRaised, borderRadius: BorderRadius.circular(26)),
        child: Stack(
          children: [
            Positioned(
              left: -52,
              top: 34,
              child: Container(
                width: 176,
                height: 176,
                decoration: BoxDecoration(color: gc.accentSoft, shape: BoxShape.circle),
              ),
            ),
            Positioned(
              left: 150,
              top: -44,
              child: Container(
                width: 92,
                height: 92,
                decoration: BoxDecoration(color: gc.emberSoft, shape: BoxShape.circle),
              ),
            ),
            Positioned(
              right: 14,
              top: 16,
              width: 72,
              height: 72,
              child: Opacity(
                opacity: 0.6,
                child: Image.asset('assets/img/eatinformed_logo.png', fit: BoxFit.contain),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 22, 22, 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(
                        label,
                        style: AppTheme.f(
                          10.5,
                          weight: FontWeight.w700,
                          color: gc.textTertiary,
                          letterSpacing: 1.4,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 9),
                  Padding(
                    padding: const EdgeInsets.only(right: 96),
                    child: Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: AppTheme.f(30, weight: FontWeight.w800, color: gc.text, height: 1.1),
                    ),
                  ),
                  const SizedBox(height: 7),
                  Row(
                    children: [
                      const Flexible(
                        child: Text(
                          subtitle,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  Row(
                    children: [
                      Expanded(
                        child: PrimaryButton(
                          label: t.foodScanLabel.toUpperCase(),
                          iconData: PhosphorIconsBold.scan,
                          height: 52,
                          onTap: () => showScannerSheet(context),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
