#!/bin/bash -p
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
# Unit harness for scripts/hil/run_hil_suite.sh using mock ra8-ci and probe scripts.
set -euo pipefail

script_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
suite_script="${script_dir}/run_hil_suite.sh"

tmp_dir="$(mktemp -d)"
# shellcheck disable=SC2329  # invoked via EXIT trap below
cleanup() {
  rm -rf "$tmp_dir"
}
trap cleanup EXIT

fake_ra8_ci="${tmp_dir}/fake_ra8_ci.sh"
fake_probe="${tmp_dir}/fake_probe.sh"

cat >"$fake_ra8_ci" <<'EOF'
#!/bin/bash -p
set -euo pipefail

log_file="${FAKE_RA8_CI_LOG:?}"
status_seq_file="${FAKE_STATUS_SEQ_FILE:-}"
status_idx_file="${FAKE_STATUS_IDX_FILE:-}"

printf '%s\n' "$*" >>"$log_file"

sub="${1:-}"
action="${2:-}"
if [ "$sub" != "board" ]; then
  echo "unexpected subcommand: $*" >&2
  exit 2
fi

case "$action" in
take)
  printf '{"ticket":{"BoardID":"%s"},"lease":{"LeaseID":"lease-mock"}}\n' "${3:-}"
  ;;
status)
  if [ -n "$status_seq_file" ] && [ -f "$status_seq_file" ]; then
    idx=0
    if [ -f "$status_idx_file" ]; then
      idx="$(cat "$status_idx_file")"
    fi
    idx=$((idx + 1))
    printf '%s\n' "$idx" >"$status_idx_file"
    line="$(sed -n "${idx}p" "$status_seq_file")"
    if [ -z "$line" ]; then
      line="active"
    fi
    printf '{"BoardID":"%s","Phase":"%s"}\n' "${3:-}" "$line"
  else
    printf '{"BoardID":"%s","Phase":"active"}\n' "${3:-}"
  fi
  ;;
checkpoint)
  printf '{"BoardID":"%s","Phase":"draining"}\n' "${3:-}"
  ;;
free)
  printf '{"BoardID":"%s","Phase":"ready"}\n' "${3:-}"
  ;;
*)
  echo "unexpected board action: $*" >&2
  exit 2
  ;;
esac
EOF
chmod +x "$fake_ra8_ci"

cat >"$fake_probe" <<'EOF'
#!/bin/bash -p
set -euo pipefail

log_file="${FAKE_PROBE_LOG:?}"
printf '%s\n' "$*" >>"$log_file"

fail_symbol="${FAKE_PROBE_FAIL_SYMBOL:-}"
prev=""
for arg in "$@"; do
  if [ "$prev" = "--symbol" ] && [ -n "$fail_symbol" ] && [ "$arg" = "$fail_symbol" ]; then
    exit 1
  fi
  prev="$arg"
done
EOF
chmod +x "$fake_probe"

assert_eq() {
  local expected="$1"
  local actual="$2"
  local msg="$3"
  if [ "$expected" != "$actual" ]; then
    echo "FAIL: $msg (expected='$expected', actual='$actual')" >&2
    exit 1
  fi
}

assert_file_exact() {
  local file="$1"
  local expected="$2"
  local msg="$3"
  local actual
  actual="$(cat "$file")"
  assert_eq "$expected" "$actual" "$msg"
}

# Scenario A: Multi-case pass skips zero cases, frees board cleanly, persists state file.
scen_a="${tmp_dir}/a"
mkdir -p "$scen_a"
cat >"${scen_a}/manifest.txt" <<'EOF'
# Sample HIL manifest

case-1|/tmp/a.elf|g_cnt_a|5|2
case-2|/tmp/b.elf|g_cnt_b|10|3|g_err_b|0
case-3|/tmp/c.elf|g_cnt_c|1|1
EOF
FAKE_RA8_CI_LOG="${scen_a}/ra8_ci.log" \
  FAKE_PROBE_LOG="${scen_a}/probe.log" \
  "$suite_script" \
  --board ek-ra8d2 \
  --sw4-confirmed default \
  --manifest "${scen_a}/manifest.txt" \
  --state-file "${scen_a}/suite.state" \
  --class ci \
  --lease-duration 45m \
  --why "scenario-a" \
  --ra8-ci "$fake_ra8_ci" \
  --probe-script "$fake_probe"

assert_file_exact "${scen_a}/suite.state" $'case-1\ncase-2\ncase-3' "scenario A state file"
assert_file_exact "${scen_a}/probe.log" \
  $'--board ek-ra8d2 --hex /tmp/a.elf --symbol g_cnt_a --min-advance 5 --seconds 2\n--board ek-ra8d2 --hex /tmp/b.elf --symbol g_cnt_b --min-advance 10 --seconds 3 --failure-symbol g_err_b --max-failure-advance 0\n--board ek-ra8d2 --hex /tmp/c.elf --symbol g_cnt_c --min-advance 1 --seconds 1' \
  "scenario A probe invocations"
