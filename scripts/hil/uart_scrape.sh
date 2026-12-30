#!/bin/bash -p
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
# SHEBANG-SECURITY: -p blocks BASH_ENV and exported-function startup injection.
#
# Flash an ELF image via SEGGER J-Link (stripping .option_setting* sections)
# and scrape the board's UART VCOM device for HIL_EXPECT / HIL_EXPECT_NEGATIVE.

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

usage() {
  cat <<'EOF'
Usage: uart_scrape.sh --elf <path> --expect <string> [options]
  --elf <path>                  Firmware .elf image to flash and observe
  --expect <string>             Expected UART substring (fixed match)
  --expect-negative <regex>     Extended regex of disallowed UART output
  --timeout <seconds>           Observation timeout in seconds (default: 10)
  --baud <rate>                 UART baud rate (default: 115200)
  --serial-dev <path>           Serial device path (default for ek-ra8d2 J-Link VCOM)
  --board <id>                  Board ID (ek-ra8d2, fpb-ra8e1, fpb-ra4t1)
  --serial <sn>                 Override J-Link USB serial number
  --short-ok                    Allow expected banners shorter than 12 chars
  --selftest                    Run PTY-based UART scrape selftests
  -h, --help                    Show this help message
EOF
}

require_arg() {
  if [ "$#" -lt 2 ] || [ -z "${2:-}" ]; then
    printf 'uart_scrape.sh: %s requires a value\n' "$1" >&2
    exit 2
  fi
}

find_objcopy() {
  if [ -n "${RA8_OBJCOPY:-}" ] && [ -x "$RA8_OBJCOPY" ]; then
    printf '%s\n' "$RA8_OBJCOPY"
    return 0
  fi
  if command -v arm-none-eabi-objcopy >/dev/null 2>&1; then
    command -v arm-none-eabi-objcopy
    return 0
  fi
  local cand
  for cand in /opt/arm-gnu-toolchain-*/bin/arm-none-eabi-objcopy \
    "${HOME:-}/opt"/arm-gnu-toolchain-*/bin/arm-none-eabi-objcopy; do
    if [ -x "$cand" ]; then
      printf '%s\n' "$cand"
      return 0
    fi
  done
  for cand in llvm-objcopy objcopy; do
    if command -v "$cand" >/dev/null 2>&1; then
      command -v "$cand"
      return 0
    fi
  done
  return 1
}

run_jlink() {
  local cmd_file="$1" log_file="$2"
  local jlink_bin="${RA8_JLINK_EXE:-JLinkExe}"
  local -a args=(-nogui 1 -SelectEmuBySN "$serial" -commanderscript "$cmd_file")

  if [ -n "${RA8_JLINK_EXE:-}" ]; then
    "$jlink_bin" "${args[@]}" >"$log_file" 2>&1 || true
    return 0
  fi
  if id -nG 2>/dev/null | grep -qw "ra8-probe" || [ "$(id -u)" -eq 0 ]; then
    "$jlink_bin" "${args[@]}" >"$log_file" 2>&1 || true
  elif sudo -n true >/dev/null 2>&1; then
    { sudo -n "$jlink_bin" "${args[@]}"; } >"$log_file" 2>&1 || true
  else
    "$jlink_bin" "${args[@]}" >"$log_file" 2>&1 || true
  fi
}

