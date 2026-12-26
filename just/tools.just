# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie

set working-directory := ".."

# Show tools help menu
default:
    @echo "TOOLS - Developer Utilities & Host Tools"
    @echo ""
    @echo "COMMANDS:"
    @echo "  just tools::list                            List discovered compiled host tools"
    @echo "  just tools::build                           Build all host developer tools"
    @echo "  just tools::build_one <tool>                Build one compiled host tool"
    @echo "  just tools::clean                           Remove all tool build artifacts"
    @echo "  just tools::mcp                             Run Model Context Protocol server selftest"
    @echo "  just tools::mcp_server                      Start the Model Context Protocol server"
    @echo "  just tools::jlink_w4 <bin> <base> [device]  Emit, but do not run, a J-Link w4 script"
    @echo "  just tools::bluenoise_update                Regenerate the blue-noise dither mask"
    @echo "  just tools::build_glyph_bench               Build glyph_bench standalone executable"
    @echo ""

# Remove all tool build artifacts
clean tool="all":
    bash scripts/builders/build_host_tools.sh clean "{{ tool }}"

# List every discovery-managed compiled host tool
list:
    bash scripts/builders/build_host_tools.sh list

# Build every discovered host developer tool; any missing dependency fails loud
build tool="all":
    bash scripts/builders/build_host_tools.sh build "{{ tool }}"

# Build one discovered host developer tool
build_one tool:
    bash scripts/builders/build_host_tools.sh build "{{ tool }}"

# Self-test the Model Context Protocol dev server (tools/mcp)
mcp:
    python3 tools/mcp/src/ra8_mcp.py --selftest

# Start the Model Context Protocol development server.
mcp_server:
    python3 tools/mcp/src/ra8_mcp.py

# Emit a J-Link commander script to stdout; this recipe never executes J-Link.
jlink_w4 binary base_address device="R7KA8D2KF_CPU0":
    bash scripts/builders/gen_jlink_w4.sh \
        {{ quote(binary) }} \
        {{ quote(base_address) }} \
        --device {{ quote(device) }}

# Regenerate the committed blue-noise dither threshold mask
bluenoise_update:
    #!/usr/bin/env bash
    set -euo pipefail
    zig_bin="${RA8_ZIG:-zig}"
    if ! command -v "$zig_bin" >/dev/null 2>&1 && [ ! -x "$zig_bin" ]; then
        echo "bluenoise_update: zig is required ($zig_bin not found)" >&2
        exit 127
    fi
    mask="libs/os/fw_gfx/src/internal/dither_mask.zig"
    "$zig_bin" build gen-tool && ./zig-out/bin/ra8_gen bluenoise-mask
    "$zig_bin" fmt "$mask"

# Build glyph_bench host executable
build_glyph_bench:
    "{{ just_executable() }}" tools::build_one glyph_bench
