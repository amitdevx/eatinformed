# EatInformed camera and Settings follow-up implementation plan

> This is an audit and future implementation plan. The audit did not change application code. Execute only after the user authorizes implementation. Work in `main/`; use v1 and v3 for behavior and API references, not visual design.

**Goal:** Make the active Flutter app's scanner a real, camera-first food-label flow and make every visible Settings category and row truthful, reachable, and functional while preserving its current visual system and motion.

**Architecture:** Retain `showAppSheet`, `sheetDecoration`, `sheetPad`, `SheetHandle`, the existing theme tokens, and the current navigation shell. Give camera capture and image preparation one testable boundary; connect a validated image to the existing server contract only after the active app has a working account/client path. Make Settings route IDs explicit and give food settings their own state instead of reusing workout flags.

**Tech stack:** Flutter/Dart `main/`, Android/Kotlin, GitHub Actions APK workflow; `v3/lib/features/scan/` and `src/app/api/scan/` are behavior/contract references.

**Spec:** User request in this conversation; historical device evidence in `audit_screens/`; preceding broader plan in `docs/superpowers/plans/2026-11-28-eatinformed-adaptation.md`.

## Hard constraints

- Active target: `main/`, package `com.eatinformed.app`, currently `2.3.0+14`; CI builds `main/` with Flutter 3.41.9. Do not switch to v3 or change the package ID.
- Keep all existing theme modes, peach accent, dark sheet treatment, rounded typography, blur, drag handle, sheet border, entrance/exit animation, navbar animation, and established screen layouts. Use `context.gc` and `AppTheme`; add no font or hardcoded palette.
- Replace only the scanner's content/layout and repair Settings content/behavior. No app-wide redesign and no copied v1/v3 UI.
- Never show a fabricated analysis, allergen verdict, offline-processing claim, saved scan, or scan history. A captured/selected photo is an input, not a result.
- Remove barcode **scanner functionality and UI** from the food scanner. Audit unrelated loyalty-card/legacy barcode code separately before deleting shared dependencies or data.
- Preserve upgrade data, authentication/authorization, permission checks, and failure handling. No deletion of old workout storage merely to make food pages look clean.
- This document authorizes no implementation, commit, push, deployment, or APK publication.

## Verified audit, 2026-11-28

