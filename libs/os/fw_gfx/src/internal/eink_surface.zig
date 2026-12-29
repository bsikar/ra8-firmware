//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Chip and host e-ink panel framebuffer backend (RA8FW-1012): packed 4 bpp
//! gray4 pixels (two pixels per byte, high nibble first) with blue-noise
//! ordered dithering and optional per-panel tone calibration over caller-owned
//! memory. Performs zero heap allocations so it builds for cortex-m85
//! freestanding firmware and shares the same canvas interface as `Surface`.

const std = @import("std");
const surface = @import("surface.zig");
const blit_formats = @import("surface_blit.zig");
const dither = @import("dither.zig");
const tone = @import("tone.zig");
const text = @import("text.zig");

pub const Error = error{
    InvalidDimensions,
    InvalidStride,
    BufferTooSmall,
};

pub const Rect = surface.Rect;
pub const Capabilities = surface.Capabilities;
pub const PixelFormat = surface.PixelFormat;
pub const Format = surface.Format;

const nibble_white: u8 = 0x0F;
const opaque_alpha: u32 = 0xFF00_0000;

/// Packed 4 bpp row stride in bytes for `width` pixels.
pub fn packedRowBytes(width: u32) u32 {
    return (width / dither.dither.ppb) + @intFromBool((width % dither.dither.ppb) != 0);
}

/// Rec.601 luminance (0..255) for a 0xRRGGBB / 0xAARRGGBB colour.
pub fn colorLuma(color: u32) u8 {
    const r: u32 = (color >> 16) & 0xFF;
    const g: u32 = (color >> 8) & 0xFF;
    const b: u32 = color & 0xFF;
    return @truncate(((77 * r) + (150 * g) + (29 * b)) >> 8);
}

inline fn div255Round(v: u32) u8 {
    const t = v + 128;
    return @truncate((t + (t >> 8)) >> 8);
}

inline fn rgbLuma(r: u32, g: u32, b: u32) u8 {
    return @truncate(((77 * r) + (150 * g) + (29 * b)) >> 8);
}

