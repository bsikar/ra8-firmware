//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! exported API for the `fw_gfx` software rasteriser: the lifecycle, the
//! drawing entry points, the glyph/text stack and the per-panel tone curve
//! alike. Defines the one module-wide framebuffer binding `active_state`,
//! exports the four promoted helpers `pack565`,
//! `plotPixel`, `bppOf` and `formatOk` that
//! `fw_widget` declares, exports the fifteen entry points
//! declared in `fw_gfx`, the two bind forms and the teardown among
//! them, the three `fw_gfx_tone` calls with their committed nominal
//! curve, and the six `fw_gfx_dither` calls over the committed
//! blue-noise mask.
//!
//! Nothing of `fw_gfx` is C any more. The bundled 8x16 font table came over
//! last: its exported descriptor `fw_gfx_font_8x16` lives in
//! `gfx_font.zig`, referenced below so the export lands in this
//! archive.
//!
//! Every decision lives in `internal/root.zig` and, for the lifecycle, in
//! `internal/bind.zig`; this file only moves bytes.

const std = @import("std");
const impl = @import("internal/root.zig");
const tone_impl = @import("internal/tone.zig");
const dither_impl = @import("internal/dither.zig");
const bind_impl = @import("internal/bind.zig");
const font_abi = @import("gfx_font.zig");
const text_impl = @import("internal/text.zig");

comptime {
    // An export in a non-root file only reaches the archive when the root
    // analyses it, and `fw_gfx_font_8x16` is the whole point of that file.
    _ = font_abi;
}

/// Re-exported so the ABI test binary shares the exact struct types.
pub const internal = impl;

/// The tone curve's own pure half, re-exported for the same reason.
pub const tone = tone_impl;

/// The dither's own pure half, re-exported for the same reason.
pub const dither = dither_impl;

/// Face-aware text metrics and rasterisation for the standalone text tests.
pub const text_renderer = text_impl;

/// The lifecycle's own pure half, re-exported for the same reason.
pub const bind = bind_impl;

/// `active_state` -- the single shared framebuffer binding. The C
/// definition initialised only `.format`, so RGB565 is the pre-init format.
var active_state: impl.State = .{ .format = impl.format.rgb565 };

pub fn stateView() *const impl.State {
    return &active_state;
}

pub fn stateMut() *impl.State {
    return &active_state;
}

/// Optional hardware-acceleration callback signatures mirroring `fw_gfx_accel_t`.
pub const AccelFillRectFn = *const fn (?*anyopaque, i32, i32, u16, u16, u32) u16;
pub const AccelBlitGray8Fn = *const fn (?*anyopaque, [*]const u8, u16, u16, i32, i32, i32, i32, i32, i32) u16;
pub const AccelBlitFn = *const fn (?*anyopaque, *const anyopaque, u16, u16, u8, i32, i32, i32, i32, i32, i32) u16;

/// C ABI mirror of `fw_gfx_accel_t` (`fw_gfx_accel`).
pub const Accel = extern struct {
    fill_rect: ?AccelFillRectFn = null,
    blit_gray8: ?AccelBlitGray8Fn = null,
    blit: ?AccelBlitFn = null,
    ctx: ?*anyopaque = null,
};

comptime {
    std.debug.assert(@sizeOf(Accel) == @sizeOf(usize) * 4);
}

var active_accel: Accel = .{};

/// The active clip box as a value.
fn clip() impl.Box {
    return .{
        .x0 = active_state.clip_x0,
        .y0 = active_state.clip_y0,
        .x1 = active_state.clip_x1,
        .y1 = active_state.clip_y1,
    };
}

/// Row stride of the bound framebuffer, in bytes. Since RA8FW-304 the binding
/// carries its own pitch, so a padded surface addresses rows correctly and a
/// packed one is bit-for-bit what `width * bpp` gave before.
fn stride() usize {
    return @as(usize, active_state.pitch);
}

/// `pack565`
fn pack565(color: u32) u16 {
    return impl.pack565(color);
}

/// `bppOf`
fn bppOf(fmt: u8) u8 {
    return impl.bppOf(fmt);
}

/// `formatOk`. Declared `bool` in the header, so the byte the C
/// reads is 0 or 1; `bool` itself is not a boundary type this repo allows.
fn formatOk(fmt: u8) bool {
    return impl.formatOk(fmt);
}

/// `plotPixel`
fn plotPixel(x: i32, y: i32, color: u32) void {
    if (!impl.plotInClip(x, y, clip())) return;
    const fb = active_state.fb orelse return;
    impl.putPixel(
        fb,
        stride(),
        active_state.format,
        @intCast(x),
        @intCast(y),
        color,
    );
}

/// One row of an RGB565 span: a `memset` when the two halves match, an
/// interleaving store otherwise. Mirrors `internal_fill_565`.
fn fill565(dst: []u8, lo: u8, hi: u8) void {
    if (impl.fillIsFlat(lo, hi)) {
        @memset(dst, lo);
        return;
    }
    const count = dst.len / impl.rgb565_bpp;
    var i: usize = 0;
    while (i < count) : (i += 1) {
        dst[(i * impl.rgb565_bpp)] = lo;
        dst[(i * impl.rgb565_bpp) + 1] = hi;
    }
}

/// `internal_fill_rect_565`
fn fillRect565(x: i32, y: i32, w: i32, h: i32, color: u32) void {
    const box = impl.fillSpan(x, y, w, h, clip()) orelse return;
    if (active_accel.fill_rect) |hw_fill| {
        const bw: i32 = box.x1 - box.x0;
        const bh: i32 = box.y1 - box.y0;
        if (bw <= std.math.maxInt(u16) and bh <= std.math.maxInt(u16)) {
            if (hw_fill(active_accel.ctx, box.x0, box.y0, @intCast(bw), @intCast(bh), color) == impl.err.ok) {
                return;
            }
        }
    }
    const fb = active_state.fb orelse return;

    const v = impl.pack565(color);
    const lo: u8 = @intCast(v & 0xFF);
    const hi: u8 = @intCast((v >> 8) & 0xFF);
    const bpp: usize = active_state.bpp;
    const row_bytes = stride();
    const count: usize = @intCast(box.x1 - box.x0);

    var row = box.y0;
    while (row < box.y1) : (row += 1) {
        const offset = (@as(usize, @intCast(row)) * row_bytes) + (@as(usize, @intCast(box.x0)) * bpp);
        fill565(fb[offset .. offset + (count * impl.rgb565_bpp)], lo, hi);
    }
}

/// `internal_fill_rect`
fn fillRect(x: i32, y: i32, w: i32, h: i32, color: u32) void {
    if (active_state.format == impl.format.rgb565) {
        fillRect565(x, y, w, h, color);
        return;
    }
    const box = impl.fillSpan(x, y, w, h, clip()) orelse return;
    var row = box.y0;
    while (row < box.y1) : (row += 1) {
        var col = box.x0;
        while (col < box.x1) : (col += 1) {
            plotPixel(col, row, color);
        }
    }
}

/// `internal_rect_outline`
fn rectOutline(x: i32, y: i32, w: i32, h: i32, color: u32) void {
    const c = clip();
    if (impl.fillSpan(x, y, w, 1, c)) |top| {
        var col = top.x0;
        while (col < top.x1) : (col += 1) plotPixel(col, top.y0, color);
    }
    const bot_y = @as(i64, y) + @as(i64, h) - 1;
    if (bot_y >= c.y0 and bot_y < c.y1) {
        if (impl.fillSpan(x, @intCast(bot_y), w, 1, c)) |bot| {
            var col = bot.x0;
            while (col < bot.x1) : (col += 1) plotPixel(col, bot.y0, color);
        }
    }
    if (impl.fillSpan(x, y, 1, h, c)) |left| {
        var row = left.y0;
        while (row < left.y1) : (row += 1) plotPixel(left.x0, row, color);
    }
    const right_x = @as(i64, x) + @as(i64, w) - 1;
    if (right_x >= c.x0 and right_x < c.x1) {
        if (impl.fillSpan(@intCast(right_x), y, 1, h, c)) |right| {
            var row = right.y0;
            while (row < right.y1) : (row += 1) plotPixel(right.x0, row, color);
        }
    }
}

/// `fw_gfx_init` -- the positional bind form. No stride parameter, so the
/// buffer is densely packed by definition and the pitch is one packed row.
pub fn fw_gfx_init(
    fb: ?*anyopaque,
    width: u16,
    height: u16,
    fmt: u8,
) u16 {
    const base = fb orelse return impl.err.null_ptr;
    const status = bind_impl.checkDims(width, height, fmt);
    if (status != impl.err.ok) return status;
    active_accel = .{};
    active_state = bind_impl.bound(
        @ptrCast(base),
        width,
        height,
        fmt,
        bind_impl.packedRow(width, fmt),
    );
    return impl.err.ok;
}

/// `fw_gfx_init_surface` -- the pitch-carrying bind form (RA8FW-304). The
/// descriptor is copied, so the caller may reuse the object.
pub fn fw_gfx_init_surface(s: ?*const bind_impl.Surface) u16 {
    const surface = s orelse return impl.err.null_ptr;
    const pixels = surface.pixels orelse return impl.err.null_ptr;
    const status = bind_impl.checkSurface(surface.*);
    if (status != impl.err.ok) return status;
    active_accel = .{};
    active_state = bind_impl.bound(
        @ptrCast(pixels),
        surface.w,
        surface.h,
        surface.fmt,
        surface.stride_bytes,
    );
    return impl.err.ok;
}

/// `fw_gfx_deinit`
pub fn fw_gfx_deinit() u16 {
    if (!active_state.initialized) return impl.err.not_initialized;
    active_accel = .{};
    active_state = bind_impl.released(active_state);
    return impl.err.ok;
}

/// `fw_gfx_set_accel`
pub fn fw_gfx_set_accel(accel: ?*const Accel) u16 {
    if (!active_state.initialized) return impl.err.not_initialized;
    if (accel) |a| {
        active_accel = a.*;
    } else {
        active_accel = .{};
    }
    return impl.err.ok;
}

/// `fw_gfx_clear`
pub fn fw_gfx_clear(color: u32) u16 {
    if (!active_state.initialized) return impl.err.not_initialized;

    if (active_state.format == impl.format.rgb565) {
        fillRect565(0, 0, @intCast(active_state.width), @intCast(active_state.height), color);
        return impl.err.ok;
    }

    const fb = active_state.fb orelse return impl.err.ok;
    const row_bytes = stride();
    var y = active_state.clip_y0;
    while (y < active_state.clip_y1) : (y += 1) {
        var x = active_state.clip_x0;
        while (x < active_state.clip_x1) : (x += 1) {
            impl.putPixel(
                fb,
                row_bytes,
                active_state.format,
                @intCast(x),
                @intCast(y),
                color,
            );
        }
    }
    return impl.err.ok;
}

