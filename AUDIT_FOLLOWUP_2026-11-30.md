# Active release follow-up

Base: main at 0333320. Work only in active mobile/ and shared backend.
No local APK builds, device reset, uninstall, or device data deletion.

## Confirmed causes and changes under verification

| Issue | Cause | Change / evidence |
| --- | --- | --- |
| Existing Google members rejected | Native exchange always attempts linking to the guest UID | On explicit provider link conflict, retry the same Google credential without guest proof; verify resulting Firebase session. Guest records remain separate. Emulator integration passes. |
| Only authorized Google accounts shown | Explicit sign-in uses authorized-only picker first | Explicit sign-in now requests full chooser; live-device check pending. |
| Camera unavailable after permission | Paused/resumed during initialization starts a second controller | Single pending initialization, background cleanup and disposal sequencing. Regression reproduced two controllers before fix and passes after. |
| Stretched preview | Preview constrained directly to sheet aspect ratio | Aspect-preserving cover crop; physical-device orientation check pending. |
| Missing performance onboarding | Conditional low-end probe | Always show the existing performance page, with blur, motion, fine effects, supported refresh and graphics compatibility. Preserve independent preferences. |
| Existing allergies lost in onboarding | Local draft not hydrated after authentication | Copy restored account allergies into onboarding draft. |
| Default theme | Default and load fallback explicitly dark | System default; saved user choice unchanged. |
| Week start | Legacy workout preference still visible | Removed row and search entry; retained serialized compatibility. |
| Food backup omission | Backup exports fit state, food repository stored separately | Versioned UID-scoped food snapshot, validates before restore; no session credentials or nonportable image paths. |
| Backup regression suite fails at load | Tests require removed workout catalogue entries | Use existing catalogue entries for media roundtrip coverage. |
| Languages don't affect food screens | Hardcoded English on active food surfaces | Localization work still pending; existing supported locales need food-specific strings. |
| Inherited naming | App/theme/repository symbols and native channels retain old names | Cleanup pending; keep stored keys/old backup compatibility until explicit migration is tested. |

## Evidence

- `npm run test:integration`: 14/14 passed, isolated demo Firebase emulators. `/tmp/eatinformed-auth-integration-host.log`.
- `npm run typecheck`: passed.
- Expanded Flutter acceptance suite: 49/49 passed. `/tmp/eatinformed-release-regression.log`.
- `flutter analyze --no-pub --no-fatal-infos --no-fatal-warnings`: no errors; 208 warnings/info including inherited dead code and local newer-SDK deprecations. `/tmp/eatinformed-recheck-analyze.log`.
- Local SDK differs from pinned CI SDK; GitHub Actions remains the APK build/acceptance authority.

## Remaining before completion

- Finish localization and naming cleanup; regression-test final diff.
- Verify ZIP food roundtrip, invalid backup rollback, account isolation, persistence and platform file picker/share behavior.
- Review camera orientation/crop and permission denial/recovery on signed CI APK.
- Push reviewed commits, wait for GitHub web/backend acceptance and split APK build.
- Verify artifact package/signer/hash before updating com.eatinformed.app on serial ZN52265NT7.
- User handles account selection/consent and two photographed labels. No primary-device destructive tests.
- Deploy matching backend and verify live Google existing/new account paths. Production branch configuration needs recheck.
- Record screen-by-screen evidence; do not equate mock/emulator passes with live release acceptance.

## Re-audit on 2026-12-01

- Renamed active Dart app/theme/food-repository symbols and matching Android method channels. Legacy serialized data and automatic-backup filename prefixes remain compatible.
- Removed active-shell workout award, parked-session and countdown overlays. Food medals remain inline in Passport. Removed unused workout recommendations from Home desktop composition.
- Corrected account session races: concurrent guest requests share one operation, sign-out invalidates late provider results, and session writes are ordered. Focused race tests reproduced both failures before the repair.
- Corrected preference sync: remote allergy values no longer become local edits, remote clearing is accepted, and a successful local write clears the dirty flag. Late quota responses are rejected after account switches.
- Camera controller is released around gallery selection and retake restarts it. First-permission initialization uses a single controller; physical preview orientation remains a device gate.
- Food headings have translations in all offered locales. Remaining English body copy is still an open localization task; translation coverage is not complete.
- Flutter analyzer exited without errors, but reported 208 warnings/informational diagnostics on the local SDK. A final focused suite was launched after the last shell changes and must be checked before shipping. No claim of a zero-warning build.
