# Android verification checkpoint

- Candidate: `30b4761b23fa9a25f313786a451f9e701d327dc3` on main.
- GitHub Actions: https://github.com/amitdevx/eatinformed/actions/runs/46395995757 — APK build and Web and Backend Acceptance both succeeded.
- APK downloaded with gh; no local APK build used for this candidate.
- Artifact: `/tmp/eatinformed-ci-46395995757/eatinformed-apks/EatInformed-arm64-v8a.apk`.
- SHA-256: `e29ea332560f1eff98e16e6cd2097d34b412d91d14b193c5ad08502d65058890`.
- Manifest: `com.eatinformed.app`, version 2.3.0 / code 142, arm64-v8a, INTERNET present.
- apksigner verification exited 0. Public signing certificate SHA-1: `d371b84e5f07c5bf1ec3aa4e5f867d9d27b6310d`; SHA-256: `cb219722a474711cb8fc932b7ec1bf22e81603fe81a014840e9ecbb040f0c5a1`.
- Device: Moto g57 power, serial ZN52265NT7, arm64-v8a. Exact serial used for all ADB operations.
- Filtered package lookup found no installed EatInformed before install. Plain `adb install` succeeded without replacement/reset/uninstall/auto-grant flags.
- Resolved launcher: `com.eatinformed.app/.IconDefault`. Started that exact component; foreground package confirmed.
- Welcome screen visually inspected: readable content and Next action, no visible overflow at current device settings. Screenshot: `/tmp/eatinformed-welcome.png`.
- User agreed to handle Google account selection and label capture. Requested Next → Continue with Google, then stop at next onboarding screen or error. Awaiting result.

## Not yet verified

Google provider exchange and certificate registration; session restart; remaining onboarding; camera/gallery; two real label analyses; Settings and Passport routes; history and quota; theme/accessibility variants; account switch isolation on the physical device. No reset or deletion commands were run. No other app was launched.

This is a partial device verification checkpoint, not release acceptance. Outstanding broader audit items remain in AUDIT_REMEDIATION_HANDOFF.md, including existing-member guest migration and account-wide data controls.
