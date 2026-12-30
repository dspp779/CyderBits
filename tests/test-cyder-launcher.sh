#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$ROOT/tests/assert.sh"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
export CYDER_RUNTIME_ROOT="$TMP/runtime"
FAKE="$TMP/game.exe"
touch "$FAKE"
output="$(bash "$ROOT/scripts/cyder_launcher.sh" "$FAKE" --dry-run 2>&1)"
assert_contains "$output" "bottles/shared" "dry-run should use the shared bottle"
assert_contains "$output" "game.exe" "dry-run should show exe path"

cache_scope="$(CYDER_MAPLESTORY_FILE_CACHE_PREFERENCE=1 bash -c \
  'source "$1/scripts/cyder-common.sh"; cyder_apply_maplestory_wz_cache "$2"; printf "%s|%s|%s\\n" "$CYDER_MAPLESTORY_FILE_CACHE" "$CYDER_MAPLESTORY_READAHEAD" "$CYDER_MAPLESTORY_FILE_CACHE_PREFERENCE"' \
  _ "$ROOT" "$TMP/MapleStory.exe")"
assert_eq "$cache_scope" "1|1|1" "MapleStory launches should enable the WZ cache and read-ahead by default"
cache_scope="$(CYDER_MAPLESTORY_FILE_CACHE_PREFERENCE=1 bash -c \
  'source "$1/scripts/cyder-common.sh"; cyder_apply_maplestory_wz_cache "$2"; printf "%s|%s\\n" "$CYDER_MAPLESTORY_FILE_CACHE" "$CYDER_MAPLESTORY_READAHEAD"' \
  _ "$ROOT" "$TMP/other-game.exe")"
assert_eq "$cache_scope" "0|0" "non-MapleStory launches must disable the WZ cache and read-ahead"
cache_scope="$(CYDER_MAPLESTORY_READAHEAD=1 CYDER_MAPLESTORY_FILE_CACHE_PREFERENCE=0 bash -c \
  'source "$1/scripts/cyder-common.sh"; cyder_apply_maplestory_wz_cache "$2"; printf "%s|%s\\n" "$CYDER_MAPLESTORY_FILE_CACHE" "$CYDER_MAPLESTORY_READAHEAD"' \
  _ "$ROOT" "$TMP/MapleStory.exe")"
assert_eq "$cache_scope" "0|0" "turning the WZ read optimization off must turn off both engine switches"
prefetch_scope() { # WZ_PREFERENCE PREFETCH_PREFERENCE EXE : the lazy position and prefetch switches
  CYDER_SUPPORT="$TMP/prefetch support" CYDER_MAPLESTORY_PREFETCH=/stale \
    CYDER_MAPLESTORY_FILE_CACHE_PREFERENCE="$1" CYDER_MAPLESTORY_PREFETCH_PREFERENCE="$2" bash -c \
    'source "$1/scripts/cyder-common.sh"; cyder_apply_maplestory_wz_cache "$2"; printf "%s|%s\n" "$CYDER_MAPLESTORY_LAZY_POSITION" "${CYDER_MAPLESTORY_PREFETCH-unset}"' \
    _ "$ROOT" "$TMP/$3"
}
assert_eq "$(prefetch_scope 1 1 MapleStory.exe)" "1|$TMP/prefetch support/maplestory-wz-prefetch.list" \
  "the first-hit prefetch should keep its list in the support folder"
assert_eq "$(prefetch_scope 1 "" MapleStory.exe)" "1|unset" "the WZ read optimization should not turn the prefetch on"
assert_eq "$(prefetch_scope 0 1 MapleStory.exe)" "0|unset" "the prefetch needs the WZ read optimization"
assert_eq "$(prefetch_scope 1 1 other-game.exe)" "0|unset" "other games must not get lazy positions or prefetch"
for saved in '{}:0' '{"maplestoryWZPrefetch":true}:1' '{"maplestoryWZPrefetch":false}:0'; do
  mkdir -p "$TMP/prefetch-support"; printf '%s\n' "${saved%:*}" >"$TMP/prefetch-support/settings.json"
  assert_eq "$(CYDER_SUPPORT="$TMP/prefetch-support" bash -c 'source "$1/scripts/cyder-common.sh"; cyder_init_paths "$1"
    cyder_load_saved_settings; printf %s "$CYDER_MAPLESTORY_PREFETCH_PREFERENCE"' _ "$ROOT")" "${saved##*:}" \
    "saved prefetch preference ${saved%:*}"
done
for key in CYDER_MAPLESTORY_LAZY_POSITION CYDER_MAPLESTORY_PREFETCH; do
  assert_contains "$(<"$ROOT/scripts/cyder-common.sh")" "|$key" "per-game environments must not override $key"
done
mkdir -p "$TMP/cache-support"
printf '{"graphicsBackend":"default","maplestoryWZCache":false}\n' >"$TMP/cache-support/settings.json"
cache_scope="$(CYDER_SUPPORT="$TMP/cache-support" bash -c \
  'source "$1/scripts/cyder-common.sh"; cyder_init_paths "$1"; cyder_load_saved_settings; cyder_apply_maplestory_wz_cache "$2"; printf "%s|%s\\n" "$CYDER_MAPLESTORY_FILE_CACHE" "$CYDER_MAPLESTORY_READAHEAD"' \
  _ "$ROOT" "$TMP/MapleStory.exe")"
assert_eq "$cache_scope" "0|0" "saved preference should disable the MapleStory WZ read optimization"
set +e
launch_out="$(bash "$ROOT/scripts/cyder_launcher.sh" --launch-exe /nonexistent/missing.exe 2>&1)"
launch_status=$?
set -e
assert_eq "$launch_status" 1 "launch-exe with missing file should fail"
assert_contains "$launch_out" "Missing or invalid .exe" "launch-exe should reach launch handler"

set +e
diagnostic_out="$(CYDER_DIAGNOSTIC_SESSION_ID=test-session \
  bash "$ROOT/scripts/cyder_launcher.sh" --launch-exe /nonexistent/missing.exe 2>&1)"
