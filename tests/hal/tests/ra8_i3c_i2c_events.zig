//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for IIC_B target discovery, error status, and interrupt dispatch.

const std = @import("std");
const hal = @import("ra8_hal");
const c = @import("hal_part1_api");

const ra8_i3c_i2c_test_target: u8 = 0x50;
const ra8_i3c_i2c_test_ch_oor: u8 = 1;

const iic_b_cfg: c.Ra8I3cI2cCfg = .{
    .bus_hz = @intCast(c.k_ra8_i3c_i2c_speed_fast),
    .pclka_hz = 60_000_000,
};

var iic_b_cb_count: i32 = 0;
var iic_b_cb_err: i32 = 0;

fn prep() void {
    c.ra8_fake_mmap_reset();
    c.ra8_fake_mmio_reset();
    _ = c.ra8_mstp_init();
}

fn stubIicBCb(ctx: ?*anyopaque, err_mask: u8) callconv(.c) void {
    _ = ctx;
    iic_b_cb_count += 1;
    iic_b_cb_err = @intCast(err_mask);
}

test "ra8_i3c_i2c_scan: arg validation" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_i3c_i2c_init(0, &iic_b_cfg));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.direct.ra8_i3c_i2c_scan(0, ra8_i3c_i2c_test_target, null));
    var acked: bool = false;
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        hal.direct.ra8_i3c_i2c_scan(ra8_i3c_i2c_test_ch_oor, ra8_i3c_i2c_test_target, &acked),
    );
}

test "ra8_i3c_i2c_attach_handler: out-of-range channel rejected" {
    prep();
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        hal.direct.ra8_i3c_i2c_attach_handler(ra8_i3c_i2c_test_ch_oor, stubIicBCb, null),
    );
}

test "ra8_i3c_i2c_dispatch_eri: out-of-range channel is a no-op" {
    prep();
    iic_b_cb_count = 0;
    hal.direct.ra8_i3c_i2c_dispatch_eri(ra8_i3c_i2c_test_ch_oor);
    try std.testing.expectEqual(@as(i32, 0), iic_b_cb_count);
}
