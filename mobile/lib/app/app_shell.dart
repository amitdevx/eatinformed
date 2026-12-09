import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';

import '../l10n/l10n.dart';
import '../models/food_contracts.dart';
import '../screens/about_screen.dart';
import '../screens/additives_screen.dart';
import '../screens/food_achievements_screen.dart';
import '../screens/scan_history_screen.dart';
import '../screens/home_screen.dart';
import '../screens/moments_screen.dart';
import '../screens/onboarding_screen.dart';
import '../screens/profile_screen.dart';
import '../screens/settings_screen.dart';
import '../screens/scanner_sheet.dart';
import '../services/auto_backup.dart';
import '../services/device_kind.dart';
import '../services/launcher_route.dart';
import '../services/server/server_link.dart';
import '../state/app_settings.dart';
import '../theme/app_colors.dart';
import '../theme/app_theme.dart';
import '../widgets/app_background.dart';
import '../widgets/dialogs.dart';
import '../widgets/glass.dart';
import '../widgets/liquid_notch.dart';
import '../widgets/ui_kit.dart';
import 'desktop.dart';
import 'onboarding_gate.dart';

class AppShell extends StatefulWidget {
  const AppShell({super.key, this.onFirstFrameReady, this.startupRevealedListenable});

  final VoidCallback? onFirstFrameReady;
  final ValueNotifier<bool>? startupRevealedListenable;

  /// Shared bottom content inset accounting for navigation bar and safe area (UI-048).
  static double contentBottomInset(BuildContext context, {bool withNav = true}) {
    final viewPaddingBottom = MediaQuery.viewPaddingOf(context).bottom;
    final wide = DesktopScope.wideFor(MediaQuery.sizeOf(context).width);
    final keyboardOpen = MediaQuery.viewInsetsOf(context).bottom >= 60;
    if (!withNav || !appSettings.showNav || wide || keyboardOpen) {
      return 32.0 + viewPaddingBottom;
    }
    return _NavBarState.height + 36.0 + viewPaddingBottom;
  }

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> with WidgetsBindingObserver, SingleTickerProviderStateMixin {
  // AppShell only owns the Home global collapsing title; SheetPage routes own their own header (UI-008/009).
  static const _blurTop = {'home'};

  String _lastRoute = appSettings.route;
  int _lastDepth = appSettings.routeDepth;
  bool _sideways = false;
  bool _forward = true;
  late final AnimationController _collapse;
  bool _collapsed = false;
  final _snap = SnapshotController();
  final _appKey = GlobalKey();
  ui.Image? _blurred;
  bool _blurQueued = false;
  bool _firstFrameReported = false;
  String? _pendingOpenRoute;
  late (String, AccountState, bool, bool) _gateKey;

  static const _mainRoutes = ['home', 'history', 'additives', 'passport'];
  String? _swipeRoute;
  double _swipeDistance = 0;

  bool _canSwipeMainContent(BuildContext context) {
    final focused = FocusManager.instance.primaryFocus?.context;
    return _isStartupRevealed &&
        appSettings.routeDepth == 0 &&
        ModalRoute.isCurrentOf(context) == true &&
        glassShown.value == 0 &&
        MediaQuery.viewInsetsOf(context).bottom == 0 &&
        focused?.findAncestorWidgetOfExactType<EditableText>() == null;
  }

  Widget _mainContent(BuildContext context, String route) {
    final screen = _animatedScreen();
    if (!_mainRoutes.contains(route) || appSettings.routeDepth != 0) return screen;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      excludeFromSemantics: true,
      dragStartBehavior: DragStartBehavior.down,
      onHorizontalDragStart: (_) {
        _swipeRoute = _canSwipeMainContent(context) ? route : null;
        _swipeDistance = 0;
      },
      onHorizontalDragUpdate: (details) => _swipeDistance += details.primaryDelta ?? 0,
      onHorizontalDragCancel: () => _swipeRoute = null,
      onHorizontalDragEnd: (_) {
        final origin = _swipeRoute;
        _swipeRoute = null;
        if (origin != appSettings.route || _swipeDistance.abs() < 55 || !_canSwipeMainContent(context)) {
          return;
        }
        final forwards = (_swipeDistance < 0) == (Directionality.of(context) == TextDirection.ltr);
        final next = _mainRoutes.indexOf(route) + (forwards ? 1 : -1);
        if (next >= 0 && next < _mainRoutes.length) {
          [appSettings.goHome, appSettings.goScanHistory, appSettings.goAdditives, appSettings.goPassport][next]();
        }
      },
      child: screen,
    );
  }

  bool get _isStartupRevealed => widget.startupRevealedListenable?.value ?? true;

  (String, AccountState, bool, bool) _computeGateKey() {
    final acc = FoodRepository.instance.account;
    return (acc.uid, acc.state, FoodRepository.instance.isCurrentAccountOnboarded, appSettings.onboarded);
  }

