# EatInformed — Full-stack source audit

**Snapshot:** eatinformed-main.zip (archive entries dated 2026-12-01; not a verified git commit).  **Audit date:** 2026-12-03.

**SHA-256:** `8f6cd884da6ae17c4994ad26d42a75c23650ef202fded5632584d952f2d4961e`

**Register:** 186 distinct observations: 49 risk, 127 confirmed, 10 gap.

## Scope and confidence

Read-only review of the supplied archive, with complete file inventory and focused inspection of active mobile shell, account lifecycle, onboarding, Passport, scanner, history, settings, repository, shared API, web scanner/auth/results, native Android configuration, CI and inherited self-host server. Source references below are checked against this snapshot. This is not a claim that every line in the entire inherited application or generated localization was manually reviewed. No source files changed. No Flutter SDK or Dart executable available; no APK built, browser/device run, Firebase production check, dependency CVE scan or performance benchmark performed. Prior audit documents are historical claims, not newly executed tests.

**Confirmed:** directly visible source behavior, contract mismatch, or maintainability defect; not necessarily reproduced on device. **Risk:** plausible failure path requiring the listed test or deployment evidence. **Gap:** missing capability/verification, not a confirmed runtime bug. **P0** security/release-stop candidate if exposed; **P1** high-priority correctness, safety, account/data issues; **P2** meaningful product quality/maintainability; **P3** cleanup. Severity is an engineering recommendation, not a measured exploit or outage.

## Architecture and user journeys

| Layer | Snapshot paths and responsibilities |
|---|---|
| Mobile | `mobile/lib/main.dart` → `app/eatinformed_app.dart` → `app/app_shell.dart`; `FitState` and `FoodRepository` |
| Auth | `food_auth_service.dart`, `native_google_auth.dart`, Android `AuthBridge.kt`; server challenge → native ID token → Firebase REST exchange |
| Scan | `scanner_sheet.dart` → `food_scan_service.dart` → `/api/scan` → Sharp, quota transaction, NVIDIA NIM, Firestore history |
| Website | Next.js `src/app/`, Firebase JS auth, `ImageUploadForm.tsx`, `ResultsDisplay.tsx` |
| Backend | Next.js route handlers `/api/auth`, `/api/profile`, `/api/history`, `/api/scan`; Firestore via Admin SDK |
| Legacy self-host | `mobile/server/`, `mobile/packages/sync/`, `mobile/selfhost/`, `mobile/compose.yaml`; separate from Firebase food backend |

### Expected versus actual

| Journey | Current behavior / weak point | Desired flow |
|---|---|---|
| Cold start | Awaits prefs, session restoration, global fitness state, Welcome and media before render | Bootstrap UI → restore identity → hydrate account state → show app with explicit offline state |
| Guest | Online anonymous creation during onboarding; signed-out also treated as guest | Explicit guest choice; same-device guest promotion migrates only owned data |
| Google new member | Credential Manager challenge/exchange, guest UID linking | Preserve verified same-UID history/preferences; show correct profile, then next onboarding step |
| Google existing member | Link conflict fallback signs into existing UID and leaves old guest records separate | Explicit explanation/consent; no silent cross-account merge; optional verified import policy |
| Onboarding | Six pages; final profile/allergies/preferences + Welcome | Draft persisted account-scoped; final commit consistent; no account state blockage if optional milestone fails |
| Scanner | Camera/gallery → analyze → server save → result | Bounded adaptive camera, recoverable submission state, consistent quota/retry and canonical response |
| History | Loads page on opening; refresh replaces local list | Account summary on startup; paginated canonical records + bounded offline cache |
| Passport | Inline food medal shelf, account-scoped local milestones, media and loaded count | Same visuals, reliable welcome, canonical account milestones, media ownership and explicit count |
| Settings | Global fit settings and local allergy updates | Preferences independent of fitness; immediate sync or visible pending state, clear auth choices |
| Website | Auth context, camera/upload, AI results/history | Same contract and account identity as app, camera reopen and durable idempotency |

## Release-stop priorities

1. Fix signed APK upgrade compatibility (EI register: universal vs split version codes); validate prior release before distributing. Do not uninstall to bypass downgrade.
2. Fix additive schema mismatch and evidence/provenance handling before claiming food-scanning completeness.
3. Fix explicit signed-out / guest / member state, guest UID migration and Welcome reconciliation.
4. Retire or harden legacy auth bridge and inherited self-host path. Check production exposure separately; no active exploitation inferred.
5. Implement reliable scan retry/idempotency and responsive scanner; fix website camera reopening and history truncation.
6. Complete account-scoped data deletion/retention and accurate privacy documentation.

## Welcome achievement — targeted diagnosis

`mobile/lib/main.dart` marks Welcome at startup if global `fit.onboarded` is true. `onboarding_screen.dart::_finish` marks it before completion. `settings_screen.dart` marks it on successful sign-in. `food_contracts.dart::setAccount` clears local earned records on UID change. `food_auth_service.dart::_adoptGuestIdentity` preserves local allergy draft and media but does not migrate achievement map. Therefore an already onboarded local/signed-out guest promoted to a server UID can lose the earned Welcome state until a later reconciliation (e.g. restart). A normal fresh onboarding with a valid guest UID should mark Welcome, so a missing shelf or missing medal in that exact path is not established solely by this code. The separate `FoodMedalShelf` listens to `FoodRepository`; verify actual screenshot/device state before attributing rendering failure to layout.

Suggested fix: split session state from account state, add `reconcileMilestones(ownerUid, onboardingCompleted)` on completed identity transition, migrate only verified same-device guest records, keep `welcome` stable, persist account-specific onboarding event, and make unlock notification optional/non-blocking. Add source-contract and widget tests, then physical signed APK reproduction.

## Register totals

| Priority | Count |
|---|---:|
| P1 | 46 |
| P2 | 137 |
| P3 | 3 |

| Area | Count |
|---|---:|
| App/account | 23 |
| App/achievements | 10 |
| App/scanner | 15 |
| App/history | 19 |
| App/UI | 16 |
| App/architecture | 18 |
| App/release | 3 |
| Backend/auth | 13 |
| Backend/profile | 5 |
| Backend/scan | 17 |
| Backend/history | 5 |
| Website/scanner | 12 |
| Website/auth | 5 |
| Website/results | 2 |
| Website/privacy | 2 |
| Legacy/selfhost | 8 |
| Build/testing | 11 |
| Website/history | 2 |

## Detailed issue register

Each entry has a primary file and verified first matching line, root cause/evidence, proposed change, and an acceptance check. Related paths appear in the impact/fix text where necessary. Line numbers refer only to this ZIP.

### App/account

#### EI-001 · P1 · Risk — Welcome lost when guest UID changes

**File:** `mobile/lib/services/food_auth_service.dart:283`

**Source anchor:** `final localDraft =`

**Problem / impact:** Guest adoption only carries allergies and media; setAccount clears milestones and scans. An onboarded local/signed-out guest can gain a new UID when first opening Scan or History, with no welcome migration.

**Suggested fix:** Migrate only verified same-device local guest data atomically; reconcile welcome after account adoption, not just startup; never copy between unrelated member UIDs.

**Acceptance test:** Complete onboarding, force local-to-Firebase guest adoption, assert Welcome stays earned and no member data leaks.

#### EI-002 · P1 · Confirmed — Signed-out is also a guest

**File:** `mobile/lib/models/food_contracts.dart:82`

**Source anchor:** `static const FoodAccount signedOut`

**Problem / impact:** Signed-out has isGuest true and ensureGuestSession may silently create an anonymous user during navigation. Explicit logout is not a durable signed-out UX boundary.

**Suggested fix:** Use explicit session modes; distinguish signed-out from anonymous guest; require deliberate Continue as guest.

**Acceptance test:** Logout, open history/scan, verify no network guest creation until user chooses it.

#### EI-003 · P1 · Risk — Startup can fail on achievement persistence

**File:** `mobile/lib/main.dart:42`

**Source anchor:** `if (fit.onboarded) await FoodRepository.instance.markWelcome()`

**Problem / impact:** markWelcome rethrows storage errors before runApp; an unwritable preference store can prevent rendering the app.

**Suggested fix:** Render a recoverable bootstrap screen; handle achievement persistence errors without blocking startup.

**Acceptance test:** Inject a failed preferences write and verify startup reaches a retryable UI.

#### EI-004 · P1 · Confirmed — Welcome granted to signed-out bucket

**File:** `mobile/lib/main.dart:42`

**Source anchor:** `if (fit.onboarded) await FoodRepository.instance.markWelcome()`

**Problem / impact:** Global onboarding boolean is used for whichever identity is restored, including signed-out. This is not proof that that account completed onboarding.

**Suggested fix:** Make account eligibility explicit, exclude signed-out and record an account-level onboarding event.

**Acceptance test:** Cold start explicitly signed out; no signed-out achievements written.

#### EI-005 · P1 · Confirmed — Returning user may lose allergy preferences

**File:** `mobile/lib/screens/onboarding_screen.dart:109`

**Source anchor:** `FoodRepository.instance.setAllergies(_allergies)`

**Problem / impact:** The guest path never hydrates the onboarding draft from the repository; finishing replaces it with initially empty choices. Returning interrupted onboarding can also discard selections.

**Suggested fix:** Hydrate account-scoped draft after auth on both paths; distinguish untouched from explicit empty.

**Acceptance test:** Seed guest allergies, interrupt onboarding, resume and finish without edits; values unchanged.

#### EI-006 · P1 · Risk — Google response overwrites dirty allergies

**File:** `mobile/lib/services/food_auth_service.dart:187`

**Source anchor:** `repo.setAllergies(`

**Problem / impact:** Authentication unconditionally applies the server list with edited false; a linked guest with unsynced preferences may lose local choices.

**Suggested fix:** Merge based on explicit dirty state and account-link semantics; prompt when existing-account conflicts occur.

**Acceptance test:** Link guest with unsynced allergy; ensure it survives or a conflict is shown.

#### EI-007 · P1 · Risk — Profile save can race logout

**File:** `mobile/lib/services/food_auth_service.dart:274`

**Source anchor:** `await prefs.setString('auth_user', jsonEncode(updated.toJson()))`

**Problem / impact:** saveProfile checks UID after HTTP but persists outside the session write queue; logout or switch during awaits may restore stale account metadata.

**Suggested fix:** Use generation-bound profile commit in same auth coordinator; recheck generation before persistence.

**Acceptance test:** Delay PATCH completion while logging out/switching, verify next launch stays correct.

#### EI-008 · P1 · Risk — Session is persisted in multiple independent writes

**File:** `mobile/lib/services/food_auth_service.dart:319`

**Source anchor:** `await _secure.write(key: 'auth_refresh_token'`

**Problem / impact:** Crash or failed secure storage between refresh token, UID, expiry and token writes can produce inconsistent credentials.

**Suggested fix:** Use a versioned single secure session envelope with recovery and atomic account metadata reconciliation.

**Acceptance test:** Interrupt each persistence step and restore only coherent identity.

#### EI-009 · P1 · Risk — Onboarding requires internet even for local setup

**File:** `mobile/lib/screens/onboarding_screen.dart:79`

**Source anchor:** `await FoodAuthService.instance.ensureGuestSession()`

**Problem / impact:** Continue as guest waits for a network session before moving to the next page; offline first launch cannot reach the guide or local settings.

**Suggested fix:** Permit local onboarding, require online authentication only for scan/history, clearly show offline state.

**Acceptance test:** Airplane-mode fresh install can browse locally, scans explain connection requirement.

#### EI-010 · P1 · Confirmed — Guest default account details reset on restore

**File:** `mobile/lib/services/food_auth_service.dart:286`

**Source anchor:** `FoodAccount(uid: uid, isGuest: true)`

**Problem / impact:** Restoration reconstructs an anonymous account with default name/handle and no photo URL rather than using a durable guest account profile.

**Suggested fix:** Keep a single account-scoped local profile for guests, preserving locked-name policy and media.

**Acceptance test:** Restart guest; display name and avatar semantics remain consistent.

#### EI-011 · P1 · Confirmed — Welcome failure can interrupt post-login presentation

**File:** `mobile/lib/screens/settings_screen.dart:193`

**Source anchor:** `await FoodRepository.instance.markWelcome()`

**Problem / impact:** Settings waits for markWelcome before account media switch and subsequent UI synchronization, although auth has already succeeded.

**Suggested fix:** Commit auth and account UI first; reconcile milestone asynchronously with retry and independent error state.

**Acceptance test:** Force milestone write failure during sign-in; authenticated profile still displays.

#### EI-012 · P1 · Risk — Navigation after disposed onboarding

**File:** `mobile/lib/screens/onboarding_screen.dart:800`

**Source anchor:** `_name.text = serverAcc.name;`

**Problem / impact:** Google path calls _go after async auth/media without mounted guard on the controller call; route disposal may cause invalid controller access.

**Suggested fix:** Check mounted and operation generation immediately before all UI changes and navigation.

**Acceptance test:** Dispose onboarding during Google exchange; no controller errors or late navigation.

#### EI-013 · P2 · Confirmed — Avatar selection commits before onboarding completion

**File:** `mobile/lib/screens/onboarding_screen.dart:164`

**Source anchor:** `setState(() => fit.setProfilePhoto(bytes))`

**Problem / impact:** The photo is written into global fit state immediately rather than into draft, so abandoning onboarding can leave edited media behind.

