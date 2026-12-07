import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import '../l10n/l10n.dart';
import '../state/app_settings.dart';
import '../widgets/brand_wordmark.dart';
import 'app_shell.dart';
import 'startup_coordinator.dart';

typedef DestinationBuilder =
    Widget Function(
      BuildContext context,
      VoidCallback onFirstFrameReady,
      ValueNotifier<bool> revealedNotifier,
    );

/// Coordinates native-to-Flutter handoff, one-shot paint-only V3.1 reveal,
/// static hold, deferred destination mounting, and localized static recovery UI.
class StartupGate extends StatefulWidget {
  const StartupGate({
    super.key,
    required this.coordinator,
    this.destinationBuilder,
    this.revealAnimationListener,
    this.waitForFirstFrame,
  });

  final StartupCoordinator coordinator;
  final DestinationBuilder? destinationBuilder;

  /// Optional test observer fired with normalized timeline `[0.0, 1.0]` during reveal.
  @visibleForTesting
  final ValueChanged<double>? revealAnimationListener;

  /// Optional test seam simulating [WidgetsBinding.waitUntilFirstFrameRasterized].
  @visibleForTesting
  final Future<void> Function()? waitForFirstFrame;

  @override
  State<StartupGate> createState() => _StartupGateState();
}

class _StartupGateState extends State<StartupGate> with TickerProviderStateMixin {
  static const Color _bgBlack = Color(0xFF000000);
  static const Color _titleWhite = Color(0xFFFFFFFF);
  static const Color _secondaryGray = Color(0xFFA0A0A0);
  static const Color _accentMint = Color(0xFFB5DDA0);
  static const Color _accentTextDark = Color(0xFF000000);

  late final AnimationController _revealController;
  late final AnimationController _exitController;
  late final Animation<double> _exitOpacity;
  final ValueNotifier<bool> _revealedNotifier = ValueNotifier<bool>(false);
  final GlobalKey _destinationKey = GlobalKey();
  final GlobalKey _brandKey = GlobalKey();
  bool _started = false;
  bool _exitStarted = false;
  bool _handoffSynchronized = false;
  int? _mountedGen;
  Widget? _mountedDestination;

  bool _effectiveReducedMotion(BuildContext context) {
    return MediaQuery.disableAnimationsOf(context) || appSettings.calmMotion;
  }

