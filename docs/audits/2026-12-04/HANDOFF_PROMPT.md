# EatInformed full audit continuation prompt

Use this prompt in a new Codex session on another computer. The working branch is `fix/full-audit-remediation-20261204` in `https://github.com/amitdevx/eatinformed`. Fetch that branch and inspect its HEAD and worktree before editing. Do not work from `main` or assume this branch is deployable.

## Objective

Fix and verify **all 186 issues** in `docs/audits/2026-12-04/source/ISSUE_REGISTER.tsv` properly. Read and analyze all four original audit files in `docs/audits/2026-12-04/source/`: `FULL_AUDIT.md`, `ISSUE_REGISTER.tsv`, `README.md`, and `SOURCE_INVENTORY.tsv`. Use `docs/audits/2026-12-04/ISSUE_RECONCILIATION.tsv` and `docs/superpowers/plans/2026-12-04-full-audit-remediation.md` as the issue-by-issue implementation map. The original audit's README says “No app code modified” because it describes the original static audit; this branch does contain subsequent code edits.

Do not call an issue fixed merely because code changed or a narrow test passed. For every EI-001–EI-186, reproduce or inspect the defect, identify the root cause, implement the smallest complete correction, run relevant regression checks, and verify the acceptance gate in the register. Record remaining device, cloud, production, legal, or design gates honestly. Do not weaken security checks or delete user data to make tests pass. Preserve existing user work. Do not push to `main`, merge, deploy, mutate production data, or distribute APKs without separate authorization.

## Current state at handoff

- Baseline before remediation: `df49d15413020c42896f4fc006c7bd6527cea2c6`. The repair branch began with a large pre-existing dirty worktree; source, tests, configuration and docs on this branch include that work plus subsequent fixes. Read `BASELINE_STATUS.txt` and `execution/progress.md` to distinguish them. The staged changes were deliberately saved as a handoff snapshot, not a certified release.
- `AUDIT_REVIEW.md` is the initial pre-implementation review. Its test counts and statements about no fixes/commits are **historical**, not current. `execution/progress.md` is the newer running ledger. Some `FINAL_CHECKS.md` figures are also pre-fix baseline figures.
- Confirmed fixes under test include first-owner avatar restoration, preserving returning guest identity and profile, blocking cross-UID allergy import, fail-closed corrupt auth restoration, profile-read scan finalization, terminal scan retry classification, backup milestone validation, malformed scan ID rejection, and canonical history reload after failed bulk clear. Their broader register issues may still be open.
- Latest complete supported Flutter test run after malformed scan ID change: **64/64 passed** (`/tmp/ei-supported-after-decoder.log` on the original machine; rerun this suite on the new machine). Earlier full supported run: 62/62. Focused auth suite before the very latest handoff test edits: 22/22. Web unit suite: 14/14; Firebase emulator integration: 24/24; web typecheck and lint passed. Consult `execution/` logs. These checks do not establish all 186 acceptance gates.
- **Active unfinished work:** `mobile/test/native_google_auth_test.dart` contains newly added EI-008 assertions that the session envelope wins over stale legacy identity and that new sign-in does not write legacy token keys. `mobile/lib/services/food_auth_service.dart` still writes those legacy keys and some readers still consult them. The latest focused test run was interrupted before a result. Re-run it, confirm the red failure, then complete the coherent envelope migration and interrupted-write recovery. Do not mistake this known incomplete test for a new unrelated regression. The test file is intentionally included in the handoff snapshot.
- Several larger issues remain, especially atomic account/session/media ownership, account deletion with concurrent writers, canonical cloud achievements and lifetime scan counts, backup/cache provenance and atomicity, APK upgrade version scheme, device journeys, locale/accessibility and release obligations. Read each stage in the plan; do not substitute the examples here for all 186 rows.
- GitHub Actions latest inspected run 46643456149 on baseline `df49d15` was successful; historical mobile and split APK runs failed. It does **not** validate this branch. Vercel current production inspected was Ready; historical preview failures were on older migration code. Recheck remote Actions and Vercel for this branch and distinguish build status from runtime behavior.
- Flutter SDK on original machine was 3.50.0; CI pins 3.41.9. Re-run relevant checks with CI SDK. Signed APK upgrade, physical device, production Firebase rules/TTL, and production end-to-end checks were not completed.

## Work sequence

1. Inspect `git status`, `git log`, `execution/progress.md`, the four source audit files, reconciliation, and full plan. Confirm branch and remote. Review any newly failed CI/deployments with `gh` and Vercel CLI. Do not overwrite the handoff snapshot.
2. Finish EI-008's red regression and the account integrity stage. Continue the plan's dependency order through all 186 issues. Update the reconciliation status and ledger only with evidence.
3. Run focused tests while fixing, then complete Flutter, TypeScript, lint, web unit, Firebase emulator, browser, build and Android release/upgrade checks as applicable. Confirm CI and deployment at the exact commit/artifact before marking release gates done.
4. Review the final diff and credentials exposure. Commit coherent changes on the repair branch. Give a requirement-by-requirement report of fixed, still open, blocked, and verified items. Do not claim full completion until every applicable issue and gate has evidence.

## Portable paths

All original audit source files are committed under `docs/audits/2026-12-04/source/`. The working plan is `docs/superpowers/plans/2026-12-04-full-audit-remediation.md`. The execution ledger and test logs are under `docs/audits/2026-12-04/execution/`. The source files and copies of the plan, reconciliation, ledger, and this prompt also live in the original computer's Downloads audit folder; the Git branch is the portable source of truth.
