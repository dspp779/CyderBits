#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$ROOT/tests/assert.sh"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
# Some settings readers also resolve shared engine assets. Never let those
# secondary paths fall back to the user's installed runtime during this test.
export CYDER_SUPPORT="$TMP/support" CYDER_RUNTIME_ROOT="$TMP/runtime"
export CYDER_ENGINES="$TMP/runtime/Engines" CYDER_ENGINE_NAME=fixture

mkdir -p "$TMP/support/bottles/shared" "$TMP/game" "$TMP/engine/bin" "$TMP/scripts"
exe="$TMP/game/測試.exe"
touch "$exe" "$TMP/support/bottles/shared/user.reg"
cp "$ROOT/scripts/cyder-profile.sh" "$TMP/scripts/cyder-profile.sh"

profile_id="$(bash "$TMP/scripts/cyder-profile.sh" id "$exe")"
/usr/bin/ruby -rjson -e '
  output = ARGV.fetch(0)
  id = ARGV.fetch(1)
  rule = {
    "msync" => false,
    "esync" => true,
    "retinaMode" => false,
    "dpi" => 96,
    "fontMingLiuTarget" => "mingliu",
    "fontSongtiTarget" => "songti",
    "fontSmoothing" => "grayscale",
    "powerMode" => "energySaving",
    "graphicsBackend" => "dxmt",
    "dxvkFrameRate" => "unlimited",
    "environment" => {"TEST_GAME_SETTING" => "yes"},
    "arguments" => ["--windowed", "two words"]
  }
  document = {"schemaVersion" => 4, "perProfile" => {id => rule}}
  File.write(output, JSON.pretty_generate(document))
' "$TMP/support/settings.json" "$profile_id"

cat >"$TMP/scripts/cyder-edit-user-reg.sh" <<'SH'
#!/usr/bin/env bash
set -euo pipefail
printf '%s|%s|%s|%s|%s|%s|%s|%s\n' \
  "${CYDER_MSYNC:-}" "${CYDER_ESYNC:-}" "${CYDER_RETINA_MODE:-}" \
  "${CYDER_DPI:-}" "${CYDER_FONT_MINGLIU_TARGET:-}" "${CYDER_FONT_SONGTI_TARGET:-}" \
  "${CYDER_FONT_SMOOTHING:-}" \
  "${CYDER_POWER_MODE:-}" >"$CYDER_TEST_SETTINGS_LOG"
SH
chmod +x "$TMP/scripts/cyder-edit-user-reg.sh"
cat >"$TMP/scripts/cyder-apply-settings.sh" <<'SH'
#!/usr/bin/env bash
exit 99
SH
chmod +x "$TMP/scripts/cyder-apply-settings.sh"
cat >"$TMP/engine/bin/wineserver" <<'SH'
#!/usr/bin/env bash
printf '%s|%s\n' "${WINEPREFIX:-}" "$*" >>"$CYDER_TEST_WINESERVER_LOG"
SH
chmod +x "$TMP/engine/bin/wineserver"

stub_dxmt_engine_payload() {
  mkdir -p "$1/lib/dxmt/x86_64-windows" "$1/lib/dxmt/i386-windows" "$1/lib/dxmt/x86_64-unix"
  touch \
    "$1/lib/dxmt/x86_64-windows/d3d11.dll" \
    "$1/lib/dxmt/x86_64-windows/dxgi.dll" \
    "$1/lib/dxmt/x86_64-windows/winemetal.dll" \
    "$1/lib/dxmt/i386-windows/d3d11.dll" \
    "$1/lib/dxmt/i386-windows/dxgi.dll" \
    "$1/lib/dxmt/i386-windows/winemetal.dll" \
    "$1/lib/dxmt/x86_64-unix/winemetal.so"
}
stub_dxmt_engine_payload "$TMP/engine"

stub_dxvk_engine_payload() {
  mkdir -p "$1/lib/dxvk/x86_64-windows" "$1/lib/wine/x86_64-unix"
  touch \
    "$1/lib/dxvk/x86_64-windows/d3d11.dll" \
    "$1/lib/dxvk/x86_64-windows/dxgi.dll" \
    "$1/lib/wine/x86_64-unix/libMoltenVK.dylib"
}
stub_dxvk_engine_payload "$TMP/engine"

