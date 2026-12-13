//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Host unit tests for internal/drw_mve_blit.zig (RA8FW-1525).

const std = @import("std");
const blit_mod = @import("drw_mve_blit");

const FakeOps = struct {
    blits: usize = 0,
    convs: usize = 0,
    errs: usize = 0,

    pub fn dcacheClean(_: *FakeOps, _: ?*const anyopaque, _: u32) u16 {
        return blit_mod.ok;
    }
    pub fn dcacheInvalidate(_: *FakeOps, _: ?*const anyopaque, _: u32) u16 {
        return blit_mod.ok;
    }
    pub fn dcacheCleanInvalidate(_: *FakeOps, _: ?*const anyopaque, _: u32) u16 {
        return blit_mod.ok;
    }
    pub fn drwSetTexture(_: *FakeOps, _: anytype) u16 {
        return blit_mod.ok;
    }
    pub fn drwBlitTexturedSubrect(self: *FakeOps, _: anytype, _: u16, _: u16) u16 {
        self.blits += 1;
        return blit_mod.ok;
    }
    pub fn drwWaitIdle(_: *FakeOps, _: u32) u16 {
        return blit_mod.ok;
    }
    pub fn drwClearTexture(_: *FakeOps) u16 {
        return blit_mod.ok;
    }
    pub fn mveConvertRect(self: *FakeOps, _: anytype) u16 {
        self.convs += 1;
        return blit_mod.ok;
    }
    pub fn logError(self: *FakeOps, _: [*:0]const u8) void {
        self.errs += 1;
    }
};

test "off-viewport band is a clean no-op and staged blit splits rows" {
    var ops = FakeOps{};
    const src: [8 * 4 * 3]u8 = @splat(0);
    var stage: [16]u16 = @splat(0);

    const offscreen = blit_mod.BandBlit{
        .src_pixels = &src,
        .src_w = 8,
        .src_h = 4,
        .src_bpp = 3,
        .dst_x = 1024,
        .dst_y = 0,
        .view_w = 1024,
        .view_h = 600,
        .stage_565 = &stage,
        .stage_cap_px = stage.len,
        .stage_tex_addr = 0,
        .src_tex_addr = 0,
        .fb_ptr = null,
        .fb_pitch_px = 0,
        .poll_budget = 16,
    };
    try std.testing.expectEqual(blit_mod.ok, blit_mod.blitBand(&ops, &offscreen));
    try std.testing.expectEqual(@as(usize, 0), ops.blits);

    var staged = offscreen;
    staged.dst_x = 0;
    try std.testing.expectEqual(blit_mod.ok, blit_mod.blitBand(&ops, &staged));
    try std.testing.expectEqual(@as(usize, 2), ops.convs);
    try std.testing.expectEqual(@as(usize, 2), ops.blits);
}
