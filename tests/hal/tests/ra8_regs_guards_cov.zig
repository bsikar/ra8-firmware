//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Coverage top-up for out-of-range nullptr guards in RA8D2 register-accessor headers.

const std = @import("std");
const soc = @import("ra8_regs");
const ht = @import("hal_test_types.zig");

const t_oor_index: u8 = 0xFF;

test "acmphs guard" {
    try std.testing.expect(soc.acmphs.ra8_acmphs(t_oor_index) == null);
    try std.testing.expect(soc.acmphs.ra8_acmphs(0) != null);
}

test "cnecc guard" {
    try std.testing.expect(soc.cnecc.ra8_cnecc(t_oor_index) == null);
    try std.testing.expect(soc.cnecc.ra8_cnecc(0) != null);
}

test "dotf guard" {
    try std.testing.expect(soc.dotf.ra8_dotf_regs(t_oor_index) == null);
    try std.testing.expect(soc.dotf.ra8_dotf_regs(0) != null);
}

test "port guard" {
    try std.testing.expect(soc.port.ra8_port(@as(ht.Ra8Port, t_oor_index)) == null);
    try std.testing.expect(soc.port.ra8_port(ht.ra8_port_0) != null);
}

test "ssie guard" {
    try std.testing.expect(soc.ssie.ra8_ssie(t_oor_index) == null);
    try std.testing.expect(soc.ssie.ra8_ssie(0) != null);
}

test "ulpt guard" {
    try std.testing.expect(soc.ulpt.ra8_ulpt(t_oor_index) == null);
    try std.testing.expect(soc.ulpt.ra8_ulpt(0) != null);
}
