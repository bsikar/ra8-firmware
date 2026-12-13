#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
#
# Launcher for tools/ra8_emu_hil (RA8FW-1581). Builds on demand and execs the
# native Zig CLI with argv and exit status preserved.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
ROOT="$(cd "${SCRIPT_DIR}/../.." && pwd -P)"
TOOL_DIR="${ROOT}/tools/ra8_emu_hil"
TOOL_BIN="${TOOL_DIR}/build/bin/ra8_emu_hil"

needs_build=0
if [ ! -x "${TOOL_BIN}" ]; then
  needs_build=1
elif [ -n "$(find "${TOOL_DIR}/build.zig" "${TOOL_DIR}/build.zig.zon" "${TOOL_DIR}/src" -type f -newer "${TOOL_BIN}" -print -quit 2>/dev/null)" ]; then
  needs_build=1
fi

if [ "${needs_build}" -eq 1 ]; then
  ZIG="${ZIG:-}"
  if [ -z "${ZIG}" ]; then
    if command -v zig >/dev/null 2>&1; then
      ZIG="$(command -v zig)"
    elif [ -x "${HOME:-}/.local/zig/zig" ]; then
      ZIG="${HOME}/.local/zig/zig"
    elif [ -f "${ROOT}/scripts/builders/find_tools.sh" ]; then
      # shellcheck source=scripts/builders/find_tools.sh
      # shellcheck disable=SC1091
      . "${ROOT}/scripts/builders/find_tools.sh"
      ra8_find_zig_activate || true
      ZIG="$(command -v zig 2>/dev/null || true)"
    fi
  fi
  if [ -z "${ZIG}" ]; then
    echo "ra8_emu_hil.sh: FATAL -- zig not found. Set ZIG or put zig on PATH." >&2
    exit 2
  fi
  "${ZIG}" build \
    --build-file "${TOOL_DIR}/build.zig" \
    --cache-dir "${TOOL_DIR}/build/cache" \
    --prefix "${TOOL_DIR}/build" \
    -Doptimize=ReleaseSafe >/dev/null
fi

export RA8_REPO_ROOT="${RA8_REPO_ROOT:-${ROOT}}"
exec "${TOOL_BIN}" "$@"
