#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$ROOT/tests/assert.sh"
# shellcheck source=../scripts/cyder-macos-compat.sh
source "$ROOT/scripts/cyder-macos-compat.sh"
# shellcheck source=../scripts/cyder-moltenvk-variant.sh
source "$ROOT/scripts/cyder-moltenvk-variant.sh"

FAKE="$(mktemp -d "${TMPDIR:-/tmp}/cyder-mvk-variant.XXXXXX")"
cleanup() { rm -rf "$FAKE"; }
trap cleanup EXIT

UNIX="$FAKE/lib/wine/x86_64-unix"
mkdir -p "$UNIX"
# Fixtures are built with the developer toolchain; the code under test must
# never run it. Every Command Line Tools shim on PATH fails loudly.
sdk="$(xcrun --sdk macosx --show-sdk-path)"
CLANG=/usr/bin/clang
BIN="$FAKE/bin"
mkdir -p "$BIN"
for tool in otool strings vtool lipo nm xcrun install_name_tool size; do
  printf '#!/bin/sh\necho "developer tool invoked: %s" >&2\ntouch "%s/devtool-used"\nexit 99\n' "$tool" "$FAKE" >"$BIN/$tool"
  chmod +x "$BIN/$tool"
done
export PATH="$BIN:/usr/bin:/bin:/usr/sbin:/sbin"
printf 'int mvk_probe = 1;\n' > "$FAKE/probe.c"
printf 'const char cyder_marker[] = "cyder-moltenvk-timeline-wait-poll";\nint mvk_shim = 1;\n' > "$FAKE/shim.c"
build_real() {
  "$CLANG" -arch x86_64 -isysroot "$sdk" -mmacosx-version-min="$2" \
    -install_name '@loader_path/libMoltenVK.real.dylib' -dynamiclib "$FAKE/probe.c" -o "$1"
}
build_shim() {
  # Re-export a .real at link time, like the engine wait-poll shim.
  local dir="$FAKE/link"; mkdir -p "$dir"
  build_real "$dir/libMoltenVK.real.dylib" 10.15
  "$CLANG" -arch x86_64 -isysroot "$sdk" -mmacosx-version-min="${2:-10.15}" -dynamiclib "$FAKE/shim.c" \
    -Wl,-reexport_library,"$dir/libMoltenVK.real.dylib" -o "$1"
}
build_real "$UNIX/libMoltenVK-1.4.2.dylib" 12.0
build_real "$UNIX/libMoltenVK-1.2.10.dylib" 10.15
build_shim "$UNIX/libMoltenVK.dylib"

# A runtime left by Cyder013 has .real on the retired 1.2.10 real; the
# launch points it back at 1.4.2 whatever macOS reports.
ln -sfn libMoltenVK-1.2.10.dylib "$UNIX/libMoltenVK.real.dylib"
for host in 11.0 13.0; do
  CYDER_MOCK_MACOS="$host"
  cyder_ensure_moltenvk_real "$FAKE"
  assert_eq "$(readlink "$UNIX/libMoltenVK.real.dylib")" "libMoltenVK-1.4.2.dylib" \
    "ensure must point .real at 1.4.2 (macOS $host)"
  cyder_ensure_moltenvk_real "$FAKE"
  assert_eq "$(readlink "$UNIX/libMoltenVK.real.dylib")" "libMoltenVK-1.4.2.dylib" \
    "ensure twice must stay stable"
  ln -sfn libMoltenVK-1.2.10.dylib "$UNIX/libMoltenVK.real.dylib"
done
# A Cyder014 engine has no 1.2.10 real at all.
rm "$UNIX/libMoltenVK-1.2.10.dylib"
cyder_ensure_moltenvk_real "$FAKE"
assert_eq "$(readlink "$UNIX/libMoltenVK.real.dylib")" "libMoltenVK-1.4.2.dylib" \
  "ensure must repair a dangling link to the removed 1.2.10 real"
# The selection CLI and functions are gone.
if declare -F cyder_resolve_moltenvk_variant cyder_default_moltenvk_variant_preference >/dev/null 2>&1; then
  echo "ASSERT failed: MoltenVK variant selection must be removed" >&2; exit 1
fi
CYDER_MOCK_MACOS=11.0

# Soft ensure on engines without the versioned layout must succeed.
SINGLE="$(mktemp -d "${TMPDIR:-/tmp}/cyder-mvk-single.XXXXXX")"
mkdir -p "$SINGLE/lib/wine/x86_64-unix"
: >"$SINGLE/lib/wine/x86_64-unix/libMoltenVK.dylib"
assert cyder_ensure_moltenvk_real "$SINGLE"
assert cyder_ensure_moltenvk_real "$SINGLE/missing"
rm -rf "$SINGLE"

