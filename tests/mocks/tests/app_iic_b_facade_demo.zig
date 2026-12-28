// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Integration + MC/DC test for
//! examples/ek_ra8d2/iic_b_facade_demo/src/main.

const std = @import("std");
const c = @import("mocks_part1_api");
const ra8_io = @import("ra8_io");

const i2c_mask_all: u8 = 0xFF;

const t_channel: u8 = 0;
const t_channel_oor: u8 = 1;
const t_ctrl_addr_7b: u8 = 0x5D;
const t_periph_addr_7b: u8 = 0x42;
const t_prod_ptr_hi: u8 = 0x81;
const t_prod_ptr_lo: u8 = 0x40;
const t_ptr_len: u8 = 2;
const t_prod_len: u8 = 4;

const t_bus_hz: u32 = 400_000;
const t_pclka_hz: u32 = 60_000_000;

const t_ctrl_ok: u8 = 0;
const t_ctrl_nak: u8 = 1;
const t_ctrl_idle: u8 = 2;

fn classifyCtrl(err: c.Ra8Err) u8 {
    if (err == c.k_ra8_ok) {
        return t_ctrl_ok;
    }
    if (err == c.k_ra8_err_nack) {
        return t_ctrl_nak;
    }
    return t_ctrl_idle;
}

fn periphActed(mask: u8) bool {
    const rx = (mask & @as(u8, @intCast(c.k_ra8_i3c_peripheral_status_rx_full))) != 0;
    const tx = (mask & @as(u8, @intCast(c.k_ra8_i3c_peripheral_status_tx_empty))) != 0;
    return rx or tx;
}

fn resetWorld() void {
    c.ra8_fake_mmap_reset();
    _ = c.ra8_mstp_init();
}

fn bringUpCtrl() !void {
    var cfg: c.Ra8I3cCfg = .{};
    cfg.mode = c.k_ra8_i3c_mode_i2c;
    cfg.bus_hz = t_bus_hz;
    cfg.pclka_hz = t_pclka_hz;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_i3c_init(t_channel, &cfg));
    const reg = c.i3c_i2c_regs(t_channel);
    reg.?.NTST = @as(u32, @intCast(c.k_ra8_i3c_i2c_msk_ntst_tdbef0)) | @as(u32, @intCast(c.k_ra8_i3c_i2c_msk_ntst_rdbff0));
    reg.?.BCST = @as(u32, @intCast(c.k_ra8_i3c_i2c_msk_bcst_bfref));
}

// MC/DC: classify_ctrl maps ok/nack/other.
test "iic_b_facade_demo: classify_ctrl maps ok/nack/other" {
    try std.testing.expectEqual(t_ctrl_ok, classifyCtrl(c.k_ra8_ok));
    try std.testing.expectEqual(t_ctrl_nak, classifyCtrl(c.k_ra8_err_nack));
    try std.testing.expectEqual(t_ctrl_idle, classifyCtrl(c.k_ra8_err_hw_timeout));
    try std.testing.expectEqual(t_ctrl_idle, classifyCtrl(c.k_ra8_err_hw_error));
}

// MC/DC: `(mask & rx_full) != 0 || (mask & tx_empty) != 0`.
test "iic_b_facade_demo: periph_acted compound decision MC/DC" {
    try std.testing.expectEqual(false, periphActed(@intCast(c.k_ra8_i3c_peripheral_status_idle)));
    try std.testing.expectEqual(true, periphActed(@intCast(c.k_ra8_i3c_peripheral_status_rx_full)));
    try std.testing.expectEqual(true, periphActed(@intCast(c.k_ra8_i3c_peripheral_status_tx_empty)));
    try std.testing.expectEqual(
        true,
        periphActed(@as(u8, @intCast(c.k_ra8_i3c_peripheral_status_rx_full)) | @as(u8, @intCast(c.k_ra8_i3c_peripheral_status_tx_empty))),
    );
}

test "iic_b_facade_demo: facade controller PRODUCT_ID transfer forwards" {
    resetWorld();
    try bringUpCtrl();

    var bus: c.Ra8IoI2cBus = .{};
    try std.testing.expectEqual(c.k_ra8_ok, ra8_io.i2c_bus_i3c.ra8_io_i2c_bus_bind_i3c(@ptrCast(&bus), t_channel));

    const reg = c.i3c_i2c_regs(t_channel);
    reg.?.NTST = @as(u32, @intCast(c.k_ra8_i3c_i2c_msk_ntst_tdbef0)) | @as(u32, @intCast(c.k_ra8_i3c_i2c_msk_ntst_rdbff0));
    reg.?.BCST = @as(u32, @intCast(c.k_ra8_i3c_i2c_msk_bcst_bfref));

    const ptr = [t_ptr_len]u8{ t_prod_ptr_hi, t_prod_ptr_lo };
    var id: [t_prod_len]u8 = @splat(0);
    const err = c.ra8_io_i2c_bus_transfer(&bus, t_ctrl_addr_7b, &ptr, t_ptr_len, &id, t_prod_len);
    try std.testing.expectEqual(c.k_ra8_ok, err);
    try std.testing.expectEqual(t_ctrl_ok, classifyCtrl(err));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_i3c_deinit(t_channel));
}

test "iic_b_facade_demo: peripheral open / status guards" {
    resetWorld();

    var cfg: c.Ra8I3cPeripheralCfg = .{};
    cfg.peripheral_addr_7b = t_periph_addr_7b;
    cfg.general_call = 0;

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_i3c_peripheral_open(t_channel, null));
    try std.testing.expect(c.ra8_i3c_peripheral_open(t_channel_oor, &cfg) != c.k_ra8_ok);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_i3c_peripheral_open(t_channel, &cfg));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_i3c_peripheral_status(t_channel, null));
    var mask: u8 = i2c_mask_all;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_i3c_peripheral_status(t_channel, &mask));
}
