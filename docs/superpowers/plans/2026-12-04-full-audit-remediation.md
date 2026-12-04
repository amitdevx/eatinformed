# Full Audit Remediation Implementation Plan

> **For agentic workers:** Use the executing-plans skill to implement task by task after user approval. No implementation, commit, push or deployment is authorized by this document.

**Goal:** Close all 186 register observations with evidence, preserving existing work and preventing partial fixes from being marked complete.

**Architecture:** Retain Flutter Android, Next.js API/web and Firebase. Repair contracts and account ownership at existing boundaries; introduce only the small durable state needed for recovery and deletion.

**Tech Stack:** Flutter/Dart, Next.js/TypeScript, Firebase Auth/Firestore, NVIDIA NIM, GitHub Actions, Vercel.

**Spec:** `/home/amitdevx/Downloads/EatInformed-Full-Stack-Audit/FULL_AUDIT.md`, `ISSUE_REGISTER.tsv`; current reconciliation: `docs/audits/2026-12-04/ISSUE_RECONCILIATION.tsv`.

## Global constraints

- Preserve the dirty working tree; do not reset, overwrite, or treat uncommitted fixes as deployed.
- No partial closure: passing implementation checks alone does not prove device or production acceptance.
- Keep authentication, deny-all rules, quota controls, input validation, attribution and backward-compatible data readers.
- No speculative framework rewrite or new dependency without a demonstrated need.
- Keep product visual design; palette changes require a concrete approved design.
- Record exact tested commit/artifact/configuration for final release.

## Review focus

1. Crash between session writes must restore a coherent UID or deliberately sign out.
2. Concurrent account deletion/scan completion must not recreate deleted data.
3. Provider terminal 502 versus transport timeout must produce different retry behavior.
4. Local imports and stale cache must never become verified cloud history or lifetime achievements.
5. Universal-to-split and split-to-universal upgrades must both preserve installed data.

## Stage 0 — Freeze and reproduce

- [ ] Preserve baseline status and existing changes; record current HEAD `df49d15413020c42896f4fc006c7bd6527cea2c6`.
- [ ] Reproduce media switch failure with an isolated temporary media directory; retain the failing assertion.
- [ ] Capture previous distributed APK version codes/signers. Do not infer from pubspec alone.
- [ ] Run current commands in the evidence report and record all failure names.
- [ ] Partition existing edits into reviewable subsystem changes without dropping user work.

## Stage 1 — Account integrity and startup

**Test targets:** mobile/test/food_account_isolation_test.dart, mobile/test/native_google_auth_test.dart, mobile/test/food_onboarding_test.dart, mobile/test/startup_resilience_test.dart.

**Implementation direction:** Use one generation-bound session coordinator and recoverable versioned session state. Preserve same-UID data; require explicit conflict handling for an existing member. Fix first-owner media adoption before further storage migration. Persist account onboarding evidence and retry optional milestone writes independently.

**Shared gate:** Reproduce each open behavior first; for an existing candidate fix add/run its acceptance regression rather than rewriting it. Review the full subsystem diff and commit only the verified coherent change during approved execution.

### EI-001 — Welcome lost when guest UID changes

**Primary file:** `mobile/lib/services/food_auth_service.dart` (original line 283; locate current symbol/anchor before editing).

**Current evidence:** Local-guest scans and milestones now migrate, but persistence is not atomic; verify interrupted adoption and member isolation.

- [ ] Establish the regression/measurement: Complete onboarding, force local-to-Firebase guest adoption, assert Welcome stays earned and no member data leaks.
- [ ] Complete the smallest repair: Migrate only verified same-device local guest data atomically; reconcile welcome after account adoption, not just startup; never copy between unrelated member UIDs.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-002 — Signed-out is also a guest

**Primary file:** `mobile/lib/models/food_contracts.dart` (original line 82; locate current symbol/anchor before editing).

**Current evidence:** Explicit signedOut state and guest-creation guard added; targeted signed-out test passes.

- [ ] Establish the regression/measurement: Logout, open history/scan, verify no network guest creation until user chooses it.
- [ ] Complete the smallest repair: Use explicit session modes; distinguish signed-out from anonymous guest; require deliberate Continue as guest.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-003 — Startup can fail on achievement persistence

**Primary file:** `mobile/lib/main.dart` (original line 42; locate current symbol/anchor before editing).

**Current evidence:** runApp precedes initialization; startup retry widget test passes. Milestone errors are logged rather than surfaced for retry.

- [ ] Establish the regression/measurement: Inject a failed preferences write and verify startup reaches a retryable UI.
- [ ] Complete the smallest repair: Render a recoverable bootstrap screen; handle achievement persistence errors without blocking startup.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-004 — Welcome granted to signed-out bucket

**Primary file:** `mobile/lib/main.dart` (original line 42; locate current symbol/anchor before editing).

**Current evidence:** Signed-out excluded, but startup still uses global fit.onboarded rather than account onboarding evidence.

- [ ] Establish the regression/measurement: Cold start explicitly signed out; no signed-out achievements written.
- [ ] Complete the smallest repair: Make account eligibility explicit, exclude signed-out and record an account-level onboarding event.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-005 — Returning user may lose allergy preferences

**Primary file:** `mobile/lib/screens/onboarding_screen.dart` (original line 109; locate current symbol/anchor before editing).

**Current evidence:** Draft hydrates at init; Continue as guest unconditionally sets defaultGuest. Verify existing Firebase guest retains identity and preferences.

- [ ] Establish the regression/measurement: Seed guest allergies, interrupt onboarding, resume and finish without edits; values unchanged.
- [ ] Complete the smallest repair: Hydrate account-scoped draft after auth on both paths; distinguish untouched from explicit empty.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-006 — Google response overwrites dirty allergies

**Primary file:** `mobile/lib/services/food_auth_service.dart` (original line 187; locate current symbol/anchor before editing).

**Current evidence:** Pending guest allergies merge into any resulting Google identity; existing-member fallback needs explicit conflict policy, not automatic cross-UID merge.

- [ ] Establish the regression/measurement: Link guest with unsynced allergy; ensure it survives or a conflict is shown.
- [ ] Complete the smallest repair: Merge based on explicit dirty state and account-link semantics; prompt when existing-account conflicts occur.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-007 — Profile save can race logout

**Primary file:** `mobile/lib/services/food_auth_service.dart` (original line 274; locate current symbol/anchor before editing).

**Current evidence:** Profile writes enter auth queue with generation checks; delayed logout/profile persistence acceptance case still required.

- [ ] Establish the regression/measurement: Delay PATCH completion while logging out/switching, verify next launch stays correct.
- [ ] Complete the smallest repair: Use generation-bound profile commit in same auth coordinator; recheck generation before persistence.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-008 — Session is persisted in multiple independent writes

**Primary file:** `mobile/lib/services/food_auth_service.dart` (original line 319; locate current symbol/anchor before editing).

**Current evidence:** Envelope and legacy credentials are both written; malformed envelope falls back and member restore no longer consistently checks legacy UID. Interrupted-write recovery remains open.

- [ ] Establish the regression/measurement: Interrupt each persistence step and restore only coherent identity.
- [ ] Complete the smallest repair: Use a versioned single secure session envelope with recovery and atomic account metadata reconciliation.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-009 — Onboarding requires internet even for local setup

**Primary file:** `mobile/lib/screens/onboarding_screen.dart` (original line 79; locate current symbol/anchor before editing).

**Current evidence:** Guest onboarding now local; verify first-launch airplane mode and existing guest continuation.

- [ ] Establish the regression/measurement: Airplane-mode fresh install can browse locally, scans explain connection requirement.
- [ ] Complete the smallest repair: Permit local onboarding, require online authentication only for scan/history, clearly show offline state.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-010 — Guest default account details reset on restore

**Primary file:** `mobile/lib/services/food_auth_service.dart` (original line 286; locate current symbol/anchor before editing).

**Current evidence:** Guest profile restored from preferences; saveProfile guest path must update the same durable profile, and adoption must not overwrite it with defaults.

- [ ] Establish the regression/measurement: Restart guest; display name and avatar semantics remain consistent.
- [ ] Complete the smallest repair: Keep a single account-scoped local profile for guests, preserving locked-name policy and media.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-011 — Welcome failure can interrupt post-login presentation

**Primary file:** `mobile/lib/screens/settings_screen.dart` (original line 193; locate current symbol/anchor before editing).

**Current evidence:** Settings reconciliation changed; inject milestone failure after successful auth and verify final profile/media.

- [ ] Establish the regression/measurement: Force milestone write failure during sign-in; authenticated profile still displays.
- [ ] Complete the smallest repair: Commit auth and account UI first; reconcile milestone asynchronously with retry and independent error state.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-012 — Navigation after disposed onboarding

**Primary file:** `mobile/lib/screens/onboarding_screen.dart` (original line 800; locate current symbol/anchor before editing).

**Current evidence:** Check every mounted/generation boundary after auth and media, including disposal during onboarding.

- [ ] Establish the regression/measurement: Dispose onboarding during Google exchange; no controller errors or late navigation.
- [ ] Complete the smallest repair: Check mounted and operation generation immediately before all UI changes and navigation.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-013 — Avatar selection commits before onboarding completion

**Primary file:** `mobile/lib/screens/onboarding_screen.dart` (original line 164; locate current symbol/anchor before editing).

**Current evidence:** Draft photo introduced; verify cancel and completion paths.

- [ ] Establish the regression/measurement: Pick avatar then cancel onboarding; original avatar preserved.
- [ ] Complete the smallest repair: Use draft avatar bytes; commit on finish or offer explicit save.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-014 — Media switch is not transactional

**Primary file:** `mobile/lib/services/food_account_media.dart` (original line 28; locate current symbol/anchor before editing).

**Current evidence:** FAILED current avatar/cover switch test: expected [1,2,3], got null. First-owner restore clears fit, saves captured legacy bytes but does not restore them into fit; next switch can erase saved file.

- [ ] Establish the regression/measurement: Rapidly switch A→B→A with delayed preferences, verify correct avatar and cover.
- [ ] Complete the smallest repair: Serialize account transitions and store/load media using immutable UID snapshot; guard all commits.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-015 — Media duplication in SharedPreferences

**Primary file:** `mobile/lib/services/food_account_media.dart` (original line 22; locate current symbol/anchor before editing).

**Current evidence:** Per-account files added, but global fit profile still contains base64; first-owner migration regression and swallowed file errors remain.

- [ ] Establish the regression/measurement: Compare stored size and startup with large cover/avatar before and after migration.
- [ ] Complete the smallest repair: Use account-specific image files plus lightweight metadata; migrate existing base64 values.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-016 — Guest reset is local-only

**Primary file:** `mobile/lib/services/food_auth_service.dart` (original line 475; locate current symbol/anchor before editing).

**Current evidence:** Service explicitly describes local-only reset; verify UI consent and provide separate reliable cloud deletion.

- [ ] Establish the regression/measurement: Reset guest with server history; verify explicit consent and server deletion policy.
- [ ] Complete the smallest repair: Label action accurately; implement authenticated server guest deletion or clearly separate reset and deletion.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-017 — Guest and signed-out share metadata cleanup

**Primary file:** `mobile/lib/models/food_contracts.dart` (original line 431; locate current symbol/anchor before editing).

**Current evidence:** Distinct signed-out branch added; envelope/repository reconciliation still needs interruption coverage.

- [ ] Establish the regression/measurement: Round-trip every AccountState and verify identity fields.
- [ ] Complete the smallest repair: Use distinct persistence schema for guest, member, signed-out and offline; avoid boolean overload.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-018 — Production OAuth client ID hardwired

**Primary file:** `mobile/lib/services/native_google_auth.dart` (original line 40; locate current symbol/anchor before editing).

