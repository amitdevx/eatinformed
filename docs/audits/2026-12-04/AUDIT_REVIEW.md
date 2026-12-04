# EatInformed audit reconciliation — 4 December 2026

Implementation is paused for user review. No application source fixes, commits, pushes, redeployments or production data mutations were performed during this audit. Existing local changes were preserved. Generated build/test artifacts are not product fixes.

## Scope and confidence

Read the supplied README, 186-row issue register, full audit narrative and detailed entries, and the 1,969-path source inventory. The detailed problem/fix/test text was compared programmatically with the TSV and matched. All inventory paths exist except the old `.eslintrc.json`, replaced locally by `eslint.config.mjs`. The inventory is not evidence that every inherited file was manually reviewed.

Compared current source, targeted diffs, recent Git history, current test results, GitHub Actions through `gh`, and Vercel through its CLI. Baseline HEAD: `df49d15413020c42896f4fc006c7bd6527cea2c6`. There were 61 modified/deleted tracked files plus untracked work before this audit. Local fixes must not be confused with committed or deployed fixes.

The companion ISSUE_RECONCILIATION.tsv covers every EI-001–EI-186 with original severity, current source evidence, status and acceptance gate. “Changed — acceptance pending” means a candidate repair exists, not that the issue is closed. No item is certified fully resolved merely because a comment says EI-xxx or an anchor disappeared. Risks, design choices and runtime defects remain distinguished. Some device/deployment acceptance checks are deliberately still unverified.

## Confirmed current failure and high-priority incomplete repairs

1. **EI-014/015: media adoption regression, reproduced.** Targeted mobile tests: 37 passed, 1 failed. `food_account_isolation_test.dart:98` expects Alice's `[1,2,3]` avatar after A→B→A; actual value is null. In `FoodAccountMedia.switchTo`, first-owner `_restoreImage` clears fit when no saved image exists. Captured legacy bytes are written to disk, but not restored to fit. The next switch saves the empty fit value and can delete that file. Fix adoption and test with isolated media directories, failure injection and concurrent transitions; do not weaken the assertion.
2. **EI-008: session recovery is not yet atomic.** A new envelope coexists with separate legacy credential writes. Corrupt-envelope fallback and member restore need coherent UID checks. Test interruptions at every write, expired refresh, account switch and logout; fail closed rather than resurrecting mismatched credentials.
3. **EI-006: existing-member allergy conflict.** Pending guest allergies are merged into the returned Google account without proving same UID. Same-UID linking and switching to an existing member need different policies; preserve separate ownership and present an explicit conflict/import decision.
4. **EI-021/022/023/025: achievement completeness remains open.** Live scans derive additives from a client catalog, but history mapping does not do the same. There is no canonical cloud award ledger. Backup v2 accepts unvalidated award IDs/dates. Server totalScans is decremented on deletion and cannot represent lifetime scan events.
5. **EI-032/140: terminal provider failures remain stuck.** Mobile HTTP 5xx errors are marked nonterminal; web also retains the key for 5xx. Backend persists terminal failures under that key. Replaying a completed 502/504 can therefore repeat the same error indefinitely. Add explicit operation-state semantics and tests distinguishing terminal failure from ambiguous timeout.
6. **EI-112: deletion/export is incomplete.** New endpoints read whole collections, delete in batches without durable progress, and do not prevent concurrent API writes from recreating data. Establish deletion state checked by writers, resume bounded cleanup, and finalize Auth removal only after durable cleanup. Bound export memory and preserve private response headers.
7. **EI-115/117: pending scan recovery.** Profile read now precedes AI, but occurs outside the inner completion/failure block after quota reservation. A failed profile read leaves the operation pending. Interrupted work is repaired only on replay. Finalize known failures and reconcile orphaned operations safely.
8. **EI-046/062/063: cache and backup integrity.** Always merging first-page history avoids truncation but preserves remote deletions. Backup restore mutates live state before durable commit; syntactically valid imported IDs can masquerade as verified scans. Stage/validate/commit before publishing; distinguish imported records from verified server events.
9. **EI-093: APK version scheme creates a future downgrade.** Universal code 144000 exceeds next split code 1453. Checking only same-release universal > split does not prove upgrade compatibility. Use a single monotonic scheme informed by actual distributed artifact versions and verify both upgrade directions with the same signer, without uninstall.
10. **EI-164–168: local CI improvements are not yet sufficient.** Release job has no `needs` dependency on acceptance jobs; supported tests remain a manual 14-file list; APK size step only prints sizes. Validate analyzer warning parsing against real output, discover active tests with explicit legacy exclusions, enforce size/signer/version gates, and prevent artifact publication after acceptance failure.
11. **EI-154/181/183: user-facing gaps remain.** Markdown export omits evidence/uncertainty/disclaimer, guide copy remains English, and failed bulk deletion does not reload the canonical remaining history.