/// Caller-backed packed gray4 e-ink framebuffer with blue-noise dithering.
pub const EinkSurface = struct {
    width: u32,
    height: u32,
    stride_bytes: u32,
    pixels: []u8,
    tone_map: ?*const tone.Map = null,
    clip_stack: surface.ClipStack = .{},

    /// Bind a caller-owned packed gray4 framebuffer and clear to `background`.
    pub fn init(
        pixels: []u8,
        width: u32,
        height: u32,
        stride_bytes: u32,
        background: u32,
        tone_map: ?*const tone.Map,
    ) Error!EinkSurface {
        if (width == 0 or height == 0 or width > std.math.maxInt(i32) or height > std.math.maxInt(i32)) {
            return error.InvalidDimensions;
        }
        const min_stride = packedRowBytes(width);
        const actual_stride = if (stride_bytes == 0) min_stride else stride_bytes;
        if (actual_stride < min_stride) return error.InvalidStride;
        const needed = std.math.mul(usize, actual_stride, height) catch return error.BufferTooSmall;
        if (pixels.len < needed) return error.BufferTooSmall;
        var out = EinkSurface{
            .width = width,
            .height = height,
            .stride_bytes = actual_stride,
            .pixels = pixels,
            .tone_map = tone_map,
        };
        out.fill(out.bounds(), background);
        return out;
    }

    pub fn bounds(self: *const EinkSurface) Rect {
        return .{ .x = 0, .y = 0, .w = @intCast(self.width), .h = @intCast(self.height) };
    }

    pub fn clip(self: *const EinkSurface) Rect {
        return self.clip_stack.current(self.bounds());
    }

    pub fn pushClip(self: *EinkSurface, rect: Rect) void {
        self.clip_stack.push(self.bounds(), rect);
    }

    pub fn popClip(self: *EinkSurface) void {
        self.clip_stack.pop();
    }

    /// Capabilities declared by this e-ink panel backend: gray4 + blue-noise dithering.
    pub fn capabilities(_: *const EinkSurface) Capabilities {
        return Capabilities.eink_gray4;
    }

    /// Native pixel storage format (packed 4 bpp gray4).
    pub fn pixelFormat(self: *const EinkSurface) PixelFormat {
        return self.capabilities().pixel_format;
    }

    fn writeNibble(self: *EinkSurface, x: u32, y: u32, nibble: u4) void {
        const byte_idx = @as(usize, y) * self.stride_bytes + (x / dither.dither.ppb);
        const level: u8 = nibble;
        if ((x & 1) == 0) {
            self.pixels[byte_idx] = (self.pixels[byte_idx] & 0x0F) | (level << dither.dither.nib_shift);
        } else {
            self.pixels[byte_idx] = (self.pixels[byte_idx] & 0xF0) | level;
        }
    }

    /// Read the stored 4-bit gray4 level (0..15) at (`x`, `y`).
    pub fn nibbleAt(self: *const EinkSurface, x: u32, y: u32) u4 {
        const byte_idx = @as(usize, y) * self.stride_bytes + (x / dither.dither.ppb);
        const packed_byte = self.pixels[byte_idx];
        return @truncate(if ((x & 1) == 0) packed_byte >> dither.dither.nib_shift else packed_byte);
    }

    /// Expand the stored 4-bit level at (`x`, `y`) to 8-bit luminance.
    pub fn gray8At(self: *const EinkSurface, x: u32, y: u32) u8 {
        const n: u8 = self.nibbleAt(x, y);
        return (n << dither.dither.nib_shift) | n;
    }

    /// Read (`x`, `y`) expanded to 0xFFGGGGGG for host comparison checks.
    pub fn at(self: *const EinkSurface, x: u32, y: u32) u32 {
        return opaque_alpha | (@as(u32, self.gray8At(x, y)) * 0x01_0101);
    }

    /// Dither and store an 8-bit greyscale sample at (`x`, `y`), respecting the clip stack.
    pub fn plotGray8(self: *EinkSurface, x: i32, y: i32, gray8: u8) void {
        if (!self.clip().contains(x, y)) return;
        const thr = dither.thresholdAt(x, y);
        const level: u4 = @intCast(dither.quantiseAny(self.tone_map, gray8, thr));
        self.writeNibble(@intCast(x), @intCast(y), level);
    }

    /// Convert `color` (0xRRGGBB) to Rec.601 luma, blue-noise dither, and store if clipped in.
    pub fn plot(self: *EinkSurface, x: i32, y: i32, color: u32) void {
        self.plotGray8(x, y, colorLuma(color));
    }

    /// Source-over composite `color` at `alpha` over current panel luminance and dither.
    pub fn blend(self: *EinkSurface, x: i32, y: i32, color: u32, alpha: u8) void {
        if (alpha == 0 or !self.clip().contains(x, y)) return;
        if (alpha == 0xFF) return self.plot(x, y, color);
        const px: u32 = @intCast(x);
        const py: u32 = @intCast(y);
        const top: u32 = colorLuma(color);
        const bottom: u32 = self.gray8At(px, py);
        const a: u32 = alpha;
        const mixed = div255Round(top * a + bottom * (255 - a));
        const thr = dither.thresholdAt(x, y);
        const level: u4 = @intCast(dither.quantiseAny(self.tone_map, mixed, thr));
        self.writeNibble(px, py, level);
    }

    inline fn blendRowPixel(
        tone_map: ?*const tone.Map,
        dst_row: []u8,
        mask_row: *const [dither.dither.mask_dim]u8,
        px: u32,
        top: u32,
        a: u32,
        inv_a: u32,
    ) void {
        const byte_idx = px >> 1;
        const old = dst_row[byte_idx];
        const nib: u32 = if ((px & 1) == 0) old >> 4 else old & 0x0F;
        const bottom: u32 = (nib << 4) | nib;
        const mixed = div255Round(top * a + bottom * inv_a);
        const thr = mask_row[px & dither.dither.mask_index_mask];
        const level: u8 = dither.quantiseAny(tone_map, mixed, thr);
        if ((px & 1) == 0) {
            dst_row[byte_idx] = (old & 0x0F) | (level << 4);
        } else {
            dst_row[byte_idx] = (old & 0xF0) | level;
        }
    }

    /// Fill `rect` inside the current clip using blue-noise ordered dithering.
    pub fn fill(self: *EinkSurface, rect: Rect, color: u32) void {
        const area = self.clip().intersect(rect);
        if (area.w == 0 or area.h == 0) return;
        const luma = colorLuma(color);
        const x0: u32 = @intCast(area.x);
        const y0: u32 = @intCast(area.y);
        const w: u32 = @intCast(area.w);
        const h: u32 = @intCast(area.h);
        const x1: u32 = x0 + w;
        const stride: usize = self.stride_bytes;

        const base_level: u8 = if (self.tone_map) |map| map.level[luma] else luma / dither.dither.step;
        const up_thr: u16 = if (self.tone_map) |map|
            map.up_threshold[luma]
        else blk: {
            const rem: u32 = luma - (base_level * dither.dither.step);
            if (rem == 0) break :blk 0;
            break :blk @intCast(((rem * dither.dither.byte_levels) + dither.dither.step - 1) / dither.dither.step);
        };

        // Constant-level fast path (solid black, solid white, and any exact tone knot).
        if (up_thr == 0 or (up_thr > 255 and base_level < dither.dither.max_level)) {
            const lvl: u8 = if (up_thr == 0) base_level else base_level + 1;
            const packed_byte: u8 = (lvl << 4) | lvl;
            if (x0 == 0 and w == self.width and (self.width & 1) == 0 and stride == packedRowBytes(self.width)) {
                @memset(self.pixels[@as(usize, y0) * stride ..][0 .. @as(usize, h) * stride], packed_byte);
                return;
            }
            const hi_lvl: u8 = lvl << 4;
            var row_i: u32 = 0;
            while (row_i < h) : (row_i += 1) {
                const dst_row = self.pixels[@as(usize, y0 + row_i) * stride ..];
                var cur = x0;
                if ((cur & 1) == 1) {
                    const b = cur >> 1;
                    dst_row[b] = (dst_row[b] & 0xF0) | lvl;
                    cur += 1;
                }
                const pairs = (x1 - cur) >> 1;
                if (pairs > 0) {
                    @memset(dst_row[cur >> 1 ..][0..pairs], packed_byte);
                    cur += pairs * 2;
                }
                if (cur < x1) {
                    const b = cur >> 1;
                    dst_row[b] = (dst_row[b] & 0x0F) | hi_lvl;
                }
            }
            return;
        }

        // Dithered fill with hoisted base/up_thr and byte-pair writes.
        const mask_mask = dither.dither.mask_index_mask;
        var row_i: u32 = 0;
        while (row_i < h) : (row_i += 1) {
            const py = y0 + row_i;
            const dst_row = self.pixels[@as(usize, py) * stride ..];
            const mask_row = dither.mask[(py & mask_mask) * dither.dither.mask_dim ..][0..dither.dither.mask_dim];
            var cur = x0;
            if ((cur & 1) == 1) {
                const b = cur >> 1;
                const lvl: u8 = base_level + @intFromBool(@as(u16, mask_row[cur & mask_mask]) < up_thr);
                dst_row[b] = (dst_row[b] & 0xF0) | lvl;
                cur += 1;
            }
            while (cur + 1 < x1) : (cur += 2) {
                const hi: u8 = base_level + @intFromBool(@as(u16, mask_row[cur & mask_mask]) < up_thr);
                const lo: u8 = base_level + @intFromBool(@as(u16, mask_row[(cur + 1) & mask_mask]) < up_thr);
                dst_row[cur >> 1] = (hi << 4) | lo;
            }
            if (cur < x1) {
                const b = cur >> 1;
                const lvl: u8 = base_level + @intFromBool(@as(u16, mask_row[cur & mask_mask]) < up_thr);
                dst_row[b] = (dst_row[b] & 0x0F) | (lvl << 4);
            }
        }
    }

    /// Fill `rect` at `alpha`; opaque alpha skips background reads and solid-dithers directly.
    pub fn fillAlpha(self: *EinkSurface, rect: Rect, color: u32, alpha: u8) void {
        if (alpha == 0xFF) return self.fill(rect, color);
        if (alpha == 0) return;
        const area = self.clip().intersect(rect);
        if (area.w == 0 or area.h == 0) return;

        const x0: u32 = @intCast(area.x);
        const y0: u32 = @intCast(area.y);
        const x1: u32 = x0 + @as(u32, @intCast(area.w));
        const h: u32 = @intCast(area.h);
        const stride: usize = self.stride_bytes;
        const top: u32 = colorLuma(color);
        const a: u32 = alpha;
        const inv_a: u32 = 255 - a;
        const top_term: u32 = top * a;
        const tone_map = self.tone_map;
        const mask_mask = dither.dither.mask_index_mask;

        var row_i: u32 = 0;
        while (row_i < h) : (row_i += 1) {
            const py = y0 + row_i;
            const dst_row = self.pixels[@as(usize, py) * stride ..];
            const mask_row = dither.mask[(py & mask_mask) * dither.dither.mask_dim ..][0..dither.dither.mask_dim];
            var cur = x0;
            if ((cur & 1) == 1) {
                blendRowPixel(tone_map, dst_row, mask_row, cur, top, a, inv_a);
                cur += 1;
            }
            while (cur + 1 < x1) : (cur += 2) {
                const b = cur >> 1;
                const old = dst_row[b];
                const bot0: u32 = ((@as(u32, old >> 4) << 4) | @as(u32, old >> 4));
                const bot1: u32 = ((@as(u32, old & 0x0F) << 4) | @as(u32, old & 0x0F));
                const m0 = div255Round(top_term + bot0 * inv_a);
                const m1 = div255Round(top_term + bot1 * inv_a);
                const hi: u8 = dither.quantiseAny(tone_map, m0, mask_row[cur & mask_mask]);
                const lo: u8 = dither.quantiseAny(tone_map, m1, mask_row[(cur + 1) & mask_mask]);
                dst_row[b] = (hi << 4) | lo;
            }
            if (cur < x1) {
                blendRowPixel(tone_map, dst_row, mask_row, cur, top, a, inv_a);
            }
        }
    }

    /// One-pixel dithered line from (`x0`, `y0`) to (`x1`, `y1`).
    pub fn line(self: *EinkSurface, x0: i32, y0: i32, x1: i32, y1: i32, color: u32) void {
        surface.walkLine(self, EinkSurface.plot, x0, y0, x1, y1, color);
    }

    /// Blit packed gray4 (high nibble first) source pixels into `rect`, clipped.
    pub fn blitGray4(self: *EinkSurface, rect: Rect, src_pixels: []const u8, src_stride: usize) void {
        const area = self.clip().intersect(rect);
        if (area.w == 0 or area.h == 0) return;

        const w: usize = @intCast(area.w);
        const h: usize = @intCast(area.h);
        const sx0: usize = @intCast(@as(i64, area.x) - @as(i64, rect.x));
        const sy0: usize = @intCast(@as(i64, area.y) - @as(i64, rect.y));
        const dx0: usize = @intCast(area.x);
        const dy0: usize = @intCast(area.y);
        const dst_stride: usize = self.stride_bytes;
        const src_odd: usize = sx0 & 1;
        const dst_odd: usize = dx0 & 1;
        const max_src_bytes: usize = (src_odd + w + 1) >> 1;

        var row: usize = 0;
        while (row < h) : (row += 1) {
            const row_off = std.math.mul(usize, sy0 + row, src_stride) catch continue;
            const s_start = std.math.add(usize, row_off, sx0 >> 1) catch continue;
            if (s_start >= src_pixels.len) continue;
            const usable_bytes = @min(src_pixels.len - s_start, max_src_bytes);
            const count = @min(w, usable_bytes * 2 - src_odd);
            if (count == 0) continue;

            const dst_row = self.pixels[(dy0 + row) * dst_stride ..];
            var d_byte = dx0 >> 1;
            var s_byte = s_start;
            var rem = count;

            if (src_odd == dst_odd) {
                if (dst_odd == 1) {
                    dst_row[d_byte] = (dst_row[d_byte] & 0xF0) | (src_pixels[s_byte] & 0x0F);
                    d_byte += 1;
                    s_byte += 1;
                    rem -= 1;
                }
                const full_bytes = rem >> 1;
                if (full_bytes > 0) {
                    @memcpy(dst_row[d_byte..][0..full_bytes], src_pixels[s_byte..][0..full_bytes]);
                    d_byte += full_bytes;
                    s_byte += full_bytes;
                }
                if ((rem & 1) == 1) {
                    dst_row[d_byte] = (dst_row[d_byte] & 0x0F) | (src_pixels[s_byte] & 0xF0);
                }
            } else {
                if (dst_odd == 1) {
                    // dst starts at odd pixel (low nibble); src starts at even pixel (high nibble).
                    dst_row[d_byte] = (dst_row[d_byte] & 0xF0) | (src_pixels[s_byte] >> 4);
                    d_byte += 1;
                    rem -= 1;
                }
                // Now dst is byte-aligned (even pixel) and src is at odd pixel (low nibble of s_byte).
                var full_bytes = rem >> 1;
                while (full_bytes > 0) : ({
                    full_bytes -= 1;
                    d_byte += 1;
                    s_byte += 1;
                }) {
                    dst_row[d_byte] = (src_pixels[s_byte] << 4) | (src_pixels[s_byte + 1] >> 4);
                }
                if ((rem & 1) == 1) {
                    dst_row[d_byte] = (dst_row[d_byte] & 0x0F) | (src_pixels[s_byte] << 4);
                }
            }
        }
    }

    inline fn writeOpaqueDitheredRow(
        tone_map: ?*const tone.Map,
        dst_row: []u8,
        mask_row: *const [dither.dither.mask_dim]u8,
        dx0: u32,
        count: usize,
        src_row: []const u8,
        comptime format: Format,
    ) void {
        const mask_mask = dither.dither.mask_index_mask;
        const bpp = comptime format.bytes();
        var i: usize = 0;
        var off: usize = 0;
        var px: u32 = dx0;

        if ((px & 1) == 1 and i < count) {
            const luma = readOpaqueLuma(src_row, off, format);
            const lvl: u8 = dither.quantiseAny(tone_map, luma, mask_row[px & mask_mask]);
            const b = px >> 1;
            dst_row[b] = (dst_row[b] & 0xF0) | lvl;
            i += 1;
            off += bpp;
            px += 1;
        }
        while (i + 1 < count) : ({
            i += 2;
            off += bpp * 2;
            px += 2;
        }) {
            const l0 = readOpaqueLuma(src_row, off, format);
            const l1 = readOpaqueLuma(src_row, off + bpp, format);
            const hi: u8 = dither.quantiseAny(tone_map, l0, mask_row[px & mask_mask]);
            const lo: u8 = dither.quantiseAny(tone_map, l1, mask_row[(px + 1) & mask_mask]);
            dst_row[px >> 1] = (hi << 4) | lo;
        }
        if (i < count) {
            const luma = readOpaqueLuma(src_row, off, format);
            const lvl: u8 = dither.quantiseAny(tone_map, luma, mask_row[px & mask_mask]);
            const b = px >> 1;
            dst_row[b] = (dst_row[b] & 0x0F) | (lvl << 4);
        }
    }

    inline fn readOpaqueLuma(src_row: []const u8, off: usize, comptime format: Format) u8 {
        return switch (format) {
            .gray8 => src_row[off],
            .rgb565 => colorLuma(blit_formats.widen565(@as(u16, src_row[off]) | (@as(u16, src_row[off + 1]) << 8))),
            .rgb888 => rgbLuma(src_row[off + 2], src_row[off + 1], src_row[off]),
            .argb8888 => unreachable,
        };
    }

    /// Copy `rect`'s worth of `format` pixels, rows `stride` bytes apart, dithering into gray4.
    pub fn blit(self: *EinkSurface, rect: Rect, src_pixels: []const u8, stride: usize, format: Format) void {
        const area = self.clip().intersect(rect);
        if (area.w == 0 or area.h == 0) return;

        const w: usize = @intCast(area.w);
        const h: usize = @intCast(area.h);
        const sx0: usize = @intCast(@as(i64, area.x) - @as(i64, rect.x));
        const sy0: usize = @intCast(@as(i64, area.y) - @as(i64, rect.y));
        const dx0: u32 = @intCast(area.x);
        const dy0: u32 = @intCast(area.y);
        const dst_stride: usize = self.stride_bytes;
        const tone_map = self.tone_map;
        const mask_mask = dither.dither.mask_index_mask;

        switch (format) {
            inline .gray8, .rgb565, .rgb888 => |fmt| {
                const bpp = comptime fmt.bytes();
                const col_off0 = std.math.mul(usize, sx0, bpp) catch return;
                var row: usize = 0;
                while (row < h) : (row += 1) {
                    const row_off = std.math.mul(usize, sy0 + row, stride) catch continue;
                    const row_start = std.math.add(usize, row_off, col_off0) catch continue;
                    if (row_start >= src_pixels.len) continue;
                    const count = @min(w, (src_pixels.len - row_start) / bpp);
                    if (count == 0) continue;
                    const py = dy0 + @as(u32, @intCast(row));
                    const dst_row = self.pixels[@as(usize, py) * dst_stride ..];
                    const mask_row = dither.mask[(py & mask_mask) * dither.dither.mask_dim ..][0..dither.dither.mask_dim];
                    writeOpaqueDitheredRow(tone_map, dst_row, mask_row, dx0, count, src_pixels[row_start..], fmt);
                }
            },
            .argb8888 => {
                const col_off0 = std.math.mul(usize, sx0, 4) catch return;
                var row: usize = 0;
                while (row < h) : (row += 1) {
                    const row_off = std.math.mul(usize, sy0 + row, stride) catch continue;
                    const row_start = std.math.add(usize, row_off, col_off0) catch continue;
                    if (row_start >= src_pixels.len) continue;
                    const count = @min(w, (src_pixels.len - row_start) >> 2);
                    if (count == 0) continue;
                    const py = dy0 + @as(u32, @intCast(row));
                    const dst_row = self.pixels[@as(usize, py) * dst_stride ..];
                    const mask_row = dither.mask[(py & mask_mask) * dither.dither.mask_dim ..][0..dither.dither.mask_dim];
                    const src_row = src_pixels[row_start..];
                    var i: usize = 0;
                    var off: usize = 0;
                    while (i < count) : ({
                        i += 1;
                        off += 4;
                    }) {
                        const alpha = src_row[off + 3];
                        if (alpha == 0) continue;
                        const px = dx0 + @as(u32, @intCast(i));
                        const top: u32 = rgbLuma(src_row[off + 2], src_row[off + 1], src_row[off]);
                        if (alpha == 0xFF) {
                            const lvl: u8 = dither.quantiseAny(tone_map, @intCast(top), mask_row[px & mask_mask]);
                            const b = px >> 1;
                            if ((px & 1) == 0) {
                                dst_row[b] = (dst_row[b] & 0x0F) | (lvl << 4);
                            } else {
                                dst_row[b] = (dst_row[b] & 0xF0) | lvl;
                            }
                        } else {
                            blendRowPixel(tone_map, dst_row, mask_row, px, top, alpha, 255 - @as(u32, alpha));
                        }
                    }
                }
            },
        }
    }

    fn plotCallback(user: ?*anyopaque, x: i32, y: i32, color: u32) void {
        const self: *EinkSurface = @ptrCast(@alignCast(user orelse return));
        self.plot(x, y, color);
    }

    /// Draw a sans 8x16 string dithered into the active clip stack.
    pub fn drawText(self: *EinkSurface, str: [*:0]const u8, x: i32, y: i32, fg: u32, bg: u32) void {
        text.drawSans(str, x, y, fg, bg, @ptrCast(self), plotCallback);
    }

    /// Draw text in `family` dithered into the active clip stack.
    pub fn drawTextFace(self: *EinkSurface, str: [*:0]const u8, x: i32, y: i32, family: text.Face, fg: u32, bg: u32) void {
        if (family == .serif) {
            text.drawSerif(str, x, y, fg, bg, @ptrCast(self), plotCallback);
        } else {
            text.drawSans(str, x, y, fg, bg, @ptrCast(self), plotCallback);
        }
    }

    /// Draw text with full face, weight, and size selection, dithered into the active clip.
    pub fn drawTextStyle(
        self: *EinkSurface,
        str: [*:0]const u8,
        x: i32,
        y: i32,
        family: text.Face,
        stroke: text.Weight,
        size: u8,
        fg: u32,
        bg: u32,
    ) void {
        text.drawStyle(str, x, y, family, stroke, size, fg, bg, @ptrCast(self), plotCallback);
    }

    pub fn measureText(str: [*:0]const u8, family: text.Face) text.Extent {
        return text.measure(str, family);
    }

    pub fn measureTextWeight(str: [*:0]const u8, family: text.Face, stroke: text.Weight) text.Extent {
        return text.measureWeight(str, family, stroke);
    }

    pub fn measureTextStyle(str: [*:0]const u8, family: text.Face, stroke: text.Weight, size: u8) text.Extent {
        return text.measureStyle(str, family, stroke, size);
    }

    /// Stream packed 4 bpp rows for `rect` to an IT8951-compatible panel row loader.
    /// Returns false if `rect` falls outside the panel bounds, `scratch` cannot hold
    /// one row when `rect.x` or `rect.w` requires repacking, or `write_row` declines.
    pub fn flushPackedRows(
        self: *const EinkSurface,
        rect: Rect,
        scratch: []u8,
        user: ?*anyopaque,
        write_row: *const fn (user: ?*anyopaque, x: u16, y: u16, w: u16, packed_bytes: []const u8) bool,
    ) bool {
        if (rect.w <= 0 or rect.h <= 0) return true;
        if (rect.x < 0 or rect.y < 0) return false;
        const x0: u32 = @intCast(rect.x);
        const y0: u32 = @intCast(rect.y);
        const rw: u32 = @intCast(rect.w);
        const rh: u32 = @intCast(rect.h);
        if (x0 +| rw > self.width or y0 +| rh > self.height) return false;
        if (x0 > std.math.maxInt(u16) or rw > std.math.maxInt(u16) or (y0 + rh - 1) > std.math.maxInt(u16)) {
            return false;
        }

        const row_bytes = packedRowBytes(rw);
        const aligned_even = (x0 & 1) == 0 and (rw & 1) == 0;
        if (!aligned_even and scratch.len < row_bytes) return false;

        var r: u32 = 0;
        while (r < rh) : (r += 1) {
            const py = y0 + r;
            const packed_row = if (aligned_even) blk: {
                const start = @as(usize, py) * self.stride_bytes + (x0 / dither.dither.ppb);
                break :blk self.pixels[start .. start + row_bytes];
            } else blk: {
                var col: u32 = 0;
                while (col < rw) : (col += dither.dither.ppb) {
                    const hi: u8 = self.nibbleAt(x0 + col, py);
                    const lo: u8 = if (col + 1 < rw) self.nibbleAt(x0 + col + 1, py) else nibble_white;
                    scratch[col / dither.dither.ppb] = (hi << dither.dither.nib_shift) | lo;
                }
                break :blk scratch[0..row_bytes];
            };
            if (!write_row(user, @intCast(x0), @intCast(py), @intCast(rw), packed_row)) return false;
        }
        return true;
    }
};

