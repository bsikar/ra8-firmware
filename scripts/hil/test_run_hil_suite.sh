#!/bin/bash -p
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
# Unit harness for scripts/hil/run_hil_suite.sh using mock benchci and probe scripts.
set -euo pipefail

script_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
suite_script="${script_dir}/run_hil_suite.sh"

tmp_dir="$(mktemp -d)"
# shellcheck disable=SC2329  # invoked via EXIT trap below
cleanup() {
  rm -rf "$tmp_dir"
}
trap cleanup EXIT

fake_benchci="${tmp_dir}/fake_benchci.sh"
fake_probe="${tmp_dir}/fake_probe.sh"

cat >"$fake_benchci" <<'EOF'
#!/bin/bash -p
set -euo pipefail

log_file="${FAKE_BENCHCI_LOG:?}"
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
chmod +x "$fake_benchci"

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
FAKE_BENCHCI_LOG="${scen_a}/benchci.log" \
  FAKE_PROBE_LOG="${scen_a}/probe.log" \
  "$suite_script" \
  --board ek-ra8d2 \
  --manifest "${scen_a}/manifest.txt" \
  --state-file "${scen_a}/suite.state" \
  --class ci \
  --lease-duration 45m \
  --why "scenario-a" \
  --benchci "$fake_benchci" \
  --probe-script "$fake_probe"

assert_file_exact "${scen_a}/suite.state" $'case-1\ncase-2\ncase-3' "scenario A state file"
assert_file_exact "${scen_a}/probe.log" \
  $'--board ek-ra8d2 --hex /tmp/a.elf --symbol g_cnt_a --min-advance 5 --seconds 2\n--board ek-ra8d2 --hex /tmp/b.elf --symbol g_cnt_b --min-advance 10 --seconds 3 --failure-symbol g_err_b --max-failure-advance 0\n--board ek-ra8d2 --hex /tmp/c.elf --symbol g_cnt_c --min-advance 1 --seconds 1' \
  "scenario A probe invocations"
assert_file_exact "${scen_a}/benchci.log" \
  $'board take ek-ra8d2 --class ci --why scenario-a --duration 45m\nboard status ek-ra8d2\nboard status ek-ra8d2\nboard status ek-ra8d2\nboard free ek-ra8d2' \
  "scenario A benchci sequence"
echo "PASS: scenario A (multi-case pass)"

# Scenario B: Resume with pre-populated state file skips completed cases and runs only remaining.
scen_b="${tmp_dir}/b"
mkdir -p "$scen_b"
printf 'case-1\n' >"${scen_b}/suite.state"
FAKE_BENCHCI_LOG="${scen_b}/benchci.log" \
  FAKE_PROBE_LOG="${scen_b}/probe.log" \
  "$suite_script" \
  --board fpb-ra8e1 \
  --case 'case-1|/tmp/1.elf|g_cnt_1|5|2' \
  --case 'case-10|/tmp/10.elf|g_cnt_10|5|2' \
  --case 'case-2|/tmp/2.elf|g_cnt_2|5|2' \
  --state-file "${scen_b}/suite.state" \
  --benchci "$fake_benchci" \
  --probe-script "$fake_probe"

assert_file_exact "${scen_b}/suite.state" $'case-1\ncase-10\ncase-2' "scenario B state file"
assert_file_exact "${scen_b}/probe.log" \
  $'--board fpb-ra8e1 --hex /tmp/10.elf --symbol g_cnt_10 --min-advance 5 --seconds 2\n--board fpb-ra8e1 --hex /tmp/2.elf --symbol g_cnt_2 --min-advance 5 --seconds 2' \
  "scenario B skipped case-1 and ran case-10, case-2"
assert_file_exact "${scen_b}/benchci.log" \
  $'board take fpb-ra8e1 --class ci --why hil suite --duration 30m\nboard status fpb-ra8e1\nboard status fpb-ra8e1\nboard free fpb-ra8e1' \
  "scenario B benchci sequence"
echo "PASS: scenario B (resume skips completed cases)"

# Scenario C: Mid-suite yield_requested after case 1 triggers checkpoint -> free -> take -> cases 2 & 3.
scen_c="${tmp_dir}/c"
mkdir -p "$scen_c"
printf 'active\nyield_requested\nactive\n' >"${scen_c}/status.seq"
FAKE_BENCHCI_LOG="${scen_c}/benchci.log" \
  FAKE_PROBE_LOG="${scen_c}/probe.log" \
  FAKE_STATUS_SEQ_FILE="${scen_c}/status.seq" \
  FAKE_STATUS_IDX_FILE="${scen_c}/status.idx" \
  "$suite_script" \
  --board ek-ra8d2 \
  --case 'case-1|/tmp/1.elf|g_cnt_1|5|2' \
  --case 'case-2|/tmp/2.elf|g_cnt_2|5|2' \
  --case 'case-3|/tmp/3.elf|g_cnt_3|5|2' \
  --state-file "${scen_c}/suite.state" \
  --class human \
  --lease-duration 5h \
  --why "long run" \
  --benchci "$fake_benchci" \
  --probe-script "$fake_probe"

assert_file_exact "${scen_c}/suite.state" $'case-1\ncase-2\ncase-3' "scenario C state file"
assert_file_exact "${scen_c}/probe.log" \
  $'--board ek-ra8d2 --hex /tmp/1.elf --symbol g_cnt_1 --min-advance 5 --seconds 2\n--board ek-ra8d2 --hex /tmp/2.elf --symbol g_cnt_2 --min-advance 5 --seconds 2\n--board ek-ra8d2 --hex /tmp/3.elf --symbol g_cnt_3 --min-advance 5 --seconds 2' \
  "scenario C ran each case once"
assert_file_exact "${scen_c}/benchci.log" \
  $'board take ek-ra8d2 --class human --why long run --duration 5h\nboard status ek-ra8d2\nboard status ek-ra8d2\nboard checkpoint ek-ra8d2\nboard free ek-ra8d2\nboard take ek-ra8d2 --class human --why long run --duration 5h\nboard status ek-ra8d2\nboard free ek-ra8d2' \
  "scenario C yield/checkpoint/free/re-take sequence"
echo "PASS: scenario C (mid-suite yield/resume)"

# Scenario D: Case failure exits non-zero, frees board via trap, and does not record failed case.
scen_d="${tmp_dir}/d"
mkdir -p "$scen_d"
set +e
FAKE_BENCHCI_LOG="${scen_d}/benchci.log" \
  FAKE_PROBE_LOG="${scen_d}/probe.log" \
  FAKE_PROBE_FAIL_SYMBOL="g_cnt_2" \
  "$suite_script" \
  --board fpb-ra4t1 \
  --case 'case-1|/tmp/1.elf|g_cnt_1|5|2' \
  --case 'case-2|/tmp/2.elf|g_cnt_2|5|2' \
  --case 'case-3|/tmp/3.elf|g_cnt_3|5|2' \
  --state-file "${scen_d}/suite.state" \
  --benchci "$fake_benchci" \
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
assert_file_exact "${scen_d}/benchci.log" \
  $'board take fpb-ra4t1 --class ci --why hil suite --duration 30m\nboard status fpb-ra4t1\nboard status fpb-ra4t1\nboard free fpb-ra4t1' \
  "scenario D freed board via trap"
echo "PASS: scenario D (failure cleanup and state integrity)"
