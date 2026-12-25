//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zero-heap packed 4-bpp (`0..15`, 2 pixels/byte, MSB-first) framebuffer
//! blitting and geometry engine for `ED060KHE` (`1072×1448`).
//!
//! Capabilities:
//! - 0 / 90 / 180 / 270 degree tile and surface rotation
//! - Masked 1-bpp glyph/bitmap blit and color-keyed 4-bpp icon/sprite blit
//! - Fast byte-aligned interior fills, horizontal/vertical lines, and borders
//! - Pure-integer rounded rectangles and rounded borders (zero float / `libm`)
//! - Clipping rectangle intersection and dirty-rectangle union tracking

const std = @import("std");
const ed060khe = @import("ed060khe.zig");
const lut = @import("lut.zig");

/// Clockwise rotation angle.
pub const Rotation = enum(u2) {
    deg0 = 0,
    deg90 = 1,
    deg180 = 2,
    deg270 = 3,
};

/// Axis-aligned pixel rectangle (`x, y, w, h`).
pub const Rect = struct {
    x: u16,
    y: u16,
    w: u16,
    h: u16,

    pub fn isEmpty(self: Rect) bool {
        return self.w == 0 or self.h == 0;
    }

    pub fn right(self: Rect) u32 {
        return @as(u32, self.x) + @as(u32, self.w);
    }

    pub fn bottom(self: Rect) u32 {
        return @as(u32, self.y) + @as(u32, self.h);
    }

    pub fn contains(self: Rect, px: u16, py: u16) bool {
        return px >= self.x and py >= self.y and px < self.right() and py < self.bottom();
    }

    /// Return the clipped intersection of two rectangles, or `null` if disjoint/empty.
    pub fn intersect(a: Rect, b: Rect) ?Rect {
        if (a.isEmpty() or b.isEmpty()) return null;
        const x0: u32 = @max(a.x, b.x);
        const y0: u32 = @max(a.y, b.y);
        const x1: u32 = @min(a.right(), b.right());
        const y1: u32 = @min(a.bottom(), b.bottom());
        if (x1 <= x0 or y1 <= y0) return null;
        return .{
            .x = @intCast(x0),
            .y = @intCast(y0),
            .w = @intCast(x1 - x0),
            .h = @intCast(y1 - y0),
        };
    }

    /// Return the tight bounding union of two rectangles (ignoring empty operands).
    pub fn unionRect(a: Rect, b: Rect) Rect {
        if (a.isEmpty()) return b;
        if (b.isEmpty()) return a;
        const x0: u16 = @min(a.x, b.x);
        const y0: u16 = @min(a.y, b.y);
        const x1: u32 = @max(a.right(), b.right());
        const y1: u32 = @max(a.bottom(), b.bottom());
        return .{
            .x = x0,
            .y = y0,
            .w = @intCast(x1 - x0),
            .h = @intCast(y1 - y0),
        };
    }

    /// Convert to `ed060khe.Rect`.
    pub fn toPanelRect(self: Rect) ed060khe.Rect {
        return .{ .x = self.x, .y = self.y, .width = self.w, .height = self.h };
    }

    /// Convert from `ed060khe.Rect`.
    pub fn fromPanelRect(r: ed060khe.Rect) Rect {
        return .{ .x = r.x, .y = r.y, .w = r.width, .h = r.height };
    }
};

/// Lightweight zero-heap dirty bounding-box accumulator.
pub const DirtyBounds = struct {
    rect: ?Rect = null,

    pub fn mark(self: *DirtyBounds, r: Rect) void {
        if (r.isEmpty()) return;
        self.rect = if (self.rect) |existing| Rect.unionRect(existing, r) else r;
    }

    pub fn clear(self: *DirtyBounds) void {
        self.rect = null;
    }

    pub fn take(self: *DirtyBounds) ?Rect {
        const out = self.rect;
        self.rect = null;
        return out;
    }
};

/// Errors produced by `blit` surface initialization and transforms.
pub const Error = error{
    ZeroDimensions,
    BufferTooSmall,
    DimensionMismatch,
};