# Real Mach-O fixtures: do not mistake a version/name for loadability.
build_real "$UNIX/libMoltenVK.dylib" 10.15
build_real "$UNIX/libMoltenVK-1.4.2.dylib" 12.0
ln -sfn libMoltenVK-1.4.2.dylib "$UNIX/libMoltenVK.real.dylib"
for host in 10.15 11.0 11.7.10; do
  CYDER_MOCK_MACOS="$host"
  if cyder_validate_moltenvk_for_backend "$FAKE" dxvk 2> "$FAKE/error"; then
    echo "expected macOS $host to reject minOS 12 real" >&2; exit 1
  fi
  assert_contains "$(cat "$FAKE/error")" 'requires macOS 12.0' 'error explains actual floor'
  for backend in wined3d d3dmetal dxmt default; do
    assert cyder_validate_moltenvk_for_backend "$FAKE" "$backend"
  done
done
for host in 12.0 13.0; do
  CYDER_MOCK_MACOS="$host"
  assert cyder_validate_moltenvk_for_backend "$FAKE" dxvk
done
# The gate reads the actual floor: a real built for 10.15 passes on 10.15/11,
# and a single-dylib engine remains usable.
build_real "$FAKE/low-real.dylib" 10.15
ln -sfn ../../../low-real.dylib "$UNIX/libMoltenVK.real.dylib"
for host in 10.15 11.0; do
  CYDER_MOCK_MACOS="$host"
  assert cyder_validate_moltenvk_for_backend "$FAKE" dxvk
done
rm "$UNIX/libMoltenVK.real.dylib"
assert cyder_validate_moltenvk_for_backend "$FAKE" dxvk
# Real re-export shim must not hide a missing dependency behind its 10.15 floor.
cp "$UNIX/libMoltenVK.dylib" "$FAKE/single.dylib"
ln -s ../../../low-real.dylib "$UNIX/libMoltenVK.real.dylib"
"$CLANG" -arch x86_64 -isysroot "$sdk" -mmacosx-version-min=10.15 \
  -dynamiclib "$FAKE/probe.c" -Wl,-reexport_library,"$UNIX/libMoltenVK.real.dylib" \
  -o "$UNIX/libMoltenVK.dylib"
assert cyder_validate_moltenvk_for_backend "$FAKE" dxvk
rm "$UNIX/libMoltenVK.real.dylib"
if cyder_validate_moltenvk_for_backend "$FAKE" dxvk 2>/dev/null; then exit 1; fi
cp "$FAKE/single.dylib" "$UNIX/libMoltenVK.dylib"
# The shim itself must also fit the host.
build_real "$UNIX/libMoltenVK.dylib" 12.0
if cyder_validate_moltenvk_for_backend "$FAKE" dxvk 2>/dev/null; then exit 1; fi
cp "$FAKE/single.dylib" "$UNIX/libMoltenVK.dylib"

# Missing/broken real, non-Mach-O and missing x86_64 slice fail closed.
ln -s missing.dylib "$UNIX/libMoltenVK.real.dylib"
if cyder_validate_moltenvk_for_backend "$FAKE" dxvk 2>/dev/null; then exit 1; fi
rm "$UNIX/libMoltenVK.real.dylib"
printf 'invalid\n' > "$UNIX/libMoltenVK.dylib"
if cyder_validate_moltenvk_for_backend "$FAKE" dxvk 2>/dev/null; then exit 1; fi
"$CLANG" -arch arm64 -isysroot "$sdk" -mmacosx-version-min=12.0 \
  -dynamiclib "$FAKE/probe.c" -o "$UNIX/libMoltenVK.dylib"
CYDER_MOCK_MACOS=13.0
if cyder_validate_moltenvk_for_backend "$FAKE" dxvk 2>/dev/null; then exit 1; fi
# Old lib64 layout is checked too.
mkdir -p "$FAKE/old/lib64"
build_real "$FAKE/old/lib64/libMoltenVK.dylib" 10.15
CYDER_MOCK_MACOS=11.0
assert cyder_validate_moltenvk_for_backend "$FAKE/old" dxvk
build_real "$FAKE/old/lib64/libMoltenVK.dylib" 12.0
if cyder_validate_moltenvk_for_backend "$FAKE/old" dxvk 2>/dev/null; then exit 1; fi

