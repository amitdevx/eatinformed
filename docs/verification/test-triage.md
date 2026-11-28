# EatInformed Test Suite Triage & Root Cause Classification

## Summary
- **Total Test Files Evaluated:** 114 test files
- **Failing Files in Legacy Full Suite:** 35 files (233 test failures)
- **Passing Files in Food Adaptation Suite:** All 5 targeted food tests pass:
  - `scanner_honesty_test.dart` (5 tests passed)
  - `food_onboarding_test.dart` (1 test passed)
  - `additives_screen_test.dart` (1 test passed)
  - `food_navigation_test.dart` (1 test passed)
  - `legacy_session_startup_test.dart` (1 test passed)

---

## Root Cause Classification Matrix

### Category A: Removed Fitness UI / Barbell Interaction (Expected Retirement)
These tests assert the presence of gym-specific widgets (sets, reps, barbell plates, workout timer, muscle heatmaps) on screens that have now been adapted into food scanning, additives search, and clean grocery history.

| Test File | Failure Count | Root Cause / Missing Fitness Elements | Intended Disposition |
|:---|:---:|:---|:---|
| `workout_session_test.dart` | 19 | Expects live workout logging UI and active set tracking | Superseded by food scan journey; retain core model serialization tests |
| `timed_and_cardio_test.dart` | 17 | Expects cardio/distance tracking in workout sessions | Retired fitness UI |
| `set_kinds_test.dart` | 12 | Expects drop sets, warm-up sets, RIR inputs | Retired fitness UI |
| `rest_timer_test.dart` | 11 | Expects rest-over timer between sets | Retired fitness UI |
| `swap_exercise_test.dart` | 10 | Expects exercise replacement in gym session | Retired fitness UI |
| `places_test.dart` | 9 | Expects gym location geofencing & place creation | Retired fitness UI (food onboarding creates zero places) |
| `session_test.dart` | 7 | Expects interactive workout session controls | Retired fitness UI |
| `continue_session_test.dart` | 7 | Expects resumption of active barbell workout | Handled by `legacy_session_startup_test` (no active session launched) |
| `supersets_test.dart` | 5 | Expects superset linking in workout screen | Retired fitness UI |
| `home_test.dart` | 4 | Expects "Start Workout" and gym summary cards on Home | Update to assert food scanner CTA and clean tips |
| `workout_flow_test.dart` | 3 | Expects start-to-finish gym session flow | Retired fitness UI |
| `profile_test.dart` | 2 | Expects "Workouts" and "Kg Lifted" on Passport | Update to assert "Grocery Trips" and "Clean Items" |
| `session_lock_test.dart` | 2 | Expects screen wake lock during workout | Retired fitness UI |
| `settings_test.dart` | 1 | Expects gym voice coach / auto-advance toggles | Update to assert valid food & theme preferences |
| `circuit_test.dart` | 1 | Expects HIIT circuit timer | Retired fitness UI |

### Category B: Gym Routine & Recommendation Templates (Defunct Feature)
These tests assert barbell routines (Arnold split, PPL, 5x5) and workout planners.
| Test File | Failure Count | Root Cause / Missing Fitness Elements | Intended Disposition |
|:---|:---:|:---|:---|
| `weekly_plan_test.dart` | 16 | Asserts 7-day weightlifting splits | Replace with shopping list basket coverage |
| `recommended_routine_test.dart` | 8 | Asserts gym workout recommendations | Replace with pantry basket templates |
| `routine_session_edit_test.dart` | 4 | Asserts adding barbell exercises to routines | Retired fitness UI |
| `routine_note_widget_test.dart` | 2 | Asserts routine notes | Retired fitness UI |

### Category C: Exercise Library & Gamification XP
These tests assert muscle anatomical models and gym level-up mechanics.
| Test File | Failure Count | Root Cause / Missing Fitness Elements | Intended Disposition |
|:---|:---:|:---|:---|
| `rotation_test.dart` | 23 | Asserts exercise muscle fatigue rotation | Retired fitness UI |
| `exercise_library_test.dart` | 19 | Asserts anatomical muscle filters (chest, biceps) | Superseded by `additives_screen_test` |
| `level_up_test.dart` | 15 | Asserts gym XP points and rank up notifications | Retired fitness UI |
| `records_test.dart` | 11 | Asserts 1RM weightlifting records | Retired fitness UI |
| `catalog_test.dart` | 5 | Asserts barbell exercise catalog integrity | Additives catalog tested in `additives_screen_test` |
| `gamification_test.dart` | 1 | Asserts workout streak medals | Replaced by food scanning milestones |
| `moments_test.dart` | 1 | Asserts gym photo moments | Handled without workout photo tags |

### Category D: Layout & Shell Motion Tests (Valid & Retained)
These tests assert layout, theme, and shell mechanics that must be preserved.
| Test File | Failure Count | Root Cause / Missing Fitness Elements | Intended Disposition |
|:---|:---:|:---|:---|
| `shell_repaint_test.dart` | 2 | Liquid dock & repaint boundary expectations | Retained; update tab index expectations |
| `stats_totals_test.dart` | 3 | Historical calculation aggregation | Adapt to food scan history aggregation |
| `persistence_test.dart` | 1 | State encoding / decoding | Ensure legacy data preservation passes |
| `scroll_keep_test.dart` | 1 | Scroll offset retention | Verify food scroll views |

---

## Reproducer Commands

To run targeted food verification:
```sh
export PATH="/home/amitdevx/.cache/eatinformed/flutter-sdk/bin:$PATH"
cd /home/amitdevx/Code/eatinformed/main
flutter test --no-pub --concurrency=1 \
  test/scanner_honesty_test.dart \
  test/food_onboarding_test.dart \
  test/additives_screen_test.dart \
  test/food_navigation_test.dart \
  test/legacy_session_startup_test.dart
```

To run individual triage test:
```sh
flutter test --no-pub test/home_test.dart
```