/// `fw_gfx_set_clip`
pub fn fw_gfx_set_clip(x: i32, y: i32, w: i32, h: i32) u16 {
    if (!active_state.initialized) return impl.err.not_initialized;

    const box = impl.clampClip(
        x,
        y,
        w,
        h,
        @intCast(active_state.width),
        @intCast(active_state.height),
    );
    active_state.clip_x0 = box.x0;
    active_state.clip_y0 = box.y0;
    active_state.clip_x1 = box.x1;
    active_state.clip_y1 = box.y1;
    return impl.err.ok;
}

/// `fw_gfx_reset_clip`
pub fn fw_gfx_reset_clip() u16 {
    if (!active_state.initialized) return impl.err.not_initialized;
    active_state.clip_x0 = 0;
    active_state.clip_y0 = 0;
    active_state.clip_x1 = @intCast(active_state.width);
    active_state.clip_y1 = @intCast(active_state.height);
    return impl.err.ok;
}

/// `fw_gfx_pixel`
pub fn fw_gfx_pixel(x: i32, y: i32, color: u32) u16 {
    if (!active_state.initialized) return impl.err.not_initialized;
    if (!impl.pixelInBounds(x, y, active_state.width, active_state.height)) {
        return impl.err.range_check_failed;
    }
    plotPixel(x, y, color);
    return impl.err.ok;
}

/// `internal_blit_gray8_565`
fn blitGray8Fast(src: []const u8, w: i32, dst_x: i32, dst_y: i32, box: impl.Box) void {
    const fb = active_state.fb orelse return;
    const row_bytes = stride();
    const src_w: usize = @intCast(w);

    var y = box.y0;
    while (y < box.y1) : (y += 1) {
        var p = fb + (@as(usize, @intCast(y)) * row_bytes) + (@as(usize, @intCast(box.x0)) * impl.rgb565_bpp);
        const s_off = (@as(usize, @intCast(y - dst_y)) * src_w) + @as(usize, @intCast(box.x0 - dst_x));
        const span: usize = @intCast(box.x1 - box.x0);
        for (src[s_off .. s_off + span]) |sample| {
            const v = impl.pack565(impl.grayToColor(sample));
            p[0] = @intCast(v & 0xFF);
            p[1] = @intCast((v >> 8) & 0xFF);
            p += impl.rgb565_bpp;
        }
    }
}

/// `internal_blit_gray8_slow`
fn blitGray8Slow(src: []const u8, w: i32, h: i32, dx: i32, dy: i32) void {
    const box = impl.blitWindow(dx, dy, w, h, clip()) orelse return;
    const src_w: usize = @intCast(w);
    const y_start: i32 = @intCast(@as(i64, box.y0) - @as(i64, dy));
    const y_end: i32 = @intCast(@as(i64, box.y1) - @as(i64, dy));
    const x_start: i32 = @intCast(@as(i64, box.x0) - @as(i64, dx));
    const x_end: i32 = @intCast(@as(i64, box.x1) - @as(i64, dx));
    var y: i32 = y_start;
    while (y < y_end) : (y += 1) {
        var x: i32 = x_start;
        while (x < x_end) : (x += 1) {
            const sample = src[(@as(usize, @intCast(y)) * src_w) + @as(usize, @intCast(x))];
            plotPixel(dx +% x, dy +% y, impl.grayToColor(sample));
        }
    }
}

/// `fw_gfx_blit_gray8`
pub fn fw_gfx_blit_gray8(
    src: ?[*]const u8,
    w: i32,
    h: i32,
    dst_x: i32,
    dst_y: i32,
) u16 {
    if (!active_state.initialized) return impl.err.not_initialized;
    if (!impl.blitGray8ArgsOk(src != null, w, h)) return impl.err.invalid_arg;
    const pixels = src.?;

    const src_slice = pixels[0 .. @as(usize, @intCast(w)) * @as(usize, @intCast(h))];
    if (active_state.format != impl.format.rgb565) {
        blitGray8Slow(src_slice, w, h, dst_x, dst_y);
        return impl.err.ok;
    }

    if (impl.blitWindow(dst_x, dst_y, w, h, clip())) |box| {
        if (active_accel.blit_gray8) |hw_blit| {
            if (w <= std.math.maxInt(u16) and h <= std.math.maxInt(u16)) {
                const c = clip();
                if (hw_blit(active_accel.ctx, pixels, @intCast(w), @intCast(h), dst_x, dst_y, c.x0, c.y0, c.x1, c.y1) == impl.err.ok) {
                    return impl.err.ok;
                }
            }
        }
        blitGray8Fast(src_slice, w, dst_x, dst_y, box);
    }
    return impl.err.ok;
}

/// `fw_gfx_line`
pub fn fw_gfx_line(x0: i32, y0: i32, x1: i32, y1: i32, color: u32) u16 {
    if (!active_state.initialized) return impl.err.not_initialized;

    if (active_state.format == impl.format.rgb565 and active_accel.fill_rect != null) {
        if (y0 == y1) {
            const lx = @min(x0, x1);
            const rx = @max(x0, x1);
            const span: i64 = @as(i64, rx) - @as(i64, lx) + 1;
            if (span > 0 and span <= @as(i64, impl.Line.max_iterations)) {
                fillRect565(lx, y0, @intCast(span), 1, color);
                return impl.err.ok;
            }
        } else if (x0 == x1) {
            const ty = @min(y0, y1);
            const by = @max(y0, y1);
            const span: i64 = @as(i64, by) - @as(i64, ty) + 1;
            if (span > 0 and span <= @as(i64, impl.Line.max_iterations)) {
                fillRect565(x0, ty, 1, @intCast(span), color);
                return impl.err.ok;
            }
        }
    }

    var walk = impl.lineStart(x0, y0, x1, y1);
    var i: i32 = 0;
    while (i < impl.Line.max_iterations) : (i += 1) {
        plotPixel(walk.x, walk.y, color);
        if ((walk.x == x1) and (walk.y == y1)) break;
        walk = impl.lineStep(walk);
    }
    return impl.err.ok;
}

/// `fw_gfx_rect`; C23 `bool` arrives as its one-byte `_Bool` ABI value.
pub fn fw_gfx_rect(
    x: i32,
    y: i32,
    w: i32,
    h: i32,
    color: u32,
    filled: u8,
) u16 {
    if (!active_state.initialized) return impl.err.not_initialized;
    if ((w <= 0) or (h <= 0)) return impl.err.ok;
    if (filled != 0) {
        fillRect(x, y, w, h, color);
    } else {
        rectOutline(x, y, w, h, color);
    }
    return impl.err.ok;
}

/// `internal_circle_outline_step`: the eight-way octant reflection.
fn circleOutlineStep(cx: i32, cy: i32, x: i32, y: i32, color: u32) void {
    plotPixel(cx +% x, cy +% y, color);
    plotPixel(cx -% x, cy +% y, color);
    plotPixel(cx +% x, cy -% y, color);
    plotPixel(cx -% x, cy -% y, color);
    plotPixel(cx +% y, cy +% x, color);
    plotPixel(cx -% y, cy +% x, color);
    plotPixel(cx +% y, cy -% x, color);
    plotPixel(cx -% y, cy -% x, color);
}

/// `internal_circle_filled_step`: the two mirrored spans. The counters are
/// widened to 64-bit so a degenerate radius cannot wrap the loop itself,
/// while the plotted coordinates keep the C's 32-bit arithmetic.
fn circleFilledStep(cx: i32, cy: i32, x: i32, y: i32, color: u32) void {
    var col: i64 = -@as(i64, x);
    while (col <= @as(i64, x)) : (col += 1) {
        const c: i32 = @truncate(col);
        plotPixel(cx +% c, cy +% y, color);
        plotPixel(cx +% c, cy -% y, color);
    }
    col = -@as(i64, y);
    while (col <= @as(i64, y)) : (col += 1) {
        const c: i32 = @truncate(col);
        plotPixel(cx +% c, cy +% x, color);
        plotPixel(cx +% c, cy -% x, color);
    }
}

/// `fw_gfx_circle`; C23 `bool` arrives as its one-byte `_Bool` ABI value.
pub fn fw_gfx_circle(
    cx: i32,
    cy: i32,
    r: i32,
    color: u32,
    filled: u8,
) u16 {
    if (!active_state.initialized) return impl.err.not_initialized;
    if (r < 0) return impl.err.invalid_arg;

    var walk = impl.circleStart(r);
    var i: i32 = 0;
    while (i < impl.Circle.max_iterations) : (i += 1) {
        if (filled != 0) {
            circleFilledStep(cx, cy, walk.x, walk.y, color);
        } else {
            circleOutlineStep(cx, cy, walk.x, walk.y, color);
        }
        if (walk.done()) break;
        walk = impl.circleStep(walk);
    }
    return impl.err.ok;
}

/// `fw_gfx_blit`
pub fn fw_gfx_blit(
    src_buf: ?*const anyopaque,
    src_w: u16,
    src_h: u16,
    src_format: u8,
    dst_x: i32,
    dst_y: i32,
) u16 {
    if (src_buf == null) return impl.err.null_ptr;
    if (!active_state.initialized) return impl.err.not_initialized;
    if (!impl.blitArgsOk(src_w, src_h, src_format)) return impl.err.invalid_arg;

    if (active_state.format == impl.format.rgb565) {
        if (active_accel.blit) |hw_blit| {
            const c = clip();
            if (hw_blit(active_accel.ctx, src_buf.?, src_w, src_h, src_format, dst_x, dst_y, c.x0, c.y0, c.x1, c.y1) == impl.err.ok) {
                return impl.err.ok;
            }
        }
    }

    const src: [*]const u8 = @ptrCast(src_buf.?);
    const src_stride = @as(usize, src_w) * @as(usize, impl.bppOf(src_format));

    var row: u32 = 0;
    while (row < src_h) : (row += 1) {
        var col: u32 = 0;
        while (col < src_w) : (col += 1) {
            const color = impl.getPixel(src, src_stride, src_format, col, row);
            plotPixel(
                dst_x +% @as(i32, @intCast(col)),
                dst_y +% @as(i32, @intCast(row)),
                color,
            );
        }
    }
    return impl.err.ok;
}

