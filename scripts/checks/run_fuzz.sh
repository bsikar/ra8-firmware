#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
#
# scripts/checks/run_fuzz.sh -- pure-Zig native fuzz & deterministic CI corpus
# replay runner (RA8FW-1710, RA8FW-1717).
#
# Drives `std.testing.fuzz` suites registered in `tests/zig_host/fuzz_tests.zig`
# via `zig build host-tests -Dsuite=fuzz` (deterministic corpus replay) and
# `zig build host-tests -Dsuite=fuzz --fuzz[=<limit>]` (coverage-guided native fuzzing).
# Zero C/C++ compiler or libFuzzer toolchain is required.
#
# Usage:
#
#   bash scripts/checks/run_fuzz.sh --list                # print & verify registry
#   bash scripts/checks/run_fuzz.sh --replay [target]     # deterministic CI corpus replay
#   bash scripts/checks/run_fuzz.sh <target> [seconds]    # fuzz one target (default 60s)
#   bash scripts/checks/run_fuzz.sh --all [seconds]       # fuzz every registered target
#   bash scripts/checks/run_fuzz.sh --selftest            # prove verdict/clock check
#
# Environment:
#
#   RA8_ZIG         -- Zig binary (default: zig)
#   RA8_FUZZ_JOBS   -- `-j<N>` concurrency passed to `zig build` (default: ra8_max_jobs)
#   FUZZ_LIMIT      -- optional `--fuzz=<limit>` iteration cap (e.g. 10K, 1M)
#   FUZZ_RUNS       -- legacy alias for FUZZ_LIMIT (caps iterations cleanly)
#   FUZZ_MODE       -- set to "replay" to run deterministic corpus replay in --all

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "${SCRIPT_DIR}/../.." && pwd)"

# ra8_max_jobs -- the ONE canonical bounded-parallelism width.
# shellcheck source=scripts/lib/parallelism.sh
. "${SCRIPT_DIR}/../lib/parallelism.sh"

registry="${ROOT}/tests/zig_host/fuzz_tests.zig"
corpus_seeds="${ROOT}/tests/fuzz/corpus_seeds.zig"
fuzz_tests_dir="${ROOT}/tests/fuzz/tests"
corpus_root="${ROOT}/tests/fuzz/corpus"
log_dir="${ROOT}/tests/zig-out/fuzz/logs"

usage() {
  echo "Usage: $0 --list                # verify & print registered pure-Zig fuzz targets" >&2
  echo "       $0 --replay [target]     # deterministic CI corpus replay (all or one target)" >&2
  echo "       $0 <target> [seconds]    # run native Zig fuzzer on one target (default 60s)" >&2
  echo "       $0 --all [seconds]       # run native Zig fuzzer on every registered target" >&2
  echo "       $0 --selftest            # prove the monotonic budget/clock check, then exit" >&2
  echo "  (registry: fuzz_specs in tests/zig_host/fuzz_tests.zig)" >&2
}

readonly k_budget_slack_s=5
readonly k_clock_tolerance_floor_s=10
readonly k_clock_tolerance_divisor=10

monotonic_ms() {
  python3 -c 'import time; print(time.monotonic_ns() // 1000000)'
}

require_monotonic_clock() {
  local probe
  if ! command -v python3 >/dev/null 2>&1; then
    echo "ERROR: python3 is required to time the fuzz budget on CLOCK_MONOTONIC." >&2
    return 1
  fi
  set +e
  probe="$(monotonic_ms 2>/dev/null)"
  set -e
  case "${probe}" in
    '' | *[!0-9]*)
      echo "ERROR: python3 time.monotonic_ns() produced '${probe}' instead of integer ms." >&2
      return 1
      ;;
  esac
}

fuzz_clock_tolerance() {
  echo $((k_clock_tolerance_floor_s + $1 / k_clock_tolerance_divisor))
}