diagnostic_status=$?
set -e
assert_eq "$diagnostic_status" 1 "diagnostic launch should preserve the original exit status"
assert_contains "$diagnostic_out" "stage=exe-validation" "diagnostic output should identify the failing stage"
assert_contains "$diagnostic_out" "elapsed_ms=" "diagnostic stage events should include elapsed_ms"
assert_contains "$diagnostic_out" "event=exit" "explicit nonzero exits should be recorded"

touch "$TMP/not-ready.exe"
set +e
not_ready_out="$(CYDER_SUPPORT="$TMP/not-ready-support" bash "$ROOT/scripts/cyder_launcher.sh" --launch-exe "$TMP/not-ready.exe" 2>&1)"
not_ready_status=$?
set -e
assert_eq "$not_ready_status" "2" "launch-exe must not create a missing environment"
assert_contains "$not_ready_out" "open Cyder.app" "launch-exe should direct the user to manual setup"

touch "$TMP/sample.msi"
set +e
msi_launch_out="$(bash "$ROOT/scripts/cyder_launcher.sh" --launch-msi /nonexistent/missing.msi 2>&1)"
msi_launch_status=$?
set -e
assert_eq "$msi_launch_status" 1 "launch-msi with missing file should fail"
assert_contains "$msi_launch_out" "Missing or invalid .msi" "launch-msi should reach launch handler"

set +e
msi_not_ready_out="$(CYDER_SUPPORT="$TMP/not-ready-support" bash "$ROOT/scripts/cyder_launcher.sh" --launch-msi "$TMP/sample.msi" 2>&1)"
msi_not_ready_status=$?
set -e
assert_eq "$msi_not_ready_status" "2" "launch-msi must not create a missing environment"
assert_contains "$msi_not_ready_out" "open Cyder.app" "launch-msi should direct the user to manual setup"

# Cyder.app settings opens can still upgrade the runtime graphics payload
# explicitly. The launch-only path above must not implicitly use this operation.
set +e
graphics_out="$(
  env -u CYDER_RESOURCES -u CYDER_APP \
    CYDER_OGOM="$TMP" \
    CYDER_GRAPHICS_SRC="$TMP/missing-graphics" \
    bash "$ROOT/scripts/cyder_launcher.sh" --ensure-graphics-only 2>&1
)"
graphics_status=$?
set -e
assert_eq "$graphics_status" "1" "ensure-graphics-only should report missing bundled payloads"
assert_contains "$graphics_out" "Missing bundled graphics payloads" \
  "ensure-graphics-only should invoke the graphics payload installer"

missing_dxvk="$(
  bash -c 'source "$1/scripts/cyder-common.sh"; cyder_apply_graphics_preference dxvk "$2"; printf "%s|%s\n" "$CYDER_GRAPHICS_PREFERENCE" "${CYDER_GRAPHICS_BACKEND:-default}"' \
    _ "$ROOT" "$TMP/missing-engine" 2>&1
)"
assert_contains "$missing_dxvk" "default|default" \
  "missing DXVK payload should fall back to the default graphics backend"

mkdir -p "$TMP/bin" "$TMP/runtime/Engines/wine-x86_64/bin" \
  "$TMP/support/bottles/shared" "$TMP/support/bottles/profile-stop-test"
cat >"$TMP/bin/arch" <<'SH'
#!/usr/bin/env bash
[[ "${1:-}" == -x86_64 ]] && shift
exec "$@"
SH
cat >"$TMP/runtime/Engines/wine-x86_64/bin/wineserver" <<'SH'
#!/usr/bin/env bash
printf '%s|%s\n' "${WINEPREFIX:-}" "$*" >>"${CYDER_TEST_STOP_LOG:-/dev/null}"
if [[ "${CYDER_TEST_STOP_FAIL:-0}" == 1 ]]; then
  exit 1
fi
SH
chmod +x "$TMP/bin/arch" "$TMP/runtime/Engines/wine-x86_64/bin/wineserver"
CYDER_TEST_STOP_LOG="$TMP/stop.log" CYDER_SUPPORT="$TMP/support" PATH="$TMP/bin:$PATH" \
  bash "$ROOT/scripts/cyder_launcher.sh" --stop-all >/dev/null 2>&1
stop_output="$(cat "$TMP/stop.log")"
assert_contains "$stop_output" "$TMP/support/bottles/shared|-k" "stop-all should kill the shared-bottle wineserver"
assert_contains "$stop_output" "$TMP/support/bottles/profile-stop-test|-k" \
  "stop-all should include per-game bottles"

set +e
CYDER_SUPPORT="$TMP/support" bash "$ROOT/scripts/cyder_launcher.sh" --has-running-exes >/dev/null 2>&1
running_status=$?
set -e
assert_eq "$running_status" "1" "inactive shared prefix should report no running EXEs"

# Routine health checks must trust the bundled/installed version files and
# must not stream-decompress the engine archive merely to rediscover a version.
cat >"$TMP/runtime/Engines/wine-x86_64/bin/wine" <<'SH'
#!/usr/bin/env bash
if [[ -n "${CYDER_TEST_TASKMGR_LOG:-}" ]]; then
  printf '%s|%s|%s|%s\n' "${WINEPREFIX:-}" "$*" "${WINEMSYNC:-}" "${WINEESYNC:-}" >>"$CYDER_TEST_TASKMGR_LOG"
fi
exit 0
SH
chmod +x "$TMP/runtime/Engines/wine-x86_64/bin/wine"
mkdir -p "$TMP/support/bottles/shared/drive_c/windows/system32"
: >"$TMP/support/bottles/shared/.cyder-bootstrap-v1"
: >"$TMP/support/bottles/shared/system.reg"
: >"$TMP/support/bottles/shared/user.reg"
: >"$TMP/support/bottles/shared/drive_c/windows/system32/kernel32.dll"
printf 'this is intentionally not an engine archive\n' >"$TMP/must-not-read.tar.xz"
CYDER_RUNTIME_ROOT="$TMP/runtime" CYDER_SUPPORT="$TMP/support" \
CYDER_TEST_STOP_LOG="$TMP/health-stop.log" PATH="$TMP/bin:$PATH" \
  bash "$ROOT/scripts/cyder_launcher.sh" --engine-src "$TMP/must-not-read.tar.xz" --health-check >/dev/null 2>&1

