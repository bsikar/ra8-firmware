#!/bin/bash -p
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
# SHEBANG-SECURITY: -p blocks BASH_ENV and exported-function startup injection.
# debug.sh -- Attach arm-none-eabi-gdb to a running EK-RA8D2 via J-Link GDB Server.
#
# Usage:
#   ./scripts/dev/debug.sh path/to/firmware.elf       # debug a specific elf (preferred)
#   ./scripts/dev/debug.sh                            # debug the catalogue's blink app
#
# The Just hardware recipe invokes this with the selected app's .elf path
# (for example, `just apps::hardware::debug blink_hal`).
#
# Starts JLinkGDBServer in the background and then runs gdb against
# the target. Press Ctrl-D at the gdb prompt to quit; the gdb-server
# is cleaned up automatically.
#
# Requires:
#   - SEGGER J-Link package (`JLinkGDBServer`)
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

  if ! command -v JLinkGDBServer &>/dev/null; then
    echo -e "${RED}Error:${NC} JLinkGDBServer not found in PATH"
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

  # Inspect the exact ELF before GDB's `load` command programs it.
  # Start the GDB server in the background. The part-specific CPU0 name is
  # required so J-Link selects the RA8D2 MRAM flash algorithm; the generic
  # CORTEX-M85 target can attach but cannot safely service GDB `load`.
  echo -e "${GREEN}Starting JLinkGDBServer for EK-RA8D2 CPU0 ...${NC}"
  # -select USB=<SN> pins the on-board J-Link OB so multi-probe machines do not
  # prompt (set JLINK_SN in .env; skipped when unset).
  GDB_LOG="$(umask 077 && mktemp "${TMPDIR:-/tmp}/ra8_jlink_gdbserver.XXXXXX.log")"
  GDB_PID=""
  cleanup() {
    if [[ -n "$GDB_PID" ]] && kill -0 "$GDB_PID" 2>/dev/null; then
      kill "$GDB_PID" 2>/dev/null || true
      wait "$GDB_PID" 2>/dev/null || true
    fi
    rm -f "$GDB_LOG"
  }
  trap cleanup EXIT INT TERM

  SELECT_ARGS=()
  [ -n "${JLINK_SN:-}" ] && SELECT_ARGS=(-select "USB=${JLINK_SN}")
  JLinkGDBServer -device R7KA8D2KF_CPU0 -if SWD -speed 4000 -port 2331 -nogui \
    "${SELECT_ARGS[@]}" \
    >"$GDB_LOG" 2>&1 &
  GDB_PID=$!

  # Give the server a moment to come up.
  sleep 1
  if ! kill -0 "$GDB_PID" 2>/dev/null; then
    echo -e "${RED}Error:${NC} JLinkGDBServer exited unexpectedly" >&2
    cat "$GDB_LOG" >&2
    exit 1
  fi

  # Run gdb with a scripted connect.
  "$GDB_BIN" "$ELF" \
    -ex "target remote :2331" \
    -ex "monitor reset halt" \
    -ex "load" \
    -ex "monitor reset halt"
else
  [[ "$-" == *p* ]]
fi
