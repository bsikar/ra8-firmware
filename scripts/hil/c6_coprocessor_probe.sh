#!/bin/bash -p
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
# SHEBANG-SECURITY: -p blocks BASH_ENV and exported-function startup injection.
#
# Pre-tier ESP32-C6 co-processor presence probe.
# Distinguishes:
#   0  = PRESENT (ESP32-C6 co-processor responded over esp-hosted SPI)
#   77 = ABSENT  (c6_spi_probe booted cleanly and confirmed no co-processor frame,
#                 or rig explicitly declared RA8_HIL_C6_ATTACHED=0)
#   78 = CONFIG_ERROR (invalid co-processor rig configuration)
#   1  = ERROR/FAIL (missing probe ELF, ra8_probe flash failure, HardFault, or probe crash)
#   2  = USAGE_ERROR (invalid arguments)
set -euo pipefail

script_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"

usage() {
  cat <<'EOF'
Usage: c6_coprocessor_probe.sh [options]
  --board <id>               Target board ID (default: ek-ra8d2)
  --lane <name>              HIL lane name (default: c6)
  --probe-case <id>          Canonical probe case ID (default: examples/ek_ra8d2/c6_spi_probe)
  --probe-elf <path>         Path to built c6_spi_probe ELF
  --uart-script <path>       UART scrape script path (default: sibling uart_scrape.sh)
  --serial-dev <path>        Optional UART serial device path
  --baud <rate>              UART baud rate (default: 115200)
  --timeout <seconds>        Probe timeout in seconds (default: 45)
  --expect <string>          Expected banner when co-processor is present
  --absent-pattern <regex>   Regex confirming clean co-processor absence
  --probe-cmd <path>         Optional external probe hook executable
  --selftest                 Run offline selftest suite
  -h, --help                 Show this help message
EOF
}

require_arg() {
  if [ "$#" -lt 2 ] || [ -z "${2:-}" ]; then
    printf 'c6_coprocessor_probe.sh: %s requires a value\n' "$1" >&2
    exit 2
  fi
}

run_selftest() {
  local tmp_dir fake_elf fake_uart fake_hook rc out
  tmp_dir="$(mktemp -d "${TMPDIR:-/tmp}/ra8_c6_probe_st.XXXXXX")"
  # shellcheck disable=SC2329  # invoked via RETURN trap
  cleanup_c6_st() {
    rm -rf "${_ra8_c6_st_tmp:-}"
  }
  _ra8_c6_st_tmp="$tmp_dir"
  trap cleanup_c6_st RETURN

  fake_elf="${tmp_dir}/c6_spi_probe.elf"
  printf 'FAKE-ELF\n' >"$fake_elf"

  fake_uart="${tmp_dir}/fake_uart.sh"
  cat >"$fake_uart" <<'UART_EOF'
#!/bin/bash -p
set -euo pipefail
case "${FAKE_UART_MODE:-present}" in
  present)
    echo "c6_probe: PASS esp-hosted link up mode=3"
    exit 0
    ;;
  absent)
    echo "c6_probe: EK-RA8D2 <-> ESP32-C6 esp-hosted SPI probe"
    echo "c6_probe: FAIL no esp-hosted frame mode=2 sck_hz=1000000 xfers=24 data=0 idle=0 badcsum=0"
    exit 1
    ;;
  hardfault)
    echo "c6_probe: FAIL no esp-hosted frame mode=2"
    echo "HardFault detected"
    exit 1
    ;;
  probe_err)
    echo "uart_scrape.sh: ra8_probe flash error (rc=1) while flashing c6_spi_probe.elf:" >&2
    exit 1
    ;;
  unknown_timeout)
    echo "uart_scrape.sh: FAIL did not see banner within 45s" >&2
    exit 1
    ;;
esac
UART_EOF
  chmod +x "$fake_uart"

  fake_hook="${tmp_dir}/fake_hook.sh"
  cat >"$fake_hook" <<'HOOK_EOF'