**Suggested fix:** Use draft avatar bytes; commit on finish or offer explicit save.

**Acceptance test:** Pick avatar then cancel onboarding; original avatar preserved.

#### EI-014 · P1 · Risk — Media switch is not transactional

**File:** `mobile/lib/services/food_account_media.dart:28`

**Source anchor:** `await prefs.setString(_owner, uid)`

**Problem / impact:** Several awaited writes and global fit mutations occur without owner generation checks. Concurrent identity switches could apply stale media.

**Suggested fix:** Serialize account transitions and store/load media using immutable UID snapshot; guard all commits.

**Acceptance test:** Rapidly switch A→B→A with delayed preferences, verify correct avatar and cover.

#### EI-015 · P2 · Confirmed — Media duplication in SharedPreferences

**File:** `mobile/lib/services/food_account_media.dart:22`

**Source anchor:** `await prefs.setString(_avatar(uid), fit.profile.photo)`

**Problem / impact:** Avatar and cover are base64 in global fit profile and duplicated per UID, increasing preferences size and serialization cost.

**Suggested fix:** Use account-specific image files plus lightweight metadata; migrate existing base64 values.

**Acceptance test:** Compare stored size and startup with large cover/avatar before and after migration.

#### EI-016 · P1 · Confirmed — Guest reset is local-only

**File:** `mobile/lib/services/food_auth_service.dart:475`

**Source anchor:** `await FoodRepository.instance.reset()`

**Problem / impact:** Reset removes local cache and signs out, not Firebase Auth identity, history, profile, quota or operations. Previous cloud data may become inaccessible but is not erased.

**Suggested fix:** Label action accurately; implement authenticated server guest deletion or clearly separate reset and deletion.

**Acceptance test:** Reset guest with server history; verify explicit consent and server deletion policy.

#### EI-017 · P2 · Confirmed — Guest and signed-out share metadata cleanup

**File:** `mobile/lib/models/food_contracts.dart:431`

**Source anchor:** `if (acc.isGuest) {`

**Problem / impact:** setAccount removes auth_user for both guest and signed-out because only isGuest controls it, blurring session state and storage.

**Suggested fix:** Use distinct persistence schema for guest, member, signed-out and offline; avoid boolean overload.

**Acceptance test:** Round-trip every AccountState and verify identity fields.

#### EI-018 · P2 · Risk — Production OAuth client ID hardwired

**File:** `mobile/lib/services/native_google_auth.dart:40`

**Source anchor:** `defaultValue: '20642821475-`

**Problem / impact:** Public client ID is not a secret, but alternate Firebase projects can silently target wrong audience when no dart-define is supplied.

**Suggested fix:** Supply environment-specific client ID via CI and validate it against build Firebase configuration.

**Acceptance test:** Build staging and production with distinct IDs; verify token audience on each.

#### EI-019 · P2 · Confirmed — Native login Android-only

**File:** `mobile/lib/services/native_google_auth.dart:50`

**Source anchor:** `if (defaultTargetPlatform != TargetPlatform.android)`

**Problem / impact:** Unsupported platforms throw; pubspec describes Android and iOS while only Android native integration is present in snapshot.

**Suggested fix:** Advertise Android-only until other platform flows are implemented or hide unavailable actions.

**Acceptance test:** Unsupported platform shows deliberate disabled state, not exception toast.

#### EI-020 · P2 · Confirmed — Misleading authentication method name

**File:** `mobile/lib/services/food_auth_service.dart:92`

**Source anchor:** `Future<String> ensureGuestSession()`

**Problem / impact:** Method returns member tokens too and can create anonymous accounts; callers cannot infer whether identity will change.

**Suggested fix:** Rename to ensureAuthenticatedSession; separate createGuestSession and requireMemberSession.

**Acceptance test:** Callers explicitly specify allowed session transitions.

### App/achievements

#### EI-021 · P1 · Confirmed — Additive Detective cannot be earned via normal API

**File:** `mobile/lib/services/food_scan_service.dart:261`

**Source anchor:** `additives: (data['additives']`

**Problem / impact:** Backend schema and prompt omit additives; Flutter defaults to empty and milestone evaluator requires nonempty additives. Fixture tests can supply field absent in real responses.

**Suggested fix:** Add versioned additive evidence schema shared by clients, or derive validated additive IDs from ingredients using catalog; require source evidence.

**Acceptance test:** Real backend-contract fixture with known additive unlocks achievement; no additive does not.

#### EI-022 · P1 · Confirmed — No cloud achievement source of truth

**File:** `mobile/lib/models/food_contracts.dart:326`

**Source anchor:** `final Map<String, DateTime> _earnedMilestones`

**Problem / impact:** Achievements are only SharedPreferences; backend routes expose profile/history/scan/auth, no achievement persistence.

**Suggested fix:** Persist idempotent milestone events per UID or derive on backend from canonical events; merge local legacy unlocks with validation.

**Acceptance test:** Earn on device A; login on B and verify same unlocks and original earned dates.

#### EI-023 · P1 · Confirmed — Food backup omits achievements

**File:** `mobile/lib/services/food_backup.dart:8`

**Source anchor:** `'scans': repository.scans`

**Problem / impact:** Backup includes owner, allergies and scans but not earned milestone metadata. Restore cannot preserve Welcome or unlock times.

**Suggested fix:** Version backup format with earned IDs and timestamps; validate supported IDs and ownership.

**Acceptance test:** Export then restore on empty same account; timestamps and earned status survive.

#### EI-024 · P2 · Confirmed — Incorrect historical unlock timestamps

**File:** `mobile/lib/models/food_contracts.dart:582`

**Source anchor:** `final now = DateTime.now();`

**Problem / impact:** Reconstruction from old history uses current time rather than scan occurrence time; dates differ across installations.

**Suggested fix:** Compute from canonical first qualifying event timestamps or store award events.

**Acceptance test:** Import 2025 scan in 2026; First Scan earned date follows defined policy.

#### EI-025 · P2 · Confirmed — Label Master based on cached records

**File:** `mobile/lib/models/food_contracts.dart:589`

**Source anchor:** `if (_scans.length >= 5`

**Problem / impact:** Achievement threshold is number of locally loaded scans, not all-time verified scan events; deletion/cache clearing before unlock changes outcome.

**Suggested fix:** Define lifetime versus currently retained scans explicitly; use server count/event ledger.

**Acceptance test:** Five successful scans with a deletion or partial cache behave according to documented policy.

#### EI-026 · P2 · Confirmed — Wrong unlock instruction for Welcome

**File:** `mobile/lib/widgets/food_medal_shelf.dart:78`

**Source anchor:** `Locked · Scan food labels to earn`

**Problem / impact:** All locked medals show same scan-label instruction although Welcome requires onboarding.

**Suggested fix:** Define unlock hint per milestone, including Welcome completion/reconciliation.

**Acceptance test:** Open each locked milestone; its condition is correct and localized.

#### EI-027 · P2 · Risk — Fixed achievement shelf height

**File:** `mobile/lib/widgets/food_medal_shelf.dart:110`

**Source anchor:** `height: 82`

**Problem / impact:** 54px icon plus label and spacing occupy fixed shelf, risking clipping with large fonts or translations.

**Suggested fix:** Use adaptive content height and flexible label; test large text and RTL.

**Acceptance test:** No overflow or clipped milestone titles at 1.5× text and 320dp.

#### EI-028 · P2 · Confirmed — Hardcoded US-style earned dates

**File:** `mobile/lib/widgets/food_medal_shelf.dart:76`

**Source anchor:** `Earned on ${milestone.earnedAt!.month}`

**Problem / impact:** Date formatting ignores selected language and regional convention.

**Suggested fix:** Use locale-aware DateFormat and localized strings.

**Acceptance test:** en-IN, hi-IN and de date formatting follow locale.

#### EI-029 · P2 · Confirmed — Achievement identifier mismatches title

**File:** `mobile/lib/models/food_contracts.dart:312`

**Source anchor:** `id: 'grocery_pro'`

**Problem / impact:** Legacy-style grocery_pro ID is displayed as Label Master; debugging and analytics vocabulary inconsistent.

**Suggested fix:** Use canonical semantic ID for new code with backward-compatible alias/migration; never invalidate existing unlocks.

**Acceptance test:** Old grocery_pro records still resolve to Label Master after migration.

#### EI-030 · P2 · Gap — No unlock celebration in active food shelf

**File:** `mobile/lib/widgets/food_medal_shelf.dart:96`

**Source anchor:** `class FoodMedalShelf`

**Problem / impact:** Shelf displays earned state and detail sheet but has no unlock event notification. Existing fitness award overlay is not a food award mechanism.

**Suggested fix:** Emit food milestone-unlocked event, show nonblocking reduced-motion-aware celebration if desired; don't add a separate screen unless needed.

**Acceptance test:** First onboarding completion and first scan show one celebration each, never on every launch.

### App/scanner

#### EI-031 · P1 · Risk — Camera viewfinder can overflow short layouts

**File:** `mobile/lib/screens/scanner_sheet.dart:403`

**Source anchor:** `aspectRatio: 0.9`

**Problem / impact:** Non-flex AspectRatio in Column under 90% viewport cap plus fixed controls/header. Landscape or short windows can exceed available height.

**Suggested fix:** Use LayoutBuilder and Flexible/Expanded preview with bounded aspect-preserving crop; scroll secondary instructions if needed.

**Acceptance test:** 320×568, landscape, tablet, keyboard/system insets: no overflow and shutter visible.

#### EI-032 · P1 · Confirmed — Completed failed scans cannot retry same photo

**File:** `mobile/lib/screens/scanner_sheet.dart:297`

**Source anchor:** `_submissionKey ??=`

**Problem / impact:** Backend stores terminal error for key; mobile retains same key until new photo/retake, so retrying Analyze replays terminal error indefinitely.

**Suggested fix:** Keep key for ambiguous transport/pending; rotate for explicitly new attempt after terminal failure, respecting quota.

**Acceptance test:** Simulate provider 502, retry same photo intentionally; new key only when terminal state known.

#### EI-033 · P1 · Risk — Scanner close during analysis drops local result

**File:** `mobile/lib/screens/scanner_sheet.dart:316`

**Source anchor:** `Navigator.of(context).pop();`

**Problem / impact:** Sheet can be dismissed; mounted check discards result even if server completed and charged quota. History may recover it but user sees no result.

**Suggested fix:** Prevent accidental dismissal while submitting or move operation into app-level controller and surface completion in history.

**Acceptance test:** Dismiss while request pending; completed server result remains discoverable with status.

#### EI-034 · P2 · Risk — Synchronous filesystem call on UI isolate

**File:** `mobile/lib/screens/scanner_sheet.dart:276`

**Source anchor:** `File(path).existsSync()`

**Problem / impact:** Checking file existence synchronously blocks Flutter main isolate, usually briefly but avoidable on slow storage.

**Suggested fix:** Use await File(path).exists and handle disposal after await.

**Acceptance test:** Slow filesystem simulation does not block input or render.

#### EI-035 · P2 · Confirmed — Captured preview hides edges of label

**File:** `mobile/lib/screens/scanner_sheet.dart:412`

**Source anchor:** `Image.file(File(_capturedPath!), fit: BoxFit.cover)`

**Problem / impact:** Cover crop is applied to preview while full photo is uploaded. User cannot inspect all corners in preview, including allergen text.

**Suggested fix:** Keep live crop for framing but add contain/zoom mode for captured photo with full boundaries.

**Acceptance test:** Photograph label with edge text; user can inspect full image before sending.

#### EI-036 · P2 · Risk — Camera capture quality fixed

**File:** `mobile/lib/screens/scanner_sheet.dart:122`

**Source anchor:** `ResolutionPreset.high`

**Problem / impact:** Single preset may make tiny ingredients unreadable; device-specific high resolution and preview size vary.

**Suggested fix:** Benchmark high versus veryHigh; allow document crop/zoom while capping upload size.

**Acceptance test:** Measure OCR field accuracy for small-font labels on low/mid/high devices.

#### EI-037 · P2 · Confirmed — Quota read errors hidden

**File:** `mobile/lib/screens/scanner_sheet.dart:60`

**Source anchor:** `Future<void> _loadQuota()`

**Problem / impact:** Catch swallows failure and shows no state, so user cannot distinguish loading, offline, or unavailable allowance.

**Suggested fix:** Add typed quota state with retry and stale timestamp.

**Acceptance test:** Offline scanner displays unavailable quota rather than misleading empty header.

#### EI-038 · P2 · Confirmed — Quota header lacks reset time

**File:** `mobile/lib/screens/scanner_sheet.dart:380`

**Source anchor:** `scans remaining of`

**Problem / impact:** Only remaining/limit displayed; server includes nextAvailableAt and retryAfterSeconds.

**Suggested fix:** Show localized countdown/next available time when exhausted and disable costly repeat attempts.

**Acceptance test:** Four guest attempts then display next reset without submitting again.

#### EI-039 · P2 · Risk — Torch UI race

**File:** `mobile/lib/screens/scanner_sheet.dart:185`

**Source anchor:** `await c.setFlashMode`

**Problem / impact:** Multiple fast taps can race native flash mode updates; no in-flight guard and state may outlive disposed controller.

**Suggested fix:** Serialize torch transitions and verify controller generation before updating.

**Acceptance test:** Rapid taps plus backgrounding do not leave stale torch icon.

