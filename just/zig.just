# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
#
# Command surface for the root Zig build graph (RA8FW-339), the prerequisite for
# retiring CMake (RA8FW-332). Every recipe here dispatches to a step `build.zig`
# already owns: no compiler flags, include paths or warning suppressions live
# in this file, because a command layer that starts assembling compiler
# arguments has re-created the problem this migration is trying to retire.
#
# CMake stays authoritative. The CMake-backed recipes (`just tests::build`,
# `just apps::build`, `just apps::compile_commands`) are untouched, so both
# surfaces can be run on the same machine and compared.

set working-directory := ".."

# Zig toolchain. `zig` on PATH by default, the same resolution
# tests/cmake/zig_library.cmake and cmake/ra8_app/zig_libs.cmake perform with
# find_program(); RA8_ZIG names a pinned or out-of-PATH install instead.

export RA8_ZIG := env('RA8_ZIG', 'zig')

# Show the Zig build-graph help menu
default:
    @echo ""
    @echo "ZIG - Root Zig build graph (the migrated slice of the CMake build)"
    @echo ""
    @echo "COMMANDS:"
    @echo "  just zig::build             Build the migrated Zig archives"
    @echo "  just zig::test              Run every suite in the slice"
    @echo "  just zig::test_c            Run the unmodified C suites only"
    @echo "  just zig::test_zig          Run the Zig-native suites only"
    @echo "  just zig::test_soup         Run the vendored xz-embedded suite"
    @echo "  just zig::arm               Cross-build every app in app_table.zig"
    @echo "  just zig::rust-arm          Cross-build paired Rust firmware apps (examples/ek_ra8d2)"
    @echo "  just zig::compile_commands  Emit the graph's compile_commands.json"
    @echo "  just zig::analysis          Prove every compile command still compiles"
    @echo "  just zig::shapes            Check the app-shape ledger against the tree"
    @echo "  just zig::abi               Prove the Zig-to-C ABI contract
    @echo "  just zig::gen-tool          Build zig-out/bin/ra8_gen"
    @echo "  just zig::gen-check         Run native Zig generator checks""
    @echo "  just zig::parity            Print the slice manifest"
    @echo "  just zig::threadx-m33       Build the ThreadX kernel for CPU1 (Cortex-M33)"
    @echo "  just zig::threadx-m33-modules  Build the ThreadX Module Manager for CPU1"
    @echo "  just zig::txm-m33              Build the ThreadX module library for CPU1 modules"
    @echo "  just zig::txm-hello-m33        Build the hello-world ThreadX module for CPU1"
    @echo "  just zig::txm-tour-m33         Build the syscall-tour ThreadX module for CPU1"
    @echo "  just zig::txm-translate-m33    Build the translation module's shell for CPU1"
    @echo "  just zig::txm-touch-led-m33    Build the touch-to-LED demo module for CPU1"
    @echo "  just zig::threadx-m85-modules  Build the ThreadX Module Manager for the M85"
    @echo "  just zig::netxduo-host        Compile the ThreadX Linux port and NetX, run the ra8_ipif harness"
    @echo "  just zig::tools               Build and test every host app and developer tool"
    @echo "  just zig::host-tests          Run the full host C/C++/fuzz test suite via tests/build.zig"
    @echo "  just zig::txm-module-check     Build Zig module probes via C, check relocations"
    @echo "  just zig::checks               Run native Zig build, file-size, freestanding, and path checks"
    @echo "  just zig::stack-usage          Enforce STACK_BYTES budgets across .su files"
    @echo "  just zig::app-sizes            Print ELF text/data/bss size report"
    @echo "  just zig::dfu-tool             Verify native Zig DFU sign/encrypt/stage tool"
    @echo "  just zig::clean             Remove this graph's build outputs"
    @echo ""
    @echo "The CMake path is unchanged: just tests::build, just apps::build,"
    @echo "just apps::compile_commands. Both surfaces build the same sources."
    @echo ""

# Fail closed when no Zig toolchain is reachable. CMake hard-errors in the same
# situation (`migrated Zig library requires zig on PATH`), so a recipe that