**Current evidence:** Environment validation changed; verify staging and production builds against actual Firebase audience.

- [ ] Establish the regression/measurement: Build staging and production with distinct IDs; verify token audience on each.
- [ ] Complete the smallest repair: Supply environment-specific client ID via CI and validate it against build Firebase configuration.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-019 — Native login Android-only

**Primary file:** `mobile/lib/services/native_google_auth.dart` (original line 50; locate current symbol/anchor before editing).

**Current evidence:** Android-only description and native availability guard changed; unsupported platform UI needs verification.

- [ ] Establish the regression/measurement: Unsupported platform shows deliberate disabled state, not exception toast.
- [ ] Complete the smallest repair: Advertise Android-only until other platform flows are implemented or hide unavailable actions.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-020 — Misleading authentication method name

**Primary file:** `mobile/lib/services/food_auth_service.dart` (original line 92; locate current symbol/anchor before editing).

**Current evidence:** ensureGuestSession name and combined responsibilities remain.

- [ ] Establish the regression/measurement: Callers explicitly specify allowed session transitions.
- [ ] Complete the smallest repair: Rename to ensureAuthenticatedSession; separate createGuestSession and requireMemberSession.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-174 — Settings Google sign-in lacks in-flight UI guard

**Primary file:** `mobile/lib/screens/settings_screen.dart` (original line 181; locate current symbol/anchor before editing).

**Current evidence:** Settings sign-in guard added; native and UI duplicate-tap integration required.

- [ ] Establish the regression/measurement: Rapidly tap twice; one challenge, one picker and one final state.
- [ ] Complete the smallest repair: Use shared sign-in controller and disable both account buttons during entire operation, including network and media transitions.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-175 — Allergy changes remain pending until scan or profile save

**Primary file:** `mobile/lib/screens/settings_screen.dart` (original line 1806; locate current symbol/anchor before editing).

**Current evidence:** Allergy editor still sets local repository; check every save route for independent sync and failure state.

- [ ] Establish the regression/measurement: Edit on mobile and inspect server from another client before scanning; policy accurately reflected.
- [ ] Complete the smallest repair: Sync on explicit save or queued online write; surface pending/failed state and conflict handling.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-176 — Extra profile network roundtrip for every scan

**Primary file:** `mobile/lib/services/food_auth_service.dart` (original line 172; locate current symbol/anchor before editing).

**Current evidence:** syncAllergiesBeforeScan still performs GET/PATCH each scan.

- [ ] Establish the regression/measurement: Measure scan startup latency; changed allergies are applied without duplicate reads.
- [ ] Complete the smallest repair: Keep canonical server profile version, push edits independently, combine request precondition or sync with scan endpoint when appropriate.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-177 — Graphics capability initialized without await or reactive state

**Primary file:** `mobile/lib/main.dart` (original line 39; locate current symbol/anchor before editing).

**Current evidence:** Graphics load awaited inside startup gate.

- [ ] Establish the regression/measurement: Delay native graphics response; onboarding shows correct supported options once ready.
- [ ] Complete the smallest repair: Await critical capability or expose reactive state and keep UI nonblocking.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

## Stage 2 — Canonical scan evidence and achievements

**Test targets:** tests/quota-and-security.test.ts, tests/firebase.integration.ts, mobile/test/food_scan_service_test.dart, mobile/test/food_full_journey_test.dart.

**Implementation direction:** Keep schemaVersion backward compatible while sharing real backend JSON fixtures with Dart. Preserve structured nutrition and unknown evidence. Derive additives identically for live/history responses using token-boundary matching. Use server-owned milestone events with original timestamps; imported local records cannot create verified events.

**Shared gate:** Reproduce each open behavior first; for an existing candidate fix add/run its acceptance regression rather than rewriting it. Review the full subsystem diff and commit only the verified coherent change during approved execution.

### EI-021 — Additive Detective cannot be earned via normal API

**Primary file:** `mobile/lib/services/food_scan_service.dart` (original line 261; locate current symbol/anchor before editing).

**Current evidence:** Client catalog matching added only to live scans; history mapping does not derive additives. Catalog failure becomes empty forever and substring matching lacks token boundaries.

- [ ] Establish the regression/measurement: Real backend-contract fixture with known additive unlocks achievement; no additive does not.
- [ ] Complete the smallest repair: Add versioned additive evidence schema shared by clients, or derive validated additive IDs from ingredients using catalog; require source evidence.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-022 — No cloud achievement source of truth

**Primary file:** `mobile/lib/models/food_contracts.dart` (original line 326; locate current symbol/anchor before editing).

**Current evidence:** Milestones remain local; no canonical cloud achievement ledger.

- [ ] Establish the regression/measurement: Earn on device A; login on B and verify same unlocks and original earned dates.
- [ ] Complete the smallest repair: Persist idempotent milestone events per UID or derive on backend from canonical events; merge local legacy unlocks with validation.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-023 — Food backup omits achievements

**Primary file:** `mobile/lib/services/food_backup.dart` (original line 8; locate current symbol/anchor before editing).

**Current evidence:** Backup v2 exports awards but restore accepts arbitrary IDs/dates and mutates before durable commit.

- [ ] Establish the regression/measurement: Export then restore on empty same account; timestamps and earned status survive.
- [ ] Complete the smallest repair: Version backup format with earned IDs and timestamps; validate supported IDs and ownership.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-024 — Incorrect historical unlock timestamps

**Primary file:** `mobile/lib/models/food_contracts.dart` (original line 582; locate current symbol/anchor before editing).

**Current evidence:** Uses earliest cached scan dates; incomplete history cannot establish canonical first event.

- [ ] Establish the regression/measurement: Import 2025 scan in 2026; First Scan earned date follows defined policy.
- [ ] Complete the smallest repair: Compute from canonical first qualifying event timestamps or store award events.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-025 — Label Master based on cached records

**Primary file:** `mobile/lib/models/food_contracts.dart` (original line 589; locate current symbol/anchor before editing).

**Current evidence:** Uses totalScans, but backend decrements it on deletion; retained-count behavior is not lifetime events.

- [ ] Establish the regression/measurement: Five successful scans with a deletion or partial cache behave according to documented policy.
- [ ] Complete the smallest repair: Define lifetime versus currently retained scans explicitly; use server count/event ledger.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-026 — Wrong unlock instruction for Welcome

**Primary file:** `mobile/lib/widgets/food_medal_shelf.dart` (original line 78; locate current symbol/anchor before editing).

**Current evidence:** Welcome hint changed; other medals still share generic scan hint rather than exact threshold.

- [ ] Establish the regression/measurement: Open each locked milestone; its condition is correct and localized.
- [ ] Complete the smallest repair: Define unlock hint per milestone, including Welcome completion/reconciliation.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-027 — Fixed achievement shelf height

**Primary file:** `mobile/lib/widgets/food_medal_shelf.dart` (original line 110; locate current symbol/anchor before editing).

**Current evidence:** Shelf layout changed; require 320dp, RTL, large-text rendering.

- [ ] Establish the regression/measurement: No overflow or clipped milestone titles at 1.5× text and 320dp.
- [ ] Complete the smallest repair: Use adaptive content height and flexible label; test large text and RTL.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-028 — Hardcoded US-style earned dates

**Primary file:** `mobile/lib/widgets/food_medal_shelf.dart` (original line 76; locate current symbol/anchor before editing).

**Current evidence:** Locale-aware DateFormat added; surrounding text still English.

- [ ] Establish the regression/measurement: en-IN, hi-IN and de date formatting follow locale.
- [ ] Complete the smallest repair: Use locale-aware DateFormat and localized strings.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-029 — Achievement identifier mismatches title

**Primary file:** `mobile/lib/models/food_contracts.dart` (original line 312; locate current symbol/anchor before editing).

**Current evidence:** label_master canonical ID with grocery_pro reader alias added; migration acceptance still required.

- [ ] Establish the regression/measurement: Old grocery_pro records still resolve to Label Master after migration.
- [ ] Complete the smallest repair: Use canonical semantic ID for new code with backward-compatible alias/migration; never invalidate existing unlocks.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-030 — No unlock celebration in active food shelf

**Primary file:** `mobile/lib/widgets/food_medal_shelf.dart` (original line 96; locate current symbol/anchor before editing).

**Current evidence:** No verified one-shot food unlock event/celebration.

- [ ] Establish the regression/measurement: First onboarding completion and first scan show one celebration each, never on every launch.
- [ ] Complete the smallest repair: Emit food milestone-unlocked event, show nonblocking reduced-motion-aware celebration if desired; don't add a separate screen unless needed.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-122 — Fallback retries same model

**Primary file:** `src/ai/nim.ts` (original line 16; locate current symbol/anchor before editing).

**Current evidence:** Fallback model is configurable but defaults to same model; document retry versus fallback.

- [ ] Establish the regression/measurement: Primary 429/5xx triggers approved secondary, or explicit same-model retry policy.
- [ ] Complete the smallest repair: Either rename to retryWithDeadline or configure verified secondary vision model with compatible schema and quality tests.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-123 — Truncated/invalid output not retried

**Primary file:** `src/ai/nim.ts` (original line 27; locate current symbol/anchor before editing).

**Current evidence:** Output retry added for invalid/truncated output; validate bounded call count/deadline.

- [ ] Establish the regression/measurement: Truncated first result can retry when budget allows, capped attempts.
- [ ] Complete the smallest repair: Use explicit retryability taxonomy and remaining deadline; don't retry permanent config errors.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-124 — Provider deadline excludes pre/post work

**Primary file:** `src/ai/flows/product-analysis.ts` (original line 7; locate current symbol/anchor before editing).

**Current evidence:** Provider deadline starts at request entry, but DB/postprocessing persistence have no overall deadline.

- [ ] Establish the regression/measurement: Inject slow auth/Sharp/Firestore, route returns recoverable terminal state before platform timeout.
- [ ] Complete the smallest repair: Create end-to-end deadline at route entry, reserve time for persistence and propagate remaining time.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-125 — Most AI arrays/strings lack explicit field bounds

**Primary file:** `src/ai/flows/product-analysis-types.ts` (original line 11; locate current symbol/anchor before editing).

**Current evidence:** Schema limits added; unit regression passed.

- [ ] Establish the regression/measurement: Oversized ingredients/nutrients/warnings rejected safely.
- [ ] Complete the smallest repair: Add per-field and array bounds, define truncation/reject policy and cap response size.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-126 — Missing allergen evidence becomes not_seen

**Primary file:** `src/ai/flows/product-analysis-types.ts` (original line 51; locate current symbol/anchor before editing).

**Current evidence:** Missing evidence uses not_assessed; cross-client fixture verification required.

- [ ] Establish the regression/measurement: Missing allergen object renders not assessed, never implies absent allergens.
- [ ] Complete the smallest repair: Use unknown/not_assessed fallback, preserve distinct unreadable and not_seen evidence states; clients explain uncertainty.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-127 — Multi-word custom allergen matching fails

**Primary file:** `src/lib/allergens.ts` (original line 15; locate current symbol/anchor before editing).

**Current evidence:** Multiword/custom matching changed; unit allergen tests pass, broaden Unicode/phrase fixtures.

- [ ] Establish the regression/measurement: Custom 'coconut oil' matches whole phrase but not unrelated substring.
- [ ] Complete the smallest repair: Normalize phrases and match token sequences with boundaries; shared deterministic matcher.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-128 — Personalized matching ignores explicit statements

**Primary file:** `src/lib/scan-service.ts` (original line 51; locate current symbol/anchor before editing).

**Current evidence:** Explicit contains/may-contain now passed to matcher; evidence provenance fixture required.