assert_file_exact "${scen_a}/ra8_ci.log" \
  $'board take ek-ra8d2 --class ci --why scenario-a --duration 45m\nboard status ek-ra8d2\nboard status ek-ra8d2\nboard status ek-ra8d2\nboard free ek-ra8d2' \
  "scenario A ra8-ci sequence"
echo "PASS: scenario A (multi-case pass)"

# Scenario B: Resume with pre-populated state file skips completed cases and runs only remaining.
scen_b="${tmp_dir}/b"
mkdir -p "$scen_b"
printf 'case-1\n' >"${scen_b}/suite.state"
FAKE_RA8_CI_LOG="${scen_b}/ra8_ci.log" \
  FAKE_PROBE_LOG="${scen_b}/probe.log" \
  "$suite_script" \
  --board fpb-ra8e1 \
  --case 'case-1|/tmp/1.elf|g_cnt_1|5|2' \
  --case 'case-10|/tmp/10.elf|g_cnt_10|5|2' \
  --case 'case-2|/tmp/2.elf|g_cnt_2|5|2' \
  --state-file "${scen_b}/suite.state" \
  --ra8-ci "$fake_ra8_ci" \
  --probe-script "$fake_probe"

assert_file_exact "${scen_b}/suite.state" $'case-1\ncase-10\ncase-2' "scenario B state file"
assert_file_exact "${scen_b}/probe.log" \
  $'--board fpb-ra8e1 --hex /tmp/10.elf --symbol g_cnt_10 --min-advance 5 --seconds 2\n--board fpb-ra8e1 --hex /tmp/2.elf --symbol g_cnt_2 --min-advance 5 --seconds 2' \
  "scenario B skipped case-1 and ran case-10, case-2"
assert_file_exact "${scen_b}/ra8_ci.log" \
  $'board take fpb-ra8e1 --class ci --why hil suite --duration 30m\nboard status fpb-ra8e1\nboard status fpb-ra8e1\nboard free fpb-ra8e1' \
  "scenario B ra8-ci sequence"
echo "PASS: scenario B (resume skips completed cases)"

# Scenario C: Mid-suite yield_requested after case 1 triggers checkpoint -> free -> take -> cases 2 & 3.
scen_c="${tmp_dir}/c"
mkdir -p "$scen_c"
printf 'active\nyield_requested\nactive\n' >"${scen_c}/status.seq"
FAKE_RA8_CI_LOG="${scen_c}/ra8_ci.log" \
  FAKE_PROBE_LOG="${scen_c}/probe.log" \
  FAKE_STATUS_SEQ_FILE="${scen_c}/status.seq" \
  FAKE_STATUS_IDX_FILE="${scen_c}/status.idx" \
  "$suite_script" \
  --board ek-ra8d2 \
  --sw4-confirmed default \
  --case 'case-1|/tmp/1.elf|g_cnt_1|5|2' \
  --case 'case-2|/tmp/2.elf|g_cnt_2|5|2' \
  --case 'case-3|/tmp/3.elf|g_cnt_3|5|2' \
  --state-file "${scen_c}/suite.state" \
  --class human \
  --lease-duration 5h \
  --why "long run" \
  --ra8-ci "$fake_ra8_ci" \
  --probe-script "$fake_probe"

assert_file_exact "${scen_c}/suite.state" $'case-1\ncase-2\ncase-3' "scenario C state file"
assert_file_exact "${scen_c}/probe.log" \
  $'--board ek-ra8d2 --hex /tmp/1.elf --symbol g_cnt_1 --min-advance 5 --seconds 2\n--board ek-ra8d2 --hex /tmp/2.elf --symbol g_cnt_2 --min-advance 5 --seconds 2\n--board ek-ra8d2 --hex /tmp/3.elf --symbol g_cnt_3 --min-advance 5 --seconds 2' \
  "scenario C ran each case once"
assert_file_exact "${scen_c}/ra8_ci.log" \
  $'board take ek-ra8d2 --class human --why long run --duration 5h\nboard status ek-ra8d2\nboard status ek-ra8d2\nboard checkpoint ek-ra8d2\nboard free ek-ra8d2\nboard take ek-ra8d2 --class human --why long run --duration 5h\nboard status ek-ra8d2\nboard free ek-ra8d2' \
  "scenario C yield/checkpoint/free/re-take sequence"
echo "PASS: scenario C (mid-suite yield/resume)"

