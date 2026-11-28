# EatInformed Route & Navigation Inventory

## 1. Active Navigation Mapping

| Tab Index | Route Identifier | Screen Widget | Visible Trigger | Data Source | Back Action |
|:---:|:---|:---|:---|:---|:---|
| **0** | `home` | `HomeScreen` | Tab 0 (House icon), App startup, Back fallthrough | Food highlights, clean tips, recent scans | System Back / exit |
| **1** | `progress`, `history` | `ScanHistoryScreen` | Tab 1 (Chart icon / "Scan History"), "View all scans" from Home | `fit.history` / local food scan archive | Navigates to Home |
| **Center** | Modal Sheet | `ScannerSheet` (`showScannerSheet`) | Center FAB, "Scan Food Item" CTA, Quick action intent | Camera viewfinder / Image gallery / Barcode detector | Closes modal |
| **2** | `exercises` | `AdditivesScreen` | Tab 2 (Leaf icon / "Additives"), search CTA | `assets/data/additives.json` | Navigates to Home |
| **3** | `settings` | `ProfileScreen` ("Passport") | Tab 3 (User icon / "Passport") | User profile (name, avatar, clean stats) | Navigates to Home |
| **3 (Pinned)** | `preferences`, `preferences/*` | `SettingsScreen` | Gear icon in Passport, Sidebar preferences link | App settings, theme, backups | Returns to Passport (`settings`) |
| **3 (Pinned)** | `about` | `AboutScreen` | "About EatInformed" row in Settings | App version (2.3.0+14), Open Source licenses | Returns to Settings (`preferences`) |

---

## 2. Modal Sheets & Ephemeral Flows

| Modal / Overlay | Trigger | Presentation | Behavior & Back Result |
|:---|:---|:---|:---|
| **Scanner Sheet** | Center FAB / `showScannerSheet(context)` | Glass bottom sheet | Full camera preview or gallery selection. Truthful labels ("Preview / Not analyzed", sample indicators). Drag down or Back closes sheet. |
| **Onboarding** | App start when `!fit.onboarded` | Full-screen stack | 3 focused steps: Welcome & Privacy -> Name -> Avatar. Completing flags `onboarded = true` and loads `HomeScreen`. No gym places or workouts created. |

---

## 3. Legacy / Obsolete Route Handling

The following routes belonged to legacy fitness/barbell modules. They are handled safely without crashing, starting gym timers, or dropping the user into barbell logging:

| Obsolete Route | Status | `_screen()` Fallback | Selected Tab Mapping |
|:---|:---|:---|:---|
| `train` | Defunct | `HomeScreen` | Tab 0 |
| `session` | Defunct | `HomeScreen` | Tab 0 (Fitness sessions disabled on startup) |
| `measures` | Defunct | `ScanHistoryScreen` | Tab 1 |
| `timeline` | Defunct | `ScanHistoryScreen` | Tab 1 |
| `compare` | Defunct | `ScanHistoryScreen` | Tab 1 |
| `places` | Defunct | `AdditivesScreen` | Tab 2 |
| `exercise-detail` | Defunct | `AdditivesScreen` | Tab 2 |
| `awards` | Defunct | `ProfileScreen` | Tab 3 |
| `gym_pass` / `passes` | Defunct | `ProfileScreen` | Tab 3 |
| `moments` | Defunct | `ProfileScreen` | Tab 3 |
| `tools` / `tools-detail` | Defunct | `HomeScreen` | Tab 0 |
| `routines` / `routine-edit` | Defunct | `HomeScreen` | Tab 0 |
| `ai-plan` | Defunct | `HomeScreen` | Tab 0 |

---

## 4. Dock & Touch Target Geometry

- **Narrow Displays (320px – 360px):** Pill slot width clamp: `_iw = ((_slotW - _fabW) / 4).clamp(0.0, 58.0)` and `_gap = ((_slotW - 4 * _iw - _fabW) / 4).clamp(0.0, 40.0)`.
- **Text Scaling (1.0x to 1.3x):** Dynamic label font sizing using `AppTheme.f` with single-line truncation.
- **Center FAB:** 48px target with gradient accent, 21px scan icon.
- **Motion & Physics:** Retains liquid pill interpolation, haptic selection clicks on tab change and horizontal drag.
