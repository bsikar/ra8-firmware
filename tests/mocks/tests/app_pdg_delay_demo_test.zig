// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Integration test: PDG delay-demo verdict logic (pure).
//! Mirrors examples/ek_ra8d2/hw_validated/hil/pdg_delay_demo/src/main.c.

const std = @import("std");
const c = @import("mocks_part2_compat");

const k_t_pdg_delay_code: u8 = 0x40;
const k_t_pdg_delay_max: u8 = 0x7F;

fn computeOk(dll: u8, powered: u8, bypass_off: u8) u8 {
    return if (dll != 0 and powered != 0 and bypass_off != 0) 1 else 0;
}

test "pdg_delay_demo: delay code in DLY[6:0] range" {
    _ = c;
    try std.testing.expect(k_t_pdg_delay_code <= k_t_pdg_delay_max);
    try std.testing.expect(k_t_pdg_delay_code != 0);
}

// MC/DC: 3 conditions `dll && powered && bypass_off`, N+1 = 4 vectors.
test "pdg_delay_demo: verdict MC/DC" {
    try std.testing.expectEqual(@as(u8, 1), computeOk(1, 1, 1));
    try std.testing.expectEqual(@as(u8, 0), computeOk(0, 1, 1));
    try std.testing.expectEqual(@as(u8, 0), computeOk(1, 0, 1));
    try std.testing.expectEqual(@as(u8, 0), computeOk(1, 1, 0));
}
