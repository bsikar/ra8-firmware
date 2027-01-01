#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
#
# Launcher for the native Zig `ra8_dev` developer and check CLI
# (`tools/ra8_dev`, RA8FW-1580). Resolves Zig, compiles `ra8_dev` with
# package-local caching on first/stale run, and hands over argv unchanged.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "${SCRIPT_DIR}/../.." && pwd)"
TOOL_DIR="${ROOT}/tools/ra8_dev"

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
  echo "ra8_dev.sh: FATAL -- zig not found. Set ZIG/RA8_ZIG or put zig on PATH." >&2
  exit 2
fi

TOOL_BIN="${TOOL_DIR}/build/bin/ra8_dev"
if [ ! -x "${TOOL_BIN}" ] || [ -n "$(find "${TOOL_DIR}/build.zig" "${TOOL_DIR}/build.zig.zon" "${TOOL_DIR}/src" -type f -newer "${TOOL_BIN}" -print -quit 2>/dev/null)" ]; then
  "${ZIG}" build \
    --build-file "${TOOL_DIR}/build.zig" \
    --cache-dir "${TOOL_DIR}/build/cache" \
    --prefix "${TOOL_DIR}/build" \
    -Doptimize=ReleaseSafe >/dev/null
fi

RA8_REPO_ROOT="${RA8_REPO_ROOT:-${ROOT}}" exec "${TOOL_BIN}" "$@"