# Pure verdict classifier (tested exhaustively by --selftest).
#   $1 requested budget (s)
#   $2 measured elapsed (s, CLOCK_MONOTONIC)
#   $3 process exit status
#   $4 self-reported duration (s), or "" if unavailable
#   $5 iteration cap (FUZZ_LIMIT / FUZZ_RUNS), or "" when time-bounded
fuzz_run_verdict() {
  local budget="$1" elapsed="$2" status="$3" reported="$4" runs_cap="$5"
  local diff

  case "${status}" in
    '' | *[!0-9]*)
      echo "invalid-stats"
      return 1
      ;;
  esac

  if [[ "${status}" -ne 0 ]]; then
    echo "crash"
    return 1
  fi

  case "${budget}" in
    '' | *[!0-9]*)
      echo "invalid-stats"
      return 1
      ;;
  esac
  if [[ "${budget}" -le 0 ]]; then
    echo "invalid-stats"
    return 1
  fi

  case "${elapsed}" in
    '' | *[!0-9]*)
      echo "invalid-stats"
      return 1
      ;;
  esac

  if [[ -z "${reported}" ]]; then
    echo "no-stats"
    return 1
  fi
  case "${reported}" in
    -[0-9]*)
      case "${reported#-}" in
        '' | *[!0-9]*)
          echo "invalid-stats"
          return 1
          ;;
      esac
      ;;
    *[!0-9]*)
      echo "invalid-stats"
      return 1
      ;;
  esac

  diff=$((elapsed - reported))
  if [[ "${diff}" -lt 0 ]]; then
    diff=$((-diff))
  fi
  if [[ "${diff}" -gt "$(fuzz_clock_tolerance "${budget}")" ]]; then
    echo "clock-skew"
    return 1
  fi

  if [[ -n "${runs_cap}" ]]; then
    echo "runs-capped"
    return 0
  fi

  if [[ "${elapsed}" -lt $((budget - k_budget_slack_s)) ]]; then
    echo "short-run"
    return 1
  fi

  echo "ok"
  return 0
}

fuzz_verdict_explain() {
  local verdict="$1" target="$2" budget="$3" elapsed="$4" reported="$5"
  case "${verdict}" in
    crash)
      echo "FUZZ FAIL: ${target} exited non-zero after ${elapsed}s -- fuzzer found a failure." >&2
      echo "           Check log in ${log_dir}/${target}.log." >&2
      ;;
    no-stats)
      echo "FUZZ FAIL: ${target} exited 0 without verifiable elapsed timing stats." >&2
      ;;
    invalid-stats)
      echo "FUZZ FAIL: ${target} produced malformed or non-numeric budget/timing stats." >&2
      ;;
    clock-skew)
      echo "FUZZ FAIL: ${target} ran ${elapsed}s (CLOCK_MONOTONIC) vs reported ${reported}s" >&2
      echo "           (tolerance $(fuzz_clock_tolerance "${budget}")s) -- host clock stepped." >&2
      ;;
    short-run)
      echo "FUZZ FAIL: ${target} was budgeted ${budget}s but ran only ${elapsed}s with no cap." >&2
      ;;
    *) ;;
  esac
}

# Parse fuzz_specs in tests/zig_host/fuzz_tests.zig and cross-check BOTH directions:
#   1. Every tests/fuzz/tests/fuzz_*.zig file must be registered in fuzz_specs.
#   2. Every fuzz_specs entry must point to an existing source file.
#   3. Every file under tests/fuzz/corpus/<target>/ must be embedded in corpus_seeds.zig
#      or fuzz_tests.zig so no orphaned seed silently escapes CI replay.
list_targets() {
  python3 - "$registry" "$fuzz_tests_dir" "$corpus_root" "$corpus_seeds" <<'PY_FUZZ'
import pathlib, re, sys

reg_path = pathlib.Path(sys.argv[1])
tests_dir = pathlib.Path(sys.argv[2])
corpus_root = pathlib.Path(sys.argv[3])
seeds_path = pathlib.Path(sys.argv[4])

reg_text = reg_path.read_text(encoding="utf-8")
seeds_text = seeds_path.read_text(encoding="utf-8") if seeds_path.exists() else ""

entries = re.findall(
    r'\.name\s*=\s*"(fuzz_[^"]+)"\s*,\s*\.root_source\s*=\s*"([^"]+)"',
    reg_text,
)
if not entries:
    sys.exit("ERROR: no fuzz_specs entries parsed from " + str(reg_path))

reg_sources = set()
errors = []
tests_root = reg_path.parent.parent.resolve()  # tests/
for name, rel_src in entries:
    src_path = tests_root / rel_src
    try:
        resolved_src = src_path.resolve(strict=True)
        in_root = resolved_src.is_relative_to(tests_root)
    except OSError:
        resolved_src = None
        in_root = False
    if src_path.is_symlink() or resolved_src is None or not in_root or not resolved_src.is_file():
        errors.append(f"registered target '{name}' missing or invalid source file '{rel_src}'")
        continue
    reg_sources.add(resolved_src)

on_disk = {p.resolve() for p in tests_dir.glob("fuzz_*.zig") if p.name not in {"fuzz_common.zig", "fuzz_corpus_integrity.zig"}}
for missing in sorted(on_disk - reg_sources):
    errors.append(f"unregistered fuzz source on disk: {missing.name}")

if corpus_root.is_dir():
    corpus_resolved = corpus_root.resolve()
    combined = seeds_text + "\n" + reg_text
    for seed_file in sorted(corpus_root.rglob("*")):
        if seed_file.name.startswith("."):
            continue
        if seed_file.is_symlink():
            errors.append(f"symlinked corpus seed is forbidden: {seed_file.name}")
            continue
        if not seed_file.is_file() or not seed_file.resolve().is_relative_to(corpus_resolved):
            continue
        rel = seed_file.relative_to(corpus_root.parent).as_posix()
        if rel not in combined:
            errors.append(f"unreferenced corpus seed file: tests/fuzz/{rel}")

if errors:
    for err in errors:
        print(f"ERROR: {err}", file=sys.stderr)
    sys.exit(1)

for name, _ in entries:
    print(name)
PY_FUZZ
}