# Old Mach-O load command and patch-level floors are compared correctly.
build_real "$FAKE/legacy.dylib" 10.13
assert_contains "$(cyder_macho_inspect "$FAKE/legacy.dylib")" 'minos 10.13.0' 'LC_VERSION_MIN_MACOSX is read'
CYDER_MOCK_MACOS=11.0
assert cyder_moltenvk_check_minos "$FAKE/legacy.dylib"
build_real "$FAKE/patch.dylib" 12.0.1
CYDER_MOCK_MACOS=12.0
if cyder_moltenvk_check_minos "$FAKE/patch.dylib" 2>/dev/null; then exit 1; fi
CYDER_MOCK_MACOS=12.0.1
assert cyder_moltenvk_check_minos "$FAKE/patch.dylib"
# Universal files select the x86_64 slice; truncated files fail closed.
"$CLANG" -arch x86_64 -arch arm64 -isysroot "$sdk" -mmacosx-version-min=11.0 -dynamiclib "$FAKE/probe.c" -o "$FAKE/fat.dylib"
assert_contains "$(cyder_macho_inspect "$FAKE/fat.dylib" x86_64)" 'minos 11.0.0' 'fat x86_64 slice'
head -c 200 "$FAKE/fat.dylib" > "$FAKE/truncated.dylib"
if cyder_macho_inspect "$FAKE/truncated.dylib" >/dev/null 2>&1; then exit 1; fi
assert test ! -e "$FAKE/devtool-used"
CYDER_MOCK_MACOS=11.0

# Exercise the shared Wine entry point: blocked DXVK never spawns Wine.
source "$ROOT/scripts/cyder-common.sh"
cyder_configure_compatdb() { :; }
cyder_apply_steam_compatibility_arguments() { :; }
cyder_wine_locale_exports() { :; }
cyder_apply_gptk_launch_environment() { :; }
cyder_wine_is_crossover_frontend() { return 1; }
mkdir -p "$FAKE/old/bin" "$FAKE/prefix"
printf '#!/bin/sh\ntouch "%s/spawned"\n' "$FAKE" > "$FAKE/old/bin/wine"
chmod +x "$FAKE/old/bin/wine"
CYDER_GRAPHICS_BACKEND=dxvk
if cyder_run_wine_exe "$FAKE/old/bin/wine" "$FAKE/game.exe" "$FAKE/prefix" 2> "$FAKE/error"; then
  echo 'expected Wine entry point to block DXVK' >&2; exit 1
fi
assert test ! -e "$FAKE/spawned"
assert_contains "$(cat "$FAKE/error")" 'DXVK/Vulkan blocked' 'launch surfaces compatibility error'

common="$(cat "$ROOT/scripts/cyder-common.sh")"
launcher="$(cat "$ROOT/scripts/cyder_launcher.sh")"
assert_contains "$common" 'cyder_ensure_moltenvk_real' \
  "common.sh must repair the MoltenVK real link"
assert_contains "$common" 'cyder-moltenvk-variant.sh' \
  "common.sh must source the MoltenVK helper"
assert_contains "$launcher" 'cyder_ensure_moltenvk_real' \
  "launcher path must repair the MoltenVK real link"
assert_not_contains "$common" 'moltenvkVariant' \
  "the retired moltenvkVariant setting must not be read"

settings="$(cat "$ROOT/scripts/cyder_settings.swift")"
assert_not_contains "$settings" 'var moltenvkVariant' "settings must not store a MoltenVK variant"
assert_not_contains "$settings" 'CYDER_MOLTENVK_VARIANT_PREFERENCE": value' \
  "settings must not export a MoltenVK variant"
assert_contains "$settings" 'enum CyderMoltenvk' "launch scope must still detect a residual 1.2.10 link"
assert_contains "$settings" 'schemaVersion = 14' "settings schema must be current"

ui="$(cat "$ROOT/scripts/cyder_settings_ui.swift")"
assert_not_contains "$ui" 'moltenvkVariant' "settings UI must not offer a MoltenVK version"
assert_not_contains "$ui" '1.2.10' "settings UI must not mention MoltenVK 1.2.10"

