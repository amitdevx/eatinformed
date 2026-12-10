import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app/eatinformed_app.dart';
import 'app/startup_coordinator.dart';
import 'l10n/l10n.dart';
import 'models/food_contracts.dart';
import 'services/local_store.dart';
import 'services/media_store.dart';
import 'services/app_icon.dart';
import 'services/graphics_mode.dart';
import 'services/food_auth_service.dart';
import 'services/food_account_media.dart';
import 'state/app_settings.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      systemNavigationBarColor: Colors.transparent,
      systemNavigationBarDividerColor: Colors.transparent,
      systemNavigationBarContrastEnforced: false,
      systemStatusBarContrastEnforced: false,
    ),
  );

  await _measureStartup('boot-preferences', appSettings.peekStartupCalmMotion);

  runApp(
    const EatInformedApp(
      initializeTyped: _initializeAppState,
      onPostRevealWarmup: _warmOptionalAfterReveal,
    ),
  );
}

Future<T> _measureStartup<T>(String stage, Future<T> Function() operation) async {
  final clock = Stopwatch()..start();
  try {
    return await operation();
  } finally {
    if (kReleaseMode) debugPrint('EatInformed startup $stage-ms=${clock.elapsedMilliseconds}');
  }
}

void _warmOptionalAfterReveal() {
  final binding = WidgetsBinding.instance;
  binding.addPostFrameCallback((_) {
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      unawaited(_reportStartupFullyDrawn());
    }
    unawaited(_measureStartup('deferred-account-media', FoodAccountMedia.hydratePreparedStartup)
      .catchError((Object e) => debugPrint('Could not hydrate startup profile media: $e')));
    unawaited(FoodRepository.instance.ensureHistoryLoaded());
    unawaited(AppIcon.load());
  });
  binding.ensureVisualUpdate();
}

Future<void> _reportStartupFullyDrawn() async {
  try {
    await const MethodChannel('eatinformed/device').invokeMethod<void>('reportStartupFullyDrawn');
  } on MissingPluginException {
    // Other embeddings may have no Android startup reporting channel.
  } on PlatformException catch (e) {
    debugPrint('Could not report Android startup completion: ${e.code}');
  }
}

@visibleForTesting
Future<StartupReadinessOutcome> initializeAppStateForTest(StartupAttemptContext attempt) =>
    _initializeAppState(attempt);

Future<StartupReadinessOutcome> _initializeAppState(StartupAttemptContext attempt) async {
  try {
    await _measureStartup('local-store', Store.instance.init);
  } catch (e) {
    throw StartupFailureException(
      category: StartupFailureCategory.storage,
      message: 'Local settings store failed to initialize.',
      cause: e,
    );
  }

  // Restore theme, locale, text scaling, onboarding, and calmMotion fast without
  // initializing heavyweight fitness state or decoding legacy workout tables.
  await _measureStartup('settings-and-migration', appSettings.loadFastBoot);

  final activeLocale = intlLocale;
  await Future.wait([
    _measureStartup('locale-init', () => initializeDateFormatting(activeLocale).then(
      (_) => markDateSymbolsReady(activeLocale),
    )),
    _measureStartup('media-directory', MediaStore.init),
    _measureStartup('graphics-state', GraphicsMode.load),
  ]);

  attempt.beginUncancellableWork();
  final AuthRestoreResult authResult;
  try {
    try {
      await _measureStartup(
        'repository-identity',
        () => FoodRepository.instance.loadCriticalIdentity(throwOnStorageError: true),
      );
    } catch (e) {
      throw StartupFailureException(
        category: StartupFailureCategory.storage,
        message: 'Saved food repository could not be loaded.',
        cause: e,
      );
    }

    final previousAccount = FoodRepository.instance.account;
    authResult = await _measureStartup(
      'local-auth-readiness',
      () => FoodAuthService.instance.restoreStartupAccount(cancelToken: attempt.cancelToken),
    );
    if (authResult.status == AuthRestoreStatus.storageFailure) {
      throw StartupFailureException(
        category: StartupFailureCategory.storage,
        message: 'Saved account storage could not be read.',
        cause: authResult.error,
      );
    }

    final restoredAcc = authResult.account;
    if (restoredAcc == null) {
      if (authResult.wasRevoked) {
        await FoodRepository.instance.setAccount(
          FoodAccount.signedOut.copyWith(state: AccountState.expired),
          loadHistory: false,
        );
      } else {
        await FoodRepository.instance.setAccount(FoodAccount.signedOut, loadHistory: false);
      }
    } else {
      await FoodRepository.instance.setAccount(restoredAcc, loadHistory: false);
    }

    // Welcome milestone & onboarding reconciliation for verified/legacy accounts.
    final currentAcc = FoodRepository.instance.account;
    final prefs = await SharedPreferences.getInstance();
    final legacyAlreadyMigrated = prefs.getBool('legacy_onboard_migrated') ?? false;
    final hasLegacyAccountOnboard =
        appSettings.onboarded && !legacyAlreadyMigrated && (restoredAcc != null || currentAcc.uid == 'guest-local');
    if (currentAcc.state != AccountState.signedOut &&
        (FoodRepository.instance.isCurrentAccountOnboarded || hasLegacyAccountOnboard)) {
      if (!FoodRepository.instance.isCurrentAccountOnboarded) {
        await FoodRepository.instance.markAccountOnboarded().catchError((e) {
          debugPrint('Account onboarding flag persistence failed: $e');
        });
      }
      if (!legacyAlreadyMigrated) {
        unawaited(prefs.setBool('legacy_onboard_migrated', true).catchError((Object _) => false));
      }
      unawaited(
        FoodRepository.instance
            .markWelcome()
            .then((_) => FoodAuthService.instance.syncCurrentAccountMilestones())
            .catchError((e) {
              debugPrint('Welcome milestone persistence failed: $e');
            }),
      );
    }
    unawaited(FoodRepository.instance.retryPendingWelcome());

    // Profile setters persist the full settings state, so restore settings first.
    if (restoredAcc != null && !restoredAcc.isGuest && restoredAcc.name.isNotEmpty) {
      appSettings.updateProfile(name: restoredAcc.name);
      if (restoredAcc.handle.isNotEmpty) appSettings.setProfileHandle(restoredAcc.handle);
    }

    await _measureStartup('account-media-owner', () => FoodAccountMedia.prepareStartup(
      FoodRepository.instance.account.uid,
      adoptLegacy: previousAccount.isGuest || restoredAcc?.uid == previousAccount.uid,
    ));
  } finally {
    attempt.endUncancellableWork();
  }

  FoodAuthService.instance.verifyStartupAccount();
  return StartupReadinessOutcome.ready(
    isOffline: FoodRepository.instance.account.state == AccountState.offline,
  );
}
