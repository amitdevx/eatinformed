# EatInformed unified Flutter and native Google implementation plan

> **For future implementation:** Execute one task at a time with the executing-plans workflow. This is a plan only: no app-code edits, commits, pushes, cloud changes, or release are authorized by this document. **Phase A is frontend work. Stop at A6. Phase B requires separate authorization.** This file is the single execution source for the two plans pasted by the user.

**Goal:** Complete the active EatInformed Flutter frontend, then, if separately authorized, connect native Android Google sign-in, guest migration, authenticated scan analysis, saved history, food achievements, and signed-device release verification without changing the established theme, animation, or layout.

**Architecture:** `main/` is the only APK/UI source, with package `com.eatinformed.app`. Phase A builds the complete frontend journey against injected typed service interfaces and test fixtures; ordinary builds show unavailable real capabilities honestly. Phase B binds those same interfaces to Android Credential Manager, verified mobile sessions, and account-scoped API repositories. `v1/`, `v3/`, GymMane, and Git history supply behavior or historical placement references; active `main/` supplies every visual component.

**Tech Stack:** Flutter/Dart, current `camera` and `image_picker`, Android/Kotlin/Credential Manager, Next.js API/Firebase Auth/Firestore, GitHub Actions, Java 17, Android APK inspection tools.

**Spec:** The two full plans in the current user message and preceding release checklist. Older plans under `docs/superpowers/plans/` are historical; this file consolidates their active scope.

## Global constraints and git discipline

- Observed checkout: `migration/flutter-ui` at `3c0794d`, tracking `origin/migration/flutter-ui`. The pasted `codex/native-google-auth` draft state is historical and **not present in this checkout**. At execution, recheck HEAD, branch, remotes, worktrees, status, tracked and untracked diffs, and relevant `AGENTS.md` before any edit. Inventory any draft `google-mobile-auth.ts`, `guest-migration.ts`, auth/history/profile/quota changes if they appear in another worktree; never reset, overwrite or mix them silently.
- **Strict design lock:** Preserve `AppTheme`, `GymColors`, Nunito, type scale, System/Light/Dark/AMOLED, spacing, card radii, peach-to-brass accent, Home date/scan hero/52 px action/`HomeFolder` layers, icon-only glass dock/selection pill/drag/tap/haptics, `SheetPage` collapse, edge blur, sheet handle/border/open-close animation, reduced-effects mode, and Passport banner/86 px avatar/pull/zoom/fade/snap-back. Build any new allergy/result/history/account/medal component from existing `SoftCard`, `RoundAction`, `Pressable`, buttons, cards, sheets and theme tokens. New content can be arranged within the existing layouts; do not introduce colors, fonts, a second design system, copied v3 UI, or broad component restyling.
- No fixture result, fake token, fake quota or fake account history in ordinary app storage. Test doubles live behind injected interfaces or an explicitly labelled internal preview. A normal Phase A APK states real analysis/Google are unavailable; it never implies a sample is a real scan or sign-in.
- Unknown/unreadable evidence stays unknown. No blanket “safe” verdict. Keep original-label guidance and only distinguish ingredient match, declared contains, may-contain, and generic warning when response fields support them. Keep old gym/workout data and supported backups readable but separate from food scans/awards.
- At every future task boundary, record base SHA, branch/worktree, task ID, changed tracked/untracked files, decisions, exact test commands and exit codes, screenshots, next unchecked task. Save a validated patch including untracked files or an authorized durable branch before long build/test runs. Review full diff, `git diff --check`, unintended theme/layout/manifest/asset changes, and secrets. If future implementation authorization includes local commits, make **one atomic commit per independently verified task**, record its SHA and parent, inspect the commit diff, and never amend unrelated history or combine draft backend work with UI commits. Never force-push; never push/merge/deploy or change cloud settings without separate authorization. Do not put tokens, credentials, private photos or real-user data in patches/checkpoints.

## Verified audit and history at `3c0794d`

