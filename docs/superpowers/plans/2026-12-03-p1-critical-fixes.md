# P1 Critical Fixes Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Fix the critical P1 issues from the full-stack audit that affect account lifecycle, startup reliability, onboarding offline capability, APK version code compatibility, and CI/CD pipeline reliability.

**Architecture:** Address each P1 issue with minimal, focused changes. The issues span mobile app (main.dart, onboarding_screen.dart, settings_screen.dart, food_auth_service.dart, food_contracts.dart), Android build configuration (build.gradle.kts), and GitHub Actions workflow (build-apk.yml).

**Tech Stack:** Flutter/Dart, Next.js/TypeScript, GitHub Actions, Android Gradle

**Spec:** /home/amitdevx/Downloads/EatInformed-Full-Stack-Audit/ISSUE_REGISTER.tsv and FULL_AUDIT.md

## Global Constraints

- Do not change the app's theme, animation, or navigation language
- Preserve current visual design and user experience
- Fixes must pass existing tests and analyzer
- No new dependencies unless absolutely required
- Do not push or deploy without explicit request

## Review Focus

1. **Startup blocking** - App must render even if achievement persistence fails
2. **Signed-out state** - Must not grant achievements or create guest sessions
3. **Offline onboarding** - Guest path must work without network
4. **APK version codes** - Universal APK must not downgrade from split APKs
5. **CI for fork PRs** - Tests must run without secrets on external PRs
6. **Full test coverage** - CI should run all relevant tests, not just a subset

---

### Task 1: Fix Startup Achievement Persistence Blocking (EI-003)

**Files:**
- Modify: `mobile/lib/main.dart:42`

**Interfaces:**
- Consumes: `FoodRepository.instance.markWelcome()`
- Produces: Non-blocking startup with recoverable error handling

- [ ] **Step 1: Write the failing test**

```dart
// In a new test file or existing test
test('app starts even when markWelcome throws', () async {
  // Mock FoodRepository to throw on markWelcome
  // Verify runApp is still called
});
```

- [ ] **Step 2: Run test to verify it fails**

Run: `flutter test test/startup_resilience_test.dart -v`
Expected: FAIL

- [ ] **Step 3: Implement fix in `mobile/lib/main.dart`**

Change line 42 from:
```dart
if (fit.onboarded) await FoodRepository.instance.markWelcome();
```
To:
```dart
if (fit.onboarded) {
  FoodRepository.instance.markWelcome().catchError((e) {
    debugPrint('Welcome milestone persistence failed: $e');
  });
}
```

- [ ] **Step 4: Run test to verify it passes**

Run: `flutter test test/startup_resilience_test.dart -v`
Expected: PASS

- [ ] **Step 5: Commit**

```bash
git add mobile/lib/main.dart
git commit -m "fix: make welcome milestone persistence non-blocking on startup (EI-003)"
```

---

### Task 2: Fix Welcome Granted to Signed-Out Bucket (EI-004)

**Files:**
- Modify: `mobile/lib/main.dart:42`
- Modify: `mobile/lib/models/food_contracts.dart` (add account-level onboarding tracking)

**Interfaces:**
- Consumes: `FoodRepository.instance.account`, `FoodRepository.instance.markWelcome()`
- Produces: Account-scoped onboarding eligibility

- [ ] **Step 1: Write the failing test**

```dart
test('signed-out account does not get welcome achievement', () async {
  // Set up signed-out account
  // Call markWelcome
  // Verify welcome not earned for signed-out
});
```

- [ ] **Step 2: Run test to verify it fails**

Run: `flutter test test/food_account_isolation_test.dart -v`
Expected: FAIL (welcome earned for signed-out)

- [ ] **Step 3: Implement fix in `mobile/lib/main.dart`**

Change line 42 to check account eligibility:
```dart
if (fit.onboarded && !FoodRepository.instance.account.isSignedOut) {
  FoodRepository.instance.markWelcome().catchError((e) {
    debugPrint('Welcome milestone persistence failed: $e');
  });
}
```

- [ ] **Step 4: Add account-level onboarding tracking to `FoodAccount`**

Add `onboardingCompleted` field to `FoodAccount` in `food_contracts.dart`

- [ ] **Step 5: Run test to verify it passes**

Run: `flutter test test/food_account_isolation_test.dart -v`
Expected: PASS

- [ ] **Step 6: Commit**

```bash
git add mobile/lib/main.dart mobile/lib/models/food_contracts.dart
git commit -m "fix: exclude signed-out account from welcome achievement (EI-004)"
```

---

### Task 3: Fix Onboarding Offline Capability (EI-009)

**Files:**
- Modify: `mobile/lib/screens/onboarding_screen.dart:79`
- Modify: `mobile/lib/services/food_auth_service.dart` (ensureGuestSession)

**Interfaces:**
- Consumes: `FoodAuthService.instance.ensureGuestSession()`
- Produces: Local onboarding without network requirement