# The ShellExecute-compatible path is opt-in for A/B testing.  The default
# remains direct wine because start.exe does not guarantee macOS activation.
mkdir -p "$TMP/fake-bin" "$TMP/run-support"
touch "$TMP/foreground-test.exe"
cat >"$TMP/fake-bin/arch" <<'SH'
#!/usr/bin/env bash
[[ "${1:-}" == "-x86_64" ]] && shift
exec "$@"
SH
cat >"$TMP/fake-bin/wine" <<'SH'
#!/usr/bin/env bash
printf '%s\n' "$*" >"$CYDER_TEST_ARGS"
if [[ -n "${CYDER_TEST_ENV_LOG:-}" ]]; then
  printf '%s|%s|%s\n' "${WINEMSYNC:-}" "${WINEESYNC:-}" "${WINEDLLOVERRIDES-unset}" >"$CYDER_TEST_ENV_LOG"
fi
SH
chmod +x "$TMP/fake-bin/arch" "$TMP/fake-bin/wine"
run_wine_args() {
  local mode="${1:-}" output="$TMP/run-args"
  CYDER_SUPPORT="$TMP/run-support" \
  CYDER_SCRIPTS="$ROOT/scripts" \
  CYDER_TEST_ARGS="$output" \
  CYDER_CAPTURE_WINE_LOG=1 \
  CYDER_WINE_START_MODE="$mode" \
  PATH="$TMP/fake-bin:$PATH" \
    bash -c 'source "$1/scripts/cyder-common.sh"; cyder_init_paths "$1"; cyder_run_wine_exe "$2/wine" "$3"' \
      _ "$ROOT" "$TMP/fake-bin" "$TMP/foreground-test.exe"
  cat "$output"
}
assert_eq "$(run_wine_args direct)" "$TMP/foreground-test.exe" \
  "direct mode should invoke wine with the EXE only"
assert_eq "$(run_wine_args start)" "start /wait /unix $TMP/foreground-test.exe" \
  "start mode should invoke start /wait /unix"
assert test -L "$TMP/run-support/Logs/last-launch.log"
assert_contains "$(cat "$TMP/run-support/Logs/last-launch.log")" "Command:" \
  "captured launches should include an explicit Command header"
assert_contains "$(cat "$TMP/run-support/Logs/last-launch.log")" "Running command:" \
  "captured launches should include a CrossOver-style Running command header"
assert_contains "$(cat "$TMP/run-support/Logs/last-launch.log")" "MSync:" \
  "captured launches should record MSync state"
assert_contains "$(cat "$TMP/run-support/Logs/last-launch.log")" "DXVK frame rate:" \
  "captured launches should record DXVK frame rate"
assert_contains "$(cat "$TMP/run-support/Logs/last-launch.log")" "DXVK HUD:" \
  "captured launches should record DXVK HUD"
assert_contains "$(cat "$TMP/run-support/Logs/last-launch.log")" "DXVK_FRAME_RATE=" \
  "captured launches should include DXVK_FRAME_RATE in the effective env block"
assert_contains "$(cat "$TMP/run-support/Logs/last-launch.log")" "DXVK_HUD=" \
  "captured launches should include DXVK_HUD in the effective env block"
assert_contains "$(cat "$TMP/run-support/Logs/last-launch.log")" "Wine diagnostics: quiet" \
  "captured launches should record the default quiet diagnostics profile"
assert_contains "$(cat "$TMP/run-support/Logs/last-launch.log")" \
  "WINEDEBUG=-all,err+module" \
  "captured quiet launches should not enable Wine tracing"
assert_contains "$(cat "$TMP/run-support/Logs/last-launch.log")" "Engine version:" \
  "captured launches should record the actual engine identity"
assert_eq "$(readlink "$TMP/run-support/Logs/last-launch.log")" "sessions/last-wine-launch.log" \
  "last-launch should point to the single retained Wine session"
launch_log_count="$(find "$TMP/run-support/Logs/sessions" -maxdepth 1 -type f -name 'last-wine-launch.log' | wc -l | tr -d ' ')"
if [[ "$launch_log_count" -ne 1 ]]; then
  echo "ASSERT failed: Wine diagnostics should retain one launch session log" >&2
  exit 1
fi

# Normal launches discard Wine stdout/stderr and do not create persistent
# launch logs. Diagnostic capture remains an explicit opt-in.
CYDER_SUPPORT="$TMP/no-log-support" \
CYDER_SCRIPTS="$ROOT/scripts" \
CYDER_TEST_ARGS="$TMP/no-log-args" \
PATH="$TMP/fake-bin:$PATH" \
  bash -c 'source "$1/scripts/cyder-common.sh"; cyder_init_paths "$1"; cyder_run_wine_exe "$2/wine" "$3"' \
    _ "$ROOT" "$TMP/fake-bin" "$TMP/foreground-test.exe"
assert test ! -e "$TMP/no-log-support/Logs/last-launch.log"
assert test ! -e "$TMP/no-log-support/Logs"

# Non-quiet diagnostics should imply capture even without the legacy capture flag.
CYDER_SUPPORT="$TMP/errors-log-support" \
CYDER_SCRIPTS="$ROOT/scripts" \
CYDER_TEST_ARGS="$TMP/errors-log-args" \
CYDER_WINE_DIAGNOSTICS=errors \
PATH="$TMP/fake-bin:$PATH" \
  bash -c 'source "$1/scripts/cyder-common.sh"; cyder_init_paths "$1"; cyder_run_wine_exe "$2/wine" "$3"' \
    _ "$ROOT" "$TMP/fake-bin" "$TMP/foreground-test.exe"
assert test -L "$TMP/errors-log-support/Logs/last-launch.log"
assert_contains "$(cat "$TMP/errors-log-support/Logs/last-launch.log")" \
  "WINEDEBUG=-all,err+all,+timestamp,+pid,+tid" \
  "errors diagnostics should enable the bounded Wine error profile"