| Area | Source/history finding | Plan consequence |
| --- | --- | --- |
| Active shell | `main/lib/app/app_shell.dart` owns dock drag/tap/pill/haptics and center Scan; `main/lib/theme/{app_theme,app_colors}.dart` owns Nunito and tokens. | Preserve and regression-test, not redesign. |
| Onboarding | `main/lib/screens/onboarding_screen.dart` has three normal pages and conditional low-end prompt; `main/test/food_onboarding_test.dart` asserts three. | Add Account and Food allergies without breaking page animation/progress. |
| Camera | `scanner_sheet.dart` already has embedded `CameraController`, preview, gallery, torch, shutter and photo preview; `Analyze label` only shows disconnected toast. Shutter silently falls back to gallery if camera unavailable. | Keep sheet visuals, fix lifecycle/permission/races, add analysis boundary. |
| Results/history | `scan_history_screen.dart` is honest empty preview. Active `main/` has no food result/account scan repository. | Phase A fixture renderer; Phase B real scoped records. |
| Passport | `profile_screen.dart` keeps banner, 86 px avatar, pull/blur and profile-edit target, but scan pill is hardcoded zero and no medal strip is rendered. | Add food count and inline food medals without altering header/pull behavior. |
| Historical shelf | `git show 6b205f7:main/lib/screens/profile_screen.dart` shows an inset `_box` with `SizedBox(height: 82, child: MedalShelf(size: 54))` immediately after stat pills. `10ecab8` removed it when removing misleading workout awards; `e35b84a` changed pull target from recap to profile edit. GymMane has the same shelf placement. | Restore placement, size and native sheet motion; do **not** restore workout `AwardId`, gym copy or recap route. |
| Settings | Search and cards exist; food switches persist but results do not consume them. About hardcodes version `2.3.0`. | Keep layout; connect or honestly disable each action. |
| Backend | `src/lib/scan-service.ts` authenticates, validates image/key and saves success with `scanId`; `src/lib/quota.ts` defines guest 4 scans/rolling 2 h; `/api/history` pages and deletes one; `/api/profile` accepts max 20 allergens of max 40 chars. | Use server quota, ID, and verified endpoints; no assumed clear-all/account delete. |
| Allergy contract | `src/lib/allergens.ts` matches whole-word aliases in ingredients; analysis exposes generic `warnings`, not structured contains/may-contain fields. | Do not promote free text to a certified absence/presence category. |
| Auth | `src/app/api/auth/[...action]/route.ts` supports guest/email/refresh/email link and browser Google bridge. `v3` Google uses browser; `main/` has no verified session client. | Phase A typed fake boundary; Phase B new native provider path preserving old web/bridge clients. |
| CI | `.github/workflows/build-apk.yml` uses Flutter 3.41.9/Java 17, five focused Flutter tests, split ABI build. Current `camera` pin is `0.11.4`. | Update tests and prove full APK on device; Kotlin/R8 alone is insufficient. |

**Unverified:** Deployed backend origin/config, Google provider/OAuth clients, real signing certificate, device/Waydroid login, final APK from earlier reports. Pasted claims of prior emulator/test passes are historical, not evidence for this checkout. Guest profile `PATCH` permits allergens for an authenticated UID, while v3's repository rejects guest profile writes; settle by current contract tests. Current server has no verified structured contains/may-contain response or account-wide deletion API.

## Shared contracts to freeze at A0

| Interface | Semantics required by all tasks |
| --- | --- |
| Account view/controller | UID or local guest scope, guest/member, verified name/email/handle/provider photo, restore/sign-out/switch state, operation generation. Never use an unverified picker identity as session. |
| Allergy draft/store | Trimmed case-insensitive deduped list, custom input, dirty/saved/error state; Back/Skip/clear semantics; 20×40 server bound. |
| Scan draft/controller | Selected image identity, source, validation, one submission key per image, busy/error/cancel state; same-photo retry retains key, changed photo gets new key, stale callback rejected. |
| Result presentation | Validated success `scanId` or explicitly marked fixture, ingredients/warnings, optional structured evidence, nullable nutrition/rating/NOVA and original-label caution. |
| Scan projection | Account-scoped immutable records keyed by `scanId`, cursor/loading/offline/refresh state, Home/Passport counts/activity and food milestones derived from the same records. |
| Quota presentation | Server-returned limit/remaining/next time or unavailable; no hardcoded guest/member limit in widgets. |
| Food milestone | Food-only ID, criterion, locked progress/earned timestamp; never backed by legacy `AwardId` workout data. |