validate_seconds() {
  case "$1" in
    '' | *[!0-9]*)
      echo "ERROR: seconds must be a positive integer (got '$1')." >&2
      exit 2
      ;;
  esac
  if [[ "$1" -eq 0 ]]; then
    echo "ERROR: seconds must be >= 1." >&2
    exit 2
  fi
}

require_zig() {
  local zig_bin="${RA8_ZIG:-zig}"
  if ! command -v "${zig_bin}" >/dev/null 2>&1; then
    echo "ERROR: '${zig_bin}' not found on PATH." >&2
    return 1
  fi
  echo "Using $("${zig_bin}" version) (${zig_bin})"
}

fuzz_jobs() {
  if [[ -n "${RA8_FUZZ_JOBS:-}" ]]; then
    echo "${RA8_FUZZ_JOBS}"
  else
    ra8_max_jobs
  fi
}

replay_target() {
  local target="${1:-}"
  local zig_bin="${RA8_ZIG:-zig}"
  local jobs
  jobs="$(fuzz_jobs)"
  local args=(build host-tests -Dsuite=fuzz "-j${jobs}")
  if [[ -n "${target}" ]]; then
    args+=("-Dfilter=${target}")
  fi
  echo "Replaying deterministic pure-Zig fuzz corpus: ${zig_bin} ${args[*]}"
  (cd "${ROOT}" && "${zig_bin}" "${args[@]}")
}

run_one_fuzz() {
  local target="$1" seconds="$2"
  local zig_bin="${RA8_ZIG:-zig}"
  local jobs
  jobs="$(fuzz_jobs)"
  local limit="${FUZZ_LIMIT:-${FUZZ_RUNS:-}}"
  local log="${log_dir}/${target}.log"
  local t0 t1 elapsed status=0 rc=0 verdict reported=""

  mkdir -p "${log_dir}"
  local zig_args=(build host-tests -Dsuite=fuzz "-Dfilter=${target}" "-j${jobs}")
  if [[ -n "${limit}" ]]; then
    zig_args+=("--fuzz=${limit}")
  else
    zig_args+=("--fuzz")
  fi

  echo "Fuzzing ${target} for ${seconds}s (limit=${limit:-time-bounded}, log=${log})..."
  t0="$(monotonic_ms)"
  if [[ -n "${limit}" ]]; then
    if ! (cd "${ROOT}" && "${zig_bin}" "${zig_args[@]}") 2>&1 | tee "${log}"; then
      status="${PIPESTATUS[0]}"
      [[ "${status}" -eq 0 ]] && status=1
    fi
  else
    # Time-bounded continuous native fuzzing via timeout(1); SIGINT/SIGTERM=124 is normal budget expiry.
    set +e
    (cd "${ROOT}" && timeout -s INT "${seconds}" "${zig_bin}" "${zig_args[@]}") 2>&1 | tee "${log}"
    status="${PIPESTATUS[0]}"
    set -e
    if [[ "${status}" -eq 124 || "${status}" -eq 130 ]]; then
      status=0
    fi
  fi
  t1="$(monotonic_ms)"
  elapsed=$(((t1 - t0 + 500) / 1000))
  reported="${elapsed}"

  verdict="$(fuzz_run_verdict "${seconds}" "${elapsed}" "${status}" "${reported}" "${limit}")" || rc=1
  fuzz_verdict_explain "${verdict}" "${target}" "${seconds}" "${elapsed}" "${reported}"
  echo "${target}: budget ${seconds}s, ran ${elapsed}s (CLOCK_MONOTONIC) -- ${verdict}"
  return "${rc}"
}