/// Minimum packed 4-bpp row stride in bytes (`ceil(width / 2)`).
pub fn packedStride(width: u16) usize {
    return (@as(usize, width) + 1) / 2;
}

/// Non-owning packed 4-bpp surface with clip rect and dirty-bounds tracking.
pub const Surface = struct {
    pixels: []u8,
    width: u16,
    height: u16,
    stride: usize,
    clip: Rect,
    dirty: DirtyBounds = .{},

    /// Construct a packed 4-bpp surface over caller-owned memory.
    pub fn init(pixels: []u8, width: u16, height: u16) Error!Surface {
        return initWithStride(pixels, width, height, packedStride(width));
    }

    /// Construct a packed 4-bpp surface with an explicit row stride in bytes.
    pub fn initWithStride(pixels: []u8, width: u16, height: u16, stride: usize) Error!Surface {
        if (width == 0 or height == 0) return error.ZeroDimensions;
        const min_stride = packedStride(width);
        if (stride < min_stride) return error.BufferTooSmall;
        const required = (@as(usize, height) - 1) * stride + min_stride;
        if (pixels.len < required) return error.BufferTooSmall;
        return .{
            .pixels = pixels,
            .width = width,
            .height = height,
            .stride = stride,
            .clip = .{ .x = 0, .y = 0, .w = width, .h = height },
        };
    }

    /// Return the full bounds of this surface.
    pub fn bounds(self: *const Surface) Rect {
        return .{ .x = 0, .y = 0, .w = self.width, .h = self.height };
    }

    /// Restrict drawing to `r` intersected with surface bounds.
    pub fn setClip(self: *Surface, r: Rect) void {
        self.clip = Rect.intersect(self.bounds(), r) orelse .{ .x = 0, .y = 0, .w = 0, .h = 0 };
    }

    /// Restore clip rectangle to full surface bounds.
    pub fn resetClip(self: *Surface) void {
        self.clip = self.bounds();
    }

    /// Read a 4-bit pixel (`0..15`) at `(x, y)` (unchecked bounds: caller ensures in bounds).
    pub fn getPixel(self: *const Surface, x: u16, y: u16) u4 {
        const byte = self.pixels[@as(usize, y) * self.stride + (x >> 1)];
        return if ((x & 1) == 0) @truncate(byte >> 4) else @truncate(byte & 0x0F);
    }

    /// Write a single 4-bit pixel respecting `clip` and updating `dirty`.
    pub fn setPixel(self: *Surface, x: u16, y: u16, gray4: u4) void {
        if (!self.clip.contains(x, y)) return;
        self.setPixelUnchecked(x, y, gray4);
        self.dirty.mark(.{ .x = x, .y = y, .w = 1, .h = 1 });
    }

    /// Fast clipped fill using aligned byte `@memset` for even interior spans.
    pub fn fillRect(self: *Surface, r: Rect, gray4: u4) void {
        const clipped = Rect.intersect(self.clip, r) orelse return;
        const pair: u8 = (@as(u8, gray4) << 4) | @as(u8, gray4);
        const x0: usize = clipped.x;
        const x1: usize = @as(usize, clipped.x) + clipped.w;
        const y0: usize = clipped.y;
        const y1: usize = @as(usize, clipped.y) + clipped.h;

        var y = y0;
        while (y < y1) : (y += 1) {
            self.fillSpanUnchecked(y, x0, x1, gray4, pair);
        }
        self.dirty.mark(clipped);
    }

    /// Fill the entire clipped surface with a solid 4-bit gray value.
    pub fn clear(self: *Surface, gray4: u4) void {
        self.fillRect(self.bounds(), gray4);
    }

    /// Draw a clipped horizontal line of length `len`.
    pub fn drawHLine(self: *Surface, x: u16, y: u16, len: u16, gray4: u4) void {
        self.fillRect(.{ .x = x, .y = y, .w = len, .h = 1 }, gray4);
    }

    /// Draw a clipped vertical line of length `len`.
    pub fn drawVLine(self: *Surface, x: u16, y: u16, len: u16, gray4: u4) void {
        self.fillRect(.{ .x = x, .y = y, .w = 1, .h = len }, gray4);
    }

    /// Draw a rectangular border of stroke `thickness` inside `r`.
    pub fn strokeRect(self: *Surface, r: Rect, thickness: u16, gray4: u4) void {
        if (r.isEmpty() or thickness == 0) return;
        const t = @min(thickness, @min(r.w, r.h));
        // Top & bottom bars.
        self.fillRect(.{ .x = r.x, .y = r.y, .w = r.w, .h = t }, gray4);
        if (r.h > t) {
            const bot_h = @min(t, r.h - t);
            self.fillRect(.{ .x = r.x, .y = r.y + r.h - bot_h, .w = r.w, .h = bot_h }, gray4);
        }
        // Left & right pillars between top and bottom bars.
        if (r.h > 2 * t) {
            const mid_h = r.h - 2 * t;
            self.fillRect(.{ .x = r.x, .y = r.y + t, .w = t, .h = mid_h }, gray4);
            if (r.w > t) {
                const right_w = @min(t, r.w - t);
                self.fillRect(.{ .x = r.x + r.w - right_w, .y = r.y + t, .w = right_w, .h = mid_h }, gray4);
            }
        }
    }

    /// Fill a rounded rectangle using pure integer circle insets (zero float/libm).
    pub fn fillRoundedRect(self: *Surface, r: Rect, radius: u16, gray4: u4) void {
        if (r.isEmpty()) return;
        const rad: u16 = @min(radius, @min(r.w / 2, r.h / 2));
        if (rad == 0) {
            self.fillRect(r, gray4);
            return;
        }
        const clipped = Rect.intersect(self.clip, r) orelse return;
        const pair: u8 = (@as(u8, gray4) << 4) | @as(u8, gray4);

        // Middle non-rounded band in one fast aligned block.
        if (r.h > 2 * rad) {
            self.fillRect(.{ .x = r.x, .y = r.y + rad, .w = r.w, .h = r.h - 2 * rad }, gray4);
        }

        // Top and bottom rounded caps scanline by scanline.
        var dy: u16 = 0;
        while (dy < rad) : (dy += 1) {
            const inset = cornerInset(rad, dy);
            const sx: u16 = r.x + inset;
            const sw: u16 = r.w - 2 * inset;
            const top_y: u16 = r.y + dy;
            const bot_y: u16 = r.y + r.h - 1 - dy;

            if (Rect.intersect(self.clip, .{ .x = sx, .y = top_y, .w = sw, .h = 1 })) |s| {
                self.fillSpanUnchecked(s.y, s.x, @as(usize, s.x) + s.w, gray4, pair);
            }
            if (bot_y != top_y) {
                if (Rect.intersect(self.clip, .{ .x = sx, .y = bot_y, .w = sw, .h = 1 })) |s| {
                    self.fillSpanUnchecked(s.y, s.x, @as(usize, s.x) + s.w, gray4, pair);
                }
            }
        }
        self.dirty.mark(clipped);
    }

    /// Stroke a rounded rectangle border of `thickness` inside `r`.
    pub fn strokeRoundedRect(self: *Surface, r: Rect, radius: u16, thickness: u16, gray4: u4) void {
        if (r.isEmpty() or thickness == 0) return;
        const t = @min(thickness, @min(r.w / 2, r.h / 2));
        const rad: u16 = @min(radius, @min(r.w / 2, r.h / 2));
        if (rad == 0) {
            self.strokeRect(r, thickness, gray4);
            return;
        }
        if (t == 0 or r.w <= 2 * t or r.h <= 2 * t) {
            self.fillRoundedRect(r, rad, gray4);
            return;
        }
        const clipped = Rect.intersect(self.clip, r) orelse return;
        const inner_r: Rect = .{
            .x = r.x + t,
            .y = r.y + t,
            .w = r.w - 2 * t,
            .h = r.h - 2 * t,
        };
        const inner_rad: u16 = if (rad > t) rad - t else 0;
        const pair: u8 = (@as(u8, gray4) << 4) | @as(u8, gray4);

        var row_off: u16 = 0;
        while (row_off < r.h) : (row_off += 1) {
            const y: u16 = r.y + row_off;
            if (y < self.clip.y or y >= self.clip.bottom()) continue;

            const outer_inset = roundedRowInset(r.h, rad, row_off);
            const ox0: u16 = r.x + outer_inset;
            const ox1: u16 = r.x + r.w - outer_inset;

            if (y < inner_r.y or y >= inner_r.y + inner_r.h) {
                // Full solid top/bottom border scanline.
                self.fillClippedRow(y, ox0, ox1, gray4, pair);
            } else {
                const inner_off: u16 = y - inner_r.y;
                const inner_inset = roundedRowInset(inner_r.h, inner_rad, inner_off);
                const ix0: u16 = inner_r.x + inner_inset;
                const ix1: u16 = inner_r.x + inner_r.w - inner_inset;
                if (ix0 > ox0) self.fillClippedRow(y, ox0, ix0, gray4, pair);
                if (ox1 > ix1) self.fillClippedRow(y, ix1, ox1, gray4, pair);
            }
        }
        self.dirty.mark(clipped);
    }

    /// Blit a 1-bpp MSB-first glyph or icon mask at `(dst_x, dst_y)` with clipping.
    /// Pixels with mask bit = 1 receive `fg_gray4`; bits = 0 receive `bg_gray4` if non-null.
    pub fn blitMask1bpp(
        self: *Surface,
        dst_x: i32,
        dst_y: i32,
        mask_bits: []const u8,
        mask_stride: usize,
        w: u16,
        h: u16,
        fg_gray4: u4,
        bg_gray4: ?u4,
    ) void {
        if (w == 0 or h == 0 or self.clip.isEmpty()) return;
        const x_start: i32 = @max(dst_x, @as(i32, self.clip.x));
        const y_start: i32 = @max(dst_y, @as(i32, self.clip.y));
        const x_end: i32 = @min(dst_x + @as(i32, w), @as(i32, @intCast(self.clip.right())));
        const y_end: i32 = @min(dst_y + @as(i32, h), @as(i32, @intCast(self.clip.bottom())));
        if (x_end <= x_start or y_end <= y_start) return;

        var py = y_start;
        while (py < y_end) : (py += 1) {
            const sy: usize = @intCast(py - dst_y);
            const row_base = sy * mask_stride;
            if (row_base >= mask_bits.len) break;
            var px = x_start;
            while (px < x_end) : (px += 1) {
                const sx: usize = @intCast(px - dst_x);
                const byte_idx = row_base + (sx >> 3);
                if (byte_idx >= mask_bits.len) continue;
                const bit_shift: u3 = @intCast(7 - (sx & 7));
                const set = ((mask_bits[byte_idx] >> bit_shift) & 1) != 0;
                if (set) {
                    self.setPixelUnchecked(@intCast(px), @intCast(py), fg_gray4);
                } else if (bg_gray4) |bg| {
                    self.setPixelUnchecked(@intCast(px), @intCast(py), bg);
                }
            }
        }
        self.dirty.mark(.{
            .x = @intCast(x_start),
            .y = @intCast(y_start),
            .w = @intCast(x_end - x_start),
            .h = @intCast(y_end - y_start),
        });
    }

    /// Blit a packed 4-bpp sprite/icon/dithered tile with optional color-key transparency.
    pub fn blitGray4Masked(
        self: *Surface,
        dst_x: i32,
        dst_y: i32,
        src_4bpp: []const u8,
        src_stride: usize,
        w: u16,
        h: u16,
        transparent_key: ?u4,
    ) void {
        if (w == 0 or h == 0 or self.clip.isEmpty()) return;
        const x_start: i32 = @max(dst_x, @as(i32, self.clip.x));
        const y_start: i32 = @max(dst_y, @as(i32, self.clip.y));
        const x_end: i32 = @min(dst_x + @as(i32, w), @as(i32, @intCast(self.clip.right())));
        const y_end: i32 = @min(dst_y + @as(i32, h), @as(i32, @intCast(self.clip.bottom())));
        if (x_end <= x_start or y_end <= y_start) return;

        var py = y_start;
        while (py < y_end) : (py += 1) {
            const sy: usize = @intCast(py - dst_y);
            const row_base = sy * src_stride;
            if (row_base >= src_4bpp.len) break;
            var px = x_start;
            while (px < x_end) : (px += 1) {
                const sx: usize = @intCast(px - dst_x);
                const b_idx = row_base + (sx >> 1);
                if (b_idx >= src_4bpp.len) continue;
                const b = src_4bpp[b_idx];
                const gray4: u4 = if ((sx & 1) == 0) @truncate(b >> 4) else @truncate(b & 0x0F);
                if (transparent_key) |key| {
                    if (gray4 == key) continue;
                }
                self.setPixelUnchecked(@intCast(px), @intCast(py), gray4);
            }
        }
        self.dirty.mark(.{
            .x = @intCast(x_start),
            .y = @intCast(y_start),
            .w = @intCast(x_end - x_start),
            .h = @intCast(y_end - y_start),
        });
    }

    /// Expose a full-panel (`1072×1448`) surface as an `ed060khe.FrameSource`.
    pub fn asPanelFrameSource(self: *const Surface) Error!ed060khe.FrameSource {
        if (self.width != ed060khe.width_px or self.height != ed060khe.height_px) {
            return error.DimensionMismatch;
        }
        return .{ .ptr = self, .readRowFn = readPanelRowImpl };
    }

    /// Compute IEEE CRC-32 across all active pixel rows (ignoring trailing stride padding).
    pub fn checksumCrc32(self: *const Surface) u32 {
        const row_bytes = packedStride(self.width);
        var crc: u32 = 0xFFFF_FFFF;
        var y: usize = 0;
        while (y < self.height) : (y += 1) {
            const row = self.pixels[y * self.stride ..][0..row_bytes];
            for (row) |byte| {
                crc ^= byte;
                var bit: u8 = 0;
                while (bit < 8) : (bit += 1) {
                    const mask: u32 = @bitCast(-%@as(i32, @intCast(crc & 1)));
                    crc = (crc >> 1) ^ (0xEDB8_8320 & mask);
                }
            }
        }
        return crc ^ 0xFFFF_FFFF;
    }

    fn readPanelRowImpl(ctx: *const anyopaque, y: u16, out_row: *[ed060khe.packed_row_bytes]u8) void {
        const self: *const Surface = @ptrCast(@alignCast(ctx));
        const src = self.pixels[@as(usize, y) * self.stride ..][0..ed060khe.packed_row_bytes];
        @memcpy(out_row, src);
    }

    fn setPixelUnchecked(self: *Surface, x: u16, y: u16, gray4: u4) void {
        const idx = @as(usize, y) * self.stride + (x >> 1);
        if ((x & 1) == 0) {
            self.pixels[idx] = (self.pixels[idx] & 0x0F) | (@as(u8, gray4) << 4);
        } else {
            self.pixels[idx] = (self.pixels[idx] & 0xF0) | @as(u8, gray4);
        }
    }

    fn fillClippedRow(self: *Surface, y: u16, x0: u16, x1: u16, gray4: u4, pair: u8) void {
        if (x1 <= x0) return;
        const cx0: usize = @max(x0, self.clip.x);
        const cx1: usize = @min(@as(u32, x1), self.clip.right());
        if (cx1 <= cx0) return;
        self.fillSpanUnchecked(y, cx0, cx1, gray4, pair);
    }

    fn fillSpanUnchecked(self: *Surface, y: usize, x0: usize, x1: usize, gray4: u4, pair: u8) void {
        if (x1 <= x0) return;
        const row_base = y * self.stride;
        var cur = x0;
        // Handle leading odd pixel.
        if ((cur & 1) != 0) {
            const idx = row_base + (cur >> 1);
            self.pixels[idx] = (self.pixels[idx] & 0xF0) | @as(u8, gray4);
            cur += 1;
        }
        // Fast aligned byte fill for middle pairs.
        if (cur + 1 < x1) {
            const byte_start = row_base + (cur >> 1);
            const full_bytes = (x1 - cur) >> 1;
            @memset(self.pixels[byte_start..][0..full_bytes], pair);
            cur += full_bytes * 2;
        }
        // Handle trailing odd pixel.
        if (cur < x1) {
            const idx = row_base + (cur >> 1);
            self.pixels[idx] = (self.pixels[idx] & 0x0F) | (@as(u8, gray4) << 4);
        }
    }
};