CYDER_SUPPORT="$TMP/support" \
CYDER_SCRIPTS="$TMP/scripts" \
CYDER_TEST_SETTINGS_LOG="$TMP/settings.log" \
CYDER_TEST_WINESERVER_LOG="$TMP/wineserver.log" \
  bash -c '
    source "$1/scripts/cyder-common.sh"
    cyder_macos_at_least() { return 0; }
    cyder_init_paths "$1"
    CYDER_SUPPORT="$2/support"
    CYDER_SCRIPTS="$2/scripts"
    CYDER_SHARED_PREFIX="$2/support/bottles/shared"
    cyder_prepare_game_launch_settings "$2/engine/bin/wine" "$2/engine" "$CYDER_SHARED_PREFIX" "$3"
    printf "%s|%s|%s|%s|%s\n" "$CYDER_GAME_SETTINGS_FOUND" "${CYDER_GAME_ARGUMENTS[0]}" "${CYDER_GAME_ARGUMENTS[1]}" \
      "${CYDER_GRAPHICS_BACKEND:-}" "${CX_GRAPHICS_BACKEND:-}"
  ' _ "$ROOT" "$TMP" "$exe" >"$TMP/result.log"

result="$(cat "$TMP/result.log")"
assert_eq "$result" "1|--windowed|two words|dxmt|dxmt" \
  "game settings should be loaded by stable EXE ID and wire the dxmt backend"
assert_eq "$(cat "$TMP/settings.log")" "0|1|0|96|mingliu|songti|grayscale|background" \
  "fast registry settings should receive per-game values"
assert_contains "$(cat "$TMP/wineserver.log")" "$TMP/support/bottles/shared|-k" \
  "per-game settings should stop the shared wineserver after editing"

# A global Retina-off/DPI-96 setting must apply even when the EXE has no
# per-profile entry. This is the first-launch path for a newly provisioned
# prefix (golden baseline also defaults to Retina-off/DPI-96).
cat >"$TMP/support/settings.json" <<'JSON'
{
  "schemaVersion": 9,
  "retinaMode": false,
  "dpi": 96
}
JSON
global_only_result=$(
  CYDER_SUPPORT="$TMP/support" CYDER_SCRIPTS="$TMP/scripts" \
    CYDER_TEST_SETTINGS_LOG="$TMP/global-settings.log" \
    CYDER_TEST_WINESERVER_LOG="$TMP/global-wineserver.log" \
    bash -c '
      source "$1/scripts/cyder-common.sh"
      cyder_init_paths "$1"
      CYDER_SUPPORT="$2/support"
      CYDER_SCRIPTS="$2/scripts"
      CYDER_SHARED_PREFIX="$2/support/bottles/shared"
      cyder_load_saved_settings
      cyder_prepare_game_launch_settings "$2/engine/bin/wine" "$2/engine" "$CYDER_SHARED_PREFIX" "$3"
      printf "%s|%s|%s" "$CYDER_GAME_SETTINGS_FOUND" "$CYDER_RETINA_MODE" "$CYDER_DPI"
    ' _ "$ROOT" "$TMP" "$exe"
)
assert_eq "$global_only_result" "0|0|96" \
  "global display settings should apply without a per-game rule"
global_settings_line=$(cut -d '|' -f3-4 "$TMP/global-settings.log")
assert_eq "$global_settings_line" "0|96" \
  "global Retina-off/DPI-96 values should reach the fast registry path"