#!/bin/bash -p
exit "${FAKE_HOOK_RC:-0}"
HOOK_EOF
  chmod +x "$fake_hook"

  # 1. Present -> exit 0
  out="$(FAKE_UART_MODE=present "$0" --probe-elf "$fake_elf" --uart-script "$fake_uart")"
  [[ "$out" == *"COPROCESSOR_STATUS=PRESENT"* ]]

  # 2. Clean absent banner -> exit 77
  set +e
  out="$(FAKE_UART_MODE=absent "$0" --probe-elf "$fake_elf" --uart-script "$fake_uart" 2>&1)"
  rc=$?
  set -e
  [ "$rc" -eq 77 ] || { echo "FAIL: expected 77 on absent banner, got $rc" >&2; return 1; }
  [[ "$out" == *"COPROCESSOR_STATUS=ABSENT"* ]]

  # 3. HardFault -> exit 1 (NOT 77)
  set +e
  out="$(FAKE_UART_MODE=hardfault "$0" --probe-elf "$fake_elf" --uart-script "$fake_uart" 2>&1)"
  rc=$?
  set -e
  [ "$rc" -eq 1 ] || { echo "FAIL: expected 1 on HardFault, got $rc" >&2; return 1; }
  [[ "$out" == *"COPROCESSOR_STATUS=ERROR"* ]]

  # 4. ra8_probe flash error -> exit 1 (NOT 77)
  set +e
  out="$(FAKE_UART_MODE=probe_err "$0" --probe-elf "$fake_elf" --uart-script "$fake_uart" 2>&1)"
  rc=$?
  set -e
  [ "$rc" -eq 1 ] || { echo "FAIL: expected 1 on ra8_probe flash error, got $rc" >&2; return 1; }
  [[ "$out" == *"COPROCESSOR_STATUS=ERROR"* ]]

  # 5. Missing ELF -> exit 1 (build failure, NOT 77)
  set +e
  out="$("$0" --probe-elf "${tmp_dir}/missing.elf" --uart-script "$fake_uart" 2>&1)"
  rc=$?
  set -e
  [ "$rc" -eq 1 ] || { echo "FAIL: expected 1 on missing ELF, got $rc" >&2; return 1; }

  # 6. Unknown timeout without absent banner -> fail closed exit 1
  set +e
  out="$(FAKE_UART_MODE=unknown_timeout "$0" --probe-elf "$fake_elf" --uart-script "$fake_uart" 2>&1)"
  rc=$?
  set -e
  [ "$rc" -eq 1 ] || { echo "FAIL: expected 1 on unknown timeout, got $rc" >&2; return 1; }

  # 7. Explicit env RA8_HIL_C6_ATTACHED=0 -> exit 77 without needing ELF
  set +e
  out="$(RA8_HIL_C6_ATTACHED=0 "$0" --probe-elf "${tmp_dir}/missing.elf" --uart-script "$fake_uart" 2>&1)"
  rc=$?
  set -e
  [ "$rc" -eq 77 ] || { echo "FAIL: expected 77 on RA8_HIL_C6_ATTACHED=0, got $rc" >&2; return 1; }
  [[ "$out" == *"COPROCESSOR_STATUS=ABSENT"* ]]

  # 8. Custom probe hook exit codes 0, 77, 78, 1
  FAKE_HOOK_RC=0 "$0" --probe-cmd "$fake_hook" >/dev/null
  set +e
  FAKE_HOOK_RC=77 "$0" --probe-cmd "$fake_hook" >/dev/null 2>&1
  rc=$?
  set -e
  [ "$rc" -eq 77 ] || { echo "FAIL: hook exit 77 mismatch: $rc" >&2; return 1; }

  set +e
  FAKE_HOOK_RC=78 "$0" --probe-cmd "$fake_hook" >/dev/null 2>&1
  rc=$?
  set -e
  [ "$rc" -eq 78 ] || { echo "FAIL: hook exit 78 mismatch: $rc" >&2; return 1; }

  set +e
  FAKE_HOOK_RC=1 "$0" --probe-cmd "$fake_hook" >/dev/null 2>&1
  rc=$?
  set -e
  [ "$rc" -eq 1 ] || { echo "FAIL: hook exit 1 mismatch: $rc" >&2; return 1; }

  echo "c6_coprocessor_probe.sh --selftest: PASS (present, absent, faults, missing-elf, env, hook)"
}

board="ek-ra8d2"
lane="c6"
probe_case="examples/ek_ra8d2/c6_spi_probe"
probe_elf=""
uart_script="${RA8_HIL_UART_SCRIPT:-${script_dir}/uart_scrape.sh}"
serial_dev=""
baud="115200"
timeout_s="45"
expect="c6_probe: PASS esp-hosted link up"
absent_pattern="c6_probe: FAIL no esp-hosted frame"
probe_cmd="${RA8_HIL_COPROCESSOR_PROBE_CMD:-}"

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
    --board)
      require_arg "$1" "${2:-}"
      board="$2"
      shift 2
      ;;
    --lane)
      require_arg "$1" "${2:-}"
      lane="$2"
      shift 2
      ;;
    --probe-case)
      require_arg "$1" "${2:-}"
      probe_case="$2"
      shift 2
      ;;
    --probe-elf)
      require_arg "$1" "${2:-}"
      probe_elf="$2"
      shift 2
      ;;
    --uart-script)
      require_arg "$1" "${2:-}"
      uart_script="$2"
      shift 2
      ;;
    --serial-dev)
      require_arg "$1" "${2:-}"
      serial_dev="$2"
      shift 2
      ;;
    --baud)
      require_arg "$1" "${2:-}"
      baud="$2"
      shift 2
      ;;
    --timeout)
      require_arg "$1" "${2:-}"
      timeout_s="$2"
      shift 2
      ;;
    --expect)
      require_arg "$1" "${2:-}"
      expect="$2"
      shift 2
      ;;
    --absent-pattern)
      require_arg "$1" "${2:-}"
      absent_pattern="$2"
      shift 2
      ;;
    --probe-cmd)
      require_arg "$1" "${2:-}"
      probe_cmd="$2"
      shift 2
      ;;
    *)
      printf 'c6_coprocessor_probe.sh: unknown argument: %s\n' "$1" >&2
      usage >&2
      exit 2
      ;;
  esac
