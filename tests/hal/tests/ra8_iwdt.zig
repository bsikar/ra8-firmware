//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for the IWDT driver (ra8_iwdt).

const std = @import("std");
const fw_core = @import("fw_core");
const soc = @import("ra8_regs");
const mocks = @import("ra8_test_mocks");
const ht = @import("hal_test_types.zig");
const hal = @import("ra8_hal");

const iwdt_refresh_rounds: u8 = 5;
const iwdt_refresh_second: u8 = 0x5A;
const iwdt_status_counter: u16 = 0x1234;

var iwdt_cb_count: u32 = 0;
var iwdt_cb_last_mask: u16 = 0;

fn stubIwdtCb(ctx: ?*anyopaque, mask: u16) void {
    _ = ctx;
    iwdt_cb_count += 1;
    iwdt_cb_last_mask = mask;
}

test "ra8_iwdt_init returns ok" {
    mocks.ra8_fake_mmap_reset();
    try std.testing.expectEqual(fw_core.err.ok, hal.iwdt.init());
}

test "r_iwdt_regs_t offsets match FSP R_IWDT_Type" {
    try std.testing.expectEqual(@as(usize, 0x00), @offsetOf(soc.iwdt.RIwdtRegs, "IWDTRR"));
    try std.testing.expectEqual(@as(usize, 0x02), @offsetOf(soc.iwdt.RIwdtRegs, "IWDTCR"));
    try std.testing.expectEqual(@as(usize, 0x04), @offsetOf(soc.iwdt.RIwdtRegs, "IWDTSR"));
    try std.testing.expectEqual(@as(usize, 0x06), @offsetOf(soc.iwdt.RIwdtRegs, "IWDTRCR"));
    try std.testing.expectEqual(@as(usize, 0x08), @offsetOf(soc.iwdt.RIwdtRegs, "IWDTCSTPR"));
    try std.testing.expectEqual(@as(usize, 0x0C), @sizeOf(soc.iwdt.RIwdtRegs));
}

test "ra8_iwdt_refresh_deferred writes 0x00,0xFF to IWDTRR" {
    mocks.ra8_fake_mmap_reset();

    const reg = soc.iwdt.ra8_iwdt();
    reg.*.IWDTRR = iwdt_refresh_second;
    hal.iwdt.refreshDeferred();
    try std.testing.expectEqual(@as(u8, soc.iwdt.ra8_iwdt_refresh_b), reg.*.IWDTRR);
}

test "ra8_iwdt_refresh_deferred multiple calls" {
    mocks.ra8_fake_mmap_reset();
    for (0..iwdt_refresh_rounds) |_| {
        hal.iwdt.refreshDeferred();
    }
    try std.testing.expectEqual(@as(u8, soc.iwdt.ra8_iwdt_refresh_b), soc.iwdt.ra8_iwdt().*.IWDTRR);
}

test "iwdt get_status" {
    mocks.ra8_fake_mmap_reset();
    soc.iwdt.ra8_iwdt().*.IWDTSR = @as(u16, ht.ra8_iwdt_status_underflow) | @as(u16, ht.ra8_iwdt_status_refresh);

    var mask: u16 = 0;
    try std.testing.expectEqual(fw_core.err.ok, hal.iwdt.getStatus(&mask));
    try std.testing.expectEqual(
        @as(u16, ht.ra8_iwdt_status_underflow) | @as(u16, ht.ra8_iwdt_status_refresh),
        mask,
    );
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.iwdt.getStatus(null));
}

test "iwdt get_status masks out CNTVAL[13:0]" {
    mocks.ra8_fake_mmap_reset();
    soc.iwdt.ra8_iwdt().*.IWDTSR = iwdt_status_counter | @as(u16, ht.ra8_iwdt_status_underflow);

    var mask: u16 = 0;
    try std.testing.expectEqual(fw_core.err.ok, hal.iwdt.getStatus(&mask));
    try std.testing.expectEqual(@as(u16, ht.ra8_iwdt_status_underflow), mask);
}

test "iwdt get_counter mirrors FSP R_IWDT_CounterGet" {
    mocks.ra8_fake_mmap_reset();
    soc.iwdt.ra8_iwdt().*.IWDTSR = iwdt_status_counter | @as(u16, ht.ra8_iwdt_status_underflow);

    var cnt: u16 = 0;
    try std.testing.expectEqual(fw_core.err.ok, hal.iwdt.getCounter(&cnt));
    try std.testing.expectEqual(@as(u16, 0x1234), cnt);
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.iwdt.getCounter(null));
}

test "iwdt clear_status" {
    mocks.ra8_fake_mmap_reset();
    soc.iwdt.ra8_iwdt().*.IWDTSR = @as(u16, ht.ra8_iwdt_status_underflow);
    try std.testing.expectEqual(fw_core.err.ok, hal.iwdt.clearStatus());
    try std.testing.expectEqual(@as(u16, 0), soc.iwdt.ra8_iwdt().*.IWDTSR);
}

test "iwdt attach + dispatch" {
    mocks.ra8_fake_mmap_reset();
    iwdt_cb_count = 0;
    iwdt_cb_last_mask = 0;

    try std.testing.expectEqual(fw_core.err.ok, hal.iwdt.attachHandler(stubIwdtCb, @ptrFromInt(0x55)));
    soc.iwdt.ra8_iwdt().*.IWDTSR = @as(u16, ht.ra8_iwdt_status_underflow);
    hal.iwdt.dispatch();
    try std.testing.expectEqual(@as(u32, 1), iwdt_cb_count);
    try std.testing.expectEqual(@as(u16, ht.ra8_iwdt_status_underflow), iwdt_cb_last_mask);

    try std.testing.expectEqual(fw_core.err.ok, hal.iwdt.attachHandler(null, null));
    soc.iwdt.ra8_iwdt().*.IWDTSR = @as(u16, ht.ra8_iwdt_status_refresh);
    hal.iwdt.dispatch();
    try std.testing.expectEqual(@as(u32, 1), iwdt_cb_count);
}