/// `internal_gray4_color`: sample one packed nibble and expand it to gray.
fn gray4Color(src: []const u8, src_w: i32, x: i32, y: i32) u32 {
    const flat = impl.gray4FlatIndex(src_w, x, y);
    const nibble = impl.gray4Nibble(src[flat >> 1], flat);
    return impl.grayToColor(@as(u32, impl.gray4ToGray8(nibble)));
}

/// `internal_gray4_block`: one magnified source pixel as a solid square.
///
/// Every destination pixel goes through the clipped plotter, so a block
/// straddling a clip edge writes only its visible pixels.
fn gray4Block(bx: i32, by: i32, bw: i32, bh: i32, color: u32) void {
    var dy: i32 = 0;
    while (dy < bh) : (dy += 1) {
        var dx: i32 = 0;
        while (dx < bw) : (dx += 1) {
            plotPixel(bx +% dx, by +% dy, color);
        }
    }
}

/// `fw_gfx_blit_gray4_zoom`
pub fn fw_gfx_blit_gray4_zoom(
    src: ?[*]const u8,
    src_w: i32,
    src_h: i32,
    sx: i32,
    sy: i32,
    sw: i32,
    sh: i32,
    zoom: i32,
    dst_x: i32,
    dst_y: i32,
) u16 {
    if (!active_state.initialized) {
        return impl.err.not_initialized;
    }
    if (!impl.gray4ZoomArgsOk(src != null, zoom, src_w, src_h)) {
        return impl.err.invalid_arg;
    }
    const src_bytes = (@as(usize, @intCast(src_w)) * @as(usize, @intCast(src_h)) + 1) >> 1;
    const pixels = src.?[0..src_bytes];
    const c = clip();
    if (c.isEmpty()) return impl.err.ok;

    const window = impl.gray4Window(sx, sy, sw, sh, src_w, src_h);
    const z: i64 = zoom;
    var py = window.y0;
    while (py < window.y1) : (py += 1) {
        const by = @as(i64, dst_y) + (@as(i64, py) - @as(i64, sy)) * z;
        const y0 = @max(by, @as(i64, c.y0));
        const y1 = @min(by + z, @as(i64, c.y1));
        if (y0 >= y1) continue;
        var px = window.x0;
        while (px < window.x1) : (px += 1) {
            const bx = @as(i64, dst_x) + (@as(i64, px) - @as(i64, sx)) * z;
            const x0 = @max(bx, @as(i64, c.x0));
            const x1 = @min(bx + z, @as(i64, c.x1));
            if (x0 >= x1) continue;
            gray4Block(
                @intCast(x0),
                @intCast(y0),
                @intCast(x1 - x0),
                @intCast(y1 - y0),
                gray4Color(pixels, src_w, px, py),
            );
        }
    }
    return impl.err.ok;
}

/// `internal_blit_glyph_565`: one glyph cell straight into an RGB565 surface.
/// Both colours are packed once and every visible pixel stores the two
/// pre-packed bytes, which is byte-identical to the per-pixel plot path over
/// the same in-bounds set. The whole cell is painted: foreground for set bits,
/// background for clear ones.
fn blitGlyph565(
    x: i32,
    y: i32,
    font: *const impl.Font,
    gd: []const u8,
    fg: u32,
    bg: u32,
) void {
    const box = impl.glyphWindow(x, y, font.glyph_width, font.glyph_height, clip()) orelse return;
    const fb = active_state.fb orelse return;

    const row_bytes = impl.glyphRowBytes(font.glyph_width);
    const vfg = impl.pack565(fg);
    const vbg = impl.pack565(bg);
    const flo: u8 = @intCast(vfg & 0xFF);
    const fhi: u8 = @intCast((vfg >> 8) & 0xFF);
    const blo: u8 = @intCast(vbg & 0xFF);
    const bhi: u8 = @intCast((vbg >> 8) & 0xFF);
    const bpp: usize = active_state.bpp;
    const row_stride = stride();

    var sy = box.y0;
    while (sy < box.y1) : (sy += 1) {
        const grow: u32 = @intCast(sy - y);
        var p = fb + (@as(usize, @intCast(sy)) * row_stride) + (@as(usize, @intCast(box.x0)) * bpp);
        var sx = box.x0;
        while (sx < box.x1) : (sx += 1) {
            const gcol: u32 = @intCast(sx - x);
            const on = impl.glyphBitSet(gd, row_bytes, grow, gcol);
            p[0] = if (on) flo else blo;
            p[1] = if (on) fhi else bhi;
            p += bpp;
        }
    }
}

/// `internal_render_glyph`: place one codepoint's cell at (`x`, `y`), through
/// the RGB565 fast path when that format is bound and through the shared
/// plotter otherwise.
///
/// A font with no glyph table draws nothing. The C dereferenced
/// `font->glyph_data` unconditionally, so that case was undefined behaviour
/// rather than a contract; refusing to read it is the one deliberate
/// hardening.
fn renderGlyph(x: i32, y: i32, font: *const impl.Font, cp: u8, fg: u32, bg: u32) void {
    const table = font.glyph_data orelse return;
    const idx = impl.glyphIndex(cp, font.first_codepoint, font.last_codepoint);
    const off = impl.glyphDataOffset(idx, font.bytes_per_glyph);
    const gd = table[off .. off + font.bytes_per_glyph];

    if (active_state.format == impl.format.rgb565) {
        blitGlyph565(x, y, font, gd, fg, bg);
        return;
    }

    const row_bytes = impl.glyphRowBytes(font.glyph_width);
    var row: u32 = 0;
    while (row < font.glyph_height) : (row += 1) {
        var col: u32 = 0;
        while (col < font.glyph_width) : (col += 1) {
            const on = impl.glyphBitSet(gd, row_bytes, row, col);
            plotPixel(
                x +% @as(i32, @intCast(col)),
                y +% @as(i32, @intCast(row)),
                if (on) fg else bg,
            );
        }
    }
}

/// `fw_gfx_text_out`
pub fn fw_gfx_text_out(
    x: i32,
    y: i32,
    str: ?[*:0]const u8,
    font: ?*const impl.Font,
    fg_color: u32,
    bg_color: u32,
) u16 {
    const status = impl.textOutStatus(str != null, font != null, active_state.initialized);
    if (status != impl.err.ok) {
        return status;
    }

    const text = str.?;
    const face = font.?;
    const step_x: i32 = face.glyph_width;
    var cur_x = x;
    var i: u32 = 0;
    while (i < impl.max_chars) : (i += 1) {
        if (text[i] == 0) {
            break;
        }
        renderGlyph(cur_x, y, face, text[i], fg_color, bg_color);
        cur_x +%= step_x;
    }
    return impl.err.ok;
}

/// `fw_gfx_text_size`
/// Plotter adapted to the pure Literata atlas renderer.
fn textPixel(_: ?*anyopaque, x: i32, y: i32, color: u32) void {
    plotPixel(x, y, color);
}

/// fw_gfx_text_out_face
pub fn fw_gfx_text_out_face(
    x: i32,
    y: i32,
    str: ?[*:0]const u8,
    face: u8,
    fg_color: u32,
    bg_color: u32,
) u16 {
    const text_value = str orelse return impl.err.null_ptr;
    if (!active_state.initialized) return impl.err.not_initialized;
    const family = std.enums.fromInt(text_impl.Face, face) orelse return impl.err.invalid_arg;

    if (family == .sans) {
        return fw_gfx_text_out(x, y, text_value, &font_abi.fw_gfx_font_8x16, fg_color, bg_color);
    }
    text_impl.drawSerif(text_value, x, y, fg_color, bg_color, null, textPixel);
    return impl.err.ok;
}

/// fw_gfx_text_out_style
pub fn fw_gfx_text_out_style(
    x: i32,
    y: i32,
    str: ?[*:0]const u8,
    face: u8,
    weight: u8,
    fg_color: u32,
    bg_color: u32,
) u16 {
    const text_value = str orelse return impl.err.null_ptr;
    if (!active_state.initialized) return impl.err.not_initialized;
    const family = std.enums.fromInt(text_impl.Face, face) orelse return impl.err.invalid_arg;
    const stroke = std.enums.fromInt(text_impl.Weight, weight) orelse return impl.err.invalid_arg;

    if (family == .serif) {
        text_impl.drawSerifWeight(text_value, x, y, fg_color, bg_color, stroke, null, textPixel);
        return impl.err.ok;
    }

    text_impl.drawSansWeight(text_value, x, y, fg_color, bg_color, stroke, null, textPixel);
    return impl.err.ok;
}

/// fw_gfx_text_size_style
pub fn fw_gfx_text_size_style(
    str: ?[*:0]const u8,
    face: u8,
    weight: u8,
    out_w: ?*u32,
    out_h: ?*u32,
) u16 {
    const text_value = str orelse return impl.err.null_ptr;
    const width = out_w orelse return impl.err.null_ptr;
    const height = out_h orelse return impl.err.null_ptr;
    const family = std.enums.fromInt(text_impl.Face, face) orelse return impl.err.invalid_arg;
    const stroke = std.enums.fromInt(text_impl.Weight, weight) orelse return impl.err.invalid_arg;
    const extent = text_impl.measureWeight(text_value, family, stroke);
    width.* = extent.width;
    height.* = extent.height;
    return impl.err.ok;
}

/// fw_gfx_text_size_face
pub fn fw_gfx_text_size_face(
    str: ?[*:0]const u8,
    face: u8,
    out_w: ?*u32,
    out_h: ?*u32,
) u16 {
    const text_value = str orelse return impl.err.null_ptr;
    const width = out_w orelse return impl.err.null_ptr;
    const height = out_h orelse return impl.err.null_ptr;
    const family = std.enums.fromInt(text_impl.Face, face) orelse return impl.err.invalid_arg;
    const extent = text_impl.measure(text_value, family);
    width.* = extent.width;
    height.* = extent.height;
    return impl.err.ok;
}

pub fn fw_gfx_text_size(
    str: ?[*:0]const u8,
    font: ?*const impl.Font,
    out_w: ?*u32,
    out_h: ?*u32,
) u16 {
    const status = impl.textSizeStatus(str != null, font != null, out_w != null, out_h != null);
    if (status != impl.err.ok) {
        return status;
    }

    const face = font.?;
    const extent = impl.textExtent(impl.textLength(str.?), face.glyph_width, face.glyph_height);
    out_w.?.* = extent.w;
    out_h.?.* = extent.h;
    return impl.err.ok;
}

/// `tone_lut_nominal` -- the committed uncalibrated curve, so the
/// renderer works with no calibration data at all.
pub const tone_lut_nominal: tone_impl.Lut = tone_impl.nominal;

