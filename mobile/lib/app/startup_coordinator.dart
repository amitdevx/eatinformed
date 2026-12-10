import 'dart:async';

import 'package:flutter/foundation.dart';

import '../services/food_http_client.dart';
import '../widgets/brand_wordmark.dart';

/// Reveal animation track per fresh Flutter root.
enum StartupMotionState { notStarted, revealing, settled }

/// Critical readiness track independent of animation progress.
enum StartupInitState { pending, ready, settledFailure }

/// Destination mount and raster-frame readiness track beneath the opaque cover.
enum StartupDestinationState { notMounted, mountedBehindCover, firstFrameReady, revealed }

/// Error classification for startup failures without fabricating causes.
enum StartupFailureCategory { storage, network, destinationRender, unknown }

class StartupFailure {
  const StartupFailure({
    required this.category,
    required this.message,
    this.canSafelyRetry = true,
    this.cause,
  });

  final StartupFailureCategory category;
  final String message;
  final bool canSafelyRetry;
  final Object? cause;
}

class StartupFailureException implements Exception {
  const StartupFailureException({
    required this.category,
    required this.message,
    this.canSafelyRetry = true,
    this.cause,
  });

  final StartupFailureCategory category;
  final String message;
  final bool canSafelyRetry;
  final Object? cause;

  StartupFailure toFailure({bool? retryOverride}) => StartupFailure(
    category: category,
    message: message,
    canSafelyRetry: retryOverride ?? canSafelyRetry,
    cause: cause,
  );
}

class StartupReadinessOutcome {
  const StartupReadinessOutcome({required this.isReady, this.failure, this.isOffline = false});

  const StartupReadinessOutcome.ready({bool isOffline = false}) : this(isReady: true, isOffline: isOffline);

  const StartupReadinessOutcome.failed(StartupFailure failure) : this(isReady: false, failure: failure);

  final bool isReady;
  final StartupFailure? failure;
  final bool isOffline;
}

/// Per-attempt handle allowing cooperative cancellation and tracking of whether
/// uncancellable critical writes have settled cleanly before Retry is allowed.
class StartupAttemptContext {
  StartupAttemptContext(this.generation, {VoidCallback? onWorkSettled})
    : cancelToken = HttpRequestCancelToken(),
      _onWorkSettled = onWorkSettled;

  final int generation;
  final HttpRequestCancelToken cancelToken;
  final VoidCallback? _onWorkSettled;
  int _activeUncancellableOps = 0;

  bool get hasPendingUncancellableWork => _activeUncancellableOps > 0;

  void beginUncancellableWork() {
    _activeUncancellableOps++;
  }

  void endUncancellableWork() {
    if (_activeUncancellableOps > 0) {
      _activeUncancellableOps--;
      if (_activeUncancellableOps == 0) {
        _onWorkSettled?.call();
      }
    }
  }

  void cancel() => cancelToken.cancel();
}

typedef StartupInitializer = Future<StartupReadinessOutcome> Function(StartupAttemptContext context);

/// Coordinates motion, critical readiness, watchdogs, retries, and single exit commit.
class StartupCoordinator extends ChangeNotifier {
  StartupCoordinator({
    required StartupInitializer initialize,
    Duration advisoryDelay = BrandRevealTimings.watchdogDuration,
    Duration destinationStallDelay = BrandRevealTimings.destinationStallDuration,
    VoidCallback? onOverlaySettled,
  }) : _initialize = initialize,
       _advisoryDelay = advisoryDelay,
       _destinationStallDelay = destinationStallDelay,
       _onOverlaySettled = onOverlaySettled {
    _clock.start();
  }

  final StartupInitializer _initialize;
  final Duration _advisoryDelay;
  final Duration _destinationStallDelay;
  final VoidCallback? _onOverlaySettled;
  final Stopwatch _clock = Stopwatch();
  final Map<String, int> stageTimingsMs = {};

  StartupMotionState _motionState = StartupMotionState.notStarted;
  StartupInitState _initState = StartupInitState.pending;
  StartupDestinationState _destinationState = StartupDestinationState.notMounted;

  int _generation = 0;
  bool _attemptActive = false;
  bool _advisoryShown = false;
  bool _destinationStallShown = false;
  bool _exitCommitted = false;
  bool _overlayRemoved = false;
  bool _disposed = false;
  StartupFailure? _failure;
  StartupAttemptContext? _activeAttempt;
  Timer? _advisoryTimer;
  Timer? _destinationStallTimer;

