//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Clipped MVE-staged DRW band-blitter (RA8FW-1525).

const drw = @import("drw.zig");
const mve = @import("drw_mve.zig");

pub const ok: u16 = drw.ok;
pub const invalid_arg: u16 = drw.invalid_arg;
pub const invalid_size: u16 = 0x105;
pub const null_ptr: u16 = drw.null_ptr;

pub const default_budget: u32 = 1_000_000;
pub const readfmt_rgb565: u8 = 1;
pub const rle_1byte: u8 = 0;

pub const BandBlit = extern struct {
    src_pixels: ?[*]const u8 = null,
    src_w: u16 = 0,
    src_h: u16 = 0,
    src_bpp: u8 = 0,
    dst_x: i32 = 0,
    dst_y: i32 = 0,
    view_w: u16 = 0,
    view_h: u16 = 0,
    stage_565: ?[*]u16 = null,
    stage_cap_px: u32 = 0,
    stage_tex_addr: u32 = 0,
    src_tex_addr: u32 = 0,
    fb_ptr: ?[*]u16 = null,
    fb_pitch_px: u16 = 0,
    poll_budget: u32 = 0,
};

fn checkedBytes16(w: u16, h: u16) ?u32 {
    const total: u64 = @as(u64, w) * @as(u64, h) * 2;
    if (total > 0xFFFF_FFFF) return null;
    return @intCast(total);
}

fn clipRect(blit: *const BandBlit, out_rect: *drw.Rect, out_sx: *u16, out_sy: *u16) bool {
    const dx: i64 = blit.dst_x;
    const dy: i64 = blit.dst_y;
    const x0: i64 = @max(dx, 0);
    const y0: i64 = @max(dy, 0);
    const rx: i64 = dx + @as(i64, blit.src_w);
    const ry: i64 = dy + @as(i64, blit.src_h);
    const x1: i64 = @min(rx, @as(i64, blit.view_w));
    const y1: i64 = @min(ry, @as(i64, blit.view_h));
    if (x0 >= x1 or y0 >= y1) return false;
    if (x0 > 0x7FFF or y0 > 0x7FFF) return false;

    out_rect.* = .{
        .x = @intCast(x0),
        .y = @intCast(y0),
        .width_px = @intCast(x1 - x0),
        .height_px = @intCast(y1 - y0),
        .color_argb8888 = 0,
    };
    out_sx.* = @intCast(x0 - dx);
    out_sy.* = @intCast(y0 - dy);
    return true;
}

fn syncFbRegion(
    ops: anytype,
    fb_opt: ?[*]u16,
    fb_pitch_px: u16,
    rect: *const drw.Rect,
    clean_before: bool,
) u16 {
    const fb = fb_opt orelse return ok;
    const row_bytes: u32 = @as(u32, rect.width_px) * 2;
    if (rect.x == 0 and rect.width_px == fb_pitch_px) {
        const start = @as(usize, @intCast(rect.y)) * @as(usize, fb_pitch_px);
        const total = checkedBytes16(rect.width_px, rect.height_px) orelse return invalid_size;
        return if (clean_before)
            ops.dcacheCleanInvalidate(fb + start, total)
        else
            ops.dcacheInvalidate(fb + start, total);
    }
    for (0..rect.height_px) |r| {
        const row_y: usize = @intCast(@as(i32, rect.y) + @as(i32, @intCast(r)));
        const off = row_y * @as(usize, fb_pitch_px) + @as(usize, @intCast(rect.x));
        const rc = if (clean_before)
            ops.dcacheCleanInvalidate(fb + off, row_bytes)
        else
            ops.dcacheInvalidate(fb + off, row_bytes);
        if (rc != ok) return rc;
    }
    return ok;
}

fn execTexBlit(
    ops: anytype,
    tex_addr: u32,
    tex_w: u16,
    tex_h: u16,
    src_x: u16,
    src_y: u16,
    dst_rect: *const drw.Rect,
    fb_ptr: ?[*]u16,
    fb_pitch_px: u16,
    budget: u32,
) u16 {
    const tex = drw.Texture{
        .base_addr = tex_addr,
        .pitch_px = tex_w,
        .u_mask = tex_w - 1,
        .v_mask = @as(u32, tex_w) * (@as(u32, tex_h) - 1),
        .format = readfmt_rgb565,
        .clamp_x = true,
        .clamp_y = true,
        .filter_x = false,
        .filter_y = false,
        .enable_clut = false,
        .clut_565 = false,
        .enable_color_key = false,
        .color_key_rgb = 0,
        .enable_rle = false,
        .rle_pixel_width = rle_1byte,
        .clut_offset = 0,
    };
    var rc = syncFbRegion(ops, fb_ptr, fb_pitch_px, dst_rect, true);
    if (rc != ok) return rc;
    rc = ops.drwSetTexture(&tex);
    if (rc != ok) return rc;
    rc = ops.drwBlitTexturedSubrect(dst_rect, src_x, src_y);
    if (rc == ok) {
        rc = ops.drwWaitIdle(budget);
    }
    _ = ops.drwClearTexture();
    if (rc == ok) {
        rc = syncFbRegion(ops, fb_ptr, fb_pitch_px, dst_rect, false);
    }
    return rc;
}

