// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/misc/src/test_ra8_board_ek_ra8d2_io_expander_sw4.c`.

const std = @import("std");
const c = @import("misc_part1_test_compat");
const fw_core = @import("fw_core");
const soc = @import("soc_ra8");

const k_test_u15_riic_channel: u8 = 1;
const k_test_u15_sw4_probe_byte: u8 = 0x5A;
const k_test_u15_iodir_all_outputs: u8 = 0xFF;

fn resetState() void {
    c.ra8_fake_mmap_reset();
    fw_core.pin_validator.reset();
}

test "apply_sw4 writes the caller's byte to the U15 OUTPUT register" {
    resetState();
    const riic1 = soc.i2c.ra8_i2c_regs(k_test_u15_riic_channel).?;
    riic1.*.ICSR2 = @as(u8, soc.i2c.k_ra8_i2c_msk_icsr2_tdre);

    const err = c.ra8_board_io_expander_apply_sw4(k_test_u15_sw4_probe_byte);
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, err);
    try std.testing.expectEqual(k_test_u15_sw4_probe_byte, riic1.*.ICDRT);
}

test "apply_sw4 programs U15 IODIR to all outputs" {
    resetState();
    const riic1 = soc.i2c.ra8_i2c_regs(k_test_u15_riic_channel).?;
    riic1.*.ICSR2 = @as(u8, soc.i2c.k_ra8_i2c_msk_icsr2_tdre) | @as(u8, soc.i2c.k_ra8_i2c_msk_icsr2_tend);

    const err = c.ra8_board_io_expander_apply_sw4(k_test_u15_sw4_probe_byte);
    try std.testing.expectEqual(c.k_ra8_ok, err);
    try std.testing.expectEqual(k_test_u15_iodir_all_outputs, riic1.*.ICDRT);
}

test "apply_sw4 propagates a U15 write timeout" {
    resetState();
    const err = c.ra8_board_io_expander_apply_sw4(k_test_u15_sw4_probe_byte);
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, err);
}
