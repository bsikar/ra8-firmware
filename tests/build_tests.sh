#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
#
# tests/build_tests.sh -- configure + build the host unit-test suite.
#
# Two build modes are supported, each rooted in its own out-of-tree
# directory so toggling between them does not invalidate the other:
#
#   default     ->  tests/build-<os>/        (RA8_MCDC=OFF, fast iteration)
#   --coverage  ->  tests/build-cov-<os>/    (RA8_MCDC=ON, llvm-cov MC/DC)
#
# Coverage rebuilds are expensive (every TU is recompiled with
# -fcoverage-mcdc / -fprofile-instr-generate). Keeping the two trees
# separate means a `just quality::local::test` after
# `just quality::local::mcdc` is still incremental. `<os>` is `darwin` or
# `linux`, preventing incompatible host outputs from sharing a cache.
#
# Usage:
#
#     tests/build_tests.sh                      # fast full unit-test build
#     tests/build_tests.sh --coverage           # MC/DC-instrumented build
#     tests/build_tests.sh --targets t1 t2 ...  # scoped CMake target build
#
# Environment overrides:
#     CMAKE   -- cmake binary (default: cmake on PATH)
#     CC, CXX -- host compilers. When unset, a C23-capable compiler is
#                auto-selected (see pick below); a bare `cc` is often an
#                older gcc that rejects `typedef enum : uint8_t`.
#

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# ra8_max_jobs -- the ONE canonical bounded-parallelism width. The host
# suite links 500+ test executables; capping the build here is what keeps this
# gate from spawning `ld` per core when it shares the box with other jobs.
# shellcheck source=scripts/lib/parallelism.sh
. "$SCRIPT_DIR/../scripts/lib/parallelism.sh"

CMAKE="${CMAKE:-cmake}"

MODE="fast"
TARGETS=()
while [[ $# -gt 0 ]]; do
  case "$1" in
    --coverage)
      MODE="coverage"
      shift
      ;;
    --ubsan)
      MODE="ubsan"
      shift
      ;;
    --targets)
      shift
      while [[ $# -gt 0 && "$1" != --* ]]; do
        TARGETS+=("$1")
        shift
      done
      ;;
    *)
      echo "usage: tests/build_tests.sh [--coverage|--ubsan] [--targets <t1> [t2 ...]]" >&2
      exit 2
      ;;
  esac
done

OS_SUFFIX=""
if [ "$(uname -s)" = "Linux" ]; then
  OS_SUFFIX="-linux"
elif [ "$(uname -s)" = "Darwin" ]; then
  OS_SUFFIX="-darwin"
fi

if [[ "$MODE" == "coverage" ]]; then
  BUILD_DIR="$SCRIPT_DIR/build-cov${OS_SUFFIX}"
  CMAKE_ARGS=(-DRA8_MCDC=ON)
  LABEL="coverage (RA8_MCDC=ON)"
elif [[ "$MODE" == "ubsan" ]]; then
  BUILD_DIR="$SCRIPT_DIR/build-ubsan${OS_SUFFIX}"
  CMAKE_ARGS=(-DRA8_SANITIZE=undefined)
  LABEL="ubsan (RA8_SANITIZE=undefined)"
else
  BUILD_DIR="$SCRIPT_DIR/build${OS_SUFFIX}"
  CMAKE_ARGS=()
  LABEL="fast"
fi

# Auto-select a C23-capable host compiler (clang >= 17 or gcc >= 13) when the
# caller has not pinned one. Shared with the coverage builds via the helper so
# the whole host-test tooling agrees on the compiler.
# shellcheck source=scripts/builders/select_host_compiler.sh
. "$SCRIPT_DIR/../scripts/builders/select_host_compiler.sh"
ra8_select_host_compiler || exit 1
echo "    using CC=$CC CXX=$CXX"

CMAKE_ARGS+=("-DCMAKE_C_COMPILER=$CC")
CMAKE_ARGS+=("-DCMAKE_CXX_COMPILER=$CXX")

# Prefer Ninja + lld on clean trees so 800+ unit-test binaries compile and link
# in parallel without GNU Make / ld.bfd bottlenecks; keep Make-specific `-k`
# only when building an existing Makefile tree without build.ninja.
BUILD_TOOL_FLAGS=(-k)
if command -v ninja >/dev/null 2>&1 && [[ ! -f "$BUILD_DIR/Makefile" || -f "$BUILD_DIR/build.ninja" ]]; then
  CMAKE_ARGS+=(-G Ninja)
  BUILD_TOOL_FLAGS=(-k 0)
fi
if command -v ld.lld >/dev/null 2>&1 && [[ "$(basename "$CC")" == clang* ]]; then
  CMAKE_ARGS+=("-DCMAKE_EXE_LINKER_FLAGS_INIT=-fuse-ld=lld")
  CMAKE_ARGS+=("-DCMAKE_SHARED_LINKER_FLAGS_INIT=-fuse-ld=lld")
fi

# Parallelism is the bounded canonical width (RA8_MAX_JOBS /
# CMAKE_BUILD_PARALLEL_LEVEL / host core count), not a raw nproc, so N gate
# jobs sharing one box do not each link across every core.
JOBS="$(ra8_max_jobs)"

echo "==> ra8-firmware tests: building ($LABEL)"
echo "    build dir : $BUILD_DIR"
echo "    jobs      : $JOBS"

mkdir -p "$BUILD_DIR"

"$CMAKE" -B "$BUILD_DIR" -S "$SCRIPT_DIR" \
  -DCMAKE_EXPORT_COMPILE_COMMANDS=ON \
  "${CMAKE_ARGS[@]}"

TARGET_ARGS=()
if ((${#TARGETS[@]} > 0)); then
  if [[ -f "$BUILD_DIR/test_target_map.json" ]]; then
    mapfile -t RESOLVED_TARGETS < <(
      python3 -c '
import json, sys
with open(sys.argv[1], encoding="utf-8") as f:
    tmap = json.load(f)
seen = set()
for raw in sys.argv[2:]:
    mapped = tmap.get(raw, raw)
    if mapped not in seen:
        seen.add(mapped)
        print(mapped)
' "$BUILD_DIR/test_target_map.json" "${TARGETS[@]}"
    )
    TARGET_ARGS=(--target "${RESOLVED_TARGETS[@]}")
    echo "    targets   : ${RESOLVED_TARGETS[*]} (from ${#TARGETS[@]} requested)"
  else
    TARGET_ARGS=(--target "${TARGETS[@]}")
    echo "    targets   : ${TARGETS[*]}"
  fi
fi

# Keep going on compile errors: a red gate then reports EVERY failing TU in
# one run instead of the first, so toolchain-specific -Wconversion sweeps
# converge in a single iteration.
"$CMAKE" --build "$BUILD_DIR" --parallel "$JOBS" \
  ${TARGET_ARGS[@]+"${TARGET_ARGS[@]}"} -- "${BUILD_TOOL_FLAGS[@]}"

echo ""
echo "==> Build complete. Run with:"
if [[ "$MODE" == "coverage" ]]; then
  echo "    tests/run_tests.sh --coverage"
else
  echo "    tests/run_tests.sh"
fi
