import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';

import '../l10n/l10n.dart';
import '../services/media_store.dart';
import '../state/app_settings.dart';
import '../state/moments_store.dart';
import '../theme/app_colors.dart';
import '../theme/app_theme.dart';
import '../widgets/entrance.dart';
import '../widgets/sheet_page.dart';
import '../widgets/dialogs.dart';
import '../widgets/file_thumb.dart';
import '../widgets/photo_source_sheet.dart';
import '../widgets/ui_kit.dart';

import '../widgets/local_image.dart';
import '../models/food_contracts.dart';

class MomentsScreen extends StatefulWidget {
  const MomentsScreen({super.key});

  @override
  State<MomentsScreen> createState() => _MomentsScreenState();
}

class _MomentsScreenState extends State<MomentsScreen> {
  bool _busy = false;
  bool _grouped = false;

  @override
  void initState() {
    super.initState();
    momentsStore.ensureLoaded();
  }

  Future<void> _add() async {
    if (_busy) return;
    setState(() => _busy = true);
    final generation = FoodRepository.instance.accountGeneration;
    try {
      final source = await pickPhotoSource(context);
      if (source == null || !mounted || generation != FoodRepository.instance.accountGeneration) return;
      final res = await addMomentsFrom(source);
      if (!mounted) return;
      if (res.failed > 0) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              res.failed == 1
                  ? 'Could not import photo into Moments.'
                  : 'Could not import ${res.failed} photos into Moments.',
            ),
          ),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Could not open photo picker. Please try again.')));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _open(Moment moment) => openMoment(context, moment);

  void _press(Moment moment) {
    if (momentsStore.momentPicks.isEmpty) return _open(moment);
    momentsStore.toggleMomentPick(moment.file);
  }

  void _hold(Moment moment) {
    HapticFeedback.selectionClick();
    momentsStore.toggleMomentPick(moment.file);
  }