# Native Cyder passes a complete per-game environment into the shell launcher.
# Those explicit values must win over the global settings.json loaded at shell
# startup, otherwise a saved Retina-off/DPI-96 rule silently becomes 1/192.
override_result="$(
  CYDER_SUPPORT="$TMP/support" CYDER_RETINA_MODE=0 CYDER_DPI=96 \
    CYDER_MSYNC=0 CYDER_ESYNC=1 CYDER_FONT_MINGLIU_TARGET=mingliu \
    CYDER_FONT_SONGTI_TARGET=songti \
    CYDER_FONT_SMOOTHING=grayscale CYDER_POWER_MODE=background \
    bash -c '
      source "$1/scripts/cyder-common.sh"
      cyder_load_saved_settings
      printf "%s|%s|%s|%s|%s|%s|%s|%s" \
        "$CYDER_MSYNC" "$CYDER_ESYNC" "$CYDER_RETINA_MODE" "$CYDER_DPI" \
        "$CYDER_FONT_MINGLIU_TARGET" "$CYDER_FONT_SONGTI_TARGET" \
        "$CYDER_FONT_SMOOTHING" "$CYDER_POWER_MODE"
    ' _ "$ROOT"
)"
assert_eq "$override_result" "0|1|0|96|mingliu|songti|grayscale|background" \
  "explicit per-game environment should override global saved settings"

reserved_environment_result="$(
  bash -c '
    source "$1/scripts/cyder-common.sh"
    cyder_game_environment_key_is_allowed GAME_TOKEN
    printf "safe "
    for key in WINEPREFIX WINEDEBUG DYLD_INSERT_LIBRARIES CYDER_WINE_RESULT_FILE CYDER_SUPPORT; do
      if cyder_game_environment_key_is_allowed "$key"; then printf "bad:%s " "$key"; fi
    done
  ' _ "$ROOT"
)"
assert_eq "$reserved_environment_result" "safe " \
  "per-game environment must not override launcher transport, prefix, diagnostics, or loader keys"

# EXE launches must never attach a Wine registry client to an active prefix,
# regardless of the selected synchronization mode. Registry-backed display and
# font changes remain saved and are applied on the next inactive launch.
active_prefix_result="$(
  CYDER_SCRIPTS="$TMP/scripts" CYDER_MSYNC=0 \
    bash -c '
      source "$1/scripts/cyder-common.sh"
      cyder_has_running_prefix() { return 0; }
      cyder_apply_user_settings "$2/engine/bin/wine" "$2/engine" "$2/support/bottles/shared"
    ' _ "$ROOT" "$TMP"
)"
assert_contains "$active_prefix_result" "Skipped Cyder registry settings" \
  "every active prefix should defer EXE-launch registry settings without failing"

force_status=0
CYDER_SCRIPTS="$TMP/scripts" CYDER_FORCE_SETTINGS=1 \
  bash -c '
    source "$1/scripts/cyder-common.sh"
    cyder_has_running_prefix() { return 0; }
    cyder_apply_user_settings "$2/engine/bin/wine" "$2/engine" "$2/support/bottles/shared"
  ' _ "$ROOT" "$TMP" || force_status=$?
assert_eq "$force_status" "99" \
  "explicit Apply All Settings should remain the only Wine registry-client path"

# Bash owns the Wine environment. It must preserve the GPTK contract that the
# former Swift launch path provided and mirror graphics keys into cxbottle.conf.
gptk_root="$TMP/support/runtime/apple_gptk"
mkdir -p "$gptk_root/external/D3DMetal.framework"
printf 'gptk\n' >"$gptk_root/external/libd3dshared.dylib"
cat >"$TMP/support/bottles/shared/cxbottle.conf" <<'CONF'
[Bottle]
"WineArch" = "win64"
[EnvironmentVariables]
"CX_GRAPHICS_BACKEND" = "wined3d"
"DXVK_HUD" = "old"
[Other]
"Keep" = "yes"
CONF
gptk_environment="$TMP/gptk-environment.log"
CYDER_SUPPORT="$TMP/support" \
  bash -c '
    source "$1/scripts/cyder-common.sh"
    export CX_GRAPHICS_BACKEND=d3dmetal DXVK_HUD=0 MTL_HUD_ENABLED=1
    cyder_apply_gptk_launch_environment "$2/engine"
    cyder_sync_crossover_graphics_environment "$2/support/bottles/shared"
    printf "%s\n%s\n%s\n" "$CYDER_GPTK_ROOT" \
      "$CX_APPLEGPTK_LIBD3DSHARED_PATH" "$DYLD_FRAMEWORK_PATH"
  ' _ "$ROOT" "$TMP" >"$gptk_environment"
assert_contains "$(cat "$gptk_environment")" "$gptk_root" \
  "Bash launch environment should discover Cyder-installed GPTK"
