# EatInformed active Flutter app completion plan

> Use the existing `migration/flutter-ui` worktree and implement in small, testable slices. This plan supersedes the short checklist previously at this path.

**Goal:** Make `main/` a coherent EatInformed food-label app with truthful screens, correct navigation, minimal Android configuration, and a verified CI APK.

**Architecture:** Keep the current Flutter visual and motion components. Replace fitness routes and data behind them with food-specific data or honest empty states. Use v1 and v3 to learn behavior and API contracts, not to copy their UI. Preserve legacy saved data.

**Tech stack:** Flutter/Dart in `main/`, Android/Kotlin, GitHub Actions, existing Next.js API in `src/app/api`.

**Spec:** The user's requests in this conversation and the audit evidence under `docs/verification/`.

## Starting evidence

- The active app is `main/`, package `com.eatinformed.app`, version `2.3.0+14`; CI builds `main/`. v1 is React Native and v3 is a separate Flutter preview.
- The current branch has **uncommitted partial fixes** for scanner honesty, three-step onboarding, additives, empty scan history, navigation, profile, Settings, Android permissions, legacy session preservation and CI. Review these diffs before editing; do not implement them again.
- Five focused tests passed: `docs/verification/food-ui-five-tests.log`. An earlier full suite was stopped after about 441 pass, 3 skip, 233 fail plus runner shutdown errors: `docs/verification/food-adaptation-full-suite.log`. That is not a complete full-suite result. Analysis exited 0 with warnings nonfatal but reported 259 warnings/info: `docs/verification/food-final-analysis.log`.
- No APK build, merged manifest, device pass, backend end-to-end check, commit, push or merge has been verified for these changes.
- v1 navigation defines Home, Scan, History, Guide, Profile. v3 has adapters for auth, scan, history, profile and quota; check each against the current Next.js handlers before using it.

## Constraints and success rules

- Preserve the liquid navbar, entrances, blurs, profile reveal, typography, colors, sheet transitions and reduced-motion behavior unless a measured issue requires a targeted change.
- Do not infer food safety from filenames, workout sessions, sample buttons or local counters. No allergen-free or “safe” verdict without a validated scan response. Keep the original-label warning.
- Keep `com.eatinformed.app`, existing signing identity and legacy storage. Do not silently delete old workouts. Do not blanket-rename internal `gymmane` channels or preference keys; migrate paired native/Dart identifiers only with tests.
- Remove user-visible GymMane content and inaccessible fitness pages. Keep models temporarily if necessary to read old data.
- `main/` remains the single APK source. Android compilation is in GitHub Actions. The cached local Flutter SDK is 3.50.0; CI currently pins 3.41.9, which must be checked against Dart `^3.11.5`.
- Backend connection is a separate feature slice. If deferred, all visible copy must say analysis/history sync is unavailable. Do not claim release readiness from widget tests alone.
- For each confirmed defect: reproduce, write a failing focused test, fix the root cause, rerun it, then run the relevant broader gate. Make coherent commits only after verification.

## Highest-risk scenarios

1. Old install with an active workout: launch Home, no workout timer, Back works, and all four saved live-session fields survive serialization; test upgrade fixture and relaunch.
2. Picker denied, cancelled, throws or completes after disposal: no fake assessment or crash; test each path with a fake picker.
3. Compact Android display, large text, RTL and system navigation modes: no overflow; all navbar actions and selection positions work; test widgets and APK.
4. Missing/malformed additives or offline/malformed API result: show retry/empty state, never substitute sample or workout data; test parser/repository.
5. Old backup, widget or shortcut intent: no removed fitness screen, no data loss; test migration and intent routing.

## Task 1 — Stabilize the existing partial change and classify failures

**Files:** current `git diff`, `main/lib/app/app_shell.dart`, affected screens, `docs/verification/`, `main/test/`.

- [ ] Record fresh branch, status, diff and `git diff --check`. Review every changed hunk for accidental removal or layout/motion regression.
- [ ] Write `docs/verification/route-inventory.md`: every visible trigger, route, destination, data source, selected tab and Back result for Home, History, Scan, Additives, Passport, Settings, About, onboarding, shortcut and restored obsolete routes.
- [ ] Classify each full-suite failure by test file and first root cause: food regression, retained storage/model behavior, removed fitness UI, unrelated baseline failure or runner issue. Save counts and reproducer commands in `docs/verification/test-triage.md`.
- [ ] Compare representative failures against the pre-adaptation commit in an isolated worktree using the same Flutter version. Do not delete tests merely to make CI pass.
- [ ] Gate: no unexplained analyzer errors; each failing group has an owner and intended disposition.

## Task 2 — Finish navigation and route mapping

**Files:** `main/lib/app/app_shell.dart`, `main/lib/state/fit_core.dart`, `main/lib/screens/home_screen.dart`, `main/test/food_navigation_test.dart`.

