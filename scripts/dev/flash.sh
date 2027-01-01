#!/bin/bash -p
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
# SHEBANG-SECURITY: -p blocks BASH_ENV and exported-function startup injection.
# flash.sh -- Flash a firmware image (.elf, .hex, or .bin) to an attached RA8 board via ra8_probe.
#
# Usage:
#   ./scripts/dev/flash.sh path/to/firmware.hex      # flash a specific image (preferred)
#   ./scripts/dev/flash.sh path/to/firmware.elf      # flash an ELF directly
#   ./scripts/dev/flash.sh                           # flash the catalogue's blink app
#
# The Just hardware recipe invokes this with the selected app's .hex path
# (for example, `just apps::hardware::flash blink_hal`).
#
# Environment overrides:
#   RA8_PROBE_BIN     Path to ra8_probe binary (default: ra8_probe in PATH or /usr/local/bin/ra8_probe)
#   RA8_TARGET        Target board/MCU (default: ek-ra8d2; falls back to JLINK_DEVICE)
#   RA8_PROBE_SERIAL  Probe USB serial pin for multi-probe benches (falls back to JLINK_SN)
#
# Requires:
#   - `ra8_probe` (from bsikar/ra8-probe; works over J-Link OB USB or CMSIS-DAP)
#   - Target board plugged in over USB SWD

if [[ "$-" == *p* ]]; then
  unset -v BASH_ENV ENV
  declare -a ra8_startup_env_unset=()
  _ra8_startup_refuse() {
    printf 'error: privileged startup %s\n' "$1" >&2
    exit 1
  }
  ra8_startup_env_done_count=0
  while IFS= read -r -d '' ra8_startup_env_row; do
    ra8_startup_env_name="${ra8_startup_env_row%%=*}"
    case "$ra8_startup_env_name" in
      RA8_STARTUP_ENV_DONE)
        ra8_startup_env_done_count=$((ra8_startup_env_done_count + 1))
        ;;
      BASH_FUNC_*%% | BASH_FUNC_*'()') ra8_startup_env_unset+=(-u "$ra8_startup_env_name") ;;
    esac
  done < <(
    /usr/bin/env -u RA8_STARTUP_ENV_DONE -0 &&
      /usr/bin/printf 'RA8_STARTUP_ENV_DONE=1\0'
  )
  ((ra8_startup_env_done_count == 1)) && [[ "$ra8_startup_env_name" == RA8_STARTUP_ENV_DONE ]] || _ra8_startup_refuse 'environment enumeration was incomplete'
  if ((${#ra8_startup_env_unset[@]})); then
    [[ -z "${RA8_STARTUP_ENV_SCRUBBED-}" ]] || _ra8_startup_refuse 'scrub did not converge'
    ra8_startup_reentry="$0"
    [[ "$ra8_startup_reentry" == */* ]] || _ra8_startup_refuse 'requires a script path'
    if [[ "$ra8_startup_reentry" != /* ]]; then
      ra8_startup_reentry="$PWD/$ra8_startup_reentry"
    fi
    ra8_startup_check="$ra8_startup_reentry"
    while [[ "$ra8_startup_check" != "/" ]]; do
      [[ ! -L "$ra8_startup_check" ]] || _ra8_startup_refuse 'refuses a symlinked path'
      ra8_startup_parent="${ra8_startup_check%/*}"
      [[ -n "$ra8_startup_parent" ]] || ra8_startup_parent="/"
      [[ "$ra8_startup_parent" != "$ra8_startup_check" ]] ||
        _ra8_startup_refuse 'cannot validate its script path'
      ra8_startup_check="$ra8_startup_parent"
    done
    [[ -f "$ra8_startup_reentry" ]] || _ra8_startup_refuse 'refuses a non-regular path'
    if ! exec /usr/bin/env "${ra8_startup_env_unset[@]}" -u BASH_ENV -u ENV \
      -u RA8_STARTUP_ENV_DONE RA8_STARTUP_ENV_SCRUBBED=1 \
      /bin/bash -p -- "$ra8_startup_reentry" "$@"; then
      _ra8_startup_refuse 'could not enter sanitized process'
    fi
  fi
  unset -v ra8_startup_check ra8_startup_env_done_count
  unset -v ra8_startup_env_name ra8_startup_env_row
  unset -v ra8_startup_env_unset ra8_startup_parent ra8_startup_reentry
  unset -v RA8_STARTUP_ENV_DONE
  unset -v RA8_STARTUP_ENV_SCRUBBED
  unset -f _ra8_startup_refuse

  set -euo pipefail

  SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
  FW_DIR="$(cd "$SCRIPT_DIR/../.." && pwd)"

  GREEN='\033[0;32m'
  RED='\033[0;31m'
  NC='\033[0m'

  if [[ $# -gt 0 ]]; then
    HEX="$1"
  else
    blink_dir="$(/bin/bash -p "$FW_DIR/scripts/dev/ra8_dev.sh" apps dir blink)"
    blink_name="$(/bin/bash -p "$FW_DIR/scripts/dev/ra8_dev.sh" apps name blink)"
    HEX="$FW_DIR/$blink_dir/build/$blink_name.hex"
  fi

  if [[ ! -f "$HEX" ]]; then
    echo -e "${RED}Error:${NC} $HEX not found"
    echo "Build first with: just apps::build <app>"
    exit 1
  fi

  # Resolve native ra8_probe binary (`RA8_PROBE_BIN` override -> PATH -> /usr/local/bin/ra8_probe).
  # ra8_probe enforces the Option-Setting / GP-OTP / ARC / DLM safety fence
  # automatically before any SWD non-volatile write.
  PROBE_BIN=""
  if [[ -n "${RA8_PROBE_BIN:-}" ]]; then
    PROBE_BIN="$RA8_PROBE_BIN"
  elif command -v ra8_probe &>/dev/null; then
    PROBE_BIN="$(command -v ra8_probe)"
  elif [[ -x /usr/local/bin/ra8_probe ]]; then
    PROBE_BIN="/usr/local/bin/ra8_probe"
  fi
  if [[ -z "$PROBE_BIN" ]] || ! command -v "$PROBE_BIN" &>/dev/null; then
    echo -e "${RED}Error:${NC} ra8_probe not found in PATH or /usr/local/bin/ra8_probe"
    echo "Build and install from bsikar/ra8-probe, or set RA8_PROBE_BIN=/path/to/ra8_probe"
    exit 1
  fi

  case "$HEX" in
    *[[:cntrl:]]* | *'"'*)
      echo -e "${RED}Error:${NC} unsupported control or quote character in image path" >&2
      exit 1
      ;;
  esac

  TARGET="${RA8_TARGET:-${JLINK_DEVICE:-ek-ra8d2}}"
  PROBE_SERIAL="${RA8_PROBE_SERIAL:-${JLINK_SN:-}}"
  FLASH_ARGS=(flash "$HEX" --target "$TARGET" --verify --reset --run)
  if [[ -n "$PROBE_SERIAL" ]]; then
    FLASH_ARGS+=(--serial "$PROBE_SERIAL")
  fi

  echo -e "${GREEN}=== Flashing ${HEX} (target=${TARGET}) via ra8_probe ===${NC}"
  if ! "$PROBE_BIN" "${FLASH_ARGS[@]}"; then
    echo -e "${RED}[FAIL]${NC} ra8_probe flash failed."
    echo "         Check USB connection, run 'ra8_probe list', or pin RA8_PROBE_SERIAL in .env."
    exit 1
  fi

  echo -e "${GREEN}[DONE]${NC} Flashed and verified $HEX"
else
  [[ "$-" == *p* ]]
fi