These are source-confirmed defects or missing guarantees, not claims that every one has caused an observed production crash. The reproduced media test failure is the current concrete regression.

## Existing improvements worth preserving

Local changes include startup recovery UI, explicit signed-out checks, local guest onboarding, profile generation checks, draft avatar selection, locale-aware medal dates, old milestone ID aliases, bounded AI schema fields, not_assessed evidence, phrase-aware allergen matching, reserve-before-decode, request-body timeout, timestamp/id cursors, lookahead pagination, browser generation guards, elapsed waiting, removed prewarm, dedicated privacy content, and fail-closed legacy-server defaults. These deserve targeted acceptance tests and completion of their remaining edge cases, not wholesale replacement.

## GitHub Actions and Vercel

- Latest Actions run [46643456149](https://github.com/amitdevx/eatinformed/actions/runs/46643456149), SHA df49d15: **success**. This does not validate the current dirty tree.
- Older run [46605410082](https://github.com/amitdevx/eatinformed/actions/runs/46605410082), SHA f62b0f1: web/backend passed; mobile supported tests failed, 62 passed/1 failed. Journey test expected HomeScreen and found none. Commit aca95d2 subsequently waited for persisted Welcome; latest run passed.
- Older run [46585185294](https://github.com/amitdevx/eatinformed/actions/runs/46585185294): split APK build failed; prior history includes nullable shortcut-intent repair 8e786f8. See raw log evidence for the exact failing compiler message; do not attribute unrelated failures to this fix.
- Current production [eatinformed-9qnv5yjwb](https://eatinformed-9qnv5yjwb-uffamits-projects.vercel.app): **Ready**, created 1 December 2026, deployment dpl_81wqP3XRG4cGFHqmMtvwfyqoRqRT. Current aliases include eatinformed.amitdevx.tech and eatinformed-eosin.vercel.app.
- Three historical Error previews were listed. Inspected oszkexe92 built migration/flutter-ui at 31a8502 on 27 November. Compilation succeeded, then TypeScript failed on stale tests importing mobile/src/navigation/links and mobile/src/api/scan-request plus v1 React Native dependencies. This is an older migration failure, not evidence current production deployment is failing.
- Ready describes deployment build status; actual provider/auth/runtime health, Firebase production rules/TTL and a signed-device journey are separate gates. No claim of production end-to-end success is made.

## Verification

- `npm run typecheck`: passed.
- `npm run lint`: passed.
- `npm test`: 13 passed, 0 failed. Initial sandbox IPC error was rerun successfully after access was available.
- `npm run test:integration`: 23 passed, 0 failed, including direct Firestore denial and auth/scan contracts.
- `npm run build`: completed successfully. Warnings: relative turbopack root; React 18 deprecation under Next 16.
- `npm run test:browser`: 3 passed. These are public-page layout tests at 360/768/1440px; they do not prove camera/auth/history interaction acceptance.
- Targeted Flutter tests: 37 passed, 1 failed (media ownership regression above). Initial SDK cache permission failure was rerun after access became available.
- Full supported mobile suite: 56 passed, 1 failed. Analyzer: 29 warnings and 185 infos, warning baseline passed. Local Flutter 3.50.0 differs from CI 3.41.9; see FINAL_CHECKS.md for this material verification limitation.
- `git diff --check`: no output at the check performed.
- Not performed: signed APK release build/upgrade, physical device/GPU/permission matrix, complete inherited compatibility suite, production account deletion or real paid AI requests, deployment/config changes. No approval to implement or deploy has been inferred.

## Plan and review boundary

Read `docs/superpowers/plans/2026-12-04-full-audit-remediation.md`. It covers every register ID with source file, current evidence, proposed repair and original acceptance criterion, organized into seven dependent stages. Start with the reproduced media regression and account integrity, then canonical scan/achievement contracts, retries, backend lifecycle, history durability, UI/architecture and release closure.

The earlier 2026-12-03 P1 plan is not an adequate all-issue execution plan: it covers only a subset, includes placeholder tests, and proposes the inconsistent APK multipliers now present locally. Preserve it as history; use the new reconciliation and plan for review. Completion requires all applicable acceptance gates, not a label of “partially fixed”.