# The sync profile is the freeze-diagnosis preset: errors plus wait tracing.
CYDER_SUPPORT="$TMP/sync-log-support" \
CYDER_SCRIPTS="$ROOT/scripts" \
CYDER_TEST_ARGS="$TMP/sync-log-args" \
CYDER_WINE_DIAGNOSTICS=sync \
PATH="$TMP/fake-bin:$PATH" \
  bash -c 'source "$1/scripts/cyder-common.sh"; cyder_init_paths "$1"; cyder_run_wine_exe "$2/wine" "$3"' \
    _ "$ROOT" "$TMP/fake-bin" "$TMP/foreground-test.exe"
assert test -L "$TMP/sync-log-support/Logs/last-launch.log"
assert_contains "$(cat "$TMP/sync-log-support/Logs/last-launch.log")" \
  "WINEDEBUG=-all,err+all,+timestamp,+pid,+tid,+sync" \
  "sync diagnostics should enable wait tracing for freeze diagnosis"

# Full stack tracing remains dedicated to exception and unwind diagnosis.
CYDER_SUPPORT="$TMP/unwind-log-support" \
CYDER_SCRIPTS="$ROOT/scripts" \
CYDER_TEST_ARGS="$TMP/unwind-log-args" \
CYDER_WINE_DIAGNOSTICS=unwind \
PATH="$TMP/fake-bin:$PATH" \
  bash -c 'source "$1/scripts/cyder-common.sh"; cyder_init_paths "$1"; cyder_run_wine_exe "$2/wine" "$3"' \
    _ "$ROOT" "$TMP/fake-bin" "$TMP/foreground-test.exe"
assert_contains "$(cat "$TMP/unwind-log-support/Logs/last-launch.log")" \
  "WINEDEBUG=-all,+timestamp,+pid,+tid,+seh,+unwind" \
  "unwind diagnostics should match the settings UI profile"

# Sync modes are mutually exclusive, and normal Cyder launches must not add
# global DLL overrides now that those settings live in the prefix registry.
CYDER_SUPPORT="$TMP/run-support" \
CYDER_SCRIPTS="$ROOT/scripts" \
CYDER_TEST_ARGS="$TMP/esync-args" \
CYDER_TEST_ENV_LOG="$TMP/esync-env" \
CYDER_CAPTURE_WINE_LOG=1 \
CYDER_MSYNC=0 CYDER_ESYNC=1 \
PATH="$TMP/fake-bin:$PATH" \
  bash -c 'source "$1/scripts/cyder-common.sh"; cyder_init_paths "$1"; cyder_run_wine_exe "$2/wine" "$3"' \
    _ "$ROOT" "$TMP/fake-bin" "$TMP/foreground-test.exe"
assert_eq "$(cat "$TMP/esync-env")" "|1|unset" \
  "ESync launch should not enable MSync or inject DLL overrides"

CYDER_SUPPORT="$TMP/run-support" \
CYDER_SCRIPTS="$ROOT/scripts" \
CYDER_TEST_ARGS="$TMP/msync-args" \
CYDER_TEST_ENV_LOG="$TMP/msync-env" \
CYDER_MSYNC=1 CYDER_ESYNC=1 \
PATH="$TMP/fake-bin:$PATH" \
  bash -c 'source "$1/scripts/cyder-common.sh"; cyder_init_paths "$1"; cyder_run_wine_exe "$2/wine" "$3"' \
    _ "$ROOT" "$TMP/fake-bin" "$TMP/foreground-test.exe"
assert_eq "$(cat "$TMP/msync-env")" "1||unset" \
  "MSync should take precedence if both values are supplied externally"

# Native Cyder uses detached mode: the shell worker records the actual Wine
# PID and returns while the Wine process continues independently.
cat >"$TMP/fake-bin/wine-detached" <<'SH'
#!/usr/bin/env bash
printf '%s\n' "$*" >"$CYDER_TEST_ARGS"
exec sleep 10
SH
chmod +x "$TMP/fake-bin/wine-detached"
detach_pid_file="$TMP/detached.pid"
CYDER_SUPPORT="$TMP/run-support" \
CYDER_SCRIPTS="$ROOT/scripts" \
CYDER_TEST_ARGS="$TMP/detached-args" \
CYDER_WINE_DETACH=1 \
CYDER_WINE_PID_FILE="$detach_pid_file" \
PATH="$TMP/fake-bin:$PATH" \
  bash -c 'source "$1/scripts/cyder-common.sh"; cyder_init_paths "$1"; cyder_run_wine_exe "$2/wine-detached" "$3"' \
    _ "$ROOT" "$TMP/fake-bin" "$TMP/foreground-test.exe"
assert test -f "$detach_pid_file"
detached_pid="$(cat "$detach_pid_file")"
if ! kill -0 "$detached_pid" 2>/dev/null; then
  echo "ASSERT failed: detached Wine process should survive the shell worker" >&2
  exit 1
fi
kill "$detached_pid" 2>/dev/null || true
wait "$detached_pid" 2>/dev/null || true

# The detached supervisor must reap Wine and atomically publish its exact
# eight-bit POSIX wait status without relying on last-launch.log parsing.
cat >"$TMP/fake-bin/wine-exit-53" <<'SH'
#!/usr/bin/env bash
exit 53
SH
chmod +x "$TMP/fake-bin/wine-exit-53"
detach_result_file="$TMP/detached.result"
CYDER_SUPPORT="$TMP/result-support" \
CYDER_SCRIPTS="$ROOT/scripts" \
CYDER_WINE_DETACH=1 \
CYDER_WINE_PID_FILE="$TMP/result.pid" \
CYDER_WINE_RESULT_FILE="$detach_result_file" \
PATH="$TMP/fake-bin:$PATH" \
  bash -c 'source "$1/scripts/cyder-common.sh"; cyder_init_paths "$1"; cyder_run_wine_exe "$2/wine-exit-53" "$3"' \
    _ "$ROOT" "$TMP/fake-bin" "$TMP/foreground-test.exe"