| Priority | Finding and evidence | Consequence |
| --- | --- | --- |
| P0 | `main/lib/app/app_shell.dart` maps only `preferences/general` and `preferences/about` to `SettingsScreen`; all other section paths fall back to `HomeScreen` (around lines 535–544). `settings_screen.dart` exposes `training`, `alerts`, `home`, `widgets`, `beta`, `data`, `support`, and `about` in `_categories()` (around 662–741). | Most Settings cards open the wrong page. `audit_screens/recursive_interaction_map.json` observed Food Scanner, Reminders, Home, Widgets, and Beta taps returning to Additives. |
| P0 | `main/lib/screens/scanner_sheet.dart` uses a black `AspectRatio(1.25)` placeholder. Tapping it launches the system camera through `image_picker`; gallery and a duplicate camera icon sit in the header. `main/pubspec.yaml` has no `camera` dependency. | No embedded live preview, focus, shutter, torch, or camera lifecycle. |
| P0 | Scanner has `Sample: Oats`, `Sample: Allergens`, manual barcode input, Done, preview subtitle, text icon, laser line, and a toast saying analysis is disconnected. Existing tests in `main/test/scanner_honesty_test.dart` and `food_navigation_test.dart` assert these old elements. | UI conflicts with the requested scanner and tests must be updated before a new gate can pass. |
| P0 | `main/` has no verified food-analysis repository/client. `ScanHistoryScreen` is an empty preview. v3's `ScanOperation` sends prepared JPEG data to `POST /api/scan` with an idempotency key via an authenticated account repository; the Next.js route exists. | “Connect capture to existing analysis” requires an integration slice, not only a camera widget. Do not silently call the endpoint without auth, schema, and persistence checks. |
| P1 | Food Scanner & Allergens rows in `settings_screen.dart` bind to fitness flags such as `voiceCoach`, `autoAdvance`, `startCountdown`, `keepScreenOn`, `askCheckIn`, `muscleTune`, `showMiniBody`, and `multiPlan` (around 266–373). | Toggles can display a food promise while changing unrelated fitness preferences. Offline `<100ms`, banned-chemical, and instant-alert promises are unverified. |
| P1 | Data & backup's “Export Scans (CSV)” calls `fit.exportCsv()` behind `fit.hasData`; “Clear Scan History” checks `fit.sessions` and calls `fit.clearWorkouts()` (around 1037–1060). | Data labels and effects are mismatched; the clear action could erase legacy workouts. |
| P1 | Home settings still include `t.gymPass`, and Settings uses `com.gymmane.app.$provider` for widget lookup (around lines 514 and 1170). `settings_showcase.dart` imports exercise and gym-pass components. | Gym-related controls/graphics and a stale Android provider name remain in or behind Settings. |
| P1 | `audit_screens/23_settings_data_backup.txt` shows workout import/export content and `22_settings_food_scanner.txt` shows “Training” and unimplemented scanner promises. Current source differs in places, so artifacts are historical evidence, not proof of the current APK state. | Re-run device crawl on the candidate APK after changes; do not treat old screenshots as final acceptance. |
| P1 | The other saved page summaries also show stale fitness UI: `10_progress_overview.txt` says “Log your first workout,” `11_additives_catalog.txt` says “47 exercises” and “NEW EXERCISE,” `12_additive_detail_sodium_benzoate.txt` contains exercise history, `16_shopping_trip_start.txt` says “Start workout,” and `17_passport_overview.txt` shows workouts/loyalty barcodes. `01_welcome_intro.txt` and `24_settings_about.txt` promise offline/private barcode or scan behavior. | Add a current-APK regression crawl for these screens; fix any still visible behavior through the broader adaptation plan, without using this camera/Settings slice to redesign their layouts. |
| P1 | `main/android/app/src/main/AndroidManifest.xml` declares CAMERA and optional camera hardware; `main/ios/Runner/Info.plist` is absent. CI runs five focused tests and a release split-ABI build. | Android permission/config must be checked against the camera plugin and merged manifest. iOS support needs an explicit scope/build decision before claiming it works. |

## Questions to resolve from code and a test environment during implementation

1. Confirm the current `src/lib/scan-service.ts` request/response, account auth, quota, scan history, and error contract against v3 before porting. Define the active app's account/session and secure credential strategy; `main/` currently has no verified one.
2. Decide which food preferences are actually supported by the server/result schema. Unsupported switches must be removed or relabelled as honest preferences only if they genuinely affect behavior. Never keep a toggle that just flips an old workout flag.
3. Confirm whether the next supported release is Android only. Do not claim iOS camera support without an iOS project, permission string, and iOS build/device check.
4. Confirm whether user-visible “Export Scans,” scan backup, clear history, and offline analysis are in scope for this release. If absent, hide those rows and keep a truthful empty state until their data path exists.

## Planned file ownership

- `main/lib/screens/scanner_sheet.dart`: existing sheet route and new camera-first layout; no motion/theme replacement.
- `main/lib/services/food_camera.dart` (if extraction is needed): camera controller lifecycle, capture/focus/torch abstraction for deterministic tests; avoid adding layers if a small in-file controller suffices.
- `main/lib/services/food_scan.dart` and food result/history model/repository (names may follow existing conventions): validated image preparation, authenticated request, response/error handling, and saved scan retrieval. Reuse verified v3 logic selectively; no UI copy.
- `main/lib/screens/settings_screen.dart`, `main/lib/app/app_shell.dart`, food setting state in `main/lib/state/`: exact category routing and only working food options.
- `main/lib/screens/scan_history_screen.dart`: real persisted results only when backend integration is verified; otherwise remain honest with no fabricated records.
- `main/pubspec.yaml`, lockfile, Android manifest/Gradle and CI workflow: camera dependency, platform config, and tests. Keep package identity.
- `main/test/`: focused routing, settings behavior, scanner state/geometry, image/API contract tests. `audit_screens/` remains ignored device evidence.

