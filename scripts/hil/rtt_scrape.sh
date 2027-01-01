#!/bin/bash -p
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
# SHEBANG-SECURITY: -p blocks BASH_ENV and exported-function startup injection.
#
# Flash an ELF via native `ra8_probe` and scrape an RTT up-buffer symbol.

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
Usage: rtt_scrape.sh --elf <path> --expect <string> [options]
  --elf <path>                Firmware .elf image to flash and inspect
  --expect <string>           Expected RTT substring (fixed match)
  --expect-negative <regex>   Extended regex of disallowed RTT output
  --buf-symbol <symbol>       ELF symbol of RTT up buffer (default: s_rtt_up_buf)
  --buf-bytes <bytes>         Byte count to read from symbol (default: 128)
  --timeout <seconds>         Wait time before RTT buffer dump (default: 10)
  --board <id>                Board ID (ek-ra8d2, fpb-ra8e1, fpb-ra4t1)
  --serial <sn>               Override probe USB serial number
  --short-ok                  Allow expected strings shorter than 12 chars
  --selftest                  Run offline mock RTT scrape selftests
  -h, --help                  Show this help message
USAGE_EOF
}

require_arg() {
  if [ "$#" -lt 2 ] || [ -z "${2:-}" ]; then
    printf 'rtt_scrape.sh: %s requires a value\n' "$1" >&2
    exit 2
  fi
}

run_rtt_scrape() {
  local target_elf="$1" expect="$2" expect_negative="$3" buf_symbol="$4" buf_bytes="$5" timeout_s="$6" board="$7" serial="$8" short_ok_flag="$9"
  local probe_target="" tmp_dir="" rtt_log=""
  probe_target="$(ra8_hil_probe_target "$board")"

  _ra8_rtt_tmp="$(mktemp -d "${TMPDIR:-/tmp}/ra8_rtt_scrape.XXXXXX")"
  tmp_dir="$_ra8_rtt_tmp"
  # shellcheck disable=SC2329  # invoked via EXIT/RETURN trap
  cleanup_rtt_local() {
    if [ -n "${_ra8_rtt_tmp:-}" ]; then
      rm -rf "$_ra8_rtt_tmp"
      _ra8_rtt_tmp=""
    fi
  }
  trap cleanup_rtt_local EXIT RETURN

  rtt_log="${tmp_dir}/rtt.log"
  local -a rtt_cmd=(
    rtt
    --target "$probe_target"
    --serial "$serial"
    --elf "$target_elf"
    --flash
    --buf-symbol "$buf_symbol"
    --buf-bytes "$buf_bytes"
    --expect "$expect"
    --timeout "$timeout_s"
  )
  [ -n "$expect_negative" ] && rtt_cmd+=(--expect-negative "$expect_negative")
  [ "$short_ok_flag" -eq 1 ] && rtt_cmd+=(--short-ok)

  local rc=0
  ra8_hil_run_probe "$((timeout_s + 30))" "$rtt_log" "${rtt_cmd[@]}" || rc=$?

  local captured=""
  captured="$(tr -d '\0' <"$rtt_log")"
  printf -- '--- captured RTT (%s) ---\n' "$buf_symbol"
  printf '%s\n' "$captured" | tr '\r' '\n' | sed 's/^/[rtt] /' | head -n 20
  printf -- '--- end ---\n'

  if [ -n "$expect_negative" ]; then
    local neg_hit=""
    neg_hit="$(printf '%s\n' "$captured" | grep -iE -- "$expect_negative" | head -n 3 || true)"
    if [ -n "$neg_hit" ]; then
      printf 'rtt_scrape.sh: FAIL matched expect-negative=%s\n' "$expect_negative" >&2
      printf '%s\n' "$neg_hit" >&2
      return 1
    fi
  fi

  if [ "$rc" -ne 0 ]; then
    printf 'rtt_scrape.sh: FAIL ra8_probe rtt exited rc=%d\n' "$rc" >&2
    return 1
  fi

  if printf '%s\n' "$captured" | grep -qF -- "$expect"; then
    printf 'rtt_scrape.sh: PASS saw %s\n' "$expect"
    return 0
  fi

  printf 'rtt_scrape.sh: FAIL %s not in RTT buffer %s\n' "$expect" "$buf_symbol" >&2
  return 1
}

