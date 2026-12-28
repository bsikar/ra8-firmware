//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for the HAL WDT driver (wdt_*_abi.zig).

const std = @import("std");
const hal = @import("ra8_hal");
const c = @import("hal_part2_api");

const t_wdtrr_sentinel: u8 = 0x42;

var wdt_cb_count: u32 = 0;
var wdt_cb_last_mask: u16 = 0;

fn stubWdtCb(ctx: ?*anyopaque, mask: u16) callconv(.c) void {
    _ = ctx;
    wdt_cb_count += 1;
    wdt_cb_last_mask = mask;
}

test "ra8_wdt_init returns ok" {
    c.ra8_fake_mmap_reset();
    const cfg: c.Ra8WdtCfg = .{
        .timeout = c.k_ra8_wdt_timeout_16384,
        .clock_div = c.k_ra8_wdt_clkdiv_8192,
        .window_start = c.k_ra8_wdt_window_start_100,
        .window_end = c.k_ra8_wdt_window_end_0,
        .on_expiry = c.k_ra8_wdt_on_expiry_reset,
        .stop_in_sleep = c.k_ra8_wdt_sleep_keep_count,
    };
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_wdt_init(&cfg));
}

test "ra8_wdt_refresh_deferred writes 0xFF to WDTRR" {
    c.ra8_fake_mmap_reset();
    const reg = c.ra8_wdt();
    reg.*.WDTRR = t_wdtrr_sentinel;
    hal.direct.ra8_wdt_refresh_deferred();
    try std.testing.expectEqual(@as(u8, c.k_ra8_wdt_refresh_b), reg.*.WDTRR);
}

test "ra8_wdt_refresh_deferred is safe to loop" {
    c.ra8_fake_mmap_reset();
    for (0..8) |_| {
        hal.direct.ra8_wdt_refresh_deferred();
    }
    try std.testing.expectEqual(@as(u8, c.k_ra8_wdt_refresh_b), c.ra8_wdt().*.WDTRR);
}

test "wdt get_status" {
    c.ra8_fake_mmap_reset();
    c.ra8_wdt().*.WDTSR = @as(u16, c.k_ra8_wdt_status_underflow) | @as(u16, c.k_ra8_wdt_status_refresh);

    var mask: u16 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_wdt_get_status(&mask));
    try std.testing.expectEqual(@as(u16, c.k_ra8_wdt_status_underflow) | @as(u16, c.k_ra8_wdt_status_refresh), mask);
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.direct.ra8_wdt_get_status(null));
}

test "wdt clear_status" {
    c.ra8_fake_mmap_reset();
    c.ra8_wdt().*.WDTSR = @as(u16, c.k_ra8_wdt_status_underflow);
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_wdt_clear_status());
    try std.testing.expectEqual(@as(u16, 0), c.ra8_wdt().*.WDTSR);
}

test "wdt attach + dispatch" {
    c.ra8_fake_mmap_reset();
    wdt_cb_count = 0;
    wdt_cb_last_mask = 0;

    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_wdt_attach_handler(stubWdtCb, @ptrFromInt(0x99)));
    c.ra8_wdt().*.WDTSR = @as(u16, c.k_ra8_wdt_status_underflow);
    hal.direct.ra8_wdt_dispatch();
    try std.testing.expectEqual(@as(u32, 1), wdt_cb_count);
    try std.testing.expectEqual(@as(u16, c.k_ra8_wdt_status_underflow), wdt_cb_last_mask);

    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_wdt_attach_handler(null, null));
    c.ra8_wdt().*.WDTSR = @as(u16, c.k_ra8_wdt_status_refresh);
    hal.direct.ra8_wdt_dispatch();
    try std.testing.expectEqual(@as(u32, 1), wdt_cb_count);
}
