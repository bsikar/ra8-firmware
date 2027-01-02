#!/bin/bash -p
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
# SHEBANG-SECURITY: -p blocks BASH_ENV and exported-function startup injection.
#
# Flash an ELF image via native `ra8_probe` (with Option-Setting/OTP safety fence)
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
  --serial-dev <path>           Serial device path (default for ek-ra8d2 probe VCOM)
  --board <id>                  Board ID (ek-ra8d2, fpb-ra8e1, fpb-ra4t1)
  --serial <sn>                 Override probe USB serial number
  --speed <khz>                 SWD clock speed in kHz for ra8_probe flash (default: 4000)
  --no-verify                   Skip readback verify during ra8_probe flash
  --diag-out <path>             Write SWD failure diagnostic JSON/text to path on failure
  --no-diag                     Disable automatic SWD crash/register capture on failure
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

resolve_probe_bin() {
  if [ -n "${RA8_PROBE_BIN:-}" ]; then
    if [ -x "$RA8_PROBE_BIN" ] || command -v "$RA8_PROBE_BIN" >/dev/null 2>&1; then
      printf '%s\n' "$RA8_PROBE_BIN"
      return 0
    fi
    printf 'uart_scrape.sh: RA8_PROBE_BIN not executable: %s\n' "$RA8_PROBE_BIN" >&2
    return 2
  fi
  if [ -x /usr/local/bin/ra8_probe ]; then
    printf '/usr/local/bin/ra8_probe\n'
    return 0
  fi
  if command -v ra8_probe >/dev/null 2>&1; then
    command -v ra8_probe
    return 0
  fi
  printf 'uart_scrape.sh: ra8_probe not found in /usr/local/bin/ra8_probe or PATH (set RA8_PROBE_BIN)\n' >&2
  return 2
}

run_probe_cmd() {
  local timeout_lim="$1" log_file="$2"
  shift 2
  local probe_bin=""
  probe_bin="$(resolve_probe_bin)" || return $?
  local -a cmd=("$probe_bin" "$@")

  if [ -z "${RA8_PROBE_BIN:-}" ]; then
    if id -nG 2>/dev/null | grep -qw "ra8-probe" || [ "$(id -u)" -eq 0 ]; then
      :
    elif sudo -n true >/dev/null 2>&1; then
      cmd=(sudo -n "${cmd[@]}")
    fi
  fi

  local rc=0
  if [ "$timeout_lim" -gt 0 ] && command -v timeout >/dev/null 2>&1; then
    timeout "${timeout_lim}s" "${cmd[@]}" >"$log_file" 2>&1 || rc=$?
  else
    "${cmd[@]}" >"$log_file" 2>&1 || rc=$?
  fi
  return "$rc"
}

run_probe_flash() {
  local target_elf="$1" probe_target="$2" log_file="$3"
  local -a args=(flash "$target_elf" --target "$probe_target" --serial "$serial" --speed "$swd_speed_khz")
  if [ "$flash_no_verify" = "1" ]; then
    args+=(--no-verify)
  else
    args+=(--verify)
  fi
  args+=(--reset --run)
  run_probe_cmd 60 "$log_file" "${args[@]}"
}