for _ in {1..50}; do
  [[ -f "$detach_result_file" ]] && break
  sleep 0.1
done
assert test -f "$detach_result_file"
assert_contains "$(cat "$detach_result_file")" "schema=1" \
  "detached result sidecars should be versioned"
assert_contains "$(cat "$detach_result_file")" "exit_status=53" \
  "detached result sidecars should preserve Wine's wait status"

cat >"$TMP/fake-bin/wine-activates" <<'SH'
#!/usr/bin/env bash
sleep 0.2
exit 0
SH
chmod +x "$TMP/fake-bin/wine-activates"
mkdir -p "$TMP/fake-bin/activated"
cp "$TMP/fake-bin/wine-activates" "$TMP/fake-bin/activated/wine"
cp /usr/bin/true "$TMP/fake-bin/activated/wineserver"
activated_result="$TMP/activated.result"
activated_marker="$TMP/activated.marker"
activated_lifecycle="$TMP/activated.lifecycle"
CYDER_SUPPORT="$TMP/activated-support" \
CYDER_SCRIPTS="$ROOT/scripts" \
CYDER_WINE_DETACH=1 \
CYDER_WINE_PID_FILE="$TMP/activated.pid" \
CYDER_WINE_RESULT_FILE="$activated_result" \
CYDER_WINE_ACTIVATED_FILE="$activated_marker" \
CYDER_WINE_LIFECYCLE_FILE="$activated_lifecycle" \
PATH="$TMP/fake-bin:$PATH" \
  bash -c 'source "$1/scripts/cyder-common.sh"; cyder_init_paths "$1"; cyder_run_wine_exe "$2/activated/wine" "$3"' \
    _ "$ROOT" "$TMP/fake-bin" "$TMP/foreground-test.exe"
: >"$activated_marker"
for _ in {1..30}; do
  [[ ! -e "$activated_marker" ]] && break
  sleep 0.1
done
assert test ! -e "$activated_result"
assert test ! -e "$activated_marker"
for _ in {1..30}; do
  grep -q '^state=stopped$' "$activated_lifecycle" 2>/dev/null && break
  sleep 0.1
done
assert_contains "$(cat "$activated_lifecycle")" "state=stopped" \
  "activated launches must publish bottle completion after wineserver wait"

# Per-game profile routing provisions a fresh bottle for the installed engine.
profile_support="$TMP/profile-support"
mkdir -p "$TMP/runtime/Engines/wine-x86_64/bin" "$TMP/profile-scripts"
cat >"$TMP/runtime/Engines/wine-x86_64/bin/wine" <<'SH'
#!/usr/bin/env bash
if [[ "${1:-}" == --version ]]; then
  printf 'wine-9.0\n'
elif [[ "${1:-}" == wineboot ]]; then
  mkdir -p "$WINEPREFIX/drive_c/windows/system32"
  : >"$WINEPREFIX/system.reg"
  : >"$WINEPREFIX/user.reg"
  : >"$WINEPREFIX/drive_c/windows/system32/kernel32.dll"
elif [[ ( "${1:-}" == taskmgr || "${1:-}" == taskkill ) && -n "${CYDER_TEST_TASKMGR_LOG:-}" ]]; then
  printf '%s|%s|%s|%s\n' "${WINEPREFIX:-}" "$*" "${WINEMSYNC:-}" "${WINEESYNC:-}" >>"$CYDER_TEST_TASKMGR_LOG"
  if [[ "${1:-}" == taskkill && -n "${CYDER_TEST_TASKKILL_STATUS:-}" ]]; then exit "$CYDER_TEST_TASKKILL_STATUS"; fi
fi
SH
chmod +x "$TMP/runtime/Engines/wine-x86_64/bin/wine"
cat >"$TMP/profile-scripts/install-wine-mono.sh" <<'SH'
#!/usr/bin/env bash
[[ "${1:-}" == "--download-only" ]] && exit 0
: >"$WINEPREFIX/.cyder-mono-10.4.1"
SH
cat >"$TMP/profile-scripts/install-wine-gecko.sh" <<'SH'
#!/usr/bin/env bash
[[ "${1:-}" == "--download-only" ]] && exit 0
: >"$WINEPREFIX/.cyder-gecko-2.47.4"
SH
cat >"$TMP/profile-scripts/cyder-apply-golden-settings.sh" <<'SH'
#!/usr/bin/env bash
: >"$WINEPREFIX/.cyder-golden-baseline-v2"
SH
cat >"$TMP/profile-scripts/install-dxvk-prefix.sh" <<'SH'
#!/usr/bin/env bash
: >"$WINEPREFIX/.cyder-dxvk-copied"
SH
cp "$ROOT/scripts/cyder-profile.sh" "$TMP/profile-scripts/"
cat >"$TMP/profile-scripts/resolve-wine-locale.sh" <<'SH'
#!/usr/bin/env bash
printf 'zh_TW.UTF-8\n'
SH
chmod +x "$TMP/profile-scripts/"*
profile_exe="$TMP/profile game.exe"
touch "$profile_exe"
profile_bottle="$(CYDER_SUPPORT="$profile_support" CYDER_SCRIPTS="$TMP/profile-scripts" \
  CYDER_ENGINE_VERSION_LABEL=test-engine PATH="$TMP/bin:$PATH" \
  bash "$ROOT/scripts/cyder_launcher.sh" --profile-create "$profile_exe" golden)"
assert test -d "$profile_bottle"
assert test -f "$profile_bottle/.cyder-golden-baseline-v2"
assert test ! -e "$profile_bottle/.cyder-dxvk-copied"
resolved_bottle="$(CYDER_SUPPORT="$profile_support" CYDER_SCRIPTS="$TMP/profile-scripts" \
  CYDER_ENGINE_VERSION_LABEL=test-engine PATH="$TMP/bin:$PATH" \
  bash "$ROOT/scripts/cyder_launcher.sh" --profile-resolve "$profile_exe")"