# Scenario D: Case failure exits non-zero, frees board via trap, and does not record failed case.
scen_d="${tmp_dir}/d"
mkdir -p "$scen_d"
set +e
FAKE_RA8_CI_LOG="${scen_d}/ra8_ci.log" \
  FAKE_PROBE_LOG="${scen_d}/probe.log" \
  FAKE_PROBE_FAIL_SYMBOL="g_cnt_2" \
  "$suite_script" \
  --board fpb-ra4t1 \
  --case 'case-1|/tmp/1.elf|g_cnt_1|5|2' \
  --case 'case-2|/tmp/2.elf|g_cnt_2|5|2' \
  --case 'case-3|/tmp/3.elf|g_cnt_3|5|2' \
  --state-file "${scen_d}/suite.state" \
  --ra8-ci "$fake_ra8_ci" \
  --probe-script "$fake_probe"
rc=$?
set -e

if [ "$rc" -eq 0 ]; then
  echo "FAIL: scenario D expected non-zero exit code" >&2
  exit 1
fi
assert_file_exact "${scen_d}/suite.state" $'case-1' "scenario D state file excludes failed case"
assert_file_exact "${scen_d}/probe.log" \
  $'--board fpb-ra4t1 --hex /tmp/1.elf --symbol g_cnt_1 --min-advance 5 --seconds 2\n--board fpb-ra4t1 --hex /tmp/2.elf --symbol g_cnt_2 --min-advance 5 --seconds 2' \
  "scenario D stopped after case-2 failure"
assert_file_exact "${scen_d}/ra8_ci.log" \
  $'board take fpb-ra4t1 --class ci --why hil suite --duration 30m\nboard status fpb-ra4t1\nboard status fpb-ra4t1\nboard free fpb-ra4t1' \
  "scenario D freed board via trap"
echo "PASS: scenario D (failure cleanup and state integrity)"

fake_uart="${tmp_dir}/fake_uart.sh"
cat >"$fake_uart" <<'EOF'
#!/bin/bash -p
set -euo pipefail

log_file="${FAKE_UART_LOG:?}"
printf '%s\n' "$*" >>"$log_file"
EOF
chmod +x "$fake_uart"

fake_post_check="${tmp_dir}/fake_post_check.sh"
cat >"$fake_post_check" <<'EOF'
#!/bin/bash -p
set -euo pipefail
log_file="${FAKE_RA8_CI_LOG:?}"
printf 'post-run-check %s\n' "$*" >>"$log_file"
printf '{"passed":true}\n'
EOF
chmod +x "$fake_post_check"

# Scenario E: JSON manifest mixing jlink_memprobe + uart_scrape with canonical repo-relative IDs and post-run check.
scen_e="${tmp_dir}/e"
mkdir -p "$scen_e"
: >"${scen_e}/blink.elf"
: >"${scen_e}/uart_hello.elf"
: >"${scen_e}/deploy.yml"
cat >"${scen_e}/hil-manifest.json" <<EOF
{
  "schema_version": 1,
  "board": "ek-ra8d2",
  "uart_device": "/dev/serial/by-id/usb-SEGGER_J-Link_000000000001-if00",
  "uart_baud": 115200,
  "lease_duration": "45m",
  "cases": [
    {
      "id": "examples/ek_ra8d2/blink",
      "elf": "${scen_e}/blink.elf",
      "mode": "jlink_memprobe",
      "symbol": "g_blink_tick",
      "min_advance": 5,
      "seconds": 3
    },
    {
      "id": "examples/ek_ra8d2/uart_hello",
      "elf": "${scen_e}/uart_hello.elf",
      "mode": "uart_scrape",
      "expect": "hello, ra8d2!",
      "expect_negative": "HardFault|hw_init_failed",
      "timeout_s": 10,
      "baud": 115200,
      "serial_device": "/dev/serial/by-id/usb-SEGGER_J-Link_000000000001-if00"
    }
  ]
}
EOF
FAKE_RA8_CI_LOG="${scen_e}/ra8_ci.log" \
  FAKE_PROBE_LOG="${scen_e}/probe.log" \
  FAKE_UART_LOG="${scen_e}/uart.log" \
  "$suite_script" \
  --board ek-ra8d2 \
  --sw4-confirmed default \
  --manifest "${scen_e}/hil-manifest.json" \
  --state-file "${scen_e}/suite.state" \
  --why "scenario-e" \
  --ra8-ci "$fake_ra8_ci" \
  --probe-script "$fake_probe" \
  --uart-script "$fake_uart" \
  --post-run-check "$fake_post_check" \
  --deployment-file "${scen_e}/deploy.yml"

assert_file_exact "${scen_e}/suite.state" \
  $'examples/ek_ra8d2/blink\nexamples/ek_ra8d2/uart_hello' \
  "scenario E canonical state file"
assert_file_exact "${scen_e}/probe.log" \
  "--board ek-ra8d2 --hex ${scen_e}/blink.elf --symbol g_blink_tick --min-advance 5 --seconds 3" \
  "scenario E probe log"