- [ ] Define persistent mapping: Home → Home; History → food scan history; center Scan → capture/preview; Additives → ingredient reference; Passport → food profile. Settings and About are secondary.
- [ ] Trace taps, drag, long press, sidebar, in-app/system Back, shortcut and restored route. Remove public entry points to train, exercises, workout history, routines, gym passes, moments, measurements, awards, fitness tools and wear workout UI.
- [ ] Fix selected-pill routing and layout at 320/360/393/430 logical pixels, 1.0/1.3 text scale, light/dark, LTR/RTL; retain animation and haptics.
- [ ] Extend widget tests beyond the current semantic taps: drag, center Scan, Back, Settings/About, obsolete route fallback and touch targets. Assert no visible route silently falls through to misleading Home.
- [ ] Gate: every visible destination opens the intended food screen and returns correctly.

## Task 3 — Finish scanner and truthful content

**Files:** `main/lib/screens/{scanner_sheet,home_screen,profile_screen,recap_screen,about_screen}.dart`, scanner tests.

- [ ] Inventory every visible score, streak, “flags avoided”, verified item count, NOVA/allergen/safety claim, offline/privacy/export promise and share text. Replace unsupported claims with working values or a clearly marked preview/empty state.
- [ ] Test picker success, cancellation, denial, exception and widget disposal. A captured photo says “not analyzed”; errors never become clean results. Samples stay explicitly labelled and never enter History.
- [ ] Make CTAs match behavior (“Preview label” until real analysis). Remove fake flashlight/OCR controls and shopping-trip actions. Keep actual scanner animation.
- [ ] Check the same truthfulness in Home, Passport reveal, History, About, onboarding, Settings, accessibility labels and any share/export path.
- [ ] Gate: no product safety conclusion without a validated response; no demo item appears as a real scan.

## Task 4 — Onboarding, profile and Settings

**Files:** `main/lib/screens/{onboarding_screen,profile_screen,settings_screen}.dart`, local profile state and tests.

- [ ] Keep Welcome → optional local name → optional photo. Test Skip, Back, completion, relaunch and picker failure. No gym place, body measure, weight, training goal or activity choice on active pages.
- [ ] Add allergen preferences only if the existing local/server contract supports them; otherwise remove personalized-alert promises. Use v1/v3 to understand intended semantics.
- [ ] Show only working Settings options. Remove hidden/searchable fitness categories and dead rows as well as visible cards; retain appearance/text size and legitimate notices.
- [ ] Verify old profile data loads without becoming food metrics; name/photo edits persist; setup creates no gym equipment.
- [ ] Gate: every visible Settings row works and no gym attribute appears in the user journey.

## Task 5 — Ingredient reference and backend contract

**Files:** `main/lib/screens/additives_screen.dart`, `main/assets/data/additives.json`; read `v1/src/api/`, `v3/lib/core/`, `src/app/api/`.

- [ ] Validate additive names/codes/categories, duplicates, search normalization, malformed asset handling, content source/license and cautious health copy. Reference entries must not turn into product verdicts.
- [ ] Write `docs/verification/api-contract.md` with exact auth/guest/refresh, image format, idempotency, scan response, quota, history pagination/delete, profile fields, errors, timeouts, HTTPS origin and secure token storage. Resolve discrepancies against current Next.js handlers.
- [ ] If connecting backend in this release, port only verified client/repository behavior and mock-test success, 401 refresh, 429 quota, malformed JSON, timeout, cancellation and offline history. Then verify a staging scan with a test account persists across relaunch.
- [ ] If backend remains deferred, retain explicit disconnected copy and empty history/profile states.
- [ ] Gate: “connected” appears only after a real end-to-end API and persistence check.

## Task 6 — Preserve old data and remove fitness startup work

**Files:** `main/lib/{main.dart,state/fit_state.dart,services/local_store.dart}`, backup/import and legacy-session tests.

- [ ] Verify `restoreFitnessSession: false` starts no timer and selects no removed route. Keep `live`, `liveStart`, `liveElapsed`, `livePaused` intact through load/save until an explicit archive format exists.
- [ ] Test a real old-state fixture, repeated save/relaunch, backup import, reset, corrupt JSON and `gymmane_v1` → `eatinformed_v1` key migration. No workout count becomes a scan count.
- [ ] Trace callers before removing alarm, health, NFC, wear, live workout, widgets, reminders, incoming share and backup startup code. Preserve any feature still reachable.
- [ ] Gate: fresh and upgraded installs launch Home without fitness activity, and old data is recoverable.

## Task 7 — Android, resources and identity

**Files:** `main/android/app/src/main/AndroidManifest.xml`, Kotlin bridges, `res/xml/shortcuts.xml`, `res/values*/`, widget/wear resources, launcher assets, `main/pubspec.yaml`, Gradle files.

