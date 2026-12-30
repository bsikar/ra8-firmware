#!/bin/bash -p
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
# SHEBANG-SECURITY: -p blocks BASH_ENV and exported-function startup injection.
#
# Flash an ELF via SEGGER J-Link and scrape an RTT up-buffer symbol via J-Link mem dumps.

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
  --serial <sn>               Override J-Link USB serial number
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

extract_rtt_ascii() {
  local jlink_log="$1"
  awk -F'  ' '/^[0-9A-Fa-f]+ = / { printf "%s", $NF }' "$jlink_log" | tr -d '\0'
}

resolve_symbol_addr() {
  local elf_path="$1" symbol="$2" nm_bin="" addr=""
  if nm_bin="$(ra8_hil_find_gnu_tool arm-none-eabi-nm "${RA8_NM:-}")"; then
    addr="$("$nm_bin" "$elf_path" | tr -d '\r' | awk -v s="$symbol" 'NF >= 3 && $NF == s && $2 != "U" { print $1; exit }')"
  elif command -v llvm-nm >/dev/null 2>&1; then
    addr="$(llvm-nm "$elf_path" | tr -d '\r' | awk -v s="$symbol" 'NF >= 3 && $NF == s && $2 != "U" { print $1; exit }')"
  elif command -v nm >/dev/null 2>&1; then
    addr="$(nm "$elf_path" | tr -d '\r' | awk -v s="$symbol" 'NF >= 3 && $NF == s && $2 != "U" { print $1; exit }')"
  else
    printf 'rtt_scrape.sh: nm not found to resolve %s\n' "$symbol" >&2
    return 2
  fi
  if [ -z "$addr" ] || ! [[ "$addr" =~ ^[0-9A-Fa-f]+$ ]]; then
    printf 'rtt_scrape.sh: defined symbol %s not found in %s\n' "$symbol" "$elf_path" >&2
    return 2
  fi
  printf '0x%s\n' "$addr"
}

run_rtt_scrape() {
  local target_elf="$1" expect="$2" expect_negative="$3" buf_symbol="$4" buf_bytes="$5" timeout_s="$6" board="$7" serial="$8"
  local jlink_device="" buf_addr="" tmp_dir="" stripped_hex="" cmd_file="" jlink_log=""
  jlink_device="$(ra8_hil_jlink_device "$board")"
  buf_addr="$(resolve_symbol_addr "$target_elf" "$buf_symbol")"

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

  stripped_hex="${tmp_dir}/firmware_mram.hex"
  cmd_file="${tmp_dir}/rtt.jlink"
  jlink_log="${tmp_dir}/jlink.log"
  ra8_hil_strip_elf_to_hex "$target_elf" "$stripped_hex"

  cat >"$cmd_file" <<JLINK_CMD_EOF
device ${jlink_device}
si SWD
speed 4000
RSetType 0
connect
halt
w2 0x4001E3FA 0xA502
w1 0x4001EA90 0x00
w2 0x4001E3FA 0xA500
loadfile ${stripped_hex}
r
go
sleep $((timeout_s * 1000))
halt
regs
mem ${buf_addr} ${buf_bytes}
go
sleep 200
halt
mem ${buf_addr} ${buf_bytes}
go
sleep 200
halt
mem ${buf_addr} ${buf_bytes}
q
JLINK_CMD_EOF

  ra8_hil_run_jlink "$serial" "$cmd_file" "$jlink_log" "$((timeout_s + 30))"
  ra8_hil_check_flash_log "$jlink_log" "rtt_scrape.sh"

  local captured=""
  captured="$(extract_rtt_ascii "$jlink_log")"
  printf -- '--- captured RTT (%s@%s) ---\n' "$buf_symbol" "$buf_addr"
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

  if printf '%s\n' "$captured" | grep -qF -- "$expect"; then
    printf 'rtt_scrape.sh: PASS saw %s\n' "$expect"
    return 0
  fi

  printf 'rtt_scrape.sh: FAIL %s not in RTT buffer %s\n' "$expect" "$buf_symbol" >&2
  return 1
}