assert test -L "$TMP/engine/lib64/apple_gptk"
crossover_conf="$(cat "$TMP/support/bottles/shared/cxbottle.conf")"
assert_contains "$crossover_conf" '"CX_GRAPHICS_BACKEND" = "d3dmetal"' \
  "CrossOver bottle metadata should receive the selected backend"
assert_contains "$crossover_conf" '"MTL_HUD_ENABLED" = "1"' \
  "CrossOver bottle metadata should receive the selected HUD"
assert_not_contains "$crossover_conf" '"DXVK_HUD" = "old"' \
  "CrossOver bottle metadata should not retain stale graphics values"
dxmt_backend="$(
  CYDER_SUPPORT="$TMP/support" bash -c '
    source "$1/scripts/cyder-common.sh"
    cyder_macos_at_least() { return 0; }
    export CYDER_GRAPHICS_PREFERENCE=dxmt CYDER_GRAPHICS_HUD_PREFERENCE=metal
    cyder_resolve_effective_graphics_backend "$2/engine"
    printf "%s|%s|%s" "$CYDER_GRAPHICS_BACKEND" "$MTL_HUD_ENABLED" "$DXVK_HUD"
  ' _ "$ROOT" "$TMP"
)"
assert_eq "$dxmt_backend" "dxmt|1|0" \
  "Bash graphics resolve should honor an explicit dxmt preference and apply the saved Metal HUD"

# MapleStory's default graphics policy is resolved from the actual EXE and
# host OS. It must prefer DXMT on macOS 15+, use DXVK below macOS 15, and keep
# explicit user selections ahead of the automatic policy.
maplestory_dxmt_auto="$(
  CYDER_SUPPORT="$TMP/support" bash -c '
    source "$1/scripts/cyder-common.sh"
    cyder_macos_at_least() { return 0; }
    export CYDER_GRAPHICS_PREFERENCE=default
    cyder_resolve_effective_graphics_backend "$2/engine" "$3"
    printf "%s|%s|%s" "$CYDER_GRAPHICS_PREFERENCE" "${CYDER_GRAPHICS_BACKEND:-<unset>}" "${CX_GRAPHICS_BACKEND:-<unset>}"
  ' _ "$ROOT" "$TMP" "$TMP/MapleStory.exe"
)"
assert_eq "$maplestory_dxmt_auto" "dxmt|dxmt|dxmt" \
  "MapleStory default graphics should choose DXMT on macOS 15+"

maplestory_classic_dxvk_auto="$(
  CYDER_SUPPORT="$TMP/support" bash -c '
    source "$1/scripts/cyder-common.sh"
    cyder_macos_at_least() { return 1; }
    export CYDER_GRAPHICS_PREFERENCE=default
    cyder_resolve_effective_graphics_backend "$2/engine" "$3"
    printf "%s|%s|%s" "$CYDER_GRAPHICS_PREFERENCE" "${CYDER_GRAPHICS_BACKEND:-<unset>}" "${CX_GRAPHICS_BACKEND:-<unset>}"
  ' _ "$ROOT" "$TMP" "$TMP/MAPLESTORY_CLASSIC.EXE"
)"
assert_eq "$maplestory_classic_dxvk_auto" "dxvk|dxvk|dxvk" \
  "MapleStory Classic default graphics should choose DXVK below macOS 15"

maplestory_manual_dxvk="$(
  CYDER_SUPPORT="$TMP/support" bash -c '
    source "$1/scripts/cyder-common.sh"
    cyder_macos_at_least() { return 0; }
    export CYDER_GRAPHICS_PREFERENCE=dxvk
    cyder_resolve_effective_graphics_backend "$2/engine" "$3"
    printf "%s|%s" "$CYDER_GRAPHICS_PREFERENCE" "${CYDER_GRAPHICS_BACKEND:-<unset>}"
  ' _ "$ROOT" "$TMP" "$TMP/MapleStory.exe"
)"
assert_eq "$maplestory_manual_dxvk" "dxvk|dxvk" \
  "an explicit DXVK selection should override MapleStory auto policy"

