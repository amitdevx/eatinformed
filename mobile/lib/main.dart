import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'app/gymmane_app.dart';
import 'models/food_contracts.dart';
import 'services/local_store.dart';
import 'services/media_store.dart';
import 'services/app_icon.dart';
import 'services/graphics_mode.dart';
import 'state/fit_state.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    systemNavigationBarColor: Colors.transparent,
    systemNavigationBarDividerColor: Colors.transparent,
    systemNavigationBarContrastEnforced: false,
    systemStatusBarContrastEnforced: false,
  ));

  await initializeDateFormatting();
  await Store.instance.init();
  await FoodFixtureRepository.instance.load();
  final restoredAcc = FoodFixtureRepository.instance.account;
  if (!restoredAcc.isGuest && restoredAcc.name.isNotEmpty) {
    fit.updateProfile(name: restoredAcc.name);
    if (restoredAcc.handle.isNotEmpty) fit.setProfileHandle(restoredAcc.handle);
  }
  await MediaStore.init();
  GraphicsMode.load();
  AppIcon.load();
  fit.loadFromStore(restoreFitnessSession: false);
  runApp(const EatInformedApp());
}
