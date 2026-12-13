#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
#
# Build app-level shared libraries directly via their per-library build.zig.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
ZIG_BIN="${RA8_ZIG:-zig}"

shared_dirs() {
  find "$REPO_ROOT/apps/shared_libs" -mindepth 2 -maxdepth 2 -name build.zig -type f -print0 |
    sort -z |
    while IFS= read -r -d '' build_file; do dirname "$build_file"; done
}

resolve_libs() {
  local wanted="$1" dir
  while IFS= read -r dir; do
    if [ "$wanted" = all ] || [ "${dir##*/}" = "$wanted" ]; then
      printf '%s\n' "$dir"
    fi
  done < <(shared_dirs)
}

build_all() {
  local wanted="$1" dir found=0
  while IFS= read -r dir; do
    found=1
    echo "==> Building ${dir#"$REPO_ROOT/"}"
    (cd "$dir" && "$ZIG_BIN" build)
  done < <(resolve_libs "$wanted")
  if [ "$found" -eq 0 ]; then
    echo "unknown shared library '$wanted'; run 'just apps::shared::list'" >&2
    return 2
  fi
}

build_all "${1:-all}"