run_local_scrape() {
  local target_elf="$1"
  local objcopy_bin="" tmp_dir="" stripped_hex="" cmd_file="" jlink_log="" uart_log=""
  local jlink_device=""

  case "$board" in
    ek-ra8d2) jlink_device="R7KA8D2KF_CPU0" ;;
    fpb-ra8e1) jlink_device="R7FA8E1AF" ;;
    fpb-ra4t1) jlink_device="R7FA4T1BB" ;;
    *)
      printf 'uart_scrape.sh: unsupported board %s\n' "$board" >&2
      return 2
      ;;
  esac

  if [ ! -e "$serial_dev" ]; then
    printf 'uart_scrape.sh: serial device not found: %s\n' "$serial_dev" >&2
    return 2
  fi

  _ra8_uart_tmp="$(mktemp -d "${TMPDIR:-/tmp}/ra8_uart_scrape.XXXXXX")"
  _ra8_uart_reader_pid=""
  tmp_dir="$_ra8_uart_tmp"
  # shellcheck disable=SC2329  # invoked via EXIT/RETURN trap
  cleanup_uart_local() {
    if [ -n "${_ra8_uart_reader_pid:-}" ]; then
      kill "$_ra8_uart_reader_pid" 2>/dev/null || true
      wait "$_ra8_uart_reader_pid" 2>/dev/null || true
      _ra8_uart_reader_pid=""
    fi
    if [ -n "${_ra8_uart_tmp:-}" ]; then
      rm -rf "$_ra8_uart_tmp"
      _ra8_uart_tmp=""
    fi
  }
  trap cleanup_uart_local EXIT RETURN

  stripped_hex="${tmp_dir}/firmware_mram.hex"
  cmd_file="${tmp_dir}/flash.jlink"
  jlink_log="${tmp_dir}/jlink.log"
  uart_log="${tmp_dir}/uart.log"

  if objcopy_bin="$(find_objcopy)"; then
    "$objcopy_bin" --remove-section=.option_setting* -O ihex "$target_elf" "$stripped_hex"
  elif [ -f "${target_elf%.elf}.hex" ]; then
    cp -f "${target_elf%.elf}.hex" "$stripped_hex"
  else
    printf 'uart_scrape.sh: arm-none-eabi-objcopy not found to convert ELF %s\n' "$target_elf" >&2
    return 2
  fi

  cat >"$cmd_file" <<EOF
device ${jlink_device}
si SWD
speed 1000
connect
halt
w2 0x4001E3FA 0xA502
w1 0x4001EA90 0x00
w2 0x4001E3FA 0xA500
loadfile ${stripped_hex}
r
g
q
EOF

  if [ "${RA8_UART_SKIP_STTY:-0}" != "1" ]; then
    stty -F "$serial_dev" "$baud" raw -echo
  fi
  : >"$uart_log"
  dd if="$serial_dev" iflag=nonblock of=/dev/null count=4 bs=1024 2>/dev/null || true

  if command -v stdbuf >/dev/null 2>&1; then
    stdbuf -o0 cat "$serial_dev" >"$uart_log" 2>/dev/null &
  else
    cat "$serial_dev" >"$uart_log" 2>/dev/null &
  fi
  _ra8_uart_reader_pid=$!
  sleep 0.2

  run_jlink "$cmd_file" "$jlink_log"

  if grep -qE '\*\*\*\*\*\* Error|Cannot connect to the probe|could not be halted|RAMCode did not respond|Writing target memory failed' "$jlink_log"; then
    printf 'uart_scrape.sh: J-Link error while flashing %s:\n' "$target_elf" >&2
    tail -n 20 "$jlink_log" >&2
    return 1
  fi
  if ! grep -qE 'Programming flash.*Done\.|Skipped\. Contents already match' "$jlink_log"; then
    printf 'uart_scrape.sh: J-Link flash completion marker missing for %s:\n' "$target_elf" >&2
    tail -n 20 "$jlink_log" >&2
    return 1
  fi

  local deadline_ds=$((timeout_s * 10)) elapsed=0 matched=0
  while [ "$elapsed" -lt "$deadline_ds" ]; do
    if grep -qF -- "$expect" "$uart_log" 2>/dev/null; then
      matched=1
      break
    fi
    sleep 0.1
    elapsed=$((elapsed + 1))
  done

  kill "$_ra8_uart_reader_pid" 2>/dev/null || true
  wait "$_ra8_uart_reader_pid" 2>/dev/null || true
  _ra8_uart_reader_pid=""

  printf -- '--- captured UART (%s) ---\n' "$serial_dev"
  head -n 20 "$uart_log" | sed 's/\r/\\r/g; s/^/[uart] /'
  printf -- '--- end ---\n'

  if [ -n "$expect_negative" ]; then
    local neg_hit
    neg_hit="$(grep -iE -- "$expect_negative" "$uart_log" | head -n 3 || true)"
    if [ -n "$neg_hit" ]; then
      printf 'uart_scrape.sh: FAIL matched expect-negative=%s\n' "$expect_negative" >&2
      printf '%s\n' "$neg_hit" >&2
      return 1
    fi
  fi

  if [ "$matched" -eq 1 ]; then
    printf 'uart_scrape.sh: PASS saw %s\n' "$expect"
    return 0
  fi

  printf 'uart_scrape.sh: FAIL did not see %s within %ss\n' "$expect" "$timeout_s" >&2
  return 1
}