/// Return the rotated dimensions `(width, height)` for a source size and `Rotation`.
pub fn rotatedDims(w: u16, h: u16, rot: Rotation) struct { w: u16, h: u16 } {
    return switch (rot) {
        .deg0, .deg180 => .{ .w = w, .h = h },
        .deg90, .deg270 => .{ .w = h, .h = w },
    };
}

/// Rotate an entire packed 4-bpp surface (`0`/`90`/`180`/`270` deg clockwise) into `dst`.
pub fn rotateSurface(src: *const Surface, dst: *Surface, rot: Rotation) Error!void {
    const expected = rotatedDims(src.width, src.height, rot);
    if (dst.width != expected.w or dst.height != expected.h) return error.DimensionMismatch;

    if (rot == .deg0 and src.stride == dst.stride and
        dst.clip.x == 0 and dst.clip.y == 0 and dst.clip.w == dst.width and dst.clip.h == dst.height)
    {
        const row_bytes = packedStride(src.width);
        var y: usize = 0;
        while (y < src.height) : (y += 1) {
            @memcpy(
                dst.pixels[y * dst.stride ..][0..row_bytes],
                src.pixels[y * src.stride ..][0..row_bytes],
            );
        }
        dst.dirty.mark(dst.bounds());
        return;
    }

    var y: u16 = 0;
    while (y < src.height) : (y += 1) {
        var x: u16 = 0;
        while (x < src.width) : (x += 1) {
            const px = src.getPixel(x, y);
            const coords = mapRotatedCoord(x, y, src.width, src.height, rot);
            if (dst.clip.contains(coords.x, coords.y)) {
                dst.setPixelUnchecked(coords.x, coords.y, px);
            }
        }
    }
    dst.dirty.mark(dst.clip);
}