run_selftest() {
  local tmp_dir="" fake_elf="" fake_objcopy="" fake_nm="" fake_jlink=""
  _ra8_rtt_st_tmp="$(mktemp -d "${TMPDIR:-/tmp}/ra8_rtt_selftest.XXXXXX")"
  tmp_dir="$_ra8_rtt_st_tmp"
  # shellcheck disable=SC2329  # invoked via EXIT trap
  cleanup_rtt_selftest() {
    rm -rf "${_ra8_rtt_st_tmp:-}"
  }
  trap cleanup_rtt_selftest EXIT

  fake_elf="${tmp_dir}/rtt_log_demo.elf"
  : >"$fake_elf"

  fake_objcopy="${tmp_dir}/fake_objcopy.sh"
  cat >"$fake_objcopy" <<'SH'
#!/bin/bash -p
printf ':00000001FF\n' >"${@: -1}"
SH
  chmod +x "$fake_objcopy"

  fake_nm="${tmp_dir}/fake_nm.sh"
  cat >"$fake_nm" <<'SH'
#!/bin/bash -p
printf '2200003c B s_rtt_up_buf\n'
SH
  chmod +x "$fake_nm"

  fake_jlink="${tmp_dir}/fake_jlink.sh"
  cat >"$fake_jlink" <<'SH'
#!/bin/bash -p
printf 'Programming flash [100%%] Done.\n'
printf '%s\n' "${FAKE_RTT_DUMP:?}"
SH
  chmod +x "$fake_jlink"

  local dump_ok=$'2200003C = 72 74 74 5F 6C 6F 67 5F  64 65 6D 6F 3A 20 33 0A  rtt_log_demo: 3\n2200004C = 00 00 00 00 00 00 00 00  00 00 00 00 00 00 00 00  ........'
  RA8_OBJCOPY="$fake_objcopy" RA8_NM="$fake_nm" RA8_JLINK_EXE="$fake_jlink" \
    FAKE_RTT_DUMP="$dump_ok" \
    "$0" --board ek-ra8d2 --serial 000000000001 --elf "$fake_elf" --expect "rtt_log_demo: 3" \
    --expect-negative "HardFault|FAIL" --timeout 1 --short-ok >/dev/null

  local dump_neg=$'2200003C = 72 74 74 5F 6C 6F 67 5F  64 65 6D 6F 3A 20 33 0A  rtt_log_demo: 3 HardFault'
  if RA8_OBJCOPY="$fake_objcopy" RA8_NM="$fake_nm" RA8_JLINK_EXE="$fake_jlink" \
    FAKE_RTT_DUMP="$dump_neg" \
    "$0" --board ek-ra8d2 --serial 000000000001 --elf "$fake_elf" --expect "rtt_log_demo: 3" \
    --expect-negative "HardFault|FAIL" --timeout 1 --short-ok >/dev/null 2>&1; then
    echo "FAIL: negative RTT regex did not fail" >&2
    exit 1
  fi

  local dump_miss=$'2200003C = 00 00 00 00 00 00 00 00  00 00 00 00 00 00 00 00  rtt_log_demo: 0'
  if RA8_OBJCOPY="$fake_objcopy" RA8_NM="$fake_nm" RA8_JLINK_EXE="$fake_jlink" \
    FAKE_RTT_DUMP="$dump_miss" \
    "$0" --board ek-ra8d2 --serial 000000000001 --elf "$fake_elf" --expect "rtt_log_demo: 3" \
    --timeout 1 --short-ok >/dev/null 2>&1; then
    echo "FAIL: missing RTT string did not fail" >&2
    exit 1
  fi

  # Missing ELF must fail cleanly before invoking nm/J-Link.
  if "$0" --board ek-ra8d2 --serial 000000000001 --elf "${tmp_dir}/missing.elf" --expect "rtt_log_demo: 3"     --timeout 1 --short-ok >/dev/null 2>&1; then
    echo "FAIL: missing ELF did not fail" >&2
    exit 1
  fi

  # Undefined (U) nm symbol must be rejected rather than emitting 0xU.
  local fake_nm_undef="${tmp_dir}/fake_nm_undef.sh"
  cat >"$fake_nm_undef" <<'SH'
#!/bin/bash -p
printf '         U s_rtt_up_buf\n'
SH
  chmod +x "$fake_nm_undef"
  if RA8_OBJCOPY="$fake_objcopy" RA8_NM="$fake_nm_undef" RA8_JLINK_EXE="$fake_jlink"     FAKE_RTT_DUMP="$dump_ok"     "$0" --board ek-ra8d2 --serial 000000000001 --elf "$fake_elf" --expect "rtt_log_demo: 3"     --timeout 1 --short-ok >/dev/null 2>&1; then
    echo "FAIL: undefined nm symbol did not fail" >&2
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

run_rtt_scrape "$elf_path" "$expect" "$expect_negative" "$buf_symbol" "$buf_bytes" "$timeout_s" "$board" "$serial"