  StartupMotionState get motionState => _motionState;
  StartupInitState get initState => _initState;
  StartupDestinationState get destinationState => _destinationState;
  int get generation => _generation;
  bool get attemptActive => _attemptActive;
  bool get advisoryShown => _advisoryShown;
  bool get destinationStallShown => _destinationStallShown;
  bool get exitCommitted => _exitCommitted;
  bool get overlayRemoved => _overlayRemoved;
  StartupFailure? get failure => _failure;

  bool get motionSettled => _motionState == StartupMotionState.settled;
  bool get criticalReady => _initState == StartupInitState.ready;
  bool get destinationFirstFrameReady =>
      _destinationState == StartupDestinationState.firstFrameReady ||
      _destinationState == StartupDestinationState.revealed;
  // Defer expensive destination mounting until reveal settles so destination layout/paint
  // never competes with the logo animation (LA-02).
  bool get shouldMountDestination => criticalReady && motionSettled;
  bool get blockDestinationInput => !_overlayRemoved;

  bool get canSafelyRetry {
    if (_attemptActive) return false;
    final active = _activeAttempt;
    if (active != null && active.hasPendingUncancellableWork) return false;
    if (_failure != null) return _failure!.canSafelyRetry;
    return _destinationStallShown || _initState == StartupInitState.settledFailure;
  }

  bool get canBeginExit => motionSettled && criticalReady && destinationFirstFrameReady && !_exitCommitted;

  /// Begins the single root initialization and reveal tracks once.
  void start({bool reducedMotion = false}) {
    if (_disposed || _generation > 0) return;
    stageTimingsMs['start_ms'] = _clock.elapsedMilliseconds;
    if (reducedMotion) {
      _motionState = StartupMotionState.settled;
      stageTimingsMs['motion_settled_ms'] = _clock.elapsedMilliseconds;
    } else {
      _motionState = StartupMotionState.revealing;
    }
    _runAttempt();
  }

  void markHandoffRevealStarted() {
    if (_disposed) return;
    stageTimingsMs['handoff_reveal_start_ms'] = _clock.elapsedMilliseconds;
  }

  void markRevealSettled() {
    if (_disposed || _motionState == StartupMotionState.settled) return;
    _motionState = StartupMotionState.settled;
    stageTimingsMs['motion_settled_ms'] = _clock.elapsedMilliseconds;
    _reconcile();
  }

  /// Immediately settles motion without replay (reduced motion, Calm Motion, or fatal failure).
  void forceSettleMotion() {
    if (_disposed || _motionState == StartupMotionState.settled) return;
    _motionState = StartupMotionState.settled;
    stageTimingsMs['motion_settled_ms'] = _clock.elapsedMilliseconds;
    _reconcile();
  }

  void markDestinationFirstFrameReady(int mountGeneration) {
    if (_disposed || mountGeneration != _generation || !shouldMountDestination) return;
    if (_destinationState == StartupDestinationState.firstFrameReady ||
        _destinationState == StartupDestinationState.revealed) {
      return;
    }
    _destinationStallTimer?.cancel();
    _destinationStallTimer = null;
    _destinationStallShown = false;
    _destinationState = StartupDestinationState.firstFrameReady;
    stageTimingsMs['destination_first_frame_ms'] = _clock.elapsedMilliseconds;
    _reconcile();
  }

  void markDestinationBuildError(int mountGeneration, Object error) {
    if (_disposed || mountGeneration != _generation) return;
    _destinationStallTimer?.cancel();
    _destinationStallTimer = null;
    _destinationStallShown = false;
    _initState = StartupInitState.settledFailure;
    _destinationState = StartupDestinationState.notMounted;
    _motionState = StartupMotionState.settled;
    _failure = StartupFailure(
      category: StartupFailureCategory.destinationRender,
      message: error.toString(),
      canSafelyRetry: !(_activeAttempt?.hasPendingUncancellableWork ?? false),
      cause: error,
    );
    notifyListeners();
  }

  void markOverlayExitComplete() {
    if (_disposed || _overlayRemoved) return;
    _overlayRemoved = true;
    _destinationState = StartupDestinationState.revealed;
    stageTimingsMs['overlay_removed_ms'] = _clock.elapsedMilliseconds;
    if (kReleaseMode) debugPrint('EatInformed startup stages-ms=$stageTimingsMs');
    notifyListeners();
    _onOverlaySettled?.call();
  }