/// Blit a packed 4-bpp tile rotated by `rot` into `dst` at `(dst_x, dst_y)` with optional color-key.
pub fn blitRotatedTile(
    dst: *Surface,
    dst_x: i32,
    dst_y: i32,
    tile: *const Surface,
    rot: Rotation,
    transparent_key: ?u4,
) void {
    if (dst.clip.isEmpty()) return;
    const dims = rotatedDims(tile.width, tile.height, rot);
    const x_start: i32 = @max(dst_x, @as(i32, dst.clip.x));
    const y_start: i32 = @max(dst_y, @as(i32, dst.clip.y));
    const x_end: i32 = @min(dst_x + @as(i32, dims.w), @as(i32, @intCast(dst.clip.right())));
    const y_end: i32 = @min(dst_y + @as(i32, dims.h), @as(i32, @intCast(dst.clip.bottom())));
    if (x_end <= x_start or y_end <= y_start) return;

    var sy: u16 = 0;
    while (sy < tile.height) : (sy += 1) {
        var sx: u16 = 0;
        while (sx < tile.width) : (sx += 1) {
            const px = tile.getPixel(sx, sy);
            if (transparent_key) |key| {
                if (px == key) continue;
            }
            const rc = mapRotatedCoord(sx, sy, tile.width, tile.height, rot);
            const dx: i32 = dst_x + @as(i32, rc.x);
            const dy: i32 = dst_y + @as(i32, rc.y);
            if (dx >= x_start and dx < x_end and dy >= y_start and dy < y_end) {
                dst.setPixelUnchecked(@intCast(dx), @intCast(dy), px);
            }
        }
    }
    dst.dirty.mark(.{
        .x = @intCast(x_start),
        .y = @intCast(y_start),
        .w = @intCast(x_end - x_start),
        .h = @intCast(y_end - y_start),
    });
}