assert_file_exact "${scen_e}/uart.log" \
  "--board ek-ra8d2 --elf ${scen_e}/uart_hello.elf --expect hello, ra8d2! --timeout 10 --baud 115200 --expect-negative HardFault|hw_init_failed --serial-dev /dev/serial/by-id/usb-SEGGER_J-Link_000000000001-if00" \
  "scenario E uart log"
assert_file_exact "${scen_e}/ra8_ci.log" \
  $'board take ek-ra8d2 --class ci --why scenario-e --duration 45m\nboard status ek-ra8d2\nboard status ek-ra8d2\npost-run-check check --board-id ek-ra8d2 --deployment-file '"${scen_e}/deploy.yml"$' --mode swd --json\nboard free ek-ra8d2' \
  "scenario E lease + post-run-check order"
echo "PASS: scenario E (JSON manifest mixed jlink_memprobe + uart_scrape)"

# Scenario F: JSON manifest resume skips completed canonical path and yields mid-suite.
scen_f="${tmp_dir}/f"
mkdir -p "$scen_f"
printf 'examples/ek_ra8d2/blink\n' >"${scen_f}/suite.state"
printf 'yield_requested\n' >"${scen_f}/status.seq"
FAKE_RA8_CI_LOG="${scen_f}/ra8_ci.log" \
  FAKE_PROBE_LOG="${scen_f}/probe.log" \
  FAKE_UART_LOG="${scen_f}/uart.log" \
  FAKE_STATUS_SEQ_FILE="${scen_f}/status.seq" \
  FAKE_STATUS_IDX_FILE="${scen_f}/status.idx" \
  "$suite_script" \
  --board ek-ra8d2 \
  --sw4-confirmed default \
  --manifest "${scen_e}/hil-manifest.json" \
  --state-file "${scen_f}/suite.state" \
  --why "scenario-f" \
  --ra8-ci "$fake_ra8_ci" \
  --probe-script "$fake_probe" \
  --uart-script "$fake_uart"

assert_file_exact "${scen_f}/suite.state" \
  $'examples/ek_ra8d2/blink\nexamples/ek_ra8d2/uart_hello' \
  "scenario F resumed state file"
[ ! -f "${scen_f}/probe.log" ] || { echo "FAIL: scenario F ran already-completed probe case" >&2; exit 1; }
assert_file_exact "${scen_f}/ra8_ci.log" \
  $'board take ek-ra8d2 --class ci --why scenario-f --duration 45m\nboard status ek-ra8d2\nboard checkpoint ek-ra8d2\nboard free ek-ra8d2\nboard take ek-ra8d2 --class ci --why scenario-f --duration 45m\nboard free ek-ra8d2' \
  "scenario F resume + yield/checkpoint sequence"
echo "PASS: scenario F (JSON manifest resume and yield/resume)"

# Scenario G: JSON manifest rejects flat basename case id fail-closed.
scen_g="${tmp_dir}/g"
mkdir -p "$scen_g"
cat >"${scen_g}/bad-manifest.json" <<EOF
{
  "schema_version": 1,
  "board": "ek-ra8d2",
  "cases": [
    {
      "id": "blink",
      "elf": "${scen_e}/blink.elf",
      "mode": "jlink_memprobe",
      "symbol": "g_blink_tick"
    }
  ]
}
EOF
set +e
FAKE_RA8_CI_LOG="${scen_g}/ra8_ci.log" \
  "$suite_script" \
  --board ek-ra8d2 \
  --manifest "${scen_g}/bad-manifest.json" \
  --state-file "${scen_g}/suite.state" \
  --ra8-ci "$fake_ra8_ci" \
  --probe-script "$fake_probe" >/dev/null 2>&1
rc=$?
set -e
if [ "$rc" -eq 0 ]; then
  echo "FAIL: scenario G should reject flat basename case id" >&2
  exit 1
fi
echo "PASS: scenario G (rejects flat basename case id)"

# Scenario H: run_main_hil.sh --manifest integrates suite runner + post-run check cleanly.
scen_h="${tmp_dir}/h"
mkdir -p "$scen_h"
FAKE_RA8_CI_LOG="${scen_h}/ra8_ci.log" \
  FAKE_PROBE_LOG="${scen_h}/probe.log" \
  FAKE_UART_LOG="${scen_h}/uart.log" \
  RA8_CI_BIN="$fake_ra8_ci" \
  RA8_HIL_PROBE_SCRIPT="$fake_probe" \
  RA8_HIL_UART_SCRIPT="$fake_uart" \
  RA8_HIL_POST_RUN_CHECK="$fake_post_check" \
  RA8_HIL_DEPLOYMENT_FILE="${scen_e}/deploy.yml" \
  "${script_dir}/run_main_hil.sh" \
  --board ek-ra8d2 \
  --sw4-confirmed default \
  --manifest "${scen_e}/hil-manifest.json" \
  --state-file "${scen_h}/suite.state" \
  --why "scenario-h" >/dev/null