/// `fw_gfx_tone_lut_validate`
pub fn fw_gfx_tone_lut_validate(lut: ?*const tone_impl.Lut) u16 {
    const curve = lut orelse return impl.err.null_ptr;
    return tone_impl.validateLut(curve);
}

/// `fw_gfx_tone_prepare`
pub fn fw_gfx_tone_prepare(
    lut: ?*const tone_impl.Lut,
    out: ?*tone_impl.Map,
) u16 {
    const map = out orelse return impl.err.null_ptr;
    const curve = lut orelse return impl.err.null_ptr;
    const status = tone_impl.validateLut(curve);
    if (status != impl.err.ok) {
        return status;
    }
    tone_impl.prepareMap(curve, map);
    return impl.err.ok;
}

/// `fw_gfx_tone_quantise`
pub fn fw_gfx_tone_quantise(
    map: *const tone_impl.Map,
    gray8: u8,
    thr: u8,
) u8 {
    return tone_impl.quantise(map, gray8, thr);
}

/// `fw_gfx_dither_gray4_level`
pub fn fw_gfx_dither_gray4_level(gray8: u8, x: i32, y: i32) u8 {
    return dither_impl.quantise(gray8, dither_impl.thresholdAt(x, y));
}

/// `fw_gfx_dither_gray4_level_tone`
pub fn fw_gfx_dither_gray4_level_tone(
    map: ?*const tone_impl.Map,
    gray8: u8,
    x: i32,
    y: i32,
) u8 {
    return dither_impl.quantiseAny(map, gray8, dither_impl.thresholdAt(x, y));
}

/// `fw_gfx_dither_gray8_to_gray4`
pub fn fw_gfx_dither_gray8_to_gray4(
    src: ?[*]const u8,
    w: i32,
    h: i32,
    origin_x: i32,
    origin_y: i32,
    out: ?[*]u8,
    out_cap: u32,
    out_size: ?*u32,
) u16 {
    return fw_gfx_dither_gray8_to_gray4_tone(null, src, w, h, origin_x, origin_y, out, out_cap, out_size);
}

/// `fw_gfx_dither_gray8_to_gray4_tone`
pub fn fw_gfx_dither_gray8_to_gray4_tone(
    map: ?*const tone_impl.Map,
    src: ?[*]const u8,
    w: i32,
    h: i32,
    origin_x: i32,
    origin_y: i32,
    out: ?[*]u8,
    out_cap: u32,
    out_size: ?*u32,
) u16 {
    const source = src orelse return impl.err.null_ptr;
    const sink = out orelse return impl.err.null_ptr;
    const size = out_size orelse return impl.err.null_ptr;
    if (w <= 0 or h <= 0) {
        return impl.err.invalid_arg;
    }

    const width: u32 = @intCast(w);
    const height: u32 = @intCast(h);
    const px_count = std.math.mul(usize, width, height) catch return impl.err.invalid_arg;
    const needed = dither_impl.packedBytesChecked(width, height) orelse return impl.err.invalid_arg;
    if (out_cap < needed) {
        return impl.err.no_mem;
    }

    dither_impl.packTile(map, source[0..px_count], w, h, origin_x, origin_y, sink[0..needed]);
    size.* = needed;
    return impl.err.ok;
}

/// `fw_gfx_blit_gray8_dither`
pub fn fw_gfx_blit_gray8_dither(
    src: ?[*]const u8,
    w: i32,
    h: i32,
    dst_x: i32,
    dst_y: i32,
) u16 {
    return fw_gfx_blit_gray8_dither_tone(null, src, w, h, dst_x, dst_y);
}

/// `fw_gfx_blit_gray8_dither_tone`
pub fn fw_gfx_blit_gray8_dither_tone(
    map: ?*const tone_impl.Map,
    src: ?[*]const u8,
    w: i32,
    h: i32,
    dst_x: i32,
    dst_y: i32,
) u16 {
    if (!active_state.initialized) return impl.err.not_initialized;
    const source = src orelse return impl.err.invalid_arg;
    if (w <= 0 or h <= 0) {
        return impl.err.invalid_arg;
    }

    const wu: usize = @intCast(w);
    const hu: usize = @intCast(h);
    _ = std.math.mul(usize, wu, hu) catch return impl.err.invalid_arg;
    const box = impl.blitWindow(dst_x, dst_y, w, h, clip()) orelse return impl.err.ok;
    const row_start: i32 = @intCast(@as(i64, box.y0) - @as(i64, dst_y));
    const row_end: i32 = @intCast(@as(i64, box.y1) - @as(i64, dst_y));
    const col_start: i32 = @intCast(@as(i64, box.x0) - @as(i64, dst_x));
    const col_end: i32 = @intCast(@as(i64, box.x1) - @as(i64, dst_x));
    var row: i32 = row_start;
    while (row < row_end) : (row += 1) {
        const row_base = @as(usize, @intCast(row)) * wu;
        var col: i32 = col_start;
        while (col < col_end) : (col += 1) {
            const i = row_base + @as(usize, @intCast(col));
            const x = dst_x +% col;
            const y = dst_y +% row;
            const level = dither_impl.quantiseAny(map, source[i], dither_impl.thresholdAt(x, y));
            plotPixel(x, y, dither_impl.levelToColor(level));
        }
    }
    return impl.err.ok;
}

test "pack565, bppOf, and formatOk match impl" {
    try std.testing.expectEqual(@as(u16, 0xFFFF), pack565(0x00FF_FFFF));
    try std.testing.expectEqual(@as(u16, 0), pack565(0xFF00_0000));
    try std.testing.expectEqual(impl.bppOf(impl.format.rgb565), bppOf(impl.format.rgb565));
    try std.testing.expect(formatOk(impl.format.rgb565));
    try std.testing.expect(!formatOk(0xFF));
}

test "plotPixel writes inside the clip and nowhere else" {
    var fb: [16 * 8 * 2]u8 = @splat(0);
    const saved = active_state;
    defer active_state = saved;
    active_state = .{
        .fb = &fb,
        .width = 16,
        .height = 8,
        .pitch = 16 * 2,
        .format = impl.format.rgb565,
        .bpp = 2,
        .initialized = true,
        .clip_x0 = 4,
        .clip_y0 = 2,
        .clip_x1 = 8,
        .clip_y1 = 4,
    };

    plotPixel(4, 2, 0x00FF_FFFF);
    plotPixel(3, 2, 0x00FF_FFFF);
    plotPixel(4, 1, 0x00FF_FFFF);
    plotPixel(8, 2, 0x00FF_FFFF);
    plotPixel(4, 4, 0x00FF_FFFF);

    var non_zero: usize = 0;
    var i: usize = 0;
    while (i < 16 * 8) : (i += 1) {
        if (fb[i * 2] != 0 or fb[i * 2 + 1] != 0) non_zero += 1;
    }
    try std.testing.expectEqual(@as(usize, 1), non_zero);
    const hit_off = (2 * 16 + 4) * 2;
    try std.testing.expect(fb[hit_off] != 0 or fb[hit_off + 1] != 0);
}

const abi = @This();

/// A host framebuffer big enough for a 16x8 surface at any depth.
const Surface = struct {
    bytes: [16 * 8 * 4]u8 = @splat(0),

    /// Publish this surface the way `fw_gfx_init()`
    /// does: packed rows, full-surface clip. The bind TU stays C, so these
    /// tests write the shared object rather than calling through it.
    fn bind(self: *Surface, w: u16, h: u16, fmt: u8) void {
        self.bindPitch(w, h, fmt, @as(u32, w) * @as(u32, fmt));
    }

    /// The same, with an explicit row pitch, which is what
    /// `fw_gfx_init_surface()` publishes for a padded buffer.
    fn bindPitch(self: *Surface, w: u16, h: u16, fmt: u8, pitch: u32) void {
        @memset(&self.bytes, 0);
        abi.stateMut().* = .{
            .fb = &self.bytes,
            .width = w,
            .height = h,
            .pitch = pitch,
            .format = fmt,
            .bpp = impl.bppOf(fmt),
            .initialized = true,
            .clip_x0 = 0,
            .clip_y0 = 0,
            .clip_x1 = @intCast(w),
            .clip_y1 = @intCast(h),
        };
    }

    fn at(self: *Surface, x: usize, y: usize) u32 {
        const pitch: usize = abi.stateView().pitch;
        return impl.getPixel(&self.bytes, pitch, abi.stateView().format, x, y);
    }

    fn nonZeroCount(self: *Surface) usize {
        var n: usize = 0;
        const w: usize = abi.stateView().width;
        const h: usize = abi.stateView().height;
        var y: usize = 0;
        while (y < h) : (y += 1) {
            var x: usize = 0;
            while (x < w) : (x += 1) {
                if (self.at(x, y) != 0) n += 1;
            }
        }
        return n;
    }
};

/// Put the shared binding back to its pre-init value.
fn unbind() void {
    abi.stateMut().* = .{ .format = impl.format.rgb565 };
}

/// C23 `bool` reaches the Zig exported API as its one-byte integer value.
fn cBool(value: bool) u8 {
    return @intFromBool(value);
}

test "the shared binding starts unbound in RGB565" {
    unbind();
    try std.testing.expect(!abi.stateView().initialized);
    try std.testing.expectEqual(@as(u8, impl.format.rgb565), abi.stateView().format);
    try std.testing.expect(abi.stateView().fb == null);
}

test "every entry point refuses before init" {
    unbind();
    try std.testing.expectEqual(impl.err.not_initialized, abi.fw_gfx_clear(0));
    try std.testing.expectEqual(impl.err.not_initialized, abi.fw_gfx_set_clip(0, 0, 1, 1));
    try std.testing.expectEqual(impl.err.not_initialized, abi.fw_gfx_reset_clip());
    try std.testing.expectEqual(impl.err.not_initialized, abi.fw_gfx_pixel(0, 0, 0));
    try std.testing.expectEqual(impl.err.not_initialized, abi.fw_gfx_line(0, 0, 1, 1, 0));
    try std.testing.expectEqual(impl.err.not_initialized, abi.fw_gfx_rect(0, 0, 1, 1, 0, cBool(true)));
    try std.testing.expectEqual(impl.err.not_initialized, abi.fw_gfx_circle(0, 0, 1, 0, cBool(false)));
}

test "clear fills the surface on the RGB565 fast path" {
    var s = Surface{};
    s.bind(16, 8, impl.format.rgb565);
    try std.testing.expectEqual(impl.err.ok, abi.fw_gfx_clear(0x00FF_FFFF));
    try std.testing.expectEqual(@as(usize, 16 * 8), s.nonZeroCount());
}

