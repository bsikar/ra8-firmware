//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Coverage top-up for out-of-range nullptr guards in RA8D2 register-accessor headers.

const std = @import("std");
const c = @import("hal_part2_compat");

const k_t_oor_index: u8 = 0xFF;

test "acmphs guard" {
    try std.testing.expect(c.ra8_acmphs(k_t_oor_index) == null);
    try std.testing.expect(c.ra8_acmphs(0) != null);
}

test "cnecc guard" {
    try std.testing.expect(c.ra8_cnecc(k_t_oor_index) == null);
    try std.testing.expect(c.ra8_cnecc(0) != null);
}

test "dotf guard" {
    try std.testing.expect(c.ra8_dotf_regs(k_t_oor_index) == null);
    try std.testing.expect(c.ra8_dotf_regs(0) != null);
}

test "port guard" {
    try std.testing.expect(c.ra8_port(@as(c.ra8_port_t, k_t_oor_index)) == null);
    try std.testing.expect(c.ra8_port(c.k_ra8_port_0) != null);
}

test "ssie guard" {
    try std.testing.expect(c.ra8_ssie(k_t_oor_index) == null);
    try std.testing.expect(c.ra8_ssie(0) != null);
}

test "ulpt guard" {
    try std.testing.expect(c.ra8_ulpt(k_t_oor_index) == null);
    try std.testing.expect(c.ra8_ulpt(0) != null);
}