capture_swd_failure_diag() {
  local probe_target="$1" tmp_dir="$2" reason="$3"
  if [ "$capture_diag" != "1" ]; then
    return 0
  fi
  if ! resolve_probe_bin >/dev/null 2>&1; then
    return 0
  fi

  local fd_log="${tmp_dir}/swd_fault_dump.log"
  local info_log="${tmp_dir}/swd_info.log"
  local scb_log="${tmp_dir}/swd_scb.log"
  local dhcsr_log="${tmp_dir}/swd_dhcsr.log"
  local diag_json="${tmp_dir}/swd_diag.json"
  local fd_rc=0

  run_probe_cmd 10 "$fd_log" fault-dump --target "$probe_target" --serial "$serial" --core all --resume --json || fd_rc=$?
  if [ "$fd_rc" -eq 0 ] && [ -s "$fd_log" ] && python3 -c 'import json, sys; json.load(open(sys.argv[1]))' "$fd_log" >/dev/null 2>&1; then
    cp -f "$fd_log" "$diag_json"
    printf -- '--- SWD fault-dump (ra8_probe, reason=%s) ---\n' "$reason" >&2
    cat "$diag_json" >&2
    printf -- '\n--- end SWD fault-dump ---\n' >&2
  else
    local info_rc=0 scb_rc=0 dhcsr_rc=0
    run_probe_cmd 10 "$info_log" info --target "$probe_target" --serial "$serial" --json || info_rc=$?
    run_probe_cmd 10 "$scb_log" memprobe read32 0xE000ED24 7 --target "$probe_target" --serial "$serial" --json || scb_rc=$?
    run_probe_cmd 10 "$dhcsr_log" memprobe read32 0xE000EDF0 1 --target "$probe_target" --serial "$serial" --json || dhcsr_rc=$?

    python3 - "$board" "$probe_target" "$serial" "$reason" "$info_log" "$info_rc" "$scb_log" "$scb_rc" "$dhcsr_log" "$dhcsr_rc" "$diag_json" <<'PY' >&2 || true
import json
import sys
from pathlib import Path

board, target, serial, reason = sys.argv[1:5]
info_path, info_rc = Path(sys.argv[5]), int(sys.argv[6])
scb_path, scb_rc = Path(sys.argv[7]), int(sys.argv[8])
dhcsr_path, dhcsr_rc = Path(sys.argv[9]), int(sys.argv[10])
out_path = Path(sys.argv[11])

def read_json_or_raw(p: Path):
    if not p.is_file():
        return None
    raw = p.read_text(encoding="utf-8", errors="replace").strip()
    if not raw:
        return None
    try:
        return json.loads(raw)
    except json.JSONDecodeError:
        return {"raw": raw}

def extract_words(obj):
    if isinstance(obj, dict):
        for k in ("words", "values", "data"):
            val = obj.get(k)
            if isinstance(val, list):
                return val
        if "value" in obj and isinstance(obj["value"], int):
            return [obj["value"]]
    return []

info_obj = read_json_or_raw(info_path)
scb_obj = read_json_or_raw(scb_path)
dhcsr_obj = read_json_or_raw(dhcsr_path)

scb_names = ["SHCSR", "CFSR", "HFSR", "DFSR", "MMFAR", "BFAR", "AFSR"]
scb_words = extract_words(scb_obj)
scb_regs = {}
for idx, name in enumerate(scb_names):
    if idx < len(scb_words):
        w = scb_words[idx]
        scb_regs[name] = f"0x{w:08X}" if isinstance(w, int) else str(w)

dhcsr_words = extract_words(dhcsr_obj)
dhcsr_val = None
if dhcsr_words:
    w0 = dhcsr_words[0]
    dhcsr_val = f"0x{w0:08X}" if isinstance(w0, int) else str(w0)

payload = {
    "source": "ra8_probe_info_memprobe",
    "board": board,
    "target": target,
    "serial": serial,
    "reason": reason,
    "info_rc": info_rc,
    "info": info_obj,
    "scb_rc": scb_rc,
    "scb_fault_regs": scb_regs,
    "dhcsr_rc": dhcsr_rc,
    "dhcsr": dhcsr_val,
}
if not scb_regs and scb_obj is not None:
    payload["scb_raw"] = scb_obj
if dhcsr_val is None and dhcsr_obj is not None:
    payload["dhcsr_raw"] = dhcsr_obj

rendered = json.dumps(payload, indent=2)
out_path.write_text(rendered + "\n", encoding="utf-8")

print(f"--- SWD failure diagnostics (ra8_probe, reason={reason}) ---")
if scb_regs or dhcsr_val:
    summary_parts = []
    if dhcsr_val:
        summary_parts.append(f"DHCSR={dhcsr_val}")
    for k in ("CFSR", "HFSR", "DFSR", "MMFAR", "BFAR", "SHCSR", "AFSR"):
        if k in scb_regs:
            summary_parts.append(f"{k}={scb_regs[k]}")
    print("[swd-diag] " + " ".join(summary_parts))
print(rendered)
print("--- end SWD failure diagnostics ---")
PY
  fi

  if [ -n "$diag_out" ] && [ -f "$diag_json" ]; then
    mkdir -p "$(dirname -- "$diag_out")"
    cp -f "$diag_json" "$diag_out"
  fi
}

