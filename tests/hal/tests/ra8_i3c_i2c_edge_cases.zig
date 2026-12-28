//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Edge-case and stress unit tests for the IIC_B (I3C in I2C-mode) controller.

const std = @import("std");
const fw_core = @import("fw_core");
const hal = @import("ra8_hal");
const soc = @import("ra8_regs");
const mocks = @import("ra8_test_mocks");
const ht = @import("hal_test_types.zig");

const i2c_probe_rounds: u8 = 5;
const i2c_oversize_bytes: usize = 1_000_000;
const iic_b_edge_target: u8 = 0x42;
const iic_b_edge_byte_a: u8 = 0xA5;
const iic_b_edge_byte_b: u8 = 0x5A;
const iic_b_edge_byte_c: u8 = 0x33;
const iic_b_edge_long_len: u32 = 1_000_000;

const iic_b_edge_cfg: ht.Ra8I3cI2cCfg = .{
    .bus_hz = @intCast(ht.ra8_i3c_i2c_speed_fast),
    .pclka_hz = 60_000_000,
};

const iic_b_edge_payload = [_]u8{
    iic_b_edge_byte_a,
    iic_b_edge_byte_b,
    iic_b_edge_byte_c,
};

var iic_b_edge_long: [i2c_oversize_bytes]u8 = @splat(0);
var nack_ch: u8 = 0;

fn prep() void {
    mocks.ra8_fake_mmap_reset();
    mocks.ra8_fake_mmio_reset();
    _ = hal.abi.ra8_mstp_init();
}

fn primeNtstAndBus(channel: u8) void {
    const reg = soc.i3c_i2c.i3c_i2c_regs(channel);
    reg.?.*.NTST = @as(u32, soc.i3c_i2c.ra8_i3c_i2c_msk_ntst_tdbef0) | @as(u32, soc.i3c_i2c.ra8_i3c_i2c_msk_ntst_rdbff0);
    reg.?.*.BCST = @as(u32, soc.i3c_i2c.ra8_i3c_i2c_msk_bcst_bfref);
}

fn iicBNackHook() void {
    const reg = soc.i3c_i2c.i3c_i2c_regs(nack_ch);
    if (reg != null) {
        reg.?.*.BST = reg.?.*.BST | @as(u32, soc.i3c_i2c.ra8_i3c_i2c_msk_bst_nackdf);
    }
}

fn iicBNackHookArm(channel: u8) void {
    nack_ch = channel;
    mocks.ra8_fake_mmio_set_poll_hook(iicBNackHook);
}

fn iicBNackHookDisarm() void {
    mocks.ra8_fake_mmio_set_poll_hook(null);
}

test "iic_b bus-busy during START rejected on every retry" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_i3c_i2c_init(0, &iic_b_edge_cfg));
    const reg = soc.i3c_i2c.i3c_i2c_regs(0);
    reg.?.*.BCST = 0;
    reg.?.*.CNDCTL = 0;

    for (0..i2c_probe_rounds) |_| {
        try std.testing.expectEqual(
            fw_core.err.busy,
            hal.abi.ra8_i3c_i2c_write(0, iic_b_edge_target, &iic_b_edge_payload, 1, false),
        );
    }
    try std.testing.expectEqual(@as(u32, 0), reg.?.*.CNDCTL & @as(u32, soc.i3c_i2c.ra8_i3c_i2c_msk_cndctl_stcnd));
}

test "iic_b NAK on address byte yields nack + STOP" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_i3c_i2c_init(0, &iic_b_edge_cfg));
    primeNtstAndBus(0);
    iicBNackHookArm(0);
    const r = hal.abi.ra8_i3c_i2c_write(0, iic_b_edge_target, &iic_b_edge_long, iic_b_edge_long_len, false);
    iicBNackHookDisarm();
    try std.testing.expectEqual(fw_core.err.nack, r);
    try std.testing.expectEqual(@as(u32, soc.i3c_i2c.ra8_i3c_i2c_msk_cndctl_spcnd), soc.i3c_i2c.i3c_i2c_regs(0).?.*.CNDCTL);
}

test "iic_b NAK after address (data byte) yields nack + STOP" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_i3c_i2c_init(0, &iic_b_edge_cfg));
    primeNtstAndBus(0);
    iicBNackHookArm(0);
    const r = hal.abi.ra8_i3c_i2c_write(0, iic_b_edge_target, &iic_b_edge_long, iic_b_edge_long_len, false);
    iicBNackHookDisarm();
    try std.testing.expectEqual(fw_core.err.nack, r);
    try std.testing.expectEqual(@as(u32, soc.i3c_i2c.ra8_i3c_i2c_msk_cndctl_spcnd), soc.i3c_i2c.i3c_i2c_regs(0).?.*.CNDCTL);
}

test "iic_b repeated-start: write+read transfer" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_i3c_i2c_init(0, &iic_b_edge_cfg));
    primeNtstAndBus(0);
    var rx: u8 = 0;
    const tx = [_]u8{ iic_b_edge_byte_a, iic_b_edge_byte_b };
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_i3c_i2c_transfer(0, iic_b_edge_target, &tx, 2, @ptrCast(&rx), 1));
    const reg = soc.i3c_i2c.i3c_i2c_regs(0);
    try std.testing.expectEqual(@as(u32, soc.i3c_i2c.ra8_i3c_i2c_msk_cndctl_spcnd), reg.?.*.CNDCTL);
    try std.testing.expectEqual(@as(u32, soc.i3c_i2c.ra8_i3c_i2c_msk_ackctl_acktwp), reg.?.*.ACKCTL);
}

test "iic_b clock-stretch limit: TDBEF0 never sets => hw_timeout" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_i3c_i2c_init(0, &iic_b_edge_cfg));
    const reg = soc.i3c_i2c.i3c_i2c_regs(0);
    reg.?.*.BCST = @as(u32, soc.i3c_i2c.ra8_i3c_i2c_msk_bcst_bfref);
    reg.?.*.NTST = 0;
    try std.testing.expectEqual(
        fw_core.err.hw_timeout,
        hal.abi.ra8_i3c_i2c_write(0, iic_b_edge_target, &iic_b_edge_payload, 3, false),
    );
}

test "iic_b set_clock extreme values" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_i3c_i2c_init(0, &iic_b_edge_cfg));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.abi.ra8_i3c_i2c_set_clock(0, 0, 60_000_000));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.abi.ra8_i3c_i2c_set_clock(0, 100_000, 0));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.abi.ra8_i3c_i2c_set_clock(99, 100_000, 60_000_000));
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_i3c_i2c_set_clock(0, @intCast(ht.ra8_i3c_i2c_speed_standard), 60_000_000));
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_i3c_i2c_set_clock(0, @intCast(ht.ra8_i3c_i2c_speed_fast), 60_000_000));
}
