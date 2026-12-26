# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
#
# Emulator-in-the-Loop (EIL) recipes backed by pure-Zig `zig build eil` and
# `tools/eil_harness` (pinned to bsikar/ra8-emulator in tools/eil_harness/build.zig.zon).

set working-directory := ".."

export RA8_ZIG := env('RA8_ZIG', 'zig')

# Show the emulator help menu
default:
    @echo ""
    @echo "EMU - Pure-Zig EIL Verification (ra8_eil)"
    @echo ""
    @echo "COMMANDS:"
    @echo "  just apps::emulator::eil [BOARD]           Run full EIL gate (default: ek-ra8d2)"
    @echo "  just apps::emulator::only APP [BOARD]      Run a single app in ra8_eil"
    @echo "  just apps::emulator::ra8p1                 Run RA8P1 foundation EIL gate"
    @echo "  just apps::emulator::cli-canary            Build standalone ra8_emulator CLI canary"
    @echo ""

# Run full EIL gate for a board (ek-ra8d2, fpb-ra8e1, fpb-ra4t1, ra8p1)
eil BOARD="ek-ra8d2":
    "${RA8_ZIG}" build eil -Dboard={{ BOARD }}

# Build and run a single app in ra8_eil (default board: ek-ra8d2)
only APP BOARD="ek-ra8d2":
    "${RA8_ZIG}" build eil -Dboard={{ BOARD }} -Donly={{ APP }}

# Run RA8P1 foundation EIL gate
ra8p1:
    "${RA8_ZIG}" build eil -Dboard=ra8p1

# Build standalone ra8_emulator CLI canary from tools/eil_harness
cli-canary:
    "${RA8_ZIG}" build --build-file tools/eil_harness/build.zig emu-cli-canary -Dbuild-cli=true