- [ ] Establish the regression/measurement: Peanut preference plus 'May contain peanuts' produces cross-contact alert, not definite ingredient match.
- [ ] Complete the smallest repair: Match separately against ingredients, contains, mayContain; retain provenance and never infer safety.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-129 — Body limit conflicts with exact image max

**Primary file:** `src/lib/image-validation.ts` (original line 10; locate current symbol/anchor before editing).

**Current evidence:** Image max adjusted for body limit; exact-boundary tests required.

- [ ] Establish the regression/measurement: Boundary tests just below/above max match API messages.
- [ ] Complete the smallest repair: Align encoded body cap with binary cap plus small envelope or lower documented binary max consistently.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-171 — Tests use unsupported API field

**Primary file:** `mobile/test/food_full_journey_test.dart` (original line 130; locate current symbol/anchor before editing).

**Current evidence:** Live additive derivation added but history fixture contract remains divergent.

- [ ] Establish the regression/measurement: Contract regression fails if client consumes undeclared field.
- [ ] Complete the smallest repair: Generate/shared JSON contract fixtures from backend schema; run Dart parser against exact responses.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-172 — Welcome test misses full identity transition

**Primary file:** `mobile/test/food_account_isolation_test.dart` (original line 18; locate current symbol/anchor before editing).

**Current evidence:** Account tests added; one fails and full promotion/reset/link/reinstall matrix missing.

- [ ] Establish the regression/measurement: All paths check Welcome visible/earned exactly once and account isolation.
- [ ] Complete the smallest repair: Add end-to-end regression for local guest promotion, reset, same UID link, existing member switch and reinstall.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

## Stage 3 — Scanner lifecycle, retries and website auth

**Test targets:** mobile/test/scanner_lifecycle_test.dart, mobile/test/scanner_honesty_test.dart, tests/browser/layout.spec.ts; add focused browser scanner/auth tests.

**Implementation direction:** Return an explicit operation completion/retry classification from the API. Preserve keys for ambiguous transport outcomes and pending operations; rotate only on deliberate retry of a terminal operation. Bind every callback to UID plus request generation. Bound bytes and deadlines, retain label resolution, and reconcile completed scans independently of sheet lifetime.

**Shared gate:** Reproduce each open behavior first; for an existing candidate fix add/run its acceptance regression rather than rewriting it. Review the full subsystem diff and commit only the verified coherent change during approved execution.

### EI-031 — Camera viewfinder can overflow short layouts

**Primary file:** `mobile/lib/screens/scanner_sheet.dart` (original line 403; locate current symbol/anchor before editing).

**Current evidence:** Scanner layout substantially changed; device/layout matrix not yet verified.

- [ ] Establish the regression/measurement: 320×568, landscape, tablet, keyboard/system insets: no overflow and shutter visible.
- [ ] Complete the smallest repair: Use LayoutBuilder and Flexible/Expanded preview with bounded aspect-preserving crop; scroll secondary instructions if needed.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-032 — Completed failed scans cannot retry same photo

**Primary file:** `mobile/lib/screens/scanner_sheet.dart` (original line 297; locate current symbol/anchor before editing).

**Current evidence:** HTTP failure terminal flag requires status <500, so stored provider 502/scan_interrupted 504 retains key indefinitely. Fix using explicit server operation state.

- [ ] Establish the regression/measurement: Simulate provider 502, retry same photo intentionally; new key only when terminal state known.
- [ ] Complete the smallest repair: Keep key for ambiguous transport/pending; rotate for explicitly new attempt after terminal failure, respecting quota.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-033 — Scanner close during analysis drops local result

**Primary file:** `mobile/lib/screens/scanner_sheet.dart` (original line 316; locate current symbol/anchor before editing).

**Current evidence:** Result cache write still follows mounted check; closing sheet can skip local result reconciliation.

- [ ] Establish the regression/measurement: Dismiss while request pending; completed server result remains discoverable with status.
- [ ] Complete the smallest repair: Prevent accidental dismissal while submitting or move operation into app-level controller and surface completion in history.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-034 — Synchronous filesystem call on UI isolate

**Primary file:** `mobile/lib/screens/scanner_sheet.dart` (original line 276; locate current symbol/anchor before editing).

**Current evidence:** Original synchronous file anchor removed; validate capture path remains asynchronous.

- [ ] Establish the regression/measurement: Slow filesystem simulation does not block input or render.
- [ ] Complete the smallest repair: Use await File(path).exists and handle disposal after await.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-035 — Captured preview hides edges of label

**Primary file:** `mobile/lib/screens/scanner_sheet.dart` (original line 412; locate current symbol/anchor before editing).

**Current evidence:** Preview layout changed; verify full label edges after capture.

- [ ] Establish the regression/measurement: Photograph label with edge text; user can inspect full image before sending.
- [ ] Complete the smallest repair: Keep live crop for framing but add contain/zoom mode for captured photo with full boundaries.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-036 — Camera capture quality fixed

**Primary file:** `mobile/lib/screens/scanner_sheet.dart` (original line 122; locate current symbol/anchor before editing).

**Current evidence:** Camera still ResolutionPreset.high; measure small-print accuracy before choosing adaptive settings.

- [ ] Establish the regression/measurement: Measure OCR field accuracy for small-font labels on low/mid/high devices.
- [ ] Complete the smallest repair: Benchmark high versus veryHigh; allow document crop/zoom while capping upload size.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-037 — Quota read errors hidden

**Primary file:** `mobile/lib/screens/scanner_sheet.dart` (original line 60; locate current symbol/anchor before editing).

**Current evidence:** Inspect quota failure UI and recovery; no closure from changed layout alone.

- [ ] Establish the regression/measurement: Offline scanner displays unavailable quota rather than misleading empty header.
- [ ] Complete the smallest repair: Add typed quota state with retry and stale timestamp.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-038 — Quota header lacks reset time

**Primary file:** `mobile/lib/screens/scanner_sheet.dart` (original line 380; locate current symbol/anchor before editing).

**Current evidence:** Quota header still reports remaining/limit; add reset time and timezone/clock-safe countdown.

- [ ] Establish the regression/measurement: Four guest attempts then display next reset without submitting again.
- [ ] Complete the smallest repair: Show localized countdown/next available time when exhausted and disable costly repeat attempts.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-039 — Torch UI race

**Primary file:** `mobile/lib/screens/scanner_sheet.dart` (original line 185; locate current symbol/anchor before editing).

**Current evidence:** Torch busy flag added; verify rapid taps, dispose and camera replacement.

- [ ] Establish the regression/measurement: Rapid taps plus backgrounding do not leave stale torch icon.
- [ ] Complete the smallest repair: Serialize torch transitions and verify controller generation before updating.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-040 — Android gallery process-death recovery missing in this flow

**Primary file:** `mobile/lib/screens/scanner_sheet.dart` (original line 236; locate current symbol/anchor before editing).

**Current evidence:** Gallery picker remains; verify retrieveLostData integration/process-death recovery.

- [ ] Establish the regression/measurement: Simulate activity destruction while gallery open; recover selected file or clearly cancel.
- [ ] Complete the smallest repair: Add startup/picker lost-data recovery and explicit user confirmation to reopen draft.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-041 — Size limit enforced after allocation

**Primary file:** `mobile/lib/services/food_scan_service.dart` (original line 190; locate current symbol/anchor before editing).

**Current evidence:** File stat checks size before read; also bound decoded dimensions and file-change race.

- [ ] Establish the regression/measurement: Select 100MB file; rejected before allocating entire payload.
- [ ] Complete the smallest repair: Check File.length first and enforce bounded input during decode.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-042 — Valid images depend on filename extension

**Primary file:** `mobile/lib/services/food_scan_service.dart` (original line 197; locate current symbol/anchor before editing).

**Current evidence:** Filename extension gate removed; actual decoder remains authoritative.

- [ ] Establish the regression/measurement: Valid JPEG with extensionless name accepted; invalid JPEG bytes rejected.
- [ ] Complete the smallest repair: Use magic-byte/content decoder validation and allow valid camera/gallery formats according to policy.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-043 — Repeated normalization for same retry

**Primary file:** `mobile/lib/services/food_scan_service.dart` (original line 203; locate current symbol/anchor before editing).

**Current evidence:** Normalization cache keyed by path/length/mtime added; verify changed content invalidates.

- [ ] Establish the regression/measurement: Retry same photo uses identical payload bytes and avoids duplicate decode.
- [ ] Complete the smallest repair: Cache normalized bytes/digest for draft lifetime; clear on retake or account change.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-044 — No shared HTTP connection pool

**Primary file:** `mobile/lib/services/food_scan_service.dart` (original line 137; locate current symbol/anchor before editing).

**Current evidence:** Each request still creates/closes HttpClient.

- [ ] Establish the regression/measurement: Measure cold/warm requests; verify connection reuse and no token cross-account.
- [ ] Complete the smallest repair: Use injected shared transport with lifecycle, per-call timeout and cancellation.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-045 — Unbounded response buffering

**Primary file:** `mobile/lib/services/food_scan_service.dart` (original line 144; locate current symbol/anchor before editing).

**Current evidence:** Response streams still join without byte cap.

- [ ] Establish the regression/measurement: Oversized/malformed response fails without memory spike.
- [ ] Complete the smallest repair: Bound streamed responses by endpoint and map invalid JSON to safe typed error.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-136 — Camera cannot reopen after stopping stream

**Primary file:** `src/components/features/ImageUploadForm.tsx` (original line 260; locate current symbol/anchor before editing).

**Current evidence:** Camera lifecycle changed; browser reopen test required.

- [ ] Establish the regression/measurement: Camera→upload→camera, capture→retake, reset all show live preview.
- [ ] Complete the smallest repair: Track stream readiness separately from permission; reacquire when camera tab active and no live stream.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-137 — History truncates to six after new scan

**Primary file:** `src/components/features/ImageUploadForm.tsx` (original line 152; locate current symbol/anchor before editing).

**Current evidence:** Six-item truncation removed; paginated merge regression required.

- [ ] Establish the regression/measurement: Load 20 records, scan once, list retains all 21.
- [ ] Complete the smallest repair: Deduplicate and prepend without slicing canonical paginated history; use separate recent preview if needed.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-138 — Auth modal resumes with stale user closure

**Primary file:** `src/components/features/ImageUploadForm.tsx` (original line 903; locate current symbol/anchor before editing).

**Current evidence:** Pending-auth scan ref added; verify resolved identity and changed selected photo.

- [ ] Establish the regression/measurement: Anonymous/login modal returns and performs exactly one scan without repeated login prompt.
- [ ] Complete the smallest repair: Resume queued scan from verified auth-state change or pass authenticated user explicitly.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-139 — Same-user overlapping requests not isolated

**Primary file:** `src/components/features/ImageUploadForm.tsx` (original line 413; locate current symbol/anchor before editing).

**Current evidence:** Scan generation added; same-UID overlapping request regression required.

- [ ] Establish the regression/measurement: Start A then B with A slow; A cannot overwrite B result/error/loading.
- [ ] Complete the smallest repair: Use unique operation generation/controller identity for every UI update, not just UID.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-140 — Manual retry generates new key

**Primary file:** `src/components/features/ImageUploadForm.tsx` (original line 432; locate current symbol/anchor before editing).

**Current evidence:** Key preserved for transport retry, but terminal 5xx still retains key; needs explicit completion state.

- [ ] Establish the regression/measurement: Network drops after server commit, retry replays original scan with no extra charge.
- [ ] Complete the smallest repair: Persist submission key/digest until final known status; allow intentional new attempt separately.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-141 — File size unchecked before read

**Primary file:** `src/components/features/ImageUploadForm.tsx` (original line 322; locate current symbol/anchor before editing).