assert_file_exact "${scen_h}/suite.state" \
  $'examples/ek_ra8d2/blink\nexamples/ek_ra8d2/uart_hello' \
  "scenario H run_main_hil.sh --manifest state"
echo "PASS: scenario H (run_main_hil.sh --manifest)"


# Scenario I: rtt_scrape + hil_eth_tcp + post_power_cycle_halt POR recovery on pass and fail.
fake_rtt="${tmp_dir}/fake_rtt.sh"
cat >"$fake_rtt" <<'FAKE_RTT_EOF'
#!/bin/bash -p
set -euo pipefail
printf '%s\n' "$*" >>"${FAKE_RTT_LOG:?}"
FAKE_RTT_EOF
chmod +x "$fake_rtt"

fake_eth="${tmp_dir}/fake_eth.sh"
cat >"$fake_eth" <<'FAKE_ETH_EOF'
#!/bin/bash -p
set -euo pipefail
printf '%s\n' "$*" >>"${FAKE_ETH_LOG:?}"
FAKE_ETH_EOF
chmod +x "$fake_eth"

fake_exit_lp="${tmp_dir}/fake_exit_lp.sh"
cat >"$fake_exit_lp" <<'FAKE_LP_EOF'
#!/bin/bash -p
set -euo pipefail
printf '%s\n' "$*" >>"${FAKE_LP_LOG:?}"
FAKE_LP_EOF
chmod +x "$fake_exit_lp"

scen_i="${tmp_dir}/i"
mkdir -p "$scen_i"
: >"${scen_i}/blink.elf"
: >"${scen_i}/rtt.elf"
: >"${scen_i}/eth.elf"
: >"${scen_i}/lpm.elf"
cat >"${scen_i}/hil-manifest.json" <<JSON_EOF
{
  "schema_version": 1,
  "board": "ek-ra8d2",
  "uart_device": "/dev/serial/by-id/usb-SEGGER_J-Link_000000000001-if00",
  "uart_baud": 115200,
  "lease_duration": "60m",
  "recovery_elf": "blink.elf",
  "cases": [
    {
      "id": "examples/ek_ra8d2/blink",
      "elf": "blink.elf",
      "mode": "jlink_memprobe",
      "symbol": "g_blink_tick",
      "min_advance": 5,
      "seconds": 3,
      "post_power_cycle_halt": false
    },
    {
      "id": "examples/ek_ra8d2/rtt_log_demo",
      "elf": "rtt.elf",
      "mode": "rtt_scrape",
      "expect": "rtt_log_demo: 3",
      "expect_negative": "HardFault|FAIL",
      "rtt_buf_symbol": "s_rtt_up_buf",
      "rtt_buf_bytes": 128,
      "timeout_s": 8,
      "post_power_cycle_halt": false
    },
    {
      "id": "examples/ek_ra8d2/rtos_tcpip_tcp_echo",
      "elf": "eth.elf",
      "mode": "hil_eth_tcp",
      "board_ip": "192.168.1.42",
      "port": 7,
      "proto": "tcp",
      "payload_bytes": 256,
      "boot_timeout_s": 25,
      "probe_timeout_s": 15,
      "post_power_cycle_halt": false
    },
    {
      "id": "examples/ek_ra8d2/lpm_deep_sleep_demo",
      "elf": "lpm.elf",
      "mode": "uart_scrape",
      "expect": "lpm_deep: boot",
      "timeout_s": 10,
      "post_power_cycle_halt": true
    }
  ]
}
JSON_EOF

FAKE_RA8_CI_LOG="${scen_i}/ra8_ci.log" \
  FAKE_PROBE_LOG="${scen_i}/probe.log" \
  FAKE_UART_LOG="${scen_i}/uart.log" \
  FAKE_RTT_LOG="${scen_i}/rtt.log" \
  FAKE_ETH_LOG="${scen_i}/eth.log" \
  FAKE_LP_LOG="${scen_i}/lp.log" \
  "$suite_script" \
  --board ek-ra8d2 \
  --sw4-confirmed default \
  --manifest "${scen_i}/hil-manifest.json" \
  --state-file "${scen_i}/suite.state" \
  --why "scenario-i" \
  --ra8-ci "$fake_ra8_ci" \
  --probe-script "$fake_probe" \
  --uart-script "$fake_uart" \
  --rtt-script "$fake_rtt" \
  --eth-script "$fake_eth" \
  --exit-low-power-script "$fake_exit_lp"

