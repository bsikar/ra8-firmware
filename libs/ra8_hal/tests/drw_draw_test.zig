//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Host unit tests for internal/drw_draw.zig (RA8FW-1525).

const std = @import("std");
const drw = @import("drw_draw");

const FakeRegs = struct {
    mem: [0x110 / 4]u32 = @splat(0),
    pub fn read32(self: *const FakeRegs, off: usize) u32 {
        return self.mem[off / 4];
    }
    pub fn write32(self: *FakeRegs, off: usize, value: u32) void {
        self.mem[off / 4] = value;
    }
};

const FakeOps = struct {
    fb_base: u32 = 0x6000_0000,
    pitch: u32 = 1024,
    texpitch: u32 = 64,
    last_color1: u32 = 0,
    errs: usize = 0,

    pub fn texpitchPx(self: *const FakeOps) u32 {
        return self.texpitch;
    }
    pub fn origin(self: *const FakeOps) u32 {
        return self.fb_base;
    }
    pub fn rectOrigin(self: *const FakeOps, r: anytype) u32 {
        return self.fb_base + (@as(u32, @intCast(r.y)) * self.pitch + @as(u32, @intCast(r.x))) * 4;
    }
    pub fn rectOffSurface(self: *const FakeOps, r: anytype) bool {
        if (r.x < 0 or r.y < 0) return true;
        return (@as(u32, @intCast(r.x)) + r.width_px) > self.pitch;
    }
    pub fn color1Write(self: *FakeOps, argb: u32) void {
        self.last_color1 = argb;
    }
    pub fn programRectBbox(_: *FakeOps, _: anytype) void {}
    pub fn logError(self: *FakeOps, _: [*:0]const u8) void {
        self.errs += 1;
    }
};

test "display list builder and perf counters" {
    var regs = FakeRegs{};
    var ops = FakeOps{};
    var buf: [16]u32 align(4) = undefined;
    var dl: drw.Dlist = undefined;

    try std.testing.expectEqual(drw.ok, drw.dlistBegin(&ops, &dl, &buf, buf.len));
    const rect = extern struct {
        x: i16 = 4,
        y: i16 = 2,
        width_px: u16 = 16,
        height_px: u16 = 8,
        color_argb8888: u32 = 0xFFAA_5500,
    }{};
    try std.testing.expectEqual(drw.ok, drw.dlistAddFill(&ops, &dl, @ptrCast(&rect)));
    try std.testing.expectEqual(@as(u32, 9), dl.count);
    try std.testing.expectEqual(drw.ok, drw.dlistEnd(&ops, &dl));
    try std.testing.expect(dl.terminated);
    try std.testing.expectEqual(drw.ok, drw.dlistRun(&regs, &ops, &dl));
    try std.testing.expectEqual(@as(u32, @truncate(@intFromPtr(&buf))), regs.read32(0x0C8));

    try std.testing.expectEqual(drw.invalid_arg, drw.perfArm(&regs, 0x20, 0));
    try std.testing.expectEqual(drw.ok, drw.perfArm(&regs, 1, 2));
    try std.testing.expectEqual(@as(u32, (2 << 16) | 1), regs.read32(0x0D4));
}
