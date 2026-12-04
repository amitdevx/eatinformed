#!/usr/bin/env bash
set -euo pipefail

MAX_LEGACY_WARNINGS=29
set +e
output=$(flutter analyze --no-pub lib 2>&1)
status=$?
set -e
printf '%s\n' "$output"

if grep -qE "^[[:space:]]*error •" <<< "$output"; then
  echo "::error::Flutter analyzer reported errors."
  exit 1
fi

warning_count=$(grep -cE "^[[:space:]]*warning •" <<< "$output" || true)
if [ "$warning_count" -gt "$MAX_LEGACY_WARNINGS" ]; then
  echo "::error::Analyzer warning count ($warning_count) exceeds baseline ($MAX_LEGACY_WARNINGS)."
  exit 1
fi

core_issues=$(grep -E "lib/(models/food_contracts|services/food_|services/native_google_auth|screens/(scanner_sheet|scan_history_screen|food_result_screen|additives_screen|onboarding_screen))\.dart" <<< "$output" || true)
if [ -n "$core_issues" ]; then
  echo "::error::Analyzer diagnostics found in core EatInformed files:"
  printf '%s\n' "$core_issues"
  exit 1
fi

if [ "$status" -ne 0 ] && ! grep -qE "^[[:space:]]*(warning|info) •" <<< "$output"; then
  exit "$status"
fi
echo "Analyzer gate passed ($warning_count legacy warnings <= $MAX_LEGACY_WARNINGS baseline, 0 core EatInformed diagnostics)."