run_local_scrape() {
  local target_elf="$1"
  local tmp_dir="" probe_log="" uart_log="" ready_file="" flash_done_file="" verdict_file="" probe_target=""

  case "$board" in
    ek-ra8d2 | ra8d2) probe_target="ra8d2" ;;
    fpb-ra8e1 | ra8e1) probe_target="ra8e1" ;;
    fpb-ra4t1 | ra4t1) probe_target="ra4t1" ;;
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

  probe_log="${tmp_dir}/probe.log"
  uart_log="${tmp_dir}/uart.log"
  ready_file="${tmp_dir}/reader.ready"
  flash_done_file="${tmp_dir}/flash.done"
  verdict_file="${tmp_dir}/reader.verdict"

  if [ "${RA8_UART_SKIP_STTY:-0}" != "1" ]; then
    stty -F "$serial_dev" "$baud" raw -echo
  fi
  : >"$uart_log"

  # Event-driven select() serial reader: opens and drains the UART before flashing,
  # signals ready without blind sleep, arms deadline on SIGUSR1/flash_done, and
  # exits immediately on expected banner or expect-negative match.
  python3 - "$serial_dev" "$uart_log" "$ready_file" "$flash_done_file" "$verdict_file" "$expect" "$expect_negative" "$timeout_s" <<'PY' &
import errno
import os
import re
import select
import signal
import sys
import time
from pathlib import Path

serial_dev = sys.argv[1]
uart_log = Path(sys.argv[2])
ready_file = Path(sys.argv[3])
flash_done_file = Path(sys.argv[4])
verdict_file = Path(sys.argv[5])
expect = sys.argv[6]
expect_negative = sys.argv[7]
timeout_s = float(sys.argv[8])

neg_re = re.compile(expect_negative, re.IGNORECASE) if expect_negative else None
flash_signaled = False

def _on_usr1(_signum, _frame):
    global flash_signaled
    flash_signaled = True

signal.signal(signal.SIGUSR1, _on_usr1)

fd = os.open(serial_dev, os.O_RDONLY | os.O_NOCTTY | os.O_NONBLOCK)
try:
    for _ in range(16):
        try:
            chunk = os.read(fd, 4096)
            if not chunk:
                break
        except BlockingIOError:
            break
        except OSError as exc:
            if exc.errno in (errno.EAGAIN, errno.EWOULDBLOCK):
                break
            raise

    ready_file.write_text("1", encoding="utf-8")

    buf_chunks = []
    deadline = None
    grace_end = None
    seen_expect = False
    seen_negative = False

    with uart_log.open("ab", buffering=0) as log_fh:
        while True:
            now = time.monotonic()
            if deadline is None and (flash_signaled or flash_done_file.exists()):
                deadline = now + timeout_s

            if deadline is not None:
                text = "".join(buf_chunks)
                if neg_re is not None and not seen_negative and neg_re.search(text):
                    seen_negative = True
                    grace_end = min(deadline, now + 0.05)
                elif not seen_expect and expect in text:
                    seen_expect = True
                    if neg_re is not None:
                        grace_end = min(deadline, now + 0.05)
                    else:
                        verdict_file.write_text("PASS\n", encoding="utf-8")
                        break

                if grace_end is not None and now >= grace_end:
                    text = "".join(buf_chunks)
                    if neg_re is not None and neg_re.search(text):
                        verdict_file.write_text("NEGATIVE\n", encoding="utf-8")
                    elif seen_expect:
                        verdict_file.write_text("PASS\n", encoding="utf-8")
                    else:
                        verdict_file.write_text("TIMEOUT\n", encoding="utf-8")
                    break

                if now >= deadline:
                    text = "".join(buf_chunks)
                    if neg_re is not None and neg_re.search(text):
                        verdict_file.write_text("NEGATIVE\n", encoding="utf-8")
                    elif expect in text:
                        verdict_file.write_text("PASS\n", encoding="utf-8")
                    else:
                        verdict_file.write_text("TIMEOUT\n", encoding="utf-8")
                    break

                target_end = grace_end if grace_end is not None else deadline
                wait_s = max(0.0, min(0.25, target_end - now))
            else:
                wait_s = 0.05

            try:
                rlist, _, _ = select.select([fd], [], [], wait_s)
            except InterruptedError:
                continue

            if not rlist:
                continue

            try:
                data = os.read(fd, 4096)
            except BlockingIOError:
                continue
            except OSError as exc:
                if exc.errno in (errno.EAGAIN, errno.EWOULDBLOCK, errno.EINTR):
                    continue
                if exc.errno == errno.EIO:
                    if deadline is not None:
                        text = "".join(buf_chunks)
                        if neg_re is not None and neg_re.search(text):
                            verdict_file.write_text("NEGATIVE\n", encoding="utf-8")
                        elif expect in text:
                            verdict_file.write_text("PASS\n", encoding="utf-8")
                        else:
                            verdict_file.write_text("TIMEOUT\n", encoding="utf-8")
                        break
                    time.sleep(0.02)
                    continue
                raise

            if not data:
                time.sleep(0.01)
                continue

            log_fh.write(data)
            buf_chunks.append(data.decode("utf-8", errors="replace"))
