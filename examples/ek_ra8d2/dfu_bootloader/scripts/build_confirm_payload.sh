#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
#
# build_confirm_payload.sh -- build the confirming copy-to-run sample payload.
#
# Compiles confirm_payload.zig as a pure-Zig freestanding executable importing
# `ra8_dfu` and `ra8_hal`, linked once at image.layout.run_base (0x22020000).
#
# Usage: examples/ek_ra8d2/dfu_bootloader/scripts/build_confirm_payload.sh [build_dir] [out.bin]
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
APP_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
REPO_ROOT="$(cd "$APP_DIR/../../.." && pwd)"
BLD="${1:-/tmp/confirm_payload_build}"
OUT="${2:-$BLD/confirm_payload.bin}"
ELF="${OUT%.bin}.elf"

ZIG="${ZIG_BIN:-zig}"

mkdir -p "$BLD" "$(dirname "$OUT")"

(cd "$APP_DIR/payload" && \
  "$ZIG" build --release=small --cache-dir "$BLD/zig-cache" -p "$BLD/out")

cp "$BLD/out/bin/confirm_payload" "$ELF"
"$ZIG" run "$REPO_ROOT/build/elf_tool.zig" -- bin "$ELF" "$OUT"
echo "confirm_payload: $OUT ($(wc -c <"$OUT" | tr -d ' ') bytes), elf: $ELF"