## Task 1 — Establish a reproducible baseline and route inventory

- [ ] Record branch, commit SHA, clean/dirty status, Flutter and Dart versions, and the exact active APK provenance. Preserve the current user work.
- [ ] Read all 26 saved hierarchy steps plus `live_crawl_audit.json` and `recursive_interaction_map.json`; table every visible Settings category, row, tap result, and scanner entry point. Mark each artifact's build/date when available.
- [ ] Reproduce current Settings navigation with a focused widget test: for each category ID in `_categories()`, tap the card and assert section title/body, tab selection, Back result, and no Home/Additives fallback. Run it to capture the expected failure.
- [ ] Compare the historical summaries for onboarding, Home, Progress, Additives/detail, scanner/results, shopping, Passport, Settings, and About to current source and current APK. Classify each stale fitness/offline claim as still present, already fixed, or only historical before assigning a fix.
- [ ] Inventory all routes into `showScannerSheet` (navbar, Home, History, shortcut, desktop) and their dismissal/Back behavior.
- [ ] Gate: a single route matrix names every visible destination and its expected screen, including mobile and desktop.

## Task 2 — Repair Settings navigation without altering the layout

- [ ] Make `app_shell.dart` resolve every supported `preferences/<id>` to `SettingsScreen(section: id)`; unknown IDs get an explicit safe destination. Preserve existing selected-tab, transition, nested Back, and desktop split-pane behavior.
- [ ] Update route tests to cover General, Food Scanner & Allergens, Reminders & alarm, Home, Widgets when available, Beta, Data & backup, Support, and About. Verify direct route restore and in-app navigation.
- [ ] Check title lookup against body ID so “Food Scanner & Allergens” never displays a “Training” title or another section's content.
- [ ] Gate: each visible Settings card opens the matching title and body on a compact phone and returns to Settings; no silent fallback.

## Task 3 — Make every Settings title and row match real behavior

- [ ] Build a row-by-row matrix: visible title, backing state/storage, actual side effect, Android dependency, expected behavior, and decision (keep and fix, hide pending backend, or remove). Cover all sections, not just food settings.
- [ ] Food Scanner & Allergens: replace fitness-backed toggles with real food preference storage/consumption only where a verified scan result can honor them; remove “Continuous Multi-Item,” barcode, instant haptic/sound, offline `<100ms`, banned-chemical, and allergy guarantees when unsupported. Do not imply medical safety.
- [ ] Reminders & alarm: remove workout-specific reminder/alarm controls unless they have a genuine EatInformed use. Check notification permissions, scheduling, and sound preview for any retained control.
- [ ] Home: remove gym pass, workout/health/steps, and fitness-gamification rows/cards unless each is a working food feature. Keep the same card hierarchy, spacing, typography, and animation for retained controls.
- [ ] Widgets: verify each widget's real content, provider ID, manifest entry, picker action, and launcher update; remove inaccessible fitness widgets and stale `com.gymmane.app` references only with paired native/Dart change.
- [ ] Beta: a switch must expose a reachable working beta feature or be hidden; no stale nutrition/workout marketing copy.
- [ ] Data & backup: never route food labels to workout CSV/session deletion. Implement scan CSV/history clear against a real scan repository with confirmation and a backup contract, or hide those actions until data exists. Test legacy workout data survives scan-only clear. Verify import/export/auto-backup are truthful and round-trip the supported data.
- [ ] Support/About/General: verify every link, theme/language/unit/text-size/action, copy, and artifact; remove unsupported privacy/offline/“5 seconds” guarantees. Search rendered and localized strings plus accessibility labels for GymMane and workout language; keep internal compatibility identifiers where required.
- [ ] Add focused tests for each retained state change and destructive action. Gate: every visible row has a tested effect and accurate title/help text; unsupported rows are absent rather than decorative.

