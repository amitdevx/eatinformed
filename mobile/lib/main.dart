import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'app/eatinformed_app.dart';
import 'models/food_contracts.dart';
import 'services/local_store.dart';
import 'services/media_store.dart';
import 'services/app_icon.dart';
import 'services/graphics_mode.dart';
import 'services/food_auth_service.dart';
import 'services/food_account_media.dart';
import 'state/fit_state.dart';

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

  runApp(EatInformedApp(initialize: _initializeAppState));
}

Future<void> _initializeAppState() async {
  await initializeDateFormatting();
  await Store.instance.init();
  await FoodRepository.instance.load();
  final previousAccount = FoodRepository.instance.account;
  final restoredAcc = await FoodAuthService.instance.getRestoredAccount();
  if (restoredAcc == null) {
    await FoodRepository.instance.setAccount(FoodAccount.defaultGuest);
  } else {
    await FoodRepository.instance.setAccount(restoredAcc);
  }
  await MediaStore.init();
  await GraphicsMode.load();
  AppIcon.load();
  fit.loadFromStore(restoreFitnessSession: false);
  // Welcome milestone is account-scoped; only reconcile for eligible accounts.
  // Do not block startup on achievement persistence (EI-003).
  if (fit.onboarded && FoodRepository.instance.account.state != AccountState.signedOut) {
    FoodRepository.instance.markWelcome().catchError((e) {
      debugPrint('Welcome milestone persistence failed: $e');
    });
  }
  // Profile setters persist the full settings state, so restore settings first.
  if (restoredAcc != null && !restoredAcc.isGuest && restoredAcc.name.isNotEmpty) {
    fit.updateProfile(name: restoredAcc.name);
    if (restoredAcc.handle.isNotEmpty) fit.setProfileHandle(restoredAcc.handle);
  }
  await FoodAccountMedia.switchTo(
    FoodRepository.instance.account.uid,
    adoptLegacy: previousAccount.isGuest || restoredAcc?.uid == previousAccount.uid,
  );
}
