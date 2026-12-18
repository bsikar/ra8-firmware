//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Event Link Controller (inc/ra8_elc.h, RA8FW-547). HUM Ch 19.2.1
//! "ELCR" p 819, 19.2.2 "ELSEGRn" p 819, 19.2.3 "ELSRn" p 820.

pub const base: usize = 0x40201000;

pub const off_elcr: usize = 0x000;
pub const off_elsegr0: usize = 0x004;
pub const elsegr_stride: usize = 4;
pub const off_elsr0: usize = 0x020;
pub const elsr_stride: usize = 4;

pub const elsr_count: u8 = 53;
pub const segr_count: u8 = 4;

pub const elcon: u8 = 1 << 7;

/// ELSEGRn three-write sequence (FSP ELC_ELSEGRN_STEP1..3): WI/WE/SEG.
const step_unlock: u8 = 0x00;
pub const step_arm: u8 = 0x40;
const step_trigger: u8 = 0x41;

pub const Error = error{ OutOfRange, InvalidArg };

/// The ELC register window; host tests point `base` at a fake block.
pub const Window = struct {
    base: usize,

    fn elcr(w: Window) *volatile u8 {
        return @ptrFromInt(w.base + off_elcr);
    }

    fn elsr(w: Window, index: u8) *volatile u16 {
        return @ptrFromInt(w.base + off_elsr0 + @as(usize, index) * elsr_stride);
    }

    fn elsegr(w: Window, group: u8) *volatile u8 {
        return @ptrFromInt(w.base + off_elsegr0 + @as(usize, group) * elsegr_stride);
    }
};

/// Clear every ELSR route, then every ELSEGR, before ELCON is set.
pub fn clearRoutes(w: Window) void {
    for (0..elsr_count) |i| w.elsr(@intCast(i)).* = 0;
    for (0..segr_count) |g| w.elsegr(@intCast(g)).* = step_unlock;
}

pub fn setEnabled(w: Window, enable: bool) void {
    w.elcr().* = if (enable) elcon else 0;
}

pub fn isEnabled(w: Window) bool {
    return (w.elcr().* & elcon) != 0;
}

pub fn link(w: Window, index: u8, event: u16) Error!void {
    if (index >= elsr_count) return error.OutOfRange;
    w.elsr(index).* = event;
}

pub fn unlink(w: Window, index: u8) Error!void {
    return link(w, index, 0);
}

/// SEG latches only after unlock, arm, trigger in that order.
pub fn trigger(w: Window, index: u8) Error!void {
    if (index >= segr_count) return error.InvalidArg;
    const reg = w.elsegr(index);
    reg.* = step_unlock;
    reg.* = step_arm;
    reg.* = step_trigger;
}

// --- tests ---

const std = @import("std");
const elc = @This();

var regs: [0x110]u8 align(4) = undefined;

fn fake() elc.Window {
    @memset(&regs, 0xAA);
    return .{ .base = @intFromPtr(&regs) };
}

fn elsr(index: usize) u16 {
    return std.mem.readInt(u16, regs[0x20 + 4 * index ..][0..2], .little);
}

test "clearRoutes zeroes ELSR0..52 and unlocks ELSEGR0..3 only" {
    _ = fake();
    elc.clearRoutes(.{ .base = @intFromPtr(&regs) });
    for (0..elc.elsr_count) |i| try std.testing.expectEqual(@as(u16, 0), elsr(i));
    for (0..elc.segr_count) |g| try std.testing.expectEqual(elc.step_unlock, regs[4 + 4 * g]);
    try std.testing.expectEqual(@as(u8, 0xAA), regs[0]);
    try std.testing.expectEqual(@as(u8, 0xAA), regs[0x20 + 4 * 53]);
    try std.testing.expectEqual(@as(u8, 0xAA), regs[0x22]);
}

test "setEnabled writes ELCON and isEnabled reads only bit 7" {
    const w = fake();
    elc.setEnabled(w, true);
    try std.testing.expectEqual(@as(u8, 0x80), regs[0]);
    try std.testing.expect(elc.isEnabled(w));
    regs[0] = 0x7F;
    try std.testing.expect(!elc.isEnabled(w));
    elc.setEnabled(w, false);
    try std.testing.expectEqual(@as(u8, 0), regs[0]);
}

test "link writes the event to ELSRn and refuses index 53" {
    const w = fake();
    try elc.link(w, 0, 0x338);
    try elc.link(w, 52, 0x067);
    try std.testing.expectEqual(@as(u16, 0x338), elsr(0));
    try std.testing.expectEqual(@as(u16, 0x067), elsr(52));
    try std.testing.expectError(error.OutOfRange, elc.link(w, 53, 1));
}

test "unlink clears ELSRn and refuses index 53" {
    const w = fake();
    try elc.unlink(w, 7);
    try std.testing.expectEqual(@as(u16, 0), elsr(7));
    try std.testing.expectEqual(@as(u16, 0xAAAA), elsr(6));
    try std.testing.expectError(error.OutOfRange, elc.unlink(w, 53));
}

test "trigger ends on the SEG write and refuses group 4" {
    const w = fake();
    try elc.trigger(w, 3);
    try std.testing.expectEqual(elc.step_trigger, regs[0x10]);
    try std.testing.expectEqual(@as(u8, 0xAA), regs[0x0C]);
    try std.testing.expectError(error.InvalidArg, elc.trigger(w, 4));
}
