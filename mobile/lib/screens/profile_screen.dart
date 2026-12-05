import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';

import '../app/app_shell.dart';
import '../app/desktop.dart';
import '../l10n/l10n.dart';
import '../models/profile.dart';
import '../services/food_library.dart';
import '../services/media_store.dart';
import '../state/fit_state.dart';
import '../theme/app_colors.dart';
import '../theme/app_theme.dart';
import '../widgets/entrance.dart';
import '../widgets/file_thumb.dart';
import '../widgets/food_medal_shelf.dart';
import '../widgets/glass.dart';
import '../models/food_contracts.dart';
import '../widgets/name_ticker.dart';
import '../widgets/photo_source_sheet.dart';
import '../widgets/profile_avatar.dart';
import '../widgets/ui_kit.dart';
import 'recap_screen.dart';
import 'settings_screen.dart';

const List<String> kProfileBadges = ['gold', 'blue', 'green'];

Color badgeColor(String id) => switch (id) {
  'blue' => const Color(0xFF4A9EEB),
  'green' => const Color(0xFF54B979),
  _ => const Color(0xFFE8B84B),
};

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> with SingleTickerProviderStateMixin {
  bool _busy = false;
  static const _reach = 210.0;
  final _scroll = ScrollController();
  final _pull = ValueNotifier<double>(0);
  late final AnimationController _back;
  double _from = 0;
  bool _armed = false;
  bool _opening = false;
  int _burst = 0;

  @override
  void initState() {
    super.initState();
    if (fit.nutritionBeta) FoodLibrary.load();
    _back = AnimationController(vsync: this, duration: const Duration(milliseconds: 320))
      ..addListener(() => _pull.value = _from * (1 - Curves.easeOutCubic.transform(_back.value)));
  }

  @override
  void dispose() {
    _back.dispose();
    _scroll.dispose();
    _pull.dispose();
    super.dispose();
  }

  void _move(PointerMoveEvent e) {
    if (_opening || !_scroll.hasClients) return;
    final dy = e.delta.dy;
    final atTop = _scroll.position.pixels <= 0.5;
    if (_pull.value <= 0 && !(atTop && dy > 0)) return;
    _back.stop();
    final drag = dy < 0 ? 0.8 : 0.66 * (1 - (_pull.value / (_reach * 1.45)).clamp(0.0, 0.88));
    _pull.value = (_pull.value + dy * drag).clamp(0.0, _reach * 1.3);
    if (_scroll.position.pixels != 0) _scroll.jumpTo(0);
    final armed = _pull.value >= _reach;
    if (armed != _armed) {
      _armed = armed;
      if (armed) {
        HapticFeedback.heavyImpact();
        _burst++;
      }
    }
  }

  Future<void> _release(PointerEvent _) async {
    if (_opening || _pull.value <= 0) return;
    if (_pull.value >= _reach) {
      _opening = true;
      _pull.value = 0;
      _armed = false;
      _opening = false;
      showProfileSheet(context);
      return;
    }
    _from = _pull.value;
    _armed = false;
    _back.forward(from: 0);
  }

  Future<void> _pickBanner() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final source = await pickPhotoSource(context);
      if (source == null) return;
      final shot = await ImagePicker().pickImage(
        source: source,
        maxWidth: 1600,
        maxHeight: 900,
        imageQuality: 82,
      );
      if (shot == null) return;
      fit.setProfileBanner(await shot.readAsBytes());
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not update the Passport cover. Please try again.')),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _snapshot() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final source = await pickPhotoSource(context);
      if (source == null) return;
      if (source == ImageSource.gallery) {
        final shots = await ImagePicker().pickMultiImage(maxWidth: 1440, maxHeight: 1920, imageQuality: 88);
        for (final shot in shots) {
          await fit.addMoment(shot.path);
        }
        return;
      }
      final shot = await ImagePicker().pickImage(
        source: source,
        maxWidth: 1440,
        maxHeight: 1920,
        imageQuality: 88,
      );
      if (shot == null) return;
      await fit.addMoment(shot.path);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not add this photo to Moments. Please try again.')),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final gc = context.gc;
    final top = MediaQuery.paddingOf(context).top;
    final scroll = RiseScope(
      id: 'profile',
      child: CustomScrollView(
        controller: _scroll,
        physics: const ClampingScrollPhysics(),
        slivers: [
          SliverPersistentHeader(
            pinned: true,
            delegate: _ProfileHeader(
              gc: gc,
              top: top,
              pull: _pull,
              reach: _reach,
              onBanner: _pickBanner,
              onEdit: () => showProfileSheet(context),
            ),
          ),
          SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SizedBox(height: 6),
                ListenableBuilder(
                  listenable: FoodRepository.instance,
                  builder: (context, _) => Rise(index: 0, child: _pills(gc)),
                ),
                Padding(
                  padding: DesktopScope.of(context)
                      ? const EdgeInsets.fromLTRB(32, 20, 32, 48)
                      : EdgeInsets.fromLTRB(
                          AppSpacing.gutter,
                          20,
                          AppSpacing.gutter,
                          AppShell.contentBottomInset(context),
                        ),
                  child: _boxes(
                    context,
                    children: [
                      Rise(
                        index: 1,
                        child: _box(
                          gc,
                          title: t.awardsTitle,
                          onMore: fit.goAwards,
                          child: const Padding(
                            padding: EdgeInsets.symmetric(vertical: 6),
                            child: FoodMedalShelf(size: 54),
                          ),
                        ),
                      ),
                      const SizedBox(height: AppSpacing.cardGap),
                      Rise(
                        index: 2,
                        child: _box(
                          gc,
                          title: t.foodPassport,
                          onMore: () => showProfileSheet(context),
                          moreLabel: t.editProfile,
                          child: ListenableBuilder(
                            listenable: FoodRepository.instance,
                            builder: (context, _) {
                              final allergies = FoodRepository.instance.allergies.items;
                              final acc = FoodRepository.instance.account;
                              final statusLine = acc.state == AccountState.signedOut
                                  ? t.foodPassportStatusSignedOut
                                  : acc.isGuest
                                  ? t.foodPassportStatusGuest
                                  : acc.state == AccountState.offline
                                  ? t.foodPassportStatusOffline
                                  : t.foodPassportStatusSynced(
                                      acc.email.isNotEmpty ? acc.email : '@${acc.handle}',
                                    );
                              final guardLine = allergies.isEmpty
                                  ? t.foodNoAllergensConfigured
                                  : t.foodActiveAllergenGuard(
                                      allergies.length,
                                      '${allergies.take(4).join(', ')}${allergies.length > 4 ? '…' : ''}',
                                    );
                              return Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    guardLine,
                                    style: AppTheme.body(13.5, weight: FontWeight.w600, color: gc.text, height: 1.4),
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    statusLine,
                                    style: AppTheme.caption(12.5, color: gc.textSecondary, height: 1.35),
                                  ),
                                ],
                              );
                            },
                          ),
                        ),
                      ),
                      const SizedBox(height: AppSpacing.cardGap),
                      Rise(
                        index: 3,
                        child: _box(
                          gc,
                          title: t.foodScanHistory,
                          onMore: fit.goScanHistory,
                          child: ListenableBuilder(
                            listenable: FoodRepository.instance,
                            builder: (context, _) {
                              final localCount = FoodRepository.instance.scans.length;
                              final serverTotal = FoodRepository.instance.serverTotalScans;
                              final text = serverTotal != null
                                  ? t.foodHistoryServerTotalSummary(serverTotal, localCount)
                                  : localCount == 0
                                  ? t.foodHistoryNoCachedScans
                                  : t.foodHistoryCachedOnlySummary(localCount);
                              return Text(
                                text,
                                style: AppTheme.body(13.5, color: gc.textSecondary, height: 1.45),
                              );
                            },
                          ),
                        ),
                      ),
                      const SizedBox(height: AppSpacing.cardGap),
                      Rise(
                        index: 4,
                        child: _box(
                          gc,
                          title: 'Moments',
                          onMore: fit.goMoments,
                          child: _photosTile(context, _photoCards(context, gc)),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
    return Listener(
      onPointerMove: _move,
      onPointerUp: _release,
      onPointerCancel: _release,
      child: AnimatedBuilder(
        animation: _pull,
        child: scroll,
        builder: (context, child) {
          final pull = _pull.value;
          final p = (pull / _reach).clamp(0.0, 1.0);
          final size = MediaQuery.sizeOf(context);
          return Stack(
            children: [
              Positioned.fill(
                child: p <= 0
                    ? const SizedBox.shrink()
                    : IgnorePointer(
                        child: Opacity(
                          opacity: Curves.easeIn.transform(((p - 0.15) / 0.85).clamp(0.0, 1.0)),
                          child: Transform.scale(
                            scale: 1.3 - 0.3 * Curves.easeOutCubic.transform(p),
                            child: NameTicker(
                              text: fit.displayName,
                              color: gc.text.withValues(alpha: 0.07),
                              rows: 0,
                            ),
                          ),
                        ),
                      ),
              ),
              Positioned.fill(
                child: Transform.translate(
                  offset: Offset(0, pull * 0.55),
                  child: Opacity(opacity: (1 - p).clamp(0.0, 1.0), child: child),
                ),
              ),
              if (p > 0) _traveller(gc, size, top, pull, p),
            ],
          );
        },
      ),
    );
  }

  Widget _photosTile(BuildContext context, Widget tile) =>
      DesktopScope.of(context) && fit.gamification && MediaQuery.sizeOf(context).width >= 1350
      ? FlowSlot(lift: 44, child: tile)
      : tile;

  Widget _boxes(BuildContext context, {required List<Widget> children}) {
    if (!DesktopScope.of(context)) {
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children);
    }
    return CardFlow(
      minColumn: 370,
      maxColumns: 2,
      gap: 30,
      children: [
        for (final c in children)
          if (c is! SizedBox) c,
      ],
    );
  }

  Widget _traveller(AppColors gc, Size size, double top, double pull, double p) {
    final big = 86 + (kRecapAvatar - 86) * Curves.easeInOutSine.transform(p);
    final center = Offset(size.width / 2, recapAvatarY(size));
    final ring = math.min(size.width / 2 - kRecapAvatar / 2 - 14, 120.0);
    const startAngle = math.pi * 0.82;
    final entry = center + Offset(math.cos(startAngle), math.sin(startAngle)) * ring;
    final start = Offset(20 + 43, top + 104 + 43 + pull * 0.55);
    const split = 0.3;
    final Offset spot;
    if (p < split) {
      spot = Offset.lerp(start, entry, Curves.easeIn.transform(p / split))!;
    } else {
      final v = (p - split) / (1 - split);
      final angle = startAngle - 1.05 * math.pi * Curves.easeInOutSine.transform(v);
      final shrink = Curves.easeInCubic.transform(((v - 0.35) / 0.65).clamp(0.0, 1.0));
      spot = center + Offset(math.cos(angle), math.sin(angle)) * ring * (1 - shrink);
    }
    final at = spot - Offset(big / 2, big / 2);
    final armed = pull >= _reach;
    final pop = armed ? 1.06 : 1.0;
    return Positioned.fill(
      child: IgnorePointer(
        child: Stack(
          children: [
            if (armed)
              Positioned(
                left: center.dx - (kRecapAvatar + 200) / 2,
                top: center.dy - (kRecapAvatar + 200) / 2,
                child: StoryRings(key: ValueKey(_burst), size: kRecapAvatar, color: Colors.white),
              ),
            Positioned(
              left: at.dx,
              top: at.dy,
              child: AnimatedScale(
                scale: pop,
                duration: const Duration(milliseconds: 260),
                curve: Curves.easeOutBack,
                child: ProfileAvatar(size: big),
              ),
            ),
            Positioned(
              left: 24,
              right: 24,
              top: center.dy + kRecapAvatar / 2 + 34,
              child: Opacity(
                opacity: ((p - 0.55) / 0.45).clamp(0.0, 1.0),
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 200),
                  child: Text(
                    armed ? 'Release to edit profile' : 'Pull to edit your profile',
                    key: ValueKey(armed),
                    textAlign: TextAlign.center,
                    style: AppTheme.f(15, weight: FontWeight.w800, color: armed ? gc.text : gc.textSecondary),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _year(AppColors gc) {
    final months = fit.sessionsByMonth;
    final peak = months.fold(1, math.max);
    final thisMonth = DateTime.now().month;
    final best = fit.bestMonthThisYear;
    final lifted = fit.liftedSpanOf(fit.volumeThisYearKg);

    return SizedBox(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: _yearStat(gc, '${fit.sessionsThisYear}', '', 'GROCERY TRIPS')),
              Expanded(
                child: _yearStat(
                  gc,
                  '${fit.sessionsThisYear == 0 ? 0 : fit.sessionsThisYear * 12}',
                  '',
                  'CLEAN ITEMS',
                ),
              ),
              Expanded(child: _yearStat(gc, '${fit.monthsTrainedThisYear}', '/12', 'ACTIVE MONTHS')),
            ],
          ),
          const SizedBox(height: 20),
          SizedBox(
            height: 58,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                for (var m = 1; m <= 12; m++) ...[
                  if (m > 1) const SizedBox(width: 5),
                  Expanded(
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: months[m - 1] > 0
                          ? () => fit.goHistory(month: DateTime(DateTime.now().year, m))
                          : null,
                      child: TweenAnimationBuilder<double>(
                        tween: Tween(begin: 0, end: months[m - 1] / peak),
                        duration: Duration(milliseconds: 650 + m * 35),
                        curve: Curves.easeOutCubic,
                        builder: (context, v, _) => Container(
                          height: 6 + 52 * v,
                          decoration: BoxDecoration(
                            color: m == thisMonth
                                ? gc.ember
                                : (months[m - 1] > 0 ? gc.textTertiary : gc.bgRaised2),
                            borderRadius: BorderRadius.circular(5),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 9),
          Row(
            children: [
              for (var m = 1; m <= 12; m++) ...[
                if (m > 1) const SizedBox(width: 5),
                Expanded(
                  child: Text(
                    t.monthInitial(m),
                    textAlign: TextAlign.center,
                    style: AppTheme.f(
                      9.5,
                      weight: FontWeight.w600,
                      color: m == thisMonth ? gc.text : gc.textTertiary,
                    ),
                  ),
                ),
              ],
            ],
          ),
          if (best > 0) ...[
            const SizedBox(height: 16),
            Row(
              children: [
                Text(
                  '${t.yearBestMonth} · ',
                  style: AppTheme.f(12, weight: FontWeight.w500, color: gc.textTertiary),
                ),
                Text(
                  t.monthName(best),
                  style: AppTheme.f(12, weight: FontWeight.w700, color: gc.textSecondary),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _yearStat(AppColors gc, String value, String unit, String label) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: AlignmentDirectional.centerStart,
          child: Ltr(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                RollIn(
                  value,
                  style: AppTheme.f(26, weight: FontWeight.w800, color: gc.text),
                ),
                if (unit.isNotEmpty)
                  Text(
                    unit,
                    style: AppTheme.f(12.5, weight: FontWeight.w600, color: gc.textSecondary),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 5),
        Text(
          label.toUpperCase(),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: AppTheme.f(9.5, weight: FontWeight.w600, color: gc.textTertiary, letterSpacing: 0.9),
        ),
      ],
    );
  }

  Widget _heading(AppColors gc, String title, {String? count, VoidCallback? onMore}) {
    final label = AppTheme.f(10.5, weight: FontWeight.w700, color: gc.textTertiary, letterSpacing: 1.4);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onMore,
      child: Padding(
        padding: const EdgeInsetsDirectional.only(start: 2),
        child: Row(
          children: [
            Text(title.toUpperCase(), style: label),
            if (count != null) ...[
              const SizedBox(width: 8),
              Text(count, style: label.copyWith(color: gc.textSecondary)),
            ],
            const Spacer(),
            if (onMore != null) _seeAll(gc, onMore),
          ],
        ),
      ),
    );
  }

  Widget _seeAll(AppColors gc, VoidCallback onTap, {String? label}) => Semantics(
    button: true,
    label: label ?? t.healthSeeAll,
    child: Pressable(
      onTap: onTap,
      scale: 0.94,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minWidth: AppSpacing.minTarget, minHeight: AppSpacing.minTarget),
        child: Align(
          alignment: AlignmentDirectional.centerEnd,
          widthFactor: 1.0,
          child: Container(
            constraints: const BoxConstraints(minHeight: 30),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
            decoration: BoxDecoration(color: gc.bgRaised2, borderRadius: BorderRadius.circular(15)),
            child: Text(
              label ?? t.healthSeeAll,
              style: AppTheme.f(12, weight: FontWeight.w700, color: gc.text),
            ),
          ),
        ),
      ),
    ),
  );

  Widget _box(
    AppColors gc, {
    required String title,
    String? count,
    VoidCallback? onMore,
    String? moreLabel,
    required Widget child,
  }) {
    final dark = gc.bg.computeLuminance() < 0.5;
    return Container(
      padding: const EdgeInsets.all(6),
      decoration: BoxDecoration(
        color: gc.bgRaised,
        borderRadius: BorderRadius.circular(28),
        border: Border.all(color: gc.text.withValues(alpha: 0.05)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(12, 14, 12, 12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(22),
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: dark
                    ? [Color.lerp(gc.bg, Colors.black, 0.5)!, Color.lerp(gc.bg, gc.bgRaised, 0.4)!]
                    : [gc.bgRaised2, gc.bg],
              ),
            ),
            child: child,
          ),
          Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(12, 4, 6, 2),
            child: LayoutBuilder(
              builder: (context, footerBox) {
                final textScale = MediaQuery.textScalerOf(context).scale(14) / 14.0;
                final stackFooter = footerBox.maxWidth < 280 && textScale > 1.35;
                final titleGroup = Row(
                  mainAxisSize: MainAxisSize.max,
                  children: [
                    Flexible(
                      child: Text(
                        title,
                        maxLines: stackFooter ? 2 : 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTheme.f(14.5, weight: FontWeight.w700, color: gc.text),
                      ),
                    ),
                    if (count != null) ...[
                      const SizedBox(width: 7),
                      Flexible(
                        child: Text(
                          count,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTheme.f(14, weight: FontWeight.w700, color: gc.textSecondary),
                        ),
                      ),
                    ],
                  ],
                );
                if (stackFooter) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      titleGroup,
                      if (onMore != null) ...[
                        const SizedBox(height: 4),
                        Align(
                          alignment: AlignmentDirectional.centerEnd,
                          child: _seeAll(gc, onMore, label: moreLabel),
                        ),
                      ],
                    ],
                  );
                }
                return ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: AppSpacing.minTarget),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Expanded(child: titleGroup),
                      if (onMore != null) ...[
                        const SizedBox(width: 8),
                        _seeAll(gc, onMore, label: moreLabel),
                      ],
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _pills(AppColors gc) {
    final account = FoodRepository.instance.account;
    final profileState = account.state == AccountState.signedOut
        ? t.foodPillSignedOut
        : account.isGuest
        ? t.foodPillGuest
        : account.state == AccountState.offline
        ? t.foodPillOffline
        : t.foodPillMember;
    final totalScans = FoodRepository.instance.serverTotalScans;
    final cachedScans = FoodRepository.instance.scans.length;
    final scanCountValue = totalScans != null ? '$totalScans' : '$cachedScans';
    final scanLabel = totalScans != null ? t.foodPillSaved : t.foodPillCached;
    final cells = [
      (PhosphorIconsRegular.scan, scanCountValue, scanLabel),
      (PhosphorIconsRegular.userCircle, profileState, t.foodPillAccount),
    ];
    return SingleChildScrollView(
      key: const PageStorageKey('h-profile_screen-561'),
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.gutter),
      child: Row(
        children: [
          for (var i = 0; i < cells.length; i++) ...[
            if (i > 0) const SizedBox(width: 8),
            ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 36),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
                decoration: BoxDecoration(color: gc.bgRaised, borderRadius: BorderRadius.circular(18)),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(cells[i].$1, size: 15, color: gc.text),
                    const SizedBox(width: 7),
                    Text(
                      cells[i].$2,
                      style: AppTheme.f(
                        13.5,
                        weight: FontWeight.w800,
                        color: gc.text,
                      ).copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
                    ),
                    if (cells[i].$3.isNotEmpty) ...[
                      const SizedBox(width: 5),
                      Text(
                        cells[i].$3,
                        style: AppTheme.f(13, weight: FontWeight.w500, color: gc.textSecondary),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  static const _turns = [-0.06, 0.045, -0.03, 0.055];

  Widget _photoCards(BuildContext context, AppColors gc) {
    return LayoutBuilder(
      builder: (context, outer) => _photoFan(gc, DesktopScope.of(context) && outer.maxWidth < 640),
    );
  }

  Widget _photoFan(AppColors gc, bool big) {
    final shots = fit.momentsNewest.take(4).map((m) => m.file).toList();
    final w = big ? 168.0 : 104.0, h = big ? 222.0 : 136.0;
    return Semantics(
      button: true,
      label: shots.isEmpty ? t.addPhoto : t.photosCard,
      child: Pressable(
        onTap: shots.isEmpty ? _snapshot : fit.goMoments,
        scale: 0.97,
        child: LayoutBuilder(
          builder: (context, box) {
            const n = 4;
            final step = math.min(w * 0.8, (box.maxWidth - w) / (n - 1));
            final pad = math.max(0.0, (box.maxWidth - w - step * (n - 1)) / 2);
            return ConstrainedBox(
              constraints: BoxConstraints(minHeight: h + 20),
              child: Stack(
                alignment: Alignment.center,
                clipBehavior: Clip.none,
                children: [
                  Positioned.fill(
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        for (var i = 0; i < n; i++)
                          Positioned(
                            left: pad + i * step,
                            top: i.isOdd ? 12 : 6,
                            width: w,
                            height: h,
                            child: Transform.rotate(
                              angle: _turns[i],
                              child: i < shots.length ? _shot(gc, shots[i]) : _ghost(gc),
                            ),
                          ),
                      ],
                    ),
                  ),
                  if (shots.isEmpty)
                    Center(
                      child: Container(
                        margin: const EdgeInsets.symmetric(horizontal: 12),
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                        decoration: BoxDecoration(
                          color: gc.bgRaised,
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(color: gc.border),
                          boxShadow: [
                            BoxShadow(color: Colors.black.withValues(alpha: 0.25), blurRadius: 14),
                          ],
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(PhosphorIconsRegular.camera, size: 16, color: gc.accent),
                                const SizedBox(width: 7),
                                Flexible(
                                  child: Text(
                                    t.addPhoto,
                                    textAlign: TextAlign.center,
                                    style: AppTheme.f(13.5, weight: FontWeight.w800, color: gc.text),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 3),
                            Text(
                              'Keep meal or package photos on this device',
                              textAlign: TextAlign.center,
                              style: AppTheme.caption(11.5, color: gc.textSecondary),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _frame(AppColors gc, Widget child) {
    final dark = gc.bg.computeLuminance() < 0.5;
    return Container(
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: dark ? gc.bgRaised2 : Colors.white,
        borderRadius: BorderRadius.circular(18),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: dark ? 0.4 : 0.12),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: ClipRRect(borderRadius: BorderRadius.circular(16), child: child),
    );
  }

  Widget _shot(AppColors gc, String file) => _frame(
    gc,
    FileThumb(
      MediaStore.pathFor(file) ?? '',
      width: double.infinity,
      height: double.infinity,
      errorBuilder: (_, _, _) => ColoredBox(color: gc.bgRaised2),
    ),
  );

  Widget _ghost(AppColors gc) => Opacity(opacity: 0.5, child: _frame(gc, ColoredBox(color: gc.bgRaised)));
}

class _GrabberPainter extends CustomPainter {
  const _GrabberPainter(this.t, this.color);

  final double t;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final mid = size.height / 2;
    final half = 16 - 4 * t;
    final lift = 5 * t;
    final path = Path()
      ..moveTo(size.width / 2 - half, mid - lift)
      ..lineTo(size.width / 2, mid + lift)
      ..lineTo(size.width / 2 + half, mid - lift);
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..color = color.withValues(alpha: 0.22 + 0.4 * t),
    );
  }

  @override
  bool shouldRepaint(_GrabberPainter old) => old.t != t || old.color != color;
}

class _ProfileHeader extends SliverPersistentHeaderDelegate {
  _ProfileHeader({
    required this.gc,
    required this.top,
    required this.pull,
    required this.reach,
    required this.onBanner,
    required this.onEdit,
  });

  final AppColors gc;
  final double top;
  final ValueNotifier<double> pull;
  final double reach;
  final VoidCallback onBanner;
  final VoidCallback onEdit;

  static const _bar = 60.0;
  static const _avatar = 86.0;

  double get _banner => top + 172;

  @override
  double get maxExtent => _banner + 82;

  @override
  double get minExtent => top + _bar;

  @override
  bool shouldRebuild(_ProfileHeader old) => true;

  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlapsContent) {
    final range = maxExtent - minExtent;
    final shrunk = range <= 0 ? 1.0 : (shrinkOffset / range).clamp(0.0, 1.0);
    final bytes = fit.profileBanner;
    final p = fit.profile;
    final bannerBottom = math.max(minExtent, _banner - shrinkOffset);
    // Fade expanded identity before body pills approach the pinned toolbar (UI-018).
    final fade = (1 - shrunk * 3.0).clamp(0.0, 1.0);
    final avatarTop = bannerBottom - _avatar + 18;
    final gone = ((shrunk - 0.35) / 0.45).clamp(0.0, 1.0);
    final bar = ((shrunk - 0.55) / 0.35).clamp(0.0, 1.0);

    return ClipRect(
      clipBehavior: shrunk > 0.01 ? Clip.hardEdge : Clip.none,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
        Positioned(
          left: 0,
          right: 0,
          top: 0,
          height: bannerBottom,
          child: ValueListenableBuilder<double>(
            valueListenable: pull,
            builder: (_, v, child) {
              final p = (v / reach).clamp(0.0, 1.0);
              if (p <= 0) return Opacity(opacity: 1 - gone, child: child);
              final sigma = 14 * p;
              final zoomed = Transform.scale(
                scale: 1 + 0.35 * p,
                alignment: Alignment.topCenter,
                child: child,
              );
              return Opacity(
                opacity: ((1 - gone) * (1 - p)).clamp(0.0, 1.0),
                child: blurEffects
                    ? ImageFiltered(
                        imageFilter: ui.ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
                        child: zoomed,
                      )
                    : zoomed,
              );
            },
            child: GestureDetector(
              onTap: onBanner,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  DecoratedBox(
                    decoration: BoxDecoration(
                      color: gc.bgRaised,
                      image: DecorationImage(
                        image: bytes == null ? kDefaultBanner : MemoryImage(bytes),
                        fit: BoxFit.cover,
                      ),
                    ),
                  ),
                  IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            Colors.black.withValues(alpha: 0.35),
                            Colors.black.withValues(alpha: 0),
                            gc.bg.withValues(alpha: 0.35 + 0.65 * shrunk),
                            gc.bg,
                          ],
                          stops: const [0, 0.3, 0.72, 1],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        if (bar > 0)
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            height: minExtent,
            child: IgnorePointer(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Opacity(
                    opacity: bar,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: gc.bg.withValues(alpha: 0.94),
                        border: Border(bottom: BorderSide(color: gc.border.withValues(alpha: 0.5))),
                      ),
                    ),
                  ),
                  Opacity(
                    opacity: bar,
                    child: EdgeBlur(height: minExtent, sigma: 12),
                  ),
                ],
              ),
            ),
          ),
        PositionedDirectional(
          top: top + 5,
          end: 12,
          child: _round(PhosphorIconsRegular.gearSix, fit.goPreferences, toolbarMode: bar > 0.5),
        ),
        Positioned(
          left: 0,
          right: 0,
          top: bannerBottom - 9,
          child: IgnorePointer(
            child: Opacity(
              opacity: fade,
              child: Center(
                child: ValueListenableBuilder<double>(
                  valueListenable: pull,
                  builder: (_, v, _) => CustomPaint(
                    size: const Size(44, 18),
                    painter: _GrabberPainter(
                      Curves.easeOutCubic.transform((v / 64).clamp(0.0, 1.0)),
                      gc.text,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        Positioned(
          left: 20,
          top: avatarTop,
          child: ValueListenableBuilder<double>(
            valueListenable: pull,
            builder: (_, v, child) => Opacity(opacity: v > 0 ? 0 : fade, child: child),
            child: const ProfileAvatar(size: _avatar),
          ),
        ),
        Positioned(
          right: 20,
          top: avatarTop + _avatar - 42,
          child: Opacity(
            opacity: fade,
            child: IgnorePointer(ignoring: fade < 0.5, child: _editPill()),
          ),
        ),
        Positioned(
          left: 20,
          right: 20,
          top: avatarTop + _avatar + 14,
          child: IgnorePointer(
            ignoring: fade < 0.2,
            child: Opacity(opacity: fade, child: _full(p)),
          ),
        ),
        Positioned(
          left: 72,
          right: 72,
          top: top + 6,
          height: 48,
          child: IgnorePointer(
            child: Opacity(
              opacity: bar,
              child: Transform.translate(
                offset: Offset(0, 8 * (1 - bar)),
                child: Center(child: _compact(p)),
              ),
            ),
          ),
        ),
      ],
      ),
    );
  }

  Widget _round(IconData icon, VoidCallback onTap, {required bool toolbarMode}) {
    final bg = toolbarMode ? gc.bgRaised : Colors.black.withValues(alpha: 0.48);
    final fg = toolbarMode ? gc.text : Colors.white;
    return Semantics(
      button: true,
      label: t.settings,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: SizedBox(
          width: AppSpacing.minTarget,
          height: AppSpacing.minTarget,
          child: Center(
            child: Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: bg,
                shape: BoxShape.circle,
                border: toolbarMode ? Border.all(color: gc.border) : null,
              ),
              child: Icon(icon, size: 18, color: fg),
            ),
          ),
        ),
      ),
    );
  }

  Widget _editPill() {
    return Semantics(
      button: true,
      label: t.editProfile,
      child: Pressable(
        onTap: onEdit,
        scale: 0.94,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: AppSpacing.minTarget, minWidth: AppSpacing.minTarget),
          child: Align(
            alignment: AlignmentDirectional.centerEnd,
            widthFactor: 1.0,
            child: Container(
              constraints: const BoxConstraints(minHeight: 30),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
              decoration: BoxDecoration(
                color: gc.bgRaised,
                borderRadius: BorderRadius.circular(15),
                border: Border.all(color: gc.border),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(PhosphorIconsRegular.pencilSimple, size: 12, color: gc.text),
                  const SizedBox(width: 5),
                  Text(
                    t.editProfile,
                    style: AppTheme.f(12, weight: FontWeight.w700, color: gc.text),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _compact(Profile p) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        ProfileAvatar(size: 24),
        const SizedBox(width: 8),
        Flexible(
          child: Text(
            fit.displayName,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTheme.f(15.5, weight: FontWeight.w800, color: gc.text, letterSpacing: -0.2),
          ),
        ),
        if (p.badge.isNotEmpty) ...[
          const SizedBox(width: 5),
          Icon(
            PhosphorIconsFill.star,
            size: 14,
            color: badgeColor(p.badge),
            textDirection: TextDirection.ltr,
          ),
        ],
      ],
    );
  }

  Widget _full(Profile p) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Flexible(
              child: Text(
                p.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTheme.f(24, weight: FontWeight.w800, color: gc.text, letterSpacing: -0.3),
              ),
            ),
            if (p.badge.isNotEmpty) ...[
              const SizedBox(width: 7),
              Icon(
                PhosphorIconsFill.star,
                size: 19,
                color: badgeColor(p.badge),
                textDirection: TextDirection.ltr,
              ),
            ],
          ],
        ),
        const SizedBox(height: 2),
        Text(
          '@${fit.profileHandle}',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: AppTheme.f(14, weight: FontWeight.w500, color: gc.textSecondary),
        ),
      ],
    );
  }
}
