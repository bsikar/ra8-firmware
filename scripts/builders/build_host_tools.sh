#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
#
# Discovery-driven build/clean dispatcher for compiled host tools.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
ZIG_BIN="${RA8_ZIG:-zig}"

tool_dirs() {
  # Every host tool is discovered through its build.zig under tools/<name>/.
  find "$REPO_ROOT/tools" -mindepth 2 -maxdepth 2 -name build.zig -type f -print0 |
    sort -z |
    while IFS= read -r -d '' build_file; do dirname "$build_file"; done | sort -u
}

resolve_tools() {
  local wanted="$1" dir
  while IFS= read -r dir; do
    if [ "$wanted" = all ] || [ "${dir##*/}" = "$wanted" ]; then
      printf '%s\n' "$dir"
    fi
  done < <(tool_dirs)
}

list_tools() {
  local dir
  while IFS= read -r dir; do printf '%s\n' "${dir##*/}"; done < <(tool_dirs)
}

build_one() {
  local dir="$1" name="${1##*/}"
  echo "==> Building tools/$name"
  if [ -f "$dir/build.zig" ]; then
    # Built through the Zig graph, installing its binary under build/bin/.
    if ! (cd "$dir" && "$ZIG_BIN" build --prefix build); then
      echo "tools/$name failed to build." >&2
      echo "Run 'just setup' and ensure the pinned Zig toolchain is on PATH (see docs/TOOLCHAIN.md)." >&2
      return 1
    fi
    return 0
  fi
  echo "tools/$name has no build.zig (cannot build without Zig)." >&2
  return 1
}

clean_one() {
  local dir="$1" name="${1##*/}"
  rm -rf -- "$dir/build" "$dir/zig-out" "$dir/.zig-cache"
  case "$name" in
    cache_bench) rm -f -- "$dir/cache_bench" "$dir/miniz_host.o" ;;
    reader_vmem) rm -f -- "$dir/reader_vmem" "$dir"/*.trace ;;
    glyph_bench) rm -f -- "$dir/glyph_bench" ;;
  esac
}

run_selftest() {
  local listed rc
  listed="$(list_tools)"
  [ -n "$listed" ] || { echo "selftest FAIL: list_tools returned empty" >&2; return 1; }
  rc=0
  bash "${BASH_SOURCE[0]}" unknown-action >/dev/null 2>&1 || rc=$?
  [ "$rc" -eq 2 ] || { echo "selftest FAIL: expected rc=2 for unknown action, got $rc" >&2; return 1; }
  rc=0
  bash "${BASH_SOURCE[0]}" clean __nonexistent_tool__ >/dev/null 2>&1 || rc=$?
  [ "$rc" -eq 2 ] || { echo "selftest FAIL: expected rc=2 for unknown tool, got $rc" >&2; return 1; }
  echo "build_host_tools.sh --selftest: PASS ($(printf '%s
' "$listed" | wc -l | tr -d ' ') tools discovered)"
}

main() {
  local action="${1:-}" wanted="${2:-all}" dir found=0
  case "$action" in
    list)
      list_tools
      return
      ;;
    --selftest)
      run_selftest
      return
      ;;
    build | clean) ;;
    *)
      echo "Usage: scripts/builders/build_host_tools.sh {list|build|clean|--selftest} [all|TOOL]" >&2
      return 2
      ;;
  esac
  while IFS= read -r dir; do
    found=1
    if [ "$action" = build ]; then
      build_one "$dir"
    else
      clean_one "$dir"
    fi
  done < <(resolve_tools "$wanted")
  if [ "$found" -eq 0 ]; then
    echo "unknown compiled host tool '$wanted'; run 'just tools::list'" >&2
    return 2
  fi
}

main "$@"