**Current evidence:** Pre-read file size guard added.

- [ ] Establish the regression/measurement: Oversized image rejected promptly; valid photo works on low-RAM browser.
- [ ] Complete the smallest repair: Enforce input byte/pixel limits before decode; use bounded worker or createImageBitmap where suitable.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-142 — Website compresses labels more aggressively than mobile/backend

**Primary file:** `src/components/features/ImageUploadForm.tsx` (original line 271; locate current symbol/anchor before editing).

**Current evidence:** Web MAX_DIM remains 1024; compare label OCR against mobile 1600.

- [ ] Establish the regression/measurement: Small-print label extraction compared at 1024/1600/1800; choose measured threshold.
- [ ] Complete the smallest repair: Align quality policy across clients using real label evidence tests, within upload cap.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-143 — Rapid file changes can apply stale preview

**Primary file:** `src/components/features/ImageUploadForm.tsx` (original line 316; locate current symbol/anchor before editing).

**Current evidence:** File read generation added; test reversed async completions.

- [ ] Establish the regression/measurement: Select two files rapidly with different sizes; second remains preview.
- [ ] Complete the smallest repair: Abort reader or compare selection generation before setImagePreviewUrl.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-144 — Unmounted camera request may leak stream

**Primary file:** `src/components/features/ImageUploadForm.tsx` (original line 224; locate current symbol/anchor before editing).

**Current evidence:** Camera request generation guards late permission; browser unmount test required.

- [ ] Establish the regression/measurement: Navigate away while permission prompt pending; camera indicator turns off.
- [ ] Complete the smallest repair: Mark component inactive on unmount; stop newly resolved tracks immediately.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-145 — Progress and ETA are simulated

**Primary file:** `src/components/features/ImageUploadForm.tsx` (original line 164; locate current symbol/anchor before editing).

**Current evidence:** Simulated ETA replaced by elapsed waiting.

- [ ] Establish the regression/measurement: Slow 50s scan shows honest waiting state and cancel/recovery options.
- [ ] Complete the smallest repair: Use indeterminate stages with elapsed time or historical percentile-based estimate, not fake precise progress.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-146 — Unconditional scan prewarm on mount

**Primary file:** `src/components/features/ImageUploadForm.tsx` (original line 65; locate current symbol/anchor before editing).

**Current evidence:** Mount prewarm removed.

- [ ] Establish the regression/measurement: Compare latency/cost with and without prewarm using representative traffic.
- [ ] Complete the smallest repair: Remove or measure cold-start benefit; prefetch only when likely user intends scan.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-147 — Scan fetch has no independent browser deadline

**Primary file:** `src/components/features/ImageUploadForm.tsx` (original line 445; locate current symbol/anchor before editing).

**Current evidence:** 90-second deadline added after token retrieval; stalled token lookup still outside deadline.

- [ ] Establish the regression/measurement: Never-responding endpoint exits loading with retryable state.
- [ ] Complete the smallest repair: Use timed abort with recovery preserving key; clarify timeout vs terminal server error.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-148 — Async auth-state loading race

**Primary file:** `src/context/AuthContext.tsx` (original line 33; locate current symbol/anchor before editing).

**Current evidence:** Auth generation guards added; delayed A/B profile test required.

- [ ] Establish the regression/measurement: A slow profile load then B sign-in; B remains loading until its request settles.
- [ ] Complete the smallest repair: Use generation counter or cancellation for loading and profile commits.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-149 — Profile creation helper only GETs

**Primary file:** `src/utils/authActions.ts` (original line 2; locate current symbol/anchor before editing).

**Current evidence:** GET-then-PATCH profile creation added; concurrent tabs can overwrite canonical handle/profile. Reuse atomic server initializer.

- [ ] Establish the regression/measurement: New web user immediately has valid unique handle and canonical profile.
- [ ] Complete the smallest repair: Use explicit ensureProfile endpoint/shared backend initializer for every supported sign-in, or rename read helper and call creation separately.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-150 — Unnecessary client Firestore initialization

**Primary file:** `src/lib/firebase.ts` (original line 19; locate current symbol/anchor before editing).

**Current evidence:** Unused client Firestore removed.

- [ ] Establish the regression/measurement: Bundle analyzer verifies smaller chunk; no direct DB calls attempted.
- [ ] Complete the smallest repair: Remove unused client Firestore exports after checking consumers; keep Firebase Auth client.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-151 — Deprecated browser mobile auth page still exposed

**Primary file:** `src/app/mobile-auth/page.tsx` (original line 35; locate current symbol/anchor before editing).

**Current evidence:** Legacy mobile-auth popup page remains active.

- [ ] Establish the regression/measurement: Current Android auth never opens browser; old supported flow tested or returns clear retirement page.
- [ ] Complete the smallest repair: Retire legacy page and API if no supported older client; otherwise verify backward compatibility, security and routing.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-152 — Scan may proceed without bearer after token retrieval failure

**Primary file:** `src/components/features/ImageUploadForm.tsx` (original line 434; locate current symbol/anchor before editing).

**Current evidence:** Token retrieval catch exits before scan request.

- [ ] Establish the regression/measurement: Token fetch fails with old cookie present; no scan under unintended identity.
- [ ] Complete the smallest repair: Require token for authenticated client requests or explicitly validate cookie identity; show retryable auth error.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

## Stage 4 — Backend security, deletion and retention

**Test targets:** tests/firebase.integration.ts, tests/quota-and-security.test.ts.

**Implementation direction:** Reuse authenticated backend entry points. Introduce deletion state checked transactionally by all writers; resumable bounded batches prevent data recreation. Keep export bounded and private. Define retention and replay expiry together, then verify deployed TTL/rules separately. Prefer retiring unsupported bridge flow over adding another auth system; preserve current clients until compatibility is decided.

**Shared gate:** Reproduce each open behavior first; for an existing candidate fix add/run its acceptance regression rather than rewriting it. Review the full subsystem diff and commit only the verified coherent change during approved execution.

### EI-096 — Legacy bridge stores raw refresh tokens

**Primary file:** `src/app/api/auth/[...action]/route.ts` (original line 42; locate current symbol/anchor before editing).

**Current evidence:** Bridge now AES-GCM with explicit server key; existing plaintext records and deployed key/config migration not verified.

- [ ] Establish the regression/measurement: Expired exchange docs are removed and no reusable credential remains; Android native flow unaffected.
- [ ] Complete the smallest repair: Retire route if unused; otherwise avoid raw refresh token storage, validate UID binding and enforce deletion/TTL with appropriate timestamp type.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-097 — Bridge does not validate exchanged token UID against stored UID

**Primary file:** `src/app/api/auth/[...action]/route.ts` (original line 58; locate current symbol/anchor before editing).

**Current evidence:** Bridge exchanged UID checked before/after token verification; test mismatched credentials.

- [ ] Establish the regression/measurement: Submit test tokens belonging to different users; exchange rejected, no cross-identity session.
- [ ] Complete the smallest repair: Retire bridge or validate refresh token belongs to verified original UID before issuing response; consume atomically.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-098 — Anonymous signup no application-level abuse limit

**Primary file:** `src/app/api/auth/[...action]/route.ts` (original line 14; locate current symbol/anchor before editing).

**Current evidence:** Guest rate limiter added; proxy header trust and shared-IP behavior need deployment validation.

- [ ] Establish the regression/measurement: Load test guest creation under emulator; excessive attempts rate-limited without blocking ordinary users.
- [ ] Complete the smallest repair: Add privacy-conscious device/IP risk-based throttling, App Check/attestation where appropriate, global AI spend cap; avoid relying solely on UID.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-099 — Challenge issuance can create unlimited Firestore records

**Primary file:** `src/app/api/auth/[...action]/route.ts` (original line 27; locate current symbol/anchor before editing).

**Current evidence:** Challenge rate limiter added; concurrency and spoofed forwarding-header tests required.

- [ ] Establish the regression/measurement: Flood test in isolated emulator; writes bounded.
- [ ] Complete the smallest repair: Throttle issuance per client and guest, limit outstanding challenges, use managed expiration.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-100 — Synchronous challenge cleanup on every issuance

**Primary file:** `src/lib/google-auth-challenges.ts` (original line 13; locate current symbol/anchor before editing).

**Current evidence:** Per-issuance cleanup replaced with TTL configuration; deployment not verified.

- [ ] Establish the regression/measurement: Challenge latency no longer depends on cleanup backlog.
- [ ] Complete the smallest repair: Use scheduled/Firestore TTL cleanup and proper timestamp field; keep expiry validation.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-101 — Unbound challenge accepts different identity context

**Primary file:** `src/lib/google-auth-challenges.ts` (original line 45; locate current symbol/anchor before editing).

**Current evidence:** Null/non-null identity parity check added.

- [ ] Establish the regression/measurement: Unbound challenge plus guest proof rejected if policy requires exact binding.
- [ ] Complete the smallest repair: Require null-to-null or exact UID/type match; use explicit challenge purpose.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-102 — Nonce consumed before upstream exchange completes

**Primary file:** `src/app/api/auth/[...action]/route.ts` (original line 93; locate current symbol/anchor before editing).

**Current evidence:** Nonce consumed before upstream exchange remains; define safe new-challenge retry.

- [ ] Establish the regression/measurement: Simulate provider timeout and allow clean reattempt without confusing repeated picker.
- [ ] Complete the smallest repair: Keep one-time semantics; return recoverable retry instruction and restart challenge only when needed.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-103 — Profile read failure converted to empty user preferences

**Primary file:** `src/app/api/auth/[...action]/route.ts` (original line 162; locate current symbol/anchor before editing).

**Current evidence:** Profile errors no longer silently caught as empty; verify typed transient response.

- [ ] Establish the regression/measurement: Emulator profile read failure does not clear local allergies.
- [ ] Complete the smallest repair: Distinguish absent profile from unavailable profile; return profileSyncStatus or retryable error.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-104 — Status endpoint only checks partial configuration

**Primary file:** `src/app/api/auth/[...action]/route.ts` (original line 178; locate current symbol/anchor before editing).

**Current evidence:** Status only checks Admin/API key; Google audience and bridge/provider capability not covered.

- [ ] Establish the regression/measurement: Missing Firestore or Google audience shows degraded readiness without leaking secrets.
- [ ] Complete the smallest repair: Keep liveness minimal; add authenticated operational readiness checks and separate capability flags.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-105 — All verify errors treated as invalid user credentials

**Primary file:** `src/lib/request.ts` (original line 25; locate current symbol/anchor before editing).

**Current evidence:** Auth errors classified 401/503; add malformed bearer and unavailable dependency cases.

- [ ] Establish the regression/measurement: Simulated Firebase outage returns 503; expired token returns 401.
- [ ] Complete the smallest repair: Map Firebase auth errors to invalid/expired versus unavailable, retain safe diagnostics.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-106 — Origin fallback depends on request-derived host

**Primary file:** `src/lib/request.ts` (original line 8; locate current symbol/anchor before editing).

**Current evidence:** Production requires APP_ORIGIN for browser Origin requests; verify Vercel environment configuration.

- [ ] Establish the regression/measurement: Configured custom domain accepted, arbitrary Host/Origin rejected.
- [ ] Complete the smallest repair: Require canonical APP_ORIGIN allowlist in production; enforce trusted proxy/host policy.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-107 — Logout only deletes cookie

**Primary file:** `src/app/api/auth/[...action]/route.ts` (original line 35; locate current symbol/anchor before editing).

**Current evidence:** Logout still clears cookie only; document local logout and provide explicit revoke-all semantics if supported.

- [ ] Establish the regression/measurement: Current device signs out; revoke-all invalidates all sessions in emulator.
- [ ] Complete the smallest repair: Document device logout vs revoke-all; offer explicit global sign-out when required.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-108 — Existing handle ownership not rechecked