test "eink surface validates dimensions, stride, and caller buffer length" {
    var small: [3]u8 = @splat(0);
    try std.testing.expectError(error.InvalidDimensions, EinkSurface.init(&small, 0, 2, 0, 0, null));
    try std.testing.expectError(error.InvalidDimensions, EinkSurface.init(&small, 2, 0, 0, 0, null));
    try std.testing.expectError(error.InvalidStride, EinkSurface.init(&small, 5, 2, 2, 0, null));
    try std.testing.expectError(error.BufferTooSmall, EinkSurface.init(&small, 4, 2, 0, 0, null));

    var buf: [6]u8 = @splat(0);
    const panel = try EinkSurface.init(&buf, 5, 2, 0, 0xFF_FFFF, null);
    try std.testing.expectEqual(@as(u32, 3), panel.stride_bytes);
    try std.testing.expectEqual(@as(u4, 15), panel.nibbleAt(0, 0));
    try std.testing.expectEqual(@as(u4, 15), panel.nibbleAt(4, 1));
    try std.testing.expectEqual(@as(u32, 0xFFFF_FFFF), panel.at(4, 1));
}

test "eink surface advertises gray4 + dithering capabilities without color or alpha" {
    var buf: [8]u8 = @splat(0);
    const panel = try EinkSurface.init(&buf, 4, 4, 0, 0x000000, null);
    const caps = panel.capabilities();
    try std.testing.expectEqual(surface.PixelFormat.gray4, panel.pixelFormat());
    try std.testing.expectEqual(surface.PixelFormat.gray4, caps.pixel_format);
    try std.testing.expect(caps.gray4);
    try std.testing.expect(caps.dither);
    try std.testing.expect(caps.line);
    try std.testing.expect(caps.blit);
    try std.testing.expect(caps.clip);
    try std.testing.expect(!caps.color);
    try std.testing.expect(!caps.alpha);
}

