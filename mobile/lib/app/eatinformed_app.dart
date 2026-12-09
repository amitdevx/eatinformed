import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import '../l10n/l10n.dart';
import '../state/app_settings.dart';
import '../theme/app_colors.dart';
import '../theme/app_theme.dart';
import '../widgets/brand_wordmark.dart';
import 'app_shell.dart';
import 'desktop.dart';
import 'startup_coordinator.dart';
import 'startup_gate.dart';

class EatInformedApp extends StatefulWidget {
  const EatInformedApp({
    super.key,
    this.initialize,
    this.initializeTyped,
    this.coordinator,
    this.advisoryDelay = BrandRevealTimings.watchdogDuration,
    this.destinationStallDelay = BrandRevealTimings.destinationStallDuration,
    this.destinationBuilder,
    this.waitForFirstFrame,
    this.onPostRevealWarmup,
  });

  final Future<void> Function()? initialize;
  final StartupInitializer? initializeTyped;
  final StartupCoordinator? coordinator;
  final Duration advisoryDelay;
  final Duration destinationStallDelay;
  final DestinationBuilder? destinationBuilder;
  @visibleForTesting
  final Future<void> Function()? waitForFirstFrame;
  final VoidCallback? onPostRevealWarmup;

  @override
  State<EatInformedApp> createState() => _EatInformedAppState();
}

class _EatInformedAppState extends State<EatInformedApp> {
  var _look = (
    appSettings.themeMode,
    appSettings.locale,
    appSettings.themePref == 'amoled',
    appSettings.textSize,
    appSettings.calmMotion,
  );
  StartupCoordinator? _coordinator;
  bool _ownsCoordinator = false;

  @override
  void initState() {
    super.initState();
    appSettings.lookRevision.addListener(_watch);
    _initCoordinator();
  }

  void _initCoordinator() {
    if (widget.coordinator != null) {
      _coordinator = widget.coordinator;
      _ownsCoordinator = false;
      return;
    }
    if (widget.initializeTyped != null) {
      _coordinator = StartupCoordinator(
        initialize: widget.initializeTyped!,
        advisoryDelay: widget.advisoryDelay,
        destinationStallDelay: widget.destinationStallDelay,
        onOverlaySettled: widget.onPostRevealWarmup,
      );
      _ownsCoordinator = true;
      return;
    }
    if (widget.initialize != null) {
      _coordinator = StartupCoordinator(
        initialize: (_) async {
          await widget.initialize!();
          return const StartupReadinessOutcome.ready();
        },
        advisoryDelay: widget.advisoryDelay,
        destinationStallDelay: widget.destinationStallDelay,
        onOverlaySettled: widget.onPostRevealWarmup,
      );
      _ownsCoordinator = true;
    }
  }

  @override
  void dispose() {
    appSettings.lookRevision.removeListener(_watch);
    if (_ownsCoordinator) {
      _coordinator?.dispose();
    }
    super.dispose();
  }

  void _watch() {
    final look = (
      appSettings.themeMode,
      appSettings.locale,
      appSettings.themePref == 'amoled',
      appSettings.textSize,
      appSettings.calmMotion,
    );
    if (look != _look) setState(() => _look = look);
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'EatInformed',
      debugShowCheckedModeBanner: false,
      scrollBehavior: kIsWeb ? const _WebScroll() : null,
      theme: AppTheme.light,
      darkTheme: _look.$3 ? AppTheme.amoled : AppTheme.dark,
      themeMode: _look.$1,
      locale: _look.$2,
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      builder: (context, child) {
        final media = MediaQuery.of(context);
        // Compose system nonlinear TextScaler with app factor rather than flattening curve (R3-025).
        final textScaler = appSettings.textFactor == 1.0
            ? media.textScaler
            : ComposedTextScaler(media.textScaler, appSettings.textFactor);
        return MediaQuery(
          data: media.copyWith(
            textScaler: textScaler,
            disableAnimations: media.disableAnimations || appSettings.calmMotion,
          ),
          child: kIsWeb ? _WebFrame(child: child!) : _ButtonNavScrim(child: child!),
        );
      },
      home: _coordinator == null
          ? const AppShell()
          : StartupGate(
              coordinator: _coordinator!,
              destinationBuilder: widget.destinationBuilder,
              waitForFirstFrame: widget.waitForFirstFrame,
            ),
    );
  }
}

/// Preserves nonlinear system text scaling when combined with an app text factor (R3-025).
class ComposedTextScaler extends TextScaler {
  const ComposedTextScaler(this.system, this.factor);

  final TextScaler system;
  final double factor;

  @override
  double scale(double fontSize) => system.scale(fontSize) * factor;

  @override
  // ignore: deprecated_member_use
  double get textScaleFactor => system.textScaleFactor * factor;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is ComposedTextScaler && other.system == system && other.factor == factor);

  @override
  int get hashCode => Object.hash(system, factor);
}

class _ButtonNavScrim extends StatelessWidget {
  const _ButtonNavScrim({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final bar = MediaQuery.viewPaddingOf(context).bottom;
    final buttons = MediaQuery.systemGestureInsetsOf(context).left == 0;
    return Stack(
      children: [
        child,
        if (buttons && bar > 0)
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            height: bar,
            child: IgnorePointer(child: ColoredBox(color: context.gc.bg)),
          ),
      ],
    );
  }
}

class _WebScroll extends MaterialScrollBehavior {
  const _WebScroll();

  @override
  Set<PointerDeviceKind> get dragDevices => {
    PointerDeviceKind.touch,
    PointerDeviceKind.mouse,
    PointerDeviceKind.trackpad,
    PointerDeviceKind.stylus,
  };
}

class _WebFrame extends StatelessWidget {
  const _WebFrame({required this.child});

  final Widget child;

  static const _column = 640.0;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final size = media.size;
    if (size.width <= _column + 40 || DesktopScope.wideFor(size.width)) return child;
    return ColoredBox(
      color: context.gc.bg,
      child: Center(
        child: SizedBox(
          width: _column,
          child: MediaQuery(
            data: media.copyWith(size: Size(_column, size.height)),
            child: child,
          ),
        ),
      ),
    );
  }
}
