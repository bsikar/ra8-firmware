#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
#
# build_confirm_payload.sh -- build the confirming copy-to-run sample payload.
#
# Compiles confirm_payload.zig and links it at image.layout.run_base (0x22020000)
# with Zig (zig build-obj + zig ld.lld + build/elf_tool.zig) against
# libra8_dfu_boot.a, libra8_hal.a, libfw_core.a, and libfw_arch_armv8m.a.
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

# Build libra8_dfu_boot.a, libra8_hal.a, libfw_core.a, and libfw_arch_armv8m.a for cortex_m85 via Zig.
(cd "$REPO_ROOT/libs/security/ra8_dfu" && \
  "$ZIG" build -Dtarget=thumb-freestanding-eabihf -Dcpu=cortex_m85 -Doptimize=ReleaseSmall -p "$BLD/dfu")
(cd "$REPO_ROOT/libs/hal/ra8_hal" && \
  "$ZIG" build -Dtarget=thumb-freestanding-eabihf -Dcpu=cortex_m85 -Doptimize=ReleaseSmall -p "$BLD/hal")
(cd "$REPO_ROOT/libs/core/fw_core" && \
  "$ZIG" build -Dtarget=thumb-freestanding-eabihf -Dcpu=cortex_m85 -Doptimize=ReleaseSmall -p "$BLD/core")
(cd "$REPO_ROOT/libs/core/fw_arch_armv8m" && \
  "$ZIG" build -Dtarget=thumb-freestanding-eabihf -Dcpu=cortex_m85 -Doptimize=ReleaseSmall -p "$BLD/arch")

"$ZIG" build-obj \
  -target thumb-freestanding-eabihf -mcpu cortex_m85 -O ReleaseSmall \
  -fno-unwind-tables -fno-compiler-rt \
  -ffunction-sections -fdata-sections \
  "$APP_DIR/payload/confirm_payload.zig" \
  --cache-dir "$BLD/zig-cache" \
  -femit-bin="$BLD/confirm_payload.o"

"$ZIG" ld.lld \
  --gc-sections \
  -T "$APP_DIR/payload/confirm_payload.ld" \
  "$BLD/confirm_payload.o" \
  --start-group \
    "$BLD/dfu/lib/libra8_dfu_boot.a" \
    "$BLD/hal/lib/libra8_hal.a" \
    "$BLD/core/lib/libfw_core.a" \
    "$BLD/arch/lib/libfw_arch_armv8m.a" \
  --end-group \
  -o "$ELF"

"$ZIG" run "$REPO_ROOT/build/elf_tool.zig" -- bin "$ELF" "$OUT"
echo "confirm_payload: $OUT ($(wc -c <"$OUT" | tr -d ' ') bytes), elf: $ELF"