run_selftest() {
  _ra8_uart_st_tmp="$(mktemp -d "${TMPDIR:-/tmp}/ra8_uart_st.XXXXXX")"
  _ra8_uart_st_pid=""
  local tmp_dir="$_ra8_uart_st_tmp"
  # shellcheck disable=SC2329  # invoked via EXIT/RETURN trap
  cleanup_uart_st() {
    if [ -n "${_ra8_uart_st_pid:-}" ]; then
      kill "$_ra8_uart_st_pid" 2>/dev/null || true
      wait "$_ra8_uart_st_pid" 2>/dev/null || true
      _ra8_uart_st_pid=""
    fi
    if [ -n "${_ra8_uart_st_tmp:-}" ]; then
      rm -rf "$_ra8_uart_st_tmp"
      _ra8_uart_st_tmp=""
    fi
  }
  trap cleanup_uart_st EXIT RETURN

  local fake_elf="${tmp_dir}/app.elf"
  local fake_objcopy="${tmp_dir}/objcopy"
  local fake_jlink="${tmp_dir}/jlink"
  local pty_info="${tmp_dir}/pty.txt"

  printf 'FAKE-ELF' >"$fake_elf"
  cat >"$fake_objcopy" <<'EOF'
#!/bin/sh
out=""
for arg in "$@"; do
  out="$arg"
done
printf ':00000001FF\n' >"$out"
EOF
  chmod +x "$fake_objcopy"

  cat >"$fake_jlink" <<'EOF'
#!/bin/sh
echo "Programming flash...Done."
exit 0
EOF
  chmod +x "$fake_jlink"

  # Spawn a helper holding a PTY pair and writing payload once a reader attaches.
  start_pty_emitter() {
    local msg="$1" info_file="$2"
    python3 - "$msg" "$info_file" <<'PY' >/dev/null 2>&1 &
import os, pty, sys, time
msg = sys.argv[1].encode("utf-8")
info = sys.argv[2]
master, slave = pty.openpty()
slave_name = os.ttyname(slave)
with open(info, "w") as f:
    f.write(slave_name)
time.sleep(0.35)
os.write(master, msg)
time.sleep(2.5)
os.close(master)
os.close(slave)
PY
    _ra8_uart_st_pid=$!
    local tries=0
    while [ ! -s "$info_file" ] && [ "$tries" -lt 100 ]; do
      sleep 0.05
      tries=$((tries + 1))
    done
  }

  # 1. Positive banner arrives -> PASS
  rm -f "$pty_info"
  start_pty_emitter $'hello, ra8d2!\r\n' "$pty_info"
  local tty_dev
  tty_dev="$(cat "$pty_info")"
  RA8_HIL_LOCAL=1 RA8_UART_SKIP_STTY=1 RA8_OBJCOPY="$fake_objcopy" RA8_JLINK_EXE="$fake_jlink" \
    "$0" --board ek-ra8d2 --serial 000000000001 --elf "$fake_elf" --expect "hello, ra8d2!" \
    --expect-negative "HardFault|FAIL" --timeout 3 --serial-dev "$tty_dev" >/dev/null
  kill "$_ra8_uart_st_pid" 2>/dev/null || true
  wait "$_ra8_uart_st_pid" 2>/dev/null || true
  _ra8_uart_st_pid=""

  # 2. Both positive and negative banner arrive -> FAIL
  rm -f "$pty_info"
  start_pty_emitter $'hello, ra8d2!\r\nHardFault detected\r\n' "$pty_info"
  tty_dev="$(cat "$pty_info")"
  if RA8_HIL_LOCAL=1 RA8_UART_SKIP_STTY=1 RA8_OBJCOPY="$fake_objcopy" RA8_JLINK_EXE="$fake_jlink" \
    "$0" --board ek-ra8d2 --serial 000000000001 --elf "$fake_elf" --expect "hello, ra8d2!" \
    --expect-negative "HardFault|FAIL" --timeout 3 --serial-dev "$tty_dev" >/dev/null 2>&1; then
    echo "FAIL: negative regex did not reject matching output" >&2
    return 1
  fi
  kill "$_ra8_uart_st_pid" 2>/dev/null || true
  wait "$_ra8_uart_st_pid" 2>/dev/null || true
  _ra8_uart_st_pid=""

  # 3. Missing expected banner -> timeout FAIL
  rm -f "$pty_info"
  start_pty_emitter $'booting...\r\n' "$pty_info"
  tty_dev="$(cat "$pty_info")"
  if RA8_HIL_LOCAL=1 RA8_UART_SKIP_STTY=1 RA8_OBJCOPY="$fake_objcopy" RA8_JLINK_EXE="$fake_jlink" \
    "$0" --board ek-ra8d2 --serial 000000000001 --elf "$fake_elf" --expect "hello, ra8d2!" \
    --timeout 1 --serial-dev "$tty_dev" >/dev/null 2>&1; then
    echo "FAIL: timeout did not fail when expected banner was absent" >&2
    return 1
  fi
  kill "$_ra8_uart_st_pid" 2>/dev/null || true
  wait "$_ra8_uart_st_pid" 2>/dev/null || true
  _ra8_uart_st_pid=""

  # 4. Missing value for --expect-negative must exit cleanly with usage code 2.
  local rc=0
  "$0" --elf "$fake_elf" --expect "hello, ra8d2!" --expect-negative >/dev/null 2>&1 || rc=$?
  if [ "$rc" -ne 2 ]; then
    echo "FAIL: missing --expect-negative value exited $rc (expected 2)" >&2
    return 1
  fi

  echo "uart_scrape.sh --selftest: PASS (positive match, negative-regex reject, timeout reject, arg validation)"
}

