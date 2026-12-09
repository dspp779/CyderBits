#!/usr/bin/env bash
# macOS version checks and optional MoltenVK/Vulkan floor handling.
# shellcheck shell=bash

cyder_macos_product_version() {
  # Tests may force a host version (e.g. CYDER_MOCK_MACOS=11.0).
  if [[ -n "${CYDER_MOCK_MACOS:-}" ]]; then
    printf '%s\n' "$CYDER_MOCK_MACOS"
    return 0
  fi
  # Read once per launch chain (callers use command substitution, so a lazy
  # cache would be lost in the subshell); see the export below.
  printf '%s\n' "${CYDER_MACOS_PRODUCT_VERSION_CACHE:-$(/usr/bin/sw_vers -productVersion 2>/dev/null || echo "0.0")}"
}
if [[ -z "${CYDER_MACOS_PRODUCT_VERSION_CACHE:-}" ]]; then
  CYDER_MACOS_PRODUCT_VERSION_CACHE="$(/usr/bin/sw_vers -productVersion 2>/dev/null || true)"
  export CYDER_MACOS_PRODUCT_VERSION_CACHE
fi

# Compare host macOS version to major.minor. Returns 0 when host >= required.
cyder_macos_at_least() {
  local need_major="${1:?}" need_minor="${2:?}"
  local version major minor
  version="$(cyder_macos_product_version)"
  major="${version%%.*}"
  minor="${version#*.}"
  minor="${minor%%.*}"
  [[ "$major" =~ ^[0-9]+$ && "$minor" =~ ^[0-9]+$ ]] || return 1
  if ((major > need_major)); then
    return 0
  fi
  if ((major == need_major && minor >= need_minor)); then
    return 0
  fi
  return 1
}

# Wine hosts and the wait-poll shim retain the 10.15 floor. Versioned reals
# may require 12.0; the DXVK launch gate checks their actual Mach-O minOS.
# This baseline gate also protects a future lower-floor non-Vulkan runtime.
cyder_apply_moltenvk_os_floor() {
  if cyder_macos_at_least 10 15; then
    return 0
  fi
  export CYDER_DISABLE_MOLTENVK=1
  if [[ -z "${WINEDLLOVERRIDES:-}" ]]; then
    export WINEDLLOVERRIDES="winevulkan=d"
  elif [[ "$WINEDLLOVERRIDES" != *winevulkan=* ]]; then
    export WINEDLLOVERRIDES="${WINEDLLOVERRIDES};winevulkan=d"
  fi
  echo "MoltenVK disabled: macOS $(cyder_macos_product_version) is below 10.15" >&2
}

# `uname -m` is x86_64 inside Rosetta, so it cannot decide the CyderSwift slice.
cyder_host_is_apple_silicon() {
  # Tests may force the answer (CYDER_MOCK_APPLE_SILICON=0 or 1).
  if [[ -n "${CYDER_MOCK_APPLE_SILICON:-}" ]]; then
    [[ "$CYDER_MOCK_APPLE_SILICON" == 1 ]]
    return
  fi
  [[ "$(/usr/sbin/sysctl -n hw.optional.arm64 2>/dev/null || true)" == 1 ]]
}

cyder_exec_cyder_swift() {
  local bin="${1:?}"
  shift
  if cyder_host_is_apple_silicon && [[ -x /usr/bin/arch ]]; then
    exec /usr/bin/arch -arm64 "$bin" "$@"
  fi
  exec "$bin" "$@"
}

cyder_spawn_cyder_swift() {
  local bin="${1:?}"
  shift
  if cyder_host_is_apple_silicon && [[ -x /usr/bin/arch ]]; then
    /usr/bin/arch -arm64 "$bin" "$@"
  else
    "$bin" "$@"
  fi
}
