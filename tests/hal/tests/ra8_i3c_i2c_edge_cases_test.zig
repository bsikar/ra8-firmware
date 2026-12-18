//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Edge-case and stress unit tests for the IIC_B (I3C in I2C-mode) controller.

const std = @import("std");
const c = @import("hal_part1_compat");

const k_i2c_probe_rounds: u8 = 5;
const k_i2c_oversize_bytes: usize = 1_000_000;
const k_iic_b_edge_target: u8 = 0x42;
const k_iic_b_edge_byte_a: u8 = 0xA5;
const k_iic_b_edge_byte_b: u8 = 0x5A;
const k_iic_b_edge_byte_c: u8 = 0x33;
const k_iic_b_edge_long_len: u32 = 1_000_000;

const s_iic_b_edge_cfg: c.ra8_i3c_i2c_cfg_t = .{
    .bus_hz = @intCast(c.k_ra8_i3c_i2c_speed_fast),
    .pclka_hz = 60_000_000,
};

const s_iic_b_edge_payload = [_]u8{
    k_iic_b_edge_byte_a,
    k_iic_b_edge_byte_b,
    k_iic_b_edge_byte_c,
};

var s_iic_b_edge_long: [k_i2c_oversize_bytes]u8 = @splat(0);
var s_nack_ch: u8 = 0;

fn prep() void {
    c.ra8_fake_mmap_reset();
    c.ra8_fake_mmio_reset();
    _ = c.ra8_mstp_init();
}

fn primeNtstAndBus(channel: u8) void {
    const reg = c.i3c_i2c_regs(channel);
    reg.?.*.NTST = @as(u32, c.k_ra8_i3c_i2c_msk_ntst_tdbef0) | @as(u32, c.k_ra8_i3c_i2c_msk_ntst_rdbff0);
    reg.?.*.BCST = @as(u32, c.k_ra8_i3c_i2c_msk_bcst_bfref);
}

fn iicBNackHook() callconv(.c) void {
    const reg = c.i3c_i2c_regs(s_nack_ch);
    if (reg != null) {
        reg.?.*.BST = reg.?.*.BST | @as(u32, c.k_ra8_i3c_i2c_msk_bst_nackdf);
    }
}

fn iicBNackHookArm(channel: u8) void {
    s_nack_ch = channel;
    c.ra8_fake_mmio_set_poll_hook(iicBNackHook);
}

fn iicBNackHookDisarm() void {
    c.ra8_fake_mmio_set_poll_hook(null);
}

test "iic_b bus-busy during START rejected on every retry" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_i3c_i2c_init(0, &s_iic_b_edge_cfg));
    const reg = c.i3c_i2c_regs(0);
    reg.?.*.BCST = 0;
    reg.?.*.CNDCTL = 0;

    for (0..k_i2c_probe_rounds) |_| {
        try std.testing.expectEqual(
            c.k_ra8_err_busy,
            c.ra8_i3c_i2c_write(0, k_iic_b_edge_target, &s_iic_b_edge_payload, 1, false),
        );
    }
    try std.testing.expectEqual(@as(u32, 0), reg.?.*.CNDCTL & @as(u32, c.k_ra8_i3c_i2c_msk_cndctl_stcnd));
}

test "iic_b NAK on address byte yields nack + STOP" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_i3c_i2c_init(0, &s_iic_b_edge_cfg));
    primeNtstAndBus(0);
    iicBNackHookArm(0);
    const r = c.ra8_i3c_i2c_write(0, k_iic_b_edge_target, &s_iic_b_edge_long, k_iic_b_edge_long_len, false);
    iicBNackHookDisarm();
    try std.testing.expectEqual(c.k_ra8_err_nack, r);
    try std.testing.expectEqual(@as(u32, c.k_ra8_i3c_i2c_msk_cndctl_spcnd), c.i3c_i2c_regs(0).?.*.CNDCTL);
}

test "iic_b NAK after address (data byte) yields nack + STOP" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_i3c_i2c_init(0, &s_iic_b_edge_cfg));
    primeNtstAndBus(0);
    iicBNackHookArm(0);
    const r = c.ra8_i3c_i2c_write(0, k_iic_b_edge_target, &s_iic_b_edge_long, k_iic_b_edge_long_len, false);
    iicBNackHookDisarm();
    try std.testing.expectEqual(c.k_ra8_err_nack, r);
    try std.testing.expectEqual(@as(u32, c.k_ra8_i3c_i2c_msk_cndctl_spcnd), c.i3c_i2c_regs(0).?.*.CNDCTL);
}

test "iic_b repeated-start: write+read transfer" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_i3c_i2c_init(0, &s_iic_b_edge_cfg));
    primeNtstAndBus(0);
    var rx: u8 = 0;
    const tx = [_]u8{ k_iic_b_edge_byte_a, k_iic_b_edge_byte_b };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_i3c_i2c_transfer(0, k_iic_b_edge_target, &tx, 2, @ptrCast(&rx), 1));
    const reg = c.i3c_i2c_regs(0);
    try std.testing.expectEqual(@as(u32, c.k_ra8_i3c_i2c_msk_cndctl_spcnd), reg.?.*.CNDCTL);
    try std.testing.expectEqual(@as(u32, c.k_ra8_i3c_i2c_msk_ackctl_acktwp), reg.?.*.ACKCTL);
}

test "iic_b clock-stretch limit: TDBEF0 never sets => hw_timeout" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_i3c_i2c_init(0, &s_iic_b_edge_cfg));
    const reg = c.i3c_i2c_regs(0);
    reg.?.*.BCST = @as(u32, c.k_ra8_i3c_i2c_msk_bcst_bfref);
    reg.?.*.NTST = 0;
    try std.testing.expectEqual(
        c.k_ra8_err_hw_timeout,
        c.ra8_i3c_i2c_write(0, k_iic_b_edge_target, &s_iic_b_edge_payload, 3, false),
    );
}

test "iic_b set_clock extreme values" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_i3c_i2c_init(0, &s_iic_b_edge_cfg));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_i3c_i2c_set_clock(0, 0, 60_000_000));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_i3c_i2c_set_clock(0, 100_000, 0));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_i3c_i2c_set_clock(99, 100_000, 60_000_000));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_i3c_i2c_set_clock(0, @intCast(c.k_ra8_i3c_i2c_speed_standard), 60_000_000));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_i3c_i2c_set_clock(0, @intCast(c.k_ra8_i3c_i2c_speed_fast), 60_000_000));
}