test "clear honours the clip on the fast path too" {
    // The RGB565 clear goes through the clipped rect fill, so a narrowed clip
    // narrows the clear: it is not a whole-surface wipe.
    var s = Surface{};
    s.bind(16, 8, impl.format.rgb565);
    try std.testing.expectEqual(impl.err.ok, abi.fw_gfx_set_clip(0, 0, 2, 2));
    try std.testing.expectEqual(impl.err.ok, abi.fw_gfx_clear(0x00FF_FFFF));
    try std.testing.expectEqual(@as(usize, 4), s.nonZeroCount());
    try std.testing.expect(s.at(0, 0) != 0);
    try std.testing.expectEqual(@as(u32, 0), s.at(2, 0));
}

test "clear on the per-pixel path honours the clip" {
    var s = Surface{};
    s.bind(16, 8, impl.format.argb8888);
    try std.testing.expectEqual(impl.err.ok, abi.fw_gfx_set_clip(1, 1, 3, 2));
    try std.testing.expectEqual(impl.err.ok, abi.fw_gfx_clear(0x0011_2233));
    try std.testing.expectEqual(@as(usize, 6), s.nonZeroCount());
    try std.testing.expectEqual(@as(u32, 0x0011_2233), s.at(1, 1));
}

test "an interleaved RGB565 fill writes both halves of every word" {
    var s = Surface{};
    s.bind(16, 8, impl.format.rgb565);
    // 0x18 >> 3 = 3 red, 0x40 >> 2 = 16 green, 0x80 >> 3 = 16 blue: halves differ.
    const color: u32 = 0x0018_4080;
    const word = impl.pack565(color);
    try std.testing.expect((word & 0xFF) != (word >> 8));
    try std.testing.expectEqual(impl.err.ok, abi.fw_gfx_clear(color));
    try std.testing.expectEqual(@as(usize, 16 * 8), s.nonZeroCount());
    try std.testing.expectEqual(impl.unpack565(word), s.at(3, 3));
}

test "set_clip clamps and reset_clip restores the full surface" {
    var s = Surface{};
    s.bind(16, 8, impl.format.rgb565);
    try std.testing.expectEqual(impl.err.ok, abi.fw_gfx_set_clip(-4, -4, 100, 100));
    try std.testing.expectEqual(@as(i32, 0), abi.stateView().clip_x0);
    try std.testing.expectEqual(@as(i32, 16), abi.stateView().clip_x1);

    try std.testing.expectEqual(impl.err.ok, abi.fw_gfx_set_clip(20, 20, 4, 4));
    try std.testing.expectEqual(@as(i32, 16), abi.stateView().clip_x0);
    try std.testing.expectEqual(@as(i32, 16), abi.stateView().clip_x1);

    try std.testing.expectEqual(impl.err.ok, abi.fw_gfx_reset_clip());
    try std.testing.expectEqual(@as(i32, 0), abi.stateView().clip_x0);
    try std.testing.expectEqual(@as(i32, 16), abi.stateView().clip_x1);
    try std.testing.expectEqual(@as(i32, 8), abi.stateView().clip_y1);
}

test "pixel is bounded by the surface, not the clip" {
    var s = Surface{};
    s.bind(16, 8, impl.format.rgb565);
    try std.testing.expectEqual(impl.err.range_check_failed, abi.fw_gfx_pixel(-1, 0, 0xFFFFFF));
    try std.testing.expectEqual(impl.err.range_check_failed, abi.fw_gfx_pixel(0, -1, 0xFFFFFF));
    try std.testing.expectEqual(impl.err.range_check_failed, abi.fw_gfx_pixel(16, 0, 0xFFFFFF));
    try std.testing.expectEqual(impl.err.range_check_failed, abi.fw_gfx_pixel(0, 8, 0xFFFFFF));

    // Inside the surface but outside the clip: accepted, and silently dropped.
    try std.testing.expectEqual(impl.err.ok, abi.fw_gfx_set_clip(0, 0, 2, 2));
    try std.testing.expectEqual(impl.err.ok, abi.fw_gfx_pixel(9, 5, 0x00FF_FFFF));
    try std.testing.expectEqual(@as(usize, 0), s.nonZeroCount());

    try std.testing.expectEqual(impl.err.ok, abi.fw_gfx_pixel(1, 1, 0x00FF_FFFF));
    try std.testing.expectEqual(@as(usize, 1), s.nonZeroCount());
}

test "a zero-extent rect is accepted and draws nothing" {
    var s = Surface{};
    s.bind(16, 8, impl.format.rgb565);
    try std.testing.expectEqual(impl.err.ok, abi.fw_gfx_rect(0, 0, 0, 4, 0xFFFFFF, cBool(true)));
    try std.testing.expectEqual(impl.err.ok, abi.fw_gfx_rect(0, 0, 4, 0, 0xFFFFFF, cBool(true)));
    try std.testing.expectEqual(impl.err.ok, abi.fw_gfx_rect(0, 0, -4, 4, 0xFFFFFF, cBool(false)));
    try std.testing.expectEqual(@as(usize, 0), s.nonZeroCount());
}

test "a filled rect covers exactly its own area on the fast path" {
    var s = Surface{};
    s.bind(16, 8, impl.format.rgb565);
    try std.testing.expectEqual(impl.err.ok, abi.fw_gfx_rect(2, 1, 4, 3, 0x00FF_FFFF, cBool(true)));
    try std.testing.expectEqual(@as(usize, 12), s.nonZeroCount());
    try std.testing.expect(s.at(2, 1) != 0);
    try std.testing.expect(s.at(5, 3) != 0);
    try std.testing.expectEqual(@as(u32, 0), s.at(6, 1));
    try std.testing.expectEqual(@as(u32, 0), s.at(2, 4));
}

test "a filled rect on the per-pixel path covers the same area" {
    var s = Surface{};
    s.bind(16, 8, impl.format.rgb888);
    try std.testing.expectEqual(impl.err.ok, abi.fw_gfx_rect(2, 1, 4, 3, 0x0011_2233, cBool(true)));
    try std.testing.expectEqual(@as(usize, 12), s.nonZeroCount());
    try std.testing.expectEqual(@as(u32, 0x0011_2233), s.at(3, 2));
}

test "a filled rect is clipped to the clip box" {
    var s = Surface{};
    s.bind(16, 8, impl.format.rgb565);
    try std.testing.expectEqual(impl.err.ok, abi.fw_gfx_set_clip(4, 2, 2, 2));
    try std.testing.expectEqual(impl.err.ok, abi.fw_gfx_rect(0, 0, 16, 8, 0x00FF_FFFF, cBool(true)));
    try std.testing.expectEqual(@as(usize, 4), s.nonZeroCount());
}

test "an outlined rect draws its border and leaves the interior alone" {
    var s = Surface{};
    s.bind(16, 8, impl.format.rgb565);
    try std.testing.expectEqual(impl.err.ok, abi.fw_gfx_rect(1, 1, 5, 4, 0x00FF_FFFF, cBool(false)));
    // Perimeter of a 5x4 box: 2*5 + 2*4 - 4 shared corners.
    try std.testing.expectEqual(@as(usize, 14), s.nonZeroCount());
    try std.testing.expect(s.at(1, 1) != 0);
    try std.testing.expect(s.at(5, 4) != 0);
    try std.testing.expectEqual(@as(u32, 0), s.at(3, 2));
}

test "a one-pixel outlined rect is a single pixel" {
    var s = Surface{};
    s.bind(16, 8, impl.format.rgb565);
    try std.testing.expectEqual(impl.err.ok, abi.fw_gfx_rect(7, 3, 1, 1, 0x00FF_FFFF, cBool(false)));
    try std.testing.expectEqual(@as(usize, 1), s.nonZeroCount());
    try std.testing.expect(s.at(7, 3) != 0);
}

test "a line walks from one endpoint to the other" {
    var s = Surface{};
    s.bind(16, 8, impl.format.rgb565);
    try std.testing.expectEqual(impl.err.ok, abi.fw_gfx_line(0, 0, 5, 0, 0x00FF_FFFF));
    try std.testing.expectEqual(@as(usize, 6), s.nonZeroCount());
    try std.testing.expect(s.at(0, 0) != 0);
    try std.testing.expect(s.at(5, 0) != 0);
}

test "a diagonal line touches both endpoints" {
    var s = Surface{};
    s.bind(16, 8, impl.format.rgb565);
    try std.testing.expectEqual(impl.err.ok, abi.fw_gfx_line(1, 1, 6, 6, 0x00FF_FFFF));
    try std.testing.expect(s.at(1, 1) != 0);
    try std.testing.expect(s.at(6, 6) != 0);
    try std.testing.expectEqual(@as(usize, 6), s.nonZeroCount());
}

test "a degenerate line is one pixel and a fully clipped line is none" {
    var s = Surface{};
    s.bind(16, 8, impl.format.rgb565);
    try std.testing.expectEqual(impl.err.ok, abi.fw_gfx_line(3, 3, 3, 3, 0x00FF_FFFF));
    try std.testing.expectEqual(@as(usize, 1), s.nonZeroCount());

    s.bind(16, 8, impl.format.rgb565);
    try std.testing.expectEqual(impl.err.ok, abi.fw_gfx_line(-8, -8, -2, -2, 0x00FF_FFFF));
    try std.testing.expectEqual(@as(usize, 0), s.nonZeroCount());
}

test "circle refuses a negative radius" {
    var s = Surface{};
    s.bind(16, 8, impl.format.rgb565);
    try std.testing.expectEqual(impl.err.invalid_arg, abi.fw_gfx_circle(8, 4, -1, 0xFFFFFF, cBool(false)));
    try std.testing.expectEqual(@as(usize, 0), s.nonZeroCount());
}

test "a zero-radius circle marks its centre only" {
    var s = Surface{};
    s.bind(16, 8, impl.format.rgb565);
    try std.testing.expectEqual(impl.err.ok, abi.fw_gfx_circle(8, 4, 0, 0x00FF_FFFF, cBool(false)));
    try std.testing.expectEqual(@as(usize, 1), s.nonZeroCount());
    try std.testing.expect(s.at(8, 4) != 0);
}

test "an outlined circle stays on its radius" {
    var s = Surface{};
    s.bind(16, 8, impl.format.rgb565);
    try std.testing.expectEqual(impl.err.ok, abi.fw_gfx_circle(8, 4, 3, 0x00FF_FFFF, cBool(false)));
    try std.testing.expect(s.at(11, 4) != 0);
    try std.testing.expect(s.at(5, 4) != 0);
    try std.testing.expect(s.at(8, 1) != 0);
    try std.testing.expectEqual(@as(u32, 0), s.at(8, 4));
}

