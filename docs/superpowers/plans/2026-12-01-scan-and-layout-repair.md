# Scan and layout repair implementation plan

> **For agentic workers:** Execute these tasks inline with the executing-plans skill. Use the active `mobile/` app and `main` branch. Preserve unrelated changes.

**Goal:** Make real label scans reliable and readable, and correct the reported Home, onboarding, toast, and Passport layout defects without changing the established theme or animations.

**Architecture:** Keep the existing Flutter widgets, scan API, account repository, and NVIDIA provider. Change only the owning widget or request boundary for each confirmed defect. Use widget tests at narrow width and a synthetic production label to separate UI errors from service failures.

**Tech Stack:** Flutter 3.41.9 in GitHub Actions, Dart widget tests, Next.js API, NVIDIA NIM, Vercel production.

**Spec:** User report on 2026-12-01 and `AUDIT_FOLLOWUP_2026-11-30.md`.

## Global constraints

- Preserve `AppTheme`, `AppColors`, Nunito, sheet motion, Home folders, and Passport medal strip.
- Build APKs only in GitHub Actions; never reset, uninstall, or delete data on the primary device.
- Check package `com.eatinformed.app` before any device action; the device is currently disconnected.
- Do not expose tokens, account details, food photos, or provider keys in tests or logs.
- The `***` in Actions log URLs is secret masking. Use the artifact panel or API ID; do not change signing credentials to hide it.

## Evidence and open questions

- Production guest scan with a synthetic label succeeded; a separate production scan logged two 20-second provider timeouts and a 504. Signed-in mobile reproduction still needs an exact error or device trace.
- The current Home source has no visible “See all” action. A screenshot is needed to identify the reported surface or older installed build.
- Current Home hero positions its logo over the card without reserving subtitle width. HomeFolder places centered icons at the front-paper overlap.
- Liquid notch limits title to one line and sizes extra height only for subtitle.
- Performance preview reads blur and motion from rows, but ignores fine effects.

## Tasks

- [x] **Scan request policy:** Provider and client deadlines were aligned with the 60-second function budget. A live production probe rejected the proposed custom model option with HTTP 400, so that option was removed. Production success and signed-in device verification remain open.
- [x] **Toast readability:** The notch measures wrapped title and subtitle height; a 320 px widget regression passes. Device animation and large-text review remain open.
- [x] **Home geometry:** The existing logo is bounded, and shortcut icons sit above the folder front. Widget bounds pass at 320, 390, and 430 px. The reported “See all” surface still needs a screenshot because active Home does not render one.
- [x] **Onboarding image and preview:** Provider/local photos have explicit circular clipping; the existing sketch responds to Fine effects. Device visual review remains open.
- [x] **Achievements:** Welcome is persisted per account after onboarding or existing-account restore; First Scan remains tied to a saved non-fixture scan. The inline shelf has haptic feedback. Focused account isolation tests pass; device feedback remains open.
- [ ] **Release check:** Run Dart format/analyze, targeted Flutter tests, TypeScript tests/typecheck, review diff, push reviewed commits, wait for GitHub APK and Vercel production, then inspect the exact artifact. Device scan remains a separate gate until the phone reconnects.

## Checkpoint

Base `f33b6fd` on `main`; the starting tree was clean. Local checks before the production probe: `npm test` 11/11 passed; `npm run typecheck` passed; `npm run lint` passed with one existing React hook warning; focused Flutter tests passed; targeted `flutter analyze --no-fatal-infos` passed with local Flutter 3.50 info lints. The probe on deployed `f62b0f1` returned 503 `provider_configuration` after NVIDIA rejected the new request option with HTTP 400; remove that option and rerun the checks. The phone is disconnected. Next: review CI, push the provider correction, inspect GitHub APK and production deployment, repeat the synthetic production scan, then test the signed-in scan on the exact APK when the device is available.