#### EI-040 · P2 · Risk — Android gallery process-death recovery missing in this flow

**File:** `mobile/lib/screens/scanner_sheet.dart:236`

**Source anchor:** `final file = await picker.pickImage(`

**Problem / impact:** No retrieveLostData in scanner or startup path inspected; Android may kill activity while picker runs.

**Suggested fix:** Add startup/picker lost-data recovery and explicit user confirmation to reopen draft.

**Acceptance test:** Simulate activity destruction while gallery open; recover selected file or clearly cancel.

#### EI-041 · P2 · Confirmed — Size limit enforced after allocation

**File:** `mobile/lib/services/food_scan_service.dart:190`

**Source anchor:** `final source = await imageFile.readAsBytes();`

**Problem / impact:** Reads complete file into memory before 20MB check, risking pressure from very large gallery files.

**Suggested fix:** Check File.length first and enforce bounded input during decode.

**Acceptance test:** Select 100MB file; rejected before allocating entire payload.

#### EI-042 · P2 · Confirmed — Valid images depend on filename extension

**File:** `mobile/lib/services/food_scan_service.dart:197`

**Source anchor:** `switch (imageFile.path.toLowerCase().split('.').last)`

**Problem / impact:** Content may be valid but temp URI/file name lacks extension; extension cannot validate bytes.

**Suggested fix:** Use magic-byte/content decoder validation and allow valid camera/gallery formats according to policy.

**Acceptance test:** Valid JPEG with extensionless name accepted; invalid JPEG bytes rejected.

#### EI-043 · P2 · Confirmed — Repeated normalization for same retry

**File:** `mobile/lib/services/food_scan_service.dart:203`

**Source anchor:** `final bytes = await compute(_normalizeLabelPhoto, source);`

**Problem / impact:** Each retry re-reads and re-encodes photo; CPU overhead and if bytes differ, idempotency conflict.

**Suggested fix:** Cache normalized bytes/digest for draft lifetime; clear on retake or account change.

**Acceptance test:** Retry same photo uses identical payload bytes and avoids duplicate decode.

#### EI-044 · P2 · Confirmed — No shared HTTP connection pool

**File:** `mobile/lib/services/food_scan_service.dart:137`

**Source anchor:** `final client = HttpClient()..connectionTimeout`

**Problem / impact:** Auth, quota, history and scan instantiate/force-close clients per operation. Repeated TLS connections increase latency.

**Suggested fix:** Use injected shared transport with lifecycle, per-call timeout and cancellation.

**Acceptance test:** Measure cold/warm requests; verify connection reuse and no token cross-account.

#### EI-045 · P2 · Confirmed — Unbounded response buffering

**File:** `mobile/lib/services/food_scan_service.dart:144`

**Source anchor:** `response.transform(utf8.decoder).join()`

**Problem / impact:** Client joins full response without byte cap before decoding; backend expected bounded but intermediary/error bodies can be unexpectedly large.

**Suggested fix:** Bound streamed responses by endpoint and map invalid JSON to safe typed error.

**Acceptance test:** Oversized/malformed response fails without memory spike.

### App/history

#### EI-046 · P1 · Confirmed — First-page refresh replaces full local cache

**File:** `mobile/lib/models/food_contracts.dart:494`

**Source anchor:** `void applyServerHistoryPage`

**Problem / impact:** replace clears existing records and image paths not included in server records, discards older loaded pages and backup-only cache until paginated again.

**Suggested fix:** Separate remote page index from cache; merge by ID, preserve local image metadata, reconcile deletion with explicit server semantics.

**Acceptance test:** Refresh after loading 150 scans; older records and local thumbnails remain accessible.

#### EI-047 · P2 · Confirmed — Server totalScans ignored

**File:** `mobile/lib/services/food_scan_service.dart:17`

**Source anchor:** `class FoodHistoryPage`

**Problem / impact:** GET returns totalScans but FoodHistoryPage only stores scans and cursor. Home/Passport count loaded subset rather than account total.

**Suggested fix:** Include account total and cache count as separate fields; label counters accordingly.

**Acceptance test:** With 150 server scans, first page displays account total 150 and cached 100.

#### EI-048 · P2 · Confirmed — Home count describes local cache not account

**File:** `mobile/lib/screens/home_screen.dart:94`

**Source anchor:** `FoodRepository.instance.scans.length`

**Problem / impact:** Even with server history present, fresh install can show zero until History is opened. Product experience is misleading if interpreted as total.

**Suggested fix:** Hydrate summary on session restore, show cached and total distinctly.

**Acceptance test:** Sign into existing member without opening History; account count correct or loading state.

#### EI-049 · P2 · Confirmed — Search operates on loaded pages

**File:** `mobile/lib/screens/scan_history_screen.dart:24`

**Source anchor:** `_searchQuery`

**Problem / impact:** Search uses current repository scans, not full backend collection; old product may be absent until Load more.

**Suggested fix:** Clearly label local search scope or add server-side indexed search with pagination.

**Acceptance test:** Search known record on second page; UI either finds it or clearly says only loaded scans searched.

#### EI-050 · P2 · Risk — Concurrent refresh not fully guarded

**File:** `mobile/lib/screens/scan_history_screen.dart:37`

**Source anchor:** `if (_loadingMore`

**Problem / impact:** Replace path is not blocked by _loadingHistory; out-of-order first-page requests can overwrite newer results.

**Suggested fix:** Use request generation and single-flight refresh; dedupe concurrent page requests.

**Acceptance test:** Return two refresh requests out of order; latest result wins.

#### EI-051 · P2 · Confirmed — Delete lacks per-record pending guard

**File:** `mobile/lib/screens/scan_history_screen.dart:60`

**Source anchor:** `Future<void> _deleteScan`

**Problem / impact:** Repeated taps can send duplicate deletes and later 404 error even after successful deletion.

**Suggested fix:** Track deleting IDs and make delete idempotent; disable confirmation while pending.

**Acceptance test:** Double-confirm same scan; one operation, no misleading error.

#### EI-052 · P2 · Risk — Result screen can save into switched account

**File:** `mobile/lib/screens/food_result_screen.dart:438`

**Source anchor:** `FoodRepository.instance.addScan(result)`

**Problem / impact:** Result has no owner UID and Save action only checks scan ID and fixture; stale result route could be active after identity change.

**Suggested fix:** Attach owner UID to result and validate current session on every save; preferably remove manual save for already-server-persisted scans.

**Acceptance test:** Open result for A, switch to B via test harness, attempt save; rejected.

#### EI-053 · P2 · Confirmed — Local and server scan timestamps differ

**File:** `mobile/lib/services/food_scan_service.dart:272`

**Source anchor:** `scannedAt: DateTime.now()`

**Problem / impact:** Mobile uses completion time; history uses backend reservation timestamp, causing reorder/time differences after refresh.

**Suggested fix:** Return canonical timestamp in API and use it everywhere; distinguish submitted/completed if needed.

**Acceptance test:** Scan with 30-second delay; live and refreshed history timestamps match.

#### EI-054 · P2 · Confirmed — Duplicated response mapping

**File:** `mobile/lib/services/food_scan_service.dart:59`

**Source anchor:** `final nutrition = result['nutrition'];`

**Problem / impact:** History parsing and scan parsing duplicate nutrition flattening and fallback behavior, increasing contract drift.

**Suggested fix:** Implement one typed ScanResponse decoder for live and historical records.

**Acceptance test:** Same backend payload decodes identically through both paths.

#### EI-055 · P2 · Confirmed — Nutrition values lose structured basis

**File:** `mobile/lib/services/food_scan_service.dart:233`

**Source anchor:** `nutritionMap['${item['nutrient']}`

**Problem / impact:** Flattened map combines label and basis as English strings and overwrites duplicate nutrient names; raw text discarded if map nonempty.

**Suggested fix:** Persist typed nutrient list, raw evidence and serving size; localize presentation at render time.

**Acceptance test:** Duplicate labels and multiple bases round-trip without loss.

#### EI-056 · P2 · Confirmed — Rating representation inconsistent

**File:** `mobile/lib/models/food_contracts.dart:179`

**Source anchor:** `final String? healthRating;`

**Problem / impact:** Model comment says A–E while backend/mobile actual rating is numeric 0–5 formatted as string.

**Suggested fix:** Use nullable double with scale metadata; rename rating; migrate legacy strings.

**Acceptance test:** 0, 4.5, null and legacy values display correctly without parsing ambiguity.

#### EI-057 · P2 · Confirmed — Decoder invents invalid scan ID

**File:** `mobile/lib/models/food_contracts.dart:241`

**Source anchor:** `scanId: j['scanId'] as String? ??`

**Problem / impact:** Missing ID becomes time-based scan-..., later rejected by repository; malformed cache silently disappears.

**Suggested fix:** Reject invalid server IDs explicitly; use separate local draft ID type.

**Acceptance test:** Malformed response produces typed validation failure, never fake ID.

#### EI-058 · P2 · Confirmed — Scan persistence failure silently ignored

**File:** `mobile/lib/models/food_contracts.dart:407`

**Source anchor:** `void _persistScans()`

**Problem / impact:** Queue catches error and setString return values are ignored; UI appears saved despite local write failure.

**Suggested fix:** Expose persistence state, check return values, retry and keep cloud as canonical.

**Acceptance test:** Simulated storage failure shows cache warning and reload can recover.

#### EI-059 · P2 · Confirmed — Entire history serialized on every mutation

**File:** `mobile/lib/models/food_contracts.dart:409`

**Source anchor:** `jsonEncode(_scans.map((s)`

**Problem / impact:** O(n) serialization and preference rewrite on every insert/delete; large history hurts UI isolate and disk writes.

**Suggested fix:** Use SQLite or indexed local storage for scan rows; keep SharedPreferences for small flags.

**Acceptance test:** Benchmark 100/1000/10000 records and show bounded single-row write time.

#### EI-060 · P2 · Risk — Corrupt record aborts entire load

**File:** `mobile/lib/models/food_contracts.dart:403`

**Source anchor:** `debugPrint('FoodRepository.load error:`

**Problem / impact:** Single parse failure can prevent remaining scans, allergies or milestones hydration, with only debug output.

**Suggested fix:** Parse each record independently, quarantine bad rows, recover user-facing state.

**Acceptance test:** One corrupt cached row does not hide valid rows or welcome state.

#### EI-061 · P2 · Risk — Large backup imports repeatedly rewrite history

**File:** `mobile/lib/services/food_backup.dart:16`

**Source anchor:** `raw.length > 10000`

**Problem / impact:** Loop calls addScan (each persists and notifies); 10000 records creates quadratic serialization and queue pressure.

**Suggested fix:** Validate upfront, bulk merge once, persist transactionally, single notification.

**Acceptance test:** Import 10000 records under measured memory/time budget.

#### EI-062 · P2 · Risk — Restore applies edits before durable commit

**File:** `mobile/lib/services/food_backup.dart:33`

**Source anchor:** `repository.setAllergies(FoodAllergies.fromJson`

**Problem / impact:** Changes are visible before persistLocalSnapshot success; this function itself has no rollback, caller may have safeguards.

**Suggested fix:** Stage full validated snapshot then atomically commit or roll back; integration test actual caller.

**Acceptance test:** Force final write failure and verify no partial restored data survives.

#### EI-063 · P2 · Risk — Backup accepts syntactically valid fabricated scan IDs

**File:** `mobile/lib/services/food_backup.dart:24`

**Source anchor:** `scan.isFixture`

**Problem / impact:** Local imports validate ID shape only, not server ownership/existence; imported rows can unlock local achievements.

**Suggested fix:** Mark imported records unverified until reconciled with server; do not reward verified-only achievements from them.

**Acceptance test:** Import fabricated 64-hex ID; no verified milestone unlock.

### App/UI

#### EI-064 · P2 · Confirmed — System font accessibility capped

**File:** `mobile/lib/app/eatinformed_app.dart:16`

**Source anchor:** `maxTextScale = 1.15`

**Problem / impact:** App clamps system text scaling to 1.15, limiting accessibility for low-vision users.

**Suggested fix:** Support larger text and fix adaptive layouts; if needed use targeted caps only for decorative text.

**Acceptance test:** 200% OS text scale keeps key actions readable without clipping.

#### EI-065 · P2 · Risk — Medal detail sheet has no scrolling

**File:** `mobile/lib/widgets/food_medal_shelf.dart:21`

**Source anchor:** `mainAxisSize: MainAxisSize.min`

**Problem / impact:** Fixed padding/Column and long translated content can exceed viewport height.

**Suggested fix:** Use scrollable sheet body and bottom safe area; keep Done reachable.

**Acceptance test:** Small landscape and large fonts can scroll to Done.

#### EI-066 · P2 · Confirmed — English-only onboarding errors

**File:** `mobile/lib/screens/onboarding_screen.dart:93`

**Source anchor:** `Could not start a guest session`

**Problem / impact:** Hardcoded copy bypasses ARB localization despite many supported languages.

**Suggested fix:** Add ARB keys for active errors, headings, actions and hints; regenerate translations.

**Acceptance test:** Hindi/Arabic/Spanish onboarding contains no unintended English.

#### EI-067 · P2 · Confirmed — English-only scanner instructions

**File:** `mobile/lib/screens/scanner_sheet.dart:374`

**Source anchor:** `Aim at ingredients or nutrition facts`

**Problem / impact:** Permission, camera, quota and action copy use literals mixed with localized title.