  Future<void> _removePicked() async {
    final selected = momentsStore.momentPicks.toList();
    final generation = FoodRepository.instance.accountGeneration;
    final n = selected.length;
    final ok = await askConfirm(
      context,
      title: n == 1 ? t.deletePhotoTitle : t.deletePhotosTitle(n),
      body: t.deletePhotoBody,
      confirmLabel: t.delete,
      danger: true,
    );
    if (ok && mounted && generation == FoodRepository.instance.accountGeneration) {
      final deletedOk = await momentsStore.deleteMoments(selected);
      if (!deletedOk && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Deleted photos could not be synced cleanly on this device.')),
        );
      }
    }
  }

  Widget _picked(AppColors gc, Moment moment, Widget child) {
    final on = momentsStore.momentPicks.contains(moment.file);
    if (momentsStore.momentPicks.isEmpty) return child;
    return Stack(
      fit: StackFit.expand,
      children: [
        AnimatedScale(
          scale: on ? 0.9 : 1,
          duration: const Duration(milliseconds: 160),
          curve: Curves.easeOut,
          child: child,
        ),
        Positioned(
          top: 8,
          right: 8,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            width: 22,
            height: 22,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: on ? gc.accent : Colors.black.withValues(alpha: 0.3),
              border: Border.all(color: Colors.white, width: 1.6),
            ),
            child: on ? Icon(PhosphorIconsBold.check, size: 12, color: gc.onAccent) : null,
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final gc = context.gc;
    return ListenableBuilder(
      listenable: momentsStore,
      builder: (context, _) {
        final shots = momentsStore.momentsNewest;
        final picks = momentsStore.momentPicks.length;
        final storeError = momentsStore.loadError ?? momentsStore.saveError;

        return RiseScope(
          id: 'moments',
          once: false,
          child: SheetPage(
            title: t.photosCard,
            eyebrow: picks > 0 ? t.photosSelected(picks) : t.profile,
            onBack: appSettings.backFromMoments,
            actions: picks > 0
                ? [
                    RoundAction(
                      onTap: _removePicked,
                      label: t.delete,
                      child: Icon(PhosphorIconsRegular.trash, size: 17, color: gc.danger),
                    ),
                    RoundAction(
                      onTap: momentsStore.clearMomentPicks,
                      label: t.cancel,
                      child: Icon(PhosphorIconsRegular.x, size: 17, color: gc.text),
                    ),
                  ]
                : [
                    RoundAction(
                      onTap: () => setState(() => _grouped = !_grouped),
                      label: t.photosCard,
                      child: Icon(
                        _grouped ? PhosphorIconsRegular.squaresFour : PhosphorIconsRegular.rows,
                        size: 17,
                        color: gc.text,
                      ),
                    ),
                    RoundAction(
                      onTap: _add,
                      label: t.snapNow,
                      child: Icon(PhosphorIconsRegular.camera, size: 17, color: gc.text),
                    ),
                  ],
            slivers: [
              if (storeError != null)
                SliverToBoxAdapter(
                  child: Container(
                    margin: const EdgeInsets.only(bottom: 14),
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    decoration: BoxDecoration(
                      color: gc.bgRaised,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: gc.danger.withValues(alpha: 0.4)),
                    ),
                    child: Row(
                      children: [
                        Icon(PhosphorIconsRegular.warningCircle, size: 18, color: gc.danger),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            storeError,
                            style: AppTheme.f(12.5, weight: FontWeight.w600, color: gc.textSecondary),
                          ),
                        ),
                        TextButton(
                          onPressed: () => momentsStore.ensureLoaded(forceRetry: true),
                          child: Text(
                            'Retry',
                            style: AppTheme.f(12.5, weight: FontWeight.w700, color: gc.accent),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              if (momentsStore.hasLegacyMomentsToAdopt)
                SliverToBoxAdapter(
                  child: Container(
                    margin: const EdgeInsets.only(bottom: 14),
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                    decoration: BoxDecoration(
                      color: gc.bgRaised,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: gc.accent.withValues(alpha: 0.4)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Found ${momentsStore.legacyAdoptionCount} saved photo moment${momentsStore.legacyAdoptionCount == 1 ? '' : 's'} from an earlier version.',
                          style: AppTheme.f(13, weight: FontWeight.w700, color: gc.text),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Keep previous photos private by explicitly adopting them into this account or dismissing this prompt.',
                          style: AppTheme.f(12, color: gc.textSecondary, height: 1.35),
                        ),
                        const SizedBox(height: 10),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            TextButton(
                              onPressed: () => momentsStore.dismissLegacyMomentsPrompt(),
                              child: const Text('Not Now'),
                            ),
                            const SizedBox(width: 8),
                            FilledButton(
                              onPressed: () => momentsStore.adoptLegacyMomentsForCurrentOwner(),
                              child: const Text('Adopt to Account'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              if (shots.isEmpty)
                SliverToBoxAdapter(child: Rise(index: 0, child: _empty(gc)))
              else ...[
                SliverToBoxAdapter(child: Rise(index: 0, child: _stats(gc, shots))),
                const SliverToBoxAdapter(child: SizedBox(height: 22)),
                if (_grouped) ..._byDate(gc, shots) else _plainGrid(gc, shots),
              ],
            ],
          ),
        );
      },
    );
  }

  Widget _stats(AppColors gc, List<Moment> shots) {
    final now = DateTime.now();
    final month = shots.where((m) => m.date.year == now.year && m.date.month == now.month).length;
    final days = {for (final m in shots) DateTime(m.date.year, m.date.month, m.date.day)}.length;
    Widget cell(String value, String label) => Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          RollIn(
            value,
            style: AppTheme.f(26, weight: FontWeight.w800, color: gc.text, height: 1.05),
          ),
          const SizedBox(height: 5),
          Text(
            label.toUpperCase(),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: AppTheme.f(
              10.5,
              weight: FontWeight.w700,
              color: gc.textSecondary,
              letterSpacing: 1.0,
              height: 1.25,
            ),
          ),
        ],
      ),
    );
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 16),
      decoration: BoxDecoration(color: gc.bgRaised, borderRadius: BorderRadius.circular(24)),
      child: Row(
        children: [
          cell('${shots.length}', t.photosCard),
          cell('$month', t.momentsThisMonth),
          cell('$days', t.momentsDays),
        ],
      ),
    );
  }

  Widget _plainGrid(AppColors gc, List<Moment> shots) {
    return SliverGrid.builder(
      itemCount: shots.length,
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 3,
        mainAxisSpacing: 8,
        crossAxisSpacing: 8,
        childAspectRatio: 0.74,
      ),
      itemBuilder: (_, i) => _tile(gc, shots[i]),
    );
  }

  String _bucket(DateTime d) {
    final now = DateTime.now();
    final day = DateTime(d.year, d.month, d.day);
    final today = DateTime(now.year, now.month, now.day);
    final days = today.difference(day).inDays;
    if (days <= 0) return titleCase(t.today);
    if (days < 7) return titleCase(t.thisWeek);
    if (d.year == now.year) return t.monthName(d.month);
    return '${t.monthName(d.month)} ${d.year}';
  }

  List<Widget> _byDate(AppColors gc, List<Moment> shots) {
    final groups = <String, List<Moment>>{};
    for (final m in shots) {
      groups.putIfAbsent(_bucket(m.date), () => []).add(m);
    }
    return [
      for (final entry in groups.entries) ...[
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(2, 6, 0, 12),
            child: Text(entry.key, style: AppTheme.f(16, color: gc.text)),
          ),
        ),
        SliverGrid.builder(
          itemCount: entry.value.length,
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 3,
            mainAxisSpacing: 10,
            crossAxisSpacing: 10,
          ),
          itemBuilder: (_, i) => _square(gc, entry.value[i]),
        ),
        const SliverToBoxAdapter(child: SizedBox(height: 24)),
      ],
    ];
  }

  Widget _square(AppColors gc, Moment moment) {
    final path = MediaStore.pathFor(moment.file) ?? '';
    return GestureDetector(
      onTap: () => _press(moment),
      onLongPress: () => _hold(moment),
      child: _picked(
        gc,
        moment,
        ClipRRect(
          borderRadius: BorderRadius.circular(20),
          child: Hero(
            tag: moment.file,
            flightShuttleBuilder: _photoFlight(path),
            child: FileThumb(path, errorBuilder: (_, _, _) => ColoredBox(color: gc.bgRaised2)),
          ),
        ),
      ),
    );
  }

  Widget _empty(AppColors gc) {
    return Padding(
      padding: const EdgeInsets.only(top: 48),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(PhosphorIconsRegular.camera, size: 36, color: gc.textSecondary),
          const SizedBox(height: 14),
          Text(
            t.momentsEmptyTitle,
            style: AppTheme.f(16, weight: FontWeight.w700, color: gc.text),
          ),
          const SizedBox(height: 6),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 32),
            child: Text(
              t.momentsEmptyHint,
              textAlign: TextAlign.center,
              style: AppTheme.body(13.5, weight: FontWeight.w500, color: gc.textSecondary, height: 1.45),
            ),
          ),
          const SizedBox(height: 18),
          GhostButton(label: t.snapNow, icon: PhosphorIconsRegular.camera, onTap: _add),
        ],
      ),
    );
  }

  Widget _tile(AppColors gc, Moment moment) {
    final path = MediaStore.pathFor(moment.file) ?? '';
    return GestureDetector(
      onTap: () => _press(moment),
      onLongPress: () => _hold(moment),
      child: _picked(
        gc,
        moment,
        ClipRRect(
          borderRadius: BorderRadius.circular(14),
          child: Stack(
            fit: StackFit.expand,
            children: [
              Hero(
                tag: moment.file,
                flightShuttleBuilder: _photoFlight(path),
                child: FileThumb(
                  path,
                  errorBuilder: (_, _, _) => ColoredBox(
                    color: gc.bgRaised2,
                    child: Center(
                      child: Icon(PhosphorIconsRegular.imageBroken, size: 22, color: gc.textTertiary),
                    ),
                  ),
                ),
              ),
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: Container(
                  padding: const EdgeInsets.symmetric(vertical: 5),
                  color: Colors.black.withValues(alpha: 0.45),
                  child: Text(
                    t.shortDate(moment.date),
                    textAlign: TextAlign.center,
                    style: AppTheme.f(10.5, weight: FontWeight.w600, color: Colors.white),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

Future<({int added, int failed})> addMomentsFrom(ImageSource source, {DateTime? date}) async {
  final generation = FoodRepository.instance.accountGeneration;
  var added = 0;
  var failed = 0;
  try {
    if (source == ImageSource.gallery) {
      final shots = await ImagePicker().pickMultiImage(maxWidth: 1440, maxHeight: 1920, imageQuality: 88);
      for (final shot in shots) {
        if (generation != FoodRepository.instance.accountGeneration) break;
        if (await momentsStore.addMoment(shot.path, date: date)) {
          added++;
        } else {
          failed++;
        }
      }
      return (added: added, failed: failed);
    }
    final shot = await ImagePicker().pickImage(
      source: source,
      maxWidth: 1440,
      maxHeight: 1920,
      imageQuality: 88,
    );
    if (shot == null || generation != FoodRepository.instance.accountGeneration) {
      return (added: 0, failed: 0);
    }
    if (await momentsStore.addMoment(shot.path, date: date)) {
      added++;
    } else {
      failed++;
    }
  } catch (_) {
    failed++;
  }
  return (added: added, failed: failed);
}

HeroFlightShuttleBuilder _photoFlight(String path) =>
    (_, animation, _, _, _) => AnimatedBuilder(
      animation: animation,
      builder: (_, _) => ClipRRect(
        borderRadius: BorderRadius.circular(ui.lerpDouble(18, 22, animation.value)!),
        child: SizedBox.expand(
          child: Image(image: localImage(path), fit: BoxFit.cover, gaplessPlayback: true),
        ),
      ),
    );

Future<void> openMoment(BuildContext context, Moment moment) async {
  final path = MediaStore.pathFor(moment.file) ?? '';
  if (path.isEmpty) return;
  try {
    await precacheImage(localImage(path), context);
  } catch (_) {}
  if (!context.mounted) return;
  await Navigator.of(context).push(
    PageRouteBuilder<void>(
      opaque: false,
      barrierColor: Colors.transparent,
      transitionDuration: const Duration(milliseconds: 280),
      reverseTransitionDuration: const Duration(milliseconds: 220),
      pageBuilder: (_, animation, _) => _PhotoView(moment: moment, path: path, animation: animation),
    ),
  );
}

class _PhotoView extends StatelessWidget {
  const _PhotoView({required this.moment, required this.path, required this.animation});

  final Moment moment;
  final String path;
  final Animation<double> animation;

  @override
  Widget build(BuildContext context) {
    final gc = context.gc;
    return AnimatedBuilder(
      animation: animation,
      builder: (context, _) {
        final v = Curves.easeOutCubic.transform(animation.value);
        return Material(
          type: MaterialType.transparency,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => Navigator.of(context).pop(),
            child: Stack(
              children: [
                Positioned.fill(
                  child: BackdropFilter(
                    filter: ui.ImageFilter.blur(sigmaX: 20 * v, sigmaY: 20 * v),
                    child: ColoredBox(color: gc.pageBg.withValues(alpha: 0.62 * v)),
                  ),
                ),
                Center(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(24, 86, 24, 36),
                    child: Hero(
                      tag: moment.file,
                      flightShuttleBuilder: _photoFlight(path),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(22),
                        child: Image(image: localImage(path), fit: BoxFit.contain),
                      ),
                    ),
                  ),
                ),
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 54,
                  child: Opacity(
                    opacity: v,
                    child: Text(
                      t.fullDate(moment.date),
                      textAlign: TextAlign.center,
                      style: AppTheme.f(13, weight: FontWeight.w600, color: gc.textSecondary),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
