#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
set -euo pipefail
REPO_ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
if [[ -n "${RA8_GEN_BIN:-}" && -x "${RA8_GEN_BIN}" ]]; then
  exec "${RA8_GEN_BIN}" chapter-map "$@"
fi
(cd "$REPO_ROOT" && "${RA8_ZIG:-zig}" build gen-tool >/dev/null)
exec "$REPO_ROOT/zig-out/bin/ra8_gen" chapter-map "$@"