**Suggested fix:** Move active scanner strings and plural counts into ARB.

**Acceptance test:** Scanner runs in hi/es/ar with correct plural and layout.

#### EI-068 · P2 · Confirmed — English-only history states

**File:** `mobile/lib/screens/scan_history_screen.dart:287`

**Source anchor:** `No matching scans found.`

**Problem / impact:** Search/empty/delete/cache dialogs not consistently localized.

**Suggested fix:** Localize state and error strings, count pluralization.

**Acceptance test:** Switch language and verify history dialogs and empty states.

#### EI-069 · P2 · Confirmed — Milestone catalog stores English display text

**File:** `mobile/lib/models/food_contracts.dart:295`

**Source anchor:** `title: 'Welcome'`

**Problem / impact:** Domain objects embed English title/description rather than stable IDs mapped to localization.

**Suggested fix:** Store localization keys or resolve text in presentation layer.

**Acceptance test:** All four medals translated and IDs unchanged.

#### EI-070 · P2 · Confirmed — Settings account status English-only

**File:** `mobile/lib/screens/settings_screen.dart:152`

**Source anchor:** `Google Member (Offline / Unverified)`

**Problem / impact:** Account-state strings hardcoded, mixed with translated settings surface.

**Suggested fix:** Map AccountState to localized UI labels and typed error messages.

**Acceptance test:** Arabic and Hindi account states correctly translated.

#### EI-071 · P2 · Confirmed — Inherited peach accent remains

**File:** `mobile/lib/theme/app_colors.dart:72`

**Source anchor:** `accent: Color(0xFFD9A184)`

**Problem / impact:** Dark and AMOLED themes use peach/gold values; previous product direction is light green accent while retaining neutrals and warning colors.

**Suggested fix:** Replace only brand accent roles after contrast testing; leave surfaces and severity tokens intact.

**Acceptance test:** Theme snapshots light/dark/AMOLED; warning colors distinct; brand accent consistent.

#### EI-072 · P3 · Confirmed — Theme roles named after legacy aesthetic

**File:** `mobile/lib/theme/app_colors.dart:41`

**Source anchor:** `final Color ember;`

**Problem / impact:** ember, brass, sage, heatEmpty mix aesthetic and semantic meaning, causing inconsistent use.

**Suggested fix:** Introduce semantic aliases primaryAction, onPrimaryAction, brandAccent, chartEmpty; migrate gradually.

**Acceptance test:** Audit usages by purpose, screenshot parity except intended accent changes.

#### EI-073 · P2 · Risk — Passport pull gesture requires device verification

**File:** `mobile/lib/screens/profile_screen.dart:71`

**Source anchor:** `void _move(PointerMoveEvent e)`

**Problem / impact:** Custom pointer-driven cover/edit interaction may conflict with scrolling and gestures; source alone cannot verify visual fidelity.

**Suggested fix:** Test scroll vs pull threshold, touch cancellation, RTL and reduced motion; retain existing pull-to-edit behavior.

**Acceptance test:** Physical-device recording shows predictable pull and dismissal without accidental edit.

#### EI-074 · P2 · Risk — Blur route configuration retains fitness route names

**File:** `mobile/lib/app/app_shell.dart:41`

**Source anchor:** `static const _blurTop`

**Problem / impact:** Route allowlist includes inactive paths and food surfaces are represented by legacy aliases; blur transitions can be difficult to reason about.

**Suggested fix:** Map semantic routes to explicit surface policy, preserve intentional glass effects.

**Acceptance test:** Capture Home/History/Guide/Passport/settings transitions with blur on/off.

#### EI-075 · P2 · Risk — Blur snapshot and compositing overhead

**File:** `mobile/lib/app/app_shell.dart:6`

**Source anchor:** `RenderRepaintBoundary`

**Problem / impact:** Shell uses screenshot-based blur/snapshot architecture; actual memory/raster cost not measured.

**Suggested fix:** Profile raster time and allocation on low-end device; cache only when valid and disable expensive snapshots in performance mode.

**Acceptance test:** Frame traces for pull/scroll/sheet transitions at 60Hz; no leaked image handles.

### App/architecture

#### EI-076 · P2 · Confirmed — God-object state retains unrelated domains

**File:** `mobile/lib/state/fit_state.dart:66`

**Source anchor:** `class FitState extends FitCore`

**Problem / impact:** 18 mixins include gym passes, workout, routines, health, nutrition, awards and other unrelated features. Active shell depends on full global state.

**Suggested fix:** Extract app navigation, UI preferences, account profile and food state; isolate old fitness data compatibility in migration module.

**Acceptance test:** Core app imports no fitness runtime mixins except explicit migration boundary.

#### EI-077 · P2 · Confirmed — Stringly typed route state

**File:** `mobile/lib/state/fit_core.dart:45`

**Source anchor:** `String route = 'home';`

**Problem / impact:** Legacy routes, back stack and switches rely on raw strings, allowing invalid paths and fragile renames.

**Suggested fix:** Use typed enum or sealed destinations with explicit deep-link mapping.

**Acceptance test:** Every destination maps to one screen; invalid route safe fallback.

#### EI-078 · P2 · Confirmed — History navigation called progress

**File:** `mobile/lib/app/app_shell.dart:440`

**Source anchor:** `case 'progress':`

**Problem / impact:** Active History screen uses progress/history aliases; state and analytics misleading.

**Suggested fix:** Introduce goScanHistory and typed scanHistory route; retain migration alias for stored/deep links.

**Acceptance test:** Home, nav, Passport and back all land on History consistently.

#### EI-079 · P2 · Confirmed — Food guide navigation called exercises

**File:** `mobile/lib/app/app_shell.dart:443`

**Source anchor:** `case 'exercises':`

**Problem / impact:** Active additives/guide route inherits exercise naming, making wrong screens easier to wire.

**Suggested fix:** Introduce goFoodGuide/goAdditives and explicit compatibility mapping.

**Acceptance test:** Nav labels, route tests and search match actual Food Guide destination.

#### EI-080 · P2 · Confirmed — Model file mixes domain, persistence and UI concerns

**File:** `mobile/lib/models/food_contracts.dart:321`

**Source anchor:** `class FoodRepository extends ChangeNotifier`

**Problem / impact:** Food contracts file includes Material IconData, singleton state, SharedPreferences and milestone business logic.

**Suggested fix:** Split models, repository storage, milestones service and presentation mapping.

**Acceptance test:** Domain models unit-tested without Flutter UI/storage; repository injectable.

#### EI-081 · P2 · Confirmed — Global singleton complicates isolation

**File:** `mobile/lib/models/food_contracts.dart:323`

**Source anchor:** `static final FoodRepository instance`

**Problem / impact:** Tests and screens share mutable singleton; test state leaks and parallel account operations harder to isolate.

**Suggested fix:** Inject repository and auth/scan interfaces via existing state pattern, no new framework required.

**Acceptance test:** Independent test instances run without global reset.

#### EI-082 · P2 · Confirmed — Global state broad notification scope

**File:** `mobile/lib/state/fit_state.dart:1507`

**Source anchor:** `final fit = FitState();`

**Problem / impact:** AppShell AnimatedBuilder listens to entire fit; changes to unrelated state can rebuild broad shell.

**Suggested fix:** Use focused listenables/selectors for navigation/theme/profile; measure before/after.

**Acceptance test:** Unrelated preference change does not rebuild inactive screens; frame trace verified.

#### EI-083 · P3 · Confirmed — Legacy key compatibility lacks isolation boundary

**File:** `mobile/lib/services/local_store.dart:14`

**Source anchor:** `static const _legacyKey = 'gymmane_v1';`

**Problem / impact:** Old key intentionally retained, but active store also keeps gm_ notes and fitness exports.

**Suggested fix:** Keep reader/migration adapter with documented supported versions; do not blindly rename keys.

**Acceptance test:** Upgrade old stored state without losing needed preferences; new writes use canonical schema.

#### EI-084 · P2 · Confirmed — Food app export infrastructure is workout-specific

**File:** `mobile/lib/services/local_store.dart:83`

**Source anchor:** `String exportCsv(List<LoggedSession> sessions)`

**Problem / impact:** CSV exporter emits muscle/reps/weight fields, not food scans. Risk if exposed through settings/export surfaces.

**Suggested fix:** Separate old workout exporter and implement food history export with canonical evidence fields.

**Acceptance test:** Export from food UI yields food scan columns only.

#### EI-085 · P2 · Risk — Global store write ordering and silent failure

**File:** `mobile/lib/services/local_store.dart:57`

**Source anchor:** `await _prefs?.setString(_key, text)`

**Problem / impact:** Full global snapshot persisted with no explicit queue in Store.save and return flag ignored; rapid writes can be inconsistent depending on caller.

**Suggested fix:** Serialize persistence and return typed result; split settings from large data.

**Acceptance test:** Inject delayed/out-of-order writes, latest snapshot survives.

#### EI-086 · P2 · Confirmed — Inherited assets bundled

**File:** `mobile/pubspec.yaml:64`

**Source anchor:** `- assets/art/`

**Problem / impact:** Whole art directory is about 20MiB; image directory ~2MiB plus badges/audio. Not all assets proven unused.

**Suggested fix:** Build asset reachability manifest and isolate inactive fitness resources before deleting; measure actual APK size.

**Acceptance test:** Compare release APK size and verify active asset loading after pruning.

#### EI-087 · P2 · Confirmed — Legacy sync package remains dependency

**File:** `mobile/pubspec.yaml:33`

**Source anchor:** `sync:`

**Problem / impact:** App imports inherited sync/server functionality although active food cloud API is Firebase-backed.

**Suggested fix:** Decide whether to support self-host separately; isolate sync package from Android food-only runtime.

**Acceptance test:** Dependency graph and startup show only supported services; compatibility backup tested.

#### EI-088 · P2 · Confirmed — Food library failure cached forever

**File:** `mobile/lib/services/food_library.dart:82`

**Source anchor:** `static Future<void> load() => _loading ??=`

**Problem / impact:** Future memoization retains rejected future, so subsequent calls cannot recover until app restart.

**Suggested fix:** Clear _loading on failure; expose typed retry and atomically publish parsed catalog.

**Acceptance test:** Fail first load, second succeeds without restart.

#### EI-089 · P3 · Confirmed — Public mutable catalog list

**File:** `mobile/lib/services/food_library.dart:74`

**Source anchor:** `static final List<LibraryFood> foods = []`

**Problem / impact:** External code can mutate cached collection independently of indexes.

**Suggested fix:** Expose immutable list snapshots and private parser state.

**Acceptance test:** Mutation through public API impossible; index and list stay consistent.

#### EI-090 · P2 · Risk — Serial startup work before first frame

**File:** `mobile/lib/main.dart:28`

**Source anchor:** `await initializeDateFormatting();`

**Problem / impact:** Several awaits including potentially network-backed session restoration occur before runApp; startup time can be long offline.

**Suggested fix:** Render bootstrap immediately; parallelize independent init, defer nonessential catalog/media work.

**Acceptance test:** Cold start time-to-first-frame measured offline and online, with recoverable failure state.

#### EI-091 · P2 · Confirmed — Large heap requested globally

**File:** `mobile/android/app/src/main/AndroidManifest.xml:17`

**Source anchor:** `android:largeHeap="true"`

**Problem / impact:** Masks memory pressure rather than proving need; app can consume more heap on constrained devices.

**Suggested fix:** Profile image decode and legacy state, remove largeHeap only after memory measurements.

**Acceptance test:** Long scan session and low-memory device no OOM or frame regressions.

#### EI-092 · P2 · Risk — Impeller globally disabled

**File:** `mobile/android/app/src/main/AndroidManifest.xml:20`

**Source anchor:** `android:name="io.flutter.embedding.android.EnableImpeller"`

**Problem / impact:** May be intentional compatibility setting; no measured rationale in source itself.

**Suggested fix:** Keep compatibility default until A/B graphics benchmark; document device exclusions and renderer policy.

**Acceptance test:** Compare raster times and camera/blur visual correctness across renderer choices.

### App/release

#### EI-093 · P1 · Risk — Universal APK may be downgrade from previous split APK

**File:** `mobile/android/app/build.gradle.kts:84`

**Source anchor:** `variant.versionCode * 10 + abiVersionCode`

**Problem / impact:** Universal CI builds use raw versionCode 144, split outputs can use e.g. 1432. A device with prior split may reject upgrade.

**Suggested fix:** Check previous published APK manifest/versionCodes; choose monotonically higher versionCode or consistent split release strategy; do not uninstall user's data.

**Acceptance test:** Install prior signed split then update to new universal without data loss.

#### EI-094 · P2 · Confirmed — iOS claim not supported by supplied platform directory

**File:** `mobile/pubspec.yaml:2`

**Source anchor:** `description: "EatInformed`

**Problem / impact:** Snapshot contains Android and web but no ios directory; native Google only Android.

**Suggested fix:** Align release marketing and platform matrix to actually shipped platforms.

**Acceptance test:** Docs and CI declare supported platforms; unsupported platform features hidden.

#### EI-095 · P2 · Confirmed — PWA manifest advertises unsupported barcode scanning

**File:** `mobile/web/manifest.json:9`

**Source anchor:** `Instant barcode and ingredient scanning.`

**Problem / impact:** Active scanner offers label photo and gallery, not barcode lookup.

**Suggested fix:** Change manifest copy to label scanning; implement barcode only as separate contract-backed feature.