assert_file_exact "${scen_i}/rtt.log" \
  "--board ek-ra8d2 --elf ${scen_i}/rtt.elf --expect rtt_log_demo: 3 --buf-symbol s_rtt_up_buf --buf-bytes 128 --timeout 8 --expect-negative HardFault|FAIL" \
  "scenario I rtt_scrape args"
assert_file_exact "${scen_i}/eth.log" \
  "--board ek-ra8d2 --elf ${scen_i}/eth.elf --board-ip 192.168.1.42 --port 7 --proto tcp --payload-bytes 256 --boot-timeout 25 --probe-timeout 15" \
  "scenario I hil_eth_tcp args"
assert_file_exact "${scen_i}/lp.log" \
  "--board ek-ra8d2 --recovery-elf ${scen_i}/blink.elf" \
  "scenario I POR recovery args"
assert_file_exact "${scen_i}/suite.state" \
  $'examples/ek_ra8d2/blink\nexamples/ek_ra8d2/rtt_log_demo\nexamples/ek_ra8d2/rtos_tcpip_tcp_echo\nexamples/ek_ra8d2/lpm_deep_sleep_demo' \
  "scenario I state file"

fake_uart_fail="${tmp_dir}/fake_uart_fail.sh"
cat >"$fake_uart_fail" <<'FAKE_UFAIL_EOF'
#!/bin/bash -p
exit 1
FAKE_UFAIL_EOF
chmod +x "$fake_uart_fail"

scen_i_fail="${tmp_dir}/i_fail"
mkdir -p "$scen_i_fail"
cp "${scen_i}/hil-manifest.json" "${scen_i_fail}/hil-manifest.json"
: >"${scen_i_fail}/blink.elf"
: >"${scen_i_fail}/rtt.elf"
: >"${scen_i_fail}/eth.elf"
: >"${scen_i_fail}/lpm.elf"
set +e
FAKE_RA8_CI_LOG="${scen_i_fail}/ra8_ci.log" \
  FAKE_PROBE_LOG="${scen_i_fail}/probe.log" \
  FAKE_RTT_LOG="${scen_i_fail}/rtt.log" \
  FAKE_ETH_LOG="${scen_i_fail}/eth.log" \
  FAKE_LP_LOG="${scen_i_fail}/lp.log" \
  "$suite_script" \
  --board ek-ra8d2 \
  --sw4-confirmed default \
  --manifest "${scen_i_fail}/hil-manifest.json" \
  --state-file "${scen_i_fail}/suite.state" \
  --why "scenario-i-fail" \
  --ra8-ci "$fake_ra8_ci" \
  --probe-script "$fake_probe" \
  --uart-script "$fake_uart_fail" \
  --rtt-script "$fake_rtt" \
  --eth-script "$fake_eth" \
  --exit-low-power-script "$fake_exit_lp"
rc_i=$?
set -e
if [ "$rc_i" -eq 0 ]; then
  echo "FAIL: scenario I-fail did not exit non-zero" >&2
  exit 1
fi
assert_file_exact "${scen_i_fail}/lp.log" \
  "--board ek-ra8d2 --recovery-elf ${scen_i_fail}/blink.elf" \
  "scenario I-fail still triggered POR recovery"
echo "PASS: scenario I (rtt_scrape, hil_eth_tcp, and pass/fail POR recovery)"

# Scenario J: deployment.yml probe_serial and by-id UART propagate to child probe/uart scripts.
scen_j="${tmp_dir}/j"
mkdir -p "${scen_j}/by-id"
: >"${scen_j}/blink.elf"
: >"${scen_j}/uart.elf"
: >"${scen_j}/by-id/usb-SEGGER_J-Link_000000004242-if00"
cat >"${scen_j}/deploy.yml" <<'YAML_EOF'
version: 1
targets:
  ek-ra8d2:
    emulator_target: ek-ra8d2
    probe_serial: "000000004242"
YAML_EOF
cat >"${scen_j}/hil-manifest.json" <<JSON_EOF
{
  "schema_version": 1,
  "board": "ek-ra8d2",
  "uart_device": null,
  "uart_baud": 115200,
  "lease_duration": "30m",
  "cases": [
    {
      "id": "examples/ek_ra8d2/blink",
      "elf": "blink.elf",
      "mode": "jlink_memprobe",
      "symbol": "g_blink_tick",
      "min_advance": 5,
      "seconds": 3
    },
    {
      "id": "examples/ek_ra8d2/uart_hello",
      "elf": "uart.elf",
      "mode": "uart_scrape",
      "expect": "hello from ra8",
      "timeout_s": 5
    }
  ]
}
JSON_EOF

env_probe="${scen_j}/env_probe.sh"
cat >"$env_probe" <<'SH_EOF'
#!/bin/bash -p
set -euo pipefail
printf '%s\n' "${RA8_HIL_SERIAL:-}" >>"${FAKE_ENV_PROBE_LOG:?}"
SH_EOF
chmod +x "$env_probe"