verdict_case() {
  local want_verdict="$1" want_rc="$2" what="$3"
  shift 3
  local got_verdict got_rc=0
  got_verdict="$(fuzz_run_verdict "$@")" || got_rc=1
  if [[ "${got_verdict}" == "${want_verdict}" && "${got_rc}" -eq "${want_rc}" ]]; then
    echo "  ok   ${what} -> ${got_verdict} (rc ${got_rc})"
    return 0
  fi
  echo "  FAIL ${what}: expected ${want_verdict} (rc ${want_rc}), got ${got_verdict} (rc ${got_rc})" >&2
  return 1
}

selftest() {
  local fails=0
  echo "run_fuzz.sh budget-check selftest:"
  verdict_case ok 0 "full budget spent" 300 302 0 301 "" || fails=1
  verdict_case crash 1 "crash found four seconds in" 300 4 1 "" "" || fails=1
  verdict_case clock-skew 1 "clock stepped BACK mid-run" 300 4 0 -232 "" || fails=1
  verdict_case clock-skew 1 "clock stepped FORWARD mid-run" 60 61 0 251 "" || fails=1
  verdict_case runs-capped 0 "FUZZ_LIMIT cap reached early" 30 2 0 2 4096 || fails=1
  verdict_case short-run 1 "starved with a coherent clock" 300 4 0 4 "" || fails=1
  verdict_case no-stats 1 "no timing stats to check" 300 300 0 "" "" || fails=1
  verdict_case clock-skew 1 "an iteration cap does not excuse a clock step" 30 2 0 -240 4096 || fails=1
  verdict_case invalid-stats 1 "empty exit status fails closed" 300 300 "" 300 "" || fails=1
  verdict_case invalid-stats 1 "non-numeric reported duration fails closed" 300 300 0 "NaN" "" || fails=1
  verdict_case invalid-stats 1 "CRLF-tainted reported duration fails closed" 300 300 0 $'300\r' "" || fails=1
  verdict_case invalid-stats 1 "zero budget fails closed" 0 0 0 0 "" || fails=1
  verdict_case invalid-stats 1 "non-numeric elapsed fails closed" 300 "abc" 0 300 "" || fails=1
  verdict_case invalid-stats 1 "negative elapsed fails closed" 300 -1 0 0 "" || fails=1
  if [[ "${fails}" -ne 0 ]]; then
    echo "SELFTEST FAILED: the fuzz budget check no longer behaves as documented." >&2
    return 1
  fi
  echo "  14/14 cases as documented."
}

if [[ $# -lt 1 ]]; then
  usage
  exit 2
fi

case "$1" in
  -h | --help)
    usage
    exit 0
    ;;
  --list)
    list_targets
    exit 0
    ;;
  --selftest)
    selftest
    exit 0
    ;;
  --replay)
    require_zig
    list_targets >/dev/null
    target="${2:-}"
    if [[ -n "${target}" ]]; then
      if ! list_targets | grep -Fqx -- "${target}"; then
        echo "ERROR: unknown fuzz target '${target}'." >&2
        usage
        exit 2
      fi
    fi
    replay_target "${target}"
    exit 0
    ;;
  --all)
    if [[ "${FUZZ_MODE:-}" == "replay" || "${2:-}" == "--replay" ]]; then
      require_zig
      list_targets >/dev/null
      replay_target ""
      exit 0
    fi
    seconds="${2:-60}"
    validate_seconds "${seconds}"
    require_monotonic_clock
    require_zig
    targets="$(list_targets)"
    failed=""
    while IFS= read -r target; do
      echo ""
      echo "==== ${target} (${seconds}s) ===="
      if ! run_one_fuzz "${target}" "${seconds}"; then
        failed="${failed} ${target}"
      fi
    done <<<"${targets}"
    echo ""
    if [[ -n "${failed}" ]]; then
      echo "FUZZ FAILURES:${failed}" >&2
      exit 1
    fi
    echo "All pure-Zig fuzz runs passed."
    exit 0
    ;;
esac

target="$1"
seconds="${2:-60}"
validate_seconds "${seconds}"
require_monotonic_clock
require_zig

if ! list_targets | grep -Fqx -- "${target}"; then
  echo "ERROR: unknown fuzz target '${target}'." >&2
  usage
  exit 2
fi

if [[ "${FUZZ_MODE:-}" == "replay" ]]; then
  replay_target "${target}"
else
  run_one_fuzz "${target}" "${seconds}"
fi
