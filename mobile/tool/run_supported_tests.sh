#!/usr/bin/env bash
set -euo pipefail

# Verify every active food/scanner/startup test file is registered in tool/supported-tests.txt (EI-166).
registered=$(grep -v '^[[:space:]]*$' tool/supported-tests.txt | grep -v '^#')
while IFS= read -r file; do
  if [ ! -f "$file" ]; then
    echo "::error::Missing supported test file: $file"
    exit 1
  fi
done <<< "$registered"

for candidate in test/food_*_test.dart test/*scanner*_test.dart test/additives_*_test.dart test/startup_*_test.dart test/native_google_auth_test.dart; do
  [ -f "$candidate" ] || continue
  if ! grep -Fxq "$candidate" tool/supported-tests.txt; then
    echo "::error::Active test $candidate is missing from tool/supported-tests.txt"
    exit 1
  fi
done

# shellcheck disable=SC2086
flutter test --no-pub $registered