finally:
    os.close(fd)
PY
  _ra8_uart_reader_pid=$!

  local ready_tries=0
  while [ ! -f "$ready_file" ] && [ "$ready_tries" -lt 200 ]; do
    if ! kill -0 "$_ra8_uart_reader_pid" 2>/dev/null; then
      printf 'uart_scrape.sh: serial reader exited before ready on %s\n' "$serial_dev" >&2
      return 1
    fi
    sleep 0.01
    ready_tries=$((ready_tries + 1))
  done

  local flash_rc=0
  run_probe_flash "$target_elf" "$probe_target" "$probe_log" || flash_rc=$?
  if [ "$flash_rc" -ne 0 ]; then
    printf 'uart_scrape.sh: ra8_probe flash error (rc=%d) while flashing %s:\n' "$flash_rc" "$target_elf" >&2
    tail -n 20 "$probe_log" >&2
    return 1
  fi

  : >"$flash_done_file"
  kill -USR1 "$_ra8_uart_reader_pid" 2>/dev/null || true
  wait "$_ra8_uart_reader_pid" 2>/dev/null || true
  _ra8_uart_reader_pid=""

  local verdict=""
  if [ -f "$verdict_file" ]; then
    IFS= read -r verdict <"$verdict_file" || true
  fi

  printf -- '--- captured UART (%s) ---\n' "$serial_dev"
  head -n 20 "$uart_log" | sed 's/\r/\\r/g; s/^/[uart] /'
  printf -- '--- end ---\n'

  if [ -n "$expect_negative" ]; then
    local neg_hit
    neg_hit="$(grep -iE -- "$expect_negative" "$uart_log" | head -n 3 || true)"
    if [ -n "$neg_hit" ] || [ "$verdict" = "NEGATIVE" ]; then
      printf 'uart_scrape.sh: FAIL matched expect-negative=%s\n' "$expect_negative" >&2
      [ -n "$neg_hit" ] && printf '%s\n' "$neg_hit" >&2
      capture_swd_failure_diag "$probe_target" "$tmp_dir" "expect_negative"
      return 1
    fi
  fi

  if [ "$verdict" = "PASS" ] || grep -qF -- "$expect" "$uart_log" 2>/dev/null; then
    printf 'uart_scrape.sh: PASS saw %s\n' "$expect"
    return 0
  fi

  printf 'uart_scrape.sh: FAIL did not see %s within %ss\n' "$expect" "$timeout_s" >&2
  capture_swd_failure_diag "$probe_target" "$tmp_dir" "timeout"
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
  local fake_probe="${tmp_dir}/fake_probe"
  local pty_info="${tmp_dir}/pty.txt"

  printf 'FAKE-ELF' >"$fake_elf"
  cat >"$fake_probe" <<'EOF'