mkdir -p "$TMP/engine-dxvk-only"
stub_dxvk_engine_payload "$TMP/engine-dxvk-only"
maplestory_dxvk_fallback="$(
  CYDER_SUPPORT="$TMP/support" bash -c '
    source "$1/scripts/cyder-common.sh"
    cyder_macos_at_least() { return 0; }
    export CYDER_GRAPHICS_PREFERENCE=default
    cyder_resolve_effective_graphics_backend "$2/engine-dxvk-only" "$3"
    printf "%s|%s" "$CYDER_GRAPHICS_PREFERENCE" "${CYDER_GRAPHICS_BACKEND:-<unset>}"
  ' _ "$ROOT" "$TMP" "$TMP/MapleStory.exe"
)"
assert_eq "$maplestory_dxvk_fallback" "dxvk|dxvk" \
  "MapleStory should fall back to DXVK when DXMT is unavailable"

non_maplestory_default="$(
  CYDER_SUPPORT="$TMP/support" bash -c '
    source "$1/scripts/cyder-common.sh"
    cyder_macos_at_least() { return 0; }
    export CYDER_GRAPHICS_PREFERENCE=default
    cyder_resolve_effective_graphics_backend "$2/engine" "$3"
    printf "%s|%s" "$CYDER_GRAPHICS_PREFERENCE" "${CYDER_GRAPHICS_BACKEND:-<unset>}"
  ' _ "$ROOT" "$TMP" "$TMP/other-game.exe"
)"
assert_eq "$non_maplestory_default" "default|<unset>" \
  "non-MapleStory defaults must remain CompatDB-driven"

mkdir -p "$TMP/engine-empty/bin"

# Leftover dxmt preference must fail closed when macOS is below 15.
legacy_dxmt_old_os="$(
  CYDER_SUPPORT="$TMP/support" bash -c '
    source "$1/scripts/cyder-common.sh"
    cyder_macos_at_least() { return 1; }
    export CYDER_GRAPHICS_PREFERENCE=dxmt
    cyder_resolve_effective_graphics_backend "$2/engine"
    printf "%s|%s" "$CYDER_GRAPHICS_PREFERENCE" "${CYDER_GRAPHICS_BACKEND:-<unset>}"
  ' _ "$ROOT" "$TMP"
)"
assert_eq "$legacy_dxmt_old_os" "default|<unset>" \
  "a leftover dxmt preference must not export dxmt on macOS below 15"

# Leftover dxmt preference must fail closed when the engine payload is missing.
legacy_dxmt_no_payload="$(
  CYDER_SUPPORT="$TMP/support" bash -c '
    source "$1/scripts/cyder-common.sh"
    cyder_macos_at_least() { return 0; }
    export CYDER_GRAPHICS_PREFERENCE=dxmt
    cyder_resolve_effective_graphics_backend "$2/engine-empty"
    printf "%s|%s" "$CYDER_GRAPHICS_PREFERENCE" "${CYDER_GRAPHICS_BACKEND:-<unset>}"
  ' _ "$ROOT" "$TMP"
)"
assert_eq "$legacy_dxmt_no_payload" "default|<unset>" \
  "a leftover dxmt preference must not export dxmt without engine lib/dxmt payload"

mkdir -p "$TMP/support-dxmt-saved"
legacy_dxmt_saved_settings="$(
  bash -c '
    source "$1/scripts/cyder-common.sh"
    cyder_macos_at_least() { return 1; }
    cyder_init_paths "$1"
    CYDER_SUPPORT="$2"
    mkdir -p "$2"
    printf "%s\n" "{\"schemaVersion\":8,\"graphicsBackend\":\"dxmt\"}" >"$2/settings.json"
    cyder_load_saved_settings
    printf "%s|%s" "$CYDER_GRAPHICS_PREFERENCE" "${CYDER_GRAPHICS_BACKEND:-<unset>}"
  ' _ "$ROOT" "$TMP/support-dxmt-saved"
)"
assert_eq "$legacy_dxmt_saved_settings" "default|<unset>" \
  "saved settings dxmt must fail closed on macOS below 15"

