//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! RTC IRQ enable, status, handler dispatch and deinit (RA8FW-852, was part of
//! ra8_rtc.c, now deleted). Exports live in src/rtc_events_abi.zig. RCR1 holds the
//! AIE/CIE/PIE bits 0..2 (HUM Ch 26.2.20 p 1231).

/// `k_ra8_rtc_irq_all`: alarm | carry | periodic.
pub const irq_all: u8 = 0x07;

/// `ra8_rtc_event_fn_t`.
pub const EventFn = *const fn (ctx: ?*anyopaque, status_mask: u8) callconv(.c) void;

pub const Handler = struct {
    func: ?EventFn = null,
    ctx: ?*anyopaque = null,
};

pub fn setIrqEnable(rcr1: *volatile u8, mask: u8) void {
    rcr1.* |= mask & irq_all;
}

pub fn status(rcr1: *volatile u8) u8 {
    return rcr1.* & irq_all;
}

pub fn clearStatus(rcr1: *volatile u8, mask: u8) void {
    rcr1.* &= ~(mask & irq_all);
}

/// Mask every IRQ (RCR1 = 0), stop the counter (RCR2 = 0), drop the handler.
pub fn deinit(rcr1: *volatile u8, rcr2: *volatile u8, h: *Handler) void {
    rcr1.* = 0;
    rcr2.* = 0;
    h.* = .{};
}

/// Hand the enabled-source mask to the attached handler, if any.
pub fn dispatch(rcr1: *volatile u8, h: *const Handler) void {
    const mask = status(rcr1);
    if (h.func) |f| f(h.ctx, mask);
}

// --- tests ---

const std = @import("std");
const ev = @This();

var seen_mask: u8 = 0xFF;
var seen_ctx: ?*anyopaque = null;

fn record(ctx: ?*anyopaque, mask: u8) callconv(.c) void {
    seen_ctx = ctx;
    seen_mask = mask;
}

test "irq enable ors the low three bits; clear drops only those" {
    var r: u8 = 0x80;
    ev.setIrqEnable(&r, 0xFD);
    try std.testing.expectEqual(@as(u8, 0x85), r);
    try std.testing.expectEqual(@as(u8, 0x05), ev.status(&r));
    ev.clearStatus(&r, 0xF1);
    try std.testing.expectEqual(@as(u8, 0x84), r);
}

test "dispatch passes the masked status and context to the handler" {
    var r: u8 = 0xF6;
    var token: u32 = 1;
    const h = ev.Handler{ .func = record, .ctx = &token };
    ev.dispatch(&r, &h);
    try std.testing.expectEqual(@as(u8, 0x06), seen_mask);
    try std.testing.expectEqual(@as(?*anyopaque, &token), seen_ctx);
    seen_mask = 0xFF;
    ev.dispatch(&r, &ev.Handler{});
    try std.testing.expectEqual(@as(u8, 0xFF), seen_mask);
}

test "deinit zeroes RCR1 and RCR2 and drops the handler" {
    var r1: u8 = 0x07;
    var r2: u8 = 0x41;
    var token: u32 = 0;
    var h = ev.Handler{ .func = record, .ctx = &token };
    ev.deinit(&r1, &r2, &h);
    try std.testing.expectEqual(@as(u8, 0), r1 | r2);
    try std.testing.expect(h.func == null and h.ctx == null);
}
