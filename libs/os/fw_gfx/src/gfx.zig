//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! exported API for the `fw_gfx` software rasteriser: the lifecycle, the
//! drawing entry points, the glyph/text stack and the per-panel tone curve
//! alike. Defines the one module-wide framebuffer binding `g_gfx_text_state`,
//! exports the four promoted helpers `priv_gfx_text_pack_565`,
//! `priv_gfx_text_plot`, `priv_gfx_bpp` and `priv_gfx_format_ok` that
//! `src/fw_gfx_internal.h` declares, exports the fifteen entry points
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

/// `g_gfx_text_state` -- the single shared framebuffer binding. The C
/// definition initialised only `.format`, so RGB565 is the pre-init format.
pub export var g_gfx_text_state: impl.State = .{ .format = impl.format.rgb565 };

/// Optional hardware-acceleration callback signatures mirroring `fw_gfx_accel_t`.
pub const AccelFillRectFn = *const fn (?*anyopaque, i32, i32, u16, u16, u32) callconv(.c) u16;
pub const AccelBlitGray8Fn = *const fn (?*anyopaque, [*]const u8, u16, u16, i32, i32, i32, i32, i32, i32) callconv(.c) u16;
pub const AccelBlitFn = *const fn (?*anyopaque, *const anyopaque, u16, u16, u8, i32, i32, i32, i32, i32, i32) callconv(.c) u16;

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

var s_accel: Accel = .{};

/// The active clip box as a value.
fn clip() impl.Box {
    return .{
        .x0 = g_gfx_text_state.clip_x0,
        .y0 = g_gfx_text_state.clip_y0,
        .x1 = g_gfx_text_state.clip_x1,
        .y1 = g_gfx_text_state.clip_y1,
    };
}

/// Row stride of the bound framebuffer, in bytes. Since RA8FW-304 the binding
/// carries its own pitch, so a padded surface addresses rows correctly and a
/// packed one is bit-for-bit what `width * bpp` gave before.
fn stride() usize {
    return @as(usize, g_gfx_text_state.pitch);
}

/// `priv_gfx_text_pack_565`
fn priv_gfx_text_pack_565(color: u32) callconv(.c) u16 {
    return impl.pack565(color);
}

/// `priv_gfx_bpp`
fn priv_gfx_bpp(fmt: u8) callconv(.c) u8 {
    return impl.bppOf(fmt);
}

/// `priv_gfx_format_ok`. Declared `bool` in the header, so the byte the C
/// reads is 0 or 1; `bool` itself is not a boundary type this repo allows.
fn priv_gfx_format_ok(fmt: u8) callconv(.c) u8 {
    return @intFromBool(impl.formatOk(fmt));
}