- [ ] **Step 1: Write the failing test**

```dart
test('onboarding continues as guest without network', () async {
  // Simulate offline mode
  // Tap "Continue as Guest"
  // Verify navigation proceeds without network call
});
```

- [ ] **Step 2: Run test to verify it fails**

Run: `flutter test test/food_onboarding_test.dart -v`
Expected: FAIL (network required)

- [ ] **Step 3: Implement fix in `onboarding_screen.dart`**

Modify `_continueAsGuest` to create local guest account without network:
```dart
Future<void> _continueAsGuest() async {
  if (_isSigningIn) return;
  setState(() => _isSigningIn = true);
  try {
    final current = FoodRepository.instance.account;
    if (!current.isGuest) await FoodAuthService.instance.signOut();
    // Create local guest account without network
    await FoodRepository.instance.setAccount(FoodAccount.defaultGuest);
    if (mounted) {
      setState(() => _isSigningIn = false);
      _go(2);
    }
  } catch (_) {
    // Error handling
  } finally {
    if (mounted) setState(() => _isSigningIn = false);
  }
}
```

- [ ] **Step 4: Update `ensureGuestSession` to support offline mode**

Add optional parameter to skip network call

- [ ] **Step 5: Run test to verify it passes**

Run: `flutter test test/food_onboarding_test.dart -v`
Expected: PASS

- [ ] **Step 6: Commit**

```bash
git add mobile/lib/screens/onboarding_screen.dart mobile/lib/services/food_auth_service.dart
git commit -m "fix: allow offline guest onboarding without network (EI-009)"
```

---

### Task 4: Fix Welcome Failure Interrupting Post-Login (EI-011)

**Files:**
- Modify: `mobile/lib/screens/settings_screen.dart:193`

**Interfaces:**
- Consumes: `FoodRepository.instance.markWelcome()`
- Produces: Non-blocking welcome reconciliation

- [ ] **Step 1: Write the failing test**

```dart
test('sign-in succeeds even when markWelcome fails', () async {
  // Mock markWelcome to throw
  // Perform Google sign-in
  // Verify account UI still displays
});
```

- [ ] **Step 2: Run test to verify it fails**

Run: `flutter test test/food_account_isolation_test.dart -v`
Expected: FAIL

- [ ] **Step 3: Implement fix in `settings_screen.dart`**

Change the sign-in flow to commit auth first, then reconcile milestone async:
```dart
// Move markWelcome to after account switch, wrap in catchError
final serverAcc = await FoodAuthService.instance.authenticateWithGoogle(...);
await FoodRepository.instance.setAccount(serverAcc);
await FoodAccountMedia.switchTo(serverAcc.uid);
fit.updateProfile(name: serverAcc.name);
if (serverAcc.handle.isNotEmpty) fit.setProfileHandle(serverAcc.handle);
// Reconcile welcome asynchronously
FoodRepository.instance.markWelcome().catchError((e) {
  debugPrint('Welcome reconciliation failed: $e');
});
```

- [ ] **Step 4: Run test to verify it passes**

Run: `flutter test test/food_account_isolation_test.dart -v`
Expected: PASS

- [ ] **Step 5: Commit**

```bash
git add mobile/lib/screens/settings_screen.dart
git commit -m "fix: make welcome reconciliation async after sign-in (EI-011)"
```

---

### Task 5: Fix APK Version Code Compatibility (EI-093)

**Files:**
- Modify: `mobile/android/app/build.gradle.kts:84`

**Interfaces:**
- Consumes: `variant.versionCode`, `abiVersionCode`
- Produces: Monotonically increasing version codes

- [ ] **Step 1: Analyze current version code scheme**

Current: `variant.versionCode * 10 + abiVersionCode` (e.g., 144 * 10 + 2 = 1442)
Split APK: 1432 (143 * 10 + 2)
Universal: 1440 (144 * 10)

- [ ] **Step 2: Implement fix**

Change universal APK version code to be higher than any split APK:
```kotlin
// For universal APK, use a high multiplier to ensure it's always higher
(output as ApkVariantOutputImpl).versionCodeOverride = variant.versionCode * 100 + abiVersionCode
// Or use a fixed offset for universal
if (abiVersionCode == null) {
  (output as ApkVariantOutputImpl).versionCodeOverride = variant.versionCode * 1000
}
```

- [ ] **Step 3: Verify version codes**

Build both split and universal APKs and compare version codes

- [ ] **Step 4: Commit**

```bash
git add mobile/android/app/build.gradle.kts
git commit -m "fix: ensure universal APK version code exceeds split APKs (EI-093)"
```

---

### Task 6: Fix CI for External PRs (EI-164)

**Files:**
- Modify: `.github/workflows/build-apk.yml:82-84`

**Interfaces:**
- Consumes: `GOOGLE_SERVICES_JSON_BASE64` secret
- Produces: Build that works for fork PRs without secrets