run_selftest() {
  local tmp_dir="" fake_elf="" fake_probe=""
  _ra8_rtt_st_tmp="$(mktemp -d "${TMPDIR:-/tmp}/ra8_rtt_selftest.XXXXXX")"
  tmp_dir="$_ra8_rtt_st_tmp"
  # shellcheck disable=SC2329  # invoked via EXIT trap
  cleanup_rtt_selftest() {
    rm -rf "${_ra8_rtt_st_tmp:-}"
  }
  trap cleanup_rtt_selftest EXIT

  fake_elf="${tmp_dir}/rtt_log_demo.elf"
  : >"$fake_elf"

  fake_probe="${tmp_dir}/fake_probe.sh"
  cat >"$fake_probe" <<SH
#!/bin/bash -p
printf '%s\n' "\$*" >"${tmp_dir}/probe_args.txt"
printf '%s\n' "\${FAKE_RTT_OUT:-}"
exit "\${FAKE_RTT_RC:-0}"
SH
  chmod +x "$fake_probe"

  # 1. Passing RTT capture + verify ra8_probe rtt argv
  RA8_PROBE_BIN="$fake_probe" FAKE_RTT_OUT="rtt_log_demo: 3" FAKE_RTT_RC=0 \
    "$0" --board ek-ra8d2 --serial 000000000001 --elf "$fake_elf" --expect "rtt_log_demo: 3" \
    --expect-negative "HardFault|FAIL" --timeout 1 --short-ok >/dev/null
  grep -qF -- "rtt --target ra8d2 --serial 000000000001 --elf ${fake_elf} --flash --buf-symbol s_rtt_up_buf --buf-bytes 128 --expect rtt_log_demo: 3 --timeout 1 --expect-negative HardFault|FAIL --short-ok" "${tmp_dir}/probe_args.txt"

  # 2. Negative RTT pattern must fail
  if RA8_PROBE_BIN="$fake_probe" FAKE_RTT_OUT="rtt_log_demo: 3 HardFault" FAKE_RTT_RC=1 \
    "$0" --board ek-ra8d2 --serial 000000000001 --elf "$fake_elf" --expect "rtt_log_demo: 3" \
    --expect-negative "HardFault|FAIL" --timeout 1 --short-ok >/dev/null 2>&1; then
    echo "FAIL: negative RTT regex did not fail" >&2
    exit 1
  fi

  # 3. Timeout / missing expected string must fail (rc=6)
  if RA8_PROBE_BIN="$fake_probe" FAKE_RTT_OUT="rtt_log_demo: 0" FAKE_RTT_RC=6 \
    "$0" --board ek-ra8d2 --serial 000000000001 --elf "$fake_elf" --expect "rtt_log_demo: 3" \
    --timeout 1 --short-ok >/dev/null 2>&1; then
    echo "FAIL: missing RTT string did not fail" >&2
    exit 1
  fi

  # 4. Missing ELF must fail cleanly before invoking ra8_probe
  if RA8_PROBE_BIN="$fake_probe" \
    "$0" --board ek-ra8d2 --serial 000000000001 --elf "${tmp_dir}/missing.elf" --expect "rtt_log_demo: 3" \
    --timeout 1 --short-ok >/dev/null 2>&1; then
    echo "FAIL: missing ELF did not fail" >&2
    exit 1
  fi

  # 5. Safety-fence refusal (rc=3) must fail
  if RA8_PROBE_BIN="$fake_probe" FAKE_RTT_OUT="rtt flash: safety fence refused" FAKE_RTT_RC=3 \
    "$0" --board ek-ra8d2 --serial 000000000001 --elf "$fake_elf" --expect "rtt_log_demo: 3" \
    --timeout 1 --short-ok >/dev/null 2>&1; then
    echo "FAIL: safety fence refusal did not fail" >&2
    exit 1
  fi

  printf 'rtt_scrape.sh --selftest: all checks passed\n'
}

elf_path=""
expect=""
expect_negative=""
buf_symbol="s_rtt_up_buf"
buf_bytes=128
timeout_s=10
board=""
serial=""
short_ok=0
selftest=0

while [ "$#" -gt 0 ]; do
  case "$1" in
    -h | --help)
      usage
      exit 0
      ;;
    --elf)
      require_arg "$1" "${2:-}"
      elf_path="$2"
      shift 2
      ;;
    --expect)
      require_arg "$1" "${2:-}"
      expect="$2"
      shift 2
      ;;
    --expect-negative)
      require_arg "$1" "${2:-}"
      expect_negative="$2"
      shift 2
      ;;
    --buf-symbol)
      require_arg "$1" "${2:-}"
      buf_symbol="$2"
      shift 2
      ;;
    --buf-bytes)
      require_arg "$1" "${2:-}"
      buf_bytes="$2"
      shift 2
      ;;
    --timeout)
      require_arg "$1" "${2:-}"
      timeout_s="$2"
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
    --short-ok)
      short_ok=1
      shift
      ;;
    --selftest)
      selftest=1
      shift
      ;;
    *)
      printf 'rtt_scrape.sh: unknown argument: %s\n' "$1" >&2
      usage >&2
      exit 2
      ;;
  esac
done

if [ "$selftest" -eq 1 ]; then
  run_selftest
  exit 0
fi

if [ -z "$elf_path" ] || [ -z "$expect" ]; then
  printf 'rtt_scrape.sh: --elf and --expect are required\n' >&2
  usage >&2
  exit 2
fi

if [ ! -f "$elf_path" ]; then
  printf 'rtt_scrape.sh: ELF not found: %s\n' "$elf_path" >&2
  exit 1
fi

if [ "${#expect}" -lt 12 ] && [ "$short_ok" -ne 1 ]; then
  printf 'rtt_scrape.sh: --expect=%s is shorter than 12 chars (pass --short-ok to allow)\n' "$expect" >&2
  exit 2
fi

if [[ ! "$buf_bytes" =~ ^[0-9]+$ ]] || [ "$buf_bytes" -lt 1 ] || [ "$buf_bytes" -gt 65536 ]; then
  printf 'rtt_scrape.sh: invalid --buf-bytes: %s\n' "$buf_bytes" >&2
  exit 2
fi
if [[ ! "$timeout_s" =~ ^[0-9]+$ ]] || [ "$timeout_s" -lt 1 ]; then
  printf 'rtt_scrape.sh: invalid --timeout: %s\n' "$timeout_s" >&2
  exit 2
fi

board="$(ra8_hil_resolve_board "$board" "$elf_path")"
serial="$(ra8_hil_default_serial "$board" "$serial")"

run_rtt_scrape "$elf_path" "$expect" "$expect_negative" "$buf_symbol" "$buf_bytes" "$timeout_s" "$board" "$serial" "$short_ok"
