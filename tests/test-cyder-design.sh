#!/usr/bin/env bash
# The shared visual spec (scripts/cyder_design.swift): role text contrast in
# light and dark, the type scale and 4pt grid, and Reduce Motion.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TEST_DIR="$(mktemp -d /private/tmp/cyder-design.XXXXXX)"
trap 'rm -rf "$TEST_DIR"' EXIT
cp "$ROOT/tests/fixtures/cyder_design_harness.swift" "$TEST_DIR/main.swift"
swiftc -module-cache-path "$TEST_DIR/cache" "$ROOT/scripts/cyder_design.swift" "$TEST_DIR/main.swift" -o "$TEST_DIR/test"
"$TEST_DIR/test"
grep -q '"$SCRIPT_DIR/cyder_design.swift"' "$ROOT/scripts/create-cyder-app.sh" \
  || { echo "FAIL cyder_design.swift is not in the app's sources" >&2; exit 1; }