- [ ] **Step 1: Modify workflow to separate secret-dependent steps**

Split the build job into:
- `analyze-and-test` (runs on all PRs, no secrets required)
- `build-release` (runs only on main/tags, requires secrets)

- [ ] **Step 2: Update workflow YAML**

```yaml
jobs:
  analyze-and-test:
    name: Analyze and Test
    runs-on: ubuntu-latest
    # ... run analyze, tests without secrets
  
  build-release:
    name: Build Release APK
    runs-on: ubuntu-latest
    if: github.ref == 'refs/heads/main' || startsWith(github.ref, 'refs/tags/')
    # ... build with secrets
```

- [ ] **Step 3: Commit**

```bash
git add .github/workflows/build-apk.yml
git commit -m "fix: separate CI jobs for fork PRs vs release builds (EI-164)"
```

---

### Task 7: Fix Analyzer Warning Baseline (EI-165)

**Files:**
- Modify: `.github/workflows/build-apk.yml:105`
- Create: `mobile/analysis_options.yaml` (baseline file)

**Interfaces:**
- Consumes: `flutter analyze` output
- Produces: Baseline for warning tracking

- [ ] **Step 1: Generate current baseline**

Run: `flutter analyze --no-fatal-infos --no-fatal-warnings > analysis_baseline.txt`

- [ ] **Step 2: Create analysis_options.yaml with baseline**

Add to mobile/analysis_options.yaml to track warning count

- [ ] **Step 3: Update CI to fail on new warnings**

Change CI to compare against baseline

- [ ] **Step 4: Commit**

```bash
git add .github/workflows/build-apk.yml mobile/analysis_options.yaml
git commit -m "fix: add analyzer baseline and fail on new warnings (EI-165)"
```

---

### Task 8: Fix Full Test Suite in CI (EI-166)

**Files:**
- Modify: `.github/workflows/build-apk.yml:108`

**Interfaces:**
- Consumes: `flutter test` command
- Produces: Full test suite execution

- [ ] **Step 1: Identify active vs legacy tests**

Group tests into `supported` and `legacy` categories

- [ ] **Step 2: Update CI to run all supported tests**

Run: `flutter test --exclude-tags=legacy` or use test file patterns

- [ ] **Step 3: Commit**

```bash
git add .github/workflows/build-apk.yml
git commit -m "fix: run full supported test suite in CI (EI-166)"
```

---

### Task 9: Add Website Browser Tests and Lint to CI (EI-167)

**Files:**
- Modify: `.github/workflows/build-apk.yml`

**Interfaces:**
- Consumes: `npm run test:browser`, `npm run lint`
- Produces: Browser test and lint gates

- [ ] **Step 1: Add browser test step**

Add Playwright browser tests to backend-checks job

- [ ] **Step 2: Add lint step**

Add `npm run lint` to backend-checks job

- [ ] **Step 3: Commit**

```bash
git add .github/workflows/build-apk.yml
git commit -m "fix: add website browser tests and lint to CI (EI-167)"
```

---

### Task 10: Add APK Size Verification (EI-168)

**Files:**
- Modify: `.github/workflows/build-apk.yml`

**Interfaces:**
- Consumes: APK build artifacts
- Produces: Size report and gate

- [ ] **Step 1: Add size measurement step**

Use `aapt dump badging` or `ls -la` to get APK sizes

- [ ] **Step 2: Add size comparison and gate**

Compare against baseline or threshold

- [ ] **Step 3: Commit**

```bash
git add .github/workflows/build-apk.yml
git commit -m "fix: add APK size verification to CI (EI-168)"
```

---

### Task 11: Fix Guest Account Issues (EI-001, EI-002, EI-005, EI-006, EI-010)

**Files:**
- Modify: `mobile/lib/services/food_auth_service.dart`
- Modify: `mobile/lib/models/food_contracts.dart`
- Modify: `mobile/lib/screens/onboarding_screen.dart`

**Interfaces:**
- Consumes: Guest session management, account adoption, allergy handling
- Produces: Proper guest/signed-out/member distinction, durable guest profiles

- [ ] **Step 1: Write tests for each issue**

- [ ] **Step 2: Implement fixes**

- [ ] **Step 3: Run tests**

- [ ] **Step 4: Commit**

---

### Task 12: Fix Achievement Issues (EI-021, EI-022, EI-023)

**Files:**
- Modify: `mobile/lib/services/food_scan_service.dart`
- Modify: `mobile/lib/models/food_contracts.dart`
- Modify: `mobile/lib/services/food_backup.dart`
- Modify: Backend scan API

**Interfaces:**
- Consumes: Scan service, milestone evaluation, backup format
- Produces: Additive Detective achievement, cloud sync, backup with achievements

- [ ] **Step 1: Write tests for each issue**

- [ ] **Step 2: Implement fixes**

- [ ] **Step 3: Run tests**

- [ ] **Step 4: Commit**