  @override
  void initState() {
    super.initState();
    _gateKey = _computeGateKey();
    _collapse = AnimationController(vsync: this, duration: const Duration(milliseconds: 520));
    WidgetsBinding.instance.addObserver(this);
    widget.startupRevealedListenable?.addListener(_onStartupRevealedChanged);
    glassOpen.addListener(_syncSnap);
    glassShown.addListener(_syncSnap);
    sheetRecede.addListener(_syncBlurSnap);
    appSettings.navRevision.addListener(_onNavOrVisualChanged);
    appSettings.visualRevision.addListener(_onNavOrVisualChanged);
    appSettings.addListener(_onSettingsGateCheck);
    FoodRepository.instance.addListener(_onRepoGateCheck);
    FoodRepository.instance.milestoneUnlockNotifier.addListener(_onMilestoneUnlocked);
    LauncherRoute.listenOpen(_openFromWidget);
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      if (widget.onFirstFrameReady != null) {
        // Schedule a confirming post-frame pass so AppShell's built destination
        // completes layout/paint/composite before removing the cover (LA-06).
        SchedulerBinding.instance.scheduleFrame();
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          if (!_firstFrameReported) {
            _firstFrameReported = true;
            widget.onFirstFrameReady?.call();
          }
        });
      }
      final open = await LauncherRoute.takeOpen();
      if (!mounted) return;
      if (open == 'scan' || open == 'play') _openFromWidget(open!);
      if (mounted && _isStartupRevealed) {
        await appSettings.readDisplay();
        if (mounted) await _offerLiteMode();
      }
    });
  }

  void _onStartupRevealedChanged() {
    if (!mounted || !_isStartupRevealed) return;
    final queued = _pendingOpenRoute;
    if (queued != null) {
      _pendingOpenRoute = null;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _openFromWidget(queued);
      });
    }
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      await appSettings.readDisplay();
      if (mounted) await _offerLiteMode();
    });
  }

  void _onMilestoneUnlocked() {
    final milestone = FoodRepository.instance.milestoneUnlockNotifier.value;
    if (milestone == null || !mounted || !appSettings.onboarded) return;
    FoodRepository.instance.milestoneUnlockNotifier.value = null;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      showNotchToast(
        context,
        'Unlocked: ${milestone.localizedTitle(t)}',
        subtitle: milestone.localizedDescription(t),
        icon: milestone.icon,
        accent: context.gc.primaryAction,
      );
    });
  }

  void _openFromWidget(String route) {
    if (!mounted) return;
    if (!_isStartupRevealed) {
      _pendingOpenRoute = route;
      return;
    }
    final repo = FoodRepository.instance;
    if (!appSettings.onboarded || !hasOnboardingSession(repo) || needsAccountOnboarding(repo)) {
      return;
    }
    if (route == 'play' || route == 'scan') showScannerSheet(context);
  }

  Future<void> _offerLiteMode() async {
    if (appSettings.lowEndAsked || !appSettings.blurOn || !appSettings.onboarded) return;
    final repo = FoodRepository.instance;
    final generation = repo.accountGeneration;
    if (!repo.account.isActiveSession ||
        !await DeviceKind.isLowEnd() ||
        !mounted ||
        generation != repo.accountGeneration) {
      return;
    }
    appSettings.markLowEndAsked();
    final off = await askConfirm(
      context,
      title: t.lowEndTitle,
      body: t.lowEndLiteBody,
      cancelLabel: t.lowEndKeep,
      confirmLabel: t.lowEndLiteOn,
    );
    if (off) appSettings.setPerfLevel('lite');
  }

  bool _onScroll(ScrollNotification n) {
    if (n.depth != 0 || n.metrics.axis != Axis.vertical || !_blurTop.contains(appSettings.route)) {
      return false;
    }
    final y = n.metrics.pixels;
    final next = y > 44 ? true : (y < 16 ? false : _collapsed);
    if (next != _collapsed) {
      _collapsed = next;
      next ? _collapse.forward() : _collapse.reverse();
    }
    return false;
  }

  void _handleAccountBoundaryChange(
    (String, AccountState, bool, bool) prev,
    (String, AccountState, bool, bool) next,
  ) {
    final (prevUid, prevState, _, _) = prev;
    final (nextUid, nextState, _, _) = next;
    final becameSignedOut = nextState == AccountState.signedOut || nextState == AccountState.expired;
    // Guest promotion to an anonymous Firebase UID keeps the active guest flow mounted.
    final isSameGuestPromotion =
        prevUid == 'guest-local' && prevState == AccountState.guest && nextState == AccountState.guest;
    final uidSwitched = prevUid != nextUid && prevUid != 'signed-out' && !isSameGuestPromotion;
    final leftSignedIn =
        (prevState == AccountState.signedIn || prevState == AccountState.guest) && becameSignedOut;
    if (!becameSignedOut && !uidSwitched && !leftSignedIn) return;
    appSettings.resetRoute('home');
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _gateKey.$1 != nextUid || _gateKey.$2 != nextState) return;
      final nav = Navigator.maybeOf(context, rootNavigator: true);
      if (nav != null && nav.canPop()) {
        nav.popUntil((route) => route.isFirst);
      }
      final localNav = Navigator.maybeOf(context);
      if (localNav != null && localNav.canPop()) {
        localNav.popUntil((route) => route.isFirst);
      }
    });
  }

  void _onSettingsGateCheck() {
    final next = _computeGateKey();
    if (next != _gateKey && mounted) {
      final prev = _gateKey;
      setState(() => _gateKey = next);
      _handleAccountBoundaryChange(prev, next);
    }
  }

  void _onRepoGateCheck() {
    if (appSettings.onboarded &&
        FoodRepository.instance.account.isActiveSession &&
        FoodRepository.instance.milestoneUnlockNotifier.value != null) {
      _onMilestoneUnlocked();
    }
    final next = _computeGateKey();
    if (next != _gateKey && mounted) {
      final prev = _gateKey;
      setState(() => _gateKey = next);
      _handleAccountBoundaryChange(prev, next);
    }
  }

  void _onNavOrVisualChanged() {
    if (!mounted) return;
    _syncSnap();
    if (_blurred != null) {
      _blurAgain?.cancel();
      _blurAgain = Timer(Duration(milliseconds: fineEffects ? 160 : 350), _queueBlur);
    }
  }

  Timer? _blurAgain;

  Timer? _snapLater;

  void _syncSnap() => scheduleMicrotask(() {
    if (!mounted) return;
    _snapLater?.cancel();
    _snap.allowSnapshotting = false;
  });

  void _syncBlurSnap() {
    final p = sheetRecede.value;
    if (p <= 0.001 || !blurEffects) {
      if (_blurred != null) {
        final old = _blurred;
        _blurred = null;
        WidgetsBinding.instance.addPostFrameCallback((_) => old?.dispose());
      }
      return;
    }
    if (_blurred == null) _queueBlur();
  }

  void _queueBlur() {
    if (_blurQueued) return;
    _blurQueued = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _blurQueued = false;
      if (!mounted || sheetRecede.value <= 0.001 || !blurEffects) return;
      final box = _appKey.currentContext?.findRenderObject();
      if (box is! RenderRepaintBoundary || !box.hasSize) return;
      final scale = fineEffects ? 0.5 : 0.3;
      final ratio = MediaQuery.devicePixelRatioOf(context) * scale;
      try {
        final small = box.toImageSync(pixelRatio: ratio);
        final sigma = 2 * ratio;
        final recorder = ui.PictureRecorder();
        Canvas(recorder).drawImage(
          small,
          Offset.zero,
          Paint()..imageFilter = ui.ImageFilter.blur(sigmaX: sigma, sigmaY: sigma, tileMode: TileMode.mirror),
        );
        final soft = recorder.endRecording().toImageSync(small.width, small.height);
        small.dispose();
        final old = _blurred;
        setState(() => _blurred = soft);
        old?.dispose();
      } catch (_) {}
    });
  }

  @override
  void dispose() {
    widget.startupRevealedListenable?.removeListener(_onStartupRevealedChanged);
    sheetRecede.removeListener(_syncBlurSnap);
    _blurAgain?.cancel();
    _snapLater?.cancel();
    _blurred?.dispose();
    glassOpen.removeListener(_syncSnap);
    glassShown.removeListener(_syncSnap);
    appSettings.navRevision.removeListener(_onNavOrVisualChanged);
    appSettings.visualRevision.removeListener(_onNavOrVisualChanged);
    appSettings.removeListener(_onSettingsGateCheck);
    FoodRepository.instance.removeListener(_onRepoGateCheck);
    FoodRepository.instance.milestoneUnlockNotifier.removeListener(_onMilestoneUnlocked);
    _snap.dispose();
    _collapse.dispose();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangePlatformBrightness() => appSettings.systemBrightnessChanged();

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      appSettings.persistIfDirty();
    }
    if (state == AppLifecycleState.paused) {
      AutoBackup.instance.onLeave();
    }
  }

  @override
  Widget build(BuildContext context) {
    final (accountUid, accountState, _, deviceOnboarded) = _gateKey;
    final needsDeviceSetup = !deviceOnboarded;
    final repo = FoodRepository.instance;
    final needsAuthEntry = !hasOnboardingSession(repo);
    final needsAccountSetup = needsAccountOnboarding(repo);
    if (needsDeviceSetup) {
      return const OnboardingScreen(key: ValueKey('onboarding-device'), initialStep: 0);
    }
    if (needsAuthEntry) {
      return OnboardingScreen(
        key: ValueKey('onboarding-auth-$accountUid-${accountState.name}'),
        initialStep: 1,
      );
    }
    if (needsAccountSetup) {
      return OnboardingScreen(key: ValueKey('onboarding-setup-$accountUid'), initialStep: 2);
    }
    final wide = DesktopScope.wideFor(MediaQuery.sizeOf(context).width);

    return AnimatedBuilder(
      animation: Listenable.merge([appSettings.visualRevision, appSettings.navRevision]),
      builder: (context, _) {
        final isDark = appSettings.dark;
        final route = appSettings.route;
        return PopScope(
          canPop: false,
          onPopInvokedWithResult: (didPop, _) async {
            if (didPop) return;
            if (!appSettings.handleBack()) await SystemNavigator.pop();
          },
          child: AnnotatedRegion<SystemUiOverlayStyle>(
            value: isDark ? _overlayDark : _overlayLight,
            child: ColoredBox(
              color: isDark ? const Color(0xFF16161A) : const Color(0xFF3A3A3E),
              child: ValueListenableBuilder<double>(
                valueListenable: sheetRecede,
                child: RepaintBoundary(
                  key: _appKey,
                  child: BackdropGroup(
                    child: Stack(
                      children: [
                        Positioned.fill(
                          child: SnapshotWidget(
                            controller: _snap,
                            mode: SnapshotMode.permissive,
                            autoresize: true,
                            child: Stack(
                              children: [
                                Positioned.fill(child: ColoredBox(color: context.gc.bg)),
                                Positioned.fill(
                                  child: AppBackground(
                                    pattern: appSettings.bgPattern,
                                    photo: appSettings.bgPhotoPath,
                                    dim: appSettings.bgDim,
                                  ),
                                ),
                                Scaffold(
                                  backgroundColor: Colors.transparent,
                                  body: Padding(
                                    padding: EdgeInsetsDirectional.only(
                                      start: wide ? DesktopScope.sidebarWidth : 0,
                                      bottom:
                                          (MediaQuery.viewInsetsOf(context).bottom > 0
                                              ? 0
                                              : MediaQuery.viewPaddingOf(context).bottom) +
                                          0,
                                    ),
                                    child: DesktopScope(
                                      wide: wide,
                                      child: NotificationListener<ScrollNotification>(
                                        onNotification: _onScroll,
                                        child: RepaintBoundary(child: _mainContent(context, route)),
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        if (wide)
                          const PositionedDirectional(
                            start: 16,
                            top: 16,
                            bottom: 16,
                            width: DesktopScope.sidebarWidth - 32,
                            child: Material(type: MaterialType.transparency, child: _Sidebar()),
                          ),
                        PositionedDirectional(
                          start: wide ? DesktopScope.sidebarWidth : 0,
                          end: 0,
                          top: 0,
                          child: _blurTop.contains(route)
                              ? _CollapsedBar(progress: _collapse, title: _compactTitle())
                              : const SizedBox.shrink(),
                        ),
                        if (appSettings.showNav && !wide && MediaQuery.viewInsetsOf(context).bottom < 60)
                          Positioned(
                            left: 0,
                            right: 0,
                            bottom: 0,
                            child: EdgeBlur(
                              top: false,
                              height: 128 + MediaQuery.viewPaddingOf(context).bottom,
                            ),
                          ),
                        if (appSettings.showNav && !wide && MediaQuery.viewInsetsOf(context).bottom < 60) ...[
                          Positioned(
                            left: 24,
                            right: 24,
                            bottom: 18 + MediaQuery.viewPaddingOf(context).bottom,
                            child: RepaintBoundary(
                              child: Directionality(textDirection: TextDirection.ltr, child: _NavBar()),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                builder: (context, p, app) => Stack(
                  fit: StackFit.expand,
                  children: [
                    Transform.scale(
                      scale: 1 - 0.08 * p,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(32 * p),
                        clipBehavior: p > 0.001 ? Clip.antiAlias : Clip.none,
                        child: Stack(
                          children: [
                            app!,
                            if (_blurred != null && blurEffects && p > 0.01)
                              Positioned.fill(
                                child: IgnorePointer(child: CustomPaint(painter: _SoftCopy(_blurred!, p))),
                              ),
                            if (p > 0.01)
                              Positioned.fill(
                                child: IgnorePointer(
                                  child: DecoratedBox(
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(32 * p),
                                      border: Border.all(
                                        color: Colors.white.withValues(alpha: 0.10 * p),
                                        width: 1.2,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                    if (p > 0.001)
                      IgnorePointer(
                        child: CustomPaint(
                          painter: _Corners(
                            scale: 1 - 0.08 * p,
                            radius: 32 * p,
                            color: appSettings.dark ? const Color(0xFF16161A) : const Color(0xFF3A3A3E),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _animatedScreen() {
    final route = appSettings.route;
    if (route != _lastRoute) {
      _collapsed = false;
      _collapse.value = 0;
      final from = _NavBarState._routes.indexOf(_lastRoute);
      final to = _NavBarState._routes.indexOf(route);
      _sideways = from >= 0 && to >= 0;
      _forward = _sideways ? to > from : appSettings.routeDepth >= _lastDepth;
      _lastRoute = route;
      _lastDepth = appSettings.routeDepth;
    }
    final sideways = _sideways;
    final dir = _forward ? 1.0 : -1.0;

    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 380),
      switchInCurve: const Interval(0.3, 1, curve: Curves.easeOutCubic),
      switchOutCurve: const Interval(0.7, 1, curve: Curves.easeInCubic),
      transitionBuilder: (child, animation) {
        final incoming = (child.key as ValueKey?)?.value == appSettings.route;
        return AnimatedBuilder(
          animation: animation,
          child: child,
          builder: (_, inner) {
            final v = animation.value.clamp(0.0, 1.0);
            final away = 1 - v;
            final shift = sideways
                ? Offset((incoming ? 26 : -18) * dir * away, 0)
                : Offset(0, incoming ? 22 * dir * away : -8 * dir * away);
            return Opacity(
              opacity: v,
              child: Transform.translate(
                offset: shift,
                child: Transform.scale(
                  scale: incoming ? 1 + 0.03 * away : 1 - 0.04 * away,
                  child: RepaintBoundary(child: inner),
                ),
              ),
            );
          },
        );
      },
      layoutBuilder: (currentChild, previousChildren) => Stack(
        children: <Widget>[
          for (final c in previousChildren) Positioned.fill(key: c.key, child: c),
          if (currentChild != null) Positioned.fill(key: currentChild.key, child: currentChild),
        ],
      ),
      child: KeyedSubtree(
        key: ValueKey(appSettings.route),
        child: _DesktopPage(route: appSettings.route, child: _screen()),
      ),
    );
  }

  String? _compactTitle() => switch (appSettings.activeRoute) {
    AppRoute.home => t.longDate(DateTime.now()),
    AppRoute.history => t.foodScanHistory,
    AppRoute.additives => t.foodAdditives,
    AppRoute.preferences =>
      appSettings.preferencesSection != null ? SettingsScreen.sectionTitleOf(appSettings.preferencesSection!) : t.settings,
    AppRoute.awards => t.awardsTitle,
    AppRoute.about => t.about,
    AppRoute.passport || AppRoute.moments => null,
  };

  Widget _screen() {
    switch (appSettings.activeRoute) {
      case AppRoute.history:
        return const ScanHistoryScreen();
      case AppRoute.additives:
        return const AdditivesScreen();
      case AppRoute.passport:
        return ProfileScreen();
      case AppRoute.awards:
        return const FoodAchievementsScreen();
      case AppRoute.preferences:
        final section = appSettings.preferencesSection;
        return section != null ? SettingsScreen(section: section) : SettingsScreen();
      case AppRoute.moments:
        return const MomentsScreen();
      case AppRoute.about:
        return AboutScreen();
      case AppRoute.home:
        return HomeScreen();
    }
  }
}

const _overlayBase = SystemUiOverlayStyle(
  statusBarColor: Colors.transparent,
  systemNavigationBarColor: Colors.transparent,
  systemNavigationBarDividerColor: Colors.transparent,
  systemNavigationBarContrastEnforced: false,
  systemStatusBarContrastEnforced: false,
);

final _overlayDark = _overlayBase.copyWith(
  statusBarIconBrightness: Brightness.light,
  statusBarBrightness: Brightness.dark,
  systemNavigationBarIconBrightness: Brightness.light,
);

final _overlayLight = _overlayBase.copyWith(
  statusBarIconBrightness: Brightness.dark,
  statusBarBrightness: Brightness.light,
  systemNavigationBarIconBrightness: Brightness.dark,
);

class _CollapsedBar extends StatelessWidget {
  const _CollapsedBar({required this.progress, required this.title});

  final Animation<double> progress;
  final String? title;

  static const _ease = Cubic(0.22, 1, 0.36, 1);

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.viewPaddingOf(context).top;
    final blur = EdgeBlur(height: top + 64, sigma: 14);
    return AnimatedBuilder(
      animation: progress,
      builder: (context, _) {
        final p = _ease.transform(progress.value.clamp(0.0, 1.0));
        if (p <= 0.001) return const SizedBox.shrink();
        return IgnorePointer(
          child: Stack(
            children: [
              p >= 0.999 ? blur : Opacity(opacity: p, child: blur),
              if (title != null)
                Positioned(
                  left: 72,
                  right: 72,
                  top: top + 14,
                  child: Opacity(
                    opacity: p,
                    child: Transform.translate(
                      offset: Offset(0, 10 * (1 - p)),
                      child: Transform.scale(
                        scale: 1.08 - 0.08 * p,
                        child: Text(
                          titleCase(title!),
                          textAlign: TextAlign.center,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTheme.f(
                            15.5,
                            weight: FontWeight.w800,
                            color: context.gc.text,
                            letterSpacing: -0.2,
                          ).copyWith(decoration: TextDecoration.none),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

void playWorkout(BuildContext context) {
  showScannerSheet(context);
}

class _NavBar extends StatefulWidget {
  const _NavBar();

  @override
  State<_NavBar> createState() => _NavBarState();
}

class _NavGeometry {
  _NavGeometry({required this.innerWidth, required this.fabWidth}) {
    itemWidth = ((innerWidth - fabWidth) / 4).clamp(40.0, 58.0);
    gap = ((innerWidth - 4 * itemWidth - fabWidth) / 4).clamp(0.0, 40.0);
    final total = 4 * itemWidth + fabWidth + 4 * gap;
    startOffset = math.max(0.0, (innerWidth - total) / 2);
  }

  final double innerWidth;
  final double fabWidth;
  late final double itemWidth;
  late final double gap;
  late final double startOffset;

  double slotX(int i) => switch (i) {
    0 => startOffset,
    1 => startOffset + itemWidth + gap,
    2 => startOffset + 2 * itemWidth + 3 * gap + fabWidth,
    _ => startOffset + 3 * itemWidth + 4 * gap + fabWidth,
  };

  double slotCenterX(int i) => slotX(i) + itemWidth / 2;

  double get fabLeft => startOffset + 2 * itemWidth + 2 * gap;
  double get fabCenterX => fabLeft + fabWidth / 2;

  int nearest(double x) {
    var best = 0;
    for (var i = 1; i < 4; i++) {
      if ((slotCenterX(i) - x).abs() < (slotCenterX(best) - x).abs()) best = i;
    }
    return best;
  }
}

class _NavBarState extends State<_NavBar> {
  static const height = 68.0;
  static const _fabW = 48.0;
  static const _routes = ['home', 'history', 'additives', 'passport'];

  double? _dragX;
  int? _hover;
  int? _pressed;
  _NavGeometry _geom = _NavGeometry(innerWidth: 300, fabWidth: _fabW);

  int get _selectedIndex {
    if (_hover != null) return _hover!;
    final r = appSettings.route;
    if (r == 'history' || r == 'progress' || r == 'compare' || r == 'timeline' || r == 'measures') return 1;
    if (r == 'additives' || r == 'exercises' || r == 'exercise-detail' || r == 'places') return 2;
    if (r == 'settings' ||
        r == 'passport' ||
        r == 'preferences' ||
        r == 'awards' ||
        r == 'passes' ||
        r == 'about' ||
        r == 'moments' ||
        r == 'health' ||
        r.startsWith('preferences/')) {
      return 3;
    }
    final i = _routes.indexOf(r);
    return i < 0 ? 0 : i;
  }

  void _go(int i) =>
      [appSettings.goHome, appSettings.goScanHistory, appSettings.goAdditives, appSettings.goPassport][i]();

  void _dragTo(double x) {
    final near = _geom.nearest(x);
    if (near != _hover) HapticFeedback.selectionClick();
    setState(() {
      _dragX = x.clamp(
        _geom.startOffset + _geom.itemWidth / 2,
        _geom.innerWidth - _geom.startOffset - _geom.itemWidth / 2,
      );
      _hover = near;
    });
  }

  void _dragEnd() {
    final target = _hover;
    setState(() {
      _dragX = null;
      _hover = null;
    });
    if (target != null && target != _routes.indexOf(appSettings.route)) _go(target);
  }

  void _dragCancel() {
    setState(() {
      _dragX = null;
      _hover = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(height: height, child: _bar(context, height));
  }

  Widget _bar(BuildContext context, double h) {
    final gc = context.gc;
    return LayoutBuilder(
      builder: (context, c) {
        final innerW = math.max(180.0, c.maxWidth - 28);
        _geom = _NavGeometry(innerWidth: innerW, fabWidth: _fabW);
        final g = _geom;
        final drag = _dragX;
        final pillW = g.itemWidth + g.gap * 0.4;
        final pillLeft = g.slotCenterX(_selectedIndex) - pillW / 2;

        return Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(h / 2),
                  boxShadow: const [
                    BoxShadow(color: Color(0x66000000), blurRadius: 28, offset: Offset(0, 10)),
                  ],
                ),
                child: GlassSurface(
                  radius: h / 2,
                  blur: 30,
                  tint: appSettings.dark ? const Color(0xFF131313).withValues(alpha: 0.72) : null,
                  child: const SizedBox.expand(),
                ),
              ),
            ),
            Positioned(
              left: 14,
              right: 14,
              top: 0,
              bottom: 0,
              child: _LiquidPill(
                left: pillLeft,
                dragLeft: drag == null ? null : drag - pillW / 2,
                width: pillW,
                color: gc.text.withValues(alpha: appSettings.dark ? 0.13 : 0.08),
              ),
            ),
            Positioned(
              left: 14,
              right: 14,
              top: 0,
              bottom: 0,
              child: GestureDetector(
                behavior: HitTestBehavior.translucent,
                onHorizontalDragStart: (d) {
                  if ((d.localPosition.dx - g.fabCenterX).abs() < _fabW / 2 + 4) return;
                  HapticFeedback.selectionClick();
                  _dragTo(d.localPosition.dx);
                },
                onHorizontalDragUpdate: (d) {
                  if (_dragX != null) _dragTo(d.localPosition.dx);
                },
                onHorizontalDragEnd: (_) {
                  if (_dragX != null) _dragEnd();
                },
                onHorizontalDragCancel: () {
                  if (_dragX != null) _dragCancel();
                },
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Positioned(
                      left: g.slotX(0),
                      top: 0,
                      bottom: 0,
                      width: g.itemWidth,
                      child: _item(
                        context,
                        0,
                        g.slotX(0),
                        PhosphorIconsRegular.house,
                        PhosphorIconsFill.house,
                        t.home,
                        appSettings.goHome,
                      ),
                    ),
                    Positioned(
                      left: g.slotX(1),
                      top: 0,
                      bottom: 0,
                      width: g.itemWidth,
                      child: _item(
                        context,
                        1,
                        g.slotX(1),
                        PhosphorIconsRegular.clockCounterClockwise,
                        PhosphorIconsFill.clockCounterClockwise,
                        t.foodScanHistory,
                        appSettings.goScanHistory,
                      ),
                    ),
                    Positioned(
                      left: g.fabLeft,
                      top: (h - _fabW) / 2,
                      width: _fabW,
                      height: _fabW,
                      child: _fab(context),
                    ),
                    Positioned(
                      left: g.slotX(2),
                      top: 0,
                      bottom: 0,
                      width: g.itemWidth,
                      child: _item(
                        context,
                        2,
                        g.slotX(2),
                        PhosphorIconsRegular.leaf,
                        PhosphorIconsFill.leaf,
                        t.foodAdditives,
                        appSettings.goAdditives,
                      ),
                    ),
                    Positioned(
                      left: g.slotX(3),
                      top: 0,
                      bottom: 0,
                      width: g.itemWidth,
                      child: _item(
                        context,
                        3,
                        g.slotX(3),
                        PhosphorIconsRegular.userCircle,
                        PhosphorIconsFill.userCircle,
                        t.foodPassport,
                        appSettings.goPassport,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _item(
    BuildContext context,
    int index,
    double slotLeft,
    IconData icon,
    IconData iconFill,
    String label,
    VoidCallback onTap,
  ) {
    final gc = context.gc;
    final selected = _selectedIndex == index;
    final lifted = selected && _dragX != null;
    final pressed = _pressed == index && _dragX == null;

    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: Listener(
        // Flutter's long-press cancel callback only runs before acceptance.
        onPointerCancel: (_) {
          if (_dragX != null) _dragCancel();
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          onTapDown: (_) => setState(() => _pressed = index),
          onTapUp: (_) => setState(() => _pressed = null),
          onTapCancel: () => setState(() => _pressed = null),
          onLongPressStart: (d) {
            HapticFeedback.mediumImpact();
            _dragTo(slotLeft + d.localPosition.dx);
          },
          onLongPressMoveUpdate: (d) => _dragTo(slotLeft + d.localPosition.dx),
          onLongPressEnd: (_) => _dragEnd(),
          child: AnimatedScale(
            scale: pressed ? 0.85 : (lifted ? 1.08 : 1),
            duration: Duration(milliseconds: pressed ? 110 : 340),
            curve: pressed ? Curves.easeOut : Curves.easeOutBack,
            child: SizedBox(
              width: _geom.itemWidth,
              height: height,
              child: TweenAnimationBuilder<double>(
                tween: Tween(begin: selected ? 1 : 0, end: selected ? 1 : 0),
                duration: const Duration(milliseconds: 200),
                curve: Curves.easeOut,
                builder: (context, v, _) => Stack(
                  alignment: Alignment.center,
                  children: [
                    Opacity(
                      opacity: 0.7 * (1 - v),
                      child: Icon(icon, size: 24, color: gc.text),
                    ),
                    Opacity(
                      opacity: v,
                      child: Icon(iconFill, size: 24, color: gc.text),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _openScanner(BuildContext context) => showScannerSheet(context);

  Widget _fab(BuildContext context) {
    final gc = context.gc;
    return Semantics(
      button: true,
      label: t.foodScanLabel,
      child: GestureDetector(
        onTap: () => _openScanner(context),
        onLongPress: () => showScannerSheet(context),
        child: Container(
          width: _fabW,
          height: _fabW,
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [gc.accent, gc.brass],
            ),
            shape: BoxShape.circle,
            boxShadow: [
              BoxShadow(color: gc.accent.withValues(alpha: 0.45), blurRadius: 18, offset: const Offset(0, 6)),
            ],
          ),
          child: Icon(PhosphorIconsBold.scan, size: 21, color: gc.onAccent),
        ),
      ),
    );
  }
}

class _LiquidPill extends StatefulWidget {
  const _LiquidPill({required this.left, required this.width, required this.color, this.dragLeft});

  final double left;
  final double? dragLeft;
  final double width;
  final Color color;

  @override
  State<_LiquidPill> createState() => _LiquidPillState();
}

class _LiquidPillState extends State<_LiquidPill> with TickerProviderStateMixin {
  late final AnimationController _move = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 460),
    value: 1,
  );
  late final AnimationController _lift = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 260),
    reverseDuration: const Duration(milliseconds: 380),
  );
  late double _from = widget.left;
  late double _shown = widget.left;

  @override
  void didUpdateWidget(_LiquidPill old) {
    super.didUpdateWidget(old);
    final dragging = widget.dragLeft != null;
    if (dragging != (old.dragLeft != null)) {
      dragging ? _lift.forward() : _lift.reverse();
    }
    if (dragging) return;
    if (old.left == widget.left && old.dragLeft == null) return;
    _from = _shown;
    _move.forward(from: 0);
  }

  static double _lerp(double a, double b, double t) => a + (b - a) * t;

  static const _liftCurve = Cubic(0.3, 1.25, 0.5, 1);

  @override
  void dispose() {
    _move.dispose();
    _lift.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Listenable.merge([_move, _lift]),
      builder: (context, _) {
        final lift = _liftCurve.transform(_lift.value.clamp(0.0, 1.0));
        final double l, r;
        var squash = 1.0;
        final drag = widget.dragLeft;
        if (drag != null) {
          l = drag;
          r = drag + widget.width;
        } else {
          final t = _move.value;
          final to = widget.left;
          final right = to >= _from;
          final lead = const Cubic(0.2, 1.35, 0.35, 1).transform(t);
          final trail = const Cubic(0.45, 0, 0.2, 1).transform(t);
          l = _lerp(_from, to, right ? trail : lead);
          r = _lerp(_from + widget.width, to + widget.width, right ? lead : trail);
          squash = 1 - 0.14 * (1 - (2 * t - 1).abs()) * (to == _from ? 0 : 1);
        }
        _shown = l;
        final base = Color.lerp(
          widget.color,
          widget.color.withValues(alpha: (widget.color.a * 2.4).clamp(0.0, 1.0)),
          lift,
        )!;
        final grow = 6 * lift;
        final inset = 10 + 8 * (1 - squash) - 5 * lift;
        return Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned(
              left: l - grow,
              width: r - l + 2 * grow,
              top: inset,
              bottom: inset,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(100),
                  border: Border.all(color: Colors.white.withValues(alpha: 0.16 * lift), width: 1),
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Color.alphaBlend(Colors.white.withValues(alpha: 0.12 * lift), base),
                      base,
                    ],
                  ),
                  boxShadow: lift <= 0
                      ? null
                      : [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.28 * lift),
                            blurRadius: 22,
                            offset: const Offset(0, 8),
                          ),
                        ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _Corners extends CustomPainter {
  const _Corners({required this.scale, required this.radius, required this.color});

  final double scale;
  final double radius;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final page = Rect.fromCenter(
      center: size.center(Offset.zero),
      width: size.width * scale,
      height: size.height * scale,
    );
    final r = radius * scale;
    final path = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect((Offset.zero & size).inflate(1))
      ..addRRect(RRect.fromRectAndRadius(page.deflate(0.5), Radius.circular(r)));
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..isAntiAlias = true,
    );
  }

  @override
  bool shouldRepaint(_Corners old) => old.scale != scale || old.radius != radius || old.color != color;
}

class _SoftCopy extends CustomPainter {
  const _SoftCopy(this.image, this.amount);

  final ui.Image image;
  final double amount;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawImageRect(
      image,
      Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
      Offset.zero & size,
      Paint()
        ..filterQuality = FilterQuality.medium
        ..color = Color.fromRGBO(0, 0, 0, amount.clamp(0.0, 1.0)),
    );
  }

  @override
  bool shouldRepaint(_SoftCopy old) => old.image != image || old.amount != amount;
}

class _Sidebar extends StatelessWidget {
  const _Sidebar();

  static const _main = [
    ('home', PhosphorIconsRegular.house, PhosphorIconsFill.house),
    ('history', PhosphorIconsRegular.clockCounterClockwise, PhosphorIconsFill.clockCounterClockwise),
    ('additives', PhosphorIconsRegular.leaf, PhosphorIconsFill.leaf),
    ('passport', PhosphorIconsRegular.userCircle, PhosphorIconsFill.userCircle),
  ];

  String _label(String id) => switch (id) {
    'home' => titleCase(t.home),
    'history' => t.foodScanHistory,
    'additives' => t.foodAdditives,
    'passport' => t.foodPassport,
    _ => titleCase(t.settings),
  };

  void _go(String id) {
    switch (id) {
      case 'home':
        appSettings.goHome();
      case 'history':
        appSettings.goScanHistory();
      case 'additives':
        appSettings.goAdditives();
      case 'passport':
        appSettings.goPassport();
      default:
        appSettings.goPassport();
        appSettings.goPreferences();
    }
  }

  String get _active {
    return switch (appSettings.activeRoute) {
      AppRoute.preferences => 'preferences',
      AppRoute.history => 'history',
      AppRoute.passport || AppRoute.awards || AppRoute.moments || AppRoute.about => 'passport',
      AppRoute.additives => 'additives',
      AppRoute.home => 'home',
    };
  }

  @override
  Widget build(BuildContext context) =>
      ListenableBuilder(listenable: appSettings.navRevision, builder: (context, _) => _panel(context));

  Widget _panel(BuildContext context) {
    final gc = context.gc;
    final active = _active;
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 20, 14, 16),
      decoration: BoxDecoration(
        color: gc.bgRaised.withValues(alpha: 0.72),
        borderRadius: BorderRadius.circular(28),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsetsDirectional.only(start: 6),
            child: Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: Image.asset(
                    'assets/img/app_icon.png',
                    width: 34,
                    height: 34,
                    filterQuality: FilterQuality.medium,
                  ),
                ),
                const SizedBox(width: 11),
                Expanded(
                  child: Text(
                    'EatInformed',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTheme.f(19, weight: FontWeight.w800, color: gc.text, letterSpacing: -0.4),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),
          const _StartButton(),
          const SizedBox(height: 22),
          for (final (id, icon, fill) in _main) ...[
            _SideItem(
              label: _label(id),
              icon: icon,
              iconFill: fill,
              selected: active == id,
              onTap: () => _go(id),
            ),
            const SizedBox(height: 4),
          ],
          const Spacer(),
          _SideItem(
            label: _label('preferences'),
            icon: PhosphorIconsRegular.gearSix,
            iconFill: PhosphorIconsFill.gearSix,
            selected: active == 'preferences',
            small: true,
            onTap: () => _go('preferences'),
          ),
          const SizedBox(height: 10),
          const _ServerStatus(),
        ],
      ),
    );
  }
}

class _StartButton extends StatelessWidget {
  const _StartButton();

  @override
  Widget build(BuildContext context) {
    final gc = context.gc;
    return Pressable(
      onTap: () => showScannerSheet(context),
      scale: 0.97,
      child: Semantics(
        button: true,
        child: Container(
          height: 48,
          decoration: BoxDecoration(color: gc.ember, borderRadius: BorderRadius.circular(100)),
          padding: const EdgeInsets.symmetric(horizontal: 18),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(PhosphorIconsBold.scan, size: 15, color: gc.onEmber),
              const SizedBox(width: 9),
              Flexible(
                child: FitText(
                  t.foodScanLabel,
                  style: AppTheme.f(14.5, weight: FontWeight.w800, color: gc.onEmber),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SideItem extends StatefulWidget {
  const _SideItem({
    required this.label,
    required this.icon,
    required this.iconFill,
    required this.selected,
    required this.onTap,
    this.small = false,
  });

  final String label;
  final IconData icon;
  final IconData iconFill;
  final bool selected;
  final bool small;
  final VoidCallback onTap;

  @override
  State<_SideItem> createState() => _SideItemState();
}

class _SideItemState extends State<_SideItem> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final gc = context.gc;
    final on = widget.selected;
    final h = widget.small ? 40.0 : 46.0;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: Semantics(
        button: true,
        selected: on,
        label: widget.label,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOutCubic,
            height: h,
            padding: const EdgeInsetsDirectional.only(start: 14, end: 10),
            decoration: BoxDecoration(
              color: on ? gc.bgRaised2 : (_hover ? gc.bgRaised2.withValues(alpha: 0.5) : Colors.transparent),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Row(
              children: [
                Icon(
                  on ? widget.iconFill : widget.icon,
                  size: widget.small ? 17 : 19,
                  color: on ? gc.text : gc.textSecondary,
                ),
                const SizedBox(width: 13),
                Expanded(
                  child: Text(
                    widget.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTheme.f(
                      widget.small ? 13.5 : 14.5,
                      weight: on ? FontWeight.w800 : FontWeight.w600,
                      color: on ? gc.text : gc.textSecondary,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ServerStatus extends StatelessWidget {
  const _ServerStatus();

  @override
  Widget build(BuildContext context) {
    final gc = context.gc;
    return ListenableBuilder(
      listenable: ServerLink.instance,
      builder: (context, _) {
        final link = ServerLink.instance;
        final ok = !link.available || link.online;
        final text = !link.available
            ? t.webServerLocal
            : (link.online ? t.webServerSaved : t.webServerOffline);
        return Padding(
          padding: const EdgeInsetsDirectional.only(start: 14, end: 8),
          child: Row(
            children: [
              Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(color: ok ? gc.sage : gc.warn, shape: BoxShape.circle),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Text(
                  text,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTheme.f(11.5, weight: FontWeight.w600, color: gc.textTertiary),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _DesktopPage extends StatelessWidget {
  const _DesktopPage({required this.route, required this.child});

  final String route;
  final Widget child;

  static const _sheets = {'history', 'awards'};

  static const _flow = {
    'home',
    'progress',
    'passport',
    'settings',
    'tools',
    'nutrition',
    'preferences',
    'notes',
    'routines',
    'exercises',
    'history',
    'awards',
    'exercise-detail',
  };

  @override
  Widget build(BuildContext context) {
    if (!DesktopScope.of(context)) return child;
    final max = _flow.contains(route) ? DesktopScope.flowWidth : DesktopScope.readingWidth;
    return LayoutBuilder(
      builder: (context, box) {
        final inset = _sheets.contains(route) ? 24.0 : 0.0;
        final width = (box.maxWidth - inset * 2) < max ? box.maxWidth - inset * 2 : max;
        final media = MediaQuery.of(context);
        return Center(
          child: SizedBox(
            width: width,
            height: box.maxHeight,
            child: MediaQuery(
              data: media.copyWith(size: Size(width, media.size.height)),
              child: child,
            ),
          ),
        );
      },
    );
  }
}
