#!/bin/bash -p
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
# SHEBANG-SECURITY: -p blocks BASH_ENV and exported-function startup injection.
#
# scripts/ci/run_affected_gate.sh -- PR CI dispatcher using ra8_ci_tools affected.
#
# Usage:
#   /bin/bash -p scripts/ci/run_affected_gate.sh <job-name> [base-sha]
#
# Supported <job-name> values:
#   test-suites | eil-ek-ra8d2 | eil-fpb-ra8e1 | eil-fpb-ra4t1

set -euo pipefail

job_name="${1:-}"
base_sha="${2:-}"

case "$job_name" in
  test-suites | eil-ek-ra8d2 | eil-fpb-ra8e1 | eil-fpb-ra4t1) ;;
  *)
    echo "usage: run_affected_gate.sh <test-suites|eil-ek-ra8d2|eil-fpb-ra8e1|eil-fpb-ra4t1> [base-sha]" >&2
    exit 2
    ;;
esac

if [ -n "$base_sha" ]; then
  if ! git cat-file -e "${base_sha}^{commit}" 2>/dev/null; then
    git fetch --no-tags --depth=1 origin "$base_sha" ||
      git fetch --no-tags --depth=50 origin "${GITHUB_BASE_REF:-dev}"
  fi
  base_ref="$base_sha"
else
  base_ref="origin/${GITHUB_BASE_REF:-dev}"
  if ! git cat-file -e "${base_ref}^{commit}" 2>/dev/null; then
    git fetch --no-tags --depth=50 origin "${GITHUB_BASE_REF:-dev}"
  fi
fi

plan_json="$(/bin/bash -p scripts/ci/ra8_ci_tools.sh affected --base "$base_ref" --head HEAD)"
printf 'affected-ci plan (%s):\n%s\n' "$job_name" "$plan_json"

if [ "$job_name" = "test-suites" ] && { [ -z "${RA8_TEST_SHARD:-}" ] || [[ "${RA8_TEST_SHARD}" == 1/* ]]; }; then
  echo "language-ledger: running unit tests and shrinks-only check vs ${base_ref}..."
  python3 scripts/checks/test_language_ledger.py
  python3 scripts/checks/check_language_ledger.py --base "$base_ref"
fi

if [ "$job_name" = "test-suites" ]; then
  run_tests="0"
  ctest_regex=""
  host_targets=()
  while IFS= read -r line; do
    case "$line" in
      RA8_PLAN_RUN=*) run_tests="${line#RA8_PLAN_RUN=}" ;;
      RA8_PLAN_REGEX=*) ctest_regex="${line#RA8_PLAN_REGEX=}" ;;
      RA8_PLAN_TARGET=*) host_targets+=("${line#RA8_PLAN_TARGET=}") ;;
    esac
  done < <(/bin/bash -p scripts/ci/ra8_ci_tools.sh affected --base "$base_ref" --head HEAD --shell-job test-suites)

  if [ "$run_tests" = "0" ]; then
    echo "affected-ci: skipping test-suites (no affected host tests)."
    exit 0
  fi
  if [ "${#host_targets[@]}" -gt 0 ] && [ -n "$ctest_regex" ]; then
    if grep -q 'b\.step("host-tests"' build.zig; then
      changed_csv="$(git diff --name-only "$base_ref" HEAD | tr '\n' ',' | sed 's/,$//')"
      if [ -n "$changed_csv" ]; then
        if [ -n "${RA8_TEST_SHARD:-}" ]; then
          echo "affected-ci: running scoped host tests (shard $RA8_TEST_SHARD)..."
          exec zig build host-tests -Dchanged="$changed_csv" -Dshard="$RA8_TEST_SHARD"
        fi
        echo "affected-ci: running scoped host tests..."
        exec zig build host-tests -Dchanged="$changed_csv"
      fi
    fi
    echo "affected-ci: building ${#host_targets[@]} scoped host test target(s)..."
    /bin/bash -p tests/build_tests.sh --targets "${host_targets[@]}"
    echo "affected-ci: running scoped ctest regex: $ctest_regex"
    /bin/bash -p tests/run_tests.sh -R "$ctest_regex"
    exit 0
  fi
  if [ -n "${RA8_TEST_SHARD:-}" ]; then
    echo "affected-ci: running full host tests (shard $RA8_TEST_SHARD)."
    if grep -q 'b\.step("host-tests"' build.zig; then
      exec zig build host-tests -Dshard="$RA8_TEST_SHARD"
    fi
    /bin/bash -p tests/build_tests.sh
    exec /bin/bash -p tests/run_tests.sh --shard "$RA8_TEST_SHARD"
  fi
  echo "affected-ci: running full ra8-ci test-suites."
  exec ra8-ci test-suites
fi

case "$job_name" in
  eil-ek-ra8d2) board_target="ek-ra8d2" ;;
  eil-fpb-ra8e1) board_target="fpb-ra8e1" ;;
  eil-fpb-ra4t1) board_target="fpb-ra4t1" ;;
esac

board_run="0"
board_mode="skip"
apps=()
while IFS= read -r line; do
  case "$line" in
    RA8_BOARD_RUN=*) board_run="${line#RA8_BOARD_RUN=}" ;;
    RA8_BOARD_MODE=*) board_mode="${line#RA8_BOARD_MODE=}" ;;
    RA8_BOARD_APP=*) apps+=("${line#RA8_BOARD_APP=}") ;;
  esac
done < <(/bin/bash -p scripts/ci/ra8_ci_tools.sh affected --base "$base_ref" --head HEAD --shell-job "$job_name")

if [ "$board_run" = "0" ] || [ "$board_mode" = "skip" ]; then
  echo "affected-ci: skipping $job_name (board not affected)."
  exit 0
fi

if [ "$board_mode" = "scoped" ] && [ "${#apps[@]}" -gt 0 ]; then
  echo "affected-ci: running scoped EIL ($board_target): ${apps[*]}"
  /bin/bash -p scripts/emu/smoke.sh --target "$board_target" "${apps[@]}"
  exit 0
fi

echo "affected-ci: running full ra8-ci $job_name."
exec ra8-ci "$job_name"