**Primary file:** `src/lib/google-profile.ts` (original line 14; locate current symbol/anchor before editing).

**Current evidence:** ensureGoogleProfile still returns existing handle without claim ownership check.

- [ ] Establish the regression/measurement: Profile with orphan or conflicting handle repaired safely.
- [ ] Complete the smallest repair: Audit and reconcile existing handle documents; enforce ownership transactionally.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-109 — Backend allergy normalization differs from mobile

**Primary file:** `src/app/api/profile/route.ts` (original line 9; locate current symbol/anchor before editing).

**Current evidence:** Case-insensitive dedupe added; cross-language normalization fixture parity needed.

- [ ] Establish the regression/measurement: Mixed case, duplicate and synonym inputs normalize identically.
- [ ] Complete the smallest repair: Use canonical allergen IDs, stable normalization and dedupe on server.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-110 — PATCH returns partial profile not canonical stored state

**Primary file:** `src/app/api/profile/route.ts` (original line 38; locate current symbol/anchor before editing).

**Current evidence:** PATCH returns merged canonical profile and revision.

- [ ] Establish the regression/measurement: Two clients edit different fields; both get coherent updated profile.
- [ ] Complete the smallest repair: Return canonical post-transaction projection with revision; use field-scoped updates.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-111 — Old handle claim deleted without ownership check

**Primary file:** `src/app/api/profile/route.ts` (original line 34; locate current symbol/anchor before editing).

**Current evidence:** Old handle removal checks UID ownership.

- [ ] Establish the regression/measurement: Seed mismatched legacy handle and ensure another user's claim is preserved.
- [ ] Complete the smallest repair: Read old claim and delete only if owner UID matches; repair inconsistent records.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-112 — No account export/deletion endpoint

**Primary file:** `src/app/api/profile/route.ts` (original line 18; locate current symbol/anchor before editing).

**Current evidence:** Export/delete endpoints added but unbounded reads, non-resumable deletion and concurrent writes remain. Tombstone/block writes first, resume batches, delete Auth last.

- [ ] Establish the regression/measurement: Delete test account; all owned collections and identity handled per retention policy.
- [ ] Complete the smallest repair: Implement verified account deletion/export workflow with reauthentication, async cleanup and clear policy.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-113 — Avatar and cover absent from cloud contract

**Primary file:** `src/app/api/profile/route.ts` (original line 9; locate current symbol/anchor before editing).

**Current evidence:** Cloud profile still lacks avatar/cover contract.

- [ ] Establish the regression/measurement: Change avatar on A and confirm B follows explicit product policy.
- [ ] Complete the smallest repair: Document local-only behavior or add authenticated object storage and metadata; avoid storing large base64 in Firestore.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-114 — Image decode before quota reservation

**Primary file:** `src/lib/scan-service.ts` (original line 35; locate current symbol/anchor before editing).

**Current evidence:** Quota reserve now precedes Sharp decode.

- [ ] Establish the regression/measurement: Exhausted UID cannot trigger unbounded decode; invalid uploads do not charge unless documented.
- [ ] Complete the smallest repair: Separate cheap payload validation from expensive decode; check admission/CPU budgets earlier; preserve no-charge policy for invalid images.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-115 — Preference read after AI computation

**Primary file:** `src/lib/scan-service.ts` (original line 50; locate current symbol/anchor before editing).

**Current evidence:** Profile read moved before AI but outside terminal-operation try/finalization; DB failure leaves pending reservation.

- [ ] Establish the regression/measurement: Firestore profile outage prevents expensive AI invocation or returns explicit safe degraded result.
- [ ] Complete the smallest repair: Load profile before provider call or parallel with independent validation; fail early on unavailable preferences or clearly omit personalized warnings.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-116 — Operations have no retention policy

**Primary file:** `src/lib/quota.ts` (original line 54; locate current symbol/anchor before editing).

**Current evidence:** 24h operation TTL declared, not verified deployed; pending expiry/replay and history-ID collision policy required.

- [ ] Establish the regression/measurement: Old ops expire after policy, recent retries still idempotent.
- [ ] Complete the smallest repair: Define replay retention window and privacy-safe tombstone lifecycle; scheduled/TTL cleanup; preserve required audit data.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-117 — Interrupted operation only resolved on replay

**Primary file:** `src/lib/quota.ts` (original line 43; locate current symbol/anchor before editing).

**Current evidence:** Interrupted operation repaired only on same-key replay; no reconciler.

- [ ] Establish the regression/measurement: Kill worker after reservation; pending becomes terminal within defined SLA.
- [ ] Complete the smallest repair: Add lease expiry and recovery job or explicit state query; retain bounded operation records.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-118 — Duplicate scan payload in operations and history

**Primary file:** `src/lib/quota.ts` (original line 65; locate current symbol/anchor before editing).

**Current evidence:** Full response still duplicated in operation/history.

- [ ] Establish the regression/measurement: Compare document bytes and reads; replay same result without stale quota.
- [ ] Complete the smallest repair: Keep immutable result once in canonical record and operation pointer/tombstone; replay safely handles deleted result.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-119 — Quota assumes ordered events

**Primary file:** `src/lib/quota.ts` (original line 15; locate current symbol/anchor before editing).

**Current evidence:** quotaStatus sorts active events; unit regression passed.

- [ ] Establish the regression/measurement: Unsorted test events yield correct reset time.
- [ ] Complete the smallest repair: Sort by timestamp or compute kth expiry independently and validate event schema.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-120 — Member retains longer event array than required

**Primary file:** `src/lib/quota.ts` (original line 38; locate current symbol/anchor before editing).

**Current evidence:** Retention uses guest/member window.

- [ ] Establish the regression/measurement: Test guest-to-member upgrade and quota correctness; measure write size.
- [ ] Complete the smallest repair: Document conversion rule; use bounded sorted event representation appropriate to policy.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-121 — Failed provider calls consume quota by design

**Primary file:** `src/lib/quota.ts` (original line 64; locate current symbol/anchor before editing).

**Current evidence:** Failure quota charging remains intentional abuse protection; disclose attempt semantics, do not remove blindly.

- [ ] Establish the regression/measurement: Failure categories show correct quota changes and cannot be abused for free provider calls.
- [ ] Complete the smallest repair: Decide product policy: differentiate abuse budget from user-success allowance; display attempts if charged, provide controlled refunds for service faults.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-130 — Request reading lacks explicit deadline

**Primary file:** `src/lib/request.ts` (original line 38; locate current symbol/anchor before editing).

**Current evidence:** Body reader deadline added; unit regression passed.

- [ ] Establish the regression/measurement: Slow streaming body test terminates and releases resources.
- [ ] Complete the smallest repair: Use abort/deadline for reading and reject slow uploads within budget.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-155 — Privacy notice points to fuller notice not supplied on route

**Primary file:** `src/app/support/page.tsx` (original line 166; locate current symbol/anchor before editing).

**Current evidence:** Dedicated privacy page added; deployed policy and actual retention/deletion parity not verified.

- [ ] Establish the regression/measurement: Privacy route returns full accessible policy with current actual practices.
- [ ] Complete the smallest repair: Publish dedicated complete privacy notice including provider transfer, local/cloud retention, deletion/export and contact.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-156 — Account data control not integrated into support flow

**Primary file:** `src/app/support/page.tsx` (original line 20; locate current symbol/anchor before editing).

**Current evidence:** Support/control discovery and complete deletion flow need validation.

- [ ] Establish the regression/measurement: User can find and complete data export/deletion from support/account screens.
- [ ] Complete the smallest repair: Add clear links to implemented account controls and distinguish local cache vs cloud deletion.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-173 — Firestore deny-all is good but deploy parity unverified

**Primary file:** `firestore.rules` (original line 5; locate current symbol/anchor before editing).

**Current evidence:** Direct-denial emulator test passes; production rules/TTL parity not verified.

- [ ] Establish the regression/measurement: Unauthorized direct Firestore reads/writes denied; own API reads succeed.
- [ ] Complete the smallest repair: Verify deployed rules in environment and add emulator direct client denial tests plus API ownership tests.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

## Stage 5 — History, local durability and exports

**Test targets:** mobile/test/food_backup_test.dart, mobile/test/food_scan_service_test.dart, mobile/test/food_result_evidence_test.dart, tests/firebase.integration.ts; browser history/export regressions.

**Implementation direction:** Canonical pages and counts must distinguish retained records from lifetime events. Reconcile server deletions without dropping unloaded cache. Unify response mapping and persist complete staged imports before publishing state. Keep old backup readers and milestone aliases. Export every evidence/uncertainty/disclaimer field consistently.

**Shared gate:** Reproduce each open behavior first; for an existing candidate fix add/run its acceptance regression rather than rewriting it. Review the full subsystem diff and commit only the verified coherent change during approved execution.

### EI-046 — First-page refresh replaces full local cache

**Primary file:** `mobile/lib/models/food_contracts.dart` (original line 494; locate current symbol/anchor before editing).

**Current evidence:** Always merges pages now; this preserves old pages but also stale remotely deleted records. Need canonical reconciliation/tombstones.

- [ ] Establish the regression/measurement: Refresh after loading 150 scans; older records and local thumbnails remain accessible.
- [ ] Complete the smallest repair: Separate remote page index from cache; merge by ID, preserve local image metadata, reconcile deletion with explicit server semantics.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-047 — Server totalScans ignored

**Primary file:** `mobile/lib/services/food_scan_service.dart` (original line 17; locate current symbol/anchor before editing).

**Current evidence:** totalScans parsed and passed into repository.

- [ ] Establish the regression/measurement: With 150 server scans, first page displays account total 150 and cached 100.
- [ ] Complete the smallest repair: Include account total and cache count as separate fields; label counters accordingly.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-048 — Home count describes local cache not account

**Primary file:** `mobile/lib/screens/home_screen.dart` (original line 94; locate current symbol/anchor before editing).

**Current evidence:** Home uses server count when known, otherwise loaded cache without explicit uncertainty.

- [ ] Establish the regression/measurement: Sign into existing member without opening History; account count correct or loading state.
- [ ] Complete the smallest repair: Hydrate summary on session restore, show cached and total distinctly.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-049 — Search operates on loaded pages

**Primary file:** `mobile/lib/screens/scan_history_screen.dart` (original line 24; locate current symbol/anchor before editing).

**Current evidence:** Search remains over loaded records.

- [ ] Establish the regression/measurement: Search known record on second page; UI either finds it or clearly says only loaded scans searched.
- [ ] Complete the smallest repair: Clearly label local search scope or add server-side indexed search with pagination.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-050 — Concurrent refresh not fully guarded

**Primary file:** `mobile/lib/screens/scan_history_screen.dart` (original line 37; locate current symbol/anchor before editing).

**Current evidence:** History generation added; account UID must also bind every commit.

- [ ] Establish the regression/measurement: Return two refresh requests out of order; latest result wins.
- [ ] Complete the smallest repair: Use request generation and single-flight refresh; dedupe concurrent page requests.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-051 — Delete lacks per-record pending guard

**Primary file:** `mobile/lib/screens/scan_history_screen.dart` (original line 60; locate current symbol/anchor before editing).

**Current evidence:** Per-ID deletion pending set added; verify double-tap and account change.

- [ ] Establish the regression/measurement: Double-confirm same scan; one operation, no misleading error.
- [ ] Complete the smallest repair: Track deleting IDs and make delete idempotent; disable confirmation while pending.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-052 — Result screen can save into switched account

**Primary file:** `mobile/lib/screens/food_result_screen.dart` (original line 438; locate current symbol/anchor before editing).