assert test ! -e "$FAKE/devtool-used"
# Intel Macs launch with MTLHeap off (black world on Intel GPUs, #26 B5);
# Apple Silicon keeps MoltenVK's default; a value already set wins.
mtlheap_after() {
  ( unset MVK_CONFIG_USE_MTLHEAP
    [[ "$2" == keep ]] || export MVK_CONFIG_USE_MTLHEAP="$2"
    CYDER_MOCK_APPLE_SILICON="$1"
    cyder_apply_moltenvk_host_defaults
    printf '%s' "${MVK_CONFIG_USE_MTLHEAP-<unset>}" )
}
assert_eq "$(mtlheap_after 0 keep)" "0" "Intel Mac must default MTLHeap off"
assert_eq "$(mtlheap_after 1 keep)" "<unset>" "Apple Silicon must keep the MoltenVK default"
assert_eq "$(mtlheap_after 0 2)" "2" "a user value must win on Intel Macs"
assert_eq "$(mtlheap_after 0 "")" "" "an empty user value must be kept"
assert_eq "$(mtlheap_after 1 0)" "0" "a user value must win on Apple Silicon"
# The launcher applies it right after the MoltenVK check and logs it.
grep -A1 'cyder_validate_moltenvk_for_backend "\$engine_root"' "$ROOT/scripts/cyder-common.sh" \
  | grep -q '^  cyder_apply_moltenvk_host_defaults$' \
  || { echo "launcher must apply MoltenVK host defaults after validation" >&2; exit 1; }
grep -q 'MVK_CONFIG_USE_MTLHEAP=\${MVK_CONFIG_USE_MTLHEAP:-<unset>}' "$ROOT/scripts/cyder-common.sh" \
  || { echo "launch log must record MVK_CONFIG_USE_MTLHEAP" >&2; exit 1; }

# Launch boundary: a fake Wine started by cyder_run_wine_exe must receive the
# value. A per-game environment value is exported before this call by
# cyder_prepare_game_launch_settings, so an exported value stands in for it.
launch_child_mtlheap() {
  local dir="$FAKE/launch-$1-${2:-unset}"
  mkdir -p "$dir/engine/bin" "$dir/arch-bin" "$dir/prefix" "$dir/support"
  printf '#!/bin/bash\n[[ "${1:-}" != -x86_64 ]] || shift\nexec "$@"\n' >"$dir/arch-bin/arch"
  printf '#!/bin/bash\nprintf "%%s" "${MVK_CONFIG_USE_MTLHEAP-<unset>}" >"$CYDER_TEST_CHILD"\n' >"$dir/engine/bin/wine"
  chmod +x "$dir/arch-bin/arch" "$dir/engine/bin/wine"
  touch "$dir/game.exe"
  env -i HOME="$HOME" PATH="$dir/arch-bin:/usr/bin:/bin:/usr/sbin:/sbin" TMPDIR="${TMPDIR:-/tmp}" \
    ROOT="$ROOT" DIR="$dir" MOCK="$1" USERVAL="${2-}" HASVAL="${2+1}" bash -c '
      source "$ROOT/scripts/cyder-common.sh"
      export CYDER_SUPPORT="$DIR/support"
      cyder_init_paths "$ROOT/scripts"
      source "$ROOT/scripts/cyder-macos-compat.sh"
      export CYDER_TEST_CHILD="$DIR/child" CYDER_MOCK_APPLE_SILICON="$MOCK"
      export CYDER_SHARED_PREFIX="$DIR/prefix" CYDER_GRAPHICS_BACKEND=dxvk
      export CYDER_CAPTURE_WINE_LOG=1 CYDER_MSYNC=0 CYDER_ESYNC=0 CYDER_POWER_MODE=normal
      export CYDER_WINE_START_MODE=direct
      [[ -z "$HASVAL" ]] || export MVK_CONFIG_USE_MTLHEAP="$USERVAL"
      cyder_ensure_moltenvk_real() { :; }
      cyder_apply_gptk_launch_environment() { :; }
      cyder_validate_moltenvk_for_backend() { :; }
      cyder_apply_scrolling_for_exe() { :; }
      cyder_run_wine_exe "$DIR/engine/bin/wine" "$DIR/game.exe"
    ' >/dev/null 2>&1 || true
  cat "$dir/child" 2>/dev/null || printf 'child-not-started'
}
assert_eq "$(launch_child_mtlheap 0)" "0" "Wine on an Intel Mac must start with MTLHeap off"
assert_eq "$(launch_child_mtlheap 1)" "<unset>" "Wine on Apple Silicon must start with the MoltenVK default"
assert_eq "$(launch_child_mtlheap 0 2)" "2" "a game environment value must reach Wine on an Intel Mac"
assert_contains "$(cat "$FAKE/launch-0-unset/support/Logs/last-launch.log")" "MVK_CONFIG_USE_MTLHEAP=0" \
  "launch log must record the MTLHeap value"

echo "PASS test-cyder-moltenvk-variant"
