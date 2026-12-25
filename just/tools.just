# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie

set working-directory := ".."

# Show tools help menu
default:
    @echo "TOOLS - Developer Utilities & Desktop Apps"
    @echo ""
    @echo "COMMANDS:"
    @echo "  just tools::list                            List discovered compiled host tools"
    @echo "  just tools::build                           Build all host developer tools"
    @echo "  just tools::build_one <tool>                Build one compiled host tool"
    @echo "  just tools::clean                           Remove all tool build artifacts"
    @echo "  just tools::viewer                          Build headless rabook_viewer tool"
    @echo "  just tools::view <path>                     Open a .rabook file in the viewer"
    @echo "  just tools::mcp                             Run Model Context Protocol server selftest"
    @echo "  just tools::mcp_server                      Start the Model Context Protocol server"
    @echo "  just tools::jlink_w4 <bin> <base> [device]  Emit, but do not run, a J-Link w4 script"
    @echo "  just tools::books                           Recompile EPUB library into .rabook files"
    @echo "  just tools::rabook_golden                   Regenerate rabook parity fixtures"
    @echo "  just tools::rabook_fixture                  Regenerate the gray8 rabook fixture"
    @echo "  just tools::bluenoise_update                Regenerate the blue-noise dither mask"
    @echo "  just tools::bench_cache                     Run full memory/glyph cache benchmark sweep"
    @echo "  just tools::build_cache_bench               Build cache_bench standalone executable"
    @echo "  just tools::build_reader_vmem               Build reader_vmem standalone executable"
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

# Build the headless POSIX document viewer
viewer:
    bash scripts/builders/build_host_tools.sh build rabook_viewer

# Build and open a .rabook document in the viewer (use arrows to turn pages)
view file headless="0": viewer
    #!/usr/bin/env bash
    set -euo pipefail
    extra=()
    if [ "{{ headless }}" = "1" ]; then
        extra=(--headless --dump-ppm /tmp/ra8_view.ppm)
    fi
    tools/rabook_viewer/build/bin/rabook_viewer "{{ file }}" "${extra[@]}"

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

# Recompile the e-reader content library *.epub -> *.rabook
books:
    bash scripts/builders/books.sh

# Regenerate the host/device rabook byte-parity fixtures and format the Zig sources
rabook_golden:
    #!/usr/bin/env bash
    set -euo pipefail
    fixture_dir="apps/shared_libs/fw_rabook_compile/tests"
    bin_dir="apps/shared_libs/fw_rabook_compile/tests/fixtures"
    m33_fixture="examples/ek_ra8d2/hw_validated/hil/compile_on_m33/src/parity_fixture.zig"
    "${RA8_ZIG:-zig}" build gen-tool && ./zig-out/bin/ra8_gen rabook-parity \
        tests/fixtures/rabook_parity \
        "$bin_dir" \
        "$m33_fixture"
    ./zig-out/bin/ra8_gen rabook-parity --realbook \
        tests/fixtures/rabook_realbook \
        "$bin_dir"
    ./zig-out/bin/ra8_gen rabook-parity --downscale \
        "$fixture_dir/rabook_downscale_parity_fixture.zig"
    ./zig-out/bin/ra8_gen rabook-parity --color \
        "$fixture_dir/rabook_color_parity_fixture.zig"
    "${RA8_ZIG:-zig}" fmt \
        "$m33_fixture" \
        "$fixture_dir/rabook_downscale_parity_fixture.zig" \
        "$fixture_dir/rabook_color_parity_fixture.zig"

# Regenerate the ereader_rabook full-resolution gray8 fixture
rabook_fixture:
    #!/usr/bin/env bash
    set -euo pipefail
    "${RA8_ZIG:-zig}" build gen-tool && ./zig-out/bin/ra8_gen rabook-gray8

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

# Build cache_bench host executable
build_cache_bench:
    "{{ just_executable() }}" tools::build_one cache_bench

# Build reader_vmem host executable
build_reader_vmem:
    "{{ just_executable() }}" tools::build_one reader_vmem

# Build glyph_bench host executable
build_glyph_bench:
    "{{ just_executable() }}" tools::build_one glyph_bench

# Run the full cache benchmark toolchain (reader_vmem, cache_bench, glyph_bench)
bench_cache: build_cache_bench build_reader_vmem build_glyph_bench
    #!/usr/bin/env bash
    set -euo pipefail
    echo "==== reader_vmem: drive real fw_vmem, emit trace ===="
    tools/reader_vmem/build/bin/reader_vmem tools/reader_vmem/build/reader_vmem.trace
    echo "==== cache_bench: replay reader trace (SLRU) ===="
    tools/cache_bench/build/bin/cache_bench reader=tools/reader_vmem/build/reader_vmem.trace
    echo "==== cache_bench: block/frame-size sweep ===="
    tools/cache_bench/build/bin/cache_bench --sweep-block
    echo "==== glyph_bench: glyph-cache budget sweep ===="
    tools/glyph_bench/build/bin/glyph_bench
