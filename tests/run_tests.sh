#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
#
# tests/run_tests.sh -- run ctest against a previously built tree.
#
# Mirrors tests/build_tests.sh: defaults to tests/build-<os>/, switches to
# tests/build-cov-<os>/ when invoked with `--coverage`, and uses the dedicated
# UBSan tree for `--ubsan`. Assumes the matching build_tests.sh invocation has
# already run; if the build dir is missing this script exits with a clear error
# rather than implicitly reconfiguring (so accidental flag mismatches can't
# silently delete a coverage build).
#
# Usage:
#
#     tests/run_tests.sh                        # run tests in tests/build-<os>/
#     tests/run_tests.sh --coverage             # run tests in tests/build-cov-<os>/
#     tests/run_tests.sh --shard 1/4            # run deterministic shard 1 of 4
#     RA8_TEST_SHARD=2/4 tests/run_tests.sh     # env-var shard selection
#
# Any extra args after the wrapper flags are forwarded to ctest, e.g.:
#
#     tests/run_tests.sh -R test_ra8_acmphs --output-on-failure
#

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# shellcheck source=scripts/lib/parallelism.sh
. "$SCRIPT_DIR/../scripts/lib/parallelism.sh"

MODE="fast"
SHARD_SPEC="${RA8_TEST_SHARD:-}"
CTEST_ARGS=()
SCOPED_REGEX=""
has_scoped_regex=0
has_parallel_flag=0
has_include_flag=0
expect_regex_arg=0

while [[ $# -gt 0 ]]; do
  arg="$1"
  if ((expect_regex_arg)); then
    SCOPED_REGEX="$arg"
    has_scoped_regex=1
    expect_regex_arg=0
    CTEST_ARGS+=("$arg")
    shift
    continue
  fi
  case "$arg" in
    --coverage)
      MODE="coverage"
      shift
      ;;
    --ubsan)
      MODE="ubsan"
      shift
      ;;
    --shard)
      if [[ $# -lt 2 || -z "$2" ]]; then
        echo "error: --shard requires a <k>/<n> argument" >&2
        exit 2
      fi
      SHARD_SPEC="$2"
      shift 2
      ;;
    --shard=*)
      SHARD_SPEC="${arg#--shard=}"
      if [[ -z "$SHARD_SPEC" ]]; then
        echo "error: --shard= requires a <k>/<n> argument" >&2
        exit 2
      fi
      shift
      ;;
    -R | --tests-regex)
      expect_regex_arg=1
      CTEST_ARGS+=("$arg")
      shift
      ;;
    -R*)
      SCOPED_REGEX="${arg#-R}"
      has_scoped_regex=1
      CTEST_ARGS+=("$arg")
      shift
      ;;
    --tests-regex=*)
      SCOPED_REGEX="${arg#--tests-regex=}"
      has_scoped_regex=1
      CTEST_ARGS+=("$arg")
      shift
      ;;
    -j | -j* | --parallel | --parallel=*)
      has_parallel_flag=1
      CTEST_ARGS+=("$arg")
      shift
      ;;
    -I | -I* | --tests-information | --tests-information=*)
      has_include_flag=1
      CTEST_ARGS+=("$arg")
      shift
      ;;
    *)
      CTEST_ARGS+=("$arg")
      shift
      ;;
  esac
done

if ((expect_regex_arg)); then
  echo "error: -R / --tests-regex requires a regex argument" >&2
  exit 2
fi

if [[ -n "$SHARD_SPEC" ]] && ((has_include_flag)); then
  echo "error: --shard / RA8_TEST_SHARD cannot be combined with -I / --tests-information" >&2
  exit 2
fi

OS_SUFFIX=""
if [ "$(uname -s)" = "Linux" ]; then
  OS_SUFFIX="-linux"
elif [ "$(uname -s)" = "Darwin" ]; then
  OS_SUFFIX="-darwin"
fi

if [[ "$MODE" == "coverage" ]]; then
  BUILD_DIR="$SCRIPT_DIR/build-cov${OS_SUFFIX}"
  LABEL="coverage (RA8_MCDC=ON)"
elif [[ "$MODE" == "ubsan" ]]; then
  BUILD_DIR="$SCRIPT_DIR/build-ubsan${OS_SUFFIX}"
  LABEL="ubsan (RA8_SANITIZE=undefined)"
  # Make any undefined behaviour a hard test failure, with a stack trace.
  export UBSAN_OPTIONS="halt_on_error=1:print_stacktrace=1"
else
  BUILD_DIR="$SCRIPT_DIR/build${OS_SUFFIX}"
  LABEL="fast"
fi

if [[ ! -d "$BUILD_DIR" ]]; then
  echo "error: build dir not found: $BUILD_DIR" >&2
  if [[ "$MODE" == "fast" ]]; then
    echo "       run: tests/build_tests.sh" >&2
  else
    echo "       run: tests/build_tests.sh --$MODE" >&2
  fi
  exit 1
