#!/usr/bin/env bash
set -euo pipefail

assert() {
  "$@" || { echo "ASSERT failed: $*" >&2; exit 1; }
}

assert_eq() {
  local actual="$1"
  local expected="$2"
  local message="$3"

  if [[ "$actual" != "$expected" ]]; then
    echo "ASSERT_EQ failed: $message" >&2
    echo "  expected: $expected" >&2
    echo "  actual:   $actual" >&2
    exit 1
  fi
}

assert_contains() {
  local haystack="$1"
  local needle="$2"
  local message="$3"

  if [[ "$haystack" != *"$needle"* ]]; then
    echo "ASSERT_CONTAINS failed: $message" >&2
    echo "  missing: $needle" >&2
    exit 1
  fi
}

assert_not_contains() {
  local haystack="$1"
  local needle="$2"
  local message="$3"

  if [[ "$haystack" == *"$needle"* ]]; then
    echo "ASSERT_NOT_CONTAINS failed: $message" >&2
    echo "  unexpected: $needle" >&2
    exit 1
  fi
}

# The app sends its output to its own log, so a failed check in a Swift test
# program ends up there. Print it before the test folder is removed.
show_app_log() {
  local log
  while IFS= read -r log; do
    echo "--- end of $(basename "$log")" >&2
    tail -n 15 "$log" >&2
  done < <(find "$1/Logs" -type f -name '*.log' 2>/dev/null | sort | tail -n 2)
}