## Task 4 — Build the embedded camera inside the existing sheet

- [ ] Add a Flutter camera plugin compatible with the project SDK/Android min SDK and lockfile. Verify its Android permission/feature merger and lifecycle API. No new visual package.
- [ ] Keep `showAppSheet`, its blur/recede transitions and drag behavior, `sheetDecoration`, `sheetPad`, and `SheetHandle`. Use the available sheet height for a compact “Scan food label” header, dominant preview, and bottom action row, respecting safe areas and system navigation.
- [ ] Initialize the rear camera when the sheet opens; handle no camera, denied/permanently denied permission, init failure, camera in use, disposal, and app pause/resume. Dispose before/after pop safely; never issue `setState` after disposal. Provide themed retry/settings guidance where possible.
- [ ] Render the live preview with the camera sensor's actual aspect ratio. Fit/crop deliberately to fill the available viewport without stretching; map tap coordinates through the crop/rotation to camera focus/exposure point. Check portrait/rotation and front-camera absence gracefully.
- [ ] Retain the peach frame and existing rounded corners; remove the text icon and decorative scanning line. Place shutter in the bottom center, gallery left, torch right; use existing `RoundAction`/`Pressable`, theme tokens, semantic labels, disabled/loading states, and appropriate touch targets. Torch visibly reflects actual device state and handles unsupported hardware.
- [ ] Remove preview subtitle, sample buttons/toasts, manual barcode field, Done, duplicate header camera button, fake status hint, and barcode actions. Keep sheet drag, backdrop tap, and system Back smooth and unobstructed.
- [ ] Widget/geometry tests with a fake camera boundary: initial/loading/ready/error states, one shutter, one gallery, one torch, no removed elements, no overflow at 320/360/393/430 logical widths, large text, all app themes, RTL, and gesture/three-button navigation. Gate: a physical device shows an undistorted live preview and usable controls without blank bands or nav overlap.

## Task 5 — Capture, gallery, and truthful analysis handoff

- [ ] Capture once per shutter tap; prevent duplicate submissions; use gallery via current `image_picker`; handle cancel, denied access, corrupt/oversize/unsupported image, camera exception, and sheet disposal. Preserve original photo orientation and give a clear retry path.
- [ ] Validate/compress images according to the current backend contract, including size/dimension limits. Inspect and reuse v3 `prepareLabel` only after comparing it to `src/lib/scan-service.ts`.
- [ ] Integrate authenticated `POST /api/scan` with idempotency key, timeout/retry semantics, quota/error handling, cancellation, and response validation. No fake progress percentage, simulated result, or local safety verdict. Avoid duplicate charges/scans after retry or double-tap.
- [ ] On validated success, show the existing EatInformed result flow and load actual saved history. If the active app lacks account/auth wiring, make that a prerequisite implementation task and keep a truthful unavailable state until end-to-end backend testing passes; do not label mere photo capture as analysis.
- [ ] Test success, malformed result, auth failure, quota, timeout, offline, server error, cancel, request still pending after sheet closes, and re-entry. Verify an accepted scan appears once in History after relaunch; no workout session becomes a scan.
- [ ] Gate: live staging/test-account scan of a real food-label photo returns a server scan ID/result and is retrievable; no fabricated result appears on any failure.

## Task 6 — Android and CI build gates