fi

echo "==> ra8-firmware tests: running ($LABEL)"
echo "    build dir : $BUILD_DIR"

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT
ALL_JSON="$TMP_DIR/all_tests.json"
ctest --test-dir "$BUILD_DIR" --show-only=json-v1 >"$ALL_JSON"

# CTest exits successfully when a configuration accidentally registers zero
# tests.  It also stayed green when the application-test glob lost 36 suites
# during the products-tier move.  Freeze the recovered population as a
# shrink-only floor: adding tests needs no maintenance, while an intentional
# removal must explain and update this number in the same change.
# Five downloader test sources are helper translation units compiled into their
# owning canonical executables; they are intentionally not standalone CTest
# cases. Updated under RA8FW-1563 after removing 41 redundant CMake-globbed C
# suites whose assertions live in Zig-native suites (floor 691 -> 650 across
# macOS/Linux; 786 registered on Linux; two Linux-specific Alphabet Soup cases
# stay disabled on macOS). Scoped -R / --tests-regex invocations bypass the
# full-suite floor while still requiring at least one matching CTest case.
# Train 3 floor (650 -> 150) updated under RA8FW-1571 (150 -> 120 after porting 30 security C suites to Zig; 125 on Linux).
MIN_TEST_COUNT=120
MATCHED_JSON=""
TEST_COUNT="$(python3 -c \
  'import json, sys; print(len(json.load(open(sys.argv[1], encoding="utf-8")).get("tests", [])))' \
  "$ALL_JSON")"

if ((has_scoped_regex)) && [[ -n "$SCOPED_REGEX" ]]; then
  MATCHED_JSON="$TMP_DIR/matched_tests.json"
  ctest --test-dir "$BUILD_DIR" --show-only=json-v1 -R "$SCOPED_REGEX" >"$MATCHED_JSON"
  MATCH_COUNT="$(python3 -c \
    'import json, sys; print(len(json.load(open(sys.argv[1], encoding="utf-8")).get("tests", [])))' \
    "$MATCHED_JSON")"
  if [[ ! "$MATCH_COUNT" =~ ^[0-9]+$ ]] || ((MATCH_COUNT < 1)); then
    echo "error: scoped CTest regex '$SCOPED_REGEX' matched 0 test(s)" >&2
    exit 1
  fi
  echo "    tests     : $MATCH_COUNT matched (scoped regex; floor $MIN_TEST_COUNT bypassed)"
else
  if [[ ! "$TEST_COUNT" =~ ^[0-9]+$ ]] || ((TEST_COUNT < MIN_TEST_COUNT)); then
    echo "error: only $TEST_COUNT host test(s) registered; floor is $MIN_TEST_COUNT" >&2
    echo "       a successful CTest run over a shrunken suite is not a valid result" >&2
    exit 1
  fi
  echo "    tests     : $TEST_COUNT (floor: $MIN_TEST_COUNT)"
fi

CTEST_SHARD_ARGS=()
if [[ -n "$SHARD_SPEC" ]]; then
  SHARD_SOURCE_JSON="$ALL_JSON"
  if [[ -n "$MATCHED_JSON" ]]; then
    SHARD_SOURCE_JSON="$MATCHED_JSON"
  fi
  SHARD_CMD=(python3 "$SCRIPT_DIR/shard_tests.py" --shard "$SHARD_SPEC" --all-json "$SHARD_SOURCE_JSON")
  SHARD_JSON="$("${SHARD_CMD[@]}")"
  SHARD_COUNT="$(python3 -c 'import json,sys; print(json.loads(sys.argv[1])["shard_count"])' "$SHARD_JSON")"
  CANDIDATE_COUNT="$(python3 -c 'import json,sys; print(json.loads(sys.argv[1])["matched_count"])' "$SHARD_JSON")"
  SHARD_CTEST_I="$(python3 -c 'import json,sys; print(json.loads(sys.argv[1])["ctest_i"])' "$SHARD_JSON")"
  echo "    shard     : $SHARD_SPEC ($SHARD_COUNT of $CANDIDATE_COUNT tests)"
  if ((SHARD_COUNT == 0)); then
    echo "    (empty shard; nothing to run)"
    exit 0
  fi
  CTEST_SHARD_ARGS=(-I "$SHARD_CTEST_I")
fi

CTEST_PARALLEL_ARGS=()
if ((has_parallel_flag == 0)); then
  JOBS="$(ra8_max_jobs)"
  CTEST_PARALLEL_ARGS=(--parallel "$JOBS")
  echo "    jobs      : $JOBS"
fi

ctest --test-dir "$BUILD_DIR" --output-on-failure --timeout 60 \
  "${CTEST_PARALLEL_ARGS[@]}" \
  ${CTEST_SHARD_ARGS[@]+"${CTEST_SHARD_ARGS[@]}"} \
  ${CTEST_ARGS[@]+"${CTEST_ARGS[@]}"}