# skipped instead would report a pass for a build that never happened.
_zig:
    #!/usr/bin/env bash
    set -euo pipefail
    if ! command -v "${RA8_ZIG}" >/dev/null 2>&1; then
        echo "error: no Zig toolchain found as '${RA8_ZIG}'." >&2
        echo "       Install the pinned Zig 0.17.0, or set RA8_ZIG to its path." >&2
        exit 1
    fi

# Build the migrated Zig archives of the slice
build: _zig
    "${RA8_ZIG}" build

# Build and run every suite in the slice: Zig-native, C, and vendored
test: _zig
    "${RA8_ZIG}" build test

# Run the unmodified C acceptance suites against the Zig archives
test_c: _zig
    "${RA8_ZIG}" build test-c

# Run the Zig-native unit suites of the migrated libraries
test_zig: _zig
    "${RA8_ZIG}" build test-zig

# Compile the vendored xz-embedded decoder and run its first-party suite
test_soup: _zig
    "${RA8_ZIG}" build test-soup

# Cross-build every example application in tests/zig_build_graph/app_table.zig
arm: _zig
    "${RA8_ZIG}" build arm

# Cross-build paired Rust firmware apps in tests/zig_build_graph/rust_apps.zig
rust-arm: _zig
    "${RA8_ZIG}" build rust-arm

# Emit zig-out/analysis/compile_commands.json for the TUs this graph compiles
compile_commands: _zig
    "${RA8_ZIG}" build compile-db

# Re-run every distinct compile command of that database against its own TU
analysis: _zig
    "${RA8_ZIG}" build analysis

# Hold the committed app-shape ledger to the tree's ra8_add_app() declarations
shapes: _zig
    "${RA8_ZIG}" build shapes

# Prove the Zig-to-C ABI contract of the migrated archives, negative controls included
abi: _zig
    "${RA8_ZIG}" build abi

# Build and install the native Zig generator tool (ra8_gen)
gen-tool: _zig
    "${RA8_ZIG}" build gen-tool

# Run native Zig generator checks (SBOM, pinouts, driver-status, bluenoise, chapter-map, atlas)
gen-check: _zig
    "${RA8_ZIG}" build gen-check

# Print the slice manifest the CMake-side parity check reads
parity: _zig
    "${RA8_ZIG}" build parity

# Build the ThreadX kernel for CPU1 (Cortex-M33) as libthreadx_m33.a
threadx-m33: _zig
    "${RA8_ZIG}" build threadx-m33

# Build the ThreadX Module Manager for CPU1 (Cortex-M33) as libthreadx_m33_modules.a
threadx-m33-modules: _zig
    "${RA8_ZIG}" build threadx-m33-modules

# The library a CPU1 ThreadX module links (RA8FW-413).
txm-m33: _zig
    "${RA8_ZIG}" build txm-m33

txm-hello-m33: _zig
    "${RA8_ZIG}" build txm-hello-m33

# The syscall-tour module for CPU1 (RA8FW-1023).
txm-tour-m33: _zig
    "${RA8_ZIG}" build txm-tour-m33

# The translation module's shell for CPU1 (RA8FW-680).
txm-translate-m33: _zig
    "${RA8_ZIG}" build txm-translate-m33

# The touch-to-LED demo module for CPU1 (RA8FW-1262).
txm-touch-led-m33: _zig
    "${RA8_ZIG}" build txm-touch-led-m33

# The ThreadX Module Manager for the M85 (RA8FW-426).
threadx-m85-modules: _zig
    "${RA8_ZIG}" build threadx-m85-modules

# The ra8_ipif host harness over the vendored ThreadX Linux port and NetX Duo
# (RA8FW-1065).
netxduo-host: _zig
    "${RA8_ZIG}" build netxduo-host

# Zig as ThreadX module objects through the C backend and gcc, with the
# data-relocation check on the linked probes (RA8FW-540).
txm-module-check: _zig
    "${RA8_ZIG}" build txm-module-check

# Build and test every host app and developer tool with a build.zig (RA8FW-1489).
tools: _zig
    "${RA8_ZIG}" build tools
# Run the full host C/C++/fuzz test suite via tests/build.zig (RA8FW-1486/1487).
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

# Remove this graph's own build outputs; no CMake tree is touched
clean:
    rm -rf zig-out .zig-cache
