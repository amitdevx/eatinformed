# Mobile test coverage and retired GymMane suites

`tool/supported-tests.txt` lists the EatInformed food scanning, account isolation, localization, navigation, onboarding, backup, performance cleanup, and Launch V3.1 startup suites that gate pull requests and release builds.

Remaining active non-food unit/UI tests (`theme_test.dart`, `liquid_notch_readability_test.dart`, `rtl_numbers_test.dart`, `russian_l10n_test.dart`, `vietnamese_l10n_test.dart`) continue to run in `flutter test`.

Inherited GymMane workout, routine, gym-pass, health-bridge, notification, Wear OS, and nutrition beta tests whose underlying source modules, assets, and pub dependencies were removed during the EatInformed performance cleanup were formally retired alongside those modules; legacy persisted `gymmane_v1` / `live` data migration and compatibility tests remain active in `legacy_session_startup_test.dart` and the migration tests.
