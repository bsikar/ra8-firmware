#!/bin/bash -p
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
# SHEBANG-SECURITY: -p blocks BASH_ENV and exported-function startup injection.
# debug.sh -- Attach GDB to an attached RA8 board via `ra8_probe gdb`.
#
# Usage:
#   ./scripts/dev/debug.sh path/to/firmware.elf       # debug a specific elf (preferred)
#   ./scripts/dev/debug.sh                            # debug the catalogue's blink app
#
# The Just hardware recipe invokes this with the selected app's .elf path
# (for example, `just apps::hardware::debug blink_hal`).
#
# Starts `ra8_probe gdb` in the background and then runs GDB against the
# target. Press Ctrl-D at the gdb prompt to quit; the GDB server is cleaned
# up automatically.
#
# Environment overrides:
#   RA8_PROBE_BIN     Path to ra8_probe binary (default: ra8_probe in PATH or /usr/local/bin/ra8_probe)
#   RA8_TARGET        Target board/MCU (default: ek-ra8d2; falls back to JLINK_DEVICE)
#   RA8_PROBE_SERIAL  Probe USB serial pin for multi-probe benches (falls back to JLINK_SN)
#   RA8_GDB_PORT      TCP port for GDB RSP server (default: 2331)
#
# Requires:
#   - `ra8_probe` (from bsikar/ra8-probe; works over J-Link OB USB or CMSIS-DAP)
#   - `gdb-multiarch` or `arm-none-eabi-gdb`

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
    ELF="$1"
  else
    blink_dir="$(/bin/bash -p "$FW_DIR/scripts/dev/ra8_dev.sh" apps dir blink)"
    blink_name="$(/bin/bash -p "$FW_DIR/scripts/dev/ra8_dev.sh" apps name blink)"
    ELF="$FW_DIR/$blink_dir/build/$blink_name.elf"
  fi

  if [[ ! -f "$ELF" ]]; then
    echo -e "${RED}Error:${NC} $ELF not found"
    echo "Build first with: just apps::build <app>"
    exit 1
  fi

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

  GDB_BIN=""
  for cand in gdb-multiarch arm-none-eabi-gdb; do
    if command -v "$cand" &>/dev/null; then
      GDB_BIN="$cand"
      break
    fi
  done
  if [[ -z "$GDB_BIN" ]]; then
    echo -e "${RED}Error:${NC} neither gdb-multiarch nor arm-none-eabi-gdb found in PATH"
    exit 1
  fi

  TARGET="${RA8_TARGET:-${JLINK_DEVICE:-ek-ra8d2}}"
  PROBE_SERIAL="${RA8_PROBE_SERIAL:-${JLINK_SN:-}}"
  GDB_PORT="${RA8_GDB_PORT:-2331}"

  # Start the multi-core ra8_probe GDB RSP server in the background.
  # Option-Setting / GP-OTP safety fences remain active on GDB `load`.
  echo -e "${GREEN}Starting ra8_probe gdb server for ${TARGET} on 127.0.0.1:${GDB_PORT} ...${NC}"
  GDB_LOG="$(umask 077 && mktemp "${TMPDIR:-/tmp}/ra8_probe_gdbserver.XXXXXX.log")"
  GDB_PID=""
  cleanup() {
    if [[ -n "$GDB_PID" ]] && kill -0 "$GDB_PID" 2>/dev/null; then
      kill "$GDB_PID" 2>/dev/null || true
      wait "$GDB_PID" 2>/dev/null || true
    fi
    rm -f "$GDB_LOG"
  }
  trap cleanup EXIT INT TERM

  PROBE_ARGS=(gdb --target "$TARGET" --host 127.0.0.1 --port "$GDB_PORT")
  if [[ -n "$PROBE_SERIAL" ]]; then
    PROBE_ARGS+=(--serial "$PROBE_SERIAL")
  fi
  "$PROBE_BIN" "${PROBE_ARGS[@]}" >"$GDB_LOG" 2>&1 &
  GDB_PID=$!

  # Give the server a moment to attach and bind the TCP listener.
  sleep 1
  if ! kill -0 "$GDB_PID" 2>/dev/null; then
    echo -e "${RED}Error:${NC} ra8_probe gdb exited unexpectedly" >&2
    cat "$GDB_LOG" >&2
    exit 1
  fi

  # Run gdb with a scripted connect.
  "$GDB_BIN" "$ELF" \
    -ex "target remote 127.0.0.1:${GDB_PORT}" \
    -ex "monitor reset halt" \
    -ex "load" \
    -ex "monitor reset halt"
else
  [[ "$-" == *p* ]]
fi
