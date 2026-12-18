//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for the IWDT driver (ra8_iwdt.c).

const std = @import("std");
const c = @import("hal_part1_compat");

const k_iwdt_refresh_rounds: u8 = 5;
const k_iwdt_refresh_second: u8 = 0x5A;
const k_iwdt_status_counter: u16 = 0x1234;

var s_iwdt_cb_count: u32 = 0;
var s_iwdt_cb_last_mask: u16 = 0;

fn stubIwdtCb(ctx: ?*anyopaque, mask: u16) callconv(.c) void {
    _ = ctx;
    s_iwdt_cb_count += 1;
    s_iwdt_cb_last_mask = mask;
}

test "ra8_iwdt_init returns ok" {
    c.ra8_fake_mmap_reset();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_iwdt_init());
}

test "r_iwdt_regs_t offsets match FSP R_IWDT_Type" {
    try std.testing.expectEqual(@as(usize, 0x00), @offsetOf(c.r_iwdt_regs_t, "IWDTRR"));
    try std.testing.expectEqual(@as(usize, 0x02), @offsetOf(c.r_iwdt_regs_t, "IWDTCR"));
    try std.testing.expectEqual(@as(usize, 0x04), @offsetOf(c.r_iwdt_regs_t, "IWDTSR"));
    try std.testing.expectEqual(@as(usize, 0x06), @offsetOf(c.r_iwdt_regs_t, "IWDTRCR"));
    try std.testing.expectEqual(@as(usize, 0x08), @offsetOf(c.r_iwdt_regs_t, "IWDTCSTPR"));
    try std.testing.expectEqual(@as(usize, 0x0C), @sizeOf(c.r_iwdt_regs_t));
}

test "ra8_iwdt_refresh_deferred writes 0x00,0xFF to IWDTRR" {
    c.ra8_fake_mmap_reset();

    const reg = c.ra8_iwdt();
    reg.*.IWDTRR = k_iwdt_refresh_second;
    c.ra8_iwdt_refresh_deferred();
    try std.testing.expectEqual(@as(u8, c.k_ra8_iwdt_refresh_b), reg.*.IWDTRR);
}

test "ra8_iwdt_refresh_deferred multiple calls" {
    c.ra8_fake_mmap_reset();
    for (0..k_iwdt_refresh_rounds) |_| {
        c.ra8_iwdt_refresh_deferred();
    }
    try std.testing.expectEqual(@as(u8, c.k_ra8_iwdt_refresh_b), c.ra8_iwdt().*.IWDTRR);
}

test "iwdt get_status" {
    c.ra8_fake_mmap_reset();
    c.ra8_iwdt().*.IWDTSR = @as(u16, c.k_ra8_iwdt_status_underflow) | @as(u16, c.k_ra8_iwdt_status_refresh);

    var mask: u16 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_iwdt_get_status(&mask));
    try std.testing.expectEqual(
        @as(u16, c.k_ra8_iwdt_status_underflow) | @as(u16, c.k_ra8_iwdt_status_refresh),
        mask,
    );
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_iwdt_get_status(null));
}

test "iwdt get_status masks out CNTVAL[13:0]" {
    c.ra8_fake_mmap_reset();
    c.ra8_iwdt().*.IWDTSR = k_iwdt_status_counter | @as(u16, c.k_ra8_iwdt_status_underflow);

    var mask: u16 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_iwdt_get_status(&mask));
    try std.testing.expectEqual(@as(u16, c.k_ra8_iwdt_status_underflow), mask);
}

test "iwdt get_counter mirrors FSP R_IWDT_CounterGet" {
    c.ra8_fake_mmap_reset();
    c.ra8_iwdt().*.IWDTSR = k_iwdt_status_counter | @as(u16, c.k_ra8_iwdt_status_underflow);

    var cnt: u16 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_iwdt_get_counter(&cnt));
    try std.testing.expectEqual(@as(u16, 0x1234), cnt);
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_iwdt_get_counter(null));
}

test "iwdt clear_status" {
    c.ra8_fake_mmap_reset();
    c.ra8_iwdt().*.IWDTSR = @as(u16, c.k_ra8_iwdt_status_underflow);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_iwdt_clear_status());
    try std.testing.expectEqual(@as(u16, 0), c.ra8_iwdt().*.IWDTSR);
}

test "iwdt attach + dispatch" {
    c.ra8_fake_mmap_reset();
    s_iwdt_cb_count = 0;
    s_iwdt_cb_last_mask = 0;

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_iwdt_attach_handler(stubIwdtCb, @ptrFromInt(0x55)));
    c.ra8_iwdt().*.IWDTSR = @as(u16, c.k_ra8_iwdt_status_underflow);
    c.ra8_iwdt_dispatch();
    try std.testing.expectEqual(@as(u32, 1), s_iwdt_cb_count);
    try std.testing.expectEqual(@as(u16, c.k_ra8_iwdt_status_underflow), s_iwdt_cb_last_mask);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_iwdt_attach_handler(null, null));
    c.ra8_iwdt().*.IWDTSR = @as(u16, c.k_ra8_iwdt_status_refresh);
    c.ra8_iwdt_dispatch();
    try std.testing.expectEqual(@as(u32, 1), s_iwdt_cb_count);
}
