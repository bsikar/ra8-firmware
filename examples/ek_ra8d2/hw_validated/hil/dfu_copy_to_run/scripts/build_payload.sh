#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
#
# build_payload.sh -- legacy C payload builder notice.
# The dfu_copy_to_run payload is pure Zig (`src/payload.zig`) and built via
# `zig build` (see `examples/ek_ra8d2/hw_validated/hil/dfu_copy_to_run/app.zon`).
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
APP_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
echo "build_payload.sh: src/payload.c and inc/payload_image.h were retired." >&2
echo "Build ${APP_DIR} with 'just apps::build dfu_copy_to_run' (Zig source: src/payload.zig)." >&2
exit 1