- [ ] Compare merged release manifest with camera plugin requirements. Keep CAMERA optional hardware declaration; check whether gallery needs a permission under targetSdk 35. Inspect Android 24 minimum, target 35, orientation, lifecycle, and privacy text. Remove permissions/components only after a caller audit.
- [ ] Check package/application ID remains `com.eatinformed.app`, version/signing identity and launcher/shortcut behavior. Do not change old storage keys without a migration test.
- [ ] Update CI focused tests to the new scanner and Settings tests; retire old sample/barcode assertions only with replacement behavior coverage. Keep analyze/test fatal; run before APK build. Resolve Flutter 3.41.9 versus Dart `^3.11.5` compatibility from actual CI output.
- [ ] Build split APKs with GitHub Actions as the Android compilation source, then record workflow run, commit SHA, APK SHA-256, ABI, version/signature, and merged manifest. Do not call a local Flutter widget run an APK build.
- [ ] Gate: CI analyze, focused tests, supported full suite, release APK build and artifact upload pass; failures and skipped suites are reported exactly.

## Task 7 — Device end-to-end and visual acceptance

**Tools:** Flutter widget/unit tests and targeted golden screenshots; `integration_test` or a deterministic UI driver; GitHub Actions release APK; `adb`, `uiautomator dump`, `logcat`, `aapt`/`apkanalyzer`, `apksigner`, and screenshots/recording. Use a physical Android device for camera, autofocus, torch, haptics, permission, and lifecycle; emulator/Waydroid can cover navigation/layout but cannot certify camera hardware.

- [ ] Fresh-install route crawl: onboarding → Home → each navbar tab → all scanner triggers → each Settings category/row → Back. Repeat with large text, light/dark/AMOLED, compact/normal phone, gesture and three-button nav, and TalkBack labels.
- [ ] Camera matrix: first grant, deny once, deny permanently, no camera, torch unavailable, background/resume, screen lock/unlock, rotate if supported, gallery cancel/selection, rapid shutter taps, close while initializing/submitting, offline/reconnect, low memory. Check logcat for crashes, leaks, permissions, and camera release.
- [ ] Compare candidate screenshots/recordings to existing app for color tokens, typography, bottom-sheet silhouette, blur, border, handle, navbar, opening/closing timing, drag gesture, safe area, and scroll/overflow. Confirm only the requested scanner content and defective Settings behavior changed.
- [ ] Repeat the saved `audit_screens` crawl on the candidate APK. Save new XML/JSON and screenshots under ignored `audit_screens/` with build SHA and device metadata. Explicitly compare the 20–24 Settings screens and 13–15 scanner/result screens; do not overwrite historical evidence.
- [ ] Upgrade test from a previous `com.eatinformed.app` APK: preserve local profile and legacy workout data, open Settings, scan, relaunch, and verify no data loss. Validate result persistence only if backend integration is live.
- [ ] Gate: route matrix, Settings row matrix, camera matrix, visual comparison, and backend end-to-end evidence are recorded with pass/fail and artifact provenance. Unverified iOS, offline analysis, and unsupported food settings remain clearly out of the release claim.

## Review focus

1. A Settings tap must never display Home/Additives while claiming a Settings title: route test in Tasks 1–2.
2. “Clear Scan History” must never delete legacy workouts: repository separation and upgrade fixture in Tasks 3 and 7.
3. A denied camera permission must leave the sheet dismissible and gallery usable: fake-camera and device checks in Tasks 4 and 7.
4. A late camera/API callback after sheet dismissal must not crash or duplicate a scan: lifecycle and idempotency tests in Tasks 4–5.
5. A successful photo selection with unavailable analysis must not show a safety verdict or create History: failure-path tests in Task 5.

## Completion evidence required from the future implementation

Record exact Flutter/Dart/Android versions, test commands and exit codes, CI run and APK SHA, physical-device model/API, screenshot/crawl artifact paths, backend environment and scan ID (redacted where appropriate), final diff review, and every failed/skipped check. The scanner is complete only when real capture/gallery reaches validated analysis and saved History, or when a separately approved reduced scope explicitly limits it to camera capture with honest unavailable messaging.
