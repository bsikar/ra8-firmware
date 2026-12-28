//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for the IWDT driver (ra8_iwdt).

const std = @import("std");
const hal = @import("ra8_hal");
const c = @import("hal_part1_api");

const iwdt_refresh_rounds: u8 = 5;
const iwdt_refresh_second: u8 = 0x5A;
const iwdt_status_counter: u16 = 0x1234;

var iwdt_cb_count: u32 = 0;
var iwdt_cb_last_mask: u16 = 0;

fn stubIwdtCb(ctx: ?*anyopaque, mask: u16) callconv(.c) void {
    _ = ctx;
    iwdt_cb_count += 1;
    iwdt_cb_last_mask = mask;
}

test "ra8_iwdt_init returns ok" {
    c.ra8_fake_mmap_reset();
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_iwdt_init());
}

test "r_iwdt_regs_t offsets match FSP R_IWDT_Type" {
    try std.testing.expectEqual(@as(usize, 0x00), @offsetOf(c.RIwdtRegs, "IWDTRR"));
    try std.testing.expectEqual(@as(usize, 0x02), @offsetOf(c.RIwdtRegs, "IWDTCR"));
    try std.testing.expectEqual(@as(usize, 0x04), @offsetOf(c.RIwdtRegs, "IWDTSR"));
    try std.testing.expectEqual(@as(usize, 0x06), @offsetOf(c.RIwdtRegs, "IWDTRCR"));
    try std.testing.expectEqual(@as(usize, 0x08), @offsetOf(c.RIwdtRegs, "IWDTCSTPR"));
    try std.testing.expectEqual(@as(usize, 0x0C), @sizeOf(c.RIwdtRegs));
}

test "ra8_iwdt_refresh_deferred writes 0x00,0xFF to IWDTRR" {
    c.ra8_fake_mmap_reset();

    const reg = c.ra8_iwdt();
    reg.*.IWDTRR = iwdt_refresh_second;
    hal.direct.ra8_iwdt_refresh_deferred();
    try std.testing.expectEqual(@as(u8, c.k_ra8_iwdt_refresh_b), reg.*.IWDTRR);
}

test "ra8_iwdt_refresh_deferred multiple calls" {
    c.ra8_fake_mmap_reset();
    for (0..iwdt_refresh_rounds) |_| {
        hal.direct.ra8_iwdt_refresh_deferred();
    }
    try std.testing.expectEqual(@as(u8, c.k_ra8_iwdt_refresh_b), c.ra8_iwdt().*.IWDTRR);
}

test "iwdt get_status" {
    c.ra8_fake_mmap_reset();
    c.ra8_iwdt().*.IWDTSR = @as(u16, c.k_ra8_iwdt_status_underflow) | @as(u16, c.k_ra8_iwdt_status_refresh);

    var mask: u16 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_iwdt_get_status(&mask));
    try std.testing.expectEqual(
        @as(u16, c.k_ra8_iwdt_status_underflow) | @as(u16, c.k_ra8_iwdt_status_refresh),
        mask,
    );
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.direct.ra8_iwdt_get_status(null));
}

test "iwdt get_status masks out CNTVAL[13:0]" {
    c.ra8_fake_mmap_reset();
    c.ra8_iwdt().*.IWDTSR = iwdt_status_counter | @as(u16, c.k_ra8_iwdt_status_underflow);

    var mask: u16 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_iwdt_get_status(&mask));
    try std.testing.expectEqual(@as(u16, c.k_ra8_iwdt_status_underflow), mask);
}

test "iwdt get_counter mirrors FSP R_IWDT_CounterGet" {
    c.ra8_fake_mmap_reset();
    c.ra8_iwdt().*.IWDTSR = iwdt_status_counter | @as(u16, c.k_ra8_iwdt_status_underflow);

    var cnt: u16 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_iwdt_get_counter(&cnt));
    try std.testing.expectEqual(@as(u16, 0x1234), cnt);
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.direct.ra8_iwdt_get_counter(null));
}

test "iwdt clear_status" {
    c.ra8_fake_mmap_reset();
    c.ra8_iwdt().*.IWDTSR = @as(u16, c.k_ra8_iwdt_status_underflow);
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_iwdt_clear_status());
    try std.testing.expectEqual(@as(u16, 0), c.ra8_iwdt().*.IWDTSR);
}

test "iwdt attach + dispatch" {
    c.ra8_fake_mmap_reset();
    iwdt_cb_count = 0;
    iwdt_cb_last_mask = 0;

    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_iwdt_attach_handler(stubIwdtCb, @ptrFromInt(0x55)));
    c.ra8_iwdt().*.IWDTSR = @as(u16, c.k_ra8_iwdt_status_underflow);
    hal.direct.ra8_iwdt_dispatch();
    try std.testing.expectEqual(@as(u32, 1), iwdt_cb_count);
    try std.testing.expectEqual(@as(u16, c.k_ra8_iwdt_status_underflow), iwdt_cb_last_mask);

    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_iwdt_attach_handler(null, null));
    c.ra8_iwdt().*.IWDTSR = @as(u16, c.k_ra8_iwdt_status_refresh);
    hal.direct.ra8_iwdt_dispatch();
    try std.testing.expectEqual(@as(u32, 1), iwdt_cb_count);
}