  @override
  void initState() {
    super.initState();
    _revealController = AnimationController(vsync: this, duration: BrandRevealTimings.totalDuration)
      ..addStatusListener((status) {
        if (status == AnimationStatus.completed) {
          // Confirm at least one painted frame at 1.0 before mounting heavy destination
          // or beginning the exit fade (LA-07).
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted) return;
            widget.coordinator.markRevealSettled();
          });
        }
      });
    if (widget.revealAnimationListener != null) {
      _revealController.addListener(() {
        widget.revealAnimationListener?.call(_revealController.value);
      });
    }

    _exitController = AnimationController(vsync: this, duration: BrandRevealTimings.exitDuration, value: 0.0)
      ..addStatusListener((status) {
        if (status == AnimationStatus.completed) {
          widget.coordinator.markOverlayExitComplete();
          _revealedNotifier.value = true;
        }
      });
    _exitOpacity = ReverseAnimation(CurvedAnimation(parent: _exitController, curve: Curves.easeOutCubic));

    widget.coordinator.addListener(_onCoordinatorChanged);
    appSettings.lookRevision.addListener(_onCalmMotionChanged);
  }

  @override
  void didUpdateWidget(covariant StartupGate oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.coordinator, widget.coordinator)) {
      oldWidget.coordinator.removeListener(_onCoordinatorChanged);
      widget.coordinator.addListener(_onCoordinatorChanged);
      _started = false;
      _exitStarted = false;
      _handoffSynchronized = false;
      _mountedGen = null;
      _mountedDestination = null;
      _revealedNotifier.value = false;
      _revealController.value = 0.0;
      _exitController.value = 0.0;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduced = _effectiveReducedMotion(context);
    if (!_started) {
      _started = true;
      widget.coordinator.start(reducedMotion: reduced);
      if (reduced || widget.coordinator.motionSettled) {
        _handoffSynchronized = true;
        _revealController.value = 1.0;
      } else {
        _synchronizeFirstFrameAndStartReveal();
      }
    } else if (reduced && !widget.coordinator.motionSettled) {
      _settleMotionImmediately();
    }
  }

  Future<void> _synchronizeFirstFrameAndStartReveal() async {
    try {
      if (widget.waitForFirstFrame != null) {
        await widget.waitForFirstFrame!();
      } else if (WidgetsBinding.instance is WidgetsFlutterBinding ||
          WidgetsBinding.instance.firstFrameRasterized) {
        await WidgetsBinding.instance.waitUntilFirstFrameRasterized;
      }
    } catch (_) {}
    if (!mounted || _handoffSynchronized) return;

    // Schedule one post-rasterized frame callback so the reveal starts cleanly
    // in sync with Android's native splash exit handoff (LA-01).
    SchedulerBinding.instance.scheduleFrame();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _handoffSynchronized) return;
      _handoffSynchronized = true;
      if (widget.coordinator.motionSettled ||
          widget.coordinator.initState == StartupInitState.settledFailure ||
          _effectiveReducedMotion(context)) {
        _settleMotionImmediately();
        return;
      }
      widget.coordinator.markHandoffRevealStarted();
      _revealController.forward(from: 0.0);
    });
  }

  void _onCalmMotionChanged() {
    if (!mounted) return;
    if (appSettings.calmMotion && !widget.coordinator.motionSettled) {
      _settleMotionImmediately();
    }
  }

  void _settleMotionImmediately() {
    _handoffSynchronized = true;
    _revealController.value = 1.0;
    _revealController.stop(canceled: false);
    widget.coordinator.forceSettleMotion();
  }

  void _onCoordinatorChanged() {
    if (!mounted) return;
    final c = widget.coordinator;

    if (c.motionSettled && _revealController.value != 1.0) {
      _handoffSynchronized = true;
      _revealController.value = 1.0;
      if (_revealController.isAnimating) {
        _revealController.stop(canceled: false);
      }
    }

    if (c.shouldMountDestination && _mountedGen != c.generation) {
      final gen = c.generation;
      _mountedGen = gen;
      _mountedDestination = _buildDestinationSafely(gen);
    } else if (!c.shouldMountDestination && _mountedDestination != null) {
      _mountedGen = null;
      _mountedDestination = null;
    }

    if (c.exitCommitted && !_exitStarted) {
      _exitStarted = true;
      if (_effectiveReducedMotion(context)) {
        _exitController.value = 1.0;
        c.markOverlayExitComplete();
        _revealedNotifier.value = true;
      } else {
        _exitController.forward(from: 0.0);
      }
    }

    setState(() {});
  }

  Widget _buildDestinationSafely(int gen) {
    final c = widget.coordinator;
    void notifyReady() => c.markDestinationFirstFrameReady(gen);

    return KeyedSubtree(
      key: _destinationKey,
      child: _SafeDestinationFrame(
        onError: (e) => c.markDestinationBuildError(gen, e),
        childBuilder: (context) {
          if (widget.destinationBuilder != null) {
            return widget.destinationBuilder!(context, notifyReady, _revealedNotifier);
          }
          return AppShell(onFirstFrameReady: notifyReady, startupRevealedListenable: _revealedNotifier);
        },
      ),
    );
  }

  @override
  void dispose() {
    widget.coordinator.removeListener(_onCoordinatorChanged);
    appSettings.lookRevision.removeListener(_onCalmMotionChanged);
    _revealController.dispose();
    _exitController.dispose();
    _revealedNotifier.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.coordinator;
    final destination = c.shouldMountDestination ? _mountedDestination : null;
    final lockInput = c.blockDestinationInput;

    return Stack(
      fit: StackFit.expand,
      children: [
        if (!c.overlayRemoved) const ColoredBox(color: _bgBlack),
        if (destination != null)
          IgnorePointer(
            ignoring: lockInput,
            child: ExcludeSemantics(excluding: lockInput, child: destination),
          ),
        if (!c.overlayRemoved) FadeTransition(opacity: _exitOpacity, child: _buildCover(context, c)),
      ],
    );
  }

  Widget _buildCover(BuildContext context, StartupCoordinator c) {
    final hasFailure = c.initState == StartupInitState.settledFailure;
    final hasDestStall = c.destinationStallShown;
    final hasAdvisory = c.advisoryShown && !hasFailure && !hasDestStall;
    final showLowerContent = hasFailure || hasDestStall || hasAdvisory;
    final revealActive = c.motionState == StartupMotionState.revealing && _revealController.isAnimating;
    final l10n = showLowerContent
        ? (Localizations.of<AppLocalizations>(context, AppLocalizations) ?? t)
        : null;

    // Paint-only animation: BrandWordmark connects _revealController directly to
    // BrandRevealPainter(repaint: animation) without rebuilding widget layout on tick.
    final brand = TickerMode(
      enabled: revealActive,
      child: BrandWordmark(key: _brandKey, animation: _revealController),
    );

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light.copyWith(
        statusBarColor: Colors.transparent,
        systemNavigationBarColor: _bgBlack,
      ),
      child: ColoredBox(
        color: _bgBlack,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final safePadding = MediaQuery.paddingOf(context);
            final textScale = MediaQuery.textScalerOf(context).scale(16);
            final compactOrLargeText = constraints.maxHeight < 480 || textScale > 22;

            if (!showLowerContent) {
              return Center(child: brand);
            }

            final noticeCard = ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 360),
              child: _StartupNoticeCard(
                l10n: l10n!,
                coordinator: c,
                hasFailure: hasFailure,
                hasDestStall: hasDestStall,
              ),
            );

            if (compactOrLargeText) {
              return SafeArea(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      minHeight: (constraints.maxHeight - safePadding.vertical - 40).clamp(
                        0.0,
                        double.infinity,
                      ),
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [brand, const SizedBox(height: 24), noticeCard],
                    ),
                  ),
                ),
              );
            }

            // Pin the completed wordmark at exact screen center so transition from hold
            // to advisory/recovery never shifts the lockup vertically.
            return Stack(
              fit: StackFit.expand,
              children: [
                Center(child: brand),
                Positioned(
                  left: 24 + safePadding.left,
                  right: 24 + safePadding.right,
                  top: (constraints.maxHeight / 2) + 40,
                  bottom: 16 + safePadding.bottom,
                  child: SingleChildScrollView(child: Center(child: noticeCard)),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _StartupNoticeCard extends StatelessWidget {
  const _StartupNoticeCard({
    required this.l10n,
    required this.coordinator,
    required this.hasFailure,
    required this.hasDestStall,
  });

  final AppLocalizations l10n;
  final StartupCoordinator coordinator;
  final bool hasFailure;
  final bool hasDestStall;

  @override
  Widget build(BuildContext context) {
    final failure = coordinator.failure;
    final String title;
    final String body;
    if (hasFailure) {
      if (failure?.category == StartupFailureCategory.destinationRender) {
        title = l10n.startupFailureRenderTitle;
        body = l10n.startupFailureGenericBody;
      } else if (failure?.category == StartupFailureCategory.storage) {
        title = l10n.startupFailureTitle;
        body = l10n.startupFailureStorageBody;
      } else {
        title = l10n.startupFailureTitle;
        body = l10n.startupFailureGenericBody;
      }
    } else if (hasDestStall) {
      title = l10n.startupFailureRenderTitle;
      body = l10n.startupAdvisoryBody;
    } else {
      title = l10n.startupAdvisoryTitle;
      body = l10n.startupAdvisoryBody;
    }

    final showRetry = (hasFailure || hasDestStall) && coordinator.canSafelyRetry;
    final showWaitHint = (hasFailure || hasDestStall) && !coordinator.canSafelyRetry;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          title,
          textAlign: TextAlign.center,
          style: const TextStyle(
            fontFamily: 'Nunito',
            fontSize: 16,
            fontWeight: FontWeight.w700,
            color: _StartupGateState._titleWhite,
            height: 1.35,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          body,
          textAlign: TextAlign.center,
          style: const TextStyle(
            fontFamily: 'Nunito',
            fontSize: 13.5,
            fontWeight: FontWeight.w500,
            color: _StartupGateState._secondaryGray,
            height: 1.45,
          ),
        ),
        if (showWaitHint) ...[
          const SizedBox(height: 12),
          Text(
            l10n.startupPendingRetryDisabled,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontFamily: 'Nunito',
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: _StartupGateState._secondaryGray,
              height: 1.4,
            ),
          ),
        ],
        if (showRetry) ...[
          const SizedBox(height: 20),
          ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48, minWidth: 140),
            child: ElevatedButton(
              onPressed: coordinator.retry,
              style: ElevatedButton.styleFrom(
                backgroundColor: _StartupGateState._accentMint,
                foregroundColor: _StartupGateState._accentTextDark,
                minimumSize: const Size(140, 48),
                padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                elevation: 0,
              ),
              child: Text(
                l10n.startupRetryButton,
                style: const TextStyle(fontFamily: 'Nunito', fontSize: 15, fontWeight: FontWeight.w800),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _SafeDestinationFrame extends StatefulWidget {
  const _SafeDestinationFrame({required this.childBuilder, required this.onError});

  final WidgetBuilder childBuilder;
  final void Function(Object error) onError;

  @override
  State<_SafeDestinationFrame> createState() => _SafeDestinationFrameState();
}

class _SafeDestinationFrameState extends State<_SafeDestinationFrame> {
  Object? _caughtError;
  Widget? _cachedChild;

  @override
  void didUpdateWidget(covariant _SafeDestinationFrame oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.childBuilder, widget.childBuilder)) {
      _cachedChild = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_caughtError != null) return const SizedBox.shrink();
    if (_cachedChild != null) return _cachedChild!;
    try {
      return _cachedChild = widget.childBuilder(context);
    } catch (e) {
      _caughtError = e;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) widget.onError(e);
      });
      return const SizedBox.shrink();
    }
  }
}