#!/bin/sh
cmd="${1:-}"
if [ -n "${FAKE_PROBE_CALL_LOG:-}" ]; then
  printf '%s\n' "$*" >>"${FAKE_PROBE_CALL_LOG}"
fi
case "$cmd" in
  flash)
    echo "flashed 4096 bytes (1 segments, stripped=0) to ra8d2"
    exit "${FAKE_PROBE_RC:-0}"
    ;;
  fault-dump)
    if [ "${FAKE_PROBE_FAULT_DUMP:-0}" = "1" ]; then
      printf '{"pc":"0x02001234","lr":"0x02001201","cfsr":"0x00000082","hfsr":"0x40000000"}\n'
      exit 0
    fi
    echo "ra8_probe: unknown command fault-dump" >&2
    exit 2
    ;;
  info)
    printf '{"target":"ra8d2","vtref_mv":3300,"cpuid":"0x411FD231","lockup":true}\n'
    exit 0
    ;;
  memprobe)
    if [ "${3:-}" = "0xE000ED24" ]; then
      printf '{"addr":3758157092,"words":[0,130,1073741824,0,536870912,536870912,0]}\n'
      exit 0
    fi
    printf '{"addr":3758157296,"words":[268435457]}\n'
    exit 0
    ;;
  *)
    exit 0
    ;;
esac
EOF
  chmod +x "$fake_probe"

  # Spawn a helper holding a PTY pair and writing payload once a reader attaches.
  start_pty_emitter() {
    local msg="$1" info_file="$2"
    python3 - "$msg" "$info_file" <<'PY' >/dev/null 2>&1 &
import os, pty, sys, time
msg = sys.argv[1].encode("utf-8")
info = sys.argv[2]
host_fd, peer_fd = pty.openpty()
peer_name = os.ttyname(peer_fd)
with open(info, "w") as f:
    f.write(peer_name)
time.sleep(0.25)
os.write(host_fd, msg)
time.sleep(2.5)
os.close(host_fd)
os.close(peer_fd)
PY
    _ra8_uart_st_pid=$!
    local tries=0
    while [ ! -s "$info_file" ] && [ "$tries" -lt 100 ]; do
      sleep 0.05
      tries=$((tries + 1))
    done
  }

  # 1. Positive banner arrives -> PASS (and flash uses --speed 4000)
  rm -f "$pty_info"
  local call_log1="${tmp_dir}/calls1.log"
  start_pty_emitter $'hello, ra8d2!\r\n' "$pty_info"
  local tty_dev
  tty_dev="$(cat "$pty_info")"
  RA8_HIL_LOCAL=1 RA8_UART_SKIP_STTY=1 RA8_PROBE_BIN="$fake_probe" FAKE_PROBE_CALL_LOG="$call_log1" \
    "$0" --board ek-ra8d2 --serial 000000000001 --elf "$fake_elf" --expect "hello, ra8d2!" \
    --expect-negative "HardFault|FAIL" --timeout 3 --serial-dev "$tty_dev" >/dev/null
  grep -qF -- "--speed 4000" "$call_log1" || {
    echo "FAIL: flash command did not include --speed 4000" >&2
    return 1
  }
  kill "$_ra8_uart_st_pid" 2>/dev/null || true
  wait "$_ra8_uart_st_pid" 2>/dev/null || true
  _ra8_uart_st_pid=""

  # 2. Both positive and negative banner arrive -> FAIL (fast, before full timeout)
  rm -f "$pty_info"
  start_pty_emitter $'hello, ra8d2!\r\nHardFault detected\r\n' "$pty_info"
  tty_dev="$(cat "$pty_info")"
  if RA8_HIL_LOCAL=1 RA8_UART_SKIP_STTY=1 RA8_PROBE_BIN="$fake_probe" \
    "$0" --board ek-ra8d2 --serial 000000000001 --elf "$fake_elf" --expect "hello, ra8d2!" \
    --expect-negative "HardFault|FAIL" --timeout 5 --serial-dev "$tty_dev" >/dev/null 2>&1; then
    echo "FAIL: negative regex did not reject matching output" >&2
    return 1
  fi
  kill "$_ra8_uart_st_pid" 2>/dev/null || true
  wait "$_ra8_uart_st_pid" 2>/dev/null || true
  _ra8_uart_st_pid=""

  # 3. Missing expected banner -> timeout FAIL + ra8_probe 0.1.3 fallback SWD diagnostics captured
  rm -f "$pty_info"
  local diag_fallback="${tmp_dir}/diag_fallback.json"
  local call_log3="${tmp_dir}/calls3.log"
  start_pty_emitter $'booting...\r\n' "$pty_info"
  tty_dev="$(cat "$pty_info")"
  if RA8_HIL_LOCAL=1 RA8_UART_SKIP_STTY=1 RA8_PROBE_BIN="$fake_probe" FAKE_PROBE_CALL_LOG="$call_log3" \
    "$0" --board ek-ra8d2 --serial 000000000001 --elf "$fake_elf" --expect "hello, ra8d2!" \
    --timeout 1 --serial-dev "$tty_dev" --diag-out "$diag_fallback" >/dev/null 2>&1; then
    echo "FAIL: timeout did not fail when expected banner was absent" >&2
    return 1
  fi
  python3 - "$diag_fallback" <<'PY'