## Phase A — frontend only, then review and stop

### A0. Preflight, visual baseline, routes and checkpoint

**Files/evidence:** git status/log/diff, `app_shell.dart`, theme/widgets, `audit_screens/` or `docs/verification/`, focused route test.

- [ ] Recheck actual branch/HEAD/remotes/worktrees/status/`AGENTS.md` and inventory drafts. Use a clean isolated worktree if needed; preserve unrelated dirty files.
- [ ] Capture Home, onboarding, scanner live/photo/error, History, Additives, Passport, Settings/search/About at a known width and each theme. If device unavailable, record source/widget baseline and missing physical evidence. Store commit/device/theme with screenshots.
- [ ] Record entry point, owning tab, Back target, state source, scroll/focus return and repeated-tap behavior for Home/dock Scan, Review/Result, History saved result, Additive detail, Passport account/medal/Settings and onboarding → Home. Write failing route tests where a defect is reproduced.
- [ ] Define the typed boundary above and one injected fixture repository for History/Home/Passport/achievements. Fixtures remain test/internal-preview only. Establish checkpoint template with exact command/results and patch validation.
- [ ] **Gate:** baseline, route map, fixture boundary, checkpoint and reviewed starting diff exist.

### A1. Account page, allergy editor and avatar presentation

**Files:** `main/lib/screens/{onboarding_screen,profile_screen,settings_screen}.dart`, `main/lib/widgets/profile_avatar.dart`, focused account/allergy model/editor/tests.

- [ ] Pager order: **Welcome → Account → profile name → Food allergies → optional photo → conditional performance → Home**. Use named step IDs or equivalent to avoid broken numeric indexes. Preserve swipe/Back/progress/entrance animations and conditional low-end prompt. Verified account data only pre-fills absent name/photo; Google never bypasses allergies.
- [ ] Account page: existing layout primitives, 52 px primary **Continue with Google**, secondary **Continue as guest**, concise inline status. Same actions reachable from Passport/Settings for already onboarded users. No separate registration page, startup picker, browser, or email form for Google. In ordinary Phase A builds Google is hidden or truthfully unavailable; guest/local flow works.
- [ ] Typed UI states: restoring, signed out, guest, preparing/picker/exchanging/migrating, cancelled, offline/timeout/provider unavailable, signed in, expired, sign-out/switch. One operation at a time. Cancellation returns to same screen/focus with no retry; offline preserves identity/draft and offers explicit retry; switch cancellation retains prior account; sign-out relaunch remains signed out in test boundary.
- [ ] One allergy editor in onboarding/Passport/Settings: common options, custom entry, removal, clear, selected accessibility state, trim/case-insensitive dedupe, max 20 items × 40 chars, keyboard/inset support. Back/swipe retains draft; Continue validates and persists locally before onboarding completes; save failure keeps draft and Retry; Skip preserves saved list. Existing users can edit.
- [ ] Avatar precedence per current UID: manual photo → verified HTTPS provider photo → initials/default. Preserve manual override on refresh; handle long/blank name, slow/invalid/missing photo and stale callback after switch. Avatar, cover and app background remain separate; no unverified picker metadata enters app session.
- [ ] Tests: page order, Back/swipe/Skip/relaunch/failure, allergy normalization/limits, fake cancel/offline/signed-in/switch, duplicate taps, avatar fallbacks, 320/390/430 widths, larger text, TalkBack/focus. **Gate:** fresh and existing user UI paths work with fakes; live Google is unclaimed.

### A2. Camera, gallery, photo review and analysis-state UI

**Files:** `main/lib/screens/scanner_sheet.dart`, small fakeable camera/picker boundary and tests.