**Current evidence:** Result owner guard added; verify stale screen after UID change.

- [ ] Establish the regression/measurement: Open result for A, switch to B via test harness, attempt save; rejected.
- [ ] Complete the smallest repair: Attach owner UID to result and validate current session on every save; preferably remove manual save for already-server-persisted scans.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-053 — Local and server scan timestamps differ

**Primary file:** `mobile/lib/services/food_scan_service.dart` (original line 272; locate current symbol/anchor before editing).

**Current evidence:** ScanStore returns canonical scannedAt and mobile consumes it.

- [ ] Establish the regression/measurement: Scan with 30-second delay; live and refreshed history timestamps match.
- [ ] Complete the smallest repair: Return canonical timestamp in API and use it everywhere; distinguish submitted/completed if needed.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-054 — Duplicated response mapping

**Primary file:** `mobile/lib/services/food_scan_service.dart` (original line 59; locate current symbol/anchor before editing).

**Current evidence:** Live/history mapping still duplicated.

- [ ] Establish the regression/measurement: Same backend payload decodes identically through both paths.
- [ ] Complete the smallest repair: Implement one typed ScanResponse decoder for live and historical records.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-055 — Nutrition values lose structured basis

**Primary file:** `mobile/lib/services/food_scan_service.dart` (original line 233; locate current symbol/anchor before editing).

**Current evidence:** Nutrition flattened into presentation strings; preserve structured basis in domain model.

- [ ] Establish the regression/measurement: Duplicate labels and multiple bases round-trip without loss.
- [ ] Complete the smallest repair: Persist typed nutrient list, raw evidence and serving size; localize presentation at render time.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-056 — Rating representation inconsistent

**Primary file:** `mobile/lib/models/food_contracts.dart` (original line 179; locate current symbol/anchor before editing).

**Current evidence:** healthRating still String with legacy letter-rating comment.

- [ ] Establish the regression/measurement: 0, 4.5, null and legacy values display correctly without parsing ambiguity.
- [ ] Complete the smallest repair: Use nullable double with scale metadata; rename rating; migrate legacy strings.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-057 — Decoder invents invalid scan ID

**Primary file:** `mobile/lib/models/food_contracts.dart` (original line 241; locate current symbol/anchor before editing).

**Current evidence:** Decoder still invents scan-timestamp ID when absent.

- [ ] Establish the regression/measurement: Malformed response produces typed validation failure, never fake ID.
- [ ] Complete the smallest repair: Reject invalid server IDs explicitly; use separate local draft ID type.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-058 — Scan persistence failure silently ignored

**Primary file:** `mobile/lib/models/food_contracts.dart` (original line 407; locate current symbol/anchor before editing).

**Current evidence:** _persistScans still catches and discards failures.

- [ ] Establish the regression/measurement: Simulated storage failure shows cache warning and reload can recover.
- [ ] Complete the smallest repair: Expose persistence state, check return values, retry and keep cloud as canonical.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-059 — Entire history serialized on every mutation

**Primary file:** `mobile/lib/models/food_contracts.dart` (original line 409; locate current symbol/anchor before editing).

**Current evidence:** Entire scan list still JSON-serialized for every mutation.

- [ ] Establish the regression/measurement: Benchmark 100/1000/10000 records and show bounded single-row write time.
- [ ] Complete the smallest repair: Use SQLite or indexed local storage for scan rows; keep SharedPreferences for small flags.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-060 — Corrupt record aborts entire load

**Primary file:** `mobile/lib/models/food_contracts.dart` (original line 403; locate current symbol/anchor before editing).

**Current evidence:** Per-record decoder catch added; test malformed root, malformed record and surviving valid data.

- [ ] Establish the regression/measurement: One corrupt cached row does not hide valid rows or welcome state.
- [ ] Complete the smallest repair: Parse each record independently, quarantine bad rows, recover user-facing state.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-061 — Large backup imports repeatedly rewrite history

**Primary file:** `mobile/lib/services/food_backup.dart` (original line 16; locate current symbol/anchor before editing).

**Current evidence:** addScans batches insertion; verify bounded writes for 10000-record import.

- [ ] Establish the regression/measurement: Import 10000 records under measured memory/time budget.
- [ ] Complete the smallest repair: Validate upfront, bulk merge once, persist transactionally, single notification.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-062 — Restore applies edits before durable commit

**Primary file:** `mobile/lib/services/food_backup.dart` (original line 33; locate current symbol/anchor before editing).

**Current evidence:** Restore changes allergies/scans/awards before persistLocalSnapshot; failure leaves in-memory changes.

- [ ] Establish the regression/measurement: Force final write failure and verify no partial restored data survives.
- [ ] Complete the smallest repair: Stage full validated snapshot then atomically commit or roll back; integration test actual caller.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-063 — Backup accepts syntactically valid fabricated scan IDs

**Primary file:** `mobile/lib/services/food_backup.dart` (original line 24; locate current symbol/anchor before editing).

**Current evidence:** 64-hex format is not proof of server provenance; imported records can earn verified medals.

- [ ] Establish the regression/measurement: Import fabricated 64-hex ID; no verified milestone unlock.
- [ ] Complete the smallest repair: Mark imported records unverified until reconciled with server; do not reward verified-only achievements from them.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-131 — Cursor invalidated by deleting cursor document

**Primary file:** `src/app/api/history/route.ts` (original line 19; locate current symbol/anchor before editing).

**Current evidence:** New cursor carries timestamp/id, old cursor compatibility retained; deleted old cursors still intentionally require refresh.

- [ ] Establish the regression/measurement: Delete last item of page and fetch next page successfully.
- [ ] Complete the smallest repair: Use signed/validated opaque cursor with timestamp and doc ID values, not document existence.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-132 — Exactly 100 items implies extra empty fetch

**Primary file:** `src/app/api/history/route.ts` (original line 24; locate current symbol/anchor before editing).

**Current evidence:** 101-record lookahead added.

- [ ] Establish the regression/measurement: Exactly 100 and 101 records paginate correctly.
- [ ] Complete the smallest repair: Fetch limit+1 or accept explicitly documented empty final page; client handles both.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-133 — Full nested data returned for every history entry

**Primary file:** `src/app/api/history/route.ts` (original line 23; locate current symbol/anchor before editing).

**Current evidence:** History still returns full nested data for each row.

- [ ] Establish the regression/measurement: Measure response bytes and list render latency for 100 complex scans.
- [ ] Complete the smallest repair: Return lightweight summaries with details endpoint or smaller configurable page size; preserve offline use via explicit caching.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-134 — Delete assumes operation document exists

**Primary file:** `src/app/api/history/route.ts` (original line 41; locate current symbol/anchor before editing).

**Current evidence:** Delete checks operation exists before updating.

- [ ] Establish the regression/measurement: Delete legacy history record without op succeeds; replay policy preserved.
- [ ] Complete the smallest repair: Read op and update/create tombstone conditionally while maintaining replay safety.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-135 — Delete not idempotent

**Primary file:** `src/app/api/history/route.ts` (original line 38; locate current symbol/anchor before editing).

**Current evidence:** Delete repeat succeeds only if operation tombstone exists; absent/expired tombstone returns 404.

- [ ] Establish the regression/measurement: Repeat same delete after timeout; client shows successful deletion.
- [ ] Complete the smallest repair: Return 204/consistent success for owned already-deleted record or explicit tombstone state.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-153 — Export rating formatting inconsistent

**Primary file:** `src/components/features/ResultsDisplay.tsx` (original line 222; locate current symbol/anchor before editing).

**Current evidence:** Export rating formatting changed; 0/null/4.5 parity required.

- [ ] Establish the regression/measurement: 0, 4.5 and null consistent across screen and exported report.
- [ ] Complete the smallest repair: Use shared format and nullable numeric contract; include heuristic disclaimer in exports.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-154 — Export completeness needs explicit verification

**Primary file:** `src/components/features/ResultsDisplay.tsx` (original line 224; locate current symbol/anchor before editing).

**Current evidence:** Markdown copy still only brand/rating/NOVA/ingredients; evidence and disclaimer omitted.

- [ ] Establish the regression/measurement: Export with unreadable allergen panel contains explicit uncertainty and original evidence.
- [ ] Complete the smallest repair: Define canonical export contract and snapshot tests; no safety claim from missing data.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-182 — Manual save CTA misrepresents already server-saved scan

**Primary file:** `mobile/lib/screens/food_result_screen.dart` (original line 429; locate current symbol/anchor before editing).

**Current evidence:** Owner/cache-aware CTA changed; verify already-saved result after cache clear.

- [ ] Establish the regression/measurement: Server-saved result remains saved after local cache clear; UI does not imply upload.
- [ ] Complete the smallest repair: Show server-saved status independent from cache; use explicit cache action or remove redundant CTA.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-183 — Clear history is sequential and partially applied

**Primary file:** `src/components/features/ImageUploadForm.tsx` (original line 560; locate current symbol/anchor before editing).

**Current evidence:** Bulk backend delete added; client failure path does not reload canonical remaining rows.

- [ ] Establish the regression/measurement: Inject failure halfway through 100 records; remaining count accurate and retry resumes.
- [ ] Complete the smallest repair: Use authenticated bulk delete job/bounded batches, report partial progress, refresh canonical list after failure.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-184 — Bulk clear does not reset all history pagination state

**Primary file:** `src/components/features/ImageUploadForm.tsx` (original line 91; locate current symbol/anchor before editing).

**Current evidence:** Cursor reset added; selected analysis state and partial-failure recovery remain.

- [ ] Establish the regression/measurement: Clear after multiple pages; no stale cursor or deleted results shown.
- [ ] Complete the smallest repair: Reset cursor, selected record and history state or trigger authoritative reload.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

## Stage 6 — UI, localization and measured architecture cleanup

**Test targets:** mobile/test/food_localization_test.dart, mobile/test/food_navigation_test.dart, mobile/test/additives_screen_test.dart; device rendering/profile traces.

**Implementation direction:** Keep existing Nunito, glass navigation, Passport gesture and neutrals. Add semantic route/theme adapters before renaming serialized identifiers. Isolate food state and legacy compatibility incrementally. Localize active strings; verify 320dp/landscape/RTL/large-text. Measure assets, blur, heap and renderer before removing compatibility settings.

**Shared gate:** Reproduce each open behavior first; for an existing candidate fix add/run its acceptance regression rather than rewriting it. Review the full subsystem diff and commit only the verified coherent change during approved execution.

### EI-064 — System font accessibility capped

**Primary file:** `mobile/lib/app/eatinformed_app.dart` (original line 16; locate current symbol/anchor before editing).

**Current evidence:** System text scaling cap removed; layout matrix required.

- [ ] Establish the regression/measurement: 200% OS text scale keeps key actions readable without clipping.
- [ ] Complete the smallest repair: Support larger text and fix adaptive layouts; if needed use targeted caps only for decorative text.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-065 — Medal detail sheet has no scrolling

**Primary file:** `mobile/lib/widgets/food_medal_shelf.dart` (original line 21; locate current symbol/anchor before editing).

**Current evidence:** Detail sheet scroll added; earned-label Row text can still overflow horizontally.

- [ ] Establish the regression/measurement: Small landscape and large fonts can scroll to Done.
- [ ] Complete the smallest repair: Use scrollable sheet body and bottom safe area; keep Done reachable.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-066 — English-only onboarding errors

**Primary file:** `mobile/lib/screens/onboarding_screen.dart` (original line 93; locate current symbol/anchor before editing).

**Current evidence:** English onboarding error remains.

- [ ] Establish the regression/measurement: Hindi/Arabic/Spanish onboarding contains no unintended English.
- [ ] Complete the smallest repair: Add ARB keys for active errors, headings, actions and hints; regenerate translations.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-067 — English-only scanner instructions

