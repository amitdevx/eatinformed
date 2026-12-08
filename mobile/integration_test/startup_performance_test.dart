import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:eatinformed/app/eatinformed_app.dart';
import 'package:eatinformed/app/startup_coordinator.dart';
import 'package:eatinformed/main.dart' show initializeAppStateForTest;
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

double _percentile(List<double> sorted, double pct) {
  if (sorted.isEmpty) return 0.0;
  final idx = ((sorted.length - 1) * pct).round().clamp(0, sorted.length - 1);
  return sorted[idx];
}

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;

  testWidgets('Launch V3.1 device profile benchmark: capture UI/raster FrameTimings and startup stages', (
    tester,
  ) async {
    final timings = <FrameTiming>[];
    final measuredFrames = Completer<void>();
    void onTimings(List<FrameTiming> batch) {
      timings.addAll(batch);
      if (timings.isNotEmpty && !measuredFrames.isCompleted) measuredFrames.complete();
    }

    SchedulerBinding.instance.addTimingsCallback(onTimings);
    addTearDown(() => SchedulerBinding.instance.removeTimingsCallback(onTimings));

    final coordinator = StartupCoordinator(initialize: initializeAppStateForTest);
    addTearDown(coordinator.dispose);
    final revealed = Completer<void>();
    void onStartupChanged() {
      if (coordinator.overlayRemoved && !revealed.isCompleted) revealed.complete();
    }

    coordinator.addListener(onStartupChanged);
    addTearDown(() => coordinator.removeListener(onStartupChanged));

    await tester.pumpWidget(EatInformedApp(coordinator: coordinator));
    await revealed.future.timeout(const Duration(seconds: 60));
    await measuredFrames.future.timeout(const Duration(seconds: 10));

    final buildMs = timings.map((t) => t.buildDuration.inMicroseconds / 1000.0).toList()..sort();
    final rasterMs = timings.map((t) => t.rasterDuration.inMicroseconds / 1000.0).toList()..sort();
    final totalMs = timings.map((t) => t.totalSpan.inMicroseconds / 1000.0).toList()..sort();

    final summary = {
      'frameCount': timings.length,
      'buildMs': {
        'p50': _percentile(buildMs, 0.50),
        'p95': _percentile(buildMs, 0.95),
        'max': buildMs.isEmpty ? 0.0 : buildMs.last,
      },
      'rasterMs': {
        'p50': _percentile(rasterMs, 0.50),
        'p95': _percentile(rasterMs, 0.95),
        'max': rasterMs.isEmpty ? 0.0 : rasterMs.last,
      },
      'totalMs': {
        'p50': _percentile(totalMs, 0.50),
        'p95': _percentile(totalMs, 0.95),
        'max': totalMs.isEmpty ? 0.0 : totalMs.last,
      },
      'missed60HzFrames': totalMs.where((ms) => ms > 16.67).length,
      'missed90HzFrames': totalMs.where((ms) => ms > 11.11).length,
      'missed120HzFrames': totalMs.where((ms) => ms > 8.33).length,
      'stageTimingsMs': coordinator.stageTimingsMs,
      'maxFrameTotalMs': totalMs.fold<double>(0.0, math.max),
    };

    // Printed cleanly for adb logcat / flutter drive extraction during physical benchmarking.
    // ignore: avoid_print
    print('LAUNCH_V3_1_PERF=${jsonEncode(summary)}');

    expect(coordinator.overlayRemoved, isTrue);
    expect(timings, isNotEmpty);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
