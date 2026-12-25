#!/bin/bash -p
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
# SHEBANG-SECURITY: -p blocks BASH_ENV and exported-function startup injection.
# HIL flash/verify and RAM symbol counter probe delegating to `ra8_emulator hil memprobe`.
set -euo pipefail

usage() {
  cat <<'EOF'
Usage: jlink_memprobe.sh --hex <path> --symbol <name> [options]
  --hex <path>                  Firmware .elf (or .hex/.srec with sibling .elf)
  --symbol <name>               RAM counter symbol name to poll
  --min-advance <N>             Minimum expected u32 advance (default: 5)
  --seconds <S>                 Observation window in seconds (default: 3)
  --app-name <name>             Optional app name used for board inference
  --failure-symbol <name>       Optional failure counter symbol name
  --max-failure-advance <N>     Maximum allowed failure advance (default: 0)
  --board <id>                  Override board ID (ek-ra8d2, fpb-ra8e1, fpb-ra4t1)
  --serial <sn>                 Override J-Link USB serial number
  --selftest                    Run local offline CLI & dispatch selftests
  -h, --help                    Show this help message
EOF
}

require_arg() {
  if [ "$#" -lt 2 ] || [ -z "$2" ]; then
    echo "jlink_memprobe.sh: $1 requires a value" >&2
    usage >&2
    exit 2
  fi
}

run_selftest() {
  local self="${BASH_SOURCE[0]}" tmp rc
  tmp="$(mktemp -d)"
  # shellcheck disable=SC2064  # expand tmp at trap registration time inside selftest
  trap "rm -rf '$tmp'" RETURN

  cat <<'EOF' >"${tmp}/fake_emu"
#!/usr/bin/env bash
printf '%s\n' "$*" >"${RA8_MEMPROBE_CAPTURE}"
EOF
  chmod +x "${tmp}/fake_emu"

  touch "${tmp}/blink_fpb_ra8e1.elf" "${tmp}/blink_fpb_ra8e1.hex" "${tmp}/demo.elf"

  # 1. Sibling .hex -> .elf resolution + board/serial inference + failure-symbol forwarding
  local cap1="${tmp}/cap1.txt"
  RA8_HIL_LOCAL=1 RA8_EMULATOR_BIN="${tmp}/fake_emu" RA8_MEMPROBE_CAPTURE="$cap1" \
    /bin/bash -p "$self" \
      --hex "${tmp}/blink_fpb_ra8e1.hex" \
      --symbol g_tick \
      --min-advance 3 \
      --seconds 2 \
      --failure-symbol g_err \
      --max-failure-advance 1
  grep -qF -- "--board fpb-ra8e1 --serial 001083322193 --elf ${tmp}/blink_fpb_ra8e1.elf --symbol g_tick --min-advance 3 --seconds 2 --failure-symbol g_err --max-failure-advance 1" "$cap1" || {
    echo "selftest FAIL: unexpected argv: $(cat "$cap1")" >&2
    return 1
  }

  # 2. Direct .elf + default ek-ra8d2 board/serial
  local cap2="${tmp}/cap2.txt"
  RA8_HIL_LOCAL=1 RA8_EMULATOR_BIN="${tmp}/fake_emu" RA8_MEMPROBE_CAPTURE="$cap2" \
    /bin/bash -p "$self" --hex "${tmp}/demo.elf" --symbol g_cnt
  grep -qF -- "--board ek-ra8d2 --serial 001086567198 --elf ${tmp}/demo.elf --symbol g_cnt" "$cap2" || {
    echo "selftest FAIL: unexpected default argv: $(cat "$cap2")" >&2
    return 1
  }

  # 3. Missing value for --hex -> rc 2
  rc=0
  /bin/bash -p "$self" --hex >/dev/null 2>&1 || rc=$?
  [ "$rc" -eq 2 ] || { echo "selftest FAIL: expected rc=2 for bare --hex, got $rc" >&2; return 1; }

  # 4. Unknown board -> rc 2
  rc=0
  RA8_HIL_LOCAL=1 RA8_EMULATOR_BIN="${tmp}/fake_emu" \
    /bin/bash -p "$self" --hex "${tmp}/demo.elf" --symbol g_cnt --board unknown-board >/dev/null 2>&1 || rc=$?
  [ "$rc" -eq 2 ] || { echo "selftest FAIL: expected rc=2 for unknown board, got $rc" >&2; return 1; }

  # 5. Missing ELF -> rc 1
  rc=0
  /bin/bash -p "$self" --hex "${tmp}/missing.hex" --symbol g_cnt >/dev/null 2>&1 || rc=$?
  [ "$rc" -eq 1 ] || { echo "selftest FAIL: expected rc=1 for missing ELF, got $rc" >&2; return 1; }

  echo "jlink_memprobe.sh --selftest: PASS (5 checks)"
}

hex_path=""
symbol=""
min_advance="5"
seconds="3"
app_name=""
failure_symbol=""
max_failure_advance="0"
board="${RA8_HIL_BOARD:-}"
serial="${RA8_HIL_SERIAL:-}"

