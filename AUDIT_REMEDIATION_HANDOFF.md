# EatInformed audit remediation checkpoint

Checkpoint created 2026-11-30 on `main`. This is an in-progress remediation, not a release sign-off.

## Resume instructions

1. Run `git status --short --branch` and inspect the commit immediately before this checkpoint plus any worktree changes. Continue on `main` only.
2. Read the supplied screen-by-screen audit under `/home/amitdevx/Downloads/EatInformed-Flutter-UI-Audit-ae65e88/EatInformed-Flutter-UI-Audit/` and the web/backend audit under its sibling `EatInformed-Web-Backend-Audit-ae65e88/`.
3. Do not push or deploy without a separate request. Preserve the current theme, animation and navigation language.
4. First finish re-verification of the current changes, then close the remaining items below. Do not report audit closure while a device or production-dependent gate remains unverified.

## Work included in this checkpoint

- Android auth/session path: server-issued one-use Google nonce, strict validated session response, secure token storage and refresh, guest session restoration, onboarding failure stays on the account step, explicit account switching, visible Settings account controls, Firebase guest-to-Google same-UID linking, and native auth bridge teardown.
- Food scanning and account data: real image submission to the scan API, server quota/history integration, account-scoped local data, scan retry/idempotency handling, safer result evidence for declared and precautionary allergen text, and no demo result accepted as a real scan.
- Settings, results, history and profile: visible Account & Identity category, scan deletion versus cache clearing semantics, persistent member profile edits, camera recovery, additive details, moments entry/recovery, and removal of unsupported food medal awards.
- Website/backend: nonce challenge storage/consumption, collision-safe Google profile handle allocation, expanded Firebase integration tests, result evidence display, UID-safe scan state, history status/delete behavior, password reset, and revised marketing/support claims.
- CI: `main`-only trigger, backend acceptance and Firebase emulator tests, and APK build provenance define.
- Final re-audit found and corrected additional inaccurate Android copy about on-device/private scanning, local history, and NOVA estimates. English localization source and generated English localization were updated.

## Verification evidence so far

- `git diff --check`: passed before checkpoint edits; rerun after resume.
- `npm run typecheck`: passed.
- `npm test`: passed, 10/10.
- `npm run test:integration`: passed, 12/12 using Firebase Auth and Firestore emulators.
- Targeted Flutter suite: passed, 33 tests across scanner honesty, onboarding, additives, navigation, full journey, scan service, native Google auth, and account isolation.
- One earlier Flutter command mistakenly named `test/account_isolation_test.dart`; that file does not exist. The correct `test/food_account_isolation_test.dart` was then run and passed.
- `flutter analyze --no-pub --no-fatal-infos --no-fatal-warnings`: exit 0. Analyzer emitted 206 diagnostics, mostly existing deprecations and unused legacy fitness code; inspect any diagnostics in modified files before final sign-off.
- `npm run build`: passed before the last support-copy edit. Re-run after resume.
- Android split release APK build was started with `flutter build apk --release --split-per-abi --dart-define=GIT_COMMIT=working-tree`; at checkpoint it was still running in the active tool session. Check whether it finished. If not, rerun and inspect output, package, merged INTERNET permission and public signing certificate fingerprints without printing any keystore/key contents.

## Release blockers / incomplete audit items

- No physical Android or Waydroid verification has been performed. Real Credential Manager UI, installed release signing, camera permission/recovery, photo capture, app lifecycle, UI geometry, and end-to-end analysis remain device gates.
- Firebase/Google OAuth provider configuration, the exact CI release signer registration, deployed API origin/audience, and real provider-backed analysis were not verified against production. Emulator tests do not prove these.
- Guest upgrade into an already-existing Google member currently returns a clear conflict and retains guest data; it does not migrate guest scans/history/quota into that different UID. Do not silently merge by email. A product/server migration policy is still required before claiming that case is resolved.
- Account-wide export/deletion and production retention/erasure are not implemented or verified. Keep UI and privacy copy bounded to demonstrated behavior.
- Continue the full audit ID checklist, including secondary/dormant legacy routes, all localized strings, settings persistence, screen reader/focus, widths/text scaling/themes/reduced motion, backup compatibility, and website browser behavior. Do not delete legacy user data as cleanup.
- Current tracked Dart files have sizable formatter-only changes from an earlier `dart format`; inspect the final diff for unintended semantic edits. The formatter also reported that its analytics path under the user home was unavailable; do not change user-home permissions to address that.

## Final gate

Re-run relevant Flutter tests/analyzer, `npm run typecheck`, `npm test`, `npm run test:integration`, `npm run build`, and the local release APK build after all fixes. Then map every audit finding to a code fix plus test, a verified external configuration, or an explicitly blocked device/production gate. Record exact results and do not push until requested.
