# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
#
# Command surface for the root Zig build graph. Every recipe here dispatches
# to a step `build.zig` owns: no compiler flags, include paths or warning
# suppressions live in this file.

set working-directory := ".."

# Zig toolchain. `zig` on PATH by default; RA8_ZIG names a pinned or
# out-of-PATH install instead.

export RA8_ZIG := env('RA8_ZIG', 'zig')

# Show the Zig build-graph help menu
default:
    @echo ""
    @echo "ZIG - Root Zig build graph"
    @echo ""
    @echo "COMMANDS:"
    @echo "  just zig::build             Build and install the default Zig library archives"
    @echo "  just zig::test              Run every suite in the slice"
    @echo "  just zig::test_zig          Run the Zig-native suites only"
    @echo "  just zig::freestanding-libs Compile-check all workspace libs/* for thumb-freestanding Cortex-M85"
    @echo "  just zig::test_codecs       Run the Zig codec suites"
    @echo "  just zig::arm               Cross-build every app in app_table.zig"
    @echo "  just zig::eil               Build ARM ELFs and run ra8_eil verification"
    @echo "  just zig::shapes            Check the app-shape ledger against the tree"
    @echo "  just zig::gen-tool          Build zig-out/bin/ra8_gen"
    @echo "  just zig::gen-check         Run native Zig generator checks"
    @echo "  just zig::parity            Print the slice manifest"
    @echo "  just zig::mod-hello-m33        Build the hello-world RMOD module for CPU1"
    @echo "  just zig::mod-tour-m33         Build the syscall-tour RMOD module for CPU1"
    @echo "  just zig::mod-translate-m33    Build the translation module's shell for CPU1"
    @echo "  just zig::mod-touch-led-m33    Build the touch-to-LED demo module for CPU1"
    @echo "  just zig::tcpip-host          Run the ra8_ipif host harness over posix_runtime and ra8_tcpip"
    @echo "  just zig::tools               Build and test every host app and developer tool"
    @echo "  just zig::host-tests          Run the full host test suite via tests/build.zig"
    @echo "  just zig::rtos-module-check    Build RMOD PIC relocation probes (optional Arm GNU GCC 13.3+)"
    @echo "  just zig::checks               Run native Zig freestanding, SG-offset, and tool-version checks"
    @echo "  just zig::stack-usage          Enforce STACK_BYTES budgets across .su files"
    @echo "  just zig::app-sizes            Print ELF text/data/bss size report"
    @echo "  just zig::dfu-tool             Verify native Zig DFU sign/encrypt/stage tool"
    @echo "  just zig::clean             Remove this graph's build outputs"
    @echo ""
    @echo ""

# Fail closed when no Zig toolchain is reachable, so a recipe that

# skipped instead would report a pass for a build that never happened.
_zig:
    #!/usr/bin/env bash
    set -euo pipefail
    if ! command -v "${RA8_ZIG}" >/dev/null 2>&1; then
        echo "error: no Zig toolchain found as '${RA8_ZIG}'." >&2
        echo "       Install the pinned Zig 0.17.0, or set RA8_ZIG to its path." >&2
        exit 1
    fi

# Build and install the default Zig library archives to zig-out/lib/
build: _zig
    "${RA8_ZIG}" build

# Build and run every suite in the root Zig build graph
test: _zig
    "${RA8_ZIG}" build test

# Run the Zig-native unit suites of the migrated libraries
test_zig: _zig
    "${RA8_ZIG}" build test-zig

# Non-lazy thumb-freestanding Cortex-M85 compile checks across all workspace libs/*
freestanding-libs: _zig
    "${RA8_ZIG}" build freestanding-libs

# Run the Zig codec suites
test_codecs: _zig
    "${RA8_ZIG}" build test-codecs

# Cross-build every example application in build/app_table.zig
arm: _zig
    "${RA8_ZIG}" build arm

# Hold the committed app-shape ledger to the tree's ra8_add_app() declarations
shapes: _zig
    "${RA8_ZIG}" build shapes

# Build and install the native Zig generator tool (ra8_gen)
gen-tool: _zig
    "${RA8_ZIG}" build gen-tool

# Run native Zig generator checks (SBOM, pinouts, driver-status, bluenoise, chapter-map, atlas)
gen-check: _zig
    "${RA8_ZIG}" build gen-check

# Print the build-graph slice manifest
parity: _zig
    "${RA8_ZIG}" build parity

mod-hello-m33: _zig
    "${RA8_ZIG}" build mod-hello-m33

# The syscall-tour module for CPU1 (RA8FW-1023).
mod-tour-m33: _zig
    "${RA8_ZIG}" build mod-tour-m33

# The translation module's shell for CPU1 (RA8FW-680).
mod-translate-m33: _zig
    "${RA8_ZIG}" build mod-translate-m33

# The touch-to-LED demo module for CPU1 (RA8FW-1262).
mod-touch-led-m33: _zig
    "${RA8_ZIG}" build mod-touch-led-m33

# The ra8_ipif host harness over the first-party Zig RTOS POSIX compat layer and ra8_tcpip.
tcpip-host: _zig
    "${RA8_ZIG}" build tcpip-host

# Optional RMOD PIC relocation probes (requires Arm GNU GCC 13.3+ on PATH
# or -Darm-gnu-toolchain=<dir> for GCC-only -msingle-pic-base; RA8FW-540).
rtos-module-check: _zig
    "${RA8_ZIG}" build rtos-module-check

# Build and test every host app and developer tool with a build.zig (RA8FW-1489).
tools: _zig
    "${RA8_ZIG}" build tools
# Run the full host test suite via tests/build.zig (RA8FW-1486/1487).
host-tests: _zig
    "${RA8_ZIG}" build host-tests
# Run native Zig build checks (RA8FW-1497).
checks: _zig
    "${RA8_ZIG}" build checks
# Enforce STACK_BYTES budgets natively (RA8FW-1494).
stack-usage: _zig
    "${RA8_ZIG}" build stack-usage

# Emit ELF text/data/bss size report natively (RA8FW-1495).
app-sizes: _zig
    "${RA8_ZIG}" build app-sizes
# Verify native Zig DFU tool (RA8FW-1492).
dfu-tool: _zig
    "${RA8_ZIG}" build dfu-tool

# Build ARM ELFs and run in-process EIL verification (RA8FW-2047).
eil: _zig
    "${RA8_ZIG}" build eil

# Remove this graph's own build outputs
clean:
    rm -rf zig-out .zig-cache
