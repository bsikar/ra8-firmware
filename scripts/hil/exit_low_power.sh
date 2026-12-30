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
  --serial <sn>             Override J-Link USB serial number
  --attempts <n>            Max J-Link halt+flash retries after POR (default: 30)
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
  local jlink_device="" tmp_dir="" stripped_hex="" cmd_file="" jlink_log=""
  jlink_device="$(ra8_hil_jlink_device "$board")"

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

  stripped_hex="${tmp_dir}/recovery_mram.hex"
  cmd_file="${tmp_dir}/recover.jlink"
  jlink_log="${tmp_dir}/jlink.log"
  ra8_hil_strip_elf_to_hex "$recovery_elf" "$stripped_hex"

  cat >"$cmd_file" <<JLINK_LP_EOF
device ${jlink_device}
si SWD
speed 4000
connect
halt
w2 0x4001E3FA 0xA502
w1 0x4001EA90 0x00
w2 0x4001E3FA 0xA500
loadfile ${stripped_hex}
r
g
q
JLINK_LP_EOF

  if [ "${RA8_POWER_CYCLE_SKIP_SUDO:-0}" = "1" ] || [ "$(id -u)" -eq 0 ]; then
    "$power_cycle_cmd"
  else
    sudo -n -- "$power_cycle_cmd"
  fi

  local attempt=1
  while [ "$attempt" -le "$max_attempts" ]; do
    : >"$jlink_log"
    ra8_hil_run_jlink "$serial" "$cmd_file" "$jlink_log" 8
    if grep -q "Cortex-M85 identified" "$jlink_log" &&
      grep -qE "Programming flash.*Done\.|Downloading file|Contents already match|O\.K\." "$jlink_log" &&
      ! grep -qiE "CPU could not be halted|Cannot connect to the probe|Failed to configure AP|RAMCode did not respond|Unspecified error|Writing target memory failed|Failed to prepare" "$jlink_log"; then
      printf 'exit_low_power.sh: recovery image installed after POR (attempt %s/%s)\n' \
        "$attempt" "$max_attempts"
      return 0
    fi
    attempt=$((attempt + 1))
    sleep 0.2
  done

  printf 'exit_low_power.sh: FAIL could not recover board after %s attempts:\n' "$max_attempts" >&2
  tail -n 25 "$jlink_log" >&2
  return 1
}

run_selftest() {
  local tmp_dir="" fake_elf="" fake_objcopy="" fake_jlink="" fake_por=""
  _ra8_lp_st_tmp="$(mktemp -d "${TMPDIR:-/tmp}/ra8_lp_selftest.XXXXXX")"
  tmp_dir="$_ra8_lp_st_tmp"
  # shellcheck disable=SC2329  # invoked via EXIT trap
  cleanup_lp_selftest() {
    rm -rf "${_ra8_lp_st_tmp:-}"
  }
  trap cleanup_lp_selftest EXIT

  fake_elf="${tmp_dir}/blink.elf"
  : >"$fake_elf"

  fake_objcopy="${tmp_dir}/fake_objcopy.sh"
  cat >"$fake_objcopy" <<'SH'
#!/bin/bash -p
printf ':00000001FF\n' >"${@: -1}"
SH
  chmod +x "$fake_objcopy"

  fake_por="${tmp_dir}/fake_por.sh"
  cat >"$fake_por" <<SH
#!/bin/bash -p
printf '1\n' >>"${tmp_dir}/por_calls.log"
SH
  chmod +x "$fake_por"

  fake_jlink="${tmp_dir}/fake_jlink.sh"
  cat >"$fake_jlink" <<SH
#!/bin/bash -p
count_file="${tmp_dir}/jlink_count"
n=0
[ -f "\$count_file" ] && n=\$(cat "\$count_file")
n=\$((n + 1))
printf '%s\n' "\$n" >"\$count_file"
if [ "\$n" -eq 1 ]; then
  printf 'ERROR: CPU could not be halted\n'
  exit 0
fi
printf 'Cortex-M85 identified.\nProgramming flash [100%%] Done.\nO.K.\n'
SH
  chmod +x "$fake_jlink"

  # 1. Recovers on attempt 2 after attempt 1 fails
  RA8_POWER_CYCLE_SKIP_SUDO=1 RA8_OBJCOPY="$fake_objcopy" RA8_JLINK_EXE="$fake_jlink" \
    "$0" --board ek-ra8d2 --serial 000000000001 --recovery-elf "$fake_elf" --attempts 3 --power-cycle-cmd "$fake_por" >/dev/null
  [ "$(wc -l <"${tmp_dir}/por_calls.log")" -eq 1 ]

  # 2. Fails when J-Link always rejects halt within max_attempts
  printf '0\n' >"${tmp_dir}/jlink_count"
  local fake_jlink_fail="${tmp_dir}/fake_jlink_fail.sh"
  cat >"$fake_jlink_fail" <<'SH'
#!/bin/bash -p
printf 'ERROR: Cannot connect to the probe\n'
SH
  chmod +x "$fake_jlink_fail"
  if RA8_POWER_CYCLE_SKIP_SUDO=1 RA8_OBJCOPY="$fake_objcopy" RA8_JLINK_EXE="$fake_jlink_fail" \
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