env_uart="${scen_j}/env_uart.sh"
cat >"$env_uart" <<'SH_EOF'
#!/bin/bash -p
set -euo pipefail
printf '%s|%s|%s\n' "${RA8_HIL_SERIAL:-}" "${RA8_CONSOLE_TTY:-}" "${RA8_HIL_UART_DEV:-}" >>"${FAKE_ENV_UART_LOG:?}"
SH_EOF
chmod +x "$env_uart"

env -u RA8_HIL_SERIAL -u RA8_HIL_SERIAL_EK_RA8D2 -u RA8_PROBE_SERIAL -u JLINK_SN -u RA8_CONSOLE_TTY -u RA8_HIL_UART_DEV \
  FAKE_RA8_CI_LOG="${scen_j}/ra8_ci.log" \
  FAKE_ENV_PROBE_LOG="${scen_j}/env_probe.log" \
  FAKE_ENV_UART_LOG="${scen_j}/env_uart.log" \
  RA8_CI_BIN="$fake_ra8_ci" \
  RA8_HIL_PROBE_SCRIPT="$env_probe" \
  RA8_HIL_UART_SCRIPT="$env_uart" \
  RA8_HIL_POST_RUN_CHECK="$fake_post_check" \
  RA8_HIL_DEPLOYMENT_FILE="${scen_j}/deploy.yml" \
  RA8_HIL_SERIAL_BY_ID_DIR="${scen_j}/by-id" \
  "${script_dir}/run_main_hil.sh" \
  --board ek-ra8d2 \
  --sw4-confirmed default \
  --manifest "${scen_j}/hil-manifest.json" \
  --state-file "${scen_j}/suite.state" \
  --why "scenario-j" >/dev/null

assert_file_exact "${scen_j}/env_probe.log" \
  "000000004242" \
  "scenario J probe receives RA8_HIL_SERIAL from deployment.yml"
assert_file_exact "${scen_j}/env_uart.log" \
  "000000004242|${scen_j}/by-id/usb-SEGGER_J-Link_000000004242-if00|${scen_j}/by-id/usb-SEGGER_J-Link_000000004242-if00" \
  "scenario J uart receives serial and by-id tty from deployment.yml"
echo "PASS: scenario J (deployment.yml probe_serial and by-id UART propagation)"

# Scenario K: --continue-on-failure + --junit-file + --summary-file + --diag-dir + SWD diagnostics.
scen_k="${tmp_dir}/k"
mkdir -p "$scen_k"
fake_ra8_probe_k="${scen_k}/fake_ra8_probe.sh"
cat >"$fake_ra8_probe_k" <<'PROBE_K_EOF'
#!/bin/bash -p
set -euo pipefail
case "${1:-}" in
  fault-dump)
    exit 2
    ;;
  info)
    printf '{"target":"ra4t1","vtref_mv":3300,"lockup":true}\n'
    ;;
  memprobe)
    if [ "${3:-}" = "0xE000ED24" ]; then
      printf '{"addr":3758157092,"words":[0,130,1073741824,0,0,0,0]}\n'
    else
      printf '{"addr":3758157296,"words":[268435457]}\n'
    fi
    ;;
esac
PROBE_K_EOF
chmod +x "$fake_ra8_probe_k"

set +e
FAKE_RA8_CI_LOG="${scen_k}/ra8_ci.log" \
  FAKE_PROBE_LOG="${scen_k}/probe.log" \
  FAKE_PROBE_FAIL_SYMBOL="g_cnt_2" \
  RA8_HIL_SERIAL="000000009999" \
  "$suite_script" \
  --board fpb-ra4t1 \
  --case 'examples/fpb_ra4t1/case1|/tmp/1.elf|g_cnt_1|5|2' \
  --case 'examples/fpb_ra4t1/case2|/tmp/2.elf|g_cnt_2|5|2' \
  --case 'examples/fpb_ra4t1/case3|/tmp/3.elf|g_cnt_3|5|2' \
  --state-file "${scen_k}/suite.state" \
  --summary-file "${scen_k}/summary.json" \
  --junit-file "${scen_k}/junit.xml" \
  --diag-dir "${scen_k}/diag" \
  --continue-on-failure \
  --ra8-ci "$fake_ra8_ci" \
  --ra8-probe "$fake_ra8_probe_k" \
  --probe-script "$fake_probe" >/dev/null 2>&1
rc_k=$?
set -e
if [ "$rc_k" -eq 0 ]; then
  echo "FAIL: scenario K should exit non-zero when a case fails" >&2
  exit 1
fi
assert_file_exact "${scen_k}/suite.state" \
  $'examples/fpb_ra4t1/case1\nexamples/fpb_ra4t1/case3' \
  "scenario K continued past case2 failure and recorded case1 + case3"