**Acceptance test:** Installed PWA description does not promise unavailable capability.

### Backend/auth

#### EI-096 · P1 · Confirmed — Legacy bridge stores raw refresh tokens

**File:** `src/app/api/auth/[...action]/route.ts:42`

**Source anchor:** `if (action[0] === 'bridge')`

**Problem / impact:** Firestore authExchanges stores reusable refresh token in plaintext application data, with numeric expiration and no cleanup in creation path. Obsolete for native Android flow.

**Suggested fix:** Retire route if unused; otherwise avoid raw refresh token storage, validate UID binding and enforce deletion/TTL with appropriate timestamp type.

**Acceptance test:** Expired exchange docs are removed and no reusable credential remains; Android native flow unaffected.

#### EI-097 · P1 · Confirmed — Bridge does not validate exchanged token UID against stored UID

**File:** `src/app/api/auth/[...action]/route.ts:58`

**Source anchor:** `return data.refreshToken;`

**Problem / impact:** Stored verified ID-token UID is not compared with UID returned by refresh-token exchange; mismatched credential pair can yield inconsistent identity.

**Suggested fix:** Retire bridge or validate refresh token belongs to verified original UID before issuing response; consume atomically.

**Acceptance test:** Submit test tokens belonging to different users; exchange rejected, no cross-identity session.

#### EI-098 · P1 · Gap — Anonymous signup no application-level abuse limit

**File:** `src/app/api/auth/[...action]/route.ts:14`

**Source anchor:** `type: z.literal('guest')`

**Problem / impact:** UID-based scan quota does not stop repeated creation of new guest accounts. Auth endpoint lacks visible rate limiter; provider limits may exist externally.

**Suggested fix:** Add privacy-conscious device/IP risk-based throttling, App Check/attestation where appropriate, global AI spend cap; avoid relying solely on UID.

**Acceptance test:** Load test guest creation under emulator; excessive attempts rate-limited without blocking ordinary users.

#### EI-099 · P1 · Gap — Challenge issuance can create unlimited Firestore records

**File:** `src/app/api/auth/[...action]/route.ts:27`

**Source anchor:** `if (action[0] === 'challenge')`

**Problem / impact:** Endpoint allows unauthenticated challenge issuance; no route-specific request rate cap in source.

**Suggested fix:** Throttle issuance per client and guest, limit outstanding challenges, use managed expiration.

**Acceptance test:** Flood test in isolated emulator; writes bounded.

#### EI-100 · P2 · Confirmed — Synchronous challenge cleanup on every issuance

**File:** `src/lib/google-auth-challenges.ts:13`

**Source anchor:** `.limit(100).get()`

**Problem / impact:** Each login challenge queries expired records and may batch delete them before issuing nonce; overhead grows with traffic.

**Suggested fix:** Use scheduled/Firestore TTL cleanup and proper timestamp field; keep expiry validation.

**Acceptance test:** Challenge latency no longer depends on cleanup backlog.

#### EI-101 · P2 · Confirmed — Unbound challenge accepts different identity context

**File:** `src/lib/google-auth-challenges.ts:45`

**Source anchor:** `if (data.uid &&`

**Problem / impact:** When challenge uid is null, consumer accepts a later guest identity; weakens intended binding semantics even though nonce verified.

**Suggested fix:** Require null-to-null or exact UID/type match; use explicit challenge purpose.

**Acceptance test:** Unbound challenge plus guest proof rejected if policy requires exact binding.

#### EI-102 · P2 · Risk — Nonce consumed before upstream exchange completes

**File:** `src/app/api/auth/[...action]/route.ts:93`

**Source anchor:** `await consumeGoogleAuthChallenge`

**Problem / impact:** Transient upstream failure invalidates challenge; retry requires new native credential selection.

**Suggested fix:** Keep one-time semantics; return recoverable retry instruction and restart challenge only when needed.

**Acceptance test:** Simulate provider timeout and allow clean reattempt without confusing repeated picker.

#### EI-103 · P2 · Confirmed — Profile read failure converted to empty user preferences

**File:** `src/app/api/auth/[...action]/route.ts:162`

**Source anchor:** `catch(() => undefined)`

**Problem / impact:** Non-Google path suppresses Firestore failure; response returns empty allergens and profile defaults, potentially overwriting existing local state.

**Suggested fix:** Distinguish absent profile from unavailable profile; return profileSyncStatus or retryable error.

**Acceptance test:** Emulator profile read failure does not clear local allergies.

#### EI-104 · P2 · Confirmed — Status endpoint only checks partial configuration

**File:** `src/app/api/auth/[...action]/route.ts:178`

**Source anchor:** `const configured = Boolean(adminAuth`

**Problem / impact:** Configured flag ignores adminDb, Google audience setup, credential exchange health, NIM and route dependency checks.

**Suggested fix:** Keep liveness minimal; add authenticated operational readiness checks and separate capability flags.

**Acceptance test:** Missing Firestore or Google audience shows degraded readiness without leaking secrets.

#### EI-105 · P2 · Confirmed — All verify errors treated as invalid user credentials

**File:** `src/lib/request.ts:25`

**Source anchor:** `throw new ApiError(401, 'invalid_credentials'`

**Problem / impact:** Network/provider/permission failure and invalid JWT collapse to 401, encouraging unnecessary logout.

**Suggested fix:** Map Firebase auth errors to invalid/expired versus unavailable, retain safe diagnostics.

**Acceptance test:** Simulated Firebase outage returns 503; expired token returns 401.

#### EI-106 · P2 · Risk — Origin fallback depends on request-derived host

**File:** `src/lib/request.ts:8`

**Source anchor:** `process.env.APP_ORIGIN`

**Problem / impact:** If deployment/proxy host isn't trusted, origin checks may be weaker or reject legitimate domains. Production config not verified.

**Suggested fix:** Require canonical APP_ORIGIN allowlist in production; enforce trusted proxy/host policy.

**Acceptance test:** Configured custom domain accepted, arbitrary Host/Origin rejected.

#### EI-107 · P2 · Confirmed — Logout only deletes cookie

**File:** `src/app/api/auth/[...action]/route.ts:35`

**Source anchor:** `if (action[0] === 'logout')`

**Problem / impact:** Bearer tokens/refresh credentials remain valid until expiry or revocation. This may be intentional device-only logout, but endpoint is not global logout.

**Suggested fix:** Document device logout vs revoke-all; offer explicit global sign-out when required.

**Acceptance test:** Current device signs out; revoke-all invalidates all sessions in emulator.

#### EI-108 · P2 · Confirmed — Existing handle ownership not rechecked

**File:** `src/lib/google-profile.ts:14`

**Source anchor:** `if (typeof oldData.handle === 'string'`

**Problem / impact:** Existing profile with nonempty handle bypasses claim check. Legacy inconsistent claims persist.

**Suggested fix:** Audit and reconcile existing handle documents; enforce ownership transactionally.

**Acceptance test:** Profile with orphan or conflicting handle repaired safely.

### Backend/profile

#### EI-109 · P2 · Confirmed — Backend allergy normalization differs from mobile

**File:** `src/app/api/profile/route.ts:9`

**Source anchor:** `z.array(z.string().trim().min(1).max(40))`

**Problem / impact:** Server accepts duplicates and varied capitalization; mobile normalizes and deduplicates.

**Suggested fix:** Use canonical allergen IDs, stable normalization and dedupe on server.

**Acceptance test:** Mixed case, duplicate and synonym inputs normalize identically.

#### EI-110 · P2 · Confirmed — PATCH returns partial profile not canonical stored state

**File:** `src/app/api/profile/route.ts:38`

**Source anchor:** `profile: parsed.data`

**Problem / impact:** Client gets only submitted fields, not full record or version; competing edits can be lost silently.

**Suggested fix:** Return canonical post-transaction projection with revision; use field-scoped updates.

**Acceptance test:** Two clients edit different fields; both get coherent updated profile.

#### EI-111 · P2 · Risk — Old handle claim deleted without ownership check

**File:** `src/app/api/profile/route.ts:34`

**Source anchor:** `tx.delete(adminDb!.collection('handles')`

**Problem / impact:** Corrupted/legacy profile might reference someone else's claimed handle; transaction deletes claim blindly.

**Suggested fix:** Read old claim and delete only if owner UID matches; repair inconsistent records.

**Acceptance test:** Seed mismatched legacy handle and ensure another user's claim is preserved.

#### EI-112 · P1 · Gap — No account export/deletion endpoint

**File:** `src/app/api/profile/route.ts:18`

**Source anchor:** `export async function PATCH`

**Problem / impact:** Profile exposes GET/PATCH, history exposes individual delete; no coordinated purge of profile, history, ops, claims, auth account in active API.

**Suggested fix:** Implement verified account deletion/export workflow with reauthentication, async cleanup and clear policy.

**Acceptance test:** Delete test account; all owned collections and identity handled per retention policy.

#### EI-113 · P2 · Gap — Avatar and cover absent from cloud contract

**File:** `src/app/api/profile/route.ts:9`

**Source anchor:** `const profileSchema =`

**Problem / impact:** Mobile media is local-only while user profile sync may imply cross-device identity. Profile schema has no photo/cover support.

**Suggested fix:** Document local-only behavior or add authenticated object storage and metadata; avoid storing large base64 in Firestore.

**Acceptance test:** Change avatar on A and confirm B follows explicit product policy.

### Backend/scan

#### EI-114 · P1 · Confirmed — Image decode before quota reservation

**File:** `src/lib/scan-service.ts:35`

**Source anchor:** `const image = await validateImagePayload`

**Problem / impact:** Authenticated users with exhausted quota can repeatedly trigger expensive Sharp normalization before rejection.

**Suggested fix:** Separate cheap payload validation from expensive decode; check admission/CPU budgets earlier; preserve no-charge policy for invalid images.

**Acceptance test:** Exhausted UID cannot trigger unbounded decode; invalid uploads do not charge unless documented.

#### EI-115 · P1 · Risk — Preference read after AI computation

**File:** `src/lib/scan-service.ts:50`

**Source anchor:** `const profile = await adminDb!.collection('profiles')`

**Problem / impact:** Profile failure turns completed expensive AI call into scan failure, consuming accepted quota without usable result.

**Suggested fix:** Load profile before provider call or parallel with independent validation; fail early on unavailable preferences or clearly omit personalized warnings.

**Acceptance test:** Firestore profile outage prevents expensive AI invocation or returns explicit safe degraded result.

#### EI-116 · P1 · Confirmed — Operations have no retention policy

**File:** `src/lib/quota.ts:54`

**Source anchor:** `tx.create(op, { hash, state: 'pending'`

**Problem / impact:** Every accepted key persists indefinitely (including failures); no TTL/cleanup in store, duplicate result payload stored on success.

**Suggested fix:** Define replay retention window and privacy-safe tombstone lifecycle; scheduled/TTL cleanup; preserve required audit data.

**Acceptance test:** Old ops expire after policy, recent retries still idempotent.

#### EI-117 · P1 · Risk — Interrupted operation only resolved on replay

**File:** `src/lib/quota.ts:43`

**Source anchor:** `now - data.createdAt >= 120000`

**Problem / impact:** Pending record is finalized only if same key retried after 120 seconds; abandoned ops stay pending until cleanup absent.

**Suggested fix:** Add lease expiry and recovery job or explicit state query; retain bounded operation records.

**Acceptance test:** Kill worker after reservation; pending becomes terminal within defined SLA.

#### EI-118 · P2 · Confirmed — Duplicate scan payload in operations and history

**File:** `src/lib/quota.ts:65`

**Source anchor:** `const completed = JSON.parse(JSON.stringify`

**Problem / impact:** Same completed analysis and quota embedded in operation response and history data, increasing write/storage costs and stale metadata.

**Suggested fix:** Keep immutable result once in canonical record and operation pointer/tombstone; replay safely handles deleted result.

**Acceptance test:** Compare document bytes and reads; replay same result without stale quota.

#### EI-119 · P2 · Risk — Quota assumes ordered events

**File:** `src/lib/quota.ts:15`

**Source anchor:** `const active = events.filter`

**Problem / impact:** nextAvailableAt indexes active list without sorting; malformed/backfilled event order can give wrong reset time.

**Suggested fix:** Sort by timestamp or compute kth expiry independently and validate event schema.

**Acceptance test:** Unsorted test events yield correct reset time.

#### EI-120 · P2 · Confirmed — Member retains longer event array than required

**File:** `src/lib/quota.ts:38`

**Source anchor:** `filter((e: Event) => e.at > now - GUEST_WINDOW_MS)`

**Problem / impact:** Member window one hour but reserve retains two-hour guest horizon for every UID. May be intentional for account conversion, but adds document size and transaction work.

**Suggested fix:** Document conversion rule; use bounded sorted event representation appropriate to policy.

**Acceptance test:** Test guest-to-member upgrade and quota correctness; measure write size.

#### EI-121 · P2 · Confirmed — Failed provider calls consume quota by design

**File:** `src/lib/quota.ts:64`

**Source anchor:** `const quota = quotaStatus(account.data()?.events`

**Problem / impact:** Comment explicitly charges accepted work on failure. User sees 4 scans allowance but unreadable/network/provider failure may reduce it.

**Suggested fix:** Decide product policy: differentiate abuse budget from user-success allowance; display attempts if charged, provide controlled refunds for service faults.