- [ ] Retain existing sheet geometry, peach reticle/shutter, flash header, gallery/shutter/close row, glass blur, drag handle/border, animations and safe area. Dock stays unchanged.
- [ ] Model first permission, denied/permanently denied, no camera, init error, ready, capture, paused; Retry or Android Settings where appropriate. Gallery remains accessible. Shutter must not silently open gallery; flash only when supported and reflect actual state.
- [ ] Pause/release for background, external picker and close; resume exactly once. Prevent duplicate controller/picker/capture; discard late callbacks after close or photo change. Picker cancellation preserves prior valid image.
- [ ] Validate file presence, readable JPEG/PNG/WebP, dimensions, size and orientation; show photo before Analyze. Retake resets image/key; tap-to-focus only with correct preview coordinate mapping if supported.
- [ ] Build themed uploading, dismissed, retry, offline, expired, pending, quota, unreadable and service-failure states. Keep image for retry. Mock success only in test/internal preview; normal APK remains honest until B4. Barcode lookup stays unavailable.
- [ ] Tests: camera/picker fakes, permission matrix, lifecycle/races, validation, cutout/insets/three-button nav, 320/390/430 widths and themes. **Gate:** UI geometry and state behavior pass; hardware remains B5 gate.

### A3. Result and Additives

**Files:** new `main/lib/screens/food_result_screen.dart`, `main/lib/screens/additives_screen.dart`, bundled additive asset, existing sheet/card components, tests.

- [ ] One renderer for fresh/saved results using `SheetPage`, `SoftCard`, tokens. Show ingredients, additives/codes, nutrition with unit/basis, nullable NOVA/rating as estimates, original-label guidance. Unknown remains unknown; no safety verdict.
- [ ] Separate possible ingredient matches and generic warnings by actual fields. Only split declared contains/may-contain into distinct verified rows after structured server fields exist; free text cannot establish absence. Turning personal banner off keeps source label and ingredients visible.
- [ ] Retake, Scan another, Additive detail, Back and Report an issue all have working destinations; support path attaches no photo/token automatically. Detail sheet return preserves result scroll/state.
- [ ] Preserve Additives offline search/loading/retry/no matches/card styling. Same detail from catalogue and result; search by name/code and preserve query/scroll after detail.
- [ ] Tests: complete/partial/unknown/unreadable fixtures, may-contain generic warning, nutrition basis, no-match/additive match, Back/detail/focus/scroll. **Gate:** all visible actions work and uncertainty is represented honestly.

### A4. History, Home, Passport and food medals

**Files:** `main/lib/screens/{scan_history_screen,home_screen,profile_screen}.dart`, food milestone state, current `medal_shelf.dart`/`medal.dart` as *visual references*, tests.

- [ ] History UI: true empty, loading, populated, pagination, offline cached, stale/refresh error, no search results, per-scan confirmation, local cache clear. Exact saved result opens A3 renderer. Fixtures in tests/internal preview only; normal APK remains honest pre-B4.
- [ ] Same projection feeds History/Home/Passport counts/activity/milestones. Preserve Home date header, hero/52 px scan action and `HomeFolder` layers. Hide unavailable shortcuts and gym-derived food metrics; delete/refresh updates all consumers.
- [ ] Restore inline Achievements immediately below Passport stat pills inside historical inset `_box`, 82 px shelf with 54 px medals, horizontal scroll on narrow phones. Food IDs/labels/locked-earned details use native medal sheet style. **No standalone Achievements route and no `fit.goAwards`/workout awards in food UI.**
- [ ] Define first saved scan and verified consecutive scan days, local day/timezone boundary, deletion/restart rules. Earned timestamp persists once; replay/duplicate `scanId`, sample, failed scan and legacy workout never award. Preserve banner, avatar, compact header, edit pill, pull resistance/zoom/blur/release and current **profile-edit** pull target from `e35b84a`.
- [ ] Keep Moments only with a real empty state and working photo entry. Tests: one saved fixture across all screens, first award once, replay/deletion/day boundary/restart, 320 px shelf scroll, Passport pull, tab/Back/scroll restore. **Gate:** shared projection and historical shelf placement verified without legacy contamination.

### A5. Settings, identity, backups and About

**Files:** `main/lib/screens/{settings_screen,profile_screen,about_screen}.dart`, current preference/backup services, tests.

