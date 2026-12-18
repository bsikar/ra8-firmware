// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Integration + MC/DC test for
//! examples/ek_ra8d2/hw_validated/hil/iic_b_facade_demo/src/main.c.

const std = @import("std");
const c = @import("mocks_part1_compat");
const ra8_io = @import("ra8_io");

const k_i2c_mask_all: u8 = 0xFF;

const k_t_channel: u8 = 0;
const k_t_channel_oor: u8 = 1;
const k_t_ctrl_addr_7b: u8 = 0x5D;
const k_t_periph_addr_7b: u8 = 0x42;
const k_t_prod_ptr_hi: u8 = 0x81;
const k_t_prod_ptr_lo: u8 = 0x40;
const k_t_ptr_len: u8 = 2;
const k_t_prod_len: u8 = 4;

const k_t_bus_hz: u32 = 400_000;
const k_t_pclka_hz: u32 = 60_000_000;

const k_t_ctrl_ok: u8 = 0;
const k_t_ctrl_nak: u8 = 1;
const k_t_ctrl_idle: u8 = 2;

fn classifyCtrl(err: c.ra8_err_t) u8 {
    if (err == c.k_ra8_ok) {
        return k_t_ctrl_ok;
    }
    if (err == c.k_ra8_err_nack) {
        return k_t_ctrl_nak;
    }
    return k_t_ctrl_idle;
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
    var cfg = std.mem.zeroes(c.ra8_i3c_cfg_t);
    cfg.mode = c.k_ra8_i3c_mode_i2c;
    cfg.bus_hz = k_t_bus_hz;
    cfg.pclka_hz = k_t_pclka_hz;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_i3c_init(k_t_channel, &cfg));
    const reg = c.i3c_i2c_regs(k_t_channel);
    reg.?.NTST = @as(u32, @intCast(c.k_ra8_i3c_i2c_msk_ntst_tdbef0)) | @as(u32, @intCast(c.k_ra8_i3c_i2c_msk_ntst_rdbff0));
    reg.?.BCST = @as(u32, @intCast(c.k_ra8_i3c_i2c_msk_bcst_bfref));
}

// MC/DC: classify_ctrl maps ok/nack/other.
test "iic_b_facade_demo: classify_ctrl maps ok/nack/other" {
    try std.testing.expectEqual(k_t_ctrl_ok, classifyCtrl(c.k_ra8_ok));
    try std.testing.expectEqual(k_t_ctrl_nak, classifyCtrl(c.k_ra8_err_nack));
    try std.testing.expectEqual(k_t_ctrl_idle, classifyCtrl(c.k_ra8_err_hw_timeout));
    try std.testing.expectEqual(k_t_ctrl_idle, classifyCtrl(c.k_ra8_err_hw_error));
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

    var bus = std.mem.zeroes(c.ra8_io_i2c_bus_t);
    try std.testing.expectEqual(c.k_ra8_ok, ra8_io.i2c_bus_i3c_compat.ra8_io_i2c_bus_bind_i3c_compat(@ptrCast(&bus), k_t_channel));

    const reg = c.i3c_i2c_regs(k_t_channel);
    reg.?.NTST = @as(u32, @intCast(c.k_ra8_i3c_i2c_msk_ntst_tdbef0)) | @as(u32, @intCast(c.k_ra8_i3c_i2c_msk_ntst_rdbff0));
    reg.?.BCST = @as(u32, @intCast(c.k_ra8_i3c_i2c_msk_bcst_bfref));

    const ptr = [k_t_ptr_len]u8{ k_t_prod_ptr_hi, k_t_prod_ptr_lo };
    var id: [k_t_prod_len]u8 = @splat(0);
    const err = c.ra8_io_i2c_bus_transfer(&bus, k_t_ctrl_addr_7b, &ptr, k_t_ptr_len, &id, k_t_prod_len);
    try std.testing.expectEqual(c.k_ra8_ok, err);
    try std.testing.expectEqual(k_t_ctrl_ok, classifyCtrl(err));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_i3c_deinit(k_t_channel));
}

test "iic_b_facade_demo: peripheral open / status guards" {
    resetWorld();

    var cfg = std.mem.zeroes(c.ra8_i3c_peripheral_cfg_t);
    cfg.peripheral_addr_7b = k_t_periph_addr_7b;
    cfg.general_call = 0;

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_i3c_peripheral_open(k_t_channel, null));
    try std.testing.expect(c.ra8_i3c_peripheral_open(k_t_channel_oor, &cfg) != c.k_ra8_ok);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_i3c_peripheral_open(k_t_channel, &cfg));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_i3c_peripheral_status(k_t_channel, null));
    var mask: u8 = k_i2c_mask_all;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_i3c_peripheral_status(k_t_channel, &mask));
}