test "eink surface dithers mid-gray fills using the committed blue-noise mask and tone curve" {
    var buf: [16 * 8]u8 = @splat(0);
    var panel = try EinkSurface.init(&buf, 16, 16, 0, 0xFFFFFF, null);
    panel.fill(.{ .x = 0, .y = 0, .w = 16, .h = 16 }, 0x808080);

    var lows: usize = 0;
    var highs: usize = 0;
    var y: u32 = 0;
    while (y < 16) : (y += 1) {
        var x: u32 = 0;
        while (x < 16) : (x += 1) {
            const lvl = panel.nibbleAt(x, y);
            const expected: u4 = @intCast(dither.quantise(0x80, dither.thresholdAt(@intCast(x), @intCast(y))));
            try std.testing.expectEqual(expected, lvl);
            if (lvl == 7) lows += 1 else if (lvl == 8) highs += 1 else return error.UnexpectedLevel;
        }
    }
    try std.testing.expect(lows > 0 and highs > 0);

    var lut = tone.nominal;
    lut.level_gray8[1] = 200;
    var i: usize = 2;
    while (i < 15) : (i += 1) lut.level_gray8[i] = @intCast(200 + i);
    lut.level_gray8[15] = 255;
    var map: tone.Map = undefined;
    tone.prepareMap(&lut, &map);

    var cal_buf: [32]u8 = @splat(0);
    var cal = try EinkSurface.init(&cal_buf, 8, 8, 0, 0xFFFFFF, &map);
    cal.fill(.{ .x = 0, .y = 0, .w = 8, .h = 8 }, 0x808080);
    try std.testing.expect(cal.nibbleAt(0, 0) <= 1);
}