elf_path=""
expect=""
expect_negative="${HIL_EXPECT_NEGATIVE:-}"
timeout_s="10"
baud="115200"
board="${RA8_HIL_BOARD:-ek-ra8d2}"
serial="${RA8_HIL_SERIAL:-}"
serial_dev="${RA8_HIL_UART_DEV:-}"
short_ok="${HIL_EXPECT_SHORT_OK:-0}"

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
      if [ "$#" -lt 2 ]; then
        printf 'uart_scrape.sh: %s requires a value\n' "$1" >&2
        exit 2
      fi
      expect_negative="$2"
      shift 2
      ;;
    --timeout)
      require_arg "$1" "${2:-}"
      timeout_s="$2"
      shift 2
      ;;
    --baud)
      require_arg "$1" "${2:-}"
      baud="$2"
      shift 2
      ;;
    --serial-dev | --uart)
      require_arg "$1" "${2:-}"
      serial_dev="$2"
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
      short_ok="1"
      shift
      ;;
    *)
      printf 'uart_scrape.sh: unknown argument: %s\n' "$1" >&2
      usage >&2
      exit 2
      ;;
  esac
done

if [ -z "$elf_path" ] || [ -z "$expect" ]; then
  printf 'uart_scrape.sh: --elf and --expect are required\n' >&2
  usage >&2
  exit 2
fi

if [ ! -f "$elf_path" ]; then
  printf 'uart_scrape.sh: ELF not found: %s\n' "$elf_path" >&2
  exit 1
fi

