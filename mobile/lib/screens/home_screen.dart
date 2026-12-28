import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';

import '../app/app_shell.dart';
import '../app/desktop.dart';
import '../l10n/l10n.dart';
import '../state/app_settings.dart';
import '../theme/app_colors.dart';
import '../theme/app_theme.dart';
import '../widgets/entrance.dart';
import '../widgets/home_folder.dart';
import '../models/food_contracts.dart';
import '../widgets/scroll_away.dart';
import '../widgets/ui_kit.dart';
import 'scanner_sheet.dart';
import 'barcode_lookup_sheet.dart';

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
          padding: EdgeInsets.fromLTRB(
            AppSpacing.gutter,
            14,
            AppSpacing.gutter,
            AppShell.contentBottomInset(context),
          ),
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
                  detail: FoodRepository.instance.account.isLocalOnly
                      ? (FoodRepository.instance.visibleTotalScans == 0
                            ? 'No saved scans yet'
                            : '${FoodRepository.instance.visibleTotalScans} saved locally')
                      : FoodRepository.instance.serverTotalScans != null
                      ? (FoodRepository.instance.visibleTotalScans == 0
                            ? 'No saved scans yet'
                            : '${FoodRepository.instance.visibleTotalScans} ${FoodRepository.instance.visibleTotalScans == 1 ? 'saved product' : 'saved products'}')
                      : (FoodRepository.instance.scans.isEmpty
                            ? 'Open to sync scan history'
                            : '${FoodRepository.instance.scans.length} cached locally · Open to sync'),
                  peek: const Icon(PhosphorIconsRegular.clockCounterClockwise),
                  onTap: appSettings.goScanHistory,
                ),
                const SizedBox(height: 14),
                HomeFolder(
                  title: t.foodAdditives,
                  detail: 'Search ingredient names and label codes',
                  peek: const Icon(PhosphorIconsRegular.leaf),
                  onTap: appSettings.goAdditives,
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
                style: AppTheme.label(10.5, color: gc.textSecondary, letterSpacing: 1.4),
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
          onTap: appSettings.goScanHistory,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minWidth: AppSpacing.minTarget, minHeight: AppSpacing.minTarget),
            child: Center(
              child: ListenableBuilder(
                listenable: FoodRepository.instance,
                builder: (context, _) => Semantics(
                  button: true,
                  label:
                      '${FoodRepository.instance.visibleTotalScans} saved food scans',
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 9),
                    decoration: BoxDecoration(
                      color: gc.bgRaised,
                      borderRadius: BorderRadius.circular(100),
                      border: Border.all(color: gc.border),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(PhosphorIconsRegular.scan, size: 15, color: gc.accent),
                        const SizedBox(width: 6),
                        Text(
                          '${FoodRepository.instance.visibleTotalScans}',
                          style: AppTheme.f(14, weight: FontWeight.w800, color: gc.text),
                        ),
                      ],
                    ),
                  ),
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
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 30),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  titleCase(title),
                  style: AppTheme.label(13, color: gc.textSecondary, letterSpacing: 0),
                ),
              ),
              if (onMore != null) ...[
                const SizedBox(width: 8),
                Container(
                  constraints: const BoxConstraints(minHeight: 28),
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: gc.bgRaised, borderRadius: BorderRadius.circular(14)),
                  child: Text(
                    t.healthSeeAll,
                    style: AppTheme.f(12, weight: FontWeight.w700, color: gc.text),
                  ),
                ),
              ],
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
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              label,
                              style: AppTheme.label(
                                10.5,
                                color: gc.textSecondary,
                                letterSpacing: 1.4,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              title,
                              maxLines: 3,
                              overflow: TextOverflow.ellipsis,
                              style: AppTheme.title(28, color: gc.text, height: 1.12),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 14),
                      SizedBox(
                        width: 64,
                        height: 64,
                        child: Image.asset('assets/img/eatinformed_logo.png', color: gc.text, fit: BoxFit.contain),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Text(
                    subtitle,
                    maxLines: 4,
                    overflow: TextOverflow.ellipsis,
                    style: AppTheme.body(13.5, weight: FontWeight.w500, color: gc.textSecondary),
                  ),
                  const SizedBox(height: 18),
                  PrimaryButton(
                    label: t.foodScanLabel.toUpperCase(),
                    iconData: PhosphorIconsBold.scan,
                    height: AppSpacing.buttonMinHeight,
                    onTap: () => showScannerSheet(context),
                  ),
                  const SizedBox(height: 8),
                  Center(
                    child: TextButton.icon(
                      onPressed: () => showBarcodeLookup(context),
                      icon: const Icon(PhosphorIconsRegular.barcode, size: 17),
                      label: const Text('Look up a barcode'),
                    ),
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