**Acceptance test:** Failure categories show correct quota changes and cannot be abused for free provider calls.

#### EI-122 · P2 · Confirmed — Fallback retries same model

**File:** `src/ai/nim.ts:16`

**Source anchor:** `const model = models[Math.min(attempt, models.length - 1)]`

**Problem / impact:** analyzeProduct passes [model], so both attempts use same model. No actual alternate model configured.

**Suggested fix:** Either rename to retryWithDeadline or configure verified secondary vision model with compatible schema and quality tests.

**Acceptance test:** Primary 429/5xx triggers approved secondary, or explicit same-model retry policy.

#### EI-123 · P2 · Confirmed — Truncated/invalid output not retried

**File:** `src/ai/nim.ts:27`

**Source anchor:** `if (error instanceof ApiError) throw error;`

**Problem / impact:** Internal ApiError short-circuits retry, even for truncation or empty output that may be recoverable.

**Suggested fix:** Use explicit retryability taxonomy and remaining deadline; don't retry permanent config errors.

**Acceptance test:** Truncated first result can retry when budget allows, capped attempts.

#### EI-124 · P2 · Risk — Provider deadline excludes pre/post work

**File:** `src/ai/flows/product-analysis.ts:7`

**Source anchor:** `const deadline = Date.now() + 54000;`

**Problem / impact:** Route maxDuration is 60s, but 54s deadline starts after auth, validation and reservation; final Firestore writes can exceed route budget.

**Suggested fix:** Create end-to-end deadline at route entry, reserve time for persistence and propagate remaining time.

**Acceptance test:** Inject slow auth/Sharp/Firestore, route returns recoverable terminal state before platform timeout.

#### EI-125 · P2 · Confirmed — Most AI arrays/strings lack explicit field bounds

**File:** `src/ai/flows/product-analysis-types.ts:11`

**Source anchor:** `ingredients: z.array(z.string())`

**Problem / impact:** Provider output has raw size cap but schema permits unbounded lengths/counts for many fields, creating UI and storage issues.

**Suggested fix:** Add per-field and array bounds, define truncation/reject policy and cap response size.

**Acceptance test:** Oversized ingredients/nutrients/warnings rejected safely.

#### EI-126 · P1 · Risk — Missing allergen evidence becomes not_seen

**File:** `src/ai/flows/product-analysis-types.ts:51`

**Source anchor:** `status: z.enum(['readable', 'partial', 'unreadable', 'not_seen'])`

**Problem / impact:** Null/omitted status defaults to not_seen, which can misrepresent absent extraction as no visible statement.

**Suggested fix:** Use unknown/not_assessed fallback, preserve distinct unreadable and not_seen evidence states; clients explain uncertainty.

**Acceptance test:** Missing allergen object renders not assessed, never implies absent allergens.

#### EI-127 · P1 · Confirmed — Multi-word custom allergen matching fails

**File:** `src/lib/allergens.ts:15`

**Source anchor:** `const tokens = new Set(ingredients.join(' ')`

**Problem / impact:** Tokenization splits words; fallback alias [raw] may contain spaces and can never equal one token. Tree nut aliases partly covered, other multi-word custom terms not.

**Suggested fix:** Normalize phrases and match token sequences with boundaries; shared deterministic matcher.

**Acceptance test:** Custom 'coconut oil' matches whole phrase but not unrelated substring.

#### EI-128 · P1 · Gap — Personalized matching ignores explicit statements

**File:** `src/lib/scan-service.ts:51`

**Source anchor:** `preferenceWarnings(analysis.ingredients`

**Problem / impact:** Only ingredients passed to matching, not contains or may-contain evidence. Both evidence categories exist but preference-specific warnings miss them.

**Suggested fix:** Match separately against ingredients, contains, mayContain; retain provenance and never infer safety.

**Acceptance test:** Peanut preference plus 'May contain peanuts' produces cross-contact alert, not definite ingredient match.

#### EI-129 · P2 · Confirmed — Body limit conflicts with exact image max

**File:** `src/lib/image-validation.ts:10`

**Source anchor:** `buffer.length > 3 * 1024 * 1024`

**Problem / impact:** 3MiB binary base64 is 4MiB before JSON/data URI overhead; readJson 4MiB rejects images near advertised max.

**Suggested fix:** Align encoded body cap with binary cap plus small envelope or lower documented binary max consistently.

**Acceptance test:** Boundary tests just below/above max match API messages.

#### EI-130 · P2 · Risk — Request reading lacks explicit deadline

**File:** `src/lib/request.ts:38`

**Source anchor:** `const { done, value } = await reader.read()`

**Problem / impact:** Size bound exists but slow body streams can hold function resources until platform timeout.

**Suggested fix:** Use abort/deadline for reading and reject slow uploads within budget.

**Acceptance test:** Slow streaming body test terminates and releases resources.

### Backend/history

#### EI-131 · P2 · Confirmed — Cursor invalidated by deleting cursor document

**File:** `src/app/api/history/route.ts:19`

**Source anchor:** `if (!last.exists)`

**Problem / impact:** Pagination uses existing document snapshot; deleting last record of page breaks next page with 400.

**Suggested fix:** Use signed/validated opaque cursor with timestamp and doc ID values, not document existence.

**Acceptance test:** Delete last item of page and fetch next page successfully.

#### EI-132 · P2 · Confirmed — Exactly 100 items implies extra empty fetch

**File:** `src/app/api/history/route.ts:24`

**Source anchor:** `records.size === 100`

**Problem / impact:** nextCursor returned even if no further rows. Small unnecessary query.

**Suggested fix:** Fetch limit+1 or accept explicitly documented empty final page; client handles both.

**Acceptance test:** Exactly 100 and 101 records paginate correctly.

#### EI-133 · P2 · Confirmed — Full nested data returned for every history entry

**File:** `src/app/api/history/route.ts:23`

**Source anchor:** `records.docs.map(d => d.data())`

**Problem / impact:** List response includes full analysis for up to 100 records, high bandwidth and decode overhead.

**Suggested fix:** Return lightweight summaries with details endpoint or smaller configurable page size; preserve offline use via explicit caching.

**Acceptance test:** Measure response bytes and list render latency for 100 complex scans.

#### EI-134 · P2 · Risk — Delete assumes operation document exists

**File:** `src/app/api/history/route.ts:41`

**Source anchor:** `tx.update(user.collection('operations').doc(id)`

**Problem / impact:** Legacy/imported history without corresponding operation fails transaction rather than deleting record.

**Suggested fix:** Read op and update/create tombstone conditionally while maintaining replay safety.

**Acceptance test:** Delete legacy history record without op succeeds; replay policy preserved.

#### EI-135 · P2 · Confirmed — Delete not idempotent

**File:** `src/app/api/history/route.ts:38`

**Source anchor:** `if (!record.exists) throw new ApiError(404`

**Problem / impact:** Second delete after network retry returns 404; client may report failure although record already removed.

**Suggested fix:** Return 204/consistent success for owned already-deleted record or explicit tombstone state.

**Acceptance test:** Repeat same delete after timeout; client shows successful deletion.

### Website/scanner

#### EI-136 · P1 · Confirmed — Camera cannot reopen after stopping stream

**File:** `src/components/features/ImageUploadForm.tsx:260`

**Source anchor:** `value === 'camera' && hasCameraPermission === null`

**Problem / impact:** Switch tab or capture stops stream but permission stays true; re-enter only starts when permission null.

**Suggested fix:** Track stream readiness separately from permission; reacquire when camera tab active and no live stream.

**Acceptance test:** Camera→upload→camera, capture→retake, reset all show live preview.

#### EI-137 · P1 · Confirmed — History truncates to six after new scan

**File:** `src/components/features/ImageUploadForm.tsx:152`

**Source anchor:** `...prev].slice(0, 6)`

**Problem / impact:** Previously loaded records lost from current UI until reload; nextCursor still belongs to old page.

**Suggested fix:** Deduplicate and prepend without slicing canonical paginated history; use separate recent preview if needed.

**Acceptance test:** Load 20 records, scan once, list retains all 21.

#### EI-138 · P1 · Risk — Auth modal resumes with stale user closure

**File:** `src/components/features/ImageUploadForm.tsx:903`

**Source anchor:** `handleScan(imagePreviewUrl);`

**Problem / impact:** onAuthSuccess invokes callback capturing prior React user; may reopen auth modal despite completed login.

**Suggested fix:** Resume queued scan from verified auth-state change or pass authenticated user explicitly.

**Acceptance test:** Anonymous/login modal returns and performs exactly one scan without repeated login prompt.

#### EI-139 · P1 · Risk — Same-user overlapping requests not isolated

**File:** `src/components/features/ImageUploadForm.tsx:413`

**Source anchor:** `const stillOwner = () => activeHistoryUid.current === ownerUid;`

**Problem / impact:** Only UID checked; old aborted request may still resolve or set loading/error for newer same-UID request.

**Suggested fix:** Use unique operation generation/controller identity for every UI update, not just UID.

**Acceptance test:** Start A then B with A slow; A cannot overwrite B result/error/loading.

#### EI-140 · P2 · Confirmed — Manual retry generates new key

**File:** `src/components/features/ImageUploadForm.tsx:432`

**Source anchor:** `'Idempotency-Key': crypto.randomUUID()`

**Problem / impact:** Internal retries retain key, but user retry after ambiguous timeout creates new key and may double-charge.

**Suggested fix:** Persist submission key/digest until final known status; allow intentional new attempt separately.

**Acceptance test:** Network drops after server commit, retry replays original scan with no extra charge.

#### EI-141 · P2 · Confirmed — File size unchecked before read

**File:** `src/components/features/ImageUploadForm.tsx:322`

**Source anchor:** `reader.readAsDataURL(file)`

**Problem / impact:** Browser reads entire user file before compression; very large image may freeze or exhaust mobile browser memory.

**Suggested fix:** Enforce input byte/pixel limits before decode; use bounded worker or createImageBitmap where suitable.

**Acceptance test:** Oversized image rejected promptly; valid photo works on low-RAM browser.

#### EI-142 · P2 · Confirmed — Website compresses labels more aggressively than mobile/backend

**File:** `src/components/features/ImageUploadForm.tsx:271`

**Source anchor:** `const MAX_DIM = 1024`

**Problem / impact:** 1024px downsample may obscure small ingredient text; source does not show accuracy benchmark.

**Suggested fix:** Align quality policy across clients using real label evidence tests, within upload cap.

**Acceptance test:** Small-print label extraction compared at 1024/1600/1800; choose measured threshold.

#### EI-143 · P2 · Risk — Rapid file changes can apply stale preview

**File:** `src/components/features/ImageUploadForm.tsx:316`

**Source anchor:** `reader.onloadend = () =>`

**Problem / impact:** No file-selection generation or abort; older image resize callback can overwrite latest selection.

**Suggested fix:** Abort reader or compare selection generation before setImagePreviewUrl.

**Acceptance test:** Select two files rapidly with different sizes; second remains preview.

#### EI-144 · P2 · Risk — Unmounted camera request may leak stream

**File:** `src/components/features/ImageUploadForm.tsx:224`

**Source anchor:** `activeTabRef.current !== 'camera'`

**Problem / impact:** Pending getUserMedia checks tab but unmount cleanup only stops already assigned stream; pending permission may resolve later if tab still camera.

**Suggested fix:** Mark component inactive on unmount; stop newly resolved tracks immediately.

**Acceptance test:** Navigate away while permission prompt pending; camera indicator turns off.

#### EI-145 · P2 · Confirmed — Progress and ETA are simulated

**File:** `src/components/features/ImageUploadForm.tsx:164`

**Source anchor:** `const ESTIMATED_MS = 16000;`

**Problem / impact:** Client estimates duration with fixed 16s despite provider timeout/retry variability; can suggest false confidence.

**Suggested fix:** Use indeterminate stages with elapsed time or historical percentile-based estimate, not fake precise progress.

**Acceptance test:** Slow 50s scan shows honest waiting state and cancel/recovery options.

#### EI-146 · P2 · Confirmed — Unconditional scan prewarm on mount

**File:** `src/components/features/ImageUploadForm.tsx:65`

**Source anchor:** `fetch('/api/scan', { method: 'GET' })`

**Problem / impact:** Adds network/serverless work on every scanner page visit, not guaranteed to keep subsequent invocation warm.

**Suggested fix:** Remove or measure cold-start benefit; prefetch only when likely user intends scan.

**Acceptance test:** Compare latency/cost with and without prewarm using representative traffic.

#### EI-147 · P2 · Risk — Scan fetch has no independent browser deadline

**File:** `src/components/features/ImageUploadForm.tsx:445`

**Source anchor:** `signal: controller.signal`

**Problem / impact:** Abort controller used for account/change cleanup, but no timeout shown; slow network may hang UI beyond server duration.

**Suggested fix:** Use timed abort with recovery preserving key; clarify timeout vs terminal server error.

**Acceptance test:** Never-responding endpoint exits loading with retryable state.

### Website/auth

#### EI-148 · P2 · Risk — Async auth-state loading race

**File:** `src/context/AuthContext.tsx:33`

**Source anchor:** `setLoading(false);`

**Problem / impact:** Old user profile fetch can clear loading after newer auth transition; UID guard only wraps profile assignment.

**Suggested fix:** Use generation counter or cancellation for loading and profile commits.

**Acceptance test:** A slow profile load then B sign-in; B remains loading until its request settles.