  /// Retries critical initialization once settled/safely cancelled; never replays reveal.
  bool retry() {
    if (_disposed || !canSafelyRetry || _exitCommitted) return false;
    _motionState = StartupMotionState.settled;
    _destinationStallTimer?.cancel();
    _destinationStallTimer = null;
    _destinationStallShown = false;
    _destinationState = StartupDestinationState.notMounted;
    _failure = null;
    _advisoryShown = false;
    _runAttempt();
    return true;
  }

  void _runAttempt() {
    if (_disposed) return;
    final gen = ++_generation;
    late final StartupAttemptContext attempt;
    attempt = StartupAttemptContext(
      gen,
      onWorkSettled: () {
        if (!_disposed && gen == _generation) notifyListeners();
      },
    );
    _activeAttempt = attempt;
    _attemptActive = true;
    _initState = StartupInitState.pending;
    _failure = null;
    _advisoryShown = false;

    _advisoryTimer?.cancel();
    _advisoryTimer = Timer(_advisoryDelay, () {
      if (_disposed || gen != _generation || _initState != StartupInitState.pending) return;
      _advisoryShown = true;
      stageTimingsMs['advisory_watchdog_ms'] = _clock.elapsedMilliseconds;
      notifyListeners();
    });

    notifyListeners();

    Future<StartupReadinessOutcome>.sync(() => _initialize(attempt)).then(
      (outcome) {
        if (_disposed || gen != _generation) return;
        _advisoryTimer?.cancel();
        _advisoryTimer = null;
        _attemptActive = false;
        _advisoryShown = false;

        if (!outcome.isReady || outcome.failure != null) {
          _initState = StartupInitState.settledFailure;
          final rawFailure =
              outcome.failure ??
              const StartupFailure(
                category: StartupFailureCategory.unknown,
                message: 'Startup initialization reported incomplete readiness.',
              );
          _failure = StartupFailure(
            category: rawFailure.category,
            message: rawFailure.message,
            canSafelyRetry: rawFailure.canSafelyRetry,
            cause: rawFailure.cause,
          );
          _motionState = StartupMotionState.settled;
          stageTimingsMs['init_failed_ms'] = _clock.elapsedMilliseconds;
          notifyListeners();
          return;
        }

        _initState = StartupInitState.ready;
        stageTimingsMs['critical_ready_ms'] = _clock.elapsedMilliseconds;
        _reconcile();
      },
      onError: (Object error, StackTrace _) {
        if (_disposed || gen != _generation) return;
        _advisoryTimer?.cancel();
        _advisoryTimer = null;
        _attemptActive = false;
        _advisoryShown = false;
        _initState = StartupInitState.settledFailure;
        if (error is StartupFailureException) {
          _failure = error.toFailure();
        } else {
          _failure = StartupFailure(
            category: StartupFailureCategory.unknown,
            message: error.toString(),
            cause: error,
          );
        }
        _motionState = StartupMotionState.settled;
        stageTimingsMs['init_failed_ms'] = _clock.elapsedMilliseconds;
        notifyListeners();
      },
    );
  }

  void _armDestinationStallTimer(int gen) {
    _destinationStallTimer?.cancel();
    _destinationStallTimer = Timer(_destinationStallDelay, () {
      if (_disposed || gen != _generation) return;
      if (_destinationState != StartupDestinationState.mountedBehindCover) return;
      _destinationStallShown = true;
      stageTimingsMs['destination_stall_ms'] = _clock.elapsedMilliseconds;
      notifyListeners();
    });
  }

  void _reconcile() {
    if (_disposed) return;
    if (shouldMountDestination && _destinationState == StartupDestinationState.notMounted) {
      _destinationState = StartupDestinationState.mountedBehindCover;
      stageTimingsMs['destination_mount_ms'] = _clock.elapsedMilliseconds;
      _armDestinationStallTimer(_generation);
    }
    if (canBeginExit) {
      _exitCommitted = true;
      stageTimingsMs['exit_committed_ms'] = _clock.elapsedMilliseconds;
    }
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _advisoryTimer?.cancel();
    _destinationStallTimer?.cancel();
    _activeAttempt?.cancel();
    super.dispose();
  }
}