fn blitStaged(
    ops: anytype,
    blit: *const BandBlit,
    clip: *const drw.Rect,
    sx: u16,
    sy: u16,
    budget: u32,
) u16 {
    if (blit.stage_cap_px < clip.width_px) return invalid_size;
    const stage_565 = blit.stage_565.?;
    const max_rows_u32 = blit.stage_cap_px / @as(u32, clip.width_px);
    var max_rows: u16 = if (max_rows_u32 > clip.height_px)
        clip.height_px
    else
        @intCast(max_rows_u32);
    if (max_rows > drw.max_height_px) max_rows = drw.max_height_px;

    const tex_addr: u32 = if (blit.stage_tex_addr != 0)
        blit.stage_tex_addr
    else
        @truncate(@intFromPtr(stage_565));

    var row: u16 = 0;
    while (row < clip.height_px) : (row += max_rows) {
        const h: u16 = @min(clip.height_px - row, max_rows);
        const dst_y = @as(i32, clip.y) + @as(i32, row);
        if (dst_y > 0x7FFF) return invalid_size;
        const conv = mve.RectConv{
            .src = blit.src_pixels,
            .dst = stage_565,
            .src_stride_px = blit.src_w,
            .dst_stride_px = clip.width_px,
            .src_x = sx,
            .src_y = sy + row,
            .width_px = clip.width_px,
            .height_px = h,
            .src_bpp = blit.src_bpp,
        };
        var rc = ops.mveConvertRect(&conv);
        if (rc != ok) return rc;
        const clean_bytes = checkedBytes16(clip.width_px, h) orelse return invalid_size;
        rc = ops.dcacheClean(stage_565, clean_bytes);
        if (rc != ok) return rc;
        const dst = drw.Rect{
            .x = clip.x,
            .y = @intCast(dst_y),
            .width_px = clip.width_px,
            .height_px = h,
            .color_argb8888 = 0,
        };
        rc = execTexBlit(ops, tex_addr, clip.width_px, h, 0, 0, &dst, blit.fb_ptr, blit.fb_pitch_px, budget);
        if (rc != ok) return rc;
    }
    return ok;
}

pub fn blitBand(ops: anytype, blit_opt: ?*const BandBlit) u16 {
    const blit = blit_opt orelse {
        ops.logError("blit must not be nullptr");
        return null_ptr;
    };
    const src_pixels = blit.src_pixels orelse {
        ops.logError("blit->src_pixels must not be nullptr");
        return null_ptr;
    };
    if (blit.src_w == 0 or
        blit.src_h == 0 or
        blit.view_w == 0 or
        blit.view_h == 0 or
        blit.src_bpp < mve.px_bpp_gray8 or
        blit.src_bpp > mve.px_bpp_rgba8888)
    {
        return invalid_arg;
    }

    var clip: drw.Rect = undefined;
    var sx: u16 = 0;
    var sy: u16 = 0;
    if (!clipRect(blit, &clip, &sx, &sy)) return ok;

    if (blit.fb_ptr != null and
        (@as(u32, @intCast(clip.x)) + @as(u32, clip.width_px)) > blit.fb_pitch_px)
    {
        return invalid_arg;
    }

    const budget: u32 = if (blit.poll_budget != 0) blit.poll_budget else default_budget;
    if (blit.src_bpp == mve.px_bpp_rgb565 and blit.stage_565 == null) {
        const src_bytes: u32 = checkedBytes16(blit.src_w, blit.src_h) orelse return invalid_size;
        const rc = ops.dcacheClean(src_pixels, src_bytes);
        if (rc != ok) return rc;
        const tex_addr: u32 = if (blit.src_tex_addr != 0)
            blit.src_tex_addr
        else
            @truncate(@intFromPtr(src_pixels));
        return execTexBlit(
            ops,
            tex_addr,
            blit.src_w,
            blit.src_h,
            sx,
            sy,
            &clip,
            blit.fb_ptr,
            blit.fb_pitch_px,
            budget,
        );
    }

    if (blit.stage_565 == null) {
        ops.logError("blit->stage_565 must not be nullptr");
        return null_ptr;
    }
    return blitStaged(ops, blit, &clip, sx, sy, budget);
}

const std = @import("std");
const blit_mod = @This();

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
    pub fn logError(self: *FakeOps, _: [:0]const u8) void {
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

test "clipRect handles extreme dst_x/dst_y without signed overflow and rejects >4GiB rgb565 source" {
    var ops = FakeOps{};
    const src: [16]u8 = @splat(0);
    var b = blit_mod.BandBlit{
        .src_pixels = &src,
        .src_w = 100,
        .src_h = 100,
        .src_bpp = 2,
        .dst_x = std.math.maxInt(i32) - 10,
        .dst_y = std.math.maxInt(i32) - 10,
        .view_w = 1024,
        .view_h = 600,
        .stage_565 = null,
        .stage_cap_px = 0,
        .stage_tex_addr = 0,
        .src_tex_addr = 0,
        .fb_ptr = null,
        .fb_pitch_px = 0,
        .poll_budget = 16,
    };
    try std.testing.expectEqual(blit_mod.ok, blit_mod.blitBand(&ops, &b));
    try std.testing.expectEqual(@as(usize, 0), ops.blits);

    b.dst_x = std.math.minInt(i32);
    b.dst_y = std.math.minInt(i32);
    try std.testing.expectEqual(blit_mod.ok, blit_mod.blitBand(&ops, &b));
    try std.testing.expectEqual(@as(usize, 0), ops.blits);

    b.dst_x = 0;
    b.dst_y = 0;
    b.src_w = 65535;
    b.src_h = 65535;
    try std.testing.expectEqual(blit_mod.invalid_size, blit_mod.blitBand(&ops, &b));
}