assert_eq "$resolved_bottle" "$profile_bottle" "profile resolve should return created bottle"
metadata_path="$(find "$profile_support/profiles" -name profile.json -print -quit)"
profile_exe_canonical="$(cd "$(dirname "$profile_exe")" && printf '%s/%s' "$(pwd -P)" "$(basename "$profile_exe")")"
assert_eq "$(/usr/bin/plutil -extract sourcePath raw -o - "$metadata_path")" "$profile_exe_canonical" \
  "profile metadata should use full EXE path"
assert_eq "$(/usr/bin/plutil -extract baseTemplate raw -o - "$metadata_path")" "golden" \
  "profile metadata should record golden baseline"
if CYDER_SUPPORT="$profile_support" bash "$ROOT/scripts/cyder_launcher.sh" \
  --profile-resolve "$profile_exe" --dry-run >/dev/null 2>&1; then
  echo "profile and dry-run actions unexpectedly combined" >&2
  exit 1
fi

# Idempotent create resolves the existing bottle without requiring templates.
same_bottle="$(CYDER_SUPPORT="$profile_support" CYDER_SCRIPTS="$TMP/profile-scripts" \
  CYDER_ENGINE_VERSION_LABEL=other-engine PATH="$TMP/bin:$PATH" \
  bash "$ROOT/scripts/cyder_launcher.sh" --profile-create "$profile_exe" golden)"
assert_eq "$same_bottle" "$profile_bottle" "repeat profile-create should resolve existing bottle"

mkdir -p "$profile_support/bottles/shared/drive_c/windows/system32"
: >"$profile_support/bottles/shared/.cyder-bootstrap-v1"
: >"$profile_support/bottles/shared/system.reg"
: >"$profile_support/bottles/shared/.cyder-golden-baseline-v2"
launcher_text="$(<"$ROOT/scripts/cyder_launcher.sh")"
assert_not_contains "$launcher_text" "--templates-ready" \
  "launcher should no longer expose the removed templates-ready probe"

# Native bridge session API validates bottle scope and supports reservation
# lifecycle through the same session registry used by Wine launches.
session_prefix="$profile_support/bottles/session"
mkdir -p "$session_prefix"
session_result="$TMP/session-result.plist"
session_file="$(CYDER_SUPPORT="$profile_support" CYDER_RESULT_FILE="$session_result" \
  bash "$ROOT/scripts/cyder_launcher.sh" --session-acquire "$session_prefix" "$$" 1 0 normal)"
assert test -f "$session_file"
assert_eq "$(/usr/bin/plutil -extract sessionFile raw -o - "$session_result")" "$session_file" \
  "session acquire should publish an absolute machine-readable result"
updated="$(CYDER_SUPPORT="$profile_support" \
  bash "$ROOT/scripts/cyder_launcher.sh" --session-update "$session_prefix" "$session_file" "$$" 2>&1)"
assert_eq "$updated" "" "session update should not emit output"
CYDER_SUPPORT="$profile_support" \
  bash "$ROOT/scripts/cyder_launcher.sh" --session-release "$session_prefix" "$session_file"
assert test ! -e "$session_file"
if CYDER_SUPPORT="$profile_support" \
  bash "$ROOT/scripts/cyder_launcher.sh" --session-acquire "$profile_support" "$$" 0 0 normal >/dev/null 2>&1; then
  echo "out-of-scope session prefix unexpectedly accepted" >&2
  exit 1
fi
if CYDER_SUPPORT="$profile_support" \
  bash "$ROOT/scripts/cyder_launcher.sh" --session-acquire "$session_prefix" "$$" 1 1 normal >/dev/null 2>&1; then
  echo "dual sync session unexpectedly accepted" >&2
  exit 1
fi

# The native status item consumes one plist that covers shared and profile
# bottles. A live reservation counts as active even before wineserver starts.
status_session="$(CYDER_SUPPORT="$profile_support" \
  bash "$ROOT/scripts/cyder_launcher.sh" --session-acquire "$session_prefix" "$$" 0 0 normal)"
sessions_plist="$TMP/active-sessions.plist"
CYDER_SUPPORT="$profile_support" CYDER_RESULT_FILE="$sessions_plist" \
  bash "$ROOT/scripts/cyder_launcher.sh" --list-sessions >"$TMP/active-sessions.stdout"
assert_eq "$(/usr/bin/plutil -extract bottles.0.prefix raw -o - "$sessions_plist")" \
  "$(cd "$session_prefix" && pwd -P)" "session list should include a live profile bottle"
assert_eq "$(/usr/bin/plutil -extract bottles.0.state raw -o - "$sessions_plist")" \
  "running" "live primary session should report running"
assert_eq "$(/usr/bin/plutil -extract bottles.0.sessions.0.pid raw -o - "$sessions_plist")" \
  "$$" "session list should publish the primary PID"
CYDER_SUPPORT="$profile_support" \
  bash "$ROOT/scripts/cyder_launcher.sh" --session-release "$session_prefix" "$status_session"
empty_plist="$TMP/empty-sessions.plist"
CYDER_SUPPORT="$profile_support" CYDER_RESULT_FILE="$empty_plist" \
  bash "$ROOT/scripts/cyder_launcher.sh" --list-sessions >/dev/null
assert_eq "$(/usr/bin/plutil -extract bottles raw -o - "$empty_plist")" "0" \
  "empty session list should remain a valid plist array"

# Prefix actions reject paths outside the managed bottle store. Task Manager
# detaches immediately, while stop-prefix preserves wineserver failures.
taskmgr_log="$TMP/taskmgr.log"
taskmgr_session="$(CYDER_SUPPORT="$profile_support" \
  bash "$ROOT/scripts/cyder_launcher.sh" --session-acquire "$session_prefix" "$$" 1 0 normal)"
CYDER_SUPPORT="$profile_support" CYDER_TEST_TASKMGR_LOG="$taskmgr_log" \
  bash "$ROOT/scripts/cyder_launcher.sh" --taskmgr-prefix "$session_prefix"
for _ in {1..100}; do [[ -s "$taskmgr_log" ]] && break; sleep 0.01; done
assert_contains "$(cat "$taskmgr_log")" "$session_prefix|taskmgr" \
  "task manager should target the selected bottle"