#### EI-149 · P1 · Confirmed — Profile creation helper only GETs

**File:** `src/utils/authActions.ts:2`

**Source anchor:** `export async function createUserProfileDocument`

**Problem / impact:** Function name implies creation but calls GET /api/profile; GET returns {} for missing profile. Website email/Google users may not get canonical handle/profile until mobile flow.

**Suggested fix:** Use explicit ensureProfile endpoint/shared backend initializer for every supported sign-in, or rename read helper and call creation separately.

**Acceptance test:** New web user immediately has valid unique handle and canonical profile.

#### EI-150 · P2 · Confirmed — Unnecessary client Firestore initialization

**File:** `src/lib/firebase.ts:19`

**Source anchor:** `const firestore = app ? getFirestore(app)`

**Problem / impact:** Rules deny all direct access and active AuthContext uses server API; unused client instance/import can increase bundle/dependency surface.

**Suggested fix:** Remove unused client Firestore exports after checking consumers; keep Firebase Auth client.

**Acceptance test:** Bundle analyzer verifies smaller chunk; no direct DB calls attempted.

#### EI-151 · P2 · Confirmed — Deprecated browser mobile auth page still exposed

**File:** `src/app/mobile-auth/page.tsx:35`

**Source anchor:** `signInWithPopup(auth, provider)`

**Problem / impact:** Native Android uses Credential Manager; /mobile-auth maintains alternate flow with deep-link callback. Manifest inspected does not declare corresponding auth callback intent filter.

**Suggested fix:** Retire legacy page and API if no supported older client; otherwise verify backward compatibility, security and routing.

**Acceptance test:** Current Android auth never opens browser; old supported flow tested or returns clear retirement page.

#### EI-152 · P2 · Risk — Scan may proceed without bearer after token retrieval failure

**File:** `src/components/features/ImageUploadForm.tsx:434`

**Source anchor:** `if (token) {`

**Problem / impact:** Catch logs token error, then request may use session cookie fallback potentially tied to older auth state.

**Suggested fix:** Require token for authenticated client requests or explicitly validate cookie identity; show retryable auth error.

**Acceptance test:** Token fetch fails with old cookie present; no scan under unintended identity.

### Website/results

#### EI-153 · P2 · Confirmed — Export rating formatting inconsistent

**File:** `src/components/features/ResultsDisplay.tsx:222`

**Source anchor:** `const ratingDisplay = analysisData.rating !== null`

**Problem / impact:** Export uses raw rating/5.0 while card uses fixed one decimal and mobile uses raw string. Different presentation can be confusing.

**Suggested fix:** Use shared format and nullable numeric contract; include heuristic disclaimer in exports.

**Acceptance test:** 0, 4.5 and null consistent across screen and exported report.

#### EI-154 · P2 · Gap — Export completeness needs explicit verification

**File:** `src/components/features/ResultsDisplay.tsx:224`

**Source anchor:** `## Ingredients`

**Problem / impact:** Markdown begins with brand, rating, NOVA and ingredients; ensure allergen provenance, unknown status and disclaimer preserved in every export format.

**Suggested fix:** Define canonical export contract and snapshot tests; no safety claim from missing data.

**Acceptance test:** Export with unreadable allergen panel contains explicit uncertainty and original evidence.

### Website/privacy

#### EI-155 · P1 · Confirmed — Privacy notice points to fuller notice not supplied on route

**File:** `src/app/support/page.tsx:166`

**Source anchor:** `review the full privacy notice`

**Problem / impact:** /privacy redirects to /support#privacy; support text refers to full notice and retention details but active route itself is brief. User cannot infer retention from source.

**Suggested fix:** Publish dedicated complete privacy notice including provider transfer, local/cloud retention, deletion/export and contact.

**Acceptance test:** Privacy route returns full accessible policy with current actual practices.

#### EI-156 · P2 · Confirmed — Account data control not integrated into support flow

**File:** `src/app/support/page.tsx:20`

**Source anchor:** `Completed scans are stored under the account`

**Problem / impact:** Support explains storage but active API has no complete export/delete; individual history delete insufficient.

**Suggested fix:** Add clear links to implemented account controls and distinguish local cache vs cloud deletion.

**Acceptance test:** User can find and complete data export/deletion from support/account screens.

### Legacy/selfhost

#### EI-157 · P1 · Confirmed — Legacy server listens on all interfaces by default

**File:** `mobile/server/lib/src/config.dart:34`

**Source anchor:** `host: read('GYMMANE_HOST') ?? '0.0.0.0'`

**Problem / impact:** Password optional; combined with _authorized returning true when null, state/media API can be exposed on network if deployed. Not active Firebase backend.

**Suggested fix:** Remove legacy server from public deployment path or require auth and bind loopback by default; TLS reverse proxy.

**Acceptance test:** Default fresh legacy deployment not reachable unauthenticated from LAN.

#### EI-158 · P1 · Confirmed — Legacy server permits unauthenticated state/media access

**File:** `mobile/server/lib/src/server.dart:82`

**Source anchor:** `if (password == null) return true;`

**Problem / impact:** No password means all API reads/writes allowed. This is conditional on self-host deployment; not proof production cloud exposed.

**Suggested fix:** Fail closed unless explicit local-only mode; enforce auth and document migration.

**Acceptance test:** Remote unauthenticated GET/PUT rejected; local explicit dev mode deliberate.

#### EI-159 · P1 · Confirmed — Self-host compose targets upstream GymMane

**File:** `mobile/compose.yaml:3`

**Source anchor:** `image: ghcr.io/inlitx/gymmane:latest`

**Problem / impact:** Image, container names, env and data paths are GymMane; deploying may run wrong product or unsupported app.

**Suggested fix:** Quarantine inherited compose/install scripts or create truthful EatInformed self-host stack; preserve license attribution.

**Acceptance test:** Self-host instructions deploy intended app version, not upstream fitness image.

#### EI-160 · P2 · Confirmed — Large in-memory legacy request limits

**File:** `mobile/server/lib/src/server.dart:24`

**Source anchor:** `static const _maxState = 64 * 1024 * 1024;`

**Problem / impact:** 64MiB state/80MiB media buffered in process, unbounded concurrent requests; memory pressure on small servers.

**Suggested fix:** Stream media, cap concurrent uploads, lower validated state limit, add request deadlines.

**Acceptance test:** Multiple large uploads cannot exhaust configured server memory budget.

#### EI-161 · P2 · Risk — Concurrent media writes share temp filename

**File:** `mobile/server/lib/src/media_store.dart:26`

**Source anchor:** `final tmp = File('${f.path}.part');`

**Problem / impact:** Same target uses same .part file; concurrent writes can race and corrupt or fail rename.

**Suggested fix:** Unique temp file per operation or keyed lock; atomic rename and cleanup.

**Acceptance test:** Concurrent writes same name produce complete final file, no orphan temp.

#### EI-162 · P2 · Confirmed — Mobile README still documents fitness app

**File:** `mobile/README.md:9`

**Source anchor:** `# GymMane`

**Problem / impact:** Misleads contributors about app install, no internet permission, features and source URLs.

**Suggested fix:** Replace product README with EatInformed architecture/setup; keep credit/license notice separately and accurate.

**Acceptance test:** New contributor follows correct Flutter build and cloud API setup.

#### EI-163 · P2 · Confirmed — Inherited privacy claim contradicts EatInformed manifest

**File:** `mobile/README.md:178`

**Source anchor:** `GymMane doesn't have the internet permission`

**Problem / impact:** README says no internet, while active Android declares INTERNET and uses cloud AI.

**Suggested fix:** Remove obsolete claims; align README and privacy policy with actual network flow.

**Acceptance test:** Documentation review confirms cloud transfer disclosed consistently.

### Build/testing

#### EI-164 · P1 · Confirmed — External PRs can fail signing-secret-dependent CI

**File:** `.github/workflows/build-apk.yml:82`

**Source anchor:** `if [ -z "$GOOGLE_SERVICES_JSON_BASE64" ]`

**Problem / impact:** Build job runs pull_request and requires secrets before analyzer/test. Fork PR secrets normally unavailable; verification blocked.

**Suggested fix:** Separate unsigned analysis/tests from secret-dependent signed release job; scope secrets to trusted main/tag.

**Acceptance test:** Fork PR runs tests without release secrets; trusted main builds signed APK.

#### EI-165 · P2 · Confirmed — Analyzer warnings allowed indefinitely

**File:** `.github/workflows/build-apk.yml:105`

**Source anchor:** `--no-fatal-infos --no-fatal-warnings`

**Problem / impact:** Existing followup reports 208 warnings/info; current CI ignores both categories, no baseline enforcement.

**Suggested fix:** Track baseline and fail on new diagnostics; fix active modules first; don't claim current exact count without analyzer run.

**Acceptance test:** PR introducing new warning fails quality gate; legacy baseline trends down.

#### EI-166 · P2 · Confirmed — Only selected 15 of 118 test files run

**File:** `.github/workflows/build-apk.yml:108`

**Source anchor:** `flutter test test/scanner_honesty_test.dart`

**Problem / impact:** CI doesn't run full mobile test suite; legacy tests may be intentionally unsupported but no explicit quarantine manifest.

**Suggested fix:** Create supported and legacy test groups; full active suite on PR, scheduled compatibility tests.

**Acceptance test:** All active tests discovered automatically; skipped tests have documented reason.

#### EI-167 · P2 · Confirmed — CI omits website browser and explicit lint jobs

**File:** `.github/workflows/build-apk.yml:45`

**Source anchor:** `npm run build`

**Problem / impact:** Package has test:browser and lint but workflow runs typecheck, unit, integration, build only.

**Suggested fix:** Add browser smoke tests and lint gates; run browser against emulator/test environment.

**Acceptance test:** Camera tab/auth/history navigation tested in CI, lint regression fails build.

#### EI-168 · P2 · Confirmed — Universal APK size not compared

**File:** `.github/workflows/build-apk.yml:111`

**Source anchor:** `flutter build apk --release`

**Problem / impact:** No split output in current workflow, no size budget or manifest/signer/version verification step visible.

**Suggested fix:** Add artifact metadata and size gate, choose universal/split with backward-compatible versionCode.

**Acceptance test:** APK report lists ABI, size, signer, minSdk, versionCode; upgrade test passes.

#### EI-169 · P2 · Confirmed — Next ESLint config major mismatch

**File:** `package.json:63`

**Source anchor:** `"eslint-config-next": "15.3.3"`

**Problem / impact:** Next dependency is 16.x while lint config 15.3.3. Not proven broken without install; maintenance mismatch.

**Suggested fix:** Align lint config with installed framework and review migration; lock dependencies.

**Acceptance test:** npm ci + lint/typecheck/build all pass with compatible versions.

#### EI-170 · P2 · Confirmed — Scripts use unnecessary npx

**File:** `package.json:6`

**Source anchor:** `"dev": "npx next dev`

**Problem / impact:** npm scripts already resolve local binaries; npx can introduce implicit resolution/install behavior when deps missing.

**Suggested fix:** Use next dev/build/start and tsc directly in npm scripts.

**Acceptance test:** npm ci followed by scripts works offline with installed dependencies.

#### EI-171 · P2 · Confirmed — Tests use unsupported API field

**File:** `mobile/test/food_full_journey_test.dart:130`

**Source anchor:** `'additives': <String>[]`

**Problem / impact:** Mock mobile response includes additives which actual backend schema omits, hiding real cross-stack drift.

**Suggested fix:** Generate/shared JSON contract fixtures from backend schema; run Dart parser against exact responses.

**Acceptance test:** Contract regression fails if client consumes undeclared field.

#### EI-172 · P2 · Gap — Welcome test misses full identity transition

**File:** `mobile/test/food_account_isolation_test.dart:18`

**Source anchor:** `await repo.markWelcome();`

**Problem / impact:** Existing test directly awards milestone; does not by itself prove cold start/onboarding→guest UID adoption→logout→restore path.

**Suggested fix:** Add end-to-end regression for local guest promotion, reset, same UID link, existing member switch and reinstall.

**Acceptance test:** All paths check Welcome visible/earned exactly once and account isolation.

#### EI-173 · P2 · Gap — Firestore deny-all is good but deploy parity unverified

**File:** `firestore.rules:5`

**Source anchor:** `allow read, write: if false`

**Problem / impact:** Source rules deny client access; production rules deployment not verified and admin bypass requires API tests.

**Suggested fix:** Verify deployed rules in environment and add emulator direct client denial tests plus API ownership tests.

**Acceptance test:** Unauthorized direct Firestore reads/writes denied; own API reads succeed.

### App/account

#### EI-174 · P1 · Risk — Settings Google sign-in lacks in-flight UI guard

**File:** `mobile/lib/screens/settings_screen.dart:181`

**Source anchor:** `final guestToken = await FoodAuthService.instance.ensureGuestSession();`

**Problem / impact:** Repeated settings taps can issue multiple challenges before native atomic guard rejects a duplicate; error and success messages may overlap.

**Suggested fix:** Use shared sign-in controller and disable both account buttons during entire operation, including network and media transitions.

**Acceptance test:** Rapidly tap twice; one challenge, one picker and one final state.

#### EI-175 · P2 · Confirmed — Allergy changes remain pending until scan or profile save

**File:** `mobile/lib/screens/settings_screen.dart:1806`

**Source anchor:** `FoodRepository.instance.setAllergies(updated);`

