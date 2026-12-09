#!/usr/bin/env bash
# Bottle provisioning unpacks DXMT itself only outside a signed app. In a signed app DXMT goes
# through cyder-graphics-update.rb (lock + idle proof) in the graphics-winemetal stage.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$ROOT/tests/assert.sh"
# shellcheck source=../scripts/cyder-common.sh
source "$ROOT/scripts/cyder-common.sh"

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
CALLS="$TMP/calls"
CYDER_SUPPORT="$TMP/support"
CYDER_RUNTIME_ROOT="$TMP/runtime"
CYDER_SCRIPTS="$TMP/no-scripts" # skips tar and golden settings
mkdir -p "$CYDER_SUPPORT" "$CYDER_SCRIPTS"
export CYDER_SUPPORT CYDER_RUNTIME_ROOT CYDER_SCRIPTS
unset CYDER_RESOURCES CYDER_APP

cyder_report_progress() { :; }
cyder_graphics_source_dir() { printf '%s\n' "$TMP/src"; }
cyder_install_graphics_payload() { printf 'payload %s\n' "$3" >>"$CALLS"; }
cyder_init_bottle() { mkdir -p "$2"; }
cyder_stop_prefix_wineserver() { :; }
cyder_verify_prefix_baseline_artifacts() { :; }
cyder_graphics_link_engine_and_winemetal() { printf 'winemetal resources=%s\n' "$(cyder_graphics_app_resources)" >>"$CALLS"; }

run_provision() {
  : >"$CALLS"
  cyder_provision_prefix_baseline /tmp/fake-wine /tmp/fake-engine "$TMP/prefix"
  cat "$CALLS"
}

# Signed app: CYDER_RESOURCES set.
cyder_graphics_app_resources() { printf '%s\n' "$TMP/Cyder.app/Contents/Resources"; }
signed="$(run_provision)"
assert_contains "$signed" "payload dxvk" "signed provision still unpacks DXVK beside wineboot"
assert_not_contains "$signed" "payload dxmt" "signed provision must leave DXMT to the locked updater"
assert_contains "$signed" "winemetal resources=$TMP/Cyder.app" "signed DXMT goes through graphics-winemetal"

# Development checkout: no app resources.
cyder_graphics_app_resources() { return 0; }
dev="$(run_provision)"
assert_contains "$dev" "payload dxvk" "development provision unpacks DXVK"
assert_contains "$dev" "payload dxmt" "development provision unpacks DXMT itself"

# A failed payload unpack fails provisioning even from a conditional caller (Repair, reset and
# bootstrap run it inside if/||, where set -e is off) and never reaches graphics-winemetal.
cyder_install_graphics_payload() { printf 'payload %s\n' "$3" >>"$CALLS"; [[ "$3" != "$FAIL_PAYLOAD" ]] || return 23; }
for signing in signed dev; do
  if [[ "$signing" == signed ]]; then
    cyder_graphics_app_resources() { printf '%s\n' "$TMP/Cyder.app/Contents/Resources"; }
    payloads="dxvk"
  else
    cyder_graphics_app_resources() { return 0; }
    payloads="dxvk dxmt"
  fi
  for FAIL_PAYLOAD in $payloads; do
    : >"$CALLS"; status=0
    if cyder_provision_prefix_baseline /tmp/fake-wine /tmp/fake-engine "$TMP/prefix" 2>/dev/null; then status=0; else status=$?; fi
    assert_eq "$status" "23" "$signing provision must fail when the $FAIL_PAYLOAD unpack fails"
    assert_not_contains "$(cat "$CALLS")" "winemetal" "$signing: a failed $FAIL_PAYLOAD unpack must stop before graphics-winemetal"
  done
done

echo "PASS test-cyder-provision-graphics"