import json, sys
from pathlib import Path
d = json.loads(Path(sys.argv[1]).read_text())
assert d["source"] == "ra8_probe_info_memprobe", d
assert d["scb_fault_regs"]["CFSR"] == "0x00000082", d
assert d["scb_fault_regs"]["HFSR"] == "0x40000000", d
assert d["dhcsr"] == "0x10000001", d
PY
  kill "$_ra8_uart_st_pid" 2>/dev/null || true
  wait "$_ra8_uart_st_pid" 2>/dev/null || true
  _ra8_uart_st_pid=""

  # 3b. Failure with ra8_probe 0.1.4 fault-dump support -> captures fault-dump JSON directly
  rm -f "$pty_info"
  local diag_fd="${tmp_dir}/diag_fd.json"
  start_pty_emitter $'HardFault in test\r\n' "$pty_info"
  tty_dev="$(cat "$pty_info")"
  if RA8_HIL_LOCAL=1 RA8_UART_SKIP_STTY=1 RA8_PROBE_BIN="$fake_probe" FAKE_PROBE_FAULT_DUMP=1 \
    "$0" --board ek-ra8d2 --serial 000000000001 --elf "$fake_elf" --expect "hello, ra8d2!" \
    --expect-negative "HardFault" --timeout 5 --serial-dev "$tty_dev" --diag-out "$diag_fd" >/dev/null 2>&1; then
    echo "FAIL: negative match with fault-dump did not fail" >&2
    return 1
  fi
  python3 - "$diag_fd" <<'PY'
import json, sys
from pathlib import Path
d = json.loads(Path(sys.argv[1]).read_text())
assert d["pc"] == "0x02001234", d
assert d["cfsr"] == "0x00000082", d
PY
  kill "$_ra8_uart_st_pid" 2>/dev/null || true
  wait "$_ra8_uart_st_pid" 2>/dev/null || true
  _ra8_uart_st_pid=""

  # 4. ra8_probe flash safety-fence failure -> FAIL
  rm -f "$pty_info"
  start_pty_emitter $'hello, ra8d2!\r\n' "$pty_info"
  tty_dev="$(cat "$pty_info")"
  if RA8_HIL_LOCAL=1 RA8_UART_SKIP_STTY=1 RA8_PROBE_BIN="$fake_probe" FAKE_PROBE_RC=3 \
    "$0" --board ek-ra8d2 --serial 000000000001 --elf "$fake_elf" --expect "hello, ra8d2!" \
    --timeout 1 --serial-dev "$tty_dev" >/dev/null 2>&1; then
    echo "FAIL: ra8_probe safety-fence failure did not fail" >&2
    return 1
  fi
  kill "$_ra8_uart_st_pid" 2>/dev/null || true
  wait "$_ra8_uart_st_pid" 2>/dev/null || true
  _ra8_uart_st_pid=""

  # 5. Missing value for --expect-negative must exit cleanly with usage code 2.
  local rc=0
  "$0" --elf "$fake_elf" --expect "hello, ra8d2!" --expect-negative >/dev/null 2>&1 || rc=$?
  if [ "$rc" -ne 2 ]; then
    echo "FAIL: missing --expect-negative value exited $rc (expected 2)" >&2
    return 1
  fi

  echo "uart_scrape.sh --selftest: PASS (event-driven match, negative-regex fail-fast, timeout+SWD fallback diag, fault-dump diag, flash-fence reject, arg validation)"
}