test "a filled circle fills its centre and respects the clip" {
    var s = Surface{};
    s.bind(16, 8, impl.format.rgb565);
    try std.testing.expectEqual(impl.err.ok, abi.fw_gfx_circle(8, 4, 3, 0x00FF_FFFF, cBool(true)));
    const filled = s.nonZeroCount();
    try std.testing.expect(s.at(8, 4) != 0);
    try std.testing.expect(filled > 20);

    s.bind(16, 8, impl.format.rgb565);
    try std.testing.expectEqual(impl.err.ok, abi.fw_gfx_set_clip(8, 4, 1, 1));
    try std.testing.expectEqual(impl.err.ok, abi.fw_gfx_circle(8, 4, 3, 0x00FF_FFFF, cBool(true)));
    try std.testing.expectEqual(@as(usize, 1), s.nonZeroCount());
}

test "blit_gray8 rejects a null source and a non-positive extent" {
    var s = Surface{};
    s.bind(16, 8, impl.format.rgb565);
    try std.testing.expectEqual(impl.err.invalid_arg, abi.fw_gfx_blit_gray8(null, 1, 1, 0, 0));
    const pixels: [4]u8 = @splat(0xFF);
    try std.testing.expectEqual(impl.err.invalid_arg, abi.fw_gfx_blit_gray8(&pixels, 0, 1, 0, 0));
    try std.testing.expectEqual(impl.err.invalid_arg, abi.fw_gfx_blit_gray8(&pixels, 1, 0, 0, 0));
    try std.testing.expectEqual(impl.err.invalid_arg, abi.fw_gfx_blit_gray8(&pixels, -1, 1, 0, 0));
}

test "blit_gray8 lands gray levels on the RGB565 fast path" {
    var s = Surface{};
    s.bind(16, 8, impl.format.rgb565);
    const pixels = [_]u8{ 0xFF, 0x80, 0x40, 0x00 };
    try std.testing.expectEqual(impl.err.ok, abi.fw_gfx_blit_gray8(&pixels, 2, 2, 3, 2));
    try std.testing.expectEqual(impl.unpack565(impl.pack565(impl.grayToColor(0xFF))), s.at(3, 2));
    try std.testing.expectEqual(impl.unpack565(impl.pack565(impl.grayToColor(0x80))), s.at(4, 2));
    try std.testing.expectEqual(impl.unpack565(impl.pack565(impl.grayToColor(0x40))), s.at(3, 3));
    try std.testing.expectEqual(@as(u32, 0), s.at(4, 3));
}

test "blit_gray8 clips the fast path to the clip box" {
    var s = Surface{};
    s.bind(16, 8, impl.format.rgb565);
    try std.testing.expectEqual(impl.err.ok, abi.fw_gfx_set_clip(4, 2, 2, 2));
    const pixels: [8 * 8]u8 = @splat(0xFF);
    try std.testing.expectEqual(impl.err.ok, abi.fw_gfx_blit_gray8(&pixels, 8, 8, 0, 0));
    try std.testing.expectEqual(@as(usize, 4), s.nonZeroCount());
}

test "a fast-path blit fully outside the clip writes nothing" {
    var s = Surface{};
    s.bind(16, 8, impl.format.rgb565);
    const pixels: [4]u8 = @splat(0xFF);
    try std.testing.expectEqual(impl.err.ok, abi.fw_gfx_blit_gray8(&pixels, 2, 2, 40, 40));
    try std.testing.expectEqual(@as(usize, 0), s.nonZeroCount());
}

test "blit_gray8 takes the per-pixel path for a non-RGB565 surface" {
    var s = Surface{};
    s.bind(16, 8, impl.format.argb8888);
    const pixels = [_]u8{ 0x10, 0x20, 0x30, 0x40 };
    try std.testing.expectEqual(impl.err.ok, abi.fw_gfx_blit_gray8(&pixels, 2, 2, 1, 1));
    try std.testing.expectEqual(impl.grayToColor(0x10), s.at(1, 1));
    try std.testing.expectEqual(impl.grayToColor(0x20), s.at(2, 1));
    try std.testing.expectEqual(impl.grayToColor(0x30), s.at(1, 2));
    try std.testing.expectEqual(impl.grayToColor(0x40), s.at(2, 2));
    try std.testing.expectEqual(@as(usize, 4), s.nonZeroCount());
}

test "blit judges null before init" {
    unbind();
    try std.testing.expectEqual(impl.err.null_ptr, abi.fw_gfx_blit(null, 1, 1, 2, 0, 0));
    const src: [8]u8 = @splat(0);
    try std.testing.expectEqual(impl.err.not_initialized, abi.fw_gfx_blit(&src, 1, 1, 2, 0, 0));
}

test "blit rejects an empty source or an unknown source format" {
    var s = Surface{};
    s.bind(16, 8, impl.format.rgb565);
    const src: [8]u8 = @splat(0);
    try std.testing.expectEqual(impl.err.invalid_arg, abi.fw_gfx_blit(&src, 0, 1, 2, 0, 0));
    try std.testing.expectEqual(impl.err.invalid_arg, abi.fw_gfx_blit(&src, 1, 0, 2, 0, 0));
    try std.testing.expectEqual(impl.err.invalid_arg, abi.fw_gfx_blit(&src, 1, 1, 1, 0, 0));
}

test "blit converts an RGB888 source onto an RGB565 surface" {
    var s = Surface{};
    s.bind(16, 8, impl.format.rgb565);
    const src = [_]u8{ 0xFF, 0xFF, 0xFF, 0x00, 0x00, 0x00 };
    try std.testing.expectEqual(impl.err.ok, abi.fw_gfx_blit(&src, 2, 1, impl.format.rgb888, 4, 2));
    try std.testing.expectEqual(@as(u32, 0x00F8_FCF8), s.at(4, 2));
    try std.testing.expectEqual(@as(u32, 0), s.at(5, 2));
}

test "blit copies an ARGB8888 source onto a matching surface" {
    var s = Surface{};
    s.bind(16, 8, impl.format.argb8888);
    const src = [_]u8{ 0x33, 0x22, 0x11, 0x88 };
    try std.testing.expectEqual(
        impl.err.ok,
        abi.fw_gfx_blit(&src, 1, 1, impl.format.argb8888, 2, 2),
    );
    try std.testing.expectEqual(@as(u32, 0x8811_2233), s.at(2, 2));
}

test "blit drops source pixels that fall outside the clip" {
    var s = Surface{};
    s.bind(16, 8, impl.format.rgb565);
    try std.testing.expectEqual(impl.err.ok, abi.fw_gfx_set_clip(0, 0, 1, 1));
    const src: [4 * 4 * 2]u8 = @splat(0xFF);
    try std.testing.expectEqual(
        impl.err.ok,
        abi.fw_gfx_blit(&src, 4, 4, impl.format.rgb565, 0, 0),
    );
    try std.testing.expectEqual(@as(usize, 1), s.nonZeroCount());
}

test "the binding this archive defines is the one the C bind TU writes" {
    unbind();
    var s = Surface{};
    s.bind(16, 8, impl.format.rgb565);
    try std.testing.expect(abi.stateView().initialized);
    try std.testing.expectEqual(@as(u32, 32), abi.stateView().pitch);
    try std.testing.expectEqual(@as(u8, 2), abi.stateView().bpp);
    try std.testing.expectEqual(@as(i32, 16), abi.stateView().clip_x1);
    try std.testing.expectEqual(@as(i32, 8), abi.stateView().clip_y1);
}

test "a padded surface addresses rows through the pitch, not width * bpp" {
    var s = Surface{};
    // Eight visible RGB565 pixels per row in a buffer whose rows are 32 bytes
    // wide: the 16 padding bytes at the end of each row must stay untouched.
    s.bindPitch(8, 4, impl.format.rgb565, 32);
    try std.testing.expectEqual(impl.err.ok, abi.fw_gfx_pixel(0, 1, 0x00FF_FFFF));

    try std.testing.expectEqual(@as(u8, 0xFF), s.bytes[32]);
    try std.testing.expectEqual(@as(u8, 0xFF), s.bytes[33]);
    var i: usize = 16;
    while (i < 32) : (i += 1) {
        try std.testing.expectEqual(@as(u8, 0), s.bytes[i]);
    }
}

test "a padded surface clears only its visible pixels" {
    var s = Surface{};
    s.bindPitch(8, 4, impl.format.rgb565, 32);
    try std.testing.expectEqual(impl.err.ok, abi.fw_gfx_clear(0x00FF_FFFF));

    var row: usize = 0;
    while (row < 4) : (row += 1) {
        var i: usize = 0;
        while (i < 16) : (i += 1) {
            try std.testing.expectEqual(@as(u8, 0xFF), s.bytes[(row * 32) + i]);
        }
        while (i < 32) : (i += 1) {
            try std.testing.expectEqual(@as(u8, 0), s.bytes[(row * 32) + i]);
        }
    }
}

// Packed gray4 loupe zoom blit

/// Pack `levels` (one 0x0..0xF gray level per pixel, row-major) two per byte,
/// even flat index in the high nibble, which is the reader's native format.
fn packGray4(levels: []const u8, out: []u8) void {
    @memset(out, 0);
    for (levels, 0..) |level, flat| {
        if ((flat & 1) != 0) {
            out[flat >> 1] |= (level & 0x0F);
        } else {
            out[flat >> 1] |= (level << 4);
        }
    }
}

/// The RGB565 round trip of the gray a packed nibble expands to.
fn gray4Pixel(nibble: u8) u32 {
    const g8: u32 = @as(u32, (nibble << 4) | nibble);
    return impl.unpack565(impl.pack565(impl.grayToColor(g8)));
}

test "blit_gray4_zoom refuses before init" {
    unbind();
    const pixels = [_]u8{0xFF};
    try std.testing.expectEqual(
        impl.err.not_initialized,
        abi.fw_gfx_blit_gray4_zoom(&pixels, 2, 1, 0, 0, 2, 1, 1, 0, 0),
    );
}