**Primary file:** `mobile/lib/screens/scanner_sheet.dart` (original line 374; locate current symbol/anchor before editing).

**Current evidence:** English scanner instructions remain.

- [ ] Establish the regression/measurement: Scanner runs in hi/es/ar with correct plural and layout.
- [ ] Complete the smallest repair: Move active scanner strings and plural counts into ARB.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-068 — English-only history states

**Primary file:** `mobile/lib/screens/scan_history_screen.dart` (original line 287; locate current symbol/anchor before editing).

**Current evidence:** English history states remain.

- [ ] Establish the regression/measurement: Switch language and verify history dialogs and empty states.
- [ ] Complete the smallest repair: Localize state and error strings, count pluralization.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-069 — Milestone catalog stores English display text

**Primary file:** `mobile/lib/models/food_contracts.dart` (original line 295; locate current symbol/anchor before editing).

**Current evidence:** Milestone title/description stored as English.

- [ ] Establish the regression/measurement: All four medals translated and IDs unchanged.
- [ ] Complete the smallest repair: Store localization keys or resolve text in presentation layer.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-070 — Settings account status English-only

**Primary file:** `mobile/lib/screens/settings_screen.dart` (original line 152; locate current symbol/anchor before editing).

**Current evidence:** English account status remains.

- [ ] Establish the regression/measurement: Arabic and Hindi account states correctly translated.
- [ ] Complete the smallest repair: Map AccountState to localized UI labels and typed error messages.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-071 — Inherited peach accent remains

**Primary file:** `mobile/lib/theme/app_colors.dart` (original line 72; locate current symbol/anchor before editing).

**Current evidence:** Peach accent remains. Treat palette choice as design decision, not crash; preserve current appearance unless approved.

- [ ] Establish the regression/measurement: Theme snapshots light/dark/AMOLED; warning colors distinct; brand accent consistent.
- [ ] Complete the smallest repair: Replace only brand accent roles after contrast testing; leave surfaces and severity tokens intact.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-072 — Theme roles named after legacy aesthetic

**Primary file:** `mobile/lib/theme/app_colors.dart` (original line 41; locate current symbol/anchor before editing).

**Current evidence:** Legacy token names remain; semantic aliases can preserve colors.

- [ ] Establish the regression/measurement: Audit usages by purpose, screenshot parity except intended accent changes.
- [ ] Complete the smallest repair: Introduce semantic aliases primaryAction, onPrimaryAction, brandAccent, chartEmpty; migrate gradually.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-073 — Passport pull gesture requires device verification

**Primary file:** `mobile/lib/screens/profile_screen.dart` (original line 71; locate current symbol/anchor before editing).

**Current evidence:** Physical-device pull gesture not verified.

- [ ] Establish the regression/measurement: Physical-device recording shows predictable pull and dismissal without accidental edit.
- [ ] Complete the smallest repair: Test scroll vs pull threshold, touch cancellation, RTL and reduced motion; retain existing pull-to-edit behavior.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-074 — Blur route configuration retains fitness route names

**Primary file:** `mobile/lib/app/app_shell.dart` (original line 41; locate current symbol/anchor before editing).

**Current evidence:** Blur route names still progress/exercises.

- [ ] Establish the regression/measurement: Capture Home/History/Guide/Passport/settings transitions with blur on/off.
- [ ] Complete the smallest repair: Map semantic routes to explicit surface policy, preserve intentional glass effects.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-075 — Blur snapshot and compositing overhead

**Primary file:** `mobile/lib/app/app_shell.dart` (original line 6; locate current symbol/anchor before editing).

**Current evidence:** No frame/memory benchmark; performance risk unproven.

- [ ] Establish the regression/measurement: Frame traces for pull/scroll/sheet transitions at 60Hz; no leaked image handles.
- [ ] Complete the smallest repair: Profile raster time and allocation on low-end device; cache only when valid and disable expensive snapshots in performance mode.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-076 — God-object state retains unrelated domains

**Primary file:** `mobile/lib/state/fit_state.dart` (original line 66; locate current symbol/anchor before editing).

**Current evidence:** FitState still mixes fitness domains.

- [ ] Establish the regression/measurement: Core app imports no fitness runtime mixins except explicit migration boundary.
- [ ] Complete the smallest repair: Extract app navigation, UI preferences, account profile and food state; isolate old fitness data compatibility in migration module.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-077 — Stringly typed route state

**Primary file:** `mobile/lib/state/fit_core.dart` (original line 45; locate current symbol/anchor before editing).

**Current evidence:** Route state still String.

- [ ] Establish the regression/measurement: Every destination maps to one screen; invalid route safe fallback.
- [ ] Complete the smallest repair: Use typed enum or sealed destinations with explicit deep-link mapping.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-078 — History navigation called progress

**Primary file:** `mobile/lib/app/app_shell.dart` (original line 440; locate current symbol/anchor before editing).

**Current evidence:** History route still progress with history alias.

- [ ] Establish the regression/measurement: Home, nav, Passport and back all land on History consistently.
- [ ] Complete the smallest repair: Introduce goScanHistory and typed scanHistory route; retain migration alias for stored/deep links.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-079 — Food guide navigation called exercises

**Primary file:** `mobile/lib/app/app_shell.dart` (original line 443; locate current symbol/anchor before editing).

**Current evidence:** Guide route still exercises.

- [ ] Establish the regression/measurement: Nav labels, route tests and search match actual Food Guide destination.
- [ ] Complete the smallest repair: Introduce goFoodGuide/goAdditives and explicit compatibility mapping.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-080 — Model file mixes domain, persistence and UI concerns

**Primary file:** `mobile/lib/models/food_contracts.dart` (original line 321; locate current symbol/anchor before editing).

**Current evidence:** Food model file still includes repository/persistence/UI icons.

- [ ] Establish the regression/measurement: Domain models unit-tested without Flutter UI/storage; repository injectable.
- [ ] Complete the smallest repair: Split models, repository storage, milestones service and presentation mapping.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-081 — Global singleton complicates isolation

**Primary file:** `mobile/lib/models/food_contracts.dart` (original line 323; locate current symbol/anchor before editing).

**Current evidence:** Repository remains global singleton.

- [ ] Establish the regression/measurement: Independent test instances run without global reset.
- [ ] Complete the smallest repair: Inject repository and auth/scan interfaces via existing state pattern, no new framework required.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-082 — Global state broad notification scope

**Primary file:** `mobile/lib/state/fit_state.dart` (original line 1507; locate current symbol/anchor before editing).

**Current evidence:** Global fit still broad state notifier.

- [ ] Establish the regression/measurement: Unrelated preference change does not rebuild inactive screens; frame trace verified.
- [ ] Complete the smallest repair: Use focused listenables/selectors for navigation/theme/profile; measure before/after.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-083 — Legacy key compatibility lacks isolation boundary

**Primary file:** `mobile/lib/services/local_store.dart` (original line 14; locate current symbol/anchor before editing).

**Current evidence:** Legacy store namespace reader remains.

- [ ] Establish the regression/measurement: Upgrade old stored state without losing needed preferences; new writes use canonical schema.
- [ ] Complete the smallest repair: Keep reader/migration adapter with documented supported versions; do not blindly rename keys.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-084 — Food app export infrastructure is workout-specific

**Primary file:** `mobile/lib/services/local_store.dart` (original line 83; locate current symbol/anchor before editing).

**Current evidence:** Legacy store CSV exporter still workout-specific; trace active callers before removal.

- [ ] Establish the regression/measurement: Export from food UI yields food scan columns only.
- [ ] Complete the smallest repair: Separate old workout exporter and implement food history export with canonical evidence fields.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-085 — Global store write ordering and silent failure

**Primary file:** `mobile/lib/services/local_store.dart` (original line 57; locate current symbol/anchor before editing).

**Current evidence:** Store.save still swallows write failures.

- [ ] Establish the regression/measurement: Inject delayed/out-of-order writes, latest snapshot survives.
- [ ] Complete the smallest repair: Serialize persistence and return typed result; split settings from large data.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-086 — Inherited assets bundled

**Primary file:** `mobile/pubspec.yaml` (original line 64; locate current symbol/anchor before editing).

**Current evidence:** Inherited asset directories still bundled; reachability/size audit required.

- [ ] Establish the regression/measurement: Compare release APK size and verify active asset loading after pruning.
- [ ] Complete the smallest repair: Build asset reachability manifest and isolate inactive fitness resources before deleting; measure actual APK size.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-087 — Legacy sync package remains dependency

**Primary file:** `mobile/pubspec.yaml` (original line 33; locate current symbol/anchor before editing).

**Current evidence:** Local sync dependency remains.

- [ ] Establish the regression/measurement: Dependency graph and startup show only supported services; compatibility backup tested.
- [ ] Complete the smallest repair: Decide whether to support self-host separately; isolate sync package from Android food-only runtime.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-088 — Food library failure cached forever

**Primary file:** `mobile/lib/services/food_library.dart` (original line 82; locate current symbol/anchor before editing).

**Current evidence:** FoodLibrary retry behavior changed; verify failed then successful load.

- [ ] Establish the regression/measurement: Fail first load, second succeeds without restart.
- [ ] Complete the smallest repair: Clear _loading on failure; expose typed retry and atomically publish parsed catalog.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-089 — Public mutable catalog list

**Primary file:** `mobile/lib/services/food_library.dart` (original line 74; locate current symbol/anchor before editing).

**Current evidence:** Catalog exposed through UnmodifiableListView.

- [ ] Establish the regression/measurement: Mutation through public API impossible; index and list stay consistent.
- [ ] Complete the smallest repair: Expose immutable list snapshots and private parser state.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-090 — Serial startup work before first frame

**Primary file:** `mobile/lib/main.dart` (original line 28; locate current symbol/anchor before editing).

**Current evidence:** Startup now renders gate before serial initialization; startup test passes.

- [ ] Establish the regression/measurement: Cold start time-to-first-frame measured offline and online, with recoverable failure state.
- [ ] Complete the smallest repair: Render bootstrap immediately; parallelize independent init, defer nonessential catalog/media work.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-091 — Large heap requested globally

**Primary file:** `mobile/android/app/src/main/AndroidManifest.xml` (original line 17; locate current symbol/anchor before editing).

**Current evidence:** Android largeHeap true remains.

- [ ] Establish the regression/measurement: Long scan session and low-memory device no OOM or frame regressions.
- [ ] Complete the smallest repair: Profile image decode and legacy state, remove largeHeap only after memory measurements.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-092 — Impeller globally disabled

**Primary file:** `mobile/android/app/src/main/AndroidManifest.xml` (original line 20; locate current symbol/anchor before editing).

**Current evidence:** Impeller disabled remains; GPU/device measurements required.

- [ ] Establish the regression/measurement: Compare raster times and camera/blur visual correctness across renderer choices.
- [ ] Complete the smallest repair: Keep compatibility default until A/B graphics benchmark; document device exclusions and renderer policy.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-179 — Non-Latin and punctuation-only search matches everything

**Primary file:** `mobile/lib/screens/additives_screen.dart` (original line 62; locate current symbol/anchor before editing).

**Current evidence:** Empty compactQuery guarded; new punctuation regression exists, translated matching still pending.

- [ ] Establish the regression/measurement: Search non-Latin query and punctuation; results are meaningful or explicit no matches.
- [ ] Complete the smallest repair: Only compare compact form if nonempty; use Unicode-aware normalization and translated catalog search.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-180 — Additive catalog builds eager list

**Primary file:** `mobile/lib/screens/additives_screen.dart` (original line 65; locate current symbol/anchor before editing).

**Current evidence:** Catalog uses sliver lazy rendering.

