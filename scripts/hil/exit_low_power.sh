#!/bin/bash -p
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
# SHEBANG-SECURITY: -p blocks BASH_ENV and exported-function startup injection.
#
# Recover a board whose Deep-Sleep firmware gated the SWD AHB-AP by invoking
# the board-only Tapo smart plug POR helper and atomically halting + flashing
# the known-safe recovery ELF.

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
fi

set -euo pipefail

script_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
# shellcheck source=scripts/hil/lib/jlink_common.sh
source "${script_dir}/lib/jlink_common.sh"

usage() {
  cat <<'USAGE_EOF'
Usage: exit_low_power.sh --recovery-elf <path> [options]
  --recovery-elf <path>     Known-safe ELF (e.g. blink) to flash after POR halt
  --board <id>              Board ID (ek-ra8d2, fpb-ra8e1, fpb-ra4t1)
  --serial <sn>             Override probe USB serial number
  --attempts <n>            Max ra8_probe wake retries after POR (default: 30)
  --power-cycle-cmd <path>  Board-only POR helper (default: /usr/local/libexec/ra8-hil-board-power-cycle)
  --selftest                Run offline mock POR recovery selftests
  -h, --help                Show this help message
USAGE_EOF
}

require_arg() {
  if [ "$#" -lt 2 ] || [ -z "${2:-}" ]; then
    printf 'exit_low_power.sh: %s requires a value\n' "$1" >&2
    exit 2
  fi
}

run_por_recovery() {
  local recovery_elf="$1" board="$2" serial="$3" max_attempts="$4" power_cycle_cmd="$5"
  local probe_target="" tmp_dir="" wake_log="" reset_log=""
  probe_target="$(ra8_hil_probe_target "$board")"

  if [ ! -f "$recovery_elf" ]; then
    printf 'exit_low_power.sh: recovery ELF not found: %s\n' "$recovery_elf" >&2
    return 2
  fi

  _ra8_lp_tmp="$(mktemp -d "${TMPDIR:-/tmp}/ra8_exit_lp.XXXXXX")"
  tmp_dir="$_ra8_lp_tmp"
  # shellcheck disable=SC2329  # invoked via EXIT/RETURN trap
  cleanup_lp_local() {
    if [ -n "${_ra8_lp_tmp:-}" ]; then
      rm -rf "$_ra8_lp_tmp"
      _ra8_lp_tmp=""
    fi
  }
  trap cleanup_lp_local EXIT RETURN

  wake_log="${tmp_dir}/wake.log"
  reset_log="${tmp_dir}/reset.log"

  if [ "${RA8_POWER_CYCLE_SKIP_SUDO:-0}" = "1" ] || [ "$(id -u)" -eq 0 ]; then
    "$power_cycle_cmd"
  else
    sudo -n -- "$power_cycle_cmd"
  fi

  local wake_timeout=$((max_attempts * 2 + 30))
  local rc=0
  ra8_hil_run_probe "$wake_timeout" "$wake_log" \
    wake --no-power-cycle --target "$probe_target" --serial "$serial" \
    --attempts "$max_attempts" --delay-ms 200 --elf "$recovery_elf" || rc=$?
  if [ "$rc" -ne 0 ]; then
    printf 'exit_low_power.sh: FAIL ra8_probe wake could not recover board (rc=%d, attempts=%s):\n' \
      "$rc" "$max_attempts" >&2
    tail -n 25 "$wake_log" >&2
    return 1
  fi

  rc=0
  ra8_hil_run_probe 15 "$reset_log" \
    reset --target "$probe_target" --serial "$serial" --run || rc=$?
  if [ "$rc" -ne 0 ]; then
    printf 'exit_low_power.sh: FAIL ra8_probe reset --run failed after recovery flash (rc=%d):\n' "$rc" >&2
    tail -n 25 "$reset_log" >&2
    return 1
  fi

  printf 'exit_low_power.sh: recovery image installed and running after POR (%s)\n' \
    "$(head -n 1 "$wake_log" || true)"
  return 0
}