fn mapRotatedCoord(x: u16, y: u16, w: u16, h: u16, rot: Rotation) struct { x: u16, y: u16 } {
    return switch (rot) {
        .deg0 => .{ .x = x, .y = y },
        .deg90 => .{ .x = h - 1 - y, .y = x },
        .deg180 => .{ .x = w - 1 - x, .y = h - 1 - y },
        .deg270 => .{ .x = y, .y = w - 1 - x },
    };
}

/// Pure integer rounded-corner horizontal inset at distance `dy < radius` from top/bottom edge.
fn cornerInset(radius: u16, dy: u16) u16 {
    const r: u32 = radius;
    const dist_y: u32 = r - dy;
    const r_sq: u32 = r * r;
    const dy_sq: u32 = (dist_y - 1) * (dist_y - 1);
    if (dy_sq >= r_sq) return radius;
    const rem: u32 = r_sq - dy_sq;
    const dx: u32 = isqrtU32(rem);
    return if (dx >= r) 0 else @intCast(r - dx);
}

fn roundedRowInset(height: u16, radius: u16, row_off: u16) u16 {
    if (radius == 0) return 0;
    if (row_off < radius) return cornerInset(radius, row_off);
    const from_bottom = height - 1 - row_off;
    if (from_bottom < radius) return cornerInset(radius, from_bottom);
    return 0;
}

