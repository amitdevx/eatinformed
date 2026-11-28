# Waydroid Runtime Device Verification Matrix

## Target Environment
- **Device / Host**: Waydroid container (`192.168.240.112:5555`)
- **OS / Architecture**: Android 11 (API 30), `x86_64`
- **Resolution**: 1920x1048
- **Installed Package**: `com.eatinformed.app` (Release build from GitHub Actions artifact `eatinformed-apks` / `EatInformed-x86_64.apk`)
- **Main Activity**: `com.eatinformed.app/.MainActivity`

---

## Screen & Flow Verification Matrix

| Flow / Screen | Status | Evidence / UI Hierarchy | Screenshot |
| :--- | :--- | :--- | :--- |
| **Welcome / Onboarding** | **PASSED** | Renders EatInformed branding, truthful food scanning disclaimer: `"Explore food labels and ingredients. Product analysis is not connected in this preview."` | `docs/verification/screenshots/waydroid_fresh_launch.png` |
| **Home Screen (`Tab 0`)** | **PASSED** | Header: `EATINFORMED / Know your food`. Cards: `Scan History (No analyzed products yet)`, `Additives (Search ingredient names and label codes)`. Bottom dock active with 4 tabs + center FAB. | `docs/verification/screenshots/waydroid_home_screen.png` |
| **Scan History (`Tab 1`)** | **PASSED** | Renders clean empty state: `"No analyzed products yet. Product analysis and account history are not connected in this preview. Sample results are not saved as scans."` | `docs/verification/screenshots/waydroid_history.png` |
| **Scanner Sheet (Center FAB)** | **PASSED** | Modal bottom sheet opens with `"Food Label Preview"`, `"Preview only · analysis is not connected"`, `"Pick from Gallery"`, `"Live Camera Capture"`, and samples (`Sample: Oats`, `Sample: Allergens`). Dismisses smoothly with Back key. | `docs/verification/screenshots/waydroid_scanner.png` |
| **Additives (`Tab 2`)** | **PASSED** | Search & reference catalog displays E-number items (`Carrageenan E407`, `Polysorbate 80 E433`, `Carboxymethyl Cellulose E466`, `HFCS`, `Allura Red AC E129`, `Tartrazine E102`, `Sunset Yellow FCF`). Truthful disclaimer present. | `docs/verification/screenshots/waydroid_additives.png` |
| **Passport / Profile (`Tab 3`)** | **PASSED** | Displays `"Food Passport"`, `"0 Scans"`, `"Local Profile"`, `"Your food profile starts here. Product analysis and account sync are not connected in this preview."` Profile user shows `Shopper` (`@shopper`). Gym metrics/workouts completely absent. | `docs/verification/screenshots/waydroid_passport.png` |

---

## Conclusion & Verification Evidence
- Zero runtime crashes, ANRs, or missing asset errors during live interaction.
- Visual dock physics, liquid selection animation, and page transitions execute cleanly on x86_64 emulator.
- No gym workout remnants, fake analysis classifiers, or barbell mechanics remain accessible anywhere in the user flows.