mkdir -p "$TMP/support/launch-requests"
dxmt_request="$TMP/support/launch-requests/dxmt-request.json"
printf '%s' '{"graphicsBackend":"dxmt"}' >"$dxmt_request"
legacy_dxmt_game="$(
  CYDER_SUPPORT="$TMP/support" CYDER_SCRIPTS="$TMP/scripts" \
    CYDER_TEST_SETTINGS_REQUEST="$dxmt_request" \
    bash -c '
      source "$1/scripts/cyder-common.sh"
      cyder_macos_at_least() { return 1; }
      cyder_init_paths "$1"
      CYDER_ENGINES="$2/engines" CYDER_ENGINE_NAME=test-engine
      mkdir -p "$CYDER_ENGINES/$CYDER_ENGINE_NAME"
      cyder_load_game_settings "$3" "$2/engine-empty"
      cyder_resolve_effective_graphics_backend "$2/engine-empty" "$3"
      printf "%s|%s" "$CYDER_GRAPHICS_PREFERENCE" "${CYDER_GRAPHICS_BACKEND:-<unset>}"
    ' _ "$ROOT" "$TMP" "$exe"
)"
assert_eq "$legacy_dxmt_game" "default|<unset>" \
  "per-game dxmt override must fail closed on macOS below 15 without entering MapleStory auto policy"

# A stale "auto" preference (from a pre-dxmt settings.json) must no longer
# cascade to a concrete backend now that the auto cascade is gone.
legacy_auto_backend="$(
  CYDER_SUPPORT="$TMP/support" bash -c '
    source "$1/scripts/cyder-common.sh"
    cyder_macos_at_least() { return 0; }
    export CYDER_GRAPHICS_PREFERENCE=auto
    cyder_resolve_effective_graphics_backend "$2/engine"
    printf "%s" "${CYDER_GRAPHICS_BACKEND:-<unset>}"
  ' _ "$ROOT" "$TMP"
)"
assert_eq "$legacy_auto_backend" "<unset>" \
  "a leftover auto preference must not cascade to a concrete backend"

# A leftover per-game "auto" graphicsBackend (pre-dxmt settings.json) must be
# treated as "default" rather than kept as a clearing preference.
mkdir -p "$TMP/support/launch-requests"
auto_request="$TMP/support/launch-requests/auto-request.json"
printf '%s' '{"graphicsBackend":"auto"}' >"$auto_request"
auto_game_result="$(
  CYDER_SUPPORT="$TMP/support" CYDER_SCRIPTS="$TMP/scripts" \
    CYDER_TEST_SETTINGS_REQUEST="$auto_request" \
    bash -c '
      source "$1/scripts/cyder-common.sh"
      cyder_load_game_settings "$2"
      printf "%s|%s" "$CYDER_GRAPHICS_PREFERENCE" "${CYDER_GRAPHICS_BACKEND:-<unset>}"
    ' _ "$ROOT" "$exe"
)"
assert_eq "$auto_game_result" "default|<unset>" \
  "a leftover per-game auto graphicsBackend should be treated as default"

# A leftover global "auto" graphicsBackend (pre-dxmt settings.json) must be
# treated as "default" rather than kept as a distinct preference.
global_auto_dir="$TMP/support-global-auto"
mkdir -p "$global_auto_dir"
cat >"$global_auto_dir/settings.json" <<'JSON'
{
  "schemaVersion": 7,
  "graphicsBackend": "auto"
}
JSON
global_auto_result="$(
  CYDER_SUPPORT="$global_auto_dir" bash -c '
    source "$1/scripts/cyder-common.sh"
    cyder_load_saved_settings
    printf "%s|%s" "$CYDER_GRAPHICS_PREFERENCE" "${CYDER_GRAPHICS_BACKEND:-<unset>}"
  ' _ "$ROOT"
)"
assert_eq "$global_auto_result" "default|<unset>" \
  "a leftover global auto graphicsBackend should be treated as default"