test "eink surface supports clip stack, lines, alpha blend, blits, and text" {
    var buf: [24 * 32]u8 = @splat(0);
    var panel = try EinkSurface.init(&buf, 48, 32, 0, 0xFFFFFF, null);

    panel.pushClip(.{ .x = 4, .y = 2, .w = 10, .h = 8 });
    panel.line(0, 4, 20, 4, 0x000000);
    panel.popClip();
    try std.testing.expectEqual(@as(u4, 15), panel.nibbleAt(2, 4));
    try std.testing.expectEqual(@as(u4, 0), panel.nibbleAt(6, 4));
    try std.testing.expectEqual(@as(u4, 15), panel.nibbleAt(16, 4));

    const gray4_src = [_]u8{ 0x1A, 0x3F };
    panel.blitGray4(.{ .x = 1, .y = 10, .w = 3, .h = 1 }, &gray4_src, 2);
    try std.testing.expectEqual(@as(u4, 1), panel.nibbleAt(1, 10));
    try std.testing.expectEqual(@as(u4, 10), panel.nibbleAt(2, 10));
    try std.testing.expectEqual(@as(u4, 3), panel.nibbleAt(3, 10));
    try std.testing.expectEqual(@as(u4, 15), panel.nibbleAt(4, 10));

    panel.blit(.{ .x = 0, .y = 12, .w = 1, .h = 1 }, &.{ 0x00, 0x00, 0xFF, 0x00 }, 4, .argb8888);
    try std.testing.expectEqual(@as(u4, 15), panel.nibbleAt(0, 12));
    panel.fillAlpha(.{ .x = 20, .y = 10, .w = 4, .h = 4 }, 0x000000, 255);
    try std.testing.expectEqual(@as(u4, 0), panel.nibbleAt(21, 11));

    panel.drawTextStyle("Hi", 2, 14, .serif, .regular, 0, 0x000000, 0xFFFFFF);
    const ext = EinkSurface.measureTextStyle("Hi", .serif, .regular, 0);
    try std.testing.expect(ext.width > 0 and ext.height > 0);
    var lit: usize = 0;
    var ty: u32 = 14;
    while (ty < 14 + ext.height and ty < 32) : (ty += 1) {
        var tx: u32 = 2;
        while (tx < 2 + ext.width and tx < 48) : (tx += 1) {
            if (panel.nibbleAt(tx, ty) < 12) lit += 1;
        }
    }
    try std.testing.expect(lit > 0);
}