- [ ] Inspect the **merged release manifest** from CI; compare effective permissions and exported components, including plugin additions, against reachable features. Review camera/gallery, network/auth callback, notification/alarm, Health Connect, NFC, watch, widgets, storage, microphone and full-screen intents individually.
- [ ] Remove unused native receivers/services/providers/activities and libraries only after confirming no Dart/native caller or upgrade intent. Validate XML and resource references after each slice.
- [ ] Search all user-visible Android resources and translations for GymMane, exercise language, old widget labels and artwork. Correct remaining copy; remove inactive widget/wear resources. Keep internal compatibility keys until paired migration.
- [ ] Verify launcher aliases and alternate icons, shortcut title/icon/intent, splash, app label, min/target SDK, Gradle/Flutter versions, ABI version codes and release signing. Remove medal/stopwatch variants from picker and resources if no longer offered.
- [ ] Gate: CI APK builds for each ABI; merged manifest contains only intended permissions/components; package/version/signature correct; fresh install and upgrade launch.

## Task 8 — Test suite and GitHub Actions

**Files:** `.github/workflows/build-apk.yml`, `main/test/`, `docs/verification/test-triage.md`.

- [ ] Pin CI to Flutter/Dart compatible with `main/pubspec.yaml`; verify `flutter --version` and `flutter pub get --enforce-lockfile`. Current CI 3.41.9 versus local 3.50.0 is a known mismatch to resolve.
- [ ] Run focused food tests, retained storage/model tests, then the full supported suite. For each retired fitness UI test, record why the feature is unreachable and replace useful coverage with a food journey before removing it. Keep migration tests.
- [ ] Keep `flutter analyze` and `flutter test` fatal on errors/failures. Triage 259 current warnings/info; distinguish SDK deprecations from new warnings and set a clear warning policy. No blanket `|| true`.
- [ ] Tests run before APK build/upload. Artifacts include version/commit SHA and SHA-256; keep split ABI outputs. Do not call debug-signed artifacts production.
- [ ] Gate: supported suite green, analyzer policy met, successful CI release APK and recorded artifact provenance.

## Task 9 — Device/UI end-to-end after CI

**Tools:** Flutter widget tests and selected golden screenshots; CI APK plus `adb`, `aapt`/`apkanalyzer`, `apksigner`; Android emulator or Waydroid for smoke testing; physical Android for camera, haptics and frame timing.

- [ ] Fresh install journey: splash → onboarding Skip/complete → Home → each navbar action → scanner gallery/camera cancel and denial → sample-only behavior → History empty → additive search/no-results → Passport reveal → profile edit → Settings → About → Back to Home.
- [ ] Upgrade journey: install previous `com.eatinformed.app`, create profile and legacy workout state, install candidate over it, confirm data preservation, no active workout, correct Back/reset. Record version/signature before/after.
- [ ] Matrix: minimum supported API, target API 35, compact/normal phones, portrait and supported rotation, light/dark, 1.3× text, gesture/three-button navigation, offline/restore, background/resume and camera permission transitions. Record device model/API and APK SHA.
- [ ] Compare screenshots and recordings to current motion baseline: navbar pill/drag, entrances, blur, profile reveal, sheets, reduced motion. Check clipping, system bars, contrast, TalkBack labels and touch targets.
- [ ] Capture profile-mode physical-device frame timings for Home scroll, tab switch, scanner sheet and Passport reveal; investigate measured regressions before tuning animation.
- [ ] Gate: `docs/verification/device-matrix.md` records each pass/fail, evidence path, commit/APK SHA and unresolved issue. Widget tests alone do not certify end-to-end UI.

## Task 10 — Final review and delivery

- [ ] Review full diff, `git diff --check`, secrets, data migration, license/attribution, manifest, strings and every user-visible claim against this plan.
- [ ] Commit coherent slices only after their checks pass; rerun affected and final supported tests after last edits. Keep push/merge/release separate from local implementation.
- [ ] Report exact changed behavior, commands and results, CI/APK/device evidence, limitations and deferred backend work. Mark blocked items as blocked.

## Commands and evidence

Run from `main/` using the project/CI SDK. The last-known local binary is `/home/amitdevx/.cache/eatinformed/flutter-sdk/bin/flutter`.

```sh
flutter --version
flutter pub get --enforce-lockfile
flutter analyze --no-pub --no-fatal-infos --no-fatal-warnings
flutter test --no-pub --concurrency=1 test/scanner_honesty_test.dart test/food_onboarding_test.dart test/additives_screen_test.dart test/food_navigation_test.dart test/legacy_session_startup_test.dart
flutter test --no-pub --concurrency=2
```

The full-suite command is presently expected to fail until Tasks 1 and 8 are resolved. Save raw output, exit code, SDK version and commit SHA under `docs/verification/`. Android `flutter build apk --release --split-per-abi` runs in CI after analysis and tests. Inspect the merged manifest and APK before device testing.

**Completion definition:** Food-specific truthful flows; correct navigation/Back/shortcut; no fabricated result; old data preserved; no user-visible GymMane or fitness affordance; Android surface matches active features; supported tests and CI APK pass; device matrix recorded. Backend-connected scanning has its own API and persistence gate. Until that gate passes, the app identifies its preview state.