- [ ] Preserve Settings search pill/cards and Back/tab ownership. Search category and option names, open/position correct section/row. Passport gear/account entry remains discoverable.
- [ ] Verify System/theme, language, units, week start, text size, launcher icon, background, blur/motion/haptics and performance controls where supported; persist and reapply after restart. Food alert/filter switches only claim effect when A3 result consumes them; otherwise unavailable/hidden.
- [ ] Guest/member identity fields and edit errors are clear. Preserve unsaved draft on failure; validate handle against server `[a-z0-9_]{3,20}` when applicable. Avatar/cover/background preview, replace, remove, cancel are separate and recoverable.
- [ ] Distinguish backup import/export, local cache clear, one-scan delete, local reset, sign-out and account deletion, each with appropriate confirmation. Hide clear-all/account delete absent audited backend. Old backups import without restarting gym sessions or treating workouts as scans.
- [ ] About shows package/build metadata rather than hardcoded version. Verify support/notices links. Replace preview/fitness wording only after capability is real; audit reachable copy and accessibility labels for false offline/privacy/instant claims.
- [ ] Tests: search routing, preference persistence, edit/cancel/failure, backup round trip/old fixture, destructive action separation, version/copy. **Gate:** every visible action works as labelled or is honestly unavailable.

### A6. Frontend review and mandatory stop

- [ ] Run formatting check, targeted analyzer, focused changed-surface tests and supported Flutter suite. Update old three-page onboarding and scanner placeholder expectations without dropping legacy storage/migration protections. Record failures/skips exactly.
- [ ] Compare screenshots with A0 at 320/390/430 logical px, large text, cutouts, keyboard, gesture/three-button nav, all theme modes, blur/motion off, TalkBack. Inspect Home folders, dock drag/selection, sheet transitions/collapse/focus, Passport pull/medals and Settings search.
- [ ] Demonstrate Welcome → Account → allergies → Home → camera/gallery → photo review → **labelled fixture** result → History reopen → Passport medal in tests/internal preview. Normal APK remains explicit about unavailable real auth/analysis. Save screenshots, exact commands/exits, reviewed diff and validated checkpoint.
- [ ] **Stop for Phase A review.** Widget/fixture success is not a live backend, native Google login or release claim.

## Phase B — separately authorized native auth, server and release

### B0. Draft audit, provider choice and prerequisites