const RowLog = struct {
    count: usize = 0,
    first_x: u16 = 0,
    first_y: u16 = 0,
    first_w: u16 = 0,
    row0: [8]u8 = undefined,
    row0_len: usize = 0,
};

fn recordRow(user: ?*anyopaque, x: u16, y: u16, w: u16, packed_bytes: []const u8) bool {
    const log: *RowLog = @ptrCast(@alignCast(user orelse return false));
    if (log.count == 0) {
        log.first_x = x;
        log.first_y = y;
        log.first_w = w;
        log.row0_len = packed_bytes.len;
        @memcpy(log.row0[0..packed_bytes.len], packed_bytes);
    }
    log.count += 1;
    return true;
}

test "flushPackedRows streams even-aligned spans zero-copy and pads odd spans cleanly" {
    var buf: [4 * 6]u8 = @splat(0);
    var panel = try EinkSurface.init(&buf, 8, 6, 0, 0xFFFFFF, null);
    panel.fill(.{ .x = 1, .y = 2, .w = 3, .h = 2 }, 0x000000);

    var scratch: [4]u8 = undefined;
    var even_log = RowLog{};
    try std.testing.expect(panel.flushPackedRows(.{ .x = 0, .y = 2, .w = 4, .h = 2 }, &.{}, &even_log, recordRow));
    try std.testing.expectEqual(@as(usize, 2), even_log.count);
    try std.testing.expectEqualSlices(u8, &.{ 0xF0, 0x00 }, even_log.row0[0..even_log.row0_len]);

    var odd_log = RowLog{};
    try std.testing.expect(panel.flushPackedRows(.{ .x = 1, .y = 2, .w = 3, .h = 2 }, &scratch, &odd_log, recordRow));
    try std.testing.expectEqual(@as(usize, 2), odd_log.count);
    try std.testing.expectEqual(@as(u16, 1), odd_log.first_x);
    try std.testing.expectEqual(@as(u16, 3), odd_log.first_w);
    try std.testing.expectEqualSlices(u8, &.{ 0x00, 0x0F }, odd_log.row0[0..odd_log.row0_len]);

    try std.testing.expect(!panel.flushPackedRows(.{ .x = 1, .y = 2, .w = 3, .h = 1 }, scratch[0..1], &odd_log, recordRow));
}

