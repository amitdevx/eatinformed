import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../l10n/l10n.dart';
import '../state/fit_state.dart';
import '../widgets/brand_wordmark.dart';
import 'app_shell.dart';
import 'startup_coordinator.dart';

typedef DestinationBuilder =
    Widget Function(
      BuildContext context,
      VoidCallback onFirstFrameReady,
      ValueNotifier<bool> revealedNotifier,
    );

/// Coordinates the one-shot black V3 brand reveal, static hold, destination
/// first-frame readiness handshake, and localized static recovery UI.
class StartupGate extends StatefulWidget {
  const StartupGate({super.key, required this.coordinator, this.destinationBuilder});

  final StartupCoordinator coordinator;
  final DestinationBuilder? destinationBuilder;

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
  bool _started = false;
  bool _exitStarted = false;
  int? _mountedGen;
  Widget? _mountedDestination;

  bool _effectiveReducedMotion(BuildContext context) {
    return MediaQuery.disableAnimationsOf(context) || fit.calmMotion;
  }

  @override
  void initState() {
    super.initState();
    _revealController = AnimationController(vsync: this, duration: BrandRevealTimings.totalDuration)
      ..addStatusListener((status) {
        if (status == AnimationStatus.completed) {
          widget.coordinator.markRevealSettled();
        }
      });

    _exitController = AnimationController(vsync: this, duration: BrandRevealTimings.exitDuration, value: 0.0)
      ..addStatusListener((status) {
        if (status == AnimationStatus.completed) {
          widget.coordinator.markOverlayExitComplete();
          _revealedNotifier.value = true;
        }
      });
    _exitOpacity = ReverseAnimation(CurvedAnimation(parent: _exitController, curve: Curves.easeOutCubic));

    widget.coordinator.addListener(_onCoordinatorChanged);
    fit.addListener(_onCalmMotionChanged);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduced = _effectiveReducedMotion(context);
    if (!_started) {
      _started = true;
      widget.coordinator.start(reducedMotion: reduced);
      if (reduced || widget.coordinator.motionSettled) {
        _revealController.value = 1.0;
      } else {
        _revealController.forward(from: 0.0);
      }
    } else if (reduced && !widget.coordinator.motionSettled) {
      _settleMotionImmediately();
    }
  }

  void _onCalmMotionChanged() {
    if (!mounted) return;
    if (fit.calmMotion && !widget.coordinator.motionSettled) {
      _settleMotionImmediately();
    }
  }

  void _settleMotionImmediately() {
    _revealController.value = 1.0;
    _revealController.stop(canceled: false);
    widget.coordinator.forceSettleMotion();
  }

  void _onCoordinatorChanged() {
    if (!mounted) return;
    final c = widget.coordinator;

    if (c.motionSettled && _revealController.isAnimating) {
      _revealController.value = 1.0;
      _revealController.stop(canceled: false);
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
    fit.removeListener(_onCalmMotionChanged);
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
    final l10n = AppLocalizations.of(context);
    final hasFailure = c.initState == StartupInitState.settledFailure;
    final hasDestStall = c.destinationStallShown;
    final hasAdvisory = c.advisoryShown && !hasFailure && !hasDestStall;
    final showLowerContent = hasFailure || hasDestStall || hasAdvisory;
    final revealActive = c.motionState == StartupMotionState.revealing && _revealController.isAnimating;

    final brand = TickerMode(
      enabled: revealActive,
      child: AnimatedBuilder(
        animation: _revealController,
        builder: (context, _) => BrandWordmark(timeline: c.motionSettled ? 1.0 : _revealController.value),
      ),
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
                l10n: l10n,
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

  @override
  Widget build(BuildContext context) {
    if (_caughtError != null) return const SizedBox.shrink();
    try {
      return widget.childBuilder(context);
    } catch (e) {
      _caughtError = e;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) widget.onError(e);
      });
      return const SizedBox.shrink();
    }
  }
}