/// `priv_gfx_text_plot`
fn priv_gfx_text_plot(x: i32, y: i32, color: u32) callconv(.c) void {
    if (!impl.plotInClip(x, y, clip())) return;
    const fb = g_gfx_text_state.fb orelse return;
    impl.putPixel(
        fb,
        stride(),
        g_gfx_text_state.format,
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
    if (s_accel.fill_rect) |hw_fill| {
        const bw: i32 = box.x1 - box.x0;
        const bh: i32 = box.y1 - box.y0;
        if (bw <= std.math.maxInt(u16) and bh <= std.math.maxInt(u16)) {
            if (hw_fill(s_accel.ctx, box.x0, box.y0, @intCast(bw), @intCast(bh), color) == impl.err.ok) {
                return;
            }
        }
    }
    const fb = g_gfx_text_state.fb orelse return;

    const v = impl.pack565(color);
    const lo: u8 = @intCast(v & 0xFF);
    const hi: u8 = @intCast((v >> 8) & 0xFF);
    const bpp: usize = g_gfx_text_state.bpp;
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
    if (g_gfx_text_state.format == impl.format.rgb565) {
        fillRect565(x, y, w, h, color);
        return;
    }
    const box = impl.fillSpan(x, y, w, h, clip()) orelse return;
    var row = box.y0;
    while (row < box.y1) : (row += 1) {
        var col = box.x0;
        while (col < box.x1) : (col += 1) {
            priv_gfx_text_plot(col, row, color);
        }
    }
}

/// `internal_rect_outline`
fn rectOutline(x: i32, y: i32, w: i32, h: i32, color: u32) void {
    const c = clip();
    if (impl.fillSpan(x, y, w, 1, c)) |top| {
        var col = top.x0;
        while (col < top.x1) : (col += 1) priv_gfx_text_plot(col, top.y0, color);
    }
    const bot_y = @as(i64, y) + @as(i64, h) - 1;
    if (bot_y >= c.y0 and bot_y < c.y1) {
        if (impl.fillSpan(x, @intCast(bot_y), w, 1, c)) |bot| {
            var col = bot.x0;
            while (col < bot.x1) : (col += 1) priv_gfx_text_plot(col, bot.y0, color);
        }
    }
    if (impl.fillSpan(x, y, 1, h, c)) |left| {
        var row = left.y0;
        while (row < left.y1) : (row += 1) priv_gfx_text_plot(left.x0, row, color);
    }
    const right_x = @as(i64, x) + @as(i64, w) - 1;
    if (right_x >= c.x0 and right_x < c.x1) {
        if (impl.fillSpan(@intCast(right_x), y, 1, h, c)) |right| {
            var row = right.y0;
            while (row < right.y1) : (row += 1) priv_gfx_text_plot(right.x0, row, color);
        }
    }
}

/// `fw_gfx_init` -- the positional bind form. No stride parameter, so the
/// buffer is densely packed by definition and the pitch is one packed row.
pub export fn fw_gfx_init(
    fb: ?*anyopaque,
    width: u16,
    height: u16,
    fmt: u8,
) callconv(.c) u16 {
    const base = fb orelse return impl.err.null_ptr;
    const status = bind_impl.checkDims(width, height, fmt);
    if (status != impl.err.ok) return status;
    s_accel = .{};
    g_gfx_text_state = bind_impl.bound(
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
pub export fn fw_gfx_init_surface(s: ?*const bind_impl.Surface) callconv(.c) u16 {
    const surface = s orelse return impl.err.null_ptr;
    const pixels = surface.pixels orelse return impl.err.null_ptr;
    const status = bind_impl.checkSurface(surface.*);
    if (status != impl.err.ok) return status;
    s_accel = .{};
    g_gfx_text_state = bind_impl.bound(
        @ptrCast(pixels),
        surface.w,
        surface.h,
        surface.fmt,
        surface.stride_bytes,
    );
    return impl.err.ok;
}

/// `fw_gfx_deinit`
pub export fn fw_gfx_deinit() callconv(.c) u16 {
    if (!g_gfx_text_state.initialized) return impl.err.not_initialized;
    s_accel = .{};
    g_gfx_text_state = bind_impl.released(g_gfx_text_state);
    return impl.err.ok;
}

/// `fw_gfx_set_accel`
pub export fn fw_gfx_set_accel(accel: ?*const Accel) callconv(.c) u16 {
    if (!g_gfx_text_state.initialized) return impl.err.not_initialized;
    if (accel) |a| {
        s_accel = a.*;
    } else {
        s_accel = .{};
    }
    return impl.err.ok;
}

/// `fw_gfx_clear`
pub export fn fw_gfx_clear(color: u32) callconv(.c) u16 {
    if (!g_gfx_text_state.initialized) return impl.err.not_initialized;

    if (g_gfx_text_state.format == impl.format.rgb565) {
        fillRect565(0, 0, @intCast(g_gfx_text_state.width), @intCast(g_gfx_text_state.height), color);
        return impl.err.ok;
    }

    const fb = g_gfx_text_state.fb orelse return impl.err.ok;
    const row_bytes = stride();
    var y = g_gfx_text_state.clip_y0;
    while (y < g_gfx_text_state.clip_y1) : (y += 1) {
        var x = g_gfx_text_state.clip_x0;
        while (x < g_gfx_text_state.clip_x1) : (x += 1) {
            impl.putPixel(
                fb,
                row_bytes,
                g_gfx_text_state.format,
                @intCast(x),
                @intCast(y),
                color,
            );
        }
    }
    return impl.err.ok;
}

/// `fw_gfx_set_clip`
pub export fn fw_gfx_set_clip(x: i32, y: i32, w: i32, h: i32) callconv(.c) u16 {
    if (!g_gfx_text_state.initialized) return impl.err.not_initialized;

    const box = impl.clampClip(
        x,
        y,
        w,
        h,
        @intCast(g_gfx_text_state.width),
        @intCast(g_gfx_text_state.height),
    );
    g_gfx_text_state.clip_x0 = box.x0;
    g_gfx_text_state.clip_y0 = box.y0;
    g_gfx_text_state.clip_x1 = box.x1;
    g_gfx_text_state.clip_y1 = box.y1;
    return impl.err.ok;
}

/// `fw_gfx_reset_clip`
pub export fn fw_gfx_reset_clip() callconv(.c) u16 {
    if (!g_gfx_text_state.initialized) return impl.err.not_initialized;
    g_gfx_text_state.clip_x0 = 0;
    g_gfx_text_state.clip_y0 = 0;
    g_gfx_text_state.clip_x1 = @intCast(g_gfx_text_state.width);
    g_gfx_text_state.clip_y1 = @intCast(g_gfx_text_state.height);
    return impl.err.ok;
}

/// `fw_gfx_pixel`
pub export fn fw_gfx_pixel(x: i32, y: i32, color: u32) callconv(.c) u16 {
    if (!g_gfx_text_state.initialized) return impl.err.not_initialized;
    if (!impl.pixelInBounds(x, y, g_gfx_text_state.width, g_gfx_text_state.height)) {
        return impl.err.range_check_failed;
    }
    priv_gfx_text_plot(x, y, color);
    return impl.err.ok;
}

/// `internal_blit_gray8_565`
fn blitGray8Fast(src: []const u8, w: i32, dst_x: i32, dst_y: i32, box: impl.Box) void {
    const fb = g_gfx_text_state.fb orelse return;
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
            priv_gfx_text_plot(dx +% x, dy +% y, impl.grayToColor(sample));
        }
    }
}

/// `fw_gfx_blit_gray8`
pub export fn fw_gfx_blit_gray8(
    src: ?[*]const u8,
    w: i32,
    h: i32,
    dst_x: i32,
    dst_y: i32,
) callconv(.c) u16 {
    if (!g_gfx_text_state.initialized) return impl.err.not_initialized;
    if (!impl.blitGray8ArgsOk(src != null, w, h)) return impl.err.invalid_arg;
    const pixels = src.?;

    const src_slice = pixels[0 .. @as(usize, @intCast(w)) * @as(usize, @intCast(h))];
    if (g_gfx_text_state.format != impl.format.rgb565) {
        blitGray8Slow(src_slice, w, h, dst_x, dst_y);
        return impl.err.ok;
    }

    if (impl.blitWindow(dst_x, dst_y, w, h, clip())) |box| {
        if (s_accel.blit_gray8) |hw_blit| {
            if (w <= std.math.maxInt(u16) and h <= std.math.maxInt(u16)) {
                const c = clip();
                if (hw_blit(s_accel.ctx, pixels, @intCast(w), @intCast(h), dst_x, dst_y, c.x0, c.y0, c.x1, c.y1) == impl.err.ok) {
                    return impl.err.ok;
                }
            }
        }
        blitGray8Fast(src_slice, w, dst_x, dst_y, box);
    }
    return impl.err.ok;
}

/// `fw_gfx_line`
pub export fn fw_gfx_line(x0: i32, y0: i32, x1: i32, y1: i32, color: u32) callconv(.c) u16 {
    if (!g_gfx_text_state.initialized) return impl.err.not_initialized;

    if (g_gfx_text_state.format == impl.format.rgb565 and s_accel.fill_rect != null) {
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
        priv_gfx_text_plot(walk.x, walk.y, color);
        if ((walk.x == x1) and (walk.y == y1)) break;
        walk = impl.lineStep(walk);
    }
    return impl.err.ok;
}

/// `fw_gfx_rect`; C23 `bool` arrives as its one-byte `_Bool` ABI value.
pub export fn fw_gfx_rect(
    x: i32,
    y: i32,
    w: i32,
    h: i32,
    color: u32,
    filled: u8,
) callconv(.c) u16 {
    if (!g_gfx_text_state.initialized) return impl.err.not_initialized;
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
    priv_gfx_text_plot(cx +% x, cy +% y, color);
    priv_gfx_text_plot(cx -% x, cy +% y, color);
    priv_gfx_text_plot(cx +% x, cy -% y, color);
    priv_gfx_text_plot(cx -% x, cy -% y, color);
    priv_gfx_text_plot(cx +% y, cy +% x, color);
    priv_gfx_text_plot(cx -% y, cy +% x, color);
    priv_gfx_text_plot(cx +% y, cy -% x, color);
    priv_gfx_text_plot(cx -% y, cy -% x, color);
}

/// `internal_circle_filled_step`: the two mirrored spans. The counters are
/// widened to 64-bit so a degenerate radius cannot wrap the loop itself,
/// while the plotted coordinates keep the C's 32-bit arithmetic.
fn circleFilledStep(cx: i32, cy: i32, x: i32, y: i32, color: u32) void {
    var col: i64 = -@as(i64, x);
    while (col <= @as(i64, x)) : (col += 1) {
        const c: i32 = @truncate(col);
        priv_gfx_text_plot(cx +% c, cy +% y, color);
        priv_gfx_text_plot(cx +% c, cy -% y, color);
    }
    col = -@as(i64, y);
    while (col <= @as(i64, y)) : (col += 1) {
        const c: i32 = @truncate(col);
        priv_gfx_text_plot(cx +% c, cy +% x, color);
        priv_gfx_text_plot(cx +% c, cy -% x, color);
    }
}

/// `fw_gfx_circle`; C23 `bool` arrives as its one-byte `_Bool` ABI value.
pub export fn fw_gfx_circle(
    cx: i32,
    cy: i32,
    r: i32,
    color: u32,
    filled: u8,
) callconv(.c) u16 {
    if (!g_gfx_text_state.initialized) return impl.err.not_initialized;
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
pub export fn fw_gfx_blit(
    src_buf: ?*const anyopaque,
    src_w: u16,
    src_h: u16,
    src_format: u8,
    dst_x: i32,
    dst_y: i32,
) callconv(.c) u16 {
    if (src_buf == null) return impl.err.null_ptr;
    if (!g_gfx_text_state.initialized) return impl.err.not_initialized;
    if (!impl.blitArgsOk(src_w, src_h, src_format)) return impl.err.invalid_arg;

    if (g_gfx_text_state.format == impl.format.rgb565) {
        if (s_accel.blit) |hw_blit| {
            const c = clip();
            if (hw_blit(s_accel.ctx, src_buf.?, src_w, src_h, src_format, dst_x, dst_y, c.x0, c.y0, c.x1, c.y1) == impl.err.ok) {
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
            priv_gfx_text_plot(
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
            priv_gfx_text_plot(bx +% dx, by +% dy, color);
        }
    }
}

/// `fw_gfx_blit_gray4_zoom`
pub export fn fw_gfx_blit_gray4_zoom(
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
) callconv(.c) u16 {
    if (!g_gfx_text_state.initialized) {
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
    const fb = g_gfx_text_state.fb orelse return;

    const row_bytes = impl.glyphRowBytes(font.glyph_width);
    const vfg = impl.pack565(fg);
    const vbg = impl.pack565(bg);
    const flo: u8 = @intCast(vfg & 0xFF);
    const fhi: u8 = @intCast((vfg >> 8) & 0xFF);
    const blo: u8 = @intCast(vbg & 0xFF);
    const bhi: u8 = @intCast((vbg >> 8) & 0xFF);
    const bpp: usize = g_gfx_text_state.bpp;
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

    if (g_gfx_text_state.format == impl.format.rgb565) {
        blitGlyph565(x, y, font, gd, fg, bg);
        return;
    }

    const row_bytes = impl.glyphRowBytes(font.glyph_width);
    var row: u32 = 0;
    while (row < font.glyph_height) : (row += 1) {
        var col: u32 = 0;
        while (col < font.glyph_width) : (col += 1) {
            const on = impl.glyphBitSet(gd, row_bytes, row, col);
            priv_gfx_text_plot(
                x +% @as(i32, @intCast(col)),
                y +% @as(i32, @intCast(row)),
                if (on) fg else bg,
            );
        }
    }
}

/// `fw_gfx_text_out`
pub export fn fw_gfx_text_out(
    x: i32,
    y: i32,
    str: ?[*:0]const u8,
    font: ?*const impl.Font,
    fg_color: u32,
    bg_color: u32,
) callconv(.c) u16 {
    const status = impl.textOutStatus(str != null, font != null, g_gfx_text_state.initialized);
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
fn textPixel(_: ?*anyopaque, x: i32, y: i32, color: u32) callconv(.c) void {
    priv_gfx_text_plot(x, y, color);
}

/// fw_gfx_text_out_face
pub export fn fw_gfx_text_out_face(
    x: i32,
    y: i32,
    str: ?[*:0]const u8,
    face: u8,
    fg_color: u32,
    bg_color: u32,
) callconv(.c) u16 {
    const text_value = str orelse return impl.err.null_ptr;
    if (!g_gfx_text_state.initialized) return impl.err.not_initialized;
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
) callconv(.c) u16 {
    const text_value = str orelse return impl.err.null_ptr;
    if (!g_gfx_text_state.initialized) return impl.err.not_initialized;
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
) callconv(.c) u16 {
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
) callconv(.c) u16 {
    const text_value = str orelse return impl.err.null_ptr;
    const width = out_w orelse return impl.err.null_ptr;
    const height = out_h orelse return impl.err.null_ptr;
    const family = std.enums.fromInt(text_impl.Face, face) orelse return impl.err.invalid_arg;
    const extent = text_impl.measure(text_value, family);
    width.* = extent.width;
    height.* = extent.height;
    return impl.err.ok;
}

pub export fn fw_gfx_text_size(
    str: ?[*:0]const u8,
    font: ?*const impl.Font,
    out_w: ?*u32,
    out_h: ?*u32,
) callconv(.c) u16 {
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

/// `k_ra8_gfx_tone_lut_nominal` -- the committed uncalibrated curve, so the
/// renderer works with no calibration data at all.
pub export const k_ra8_gfx_tone_lut_nominal: tone_impl.Lut = tone_impl.nominal;

/// `fw_gfx_tone_lut_validate`
pub export fn fw_gfx_tone_lut_validate(lut: ?*const tone_impl.Lut) callconv(.c) u16 {
    const curve = lut orelse return impl.err.null_ptr;
    return tone_impl.validateLut(curve);
}

/// `fw_gfx_tone_prepare`
pub export fn fw_gfx_tone_prepare(
    lut: ?*const tone_impl.Lut,
    out: ?*tone_impl.Map,
) callconv(.c) u16 {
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
pub export fn fw_gfx_tone_quantise(
    map: *const tone_impl.Map,
    gray8: u8,
    thr: u8,
) callconv(.c) u8 {
    return tone_impl.quantise(map, gray8, thr);
}

/// `fw_gfx_dither_gray4_level`
pub export fn fw_gfx_dither_gray4_level(gray8: u8, x: i32, y: i32) callconv(.c) u8 {
    return dither_impl.quantise(gray8, dither_impl.thresholdAt(x, y));
}

/// `fw_gfx_dither_gray4_level_tone`
pub export fn fw_gfx_dither_gray4_level_tone(
    map: ?*const tone_impl.Map,
    gray8: u8,
    x: i32,
    y: i32,
) callconv(.c) u8 {
    return dither_impl.quantiseAny(map, gray8, dither_impl.thresholdAt(x, y));
}

/// `fw_gfx_dither_gray8_to_gray4`
pub export fn fw_gfx_dither_gray8_to_gray4(
    src: ?[*]const u8,
    w: i32,
    h: i32,
    origin_x: i32,
    origin_y: i32,
    out: ?[*]u8,
    out_cap: u32,
    out_size: ?*u32,
) callconv(.c) u16 {
    return fw_gfx_dither_gray8_to_gray4_tone(null, src, w, h, origin_x, origin_y, out, out_cap, out_size);
}

/// `fw_gfx_dither_gray8_to_gray4_tone`
pub export fn fw_gfx_dither_gray8_to_gray4_tone(
    map: ?*const tone_impl.Map,
    src: ?[*]const u8,
    w: i32,
    h: i32,
    origin_x: i32,
    origin_y: i32,
    out: ?[*]u8,
    out_cap: u32,
    out_size: ?*u32,
) callconv(.c) u16 {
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
pub export fn fw_gfx_blit_gray8_dither(
    src: ?[*]const u8,
    w: i32,
    h: i32,
    dst_x: i32,
    dst_y: i32,
) callconv(.c) u16 {
    return fw_gfx_blit_gray8_dither_tone(null, src, w, h, dst_x, dst_y);
}

/// `fw_gfx_blit_gray8_dither_tone`
pub export fn fw_gfx_blit_gray8_dither_tone(
    map: ?*const tone_impl.Map,
    src: ?[*]const u8,
    w: i32,
    h: i32,
    dst_x: i32,
    dst_y: i32,
) callconv(.c) u16 {
    if (!g_gfx_text_state.initialized) return impl.err.not_initialized;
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
            priv_gfx_text_plot(x, y, dither_impl.levelToColor(level));
        }
    }
    return impl.err.ok;
}

test "priv_gfx_text_pack_565, priv_gfx_bpp, and priv_gfx_format_ok match impl" {
    try std.testing.expectEqual(@as(u16, 0xFFFF), priv_gfx_text_pack_565(0x00FF_FFFF));
    try std.testing.expectEqual(@as(u16, 0), priv_gfx_text_pack_565(0xFF00_0000));
    try std.testing.expectEqual(impl.bppOf(impl.format.rgb565), priv_gfx_bpp(impl.format.rgb565));
    try std.testing.expectEqual(@as(u8, 1), priv_gfx_format_ok(impl.format.rgb565));
    try std.testing.expectEqual(@as(u8, 0), priv_gfx_format_ok(0xFF));
}

test "priv_gfx_text_plot writes inside the clip and nowhere else" {
    var fb: [16 * 8 * 2]u8 = @splat(0);
    const saved = g_gfx_text_state;
    defer g_gfx_text_state = saved;
    g_gfx_text_state = .{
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

    priv_gfx_text_plot(4, 2, 0x00FF_FFFF);
    priv_gfx_text_plot(3, 2, 0x00FF_FFFF);
    priv_gfx_text_plot(4, 1, 0x00FF_FFFF);
    priv_gfx_text_plot(8, 2, 0x00FF_FFFF);
    priv_gfx_text_plot(4, 4, 0x00FF_FFFF);

    var non_zero: usize = 0;
    var i: usize = 0;
    while (i < 16 * 8) : (i += 1) {
        if (fb[i * 2] != 0 or fb[i * 2 + 1] != 0) non_zero += 1;
    }
    try std.testing.expectEqual(@as(usize, 1), non_zero);
    const hit_off = (2 * 16 + 4) * 2;
    try std.testing.expect(fb[hit_off] != 0 or fb[hit_off + 1] != 0);
}
