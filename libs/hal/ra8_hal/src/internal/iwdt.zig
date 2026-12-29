//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Independent watchdog refresh, status and event dispatch (RA8FW-541).
//! The counter auto-starts from OFS0 on RA8D2, so there is nothing to
//! configure at run time.
//! HUM Ch 28.2.3 "IWDTSR" pp 1275-1276.

pub const base: usize = 0x4020_2200;
const off_iwdtrr: usize = 0x00;
const off_iwdtsr: usize = 0x04;

pub const refresh_a: u8 = 0x00;
const refresh_b: u8 = 0xFF;

pub const sr_cnt_mask: u16 = 0x3FFF;
pub const status_underflow: u16 = 0x4000;
pub const status_refresh: u16 = 0x8000;
pub const status_all: u16 = status_underflow | status_refresh;

/// `ra8_iwdt_event_fn_t`.
pub const EventFn = *const fn (ctx: ?*anyopaque, status_mask: u16) void;

pub const Handler = struct {
    func: ?EventFn = null,
    ctx: ?*anyopaque = null,
};

/// The IWDT register block. `hardware()` targets the real base; tests pass
/// the address of a fake buffer.
pub const Window = struct {
    base: usize,

    pub fn iwdtrr(self: Window) *volatile u8 {
        return @ptrFromInt(self.base + off_iwdtrr);
    }

    pub fn iwdtsr(self: Window) *volatile u16 {
        return @ptrFromInt(self.base + off_iwdtsr);
    }
};

pub fn hardware() Window {
    return .{ .base = base };
}

/// Reload the down-counter: 0x00 then 0xFF to IWDTRR, never one write.
pub fn refresh(w: Window) void {
    w.iwdtrr().* = refresh_a;
    w.iwdtrr().* = refresh_b;
}

/// The latched UNDFF / REFEF flags, CNTVAL masked out.
pub fn status(w: Window) u16 {
    return w.iwdtsr().* & status_all;
}

/// UNDFF and REFEF are write-0-to-clear (HUM Ch 28.2.3 pp 1275-1276);
/// CNTVAL[13:0] is read-only. Write 0 only to targeted flags and 1 to
/// un-cleared W0C flags so concurrent fault flags are never wiped.
pub fn clearStatus(w: Window, mask: u16) void {
    w.iwdtsr().* = status_all & ~mask;
}

pub fn counter(w: Window) u16 {
    return w.iwdtsr().* & sr_cnt_mask;
}

/// ISR body: snapshot the flags, clear them, then hand the snapshot to the
/// handler when one is attached.
pub fn dispatch(w: Window, handler: Handler) void {
    const mask = status(w);
    clearStatus(w, mask);
    if (handler.func) |func| func(handler.ctx, mask);
}

const std = @import("std");
const iwdt = @This();

var regs: [8]u8 align(4) = undefined;

fn fake(sr_value: u16) iwdt.Window {
    @memset(&regs, 0xAA);
    std.mem.writeInt(u16, regs[iwdt.off_iwdtsr..][0..2], sr_value, .little);
    return .{ .base = @intFromPtr(&regs) };
}

fn testSr() u16 {
    return std.mem.readInt(u16, regs[iwdt.off_iwdtsr..][0..2], .little);
}

test "refresh leaves 0xFF in IWDTRR after the 0x00 step and touches nothing else" {
    const w = fake(0x1234);
    iwdt.refresh(w);
    try std.testing.expectEqual(iwdt.refresh_b, regs[iwdt.off_iwdtrr]);
    try std.testing.expectEqual(@as(u8, 0xAA), regs[1]);
    try std.testing.expectEqual(@as(u16, 0x1234), testSr());
}

test "status keeps only UNDFF and REFEF; counter keeps only CNTVAL" {
    const w = fake(0xFFFF);
    try std.testing.expectEqual(@as(u16, 0xC000), iwdt.status(w));
    try std.testing.expectEqual(@as(u16, 0x3FFF), iwdt.counter(w));
    _ = fake(0x4123);
    try std.testing.expectEqual(iwdt.status_underflow, iwdt.status(w));
    try std.testing.expectEqual(@as(u16, 0x0123), iwdt.counter(w));
}

test "clearStatus writes W0C mask preserving un-cleared flag without RMW wipe" {
    const w = fake(0x45A5);
    iwdt.clearStatus(w, iwdt.status_underflow);
    try std.testing.expectEqual(iwdt.status_refresh, testSr());
    iwdt.clearStatus(w, iwdt.status_refresh);
    try std.testing.expectEqual(iwdt.status_underflow, testSr());
    iwdt.clearStatus(w, iwdt.status_all);
    try std.testing.expectEqual(@as(u16, 0x0000), testSr());
}

const Seen = struct { calls: u32 = 0, mask: u16 = 0 };

fn record(ctx: ?*anyopaque, mask: u16) void {
    const seen: *Seen = @ptrCast(@alignCast(ctx.?));
    seen.calls += 1;
    seen.mask = mask;
}

test "dispatch clears only observed flags with W0C-safe write before handler" {
    var seen: Seen = .{};
    const w = fake(0x8007);
    iwdt.dispatch(w, .{ .func = record, .ctx = &seen });
    try std.testing.expectEqual(@as(u32, 1), seen.calls);
    try std.testing.expectEqual(iwdt.status_refresh, seen.mask);
    try std.testing.expectEqual(iwdt.status_underflow, testSr());
}

test "dispatch with no handler still clears observed flags with W0C-safe write" {
    const w = fake(0x4001);
    iwdt.dispatch(w, .{});
    try std.testing.expectEqual(iwdt.status_refresh, testSr());
}