python3 - "${scen_k}/summary.json" "${scen_k}/junit.xml" "${scen_k}/diag/examples_fpb_ra4t1_case2.swd.json" <<'PY'
import json, sys, xml.etree.ElementTree as ET
from pathlib import Path

summary = json.loads(Path(sys.argv[1]).read_text())
assert summary["verdict"] == "FAIL", summary
assert summary["counts"]["passed"] == 2, summary
assert summary["counts"]["failed"] == 1, summary

tree = ET.parse(sys.argv[2])
suite = tree.getroot().find("testsuite")
assert suite is not None
assert suite.attrib["tests"] == "3", suite.attrib
assert suite.attrib["failures"] == "1", suite.attrib
cases = {tc.attrib["name"]: tc for tc in suite.findall("testcase")}
assert set(cases.keys()) == {"examples/fpb_ra4t1/case1", "examples/fpb_ra4t1/case2", "examples/fpb_ra4t1/case3"}
fail_el = cases["examples/fpb_ra4t1/case2"].find("failure")
assert fail_el is not None and "0x00000082" in (fail_el.text or ""), fail_el.text

diag = json.loads(Path(sys.argv[3]).read_text())
assert diag["scb_fault_regs"]["CFSR"] == "0x00000082", diag
assert diag["scb_fault_regs"]["HFSR"] == "0x40000000", diag
assert diag["dhcsr"] == "0x10000001", diag
PY
echo "PASS: scenario K (--continue-on-failure, --junit-file, --summary-file, SWD diag)"

# Scenario L: --max-failures 2 via run_main_hil.sh stops after 2nd failure and emits JUnit XML.
scen_l="${tmp_dir}/l"
mkdir -p "$scen_l"
: >"${scen_l}/1.elf"
: >"${scen_l}/2.elf"
: >"${scen_l}/3.elf"
: >"${scen_l}/4.elf"
: >"${scen_l}/deploy.yml"
cat >"${scen_l}/hil-manifest.json" <<JSON_L_EOF
{
  "schema_version": 1,
  "board": "fpb-ra4t1",
  "lease_duration": "15m",
  "cases": [
    {"id": "examples/fpb_ra4t1/a", "elf": "${scen_l}/1.elf", "mode": "jlink_memprobe", "symbol": "g_ok", "min_advance": 1, "seconds": 1},
    {"id": "examples/fpb_ra4t1/b", "elf": "${scen_l}/2.elf", "mode": "jlink_memprobe", "symbol": "g_bad", "min_advance": 1, "seconds": 1},
    {"id": "examples/fpb_ra4t1/c", "elf": "${scen_l}/3.elf", "mode": "jlink_memprobe", "symbol": "g_bad", "min_advance": 1, "seconds": 1},
    {"id": "examples/fpb_ra4t1/d", "elf": "${scen_l}/4.elf", "mode": "jlink_memprobe", "symbol": "g_ok", "min_advance": 1, "seconds": 1}
  ]
}
JSON_L_EOF
set +e
FAKE_RA8_CI_LOG="${scen_l}/ra8_ci.log" \
  FAKE_PROBE_LOG="${scen_l}/probe.log" \
  FAKE_PROBE_FAIL_SYMBOL="g_bad" \
  RA8_CI_BIN="$fake_ra8_ci" \
  RA8_HIL_PROBE_SCRIPT="$fake_probe" \
  RA8_HIL_POST_RUN_CHECK="$fake_post_check" \
  RA8_HIL_DEPLOYMENT_FILE="${scen_l}/deploy.yml" \
  RA8_HIL_CAPTURE_DIAG_ON_FAIL=0 \
  "${script_dir}/run_main_hil.sh" \
  --board fpb-ra4t1 \
  --manifest "${scen_l}/hil-manifest.json" \
  --state-file "${scen_l}/suite.state" \
  --summary-file "${scen_l}/summary.json" \
  --junit-file "${scen_l}/junit.xml" \
  --max-failures 2 \
  --why "scenario-l" >/dev/null 2>&1
rc_l=$?
set -e
if [ "$rc_l" -eq 0 ]; then
  echo "FAIL: scenario L expected non-zero exit" >&2
  exit 1
fi
assert_file_exact "${scen_l}/suite.state" "examples/fpb_ra4t1/a" "scenario L stopped after 2nd failure (before d)"
python3 - "${scen_l}/junit.xml" <<'PY'
import sys, xml.etree.ElementTree as ET
suite = ET.parse(sys.argv[1]).getroot().find("testsuite")
assert suite is not None
assert suite.attrib["tests"] == "3", suite.attrib
assert suite.attrib["failures"] == "2", suite.attrib
PY
echo "PASS: scenario L (--max-failures 2 via run_main_hil.sh)"