test "blit_gray4_zoom rejects a null source, a dead zoom and an empty image" {
    var s = Surface{};
    s.bind(16, 8, impl.format.rgb565);
    const pixels = [_]u8{0xFF};

    try std.testing.expectEqual(
        impl.err.invalid_arg,
        abi.fw_gfx_blit_gray4_zoom(null, 2, 1, 0, 0, 2, 1, 1, 0, 0),
    );
    try std.testing.expectEqual(
        impl.err.invalid_arg,
        abi.fw_gfx_blit_gray4_zoom(&pixels, 2, 1, 0, 0, 2, 1, 0, 0, 0),
    );
    try std.testing.expectEqual(
        impl.err.invalid_arg,
        abi.fw_gfx_blit_gray4_zoom(&pixels, 2, 1, 0, 0, 2, 1, -1, 0, 0),
    );
    try std.testing.expectEqual(
        impl.err.invalid_arg,
        abi.fw_gfx_blit_gray4_zoom(&pixels, 0, 1, 0, 0, 2, 1, 1, 0, 0),
    );
    try std.testing.expectEqual(
        impl.err.invalid_arg,
        abi.fw_gfx_blit_gray4_zoom(&pixels, 2, 0, 0, 0, 2, 1, 1, 0, 0),
    );
    try std.testing.expectEqual(@as(usize, 0), s.nonZeroCount());
}

test "blit_gray4_zoom checks init before the arguments" {
    unbind();
    try std.testing.expectEqual(
        impl.err.not_initialized,
        abi.fw_gfx_blit_gray4_zoom(null, 0, 0, 0, 0, 0, 0, 0, 0, 0),
    );
}

test "blit_gray4_zoom at 1:1 reproduces every level as a gray pixel" {
    var s = Surface{};
    s.bind(16, 8, impl.format.rgb565);

    const levels = [_]u8{ 0x0, 0x5, 0xA, 0xF };
    var pixels: [2]u8 = @splat(0);
    packGray4(&levels, &pixels);

    try std.testing.expectEqual(
        impl.err.ok,
        abi.fw_gfx_blit_gray4_zoom(&pixels, 4, 1, 0, 0, 4, 1, 1, 0, 0),
    );
    try std.testing.expectEqual(gray4Pixel(0x0), s.at(0, 0));
    try std.testing.expectEqual(gray4Pixel(0x5), s.at(1, 0));
    try std.testing.expectEqual(gray4Pixel(0xA), s.at(2, 0));
    try std.testing.expectEqual(gray4Pixel(0xF), s.at(3, 0));
    // Level 0 is black, so only three pixels are non-zero.
    try std.testing.expectEqual(@as(usize, 3), s.nonZeroCount());
}

test "blit_gray4_zoom magnifies one source pixel into a zoom-square block" {
    var s = Surface{};
    s.bind(16, 8, impl.format.rgb565);

    const levels = [_]u8{ 0xF, 0x0 };
    var pixels: [1]u8 = @splat(0);
    packGray4(&levels, &pixels);

    try std.testing.expectEqual(
        impl.err.ok,
        abi.fw_gfx_blit_gray4_zoom(&pixels, 2, 1, 0, 0, 1, 1, 3, 1, 2),
    );

    try std.testing.expectEqual(@as(usize, 9), s.nonZeroCount());
    try std.testing.expectEqual(gray4Pixel(0xF), s.at(1, 2));
    try std.testing.expectEqual(gray4Pixel(0xF), s.at(3, 4));
    try std.testing.expectEqual(@as(u32, 0), s.at(0, 2));
    try std.testing.expectEqual(@as(u32, 0), s.at(4, 2));
    try std.testing.expectEqual(@as(u32, 0), s.at(1, 1));
    try std.testing.expectEqual(@as(u32, 0), s.at(1, 5));
}

test "blit_gray4_zoom places a sub-rectangle at dst plus offset times zoom" {
    var s = Surface{};
    s.bind(16, 8, impl.format.rgb565);

    // 4x2 image, all white except the pixel at (2, 1), which is black.
    var levels: [8]u8 = @splat(0xF);
    levels[(1 * 4) + 2] = 0x0;
    var pixels: [4]u8 = @splat(0);
    packGray4(&levels, &pixels);

    // Sample the 2x1 window at (2, 1) at zoom 2, landing its first column at
    // dst_x + (2 - 2) * 2 == 0.
    try std.testing.expectEqual(
        impl.err.ok,
        abi.fw_gfx_blit_gray4_zoom(&pixels, 4, 2, 2, 1, 2, 1, 2, 0, 0),
    );

    try std.testing.expectEqual(@as(u32, 0), s.at(0, 0));
    try std.testing.expectEqual(@as(u32, 0), s.at(1, 1));
    try std.testing.expectEqual(gray4Pixel(0xF), s.at(2, 0));
    try std.testing.expectEqual(gray4Pixel(0xF), s.at(3, 1));
    // One 2x2 block of white, the other block black.
    try std.testing.expectEqual(@as(usize, 4), s.nonZeroCount());
}

test "blit_gray4_zoom draws only the in-image part of an off-image window" {
    var s = Surface{};
    s.bind(16, 8, impl.format.rgb565);

    const levels = [_]u8{ 0xF, 0xF, 0xF, 0xF };
    var pixels: [2]u8 = @splat(0);
    packGray4(&levels, &pixels);

    // Ask for four columns of a two-column image, starting one column left.
    try std.testing.expectEqual(
        impl.err.ok,
        abi.fw_gfx_blit_gray4_zoom(&pixels, 2, 2, -1, 0, 4, 2, 1, 1, 0),
    );

    // Source column 0 keeps its natural dst + (0 - (-1)) * 1 == 2 position.
    try std.testing.expectEqual(gray4Pixel(0xF), s.at(2, 0));
    try std.testing.expectEqual(gray4Pixel(0xF), s.at(3, 1));
    try std.testing.expectEqual(@as(u32, 0), s.at(1, 0));
    try std.testing.expectEqual(@as(u32, 0), s.at(4, 0));
    try std.testing.expectEqual(@as(usize, 4), s.nonZeroCount());
}

test "blit_gray4_zoom with a collapsed window draws nothing and still reports ok" {
    var s = Surface{};
    s.bind(16, 8, impl.format.rgb565);

    const levels = [_]u8{ 0xF, 0xF };
    var pixels: [1]u8 = @splat(0);
    packGray4(&levels, &pixels);

    try std.testing.expectEqual(
        impl.err.ok,
        abi.fw_gfx_blit_gray4_zoom(&pixels, 2, 1, 0, 0, 0, 1, 2, 0, 0),
    );
    try std.testing.expectEqual(
        impl.err.ok,
        abi.fw_gfx_blit_gray4_zoom(&pixels, 2, 1, 9, 9, 2, 2, 2, 0, 0),
    );
    try std.testing.expectEqual(@as(usize, 0), s.nonZeroCount());
}

test "blit_gray4_zoom is clipped like every other draw" {
    var s = Surface{};
    s.bind(16, 8, impl.format.rgb565);
    try std.testing.expectEqual(impl.err.ok, abi.fw_gfx_set_clip(0, 0, 2, 2));

    const levels = [_]u8{0xF};
    var pixels: [1]u8 = @splat(0);
    packGray4(&levels, &pixels);

    // A 4x4 magnified block against a 2x2 clip leaves four pixels.
    try std.testing.expectEqual(
        impl.err.ok,
        abi.fw_gfx_blit_gray4_zoom(&pixels, 1, 1, 0, 0, 1, 1, 4, 0, 0),
    );
    try std.testing.expectEqual(@as(usize, 4), s.nonZeroCount());
    try std.testing.expectEqual(gray4Pixel(0xF), s.at(0, 0));
    try std.testing.expectEqual(gray4Pixel(0xF), s.at(1, 1));
    try std.testing.expectEqual(@as(u32, 0), s.at(2, 0));
    try std.testing.expectEqual(@as(u32, 0), s.at(0, 2));
}

test "blit_gray4_zoom honours the surface pitch on a padded framebuffer" {
    var s = Surface{};
    s.bindPitch(4, 4, impl.format.rgb565, 16 * 2);

    const levels = [_]u8{ 0xF, 0xF };
    var pixels: [1]u8 = @splat(0);
    packGray4(&levels, &pixels);

    try std.testing.expectEqual(
        impl.err.ok,
        abi.fw_gfx_blit_gray4_zoom(&pixels, 2, 1, 0, 0, 2, 1, 2, 0, 0),
    );

    try std.testing.expectEqual(gray4Pixel(0xF), s.at(0, 0));
    try std.testing.expectEqual(gray4Pixel(0xF), s.at(3, 1));
    // Row 1 begins a whole pitch in, so the bytes just past the visible
    // width of row 0 stay clear.
    try std.testing.expectEqual(@as(u8, 0), s.bytes[(4 * 2)]);
    try std.testing.expectEqual(@as(u8, 0), s.bytes[(4 * 2) + 1]);
}

test "blit_gray4_zoom takes the per-pixel path on a non-RGB565 surface" {
    var s = Surface{};
    s.bind(16, 8, impl.format.argb8888);

    const levels = [_]u8{ 0x3, 0xC };
    var pixels: [1]u8 = @splat(0);
    packGray4(&levels, &pixels);

    try std.testing.expectEqual(
        impl.err.ok,
        abi.fw_gfx_blit_gray4_zoom(&pixels, 2, 1, 0, 0, 2, 1, 1, 0, 0),
    );
    try std.testing.expectEqual(impl.grayToColor(0x33), s.at(0, 0));
    try std.testing.expectEqual(impl.grayToColor(0xCC), s.at(1, 0));
}

// Opt-in hardware-acceleration hook (fw_gfx_set_accel)

const AccelSpy = struct {
    fills: u32 = 0,
    gray_blits: u32 = 0,
    blits: u32 = 0,
    fail_next: bool = false,
};

fn spyFill(ctx: ?*anyopaque, _: i32, _: i32, _: u16, _: u16, _: u32) u16 {
    const spy: *AccelSpy = @ptrCast(@alignCast(ctx.?));
    spy.fills += 1;
    return if (spy.fail_next) impl.err.invalid_arg else impl.err.ok;
}

fn spyBlitGray8(ctx: ?*anyopaque, _: [*]const u8, _: u16, _: u16, _: i32, _: i32, _: i32, _: i32, _: i32, _: i32) u16 {
    const spy: *AccelSpy = @ptrCast(@alignCast(ctx.?));
    spy.gray_blits += 1;
    return if (spy.fail_next) impl.err.invalid_arg else impl.err.ok;
}

fn spyBlit(ctx: ?*anyopaque, _: *const anyopaque, _: u16, _: u16, _: u8, _: i32, _: i32, _: i32, _: i32, _: i32, _: i32) u16 {
    const spy: *AccelSpy = @ptrCast(@alignCast(ctx.?));
    spy.blits += 1;
    return if (spy.fail_next) impl.err.invalid_arg else impl.err.ok;
}