while [ "$#" -gt 0 ]; do
  case "$1" in
    -h | --help)
      usage
      exit 0
      ;;
    --selftest)
      run_selftest
      exit 0
      ;;
    --hex)
      require_arg "$@"
      hex_path="$2"
      shift 2
      ;;
    --symbol)
      require_arg "$@"
      symbol="$2"
      shift 2
      ;;
    --min-advance)
      require_arg "$@"
      min_advance="$2"
      shift 2
      ;;
    --seconds)
      require_arg "$@"
      seconds="$2"
      shift 2
      ;;
    --app-name)
      require_arg "$@"
      app_name="$2"
      shift 2
      ;;
    --failure-symbol)
      require_arg "$@"
      failure_symbol="$2"
      shift 2
      ;;
    --max-failure-advance)
      require_arg "$@"
      max_failure_advance="$2"
      shift 2
      ;;
    --board)
      require_arg "$@"
      board="$2"
      shift 2
      ;;
    --serial)
      require_arg "$@"
      serial="$2"
      shift 2
      ;;
    *)
      echo "jlink_memprobe.sh: unknown argument: $1" >&2
      usage >&2
      exit 2
      ;;
  esac
done

if [ -z "$hex_path" ] || [ -z "$symbol" ]; then
  echo "jlink_memprobe.sh: --hex and --symbol are required" >&2
  usage >&2
  exit 2
fi

resolve_elf() {
  local input="$1"
  if [ -f "$input" ] && [[ "$input" == *.elf ]]; then
    printf '%s\n' "$input"
    return 0
  fi
  local stem="${input%.*}"
  if [ -f "${stem}.elf" ]; then
    printf '%s\n' "${stem}.elf"
    return 0
  fi
  echo "jlink_memprobe.sh: ELF image not found for $input" >&2
  return 1
}

elf_path="$(resolve_elf "$hex_path")"

if [ -z "$board" ]; then
  hint="${app_name} ${hex_path} ${symbol}"
  case "$hint" in
    *fpb_ra8e1* | *fpb-ra8e1*) board="fpb-ra8e1" ;;
    *fpb_ra4t1* | *fpb-ra4t1*) board="fpb-ra4t1" ;;
    *) board="ek-ra8d2" ;;
  esac
fi

if [ -z "$serial" ]; then
  case "$board" in
    ek-ra8d2) serial="001086567198" ;;
    fpb-ra8e1) serial="001083322193" ;;
    fpb-ra4t1) serial="001088957027" ;;
    *)
      echo "jlink_memprobe.sh: unknown board '$board' (specify --serial)" >&2
      exit 2
      ;;
  esac
fi

emu_bin="${RA8_EMULATOR_BIN:-/usr/local/bin/ra8_emulator}"
pi_host="${PI_HOST:-star}"

build_args() {
  local target_elf="$1"
  args=(
    hil memprobe
    --board "$board"
    --serial "$serial"
    --elf "$target_elf"
    --symbol "$symbol"
    --min-advance "$min_advance"
    --seconds "$seconds"
  )
  if [ -n "$failure_symbol" ]; then
    args+=(--failure-symbol "$failure_symbol" --max-failure-advance "$max_failure_advance")
  fi
}

run_local_probe() {
  local target_elf="$1"
  build_args "$target_elf"
  if [ -n "${RA8_EMULATOR_BIN:-}" ] || id -nG 2>/dev/null | grep -qw "ra8-probe" || [ "$(id -u)" -eq 0 ]; then
    "$emu_bin" "${args[@]}"
  elif sudo -n true >/dev/null 2>&1; then
    sudo -n "$emu_bin" "${args[@]}"
  else
    "$emu_bin" "${args[@]}"
  fi
}

is_local_pi=0
if [ "${RA8_HIL_LOCAL:-0}" = "1" ] || { [ -x "$emu_bin" ] && command -v JLinkExe >/dev/null 2>&1 && [ -d /etc/ra8-ci ]; }; then
  is_local_pi=1
fi

if [ "$is_local_pi" -eq 1 ]; then
  run_local_probe "$elf_path"
  exit 0
fi

remote_elf="/tmp/ra8-hil-$$-${RANDOM}.elf"
# shellcheck disable=SC2329  # invoked indirectly by trap below
cleanup() {
  ssh -n "$pi_host" "rm -f '$remote_elf'" >/dev/null 2>&1 || true
}
trap cleanup EXIT INT TERM

scp -q "$elf_path" "${pi_host}:${remote_elf}"
build_args "$remote_elf"
quoted_args="$(printf '%q ' "${args[@]}")"
ssh -n "$pi_host" "if id -nG | grep -qw ra8-probe || [ \$(id -u) -eq 0 ]; then '$emu_bin' $quoted_args; elif sudo -n true >/dev/null 2>&1; then sudo -n '$emu_bin' $quoted_args; else '$emu_bin' $quoted_args; fi"