if ! [[ "$timeout_s" =~ ^[0-9]+$ ]] || [ "$timeout_s" -lt 1 ] || [ "$timeout_s" -gt 3600 ]; then
  printf 'uart_scrape.sh: invalid --timeout: %s\n' "$timeout_s" >&2
  exit 2
fi
if ! [[ "$baud" =~ ^[0-9]+$ ]] || [ "$baud" -lt 1200 ] || [ "$baud" -gt 4000000 ]; then
  printf 'uart_scrape.sh: invalid --baud: %s\n' "$baud" >&2
  exit 2
fi
if [ "$short_ok" != "1" ] && [ "${#expect}" -lt 12 ]; then
  printf 'uart_scrape.sh: --expect=%s is shorter than 12 chars (pass --short-ok if intentional)\n' "$expect" >&2
  exit 2
fi

if [ -z "$serial" ]; then
  case "$board" in
    ek-ra8d2) serial="${RA8_HIL_SERIAL_EK_RA8D2:-${JLINK_SN:-}}" ;;
    fpb-ra8e1) serial="${RA8_HIL_SERIAL_FPB_RA8E1:-${JLINK_SN:-}}" ;;
    fpb-ra4t1) serial="${RA8_HIL_SERIAL_FPB_RA4T1:-${JLINK_SN:-}}" ;;
    *)
      printf 'uart_scrape.sh: unknown board %s (specify --serial)\n' "$board" >&2
      exit 2
      ;;
  esac
fi

if [ -z "$serial" ]; then
  printf 'uart_scrape.sh: J-Link serial required for board %s (pass --serial or set RA8_HIL_SERIAL / JLINK_SN)\n' "$board" >&2
  exit 2
fi

if [ -z "$serial_dev" ]; then
  if [ "$board" = "ek-ra8d2" ] && [ -n "${RA8_CONSOLE_TTY:-}" ]; then
    serial_dev="${RA8_CONSOLE_TTY}"
  else
    printf 'uart_scrape.sh: --serial-dev is required for board %s (or set RA8_CONSOLE_TTY)\n' "$board" >&2
    exit 2
  fi
fi

is_local_pi=0
if [ "${RA8_HIL_LOCAL:-0}" = "1" ] || [ -n "${RA8_JLINK_EXE:-}" ] || { command -v JLinkExe >/dev/null 2>&1 && [ -d /etc/ra8-ci ]; }; then
  is_local_pi=1
fi

if [ "$is_local_pi" -eq 1 ]; then
  run_local_scrape "$elf_path"
  exit $?
fi

pi_host="${PI_HOST:-}"
if [ -z "$pi_host" ]; then
  printf 'uart_scrape.sh: PI_HOST is required for remote HIL execution (or set RA8_HIL_LOCAL=1)\n' >&2
  exit 2
fi

remote_elf="$(ssh -n "$pi_host" "mktemp /tmp/ra8-hil-uart.XXXXXX.elf")"
printf -v quoted_remote_elf '%q' "$remote_elf"
# shellcheck disable=SC2329  # invoked via EXIT/INT/TERM trap
cleanup_remote() {
  # shellcheck disable=SC2029  # quoted_remote_elf is escaped locally via printf %q
  ssh -n "$pi_host" "rm -f -- $quoted_remote_elf" >/dev/null 2>&1 || true
}
trap cleanup_remote EXIT INT TERM

scp -q "$elf_path" "${pi_host}:${remote_elf}"
remote_args=(
  --board "$board"
  --serial "$serial"
  --serial-dev "$serial_dev"
  --elf "$remote_elf"
  --expect "$expect"
  --timeout "$timeout_s"
  --baud "$baud"
)
[ -n "$expect_negative" ] && remote_args+=(--expect-negative "$expect_negative")
[ "$short_ok" = "1" ] && remote_args+=(--short-ok)
printf -v quoted_args '%q ' "${remote_args[@]}"
# shellcheck disable=SC2029  # quoted_args is escaped locally via printf %q
ssh "$pi_host" "RA8_HIL_LOCAL=1 /bin/bash -p -s -- $quoted_args" <"$0"