**Problem / impact:** Standalone allergy editor updates local repository only. Other devices and web may see stale preferences until next scan.

**Suggested fix:** Sync on explicit save or queued online write; surface pending/failed state and conflict handling.

**Acceptance test:** Edit on mobile and inspect server from another client before scanning; policy accurately reflected.

#### EI-176 · P2 · Confirmed — Extra profile network roundtrip for every scan

**File:** `mobile/lib/services/food_auth_service.dart:172`

**Source anchor:** `Future<void> syncAllergiesBeforeScan`

**Problem / impact:** Clean state performs GET; dirty state performs PATCH, followed by backend profile read, adding mobile latency and Firestore work.

**Suggested fix:** Keep canonical server profile version, push edits independently, combine request precondition or sync with scan endpoint when appropriate.

**Acceptance test:** Measure scan startup latency; changed allergies are applied without duplicate reads.

### App/architecture

#### EI-177 · P2 · Confirmed — Graphics capability initialized without await or reactive state

**File:** `mobile/lib/main.dart:39`

**Source anchor:** `GraphicsMode.load();`

**Problem / impact:** Asynchronous load may finish after onboarding reads static flags, and no listenable notification updates them.

**Suggested fix:** Await critical capability or expose reactive state and keep UI nonblocking.

**Acceptance test:** Delay native graphics response; onboarding shows correct supported options once ready.

### App/UI

#### EI-178 · P2 · Confirmed — About screen displays stale app version

**File:** `mobile/lib/screens/about_screen.dart:12`

**Source anchor:** `defaultValue: '2.3.0+14'`

**Problem / impact:** Pubspec is 2.3.1+144 and CI supplies GIT_COMMIT only; fallback APP_VERSION is 2.3.0+14.

**Suggested fix:** Read native package metadata or pass exact pubspec version through CI; use one source of truth.

**Acceptance test:** Built APK About version equals manifest version and pubspec.

#### EI-179 · P2 · Confirmed — Non-Latin and punctuation-only search matches everything

**File:** `mobile/lib/screens/additives_screen.dart:62`

**Source anchor:** `compactHaystack.contains(compactQuery)`

**Problem / impact:** ASCII-only normalization yields empty compact query, and every string contains empty text. Nonempty Hindi or Arabic input therefore returns full catalog.

**Suggested fix:** Only compare compact form if nonempty; use Unicode-aware normalization and translated catalog search.

**Acceptance test:** Search non-Latin query and punctuation; results are meaningful or explicit no matches.

#### EI-180 · P2 · Confirmed — Additive catalog builds eager list

**File:** `mobile/lib/screens/additives_screen.dart:65`

**Source anchor:** `return Column(`

**Problem / impact:** Filtered catalog entries rendered in Column, not lazily built; repeated queries reconstruct whole filtered collection.

**Suggested fix:** Use lazy list/slivers with stable keys and precomputed search index where profiling justifies it.

**Acceptance test:** Scroll and search large catalog without dropped frames; same result ordering.

#### EI-181 · P2 · Confirmed — Guide body and errors hardcoded English

**File:** `mobile/lib/screens/additives_screen.dart:45`

**Source anchor:** `labelText: 'Search additives'`

**Problem / impact:** Guide search label, evidence caveat, empty/error copy bypass locale system.

**Suggested fix:** Localize guide copy and catalog display text independently from stable additive codes.

**Acceptance test:** Guide tested in RTL, Hindi and Spanish; codes unchanged.

### App/history

#### EI-182 · P2 · Confirmed — Manual save CTA misrepresents already server-saved scan

**File:** `mobile/lib/screens/food_result_screen.dart:429`

**Source anchor:** `label: result.isFixture`

**Problem / impact:** Server persists on success and scanner adds local cache before result opens. If cache is cleared, Save only writes local cache while claiming history save.

**Suggested fix:** Show server-saved status independent from cache; use explicit cache action or remove redundant CTA.

**Acceptance test:** Server-saved result remains saved after local cache clear; UI does not imply upload.

### Website/history

#### EI-183 · P2 · Confirmed — Clear history is sequential and partially applied

**File:** `src/components/features/ImageUploadForm.tsx:560`

**Source anchor:** `for (const id of ids)`

**Problem / impact:** Client first loads all pages then deletes individually; mid-operation failure leaves partial deletion and stale UI. N scans yield N deletion calls.

**Suggested fix:** Use authenticated bulk delete job/bounded batches, report partial progress, refresh canonical list after failure.

**Acceptance test:** Inject failure halfway through 100 records; remaining count accurate and retry resumes.

#### EI-184 · P2 · Confirmed — Bulk clear does not reset all history pagination state

**File:** `src/components/features/ImageUploadForm.tsx:91`

**Source anchor:** `setRecentScans([]);`

**Problem / impact:** Success clears recentScans but does not reset cursor inside handleClearHistory; stale Load more state may persist.

**Suggested fix:** Reset cursor, selected record and history state or trigger authoritative reload.

**Acceptance test:** Clear after multiple pages; no stale cursor or deleted results shown.

### Legacy/selfhost

#### EI-185 · P2 · Confirmed — Flutter web still uses inherited sync API

**File:** `mobile/lib/services/server/server_link.dart:29`

**Source anchor:** `net.send('GET', 'api/state')`

**Problem / impact:** Flutter web store connects to legacy state API with x-gymmane-rev, separate from Next.js food endpoints; app has no unified self-host account model.

**Suggested fix:** Define supported web targets; isolate/remove legacy Flutter web sync or document separate product and security boundary.

**Acceptance test:** Next.js and supported Flutter web behavior documented, no unexpected legacy state upload.

### Build/testing

#### EI-186 · P1 · Gap — Repository license scope is inconsistent with inherited Flutter terms

**File:** `README.md:564`

**Source anchor:** `This project is licensed under the **MIT License**`

**Problem / impact:** Root README declares MIT, while mobile/LICENSE and mobile/ADDITIONAL_TERMS.md preserve GPL-3.0-only and specific attribution. About UI inspected lacks the exact required attribution phrase; distribution obligations need review.

**Suggested fix:** Clarify per-component license scope and retain required source/notice/attribution. Get qualified legal review before redistributing covered code; do not delete credits during cleanup.

**Acceptance test:** README, release notices, About and source distribution consistently reflect applicable component licenses.

## Cross-file remediation bundles

These are the exact existing files to start with for multi-file fixes; add new modules only if needed. Each issue also identifies a primary line above.

| Bundle | Files to change/review together |
|---|---|
| Welcome and session identity | `mobile/lib/main.dart`, `mobile/lib/services/food_auth_service.dart`, `mobile/lib/models/food_contracts.dart`, `mobile/lib/screens/onboarding_screen.dart`, `mobile/lib/screens/settings_screen.dart`, `mobile/lib/services/food_account_media.dart`, `mobile/lib/widgets/food_medal_shelf.dart`, `mobile/test/food_account_isolation_test.dart` |
| Additive and allergy evidence | `src/ai/flows/product-analysis-types.ts`, `src/ai/flows/product-analysis.ts`, `src/lib/scan-service.ts`, `src/lib/allergens.ts`, `mobile/lib/services/food_scan_service.dart`, `mobile/lib/models/food_contracts.dart`, `mobile/lib/screens/food_result_screen.dart`, `mobile/lib/widgets/food_medal_shelf.dart`, `mobile/test/food_full_journey_test.dart`, `mobile/test/food_scan_service_test.dart` |
| Scanner responsiveness and retry | `mobile/lib/screens/scanner_sheet.dart`, `mobile/lib/services/food_scan_service.dart`, `mobile/lib/services/food_auth_service.dart`, `src/lib/scan-service.ts`, `src/lib/quota.ts`, `src/lib/image-validation.ts` |
| History and local storage | `mobile/lib/screens/scan_history_screen.dart`, `mobile/lib/services/food_scan_service.dart`, `mobile/lib/models/food_contracts.dart`, `mobile/lib/services/food_backup.dart`, `mobile/lib/screens/home_screen.dart`, `mobile/lib/screens/profile_screen.dart`, `src/app/api/history/route.ts`, `src/components/features/ImageUploadForm.tsx` |
| Website authentication and camera | `src/context/AuthContext.tsx`, `src/components/features/AuthForm.tsx`, `src/utils/authActions.ts`, `src/components/features/ImageUploadForm.tsx`, `src/app/api/auth/[...action]/route.ts`, `src/app/api/profile/route.ts` |
| Security and retention | `src/app/api/auth/[...action]/route.ts`, `src/lib/google-auth-challenges.ts`, `src/lib/request.ts`, `src/lib/quota.ts`, `src/app/api/history/route.ts`, `src/app/api/profile/route.ts`, `src/app/support/page.tsx`, `firestore.rules` |
| Theme, navigation and state | `mobile/lib/app/app_shell.dart`, `mobile/lib/state/fit_core.dart`, `mobile/lib/state/fit_state.dart`, `mobile/lib/app/eatinformed_app.dart`, `mobile/lib/theme/app_colors.dart`, `mobile/lib/screens/settings_screen.dart`, `mobile/lib/screens/profile_screen.dart` |
| APK upgrades and CI | `mobile/android/app/build.gradle.kts`, `mobile/pubspec.yaml`, `.github/workflows/build-apk.yml`, `mobile/lib/screens/about_screen.dart` |
| Legacy server and license scope | `mobile/server/lib/src/config.dart`, `mobile/server/lib/src/server.dart`, `mobile/compose.yaml`, `mobile/README.md`, `README.md`, `mobile/ADDITIONAL_TERMS.md`, `mobile/lib/screens/about_screen.dart` |

## Naming migration map

| Existing | Proposed | Compatibility |
|---|---|---|
| `FitState`, `fit` | `AppState` split into `AppNavigationState`, `UiPreferences`, `AccountProfileState` | Gradual adapter; no broad find-and-replace |
| `goProgress`, `progress` | `goScanHistory`, `scanHistory` | Preserve route aliases for old links |
| `goExercises`, `exercises` | `goFoodGuide`, `foodGuide` | Preserve legacy routes during migration |
| `ensureGuestSession` | `ensureAuthenticatedSession` + `createGuestSession` | Explicit signed-out behavior |
| `healthRating` | `rating` / `ratingOutOfFive` | Convert old strings safely |
| `grocery_pro` | `label_master` (display name already Label Master) | Retain old persisted ID or alias; avoid re-awarding |
| `ember`, `onEmber`, `brass` | semantic action/brand tokens | Keep existing neutrals, danger, warning; only brand accent change |
| `_at`, `_go`, `_finish` in onboarding | `currentStep`, `goToStep`, `completeOnboarding` | Local rename only, no serialized key changes |
| `gm_`, `gymmane_v1` | compatibility reader + canonical namespace | Existing backups and old state must still load |
| `NutriScanLogo` | `EatInformedLogo` | Rename component only after checking imports |

## Recommended implementation order

| Stage | Work | Gate |
|---|---|---|
| 0 | Freeze snapshot, capture current signed APK and upgrade manifest, preserve license/credit | No source changes until baseline recorded |
| 1 | Auth/session coordinator, guest adoption, Welcome, canonical additive and allergen contracts | Account isolation and backend-contract tests |
| 2 | Responsive scanner, retry/idempotency, history cache, web camera lifecycle | Device and browser journeys, no duplicate scans |
| 3 | Backend abuse controls, bridge retirement, retention, deletion/export | Firebase emulator + deployed config review |
| 4 | Local storage split, naming and navigation migration, resource reachability | Old backups and account data still work; APK and frame benchmarks |
| 5 | Localize active screens, theme semantic tokens, accessibility, docs and CI | Screenshot matrix and release upgrade check |

## Positive controls worth preserving

- Firestore rules deny direct client reads and writes; backend Admin SDK routes scope records to verified identity.
- Scan API validates image content using Sharp, caps body size, verifies idempotency keys and reserves quota transactionally.
- Tokens use FlutterSecureStorage rather than plain SharedPreferences for active session credentials.
- Native Google challenge has nonce expiry and transaction-based one-time consumption.
- Existing Google member conflict fallback is intentionally separate from unverified guest merge.
- AI prompt distinguishes contains versus may-contain and warns against treating absence as allergy safety. Preserve these protections and improve missing-evidence handling.
- Existing Nunito, glass navigation, Passport pull-to-edit, light/dark/AMOLED neutrals should be preserved unless a measured bug requires change.

## Verification plan (not executed)

Run from a clean checkout in a controlled environment: `npm ci`, `npm run typecheck`, `npm run lint`, `npm test`, `npm run test:integration`, `npm run build`, `npm run test:browser`; in mobile `flutter pub get`, `flutter analyze`, targeted tests plus full supported suite. No real API keys or user data in tests. Verify signed APK upgrade, fresh launch, offline startup, guest quota, guest→new member, guest→existing member, account switch, logout, Welcome and Additive Detective, gallery permission recovery, scan retries, history paging/delete, backup restore, 320dp/landscape/RTL and large text. Test actual labels with small-print and cross-contact statements; do not claim medical safety.

## Limitations and open questions

No direct production Firebase deployment, website, device screenshots from this exact running build, APK metadata, performance traces, full dependency security database or CI run were verified. Source audit cannot establish that every reported UI issue occurs on the user’s device. Existing audit docs are useful historical context but not proof that fixes in this archive passed current runtime tests. No implementation changes made. This report prioritizes preserving the existing product UI rather than replacing the stack or deleting legacy data blindly.