fn isqrtU32(n: u32) u32 {
    var x: u32 = n;
    var y: u32 = (x + 1) >> 1;
    while (y < x) {
        x = y;
        y = (x + n / x) >> 1;
    }
    return x;
}

test "blit 4-angle tile rotation round-trips bit-identically with exact CRC-32" {
    const w: u16 = 16;
    const h: u16 = 12;
    const row_bytes = comptime packedStride(w);
    const rot_row_bytes = comptime packedStride(h);
    var buf_orig: [h * row_bytes]u8 = @splat(0);
    var orig = try Surface.init(&buf_orig, w, h);

    // Fill asymmetric non-repeating pattern so every angle produces a distinct image.
    for (0..h) |y| {
        for (0..w) |x| {
            orig.setPixel(@intCast(x), @intCast(y), @intCast((x * 3 + y * 5 + 1) & 0x0F));
        }
    }
    const orig_crc = orig.checksumCrc32();

    // 0-degree copy matches exact CRC.
    var buf0: [h * row_bytes]u8 = @splat(0);
    var s0 = try Surface.init(&buf0, w, h);
    try rotateSurface(&orig, &s0, .deg0);
    try std.testing.expectEqual(orig_crc, s0.checksumCrc32());

    // 90 -> 90 -> 90 -> 90 clockwise round-trip restores exact CRC.
    var b90: [w * rot_row_bytes]u8 = @splat(0);
    var s90 = try Surface.init(&b90, h, w);
    var b180: [h * row_bytes]u8 = @splat(0);
    var s180 = try Surface.init(&b180, w, h);
    var b270: [w * rot_row_bytes]u8 = @splat(0);
    var s270 = try Surface.init(&b270, h, w);
    var b360: [h * row_bytes]u8 = @splat(0);
    var s360 = try Surface.init(&b360, w, h);

    try rotateSurface(&orig, &s90, .deg90);
    try rotateSurface(&s90, &s180, .deg90);
    try rotateSurface(&s180, &s270, .deg90);
    try rotateSurface(&s270, &s360, .deg90);

    try std.testing.expect(s90.checksumCrc32() != orig_crc);
    try std.testing.expect(s180.checksumCrc32() != orig_crc);
    try std.testing.expect(s270.checksumCrc32() != orig_crc);
    try std.testing.expectEqual(orig_crc, s360.checksumCrc32());

    // Direct 180 and 270 match chained 90-degree rotations bit-for-bit.
    var b180_direct: [h * row_bytes]u8 = @splat(0);
    var s180_direct = try Surface.init(&b180_direct, w, h);
    try rotateSurface(&orig, &s180_direct, .deg180);
    try std.testing.expectEqual(s180.checksumCrc32(), s180_direct.checksumCrc32());

    var b270_direct: [w * rot_row_bytes]u8 = @splat(0);
    var s270_direct = try Surface.init(&b270_direct, h, w);
    try rotateSurface(&orig, &s270_direct, .deg270);
    try std.testing.expectEqual(s270.checksumCrc32(), s270_direct.checksumCrc32());

    // Dimension mismatch rejected cleanly.
    try std.testing.expectError(error.DimensionMismatch, rotateSurface(&orig, &s0, .deg90));
}