# Per-game WineD3D renderer: only "gdi" sets WINE_D3D_CONFIG, only at the final
# hand-off, never while cnc-ddraw is on and never over the user's own value.
wined3d_case() { # rule JSON, CYDER_CNC_GAME_ACTIVE, inherited WINE_D3D_CONFIG
  local request="$TMP/support/launch-requests/wined3d-request.json"
  printf '%s' "$1" >"$request"
  CYDER_SUPPORT="$TMP/support" CYDER_SCRIPTS="$TMP/scripts" \
    CYDER_TEST_SETTINGS_REQUEST="$request" \
    bash -c '
      set -euo pipefail
      source "$1/scripts/cyder-common.sh"
      if [[ -n "$4" ]]; then export WINE_D3D_CONFIG="$4"; else unset WINE_D3D_CONFIG; fi
      cyder_load_game_settings "$2"
      loaded="${WINE_D3D_CONFIG:-<unset>}"
      CYDER_CNC_GAME_ACTIVE="$3"
      cyder_apply_wined3d_renderer
      final="$(/usr/bin/env | sed -n "s/^WINE_D3D_CONFIG=//p")"
      # The next game in the same shell must not inherit the option.
      CYDER_TEST_SETTINGS_REQUEST="" CYDER_CNC_GAME_ACTIVE=0
      cyder_clear_wined3d_renderer
      cyder_apply_wined3d_renderer
      printf "%s|%s|%s" "$loaded" "${final:-<unset>}" "${WINE_D3D_CONFIG:-<unset>}"
    ' _ "$ROOT" "$exe" "$2" "${3:-}"
}
assert_eq "$(wined3d_case '{"wined3dRenderer":"gdi"}' 0)" "<unset>|renderer=gdi|<unset>" \
  "the GDI option should reach the game process only"
assert_eq "$(wined3d_case '{}' 0)" "<unset>|<unset>|<unset>" \
  "no option should leave WineD3D on its OpenGL default"
assert_eq "$(wined3d_case '{"wined3dRenderer":"vulkan"}' 0)" "<unset>|<unset>|<unset>" \
  "an unknown renderer should be ignored"
assert_eq "$(wined3d_case '{"wined3dRenderer":"gdi"}' 1)" "<unset>|<unset>|<unset>" \
  "cnc-ddraw should suppress the WineD3D renderer option"
assert_eq "$(wined3d_case '{"wined3dRenderer":"gdi","environment":{"WINE_D3D_CONFIG":"renderer=gl"}}' 0)" \
  "renderer=gl|renderer=gl|renderer=gl" "a WINE_D3D_CONFIG typed for the game should win"
assert_eq "$(wined3d_case '{"wined3dRenderer":"gdi"}' 0 'csmt=0')" "csmt=0|csmt=0|csmt=0" \
  "an inherited WINE_D3D_CONFIG should win and survive the clear"
dispatch="$(sed -n '/^  cyder_exec_game() {/,/export CYDER_EXECUTION_FINAL=1/p' "$ROOT/scripts/cyder-common.sh")"
assert_contains "$dispatch" "cyder_apply_wined3d_renderer" \
  "the final game hand-off should apply the WineD3D renderer option"

# Runtime harness: d3dmetal + fake GPTK root must emit CYDER_GPTK_ROOT,
# CX_APPLEGPTK_LIBD3DSHARED_PATH, and DYLD_FRAMEWORK_PATH containing external/.
# CX_ACTIVE_GRAPHICS_BACKEND is set by Wine apply_graphics_backend() to match
# CYDER_GRAPHICS_BACKEND (dxvk→dxvk, d3dmetal→d3dmetal); see harness comments.
WINE_ENV_BIN="$TMP/cyder-wine-environment-harness"
swiftc -O -module-cache-path "$TMP/module-cache" \
  "$ROOT/scripts/cyder_paths.swift" \
  "$ROOT/scripts/cyder_settings.swift" \
  "$ROOT/scripts/cyder_gptk.swift" \
  "$ROOT/tests/fixtures/cyder_settings_diagnostics_stub.swift" \
  "$ROOT/tests/fixtures/cyder_wine_environment_harness.swift" \
  -o "$WINE_ENV_BIN"
wine_env_result="$("$WINE_ENV_BIN" "$TMP")"
assert_contains "$wine_env_result" "PASS cyder-wine-environment-harness" \
  "wine launch environment harness should validate d3dmetal GPTK wiring"

echo "PASS test-cyder-game-launch-settings"