done

attached_env="${RA8_HIL_C6_ATTACHED:-}"
if [ -n "$attached_env" ]; then
  case "${attached_env,,}" in
    0 | false | no | absent)
      printf 'COPROCESSOR_STATUS=ABSENT device=esp32c6 source=rig_env detail=RA8_HIL_C6_ATTACHED=%s\n' "$attached_env"
      exit 77
      ;;
    1 | true | yes | present) ;;
    *)
      printf 'c6_coprocessor_probe.sh: invalid RA8_HIL_C6_ATTACHED value: %s\n' "$attached_env" >&2
      printf 'COPROCESSOR_STATUS=CONFIG_ERROR device=esp32c6 detail=invalid_env\n'
      exit 78
      ;;
  esac
fi

if [ -n "$probe_cmd" ]; then
  if [ ! -x "$probe_cmd" ] && ! command -v "$probe_cmd" >/dev/null 2>&1; then
    printf 'c6_coprocessor_probe.sh: probe hook not executable: %s\n' "$probe_cmd" >&2
    printf 'COPROCESSOR_STATUS=ERROR device=esp32c6 detail=probe_cmd_missing\n'
    exit 1
  fi
  hook_args=(--board "$board" --lane "$lane" --probe-case "$probe_case")
  [ -n "$probe_elf" ] && hook_args+=(--probe-elf "$probe_elf")
  hook_rc=0
  "$probe_cmd" "${hook_args[@]}" || hook_rc=$?
  case "$hook_rc" in
    0)
      printf 'COPROCESSOR_STATUS=PRESENT device=esp32c6 source=probe_hook\n'
      exit 0
      ;;
    77)
      printf 'COPROCESSOR_STATUS=ABSENT device=esp32c6 source=probe_hook\n'
      exit 77
      ;;
    78)
      printf 'COPROCESSOR_STATUS=CONFIG_ERROR device=esp32c6 source=probe_hook\n'
      exit 78
      ;;
    *)
      printf 'COPROCESSOR_STATUS=ERROR device=esp32c6 source=probe_hook rc=%d\n' "$hook_rc"
      exit 1
      ;;
  esac
fi

if [ -z "$probe_elf" ] || [ ! -f "$probe_elf" ]; then
  printf 'c6_coprocessor_probe.sh: probe ELF missing (%s); treating as build/artifact failure, not absent co-processor\n' \
    "${probe_elf:-unset}" >&2
  printf 'COPROCESSOR_STATUS=ERROR device=esp32c6 detail=probe_elf_missing\n'
  exit 1
fi

if [ ! -x "$uart_script" ]; then
  printf 'c6_coprocessor_probe.sh: uart script not executable: %s\n' "$uart_script" >&2
  printf 'COPROCESSOR_STATUS=ERROR device=esp32c6 detail=uart_script_missing\n'
  exit 1
fi

probe_log="$(mktemp "${TMPDIR:-/tmp}/ra8_c6_probe.XXXXXX")"
# shellcheck disable=SC2329  # invoked via EXIT trap
cleanup_probe_log() {
  rm -f "${probe_log:-}"
}
trap cleanup_probe_log EXIT

uart_args=(
  --board "$board"
  --elf "$probe_elf"
  --expect "$expect"
  --expect-negative "HardFault|side-band pin init failed|spi pin routing failed"
  --timeout "$timeout_s"
  --baud "$baud"
)
[ -n "$serial_dev" ] && uart_args+=(--serial-dev "$serial_dev")

uart_rc=0
"$uart_script" "${uart_args[@]}" >"$probe_log" 2>&1 || uart_rc=$?
cat "$probe_log" >&2

if [ "$uart_rc" -eq 0 ]; then
  printf 'COPROCESSOR_STATUS=PRESENT device=esp32c6 source=c6_spi_probe\n'
  exit 0
fi

if grep -qE 'ra8_probe flash error|ra8_probe not found|J-Link error|J-Link flash completion marker missing|HardFault|side-band pin init failed|spi pin routing failed|serial device not found|ELF not found|objcopy not found|unknown argument' "$probe_log"; then
  printf 'c6_coprocessor_probe.sh: probe failed due to flash/fault/host error (not absent co-processor)\n' >&2
  printf 'COPROCESSOR_STATUS=ERROR device=esp32c6 source=c6_spi_probe detail=probe_fault_or_flash_error\n'
  exit 1
fi

if grep -qE -- "$absent_pattern" "$probe_log"; then
  printf 'COPROCESSOR_STATUS=ABSENT device=esp32c6 source=c6_spi_probe detail=no_esp_hosted_frame\n'
  exit 77
fi

printf 'c6_coprocessor_probe.sh: probe failed without clean absence signature (fail-closed)\n' >&2
printf 'COPROCESSOR_STATUS=ERROR device=esp32c6 source=c6_spi_probe detail=probe_unclassified_failure\n'
exit 1