test "blit fast aligned fills, rounded rects/borders, masked glyph blit, clipping, and dirty union" {
    const w: u16 = 32;
    const h: u16 = 24;
    const row_bytes = comptime packedStride(w);
    var buf: [h * row_bytes]u8 = @splat(0xFF); // white
    var surf = try Surface.init(&buf, w, h);
    surf.dirty.clear();

    // Clip to interior [4..28) x [2..22) and verify out-of-clip writes are ignored.
    surf.setClip(.{ .x = 4, .y = 2, .w = 24, .h = 20 });
    surf.fillRect(.{ .x = 0, .y = 0, .w = 10, .h = 6 }, 5);
    try std.testing.expectEqual(@as(u4, 15), surf.getPixel(0, 0)); // outside clip untouched
    try std.testing.expectEqual(@as(u4, 5), surf.getPixel(4, 2)); // inside clip filled
    try std.testing.expectEqual(@as(u4, 5), surf.getPixel(9, 5));
    try std.testing.expectEqual(@as(?Rect, .{ .x = 4, .y = 2, .w = 6, .h = 4 }), surf.dirty.rect);

    // Odd-start / odd-width aligned fill + dirty-rect union.
    surf.resetClip();
    surf.fillRect(.{ .x = 13, .y = 10, .w = 7, .h = 3 }, 2);
    for (13..20) |x| {
        try std.testing.expectEqual(@as(u4, 2), surf.getPixel(@intCast(x), 11));
    }
    try std.testing.expectEqual(@as(u4, 15), surf.getPixel(12, 11));
    try std.testing.expectEqual(@as(u4, 15), surf.getPixel(20, 11));
    try std.testing.expectEqual(@as(?Rect, .{ .x = 4, .y = 2, .w = 16, .h = 11 }), surf.dirty.take());
    try std.testing.expectEqual(@as(?Rect, null), surf.dirty.rect);

    // Rounded rect leaves extreme corner pixel untouched while filling interior.
    surf.clear(15);
    surf.fillRoundedRect(.{ .x = 2, .y = 2, .w = 20, .h = 16 }, 5, 3);
    try std.testing.expectEqual(@as(u4, 15), surf.getPixel(2, 2)); // corner clipped by radius
    try std.testing.expectEqual(@as(u4, 3), surf.getPixel(12, 10)); // center filled

    // Stroke rounded border leaves center white while drawing border ring.
    surf.clear(15);
    surf.strokeRoundedRect(.{ .x = 2, .y = 2, .w = 20, .h = 16 }, 4, 2, 0);
    try std.testing.expectEqual(@as(u4, 15), surf.getPixel(2, 2));
    try std.testing.expectEqual(@as(u4, 0), surf.getPixel(12, 2));
    try std.testing.expectEqual(@as(u4, 15), surf.getPixel(12, 10));

    // Masked 1-bpp glyph blit with negative coordinate clipping.
    surf.clear(15);
    const glyph_mask = [_]u8{
        0b1111_0000,
        0b1001_0000,
        0b1111_0000,
    };
    surf.blitMask1bpp(-1, 0, &glyph_mask, 1, 4, 3, 0, null);
    try std.testing.expectEqual(@as(u4, 0), surf.getPixel(0, 0));
    try std.testing.expectEqual(@as(u4, 15), surf.getPixel(0, 1)); // transparent bit 0
    try std.testing.expectEqual(@as(u4, 0), surf.getPixel(2, 1));

    // Confirm rotated tile blit honors transparent key.
    var tile_buf: [2 * packedStride(2)]u8 = @splat(0x0F); // (0,0)=0, (1,0)=15, (0,1)=0, (1,1)=15
    const tile = try Surface.init(&tile_buf, 2, 2);
    surf.clear(8);
    blitRotatedTile(&surf, 10, 10, &tile, .deg90, 15);
    try std.testing.expectEqual(@as(u4, 0), surf.getPixel(10, 10));
    try std.testing.expectEqual(@as(u4, 0), surf.getPixel(11, 10));
    try std.testing.expectEqual(@as(u4, 8), surf.getPixel(10, 11)); // transparent key preserved bg=8
    _ = lut.crc32(&buf);
}