test "fw_gfx_set_accel refuses before init and dispatches RGB565 fills and blits" {
    unbind();
    var spy = AccelSpy{};
    const hooks = abi.Accel{
        .fill_rect = spyFill,
        .blit_gray8 = spyBlitGray8,
        .blit = spyBlit,
        .ctx = &spy,
    };
    try std.testing.expectEqual(impl.err.not_initialized, abi.fw_gfx_set_accel(&hooks));

    var s = Surface{};
    s.bind(16, 8, impl.format.rgb565);
    try std.testing.expectEqual(impl.err.ok, abi.fw_gfx_set_accel(&hooks));

    try std.testing.expectEqual(impl.err.ok, abi.fw_gfx_clear(0x00FF_FFFF));
    try std.testing.expectEqual(impl.err.ok, abi.fw_gfx_rect(0, 0, 4, 4, 0x0011_2233, cBool(true)));
    try std.testing.expectEqual(impl.err.ok, abi.fw_gfx_line(0, 2, 7, 2, 0x00AA_AAAA));
    try std.testing.expectEqual(impl.err.ok, abi.fw_gfx_line(3, 0, 3, 5, 0x00AA_AAAA));
    try std.testing.expectEqual(@as(u32, 4), spy.fills);

    const g = [_]u8{ 0x80, 0x90 };
    try std.testing.expectEqual(impl.err.ok, abi.fw_gfx_blit_gray8(&g, 2, 1, 0, 0));
    try std.testing.expectEqual(@as(u32, 1), spy.gray_blits);

    const rgb = [_]u8{ 0xFF, 0x00, 0x00 };
    try std.testing.expectEqual(impl.err.ok, abi.fw_gfx_blit(&rgb, 1, 1, impl.format.rgb888, 1, 1));
    try std.testing.expectEqual(@as(u32, 1), spy.blits);

    // Non-ok callback return transparently falls back to software pixels.
    spy.fail_next = true;
    try std.testing.expectEqual(impl.err.ok, abi.fw_gfx_clear(0x00FF_FFFF));
    try std.testing.expectEqual(@as(u32, 5), spy.fills);
    try std.testing.expectEqual(@as(usize, 16 * 8), s.nonZeroCount());

    // Detaching or deinitializing clears hooks cleanly.
    spy.fail_next = false;
    try std.testing.expectEqual(impl.err.ok, abi.fw_gfx_set_accel(null));
    try std.testing.expectEqual(impl.err.ok, abi.fw_gfx_clear(0));
    try std.testing.expectEqual(@as(u32, 5), spy.fills);
    try std.testing.expectEqual(impl.err.ok, abi.fw_gfx_deinit());
}

test "blit_gray4_zoom reads the odd nibble of the last byte of an odd-width row" {
    var s = Surface{};
    s.bind(16, 8, impl.format.rgb565);

    // 3x2 image: flat indices 0..5 span three bytes, and index 5 (the last
    // pixel) is the low nibble of the last one.
    const levels = [_]u8{ 0x1, 0x2, 0x3, 0x4, 0x5, 0xF };
    var pixels: [3]u8 = @splat(0);
    packGray4(&levels, &pixels);

    try std.testing.expectEqual(
        impl.err.ok,
        abi.fw_gfx_blit_gray4_zoom(&pixels, 3, 2, 2, 1, 1, 1, 1, 0, 0),
    );
    try std.testing.expectEqual(gray4Pixel(0xF), s.at(0, 0));
    try std.testing.expectEqual(@as(usize, 1), s.nonZeroCount());
}

/// An 8x8 test_face whose slot 0 is solid, slot 1 blank, slot 2 a single top-left
/// pixel. Codepoints 'A'..'C' map onto those three slots.
const face_glyphs = [_]u8{
    0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF,
    0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
    0x80, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
};

const test_face = impl.Font{
    .glyph_data = &face_glyphs,
    .glyph_width = 8,
    .glyph_height = 8,
    .bytes_per_glyph = 8,
    .first_codepoint = 'A',
    .last_codepoint = 'C',
};

test "text_out judges its pointers before the binding" {
    abi.stateMut().* = .{};
    try std.testing.expectEqual(impl.err.null_ptr, abi.fw_gfx_text_out(0, 0, null, &test_face, 1, 0));
    try std.testing.expectEqual(impl.err.null_ptr, abi.fw_gfx_text_out(0, 0, "A", null, 1, 0));
    try std.testing.expectEqual(
        impl.err.not_initialized,
        abi.fw_gfx_text_out(0, 0, "A", &test_face, 1, 0),
    );
}

test "text_size measures a string with no binding at all" {
    abi.stateMut().* = .{};
    var w: u32 = 0;
    var h: u32 = 0;
    try std.testing.expectEqual(impl.err.ok, abi.fw_gfx_text_size("ABC", &test_face, &w, &h));
    try std.testing.expectEqual(@as(u32, 24), w);
    try std.testing.expectEqual(@as(u32, 8), h);
}

test "text_size refuses any null argument" {
    var w: u32 = 0;
    var h: u32 = 0;
    try std.testing.expectEqual(impl.err.null_ptr, abi.fw_gfx_text_size(null, &test_face, &w, &h));
    try std.testing.expectEqual(impl.err.null_ptr, abi.fw_gfx_text_size("A", null, &w, &h));
    try std.testing.expectEqual(impl.err.null_ptr, abi.fw_gfx_text_size("A", &test_face, null, &h));
    try std.testing.expectEqual(impl.err.null_ptr, abi.fw_gfx_text_size("A", &test_face, &w, null));
}

test "a solid glyph paints fg across its whole cell in RGB565" {
    var s = Surface{};
    s.bind(16, 8, impl.format.rgb565);

    try std.testing.expectEqual(impl.err.ok, abi.fw_gfx_text_out(0, 0, "A", &test_face, 0xFFFFFF, 0));
    try std.testing.expectEqual(@as(usize, 64), s.nonZeroCount());
    try std.testing.expectEqual(impl.unpack565(impl.pack565(0xFFFFFF)), s.at(0, 0));
    try std.testing.expectEqual(impl.unpack565(impl.pack565(0xFFFFFF)), s.at(7, 7));
}

test "a blank glyph paints bg across its whole cell" {
    var s = Surface{};
    s.bind(16, 8, impl.format.rgb565);

    try std.testing.expectEqual(impl.err.ok, abi.fw_gfx_text_out(0, 0, "B", &test_face, 0xFFFFFF, 0xFF0000));
    try std.testing.expectEqual(impl.unpack565(impl.pack565(0xFF0000)), s.at(0, 0));
    try std.testing.expectEqual(impl.unpack565(impl.pack565(0xFF0000)), s.at(7, 7));
    // The cell is painted, the rest of the row is not.
    try std.testing.expectEqual(@as(u32, 0), s.at(8, 0));
}

test "a codepoint outside the test_face renders as the first slot" {
    var s = Surface{};
    s.bind(16, 8, impl.format.rgb565);

    try std.testing.expectEqual(impl.err.ok, abi.fw_gfx_text_out(0, 0, "z", &test_face, 0xFFFFFF, 0));
    // Slot 0 is the solid glyph, so the whole cell is foreground.
    try std.testing.expectEqual(@as(usize, 64), s.nonZeroCount());
}

test "each character advances the pen one cell width" {
    var s = Surface{};
    s.bind(16, 8, impl.format.rgb565);

    // "BA": blank cell first, solid cell second.
    try std.testing.expectEqual(impl.err.ok, abi.fw_gfx_text_out(0, 0, "BA", &test_face, 0xFFFFFF, 0));
    try std.testing.expectEqual(@as(u32, 0), s.at(0, 0));
    try std.testing.expectEqual(impl.unpack565(impl.pack565(0xFFFFFF)), s.at(8, 0));
    try std.testing.expectEqual(impl.unpack565(impl.pack565(0xFFFFFF)), s.at(15, 7));
}

test "the clip box confines a glyph cell" {
    var s = Surface{};
    s.bind(16, 8, impl.format.rgb565);
    try std.testing.expectEqual(impl.err.ok, abi.fw_gfx_set_clip(2, 2, 4, 4));

    try std.testing.expectEqual(impl.err.ok, abi.fw_gfx_text_out(0, 0, "A", &test_face, 0xFFFFFF, 0));
    try std.testing.expectEqual(@as(usize, 16), s.nonZeroCount());
    try std.testing.expectEqual(@as(u32, 0), s.at(1, 1));
    try std.testing.expectEqual(impl.unpack565(impl.pack565(0xFFFFFF)), s.at(2, 2));
    try std.testing.expectEqual(impl.unpack565(impl.pack565(0xFFFFFF)), s.at(5, 5));
}

test "a glyph fully outside the clip draws nothing" {
    var s = Surface{};
    s.bind(16, 8, impl.format.rgb565);
    try std.testing.expectEqual(impl.err.ok, abi.fw_gfx_set_clip(0, 0, 4, 4));

    try std.testing.expectEqual(impl.err.ok, abi.fw_gfx_text_out(8, 0, "A", &test_face, 0xFFFFFF, 0));
    try std.testing.expectEqual(@as(usize, 0), s.nonZeroCount());
}

test "an empty string leaves the surface alone" {
    var s = Surface{};
    s.bind(16, 8, impl.format.rgb565);

    try std.testing.expectEqual(impl.err.ok, abi.fw_gfx_text_out(0, 0, "", &test_face, 0xFFFFFF, 0xFF00));
    try std.testing.expectEqual(@as(usize, 0), s.nonZeroCount());
}

test "a glyph reaches a non-RGB565 surface through the shared plotter" {
    var s = Surface{};
    s.bind(16, 8, impl.format.rgb888);

    try std.testing.expectEqual(impl.err.ok, abi.fw_gfx_text_out(0, 0, "C", &test_face, 0xFFFFFF, 0));
    // Slot 2 is one top-left pixel.
    try std.testing.expectEqual(@as(usize, 1), s.nonZeroCount());
    try std.testing.expect(s.at(0, 0) != 0);
}

test "a test_face with no glyph table draws nothing and still succeeds" {
    var s = Surface{};
    s.bind(16, 8, impl.format.rgb565);

    const empty = impl.Font{
        .glyph_data = null,
        .glyph_width = 8,
        .glyph_height = 8,
        .bytes_per_glyph = 8,
        .first_codepoint = 'A',
        .last_codepoint = 'C',
    };
    try std.testing.expectEqual(impl.err.ok, abi.fw_gfx_text_out(0, 0, "A", &empty, 0xFFFFFF, 0));
    try std.testing.expectEqual(@as(usize, 0), s.nonZeroCount());
}