run_selftest() {
  local tmp_dir="" fake_elf="" fake_probe="" fake_por=""
  _ra8_lp_st_tmp="$(mktemp -d "${TMPDIR:-/tmp}/ra8_lp_selftest.XXXXXX")"
  tmp_dir="$_ra8_lp_st_tmp"
  # shellcheck disable=SC2329  # invoked via EXIT trap
  cleanup_lp_selftest() {
    rm -rf "${_ra8_lp_st_tmp:-}"
  }
  trap cleanup_lp_selftest EXIT

  fake_elf="${tmp_dir}/blink.elf"
  : >"$fake_elf"

  fake_por="${tmp_dir}/fake_por.sh"
  cat >"$fake_por" <<SH
#!/bin/bash -p
printf '1\n' >>"${tmp_dir}/por_calls.log"
SH
  chmod +x "$fake_por"

  fake_probe="${tmp_dir}/fake_probe.sh"
  cat >"$fake_probe" <<SH
#!/bin/bash -p
printf '%s\n' "\$*" >>"${tmp_dir}/probe_calls.log"
case "\${1:-}" in
  wake)
    if [ "\${FAKE_WAKE_FAIL:-0}" = "1" ]; then
      printf 'wake: failed to attach after 2 attempts\n' >&2
      exit 6
    fi
    printf 'woke ra8d2 in 2 attempt(s)\n'
    ;;
  reset)
    printf 'reset complete (halted=false)\n'
    ;;
  *)
    printf 'unexpected subcommand: %s\n' "\${1:-}" >&2
    exit 2
    ;;
esac
SH
  chmod +x "$fake_probe"

  # 1. Recovers via POR + ra8_probe wake --no-power-cycle + reset --run
  RA8_POWER_CYCLE_SKIP_SUDO=1 RA8_PROBE_BIN="$fake_probe" \
    "$0" --board ek-ra8d2 --serial 000000000001 --recovery-elf "$fake_elf" --attempts 3 --power-cycle-cmd "$fake_por" >/dev/null
  [ "$(wc -l <"${tmp_dir}/por_calls.log")" -eq 1 ]
  grep -qF -- "wake --no-power-cycle --target ra8d2 --serial 000000000001 --attempts 3 --delay-ms 200 --elf ${fake_elf}" "${tmp_dir}/probe_calls.log"
  grep -qF -- "reset --target ra8d2 --serial 000000000001 --run" "${tmp_dir}/probe_calls.log"

  # 2. Fails when ra8_probe wake exhausts retry budget (rc=6)
  if RA8_POWER_CYCLE_SKIP_SUDO=1 RA8_PROBE_BIN="$fake_probe" FAKE_WAKE_FAIL=1 \
    "$0" --board ek-ra8d2 --serial 000000000001 --recovery-elf "$fake_elf" --attempts 2 --power-cycle-cmd "$fake_por" >/dev/null 2>&1; then
    echo "FAIL: always-failing POR recovery did not exit non-zero" >&2
    exit 1
  fi

  printf 'exit_low_power.sh --selftest: all checks passed\n'
}

recovery_elf=""
board=""
serial=""
attempts=30
power_cycle_cmd="/usr/local/libexec/ra8-hil-board-power-cycle"
selftest=0

while [ "$#" -gt 0 ]; do
  case "$1" in
    -h | --help)
      usage
      exit 0
      ;;
    --recovery-elf)
      require_arg "$1" "${2:-}"
      recovery_elf="$2"
      shift 2
      ;;
    --board)
      require_arg "$1" "${2:-}"
      board="$2"
      shift 2
      ;;
    --serial)
      require_arg "$1" "${2:-}"
      serial="$2"
      shift 2
      ;;
    --attempts)
      require_arg "$1" "${2:-}"
      attempts="$2"
      shift 2
      ;;
    --power-cycle-cmd)
      require_arg "$1" "${2:-}"
      power_cycle_cmd="$2"
      shift 2
      ;;
    --selftest)
      selftest=1
      shift
      ;;
    *)
      printf 'exit_low_power.sh: unknown argument: %s\n' "$1" >&2
      usage >&2
      exit 2
      ;;
  esac
done

if [ "$selftest" -eq 1 ]; then
  run_selftest
  exit 0
fi

if [ -z "$recovery_elf" ]; then
  printf 'exit_low_power.sh: --recovery-elf is required\n' >&2
  usage >&2
  exit 2
fi
if [[ ! "$attempts" =~ ^[0-9]+$ ]] || [ "$attempts" -lt 1 ] || [ "$attempts" -gt 100 ]; then
  printf 'exit_low_power.sh: invalid --attempts: %s\n' "$attempts" >&2
  exit 2
fi

board="$(ra8_hil_resolve_board "$board" "$recovery_elf")"
serial="$(ra8_hil_default_serial "$board" "$serial")"

run_por_recovery "$recovery_elf" "$board" "$serial" "$attempts" "$power_cycle_cmd"
