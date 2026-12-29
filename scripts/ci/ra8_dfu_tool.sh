#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
#
# Launcher for `tools/ra8_dfu_tool`. Resolves Zig, builds with
# package-local cache on demand, and forwards argv unchanged.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "${SCRIPT_DIR}/../.." && pwd)"
TOOL_DIR="${ROOT}/tools/ra8_dfu_tool"

if [ -n "${RA8_DFU_TOOL:-}" ] && [ -x "${RA8_DFU_TOOL}" ]; then
  exec "${RA8_DFU_TOOL}" "$@"
fi

ZIG="${ZIG:-${RA8_ZIG:-}}"
if [ -z "${ZIG}" ]; then
  if command -v zig >/dev/null 2>&1; then
    ZIG="$(command -v zig)"
  elif [ -x "${HOME}/.local/zig/zig" ]; then
    ZIG="${HOME}/.local/zig/zig"
  elif [ -x "${HOME}/opt/zig-0.17.0/zig" ]; then
    ZIG="${HOME}/opt/zig-0.17.0/zig"
  fi
fi
if [ -z "${ZIG}" ]; then
  echo "ra8_dfu_tool.sh: FATAL -- zig not found." >&2
  exit 2
fi

"${ZIG}" build \
  --build-file "${TOOL_DIR}/build.zig" \
  --cache-dir "${TOOL_DIR}/build/cache" \
  --prefix "${TOOL_DIR}/build" \
  -Doptimize=ReleaseSafe >/dev/null

exec "${TOOL_DIR}/build/bin/ra8_dfu_tool" "$@"