test "eink surface packedRowBytes and init guard extreme dimensions" {
    try std.testing.expectEqual(@as(u32, 0x8000_0000), packedRowBytes(std.math.maxInt(u32)));
    var buf: [4]u8 = @splat(0);
    try std.testing.expectError(error.InvalidDimensions, EinkSurface.init(&buf, @as(u32, std.math.maxInt(i32)) + 1, 1, 0, 0, null));
}

test "eink fast paths match reference across solid/dithered fills, blitGray4 alignments, and blit formats" {
    // 1. Solid knot fills and dithered fills on odd/even rects match quantiseAny pixel-for-pixel.
    var buf: [16 * 12]u8 = @splat(0xAA);
    var panel = try EinkSurface.init(&buf, 31, 12, 16, 0xFFFFFF, null);
    panel.fill(.{ .x = 1, .y = 1, .w = 9, .h = 3 }, 0x000000);
    panel.fill(.{ .x = 11, .y = 1, .w = 10, .h = 3 }, 0x777777);
    panel.fill(.{ .x = 2, .y = 5, .w = 13, .h = 4 }, 0x55AA33);
    for (0..12) |y| {
        for (0..31) |x| {
            const ux: u32 = @intCast(x);
            const uy: u32 = @intCast(y);
            if (x >= 1 and x < 10 and y >= 1 and y < 4) {
                try std.testing.expectEqual(@as(u4, 0), panel.nibbleAt(ux, uy));
            } else if (x >= 11 and x < 21 and y >= 1 and y < 4) {
                try std.testing.expectEqual(@as(u4, 7), panel.nibbleAt(ux, uy));
            } else if (x >= 2 and x < 15 and y >= 5 and y < 9) {
                const exp: u4 = @intCast(dither.quantise(colorLuma(0x55AA33), dither.thresholdAt(@intCast(x), @intCast(y))));
                try std.testing.expectEqual(exp, panel.nibbleAt(ux, uy));
            } else {
                try std.testing.expectEqual(@as(u4, 15), panel.nibbleAt(ux, uy));
            }
        }
    }

    // 2. blitGray4 same-parity (even->even, odd->odd) and opposite-parity (even->odd, odd->even) + clip.
    const g4 = [_]u8{ 0x12, 0x34, 0x56, 0x78, 0x9A, 0xBC };
    panel.fill(panel.bounds(), 0xFFFFFF);
    panel.blitGray4(.{ .x = 0, .y = 0, .w = 6, .h = 1 }, &g4, 3);
    panel.blitGray4(.{ .x = 1, .y = 1, .w = 5, .h = 1 }, &g4, 3);
    panel.blitGray4(.{ .x = -1, .y = 2, .w = 6, .h = 1 }, &g4, 3);
    panel.pushClip(.{ .x = 3, .y = 3, .w = 4, .h = 1 });
    panel.blitGray4(.{ .x = 2, .y = 3, .w = 6, .h = 1 }, &g4, 3);
    panel.popClip();

    const exp_row0 = [_]u4{ 1, 2, 3, 4, 5, 6 };
    for (exp_row0, 0..) |e, i| try std.testing.expectEqual(e, panel.nibbleAt(@intCast(i), 0));
    const exp_row1 = [_]u4{ 15, 1, 2, 3, 4, 5, 15 };
    for (exp_row1, 0..) |e, i| try std.testing.expectEqual(e, panel.nibbleAt(@intCast(i), 1));
    const exp_row2 = [_]u4{ 2, 3, 4, 5, 6, 15 };
    for (exp_row2, 0..) |e, i| try std.testing.expectEqual(e, panel.nibbleAt(@intCast(i), 2));
    const exp_row3 = [_]u4{ 15, 15, 15, 2, 3, 4, 5, 15 };
    for (exp_row3, 0..) |e, i| try std.testing.expectEqual(e, panel.nibbleAt(@intCast(i), 3));

    // 3. blit across gray8, rgb565, rgb888, argb8888, and fillAlpha.
    panel.fill(panel.bounds(), 0xFFFFFF);
    const g8 = [_]u8{ 0x00, 0x80, 0xFF, 0x44, 0xBB };
    panel.blit(.{ .x = 1, .y = 0, .w = 5, .h = 1 }, &g8, 5, .gray8);
    for (g8, 0..) |v, i| {
        const px: u32 = @intCast(1 + i);
        const exp: u4 = @intCast(dither.quantise(v, dither.thresholdAt(@intCast(px), 0)));
        try std.testing.expectEqual(exp, panel.nibbleAt(px, 0));
    }

    const rgb8 = [_]u8{ 0x00, 0x00, 0x00, 0xFF, 0xFF, 0xFF, 0x20, 0x80, 0xE0 };
    panel.blit(.{ .x = 0, .y = 1, .w = 3, .h = 1 }, &rgb8, 9, .rgb888);
    try std.testing.expectEqual(@as(u4, 0), panel.nibbleAt(0, 1));
    try std.testing.expectEqual(@as(u4, 15), panel.nibbleAt(1, 1));
    const exp_rgb8: u4 = @intCast(dither.quantise(colorLuma(0xE08020), dither.thresholdAt(2, 1)));
    try std.testing.expectEqual(exp_rgb8, panel.nibbleAt(2, 1));

    const argb = [_]u8{ 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x80, 0x00, 0x00, 0x00, 0xFF };
    panel.blit(.{ .x = 1, .y = 2, .w = 3, .h = 1 }, &argb, 12, .argb8888);
    try std.testing.expectEqual(@as(u4, 15), panel.nibbleAt(1, 2));
    const exp_blend_luma: u8 = @truncate((0 * 128 + 255 * 127 + 127) / 255);
    const exp_blend: u4 = @intCast(dither.quantise(exp_blend_luma, dither.thresholdAt(2, 2)));
    try std.testing.expectEqual(exp_blend, panel.nibbleAt(2, 2));
    try std.testing.expectEqual(@as(u4, 0), panel.nibbleAt(3, 2));

    panel.fillAlpha(.{ .x = 1, .y = 4, .w = 5, .h = 1 }, 0x000000, 128);
    for (1..6) |x| {
        const exp_a: u4 = @intCast(dither.quantise(exp_blend_luma, dither.thresholdAt(@intCast(x), 4)));
        try std.testing.expectEqual(exp_a, panel.nibbleAt(@intCast(x), 4));
    }
}