- [ ] Establish the regression/measurement: Scroll and search large catalog without dropped frames; same result ordering.
- [ ] Complete the smallest repair: Use lazy list/slivers with stable keys and precomputed search index where profiling justifies it.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-181 — Guide body and errors hardcoded English

**Primary file:** `mobile/lib/screens/additives_screen.dart` (original line 45; locate current symbol/anchor before editing).

**Current evidence:** Guide search/error copy still English.

- [ ] Establish the regression/measurement: Guide tested in RTL, Hindi and Spanish; codes unchanged.
- [ ] Complete the smallest repair: Localize guide copy and catalog display text independently from stable additive codes.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-185 — Flutter web still uses inherited sync API

**Primary file:** `mobile/lib/services/server/server_link.dart` (original line 29; locate current symbol/anchor before editing).

**Current evidence:** Legacy Flutter web state API remains; supported target boundary needs enforcement.

- [ ] Establish the regression/measurement: Next.js and supported Flutter web behavior documented, no unexpected legacy state upload.
- [ ] Complete the smallest repair: Define supported web targets; isolate/remove legacy Flutter web sync or document separate product and security boundary.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

## Stage 7 — Legacy server, CI and release closure

**Test targets:** mobile/server/test/server_test.dart, workflow fixtures, analyzer gate fixture, release APK metadata/upgrade checks.

**Implementation direction:** Quarantine unsupported legacy deployment paths truthfully; do not claim a renamed image is a supported food server. Require acceptance jobs before release artifacts. Discover active tests automatically with explicit legacy exclusions. Use one monotonic APK version scheme based on actual released maximum, and verify signer/upgrade without uninstall. Preserve all inherited notices.

**Shared gate:** Reproduce each open behavior first; for an existing candidate fix add/run its acceptance regression rather than rewriting it. Review the full subsystem diff and commit only the verified coherent change during approved execution.

### EI-093 — Universal APK may be downgrade from previous split APK

**Primary file:** `mobile/android/app/build.gradle.kts` (original line 84; locate current symbol/anchor before editing).

**Current evidence:** Universal base*1000 versus split base*10+ABI breaks future universal-to-split upgrades. Example 144000 > 1453; need one monotonic scheme based on released artifacts.

- [ ] Establish the regression/measurement: Install prior signed split then update to new universal without data loss.
- [ ] Complete the smallest repair: Check previous published APK manifest/versionCodes; choose monotonically higher versionCode or consistent split release strategy; do not uninstall user's data.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-094 — iOS claim not supported by supplied platform directory

**Primary file:** `mobile/pubspec.yaml` (original line 2; locate current symbol/anchor before editing).

**Current evidence:** pubspec now explicitly Android-only.

- [ ] Establish the regression/measurement: Docs and CI declare supported platforms; unsupported platform features hidden.
- [ ] Complete the smallest repair: Align release marketing and platform matrix to actually shipped platforms.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-095 — PWA manifest advertises unsupported barcode scanning

**Primary file:** `mobile/web/manifest.json` (original line 9; locate current symbol/anchor before editing).

**Current evidence:** Manifest barcode claim removed.

- [ ] Establish the regression/measurement: Installed PWA description does not promise unavailable capability.
- [ ] Complete the smallest repair: Change manifest copy to label scanning; implement barcode only as separate contract-backed feature.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-157 — Legacy server listens on all interfaces by default

**Primary file:** `mobile/server/lib/src/config.dart` (original line 34; locate current symbol/anchor before editing).

**Current evidence:** Legacy host defaults loopback.

- [ ] Establish the regression/measurement: Default fresh legacy deployment not reachable unauthenticated from LAN.
- [ ] Complete the smallest repair: Remove legacy server from public deployment path or require auth and bind loopback by default; TLS reverse proxy.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-158 — Legacy server permits unauthenticated state/media access

**Primary file:** `mobile/server/lib/src/server.dart` (original line 82; locate current symbol/anchor before editing).

**Current evidence:** Legacy auth now fails closed with no password.

- [ ] Establish the regression/measurement: Remote unauthenticated GET/PUT rejected; local explicit dev mode deliberate.
- [ ] Complete the smallest repair: Fail closed unless explicit local-only mode; enforce auth and document migration.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-159 — Self-host compose targets upstream GymMane

**Primary file:** `mobile/compose.yaml` (original line 3; locate current symbol/anchor before editing).

**Current evidence:** Compose changed to own image but still inherited server/build and empty password; renamed deployment is not a verified food stack.

- [ ] Establish the regression/measurement: Self-host instructions deploy intended app version, not upstream fitness image.
- [ ] Complete the smallest repair: Quarantine inherited compose/install scripts or create truthful EatInformed self-host stack; preserve license attribution.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-160 — Large in-memory legacy request limits

**Primary file:** `mobile/server/lib/src/server.dart` (original line 24; locate current symbol/anchor before editing).

**Current evidence:** 64MiB state/80MiB media limits remain, buffered concurrency risk.

- [ ] Establish the regression/measurement: Multiple large uploads cannot exhaust configured server memory budget.
- [ ] Complete the smallest repair: Stream media, cap concurrent uploads, lower validated state limit, add request deadlines.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-161 — Concurrent media writes share temp filename

**Primary file:** `mobile/server/lib/src/media_store.dart` (original line 26; locate current symbol/anchor before editing).

**Current evidence:** Unique temporary file implementation added; concurrency test required.

- [ ] Establish the regression/measurement: Concurrent writes same name produce complete final file, no orphan temp.
- [ ] Complete the smallest repair: Unique temp file per operation or keyed lock; atomic rename and cleanup.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-162 — Mobile README still documents fitness app

**Primary file:** `mobile/README.md` (original line 9; locate current symbol/anchor before editing).

**Current evidence:** README replaced with food app setup.

- [ ] Establish the regression/measurement: New contributor follows correct Flutter build and cloud API setup.
- [ ] Complete the smallest repair: Replace product README with EatInformed architecture/setup; keep credit/license notice separately and accurate.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-163 — Inherited privacy claim contradicts EatInformed manifest

**Primary file:** `mobile/README.md` (original line 178; locate current symbol/anchor before editing).

**Current evidence:** Obsolete no-internet statement removed.

- [ ] Establish the regression/measurement: Documentation review confirms cloud transfer disclosed consistently.
- [ ] Complete the smallest repair: Remove obsolete claims; align README and privacy policy with actual network flow.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-164 — External PRs can fail signing-secret-dependent CI

**Primary file:** `.github/workflows/build-apk.yml` (original line 82; locate current symbol/anchor before editing).

**Current evidence:** Secret-free test job split exists locally; release job has no needs dependency on acceptance jobs.

- [ ] Establish the regression/measurement: Fork PR runs tests without release secrets; trusted main builds signed APK.
- [ ] Complete the smallest repair: Separate unsigned analysis/tests from secret-dependent signed release job; scope secrets to trusted main/tag.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-165 — Analyzer warnings allowed indefinitely

**Primary file:** `.github/workflows/build-apk.yml` (original line 105; locate current symbol/anchor before editing).

**Current evidence:** Current analyzer gate passes with exact 29-warning baseline; 185 infos are ignored. Local Flutter 3.50.0 differs from CI 3.41.9. Verify diagnostic regression fixture and baseline under pinned CI SDK.

- [ ] Establish the regression/measurement: PR introducing new warning fails quality gate; legacy baseline trends down.
- [ ] Complete the smallest repair: Track baseline and fail on new diagnostics; fix active modules first; don't claim current exact count without analyzer run.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-166 — Only selected 15 of 118 test files run

**Primary file:** `.github/workflows/build-apk.yml` (original line 108; locate current symbol/anchor before editing).

**Current evidence:** Supported suite remains manual 14-file allowlist; new active tests can be silently missed.

- [ ] Establish the regression/measurement: All active tests discovered automatically; skipped tests have documented reason.
- [ ] Complete the smallest repair: Create supported and legacy test groups; full active suite on PR, scheduled compatibility tests.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-167 — CI omits website browser and explicit lint jobs

**Primary file:** `.github/workflows/build-apk.yml` (original line 45; locate current symbol/anchor before editing).

**Current evidence:** Lint/browser steps added locally; latest remote success did not run these changes.

- [ ] Establish the regression/measurement: Camera tab/auth/history navigation tested in CI, lint regression fails build.
- [ ] Complete the smallest repair: Add browser smoke tests and lint gates; run browser against emulator/test environment.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-168 — Universal APK size not compared

**Primary file:** `.github/workflows/build-apk.yml` (original line 111; locate current symbol/anchor before editing).

**Current evidence:** Size step only prints sizes; no budget, signer baseline or previous-release upgrade gate.

- [ ] Establish the regression/measurement: APK report lists ABI, size, signer, minSdk, versionCode; upgrade test passes.
- [ ] Complete the smallest repair: Add artifact metadata and size gate, choose universal/split with backward-compatible versionCode.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-169 — Next ESLint config major mismatch

**Primary file:** `package.json` (original line 63; locate current symbol/anchor before editing).

**Current evidence:** Next lint config aligned to major 16; local lint/typecheck pass.

- [ ] Establish the regression/measurement: npm ci + lint/typecheck/build all pass with compatible versions.
- [ ] Complete the smallest repair: Align lint config with installed framework and review migration; lock dependencies.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-170 — Scripts use unnecessary npx

**Primary file:** `package.json` (original line 6; locate current symbol/anchor before editing).

**Current evidence:** Scripts use direct local binaries.

- [ ] Establish the regression/measurement: npm ci followed by scripts works offline with installed dependencies.
- [ ] Complete the smallest repair: Use next dev/build/start and tsc directly in npm scripts.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-178 — About screen displays stale app version

**Primary file:** `mobile/lib/screens/about_screen.dart` (original line 12; locate current symbol/anchor before editing).

**Current evidence:** CI passes pubspec APP_VERSION; verify actual signed artifact About/manifest parity.

- [ ] Establish the regression/measurement: Built APK About version equals manifest version and pubspec.
- [ ] Complete the smallest repair: Read native package metadata or pass exact pubspec version through CI; use one source of truth.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

### EI-186 — Repository license scope is inconsistent with inherited Flutter terms

**Primary file:** `README.md` (original line 564; locate current symbol/anchor before editing).

**Current evidence:** License scope docs/About changed; complete release notice/source attribution checklist still required.

- [ ] Establish the regression/measurement: README, release notices, About and source distribution consistently reflect applicable component licenses.
- [ ] Complete the smallest repair: Clarify per-component license scope and retain required source/notice/attribution. Get qualified legal review before redistributing covered code; do not delete credits during cleanup.
- [ ] Run the owning stage's test target and the acceptance above; record evidence and remaining device/deployment gates. Mark closed only when all apply.

## Final acceptance and handoff

- [ ] Web: clean install in isolated checkout, typecheck, lint, unit, emulator integration, production build and browser suites.
- [ ] Mobile: analyzer gate with a deliberately introduced warning fixture, all active tests, legacy compatibility report, signed release build and actual upgrade matrix.
- [ ] Device: offline first launch, interrupted auth/media, existing-member link conflict, process-death gallery recovery, camera reopen, terminal/ambiguous retry, account switch, pagination/deletion, backup rollback and large-text/RTL.
- [ ] Deployment: after separately authorized deployment, verify exact SHA, Vercel environment, Firebase rules/TTL, current CI required jobs, health/auth and a controlled scan. Readiness alone is insufficient.
- [ ] Reconcile all 186 rows with evidence links and no open/partial entries. Explicit product decisions must be documented, not disguised as fixes.
- [ ] Review licenses/source notices and artifact metadata before distribution.

Stop for user review now. This plan is not permission to execute.