assert_contains "$(cat "$taskmgr_log")" "$session_prefix|taskmgr|1|" \
  "task manager should inherit the active bottle MSync protocol"
# 結束: ask a program in a running bottle to close (taskkill without /f).
close_log="$TMP/close-program.log"
CYDER_SUPPORT="$profile_support" CYDER_TEST_TASKMGR_LOG="$close_log" \
  bash "$ROOT/scripts/cyder_launcher.sh" --close-program-prefix "$session_prefix" "Game (x64).exe"
assert_contains "$(cat "$close_log")" "$session_prefix|taskkill /im Game (x64).exe|1|" \
  "close-program should run taskkill without /f in the bottle with its sync protocol"
assert_not_contains "$(cat "$close_log")" " /f" "close-program must never force"
CYDER_SUPPORT="$profile_support" CYDER_TEST_TASKMGR_LOG="$close_log" CYDER_TEST_TASKKILL_STATUS=128 \
  bash "$ROOT/scripts/cyder_launcher.sh" --close-program-prefix "$session_prefix" "gone.exe" \
  || { echo "taskkill finding no window (128) must not fail close-program" >&2; exit 1; }
if CYDER_SUPPORT="$profile_support" CYDER_TEST_TASKMGR_LOG="$close_log" \
  bash "$ROOT/scripts/cyder_launcher.sh" --close-program-prefix "$session_prefix" "game.exe /f" >/dev/null 2>&1; then
  echo "close-program accepted an image with arguments" >&2
  exit 1
fi
CYDER_SUPPORT="$profile_support" \
  bash "$ROOT/scripts/cyder_launcher.sh" --session-release "$session_prefix" "$taskmgr_session"
: >"$close_log"
close_status=0
CYDER_SUPPORT="$profile_support" CYDER_TEST_TASKMGR_LOG="$close_log" \
  bash "$ROOT/scripts/cyder_launcher.sh" --close-program-prefix "$session_prefix" "game.exe" >/dev/null 2>&1 || close_status=$?
assert_eq "$close_status" "3" "close-program must not start Wine in a bottle that is not running"
assert_eq "$(cat "$close_log")" "" "no Wine client runs for a stopped bottle"
prefix_stop_log="$TMP/prefix-stop.log"
CYDER_SUPPORT="$profile_support" CYDER_TEST_STOP_LOG="$prefix_stop_log" PATH="$TMP/bin:$PATH" \
  bash "$ROOT/scripts/cyder_launcher.sh" --stop-prefix "$session_prefix"
assert_contains "$(cat "$prefix_stop_log")" "$session_prefix|-k" \
  "stop-prefix should terminate the selected bottle"
if CYDER_SUPPORT="$profile_support" CYDER_TEST_STOP_LOG="$prefix_stop_log" \
  CYDER_TEST_STOP_FAIL=1 PATH="$TMP/bin:$PATH" \
  bash "$ROOT/scripts/cyder_launcher.sh" --stop-prefix "$session_prefix" >/dev/null 2>&1; then
  echo "failed wineserver stop unexpectedly reported success" >&2
  exit 1
fi
if CYDER_SUPPORT="$profile_support" \
  bash "$ROOT/scripts/cyder_launcher.sh" --taskmgr-prefix "$TMP" >/dev/null 2>&1; then
  echo "out-of-scope task manager prefix unexpectedly accepted" >&2
  exit 1
fi

mkdir -p "$profile_support/bottles/settings-target" "$profile_support/bottles/settings-other/.cyder-runtime/sessions"
printf 'pid=%s\nsync=msync=0;esync=0;power=normal\nmode=normal\n' "$$" >"$profile_support/bottles/settings-other/.cyder-runtime/sessions/live.session"
CYDER_SUPPORT="$profile_support" CYDER_SCRIPTS="$TMP/empty-scripts" \
  CYDER_TEST_STOP_LOG="$TMP/active-settings-stop.log" PATH="$TMP/bin:$PATH" \
  bash "$ROOT/scripts/cyder_launcher.sh" --apply-settings-prefix "$profile_support/bottles/settings-other"
settings_stop_log="$TMP/settings-stop.log"
: >"$settings_stop_log"
settings_target_real="$(cd "$profile_support/bottles/settings-target" && pwd -P)"
CYDER_SUPPORT="$profile_support" CYDER_SCRIPTS="$TMP/empty-scripts" CYDER_TEST_STOP_LOG="$settings_stop_log" PATH="$TMP/bin:$PATH" \
  bash "$ROOT/scripts/cyder_launcher.sh" --apply-settings-prefix "$profile_support/bottles/settings-target"
assert_contains "$(cat "$settings_stop_log")" "$settings_target_real|-k" "settings cleanup should stop target wineserver"
assert_contains "$(cat "$settings_stop_log")" "$settings_target_real|-w" "settings cleanup should wait for target wineserver"
CYDER_SUPPORT="$profile_support" CYDER_SCRIPTS="$TMP/empty-scripts" CYDER_TEST_STOP_LOG="$settings_stop_log" \
  CYDER_TEST_STOP_FAIL=1 PATH="$TMP/bin:$PATH" \
  bash "$ROOT/scripts/cyder_launcher.sh" --apply-settings-prefix "$profile_support/bottles/settings-target"
if CYDER_SUPPORT="$profile_support" CYDER_SCRIPTS="$TMP/empty-scripts" \
  bash "$ROOT/scripts/cyder_launcher.sh" --apply-settings-prefix "" >/dev/null 2>&1; then
  echo "empty settings prefix unexpectedly accepted" >&2
  exit 1
fi

# The optional prefix argument routes WINEPREFIX and session guard away from
# the shared bottle while preserving the existing default call shape.
custom_prefix="$TMP/custom-bottle"
CYDER_SUPPORT="$TMP/run-support" \
CYDER_SCRIPTS="$ROOT/scripts" \
CYDER_TEST_ARGS="$TMP/profile-prefix-args" \
CYDER_CAPTURE_WINE_LOG=1 \
CYDER_MSYNC=1 \
PATH="$TMP/fake-bin:$PATH" \
  bash -c 'source "$1/scripts/cyder-common.sh"; cyder_init_paths "$1"; cyder_run_wine_exe "$2/wine" "$3" "$4"' \
    _ "$ROOT" "$TMP/fake-bin" "$TMP/foreground-test.exe" "$custom_prefix"
