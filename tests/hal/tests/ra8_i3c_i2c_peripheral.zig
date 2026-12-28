//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for the IIC_B peripheral driver.

const std = @import("std");
const fw_core = @import("fw_core");
const soc = @import("ra8_regs");
const mocks = @import("ra8_test_mocks");
const ht = @import("hal_test_types.zig");
const hal = @import("ra8_hal");

const test_ch0: u8 = 0;
const test_ch_oor: u8 = 9;
const test_addr_7b: u8 = 0x42;
const test_byte_a: u8 = 0xA5;
const test_byte_b: u8 = 0x5A;
const test_ntst_tdbef0: u32 = 0x01;
const test_ntst_rdbff0: u32 = 0x02;

const cfg: ht.Ra8I3cI2cPeripheralCfg = .{
    .peripheral_addr_7b = test_addr_7b,
    .general_call = 1,
};

fn prearm(reg: ?*volatile soc.i3c_i2c.RI3cI2cRegs) void {
    reg.?.*.NTST = test_ntst_tdbef0 | test_ntst_rdbff0;
}

test "ra8_i3c_i2c_peripheral_open null cfg" {
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_i3c_i2c_peripheral_open(test_ch0, null));
}

test "ra8_i3c_i2c_peripheral_open oor channel" {
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_i3c_i2c_peripheral_open(test_ch_oor, &cfg));
}

test "ra8_i3c_i2c_peripheral_open + close happy" {
    mocks.ra8_fake_mmap_reset();
    const reg = soc.i3c_i2c.i3c_i2c_regs(test_ch0);
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_i3c_i2c_peripheral_open(test_ch0, &cfg));
    try std.testing.expectEqual(@as(u32, test_addr_7b) << 1, reg.?.*.MSDVAD);
    try std.testing.expect((reg.?.*.BCTL & @as(u32, soc.i3c_i2c.ra8_i3c_i2c_msk_bctl_buse)) != 0);
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_i3c_i2c_peripheral_close(test_ch0));
}

test "ra8_i3c_i2c_peripheral_open MSTP timeout" {
    mocks.ra8_fake_mmap_reset();
    mocks.ra8_fake_mmio_reset();
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_mstp_init());
    const reg = soc.i3c_i2c.i3c_i2c_regs(test_ch0);
    try std.testing.expectEqual(fw_core.err.ok, mocks.ra8_fake_mmio_fail_wait(&soc.mstp.ra8_mstp().*.MSTPCRB));
    try std.testing.expectEqual(fw_core.err.hw_timeout, hal.direct.ra8_i3c_i2c_peripheral_open(test_ch0, &cfg));
    try std.testing.expectEqual(@as(u32, 0), reg.?.*.BCTL);
    var ref: u8 = std.math.maxInt(u8);
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_mstp_get_refcount(soc.mstp.ra8_mstp_i3c, &ref));
    try std.testing.expectEqual(@as(u8, 0), ref);

    mocks.ra8_fake_mmio_reset();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_i3c_i2c_peripheral_open(test_ch0, &cfg));
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_i3c_i2c_peripheral_close(test_ch0));
}

test "ra8_i3c_i2c_peripheral_send ok" {
    mocks.ra8_fake_mmap_reset();
    const reg = soc.i3c_i2c.i3c_i2c_regs(test_ch0);
    prearm(reg);
    const data = [_]u8{test_byte_a};
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_i3c_i2c_peripheral_send(test_ch0, &data, 1));
    try std.testing.expectEqual(@as(u32, test_byte_a), reg.?.*.NTDTBP0 & 0xFF);
}

test "ra8_i3c_i2c_peripheral_send null" {
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_i3c_i2c_peripheral_send(test_ch0, null, 1));
}

test "ra8_i3c_i2c_peripheral_receive ok" {
    mocks.ra8_fake_mmap_reset();
    const reg = soc.i3c_i2c.i3c_i2c_regs(test_ch0);
    prearm(reg);
    reg.?.*.NTDTBP0 = test_byte_b;
    var buf: [1]u8 = @splat(0);
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_i3c_i2c_peripheral_receive(test_ch0, &buf, 1));
    try std.testing.expectEqual(test_byte_b, buf[0]);
}

test "ra8_i3c_i2c_peripheral_status reflects flags" {
    mocks.ra8_fake_mmap_reset();
    const reg = soc.i3c_i2c.i3c_i2c_regs(test_ch0);
    reg.?.*.NTST = test_ntst_tdbef0 | test_ntst_rdbff0;
    reg.?.*.BST = @as(u32, soc.i3c_i2c.ra8_i3c_i2c_msk_bst_nackdf);
    var mask: u8 = 0;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_i3c_i2c_peripheral_status(test_ch0, &mask));
    try std.testing.expect((mask & @as(u8, ht.ra8_i3c_i2c_peripheral_status_tx_empty)) != 0);
    try std.testing.expect((mask & @as(u8, ht.ra8_i3c_i2c_peripheral_status_rx_full)) != 0);
    try std.testing.expect((mask & @as(u8, ht.ra8_i3c_i2c_peripheral_status_nack)) != 0);

    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_i3c_i2c_peripheral_status(test_ch0, null));
}

test "iic_b_peripheral MC/DC: send/receive 2-cond null+len" {
    mocks.ra8_fake_mmap_reset();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_i3c_i2c_peripheral_open(test_ch0, &cfg));
    const reg = soc.i3c_i2c.i3c_i2c_regs(test_ch0);
    prearm(reg);
    const data = [_]u8{test_byte_a};
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_i3c_i2c_peripheral_send(test_ch0, null, 0));
    prearm(reg);
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_i3c_i2c_peripheral_send(test_ch0, &data, 1));
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_i3c_i2c_peripheral_send(test_ch0, null, 1));

    var buf: [1]u8 = @splat(0);
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_i3c_i2c_peripheral_receive(test_ch0, null, 0));
    prearm(reg);
    reg.?.*.NTDTBP0 = test_byte_b;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_i3c_i2c_peripheral_receive(test_ch0, &buf, 1));
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_i3c_i2c_peripheral_receive(test_ch0, null, 1));
    _ = hal.direct.ra8_i3c_i2c_peripheral_close(test_ch0);
}