elf_path=""
expect=""
expect_negative="${HIL_EXPECT_NEGATIVE:-}"
timeout_s="10"
baud="115200"
board="${RA8_HIL_BOARD:-ek-ra8d2}"
serial="${RA8_HIL_SERIAL:-}"
serial_dev="${RA8_HIL_UART_DEV:-}"
swd_speed_khz="${RA8_HIL_SWD_SPEED_KHZ:-4000}"
flash_no_verify="${RA8_HIL_FLASH_NO_VERIFY:-0}"
diag_out=""
capture_diag="${RA8_HIL_CAPTURE_DIAG_ON_FAIL:-1}"
short_ok="0"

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
    --speed)
      require_arg "$1" "${2:-}"
      swd_speed_khz="$2"
      shift 2
      ;;
    --no-verify)
      flash_no_verify="1"
      shift
      ;;
    --diag-out)
      require_arg "$1" "${2:-}"
      diag_out="$2"
      shift 2
      ;;
    --no-diag)
      capture_diag="0"
      shift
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
if ! [[ "$swd_speed_khz" =~ ^[0-9]+$ ]] || [ "$swd_speed_khz" -lt 100 ] || [ "$swd_speed_khz" -gt 50000 ]; then
  printf 'uart_scrape.sh: invalid --speed: %s\n' "$swd_speed_khz" >&2
  exit 2
fi
if [ "$short_ok" != "1" ] && [ "${#expect}" -lt 12 ]; then
  printf 'uart_scrape.sh: --expect=%s is shorter than 12 chars (pass --short-ok if intentional)\n' "$expect" >&2
  exit 2
fi

if [ -z "$serial" ]; then
  case "$board" in
    ek-ra8d2) serial="${RA8_HIL_SERIAL_EK_RA8D2:-${RA8_PROBE_SERIAL:-${JLINK_SN:-}}}" ;;
    fpb-ra8e1) serial="${RA8_HIL_SERIAL_FPB_RA8E1:-${RA8_PROBE_SERIAL:-${JLINK_SN:-}}}" ;;
    fpb-ra4t1) serial="${RA8_HIL_SERIAL_FPB_RA4T1:-${RA8_PROBE_SERIAL:-${JLINK_SN:-}}}" ;;
    *)
      printf 'uart_scrape.sh: unknown board %s (specify --serial)\n' "$board" >&2
      exit 2
      ;;
  esac
fi

if [ -z "$serial" ]; then
  printf 'uart_scrape.sh: probe serial required for board %s (pass --serial or set RA8_HIL_SERIAL / RA8_PROBE_SERIAL / JLINK_SN)\n' "$board" >&2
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
if [ "${RA8_HIL_LOCAL:-0}" = "1" ] || [ -n "${RA8_PROBE_BIN:-}" ] || { { [ -x /usr/local/bin/ra8_probe ] || command -v ra8_probe >/dev/null 2>&1; } && [ -d /etc/ra8-ci ]; }; then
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
  --speed "$swd_speed_khz"
)
[ -n "$expect_negative" ] && remote_args+=(--expect-negative "$expect_negative")
[ "$flash_no_verify" = "1" ] && remote_args+=(--no-verify)
[ "$capture_diag" = "0" ] && remote_args+=(--no-diag)
[ "$short_ok" = "1" ] && remote_args+=(--short-ok)
printf -v quoted_args '%q ' "${remote_args[@]}"
# shellcheck disable=SC2029  # quoted_args is escaped locally via printf %q
ssh "$pi_host" "RA8_HIL_LOCAL=1 /bin/bash -p -s -- $quoted_args" <"$0"