assert_contains "$(cat "$TMP/run-support/Logs/last-launch.log")" "$custom_prefix" "custom profile launch should log its prefix"
assert test ! -e "$custom_prefix/.cyder-runtime/sessions"/*

# Quiet capture keeps a live tail cap; non-quiet diagnostics keep the full stream.
mkdir -p "$TMP/cap-bin"
cat >"$TMP/cap-bin/arch" <<'SH'
#!/usr/bin/env bash
[[ "${1:-}" == "-x86_64" ]] && shift
exec "$@"
SH
cat >"$TMP/cap-bin/wine" <<'SH'
#!/usr/bin/env bash
printf '%s\n' "$*" >"${CYDER_TEST_ARGS:-/dev/null}"
printf 'WINE-HEAD\n'
perl -e 'print "x" x 51200; print "\n"'
printf 'WINE-TAIL\n'
SH
chmod +x "$TMP/cap-bin/arch" "$TMP/cap-bin/wine"

bounded_log="$TMP/bounded-unit.log"
: >"$bounded_log"
printf 'KEEP-HEAD\n' >"$bounded_log"
{
  perl -e 'print "y" x 20000; print "\n"'
  printf 'KEEP-TAIL\n'
} | CYDER_WINE_LAUNCH_LOG_MAX_BYTES=4096 bash -c \
  'source "$1/scripts/cyder-common.sh"; cyder_bounded_wine_log "$2"' \
  _ "$ROOT" "$bounded_log"
bounded_size="$(wc -c <"$bounded_log" | tr -d ' ')"
if [[ "$bounded_size" -gt 4096 ]]; then
  echo "ASSERT failed: quiet Wine log helper should cap at CYDER_WINE_LAUNCH_LOG_MAX_BYTES (got $bounded_size)" >&2
  exit 1
fi
assert_contains "$(cat "$bounded_log")" "truncated" "capped quiet Wine log should record truncation"
assert_contains "$(cat "$bounded_log")" "KEEP-TAIL" "capped quiet Wine log should keep the newest output"
assert_not_contains "$(cat "$bounded_log")" "KEEP-HEAD" "capped quiet Wine log should drop the oldest output"

# The log is read while Wine is still running (a launch error names the missing
# DLL from it). Wine helpers keep stderr open, so output must reach the file
# before end of input, not when a 64 KiB buffer fills.
live_log="$TMP/live-wine.log"
{ printf 'LIVE-LINE\n'; sleep 3; } | bash -c \
  'source "$1/scripts/cyder-common.sh"; cyder_bounded_wine_log "$2"' _ "$ROOT" "$live_log" &
live_writer=$!
for _ in $(seq 20); do grep -q LIVE-LINE "$live_log" 2>/dev/null && break; sleep 0.1; done
live_seen="$(grep -c LIVE-LINE "$live_log" 2>/dev/null || true)"
wait "$live_writer"
assert_eq "$live_seen" "1" "quiet Wine log should show output while the writer's input is still open"

CYDER_SUPPORT="$TMP/quiet-cap-support" \
CYDER_SCRIPTS="$ROOT/scripts" \
CYDER_TEST_ARGS="$TMP/quiet-cap-args" \
CYDER_CAPTURE_WINE_LOG=1 \
CYDER_WINE_LAUNCH_LOG_MAX_BYTES=4096 \
PATH="$TMP/cap-bin:$PATH" \
  bash -c 'source "$1/scripts/cyder-common.sh"; cyder_init_paths "$1"; cyder_run_wine_exe "$2/wine" "$3"' \
    _ "$ROOT" "$TMP/cap-bin" "$TMP/foreground-test.exe"
quiet_cap_log="$TMP/quiet-cap-support/Logs/sessions/last-wine-launch.log"
quiet_cap_size="$(wc -c <"$quiet_cap_log" | tr -d ' ')"
if [[ "$quiet_cap_size" -gt 4096 ]]; then
  echo "ASSERT failed: quiet captured launch log should stay within the live cap (got $quiet_cap_size)" >&2
  exit 1
fi
assert_contains "$(cat "$quiet_cap_log")" "truncated" "quiet launch log should note live truncation"
assert_contains "$(cat "$quiet_cap_log")" "WINE-TAIL" "quiet launch log should retain the newest Wine output"
assert_not_contains "$(cat "$quiet_cap_log")" "WINE-HEAD" "quiet launch log should drop the oldest Wine output"

CYDER_SUPPORT="$TMP/errors-full-support" \
CYDER_SCRIPTS="$ROOT/scripts" \
CYDER_TEST_ARGS="$TMP/errors-full-args" \
CYDER_WINE_DIAGNOSTICS=errors \
CYDER_WINE_LAUNCH_LOG_MAX_BYTES=4096 \
PATH="$TMP/cap-bin:$PATH" \
  bash -c 'source "$1/scripts/cyder-common.sh"; cyder_init_paths "$1"; cyder_run_wine_exe "$2/wine" "$3"' \
    _ "$ROOT" "$TMP/cap-bin" "$TMP/foreground-test.exe"
errors_full_log="$TMP/errors-full-support/Logs/sessions/last-wine-launch.log"
errors_full_size="$(wc -c <"$errors_full_log" | tr -d ' ')"
if [[ "$errors_full_size" -le 4096 ]]; then
  echo "ASSERT failed: errors diagnostics should keep the full Wine stream (got $errors_full_size)" >&2
  exit 1
fi
assert_contains "$(cat "$errors_full_log")" "WINE-HEAD" "errors diagnostics should keep the start of Wine output"
assert_contains "$(cat "$errors_full_log")" "WINE-TAIL" "errors diagnostics should keep the end of Wine output"

echo "PASS test-cyder-launcher"