- [ ] Recheck checkout and inspect any other auth/migration worktree or draft helpers against current source. Compare v3 session/repository patterns and web/browser auth consumers before reuse. Verify staging API, Firebase project, Google provider, OAuth clients and signed APK certificate independently.
- [ ] Evaluate current official `google_sign_in` public API for exact authorized-only first request, explicit full switch, nonce and cancellation. Use it only if that behavior is demonstrable; otherwise use a focused Kotlin MethodChannel. Pick compatible **verified** dependency versions, not historical Kotlin/R8 outcomes. [Android Credential Manager guide](https://developer.android.com/identity/sign-in/credential-manager-siwg-implementation), [Flutter Android Google sign-in package](https://pub.dev/packages/google_sign_in_android).
- [ ] **Gate:** documented current contract, provider choice, staging/project/cert mapping and no secret values in checkpoint.

### B1. Native Android Google provider

**Files:** `main/android/app/build.gradle.kts`, merged-manifest inputs, focused Kotlin bridge under `main/android/app/src/main/kotlin/com/eatinformed/app/`, `MainActivity`, Dart provider adapter/tests.

- [ ] Only an explicit Google tap fetches a short-lived challenge/public Web client ID over HTTPS. Use foreground Activity with `CredentialManager.getCredential` and one `GetGoogleIdOption`: authorized-only=true, auto-select=true, Web client ID and challenge nonce. Retry **once** with authorized-only=false/auto-select=false only after `NoCredentialException`; explicit Switch starts full picker. No fallback after cancellation, timeout, invalid credential, config/network error or teardown. Startup/resume never prompts.
- [ ] Parse matching `GoogleIdTokenCredential` only. Return only transient ID token to Dart; complete channel result once; cancel work on engine detach/activity loss. Missing Play Services/account/provider gets recoverable guidance. No Chrome, Custom Tab, WebView or browser callback for active Android Google path; preserve existing web and legacy bridge consumers.
- [ ] Add compatible AndroidX Credentials, Play Services adapter and `googleid`; verify min/target/compile SDK, Kotlin/JDK, release INTERNET in **merged** manifest. Clear Credential Manager state on intentional sign-out. [Official Android guide](https://developer.android.com/identity/sign-in/credential-manager-siwg-implementation).
- [ ] Tests: authorized-first/full-picker ordering, explicit Switch, cancel/no fallback, wrong credential, missing provider, detached Activity, single result and no browser intent. **Gate:** native bridge compiles/mock tests pass; no live-login claim.

### B2. Secure server challenge/exchange and app session

**Files:** focused `src/app/api/auth/` and `src/lib/` helpers if needed, backend tests, Dart HTTPS/session store and auth controller.

- [ ] Challenge endpoint returns Web client ID and high-entropy expiring nonce; associate guest UID only after valid guest bearer proof, rate-limit and expire abandoned challenges. Exchange validates bounded token/nonce, issuer/audience/expiry/subject, consumes challenge once, verifies token authenticity via supported Google/Firebase exchange, then verifies Firebase token/UID. Decoded claims alone never authorize. First Google credential creates stable UID; return gives same UID; provider/email collision is explicit and never auto-merges.
- [ ] Return existing mobile session shape (UID, guest flag, tokens, expiry, verified profile/photo), `no-store`; preserve web cookies/login and old bridge. Validate HTTPS origin (no credentials/query/fragment), block unsafe auth redirects, store app session with Android Keystore-backed secure storage, keep Google token transient and all tokens out of URLs/logs.
- [ ] Restore session without picker, refresh near-expiry with single-flight, validate UID, separate terminal expiry/revocation from temporary offline. A 401 retries only safe requests once; scanner keeps same idempotency key. Generation guard stops stale callbacks after logout/cancel/switch/disposal. Sign-out durably clears tokens before success and clears provider state; relaunch stays signed out.
- [ ] Isolated Firebase/backend tests: nonce replay/wrong audience/issuer/guest proof, first/returning UID, collision, refresh errors, web cookie regression, logging. Flutter tests: restore/refresh/cancel/switch/stale update. **Gate:** test service exchanges a verified credential into a session, not yet a signed-device claim.

### B3. Guest upgrade, profile and account isolation

- [ ] Upgrade only by explicit action from authenticated guest to server-verified Google target. Audit same-UID link versus copy in current Firestore schema; define one policy for new/existing members. Never merge member-to-member on Switch or by email. Keep guest source recoverable until separate retention approval.
- [ ] If copy is needed: bind guest to one target, deterministic destination IDs, resumable cursor, transfer successful history and corresponding replay/delete/tombstones and timestamps. Settle/seal pending scans; block source writes/deletes/profile changes racing cursor. Reconcile `totalScans` exactly once from success records; carry quota events per tested policy, with no reset abuse/double charge. Same-target interrupted retry resumes, different target rejects, concurrent retries are idempotent.
- [ ] Merge allergen lists trimmed/case-insensitively within 20×40, retaining existing member identity and manual avatar. Transfer guest handle only with transactional ownership. Theme/background stay device-local. If any guest history is local-only, locate the actual store and validate upload/rekey before promising migration. UID-scoped caches clear on switch and stale responses cannot repopulate old account.
- [ ] Tests: new/existing member, partial failure, pending scan, quota, duplicates, preferences, history ownership, legacy data. **Gate:** staging guest upgrade retains intended records/preferences once and no cross-account leak.

### B4. Real scan, results, History and awards

- [ ] Bind A2 to authenticated `POST /api/scan`: validate/compress image consistently, same key for same-photo retry (including timeout/409), new key on image change; indeterminate progress, dismiss without stale route, actionable 401/409/422/429/offline/timeout/5xx. Accepted work after dismissal reconciles from History. Never fabricate success.
- [ ] Read quota from `GET /api/scan?quota=true` and responses. Validate nonempty `scanId` and schema before A3. Add structured contains/may-contain evidence only with tested backend schema; free-text warnings stay generic. No barcode lookup until separately verified.
- [ ] Page `/api/history`, dedupe by `scanId`, cache by UID, reopen exact result, delete one through supported endpoint, clear local cache separately. Home, Passport and food medals derive from validated records. Check offline stale cache, refresh, deletion/relaunch/account switch.
- [ ] Backend/Flutter tests: retry/replay/quota/malformed result, pagination, deletion, first medal once, timezone boundary, account switch, old-data isolation. **Gate:** real staging camera/gallery scan appears once in History/Home/Passport/medal after restart.

### B5. Signing, CI, APK and real-device gate

- [ ] Keep `com.eatinformed.app`. Enable Google provider/test accounts in intended Firebase project; register **actual sideload/release signing SHA-1**, record SHA-256 where required. Play App Signing certificate is separate for Play installs. Backend Web OAuth client ID is token audience; Android client ID is not. No keystore, client secret, service-account material or tokens in repo/logs. [Firebase Android Google setup](https://firebase.google.com/docs/auth/android/google-signin).
- [ ] Run TypeScript typecheck/backend unit and Firebase emulator suite; Flutter analyzer, focused and supported full suite. Extend `.github/workflows/build-apk.yml`, build split ABIs from `main/` with pinned Flutter/Java 17 and locked dependencies. Check merged manifest/INTERNET, package/version/ABI, signature/cert, artifact SHA-256, commit and CI URL. Kotlin/R8 completion is not finished APK evidence.
- [ ] Install **correctly signed** candidate on physical Android: first Google signup, returning same UID, silent app-session restore, two-account switch/cancel, guest upgrade into new/existing member, logout/relaunch, expiry/offline and no browser foreground. Complete guest/member camera/gallery → analysis → History → Passport medal; repeat denied permission, unreadable label, quota exhausted and restart mid-upload. Test Waydroid with configured Play Services separately; missing Play Services has separate result.
- [ ] Actual APK UI matrix: 320/390/430 logical px, large text, cutout, keyboard, gesture/three-button nav, System/Light/Dark/AMOLED, blur/motion off, TalkBack, dock drag, sheet transition/focus and Passport pull/medal. Compare A0 screenshots and inspect `logcat` without private data.
- [ ] Evidence table separately marks fixture UI, Flutter unit/widget, backend emulator, local APK, CI APK, staging API, Waydroid and physical Android as **pass/fail/blocked**, with exact commands/exits, paths, commit and APK hash. **Gate:** only complete signed-device evidence supports live Google/release-ready claim.

## Review focus

1. Account switch during camera/network/photo load cannot update another UID; tests in A1/A2/B2/B4.
2. Interrupted guest migration resumes once with exact IDs/counts/quota/preferences, no duplicate medals/leak; B3/B4 tests.
3. Same-photo timeout/409/retry keeps one key/operation/history row/medal; changed photo gets new key; A2/B4 tests.
4. Unreadable or may-contain/no match never becomes allergen-free; A3/B4 tests.
5. Legacy backup, cache clear, per-scan deletion and reset never confuse gym data with food data; A5/B4 tests.

## Future verification commands and artifact format

From `main/`, after confirming the actual Flutter SDK/lockfile:

```sh
flutter --version
flutter pub get --enforce-lockfile
dart format --output=none --set-exit-if-changed lib test
flutter analyze --no-pub --no-fatal-infos --no-fatal-warnings
flutter test --no-pub test/food_onboarding_test.dart test/scanner_honesty_test.dart test/food_navigation_test.dart
flutter test --no-pub
```

Run new focused files first at each task. Read root `package.json` before selecting TypeScript/backend commands. CI is the Android split-APK build source. Inspect candidates with `apkanalyzer`/`aapt`, `apksigner verify --print-certs`, `sha256sum`, `adb install`, `adb shell uiautomator dump`, screenshots and `adb logcat`. Store raw output, exit code, SDK/device/API, commit, APK hash, screenshot paths and all failed/skipped checks. These are future instructions; this audit did not run them.

**Phase A done:** coherent frontend, established design/motion unchanged, visible actions working or honestly unavailable, fixture journey and test/visual evidence, validated resumable checkpoint; stop for review. **Phase B done:** native provider, secure session and migration, real scan/history/result/quota/food awards, signed split-ABI CI APK and staging plus physical-device evidence. Unverified OAuth, signing, backend or device state is blocked, not complete.
