#!/bin/bash -p
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
# SHEBANG-SECURITY: -p blocks BASH_ENV and exported-function startup injection.
#
# scripts/ci/run_affected_gate.sh -- PR CI dispatcher using select_affected.py.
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

plan_json="$(python3 scripts/ci/select_affected.py --base "$base_ref" --head HEAD)"
printf 'affected-ci plan (%s):\n%s\n' "$job_name" "$plan_json"

if [ "$job_name" = "test-suites" ]; then
  run_tests="$(
    python3 -c 'import json,sys; print("1" if json.loads(sys.argv[1])["run_host_tests"] else "0")' \
      "$plan_json"
  )"
  if [ "$run_tests" = "0" ]; then
    echo "affected-ci: skipping test-suites (no affected host tests)."
    exit 0
  fi
  ctest_regex="$(
    python3 -c 'import json,sys; print(json.loads(sys.argv[1])["ctest_regex"])' "$plan_json"
  )"
  mapfile -t host_targets < <(
    python3 -c 'import json,sys; print("\n".join(json.loads(sys.argv[1])["host_targets"]))' \
      "$plan_json"
  )
  if [ "${#host_targets[@]}" -gt 0 ] && [ -n "$ctest_regex" ]; then
    echo "affected-ci: building ${#host_targets[@]} scoped host test target(s)..."
    /bin/bash -p tests/build_tests.sh --targets "${host_targets[@]}"
    echo "affected-ci: running scoped ctest regex: $ctest_regex"
    /bin/bash -p tests/run_tests.sh -R "$ctest_regex"
    exit 0
  fi
  if [ -n "${RA8_TEST_SHARD:-}" ]; then
    echo "affected-ci: running full host tests (shard $RA8_TEST_SHARD)."
    /bin/bash -p tests/build_tests.sh
    exec /bin/bash -p tests/run_tests.sh --shard "$RA8_TEST_SHARD"
  fi
  echo "affected-ci: running full benchci test-suites."
  exec benchci test-suites
fi

case "$job_name" in
  eil-ek-ra8d2)
    json_key="eil_ek_ra8d2"
    board_target="ek-ra8d2"
    ;;
  eil-fpb-ra8e1)
    json_key="eil_fpb_ra8e1"
    board_target="fpb-ra8e1"
    ;;
  eil-fpb-ra4t1)
    json_key="eil_fpb_ra4t1"
    board_target="fpb-ra4t1"
    ;;
esac

board_run="$(
  python3 -c 'import json,sys; print("1" if json.loads(sys.argv[1])[sys.argv[2]]["run"] else "0")' \
    "$plan_json" "$json_key"
)"
board_mode="$(
  python3 -c 'import json,sys; print(json.loads(sys.argv[1])[sys.argv[2]]["mode"])' \
    "$plan_json" "$json_key"
)"
if [ "$board_run" = "0" ] || [ "$board_mode" = "skip" ]; then
  echo "affected-ci: skipping $job_name (board not affected)."
  exit 0
fi

if [ "$board_mode" = "scoped" ]; then
  mapfile -t apps < <(
    python3 -c 'import json,sys; print("\n".join(json.loads(sys.argv[1])[sys.argv[2]]["apps"]))' \
      "$plan_json" "$json_key"
  )
  if [ "${#apps[@]}" -gt 0 ]; then
    echo "affected-ci: running scoped EIL ($board_target): ${apps[*]}"
    /bin/bash -p scripts/emu/smoke.sh --target "$board_target" "${apps[@]}"
    exit 0
  fi
fi

echo "affected-ci: running full benchci $job_name."
exec benchci "$job_name"
