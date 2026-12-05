import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import '../l10n/l10n.dart';
import '../state/fit_state.dart';
import '../theme/app_colors.dart';
import '../theme/app_theme.dart';
import 'app_shell.dart';
import 'desktop.dart';

class EatInformedApp extends StatefulWidget {
  const EatInformedApp({super.key, this.initialize});

  final Future<void> Function()? initialize;

  @override
  State<EatInformedApp> createState() => _EatInformedAppState();
}

class _EatInformedAppState extends State<EatInformedApp> {
  var _look = (fit.themeMode, fit.locale, fit.themePref == 'amoled', fit.textSize, fit.calmMotion);
  Future<void>? _startup;

  @override
  void initState() {
    super.initState();
    fit.addListener(_watch);
    _startup = widget.initialize?.call();
  }

  @override
  void dispose() {
    fit.removeListener(_watch);
    super.dispose();
  }

  void _watch() {
    final look = (fit.themeMode, fit.locale, fit.themePref == 'amoled', fit.textSize, fit.calmMotion);
    if (look != _look) setState(() => _look = look);
  }

  void _retryStartup() {
    final next = widget.initialize?.call();
    setState(() {
      _startup = next;
    });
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
        final textScaler = fit.textFactor == 1.0
            ? media.textScaler
            : ComposedTextScaler(media.textScaler, fit.textFactor);
        return MediaQuery(
          data: media.copyWith(
            textScaler: textScaler,
            disableAnimations: media.disableAnimations || fit.calmMotion,
          ),
          child: kIsWeb ? _WebFrame(child: child!) : _ButtonNavScrim(child: child!),
        );
      },
      home: _startup == null ? const AppShell() : _StartupGate(startup: _startup!, retry: _retryStartup),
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

class _StartupGate extends StatelessWidget {
  const _StartupGate({required this.startup, required this.retry});

  final Future<void> startup;
  final VoidCallback retry;

  @override
  Widget build(BuildContext context) {
    final gc = context.gc;
    return FutureBuilder<void>(
      future: startup,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.done &&
            snapshot.hasData == false &&
            snapshot.hasError == false) {
          return const AppShell();
        }
        return Scaffold(
          backgroundColor: gc.bg,
          body: Center(
            child: Padding(
              padding: const EdgeInsets.all(28),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (snapshot.hasError)
                    Icon(Icons.cloud_off_rounded, size: 38, color: gc.textSecondary)
                  else
                    CircularProgressIndicator(color: gc.accent),
                  const SizedBox(height: 18),
                  Text(
                    snapshot.hasError ? 'EatInformed could not finish starting.' : 'Preparing EatInformed…',
                    textAlign: TextAlign.center,
                    style: AppTheme.f(16, weight: FontWeight.w700, color: gc.text),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    snapshot.hasError
                        ? 'Check your connection or device storage, then retry.'
                        : 'Your account and saved preferences are being restored.',
                    textAlign: TextAlign.center,
                    style: AppTheme.f(13, color: gc.textSecondary),
                  ),
                  if (snapshot.hasError) ...[
                    const SizedBox(height: 18),
                    TextButton(onPressed: retry, child: const Text('Retry')),
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }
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
