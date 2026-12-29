//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Host RGBA backend (RA8FW-950): an argb8888 surface that desktop GUI apps
//! draw widgets into, with solid and blended fills, lines, glyph coverage,
//! unscaled blits and a clip stack. SDL or any other window only presents
//! its pixels. Colours come in as 0xRRGGBB the way the widget Paint table
//! passes them; every stored pixel is opaque (alpha byte 0xFF), and a
//! blended draw composites source-over onto what is already there.

const std = @import("std");
const blit_formats = @import("surface_blit.zig");
const text = @import("text.zig");

pub const Format = blit_formats.Format;

/// Storage / panel format advertised by a canvas or Surface backend.
pub const PixelFormat = enum(u8) {
    gray4 = 0,
    gray8 = 1,
    rgb565 = 2,
    rgb888 = 3,
    argb8888 = 4,
};

/// Per-canvas capability flags describing native target support rather than a
/// lowest common denominator (gray4 + dither on e-ink vs colour + alpha on desktop).
pub const Capabilities = struct {
    pixel_format: PixelFormat,
    color: bool = false,
    alpha: bool = false,
    gray4: bool = false,
    dither: bool = false,
    line: bool = false,
    blit: bool = false,
    clip: bool = false,

    pub const desktop_argb8888: Capabilities = .{
        .pixel_format = .argb8888,
        .color = true,
        .alpha = true,
        .gray4 = false,
        .dither = false,
        .line = true,
        .blit = true,
        .clip = true,
    };

    pub const eink_gray4: Capabilities = .{
        .pixel_format = .gray4,
        .color = false,
        .alpha = false,
        .gray4 = true,
        .dither = true,
        .line = true,
        .blit = true,
        .clip = true,
    };
};

/// A rectangle in surface pixels.
pub const Rect = struct {
    x: i32,
    y: i32,
    w: i32,
    h: i32,

    /// The overlap of two rectangles; zero-sized when they do not meet.
    pub fn intersect(a: Rect, b: Rect) Rect {
        const x0 = @max(a.x, b.x);
        const y0 = @max(a.y, b.y);
        if (a.w <= 0 or a.h <= 0 or b.w <= 0 or b.h <= 0) {
            return .{ .x = x0, .y = y0, .w = 0, .h = 0 };
        }
        const x1 = @min(@as(i64, a.x) + @as(i64, a.w), @as(i64, b.x) + @as(i64, b.w));
        const y1 = @min(@as(i64, a.y) + @as(i64, a.h), @as(i64, b.y) + @as(i64, b.h));
        const w_i64 = @max(x1 - @as(i64, x0), 0);
        const h_i64 = @max(y1 - @as(i64, y0), 0);
        if (w_i64 == 0 or h_i64 == 0) {
            return .{ .x = x0, .y = y0, .w = 0, .h = 0 };
        }
        return .{
            .x = x0,
            .y = y0,
            .w = @intCast(@min(w_i64, std.math.maxInt(i32))),
            .h = @intCast(@min(h_i64, std.math.maxInt(i32))),
        };
    }

    pub fn contains(self: Rect, x: i32, y: i32) bool {
        if (self.w <= 0 or self.h <= 0) return false;
        return x >= self.x and y >= self.y and
            @as(i64, x) < @as(i64, self.x) + @as(i64, self.w) and
            @as(i64, y) < @as(i64, self.y) + @as(i64, self.h);
    }
};

/// How deep pushClip nests before further pushes only narrow the top.
pub const clip_depth = 16;

const opaque_alpha: u32 = 0xFF00_0000;

/// Bounded clip-rect stack shared by host RGBA and panel gray4 surfaces.
pub const ClipStack = struct {
    clips: [clip_depth]Rect = undefined,
    depth: u8 = 0,
    overflow: u32 = 0,

    pub fn current(self: *const ClipStack, surface_bounds: Rect) Rect {
        return if (self.depth == 0) surface_bounds else self.clips[self.depth - 1];
    }

    pub fn push(self: *ClipStack, surface_bounds: Rect, rect: Rect) void {
        const next = self.current(surface_bounds).intersect(rect);
        if (self.depth == clip_depth) {
            self.overflow += 1;
            self.clips[clip_depth - 1] = next;
            return;
        }
        self.clips[self.depth] = next;
        self.depth += 1;
    }

    pub fn pop(self: *ClipStack) void {
        if (self.overflow > 0) {
            self.overflow -= 1;
            return;
        }
        if (self.depth > 0) self.depth -= 1;
    }
};

/// Bresenham integer line walker calling `plotFn(ctx, x, y, color)` on each pixel.
pub fn walkLine(
    ctx: anytype,
    comptime plotFn: fn (@TypeOf(ctx), i32, i32, u32) void,
    x0: i32,
    y0: i32,
    x1: i32,
    y1: i32,
    color: u32,
) void {
    const dx: i64 = @intCast(@abs(@as(i64, x1) - x0));
    const dy: i64 = -@as(i64, @intCast(@abs(@as(i64, y1) - y0)));
    const sx: i32 = if (x0 < x1) 1 else -1;
    const sy: i32 = if (y0 < y1) 1 else -1;
    var err = dx + dy;
    var x = x0;
    var y = y0;
    while (true) {
        plotFn(ctx, x, y, color);
        if (x == x1 and y == y1) return;
        const twice = 2 * err;
        if (twice >= dy) {
            err += dy;
            x += sx;
        }
        if (twice <= dx) {
            err += dx;
            y += sy;
        }
    }
}

pub const Surface = struct {
    width: u32,
    height: u32,
    /// Row-major argb8888, `width * height` long.
    pixels: []u32,
    clip_stack: ClipStack = .{},

    pub fn init(allocator: std.mem.Allocator, width: u32, height: u32, background: u32) !Surface {
        if (width == 0 or height == 0 or width > std.math.maxInt(i32) or height > std.math.maxInt(i32)) {
            return error.InvalidDimensions;
        }
        const pixels = try allocator.alloc(u32, try std.math.mul(usize, width, height));
        @memset(pixels, opaque_alpha | (background & 0xFF_FFFF));
        return .{ .width = width, .height = height, .pixels = pixels };
    }

    pub fn deinit(self: *Surface, allocator: std.mem.Allocator) void {
        allocator.free(self.pixels);
        self.* = undefined;
    }

    /// The whole surface.
    pub fn bounds(self: *const Surface) Rect {
        return .{ .x = 0, .y = 0, .w = @intCast(self.width), .h = @intCast(self.height) };
    }

    /// Where draws land now: the innermost clip, inside the surface.
    pub fn clip(self: *const Surface) Rect {
        return self.clip_stack.current(self.bounds());
    }

    /// Clip later draws to `rect` inside the current clip.
    pub fn pushClip(self: *Surface, rect: Rect) void {
        self.clip_stack.push(self.bounds(), rect);
    }

    /// Restore the clip from before the matching pushClip. An overflowed
    /// push leaves the narrowed top in place.
    pub fn popClip(self: *Surface) void {
        self.clip_stack.pop();
    }

    /// The pixel at (`x`, `y`) as argb8888.
    pub fn at(self: *const Surface, x: u32, y: u32) u32 {
        return self.pixels[@as(usize, y) * self.width + x];
    }

    /// Capabilities of this argb8888 destination surface.
    pub fn capabilities(self: *const Surface) Capabilities {
        _ = self;
        return Capabilities.desktop_argb8888;
    }

    /// Native pixel format stored in this surface.
    pub fn pixelFormat(self: *const Surface) PixelFormat {
        return self.capabilities().pixel_format;
    }

    fn plotCallback(user: ?*anyopaque, x: i32, y: i32, color: u32) void {
        const self: *Surface = @ptrCast(@alignCast(user orelse return));
        self.plot(x, y, color);
    }

    /// Draw a sans 8x16 string clipped to the active clip stack.
    pub fn drawText(self: *Surface, str: [*:0]const u8, x: i32, y: i32, fg: u32, bg: u32) void {
        text.drawSans(str, x, y, fg, bg, @ptrCast(self), plotCallback);
    }

    /// Draw text in the selected face clipped to the active clip stack.
    pub fn drawTextFace(self: *Surface, str: [*:0]const u8, x: i32, y: i32, family: text.Face, fg: u32, bg: u32) void {
        if (family == .serif) {
            text.drawSerif(str, x, y, fg, bg, @ptrCast(self), plotCallback);
        } else {
            text.drawSans(str, x, y, fg, bg, @ptrCast(self), plotCallback);
        }
    }

    /// Draw text with face, weight, and size clipped to the active clip stack.
    pub fn drawTextStyle(
        self: *Surface,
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

    /// Measure a single-line run in `family`.
    pub fn measureText(str: [*:0]const u8, family: text.Face) text.Extent {
        return text.measure(str, family);
    }

    /// Measure a single-line run in `family` and `stroke`.
    pub fn measureTextWeight(str: [*:0]const u8, family: text.Face, stroke: text.Weight) text.Extent {
        return text.measureWeight(str, family, stroke);
    }

    /// Measure a single-line run using full style selection.
    pub fn measureTextStyle(str: [*:0]const u8, family: text.Face, stroke: text.Weight, size: u8) text.Extent {
        return text.measureStyle(str, family, stroke, size);
    }

    fn index(self: *const Surface, x: i32, y: i32) usize {
        return @as(usize, @intCast(y)) * self.width + @as(usize, @intCast(x));
    }

    /// Paint one pixel solid, if it is inside the clip.
    pub fn plot(self: *Surface, x: i32, y: i32, color: u32) void {
        if (!self.clip().contains(x, y)) return;
        self.pixels[self.index(x, y)] = opaque_alpha | (color & 0xFF_FFFF);
    }

    /// Composite `color` at `alpha` (0 to 255) over one pixel, if inside
    /// the clip. Glyph coverage goes through here.
    pub fn blend(self: *Surface, x: i32, y: i32, color: u32, alpha: u8) void {
        if (alpha == 0 or !self.clip().contains(x, y)) return;
        const slot = &self.pixels[self.index(x, y)];
        slot.* = over(slot.*, color, alpha);
    }

    /// Fill `rect` solid inside the clip.
    pub fn fill(self: *Surface, rect: Rect, color: u32) void {
        const area = self.clip().intersect(rect);
        if (area.w == 0 or area.h == 0) return;
        const value = opaque_alpha | (color & 0xFF_FFFF);
        var y = area.y;
        while (y < area.y + area.h) : (y += 1) {
            const start = self.index(area.x, y);
            @memset(self.pixels[start .. start + @as(usize, @intCast(area.w))], value);
        }
    }

    /// Fill `rect` with `color` at `alpha`, source-over, inside the clip.
    pub fn fillAlpha(self: *Surface, rect: Rect, color: u32, alpha: u8) void {
        if (alpha == 0xFF) return self.fill(rect, color);
        if (alpha == 0) return;
        const area = self.clip().intersect(rect);
        if (area.w == 0 or area.h == 0) return;
        var y = area.y;
        while (y < area.y + area.h) : (y += 1) {
            const start = self.index(area.x, y);
            for (self.pixels[start .. start + @as(usize, @intCast(area.w))]) |*slot| slot.* = over(slot.*, color, alpha);
        }
    }

    /// A one-pixel line from (`x0`, `y0`) to (`x1`, `y1`), both ends drawn.
    pub fn line(self: *Surface, x0: i32, y0: i32, x1: i32, y1: i32, color: u32) void {
        walkLine(self, Surface.plot, x0, y0, x1, y1, color);
    }

    /// Copy `rect`'s worth of `format` pixels, rows `stride` bytes apart,
    /// to `rect` unscaled. argb8888 sources composite by their own alpha;
    /// the others are opaque.
    pub fn blit(self: *Surface, rect: Rect, pixels: []const u8, stride: usize, format: Format) void {
        const area = self.clip().intersect(rect);
        if (area.w == 0 or area.h == 0) return;

        const w: usize = @intCast(area.w);
        const h: usize = @intCast(area.h);
        const sx0: usize = @intCast(@as(i64, area.x) - @as(i64, rect.x));
        const sy0: usize = @intCast(@as(i64, area.y) - @as(i64, rect.y));
        const dst_x0: usize = @intCast(area.x);
        const dst_y0: usize = @intCast(area.y);
        const dst_stride: usize = self.width;

        switch (format) {
            .gray8 => {
                var row: usize = 0;
                while (row < h) : (row += 1) {
                    const row_off = std.math.mul(usize, sy0 + row, stride) catch continue;
                    const row_start = std.math.add(usize, row_off, sx0) catch continue;
                    if (row_start >= pixels.len) continue;
                    const count = @min(w, pixels.len - row_start);
                    const dst_row = self.pixels[(dst_y0 + row) * dst_stride + dst_x0 ..][0..count];
                    const src_row = pixels[row_start..][0..count];
                    for (dst_row, src_row) |*slot, g| {
                        slot.* = opaque_alpha | (@as(u32, g) * 0x01_0101);
                    }
                }
            },
            .rgb565 => {
                const col_off0 = std.math.mul(usize, sx0, 2) catch return;
                var row: usize = 0;
                while (row < h) : (row += 1) {
                    const row_off = std.math.mul(usize, sy0 + row, stride) catch continue;
                    const row_start = std.math.add(usize, row_off, col_off0) catch continue;
                    if (row_start >= pixels.len) continue;
                    const count = @min(w, (pixels.len - row_start) >> 1);
                    const dst_row = self.pixels[(dst_y0 + row) * dst_stride + dst_x0 ..][0..count];
                    const src_row = pixels[row_start..];
                    var i: usize = 0;
                    var off: usize = 0;
                    while (i < count) : ({
                        i += 1;
                        off += 2;
                    }) {
                        const raw: u16 = @as(u16, src_row[off]) | (@as(u16, src_row[off + 1]) << 8);
                        dst_row[i] = blit_formats.widen565(raw);
                    }
                }
            },
            .rgb888 => {
                const col_off0 = std.math.mul(usize, sx0, 3) catch return;
                var row: usize = 0;
                while (row < h) : (row += 1) {
                    const row_off = std.math.mul(usize, sy0 + row, stride) catch continue;
                    const row_start = std.math.add(usize, row_off, col_off0) catch continue;
                    if (row_start >= pixels.len) continue;
                    const count = @min(w, (pixels.len - row_start) / 3);
                    const dst_row = self.pixels[(dst_y0 + row) * dst_stride + dst_x0 ..][0..count];
                    const src_row = pixels[row_start..];
                    var i: usize = 0;
                    var off: usize = 0;
                    while (i < count) : ({
                        i += 1;
                        off += 3;
                    }) {
                        dst_row[i] = opaque_alpha |
                            (@as(u32, src_row[off + 2]) << 16) |
                            (@as(u32, src_row[off + 1]) << 8) |
                            @as(u32, src_row[off]);
                    }
                }
            },
            .argb8888 => {
                const col_off0 = std.math.mul(usize, sx0, 4) catch return;
                var row: usize = 0;
                while (row < h) : (row += 1) {
                    const row_off = std.math.mul(usize, sy0 + row, stride) catch continue;
                    const row_start = std.math.add(usize, row_off, col_off0) catch continue;
                    if (row_start >= pixels.len) continue;
                    const count = @min(w, (pixels.len - row_start) >> 2);
                    const dst_row = self.pixels[(dst_y0 + row) * dst_stride + dst_x0 ..][0..count];
                    const src_row = pixels[row_start..];
                    var i: usize = 0;
                    var off: usize = 0;
                    while (i < count) : ({
                        i += 1;
                        off += 4;
                    }) {
                        const alpha = src_row[off + 3];
                        if (alpha == 0) continue;
                        const rgb: u32 = (@as(u32, src_row[off + 2]) << 16) |
                            (@as(u32, src_row[off + 1]) << 8) |
                            @as(u32, src_row[off]);
                        if (alpha == 0xFF) {
                            dst_row[i] = opaque_alpha | rgb;
                        } else {
                            dst_row[i] = over(dst_row[i], rgb, alpha);
                        }
                    }
                }
            },
        }
    }

    /// The surface as a binary PPM (P6), alpha dropped, for goldens.
    pub fn ppm(self: *const Surface, allocator: std.mem.Allocator) ![]u8 {
        var header_buffer: [32]u8 = undefined;
        const header = try std.fmt.bufPrint(&header_buffer, "P6\n{d} {d}\n255\n", .{ self.width, self.height });
        const result = try allocator.alloc(u8, header.len + self.pixels.len * 3);
        @memcpy(result[0..header.len], header);
        for (self.pixels, 0..) |pixel, i| {
            const out = result[header.len + i * 3 ..][0..3];
            out.* = .{ @truncate(pixel >> 16), @truncate(pixel >> 8), @truncate(pixel) };
        }
        return result;
    }
};

/// `color` at `alpha` composited source-over onto opaque `under`.
/// Uses exact shift-add division `(v + 128 + ((v + 128) >> 8)) >> 8`, which
/// equals `(v + 127) / 255` for every `v` in `0..65025`.
pub fn over(under: u32, color: u32, alpha: u8) u32 {
    if (alpha == 0xFF) return opaque_alpha | (color & 0xFF_FFFF);
    if (alpha == 0) return opaque_alpha | (under & 0xFF_FFFF);
    const a: u32 = alpha;
    const inv_a: u32 = 255 - a;
    const rb = (color & 0x00FF_00FF) * a + (under & 0x00FF_00FF) * inv_a + 0x0080_0080;
    const rb_out = ((rb + ((rb >> 8) & 0x00FF_00FF)) >> 8) & 0x00FF_00FF;
    const g = ((color >> 8) & 0xFF) * a + ((under >> 8) & 0xFF) * inv_a + 128;
    const g_out = (g + (g >> 8)) & 0x0000_FF00;
    return opaque_alpha | rb_out | g_out;
}

const white: u32 = 0xFFFFFF;

fn surface(w: u32, h: u32) !Surface {
    return Surface.init(std.testing.allocator, w, h, white);
}

test "a new surface is the opaque background and refuses a zero size" {
    var s = try surface(3, 2);
    defer s.deinit(std.testing.allocator);
    for (s.pixels) |pixel| try std.testing.expectEqual(@as(u32, 0xFFFF_FFFF), pixel);
    try std.testing.expectError(error.InvalidDimensions, Surface.init(std.testing.allocator, 0, 4, white));
}

test "a fill stays inside the surface and stores opaque pixels" {
    var s = try surface(4, 4);
    defer s.deinit(std.testing.allocator);
    s.fill(.{ .x = -2, .y = 2, .w = 4, .h = 9 }, 0xAB112233);
    try std.testing.expectEqual(@as(u32, 0xFF11_2233), s.at(1, 3));
    try std.testing.expectEqual(@as(u32, 0xFFFF_FFFF), s.at(2, 3));
    try std.testing.expectEqual(@as(u32, 0xFFFF_FFFF), s.at(1, 1));
}

test "a blended fill composites source-over" {
    var s = try surface(2, 1);
    defer s.deinit(std.testing.allocator);
    s.fill(s.bounds(), 0x000000);
    s.fillAlpha(.{ .x = 0, .y = 0, .w = 1, .h = 1 }, 0xFF8000, 128);
    try std.testing.expectEqual(@as(u32, 0xFF80_4000), s.at(0, 0));
    s.fillAlpha(.{ .x = 1, .y = 0, .w = 1, .h = 1 }, 0xFFFFFF, 0);
    try std.testing.expectEqual(@as(u32, 0xFF00_0000), s.at(1, 0));
    try std.testing.expectEqual(@as(u32, 0xFF12_3456), over(0xFF00_0000, 0x123456, 255));
}

test "a line draws both ends and a diagonal one pixel a step" {
    var s = try surface(5, 5);
    defer s.deinit(std.testing.allocator);
    s.line(4, 4, 0, 0, 0x000000);
    var y: u32 = 0;
    while (y < 5) : (y += 1) try std.testing.expectEqual(@as(u32, 0xFF00_0000), s.at(y, y));
    try std.testing.expectEqual(@as(u32, 0xFFFF_FFFF), s.at(1, 0));
}

test "clips nest, narrow, and pop back" {
    var s = try surface(8, 8);
    defer s.deinit(std.testing.allocator);
    s.pushClip(.{ .x = 2, .y = 2, .w = 4, .h = 4 });
    s.pushClip(.{ .x = 4, .y = 0, .w = 8, .h = 8 });
    try std.testing.expectEqual(Rect{ .x = 4, .y = 2, .w = 2, .h = 4 }, s.clip());
    s.fill(s.bounds(), 0x000000);
    try std.testing.expectEqual(@as(u32, 0xFF00_0000), s.at(5, 5));
    try std.testing.expectEqual(@as(u32, 0xFFFF_FFFF), s.at(3, 3));
    s.popClip();
    s.plot(3, 3, 0x000000);
    try std.testing.expectEqual(@as(u32, 0xFF00_0000), s.at(3, 3));
    s.popClip();
    try std.testing.expectEqual(s.bounds(), s.clip());
    s.popClip();
    try std.testing.expectEqual(s.bounds(), s.clip());
}

test "pushes past the clip depth stay balanced" {
    var s = try surface(8, 8);
    defer s.deinit(std.testing.allocator);
    var i: usize = 0;
    while (i < clip_depth + 3) : (i += 1) s.pushClip(.{ .x = 1, .y = 1, .w = 6, .h = 6 });
    i = 0;
    while (i < clip_depth + 3) : (i += 1) s.popClip();
    try std.testing.expectEqual(s.bounds(), s.clip());
}

test "glyph coverage blends and skips zero coverage" {
    var s = try surface(2, 1);
    defer s.deinit(std.testing.allocator);
    s.blend(0, 0, 0x000000, 255);
    s.blend(1, 0, 0x000000, 0);
    try std.testing.expectEqual(@as(u32, 0xFF00_0000), s.at(0, 0));
    try std.testing.expectEqual(@as(u32, 0xFFFF_FFFF), s.at(1, 0));
    s.blend(1, 0, 0x000000, 85);
    try std.testing.expectEqual(@as(u32, 0xFFAA_AAAA), s.at(1, 0));
}

test "blits read every source format and argb composites by its alpha" {
    var s = try surface(4, 1);
    defer s.deinit(std.testing.allocator);
    s.blit(.{ .x = 0, .y = 0, .w = 1, .h = 1 }, &.{0x40}, 1, .gray8);
    s.blit(.{ .x = 1, .y = 0, .w = 1, .h = 1 }, &.{ 0x00, 0xF8 }, 2, .rgb565);
    s.blit(.{ .x = 2, .y = 0, .w = 1, .h = 1 }, &.{ 0x03, 0x02, 0x01 }, 3, .rgb888);
    s.blit(.{ .x = 3, .y = 0, .w = 1, .h = 1 }, &.{ 0x00, 0x00, 0x00, 0x00 }, 4, .argb8888);
    try std.testing.expectEqual(@as(u32, 0xFF40_4040), s.at(0, 0));
    try std.testing.expectEqual(@as(u32, 0xFFFF_0000), s.at(1, 0));
    try std.testing.expectEqual(@as(u32, 0xFF01_0203), s.at(2, 0));
    try std.testing.expectEqual(@as(u32, 0xFFFF_FFFF), s.at(3, 0));
}

test "a blit is clipped and a short source stops instead of overrunning" {
    var s = try surface(3, 2);
    defer s.deinit(std.testing.allocator);
    s.pushClip(.{ .x = 0, .y = 0, .w = 3, .h = 1 });
    const source = [_]u8{ 0, 0, 0, 0, 0, 0 };
    s.blit(.{ .x = 0, .y = 0, .w = 3, .h = 2 }, &source, 3, .gray8);
    s.popClip();
    try std.testing.expectEqual(@as(u32, 0xFF00_0000), s.at(2, 0));
    try std.testing.expectEqual(@as(u32, 0xFFFF_FFFF), s.at(0, 1));
    s.blit(.{ .x = 0, .y = 1, .w = 3, .h = 1 }, source[0..2], 3, .gray8);
    try std.testing.expectEqual(@as(u32, 0xFF00_0000), s.at(1, 1));
    try std.testing.expectEqual(@as(u32, 0xFFFF_FFFF), s.at(2, 1));
}

test "the PPM is a P6 header and RGB triples" {
    var s = try surface(2, 1);
    defer s.deinit(std.testing.allocator);
    s.plot(1, 0, 0x102030);
    const out = try s.ppm(std.testing.allocator);
    defer std.testing.allocator.free(out);
    try std.testing.expectEqualSlices(u8, "P6\n2 1\n255\n\xff\xff\xff\x10\x20\x30", out);
}

test "surface capabilities advertise argb8888 colour and alpha distinct from eink gray4" {
    var s = try surface(4, 4);
    defer s.deinit(std.testing.allocator);

    const desktop = s.capabilities();
    try std.testing.expectEqual(PixelFormat.argb8888, s.pixelFormat());
    try std.testing.expectEqual(PixelFormat.argb8888, desktop.pixel_format);
    try std.testing.expect(desktop.color);
    try std.testing.expect(desktop.alpha);
    try std.testing.expect(!desktop.gray4);
    try std.testing.expect(!desktop.dither);
    try std.testing.expect(desktop.line and desktop.blit and desktop.clip);

    const eink = Capabilities.eink_gray4;
    try std.testing.expectEqual(PixelFormat.gray4, eink.pixel_format);
    try std.testing.expect(!eink.color);
    try std.testing.expect(!eink.alpha);
    try std.testing.expect(eink.gray4);
    try std.testing.expect(eink.dither);
    try std.testing.expect(eink.line and eink.blit and eink.clip);
}

test "surface text ops measure and clip drawText calls cleanly" {
    var s = try surface(40, 24);
    defer s.deinit(std.testing.allocator);

    const sans_ext = Surface.measureText("RA", .sans);
    try std.testing.expectEqual(@as(u32, 16), sans_ext.width);
    try std.testing.expectEqual(@as(u32, 16), sans_ext.height);
    const bold_ext = Surface.measureTextWeight("RA", .sans, .bold);
    try std.testing.expectEqual(@as(u32, 17), bold_ext.width);
    const styled_ext = Surface.measureTextStyle("RA", .sans, .regular, 9);
    try std.testing.expect(styled_ext.width > 0 and styled_ext.height > 0);

    s.pushClip(.{ .x = 0, .y = 0, .w = 8, .h = 16 });
    s.drawText("RA", 0, 0, 0x112233, 0x445566);
    s.popClip();

    // First glyph ('R') sits in columns 0..7 and was painted; second ('A') in 8..15 stayed white.
    var left_painted: usize = 0;
    var y: u32 = 0;
    while (y < 16) : (y += 1) {
        var x: u32 = 0;
        while (x < 8) : (x += 1) {
            if (s.at(x, y) != 0xFFFF_FFFF) left_painted += 1;
        }
        x = 8;
        while (x < 16) : (x += 1) {
            try std.testing.expectEqual(@as(u32, 0xFFFF_FFFF), s.at(x, y));
        }
    }
    try std.testing.expect(left_painted > 0);

    s.drawTextFace("B", 16, 0, .serif, 0x000000, white);
    s.drawTextStyle("C", 28, 0, .sans, .bold, 9, 0x000000, white);
    var right_ink: usize = 0;
    y = 0;
    while (y < 24) : (y += 1) {
        var x: u32 = 16;
        while (x < 40) : (x += 1) {
            if (s.at(x, y) != 0xFFFF_FFFF) right_ink += 1;
        }
    }
    try std.testing.expect(right_ink > 0);
}

test "rect intersect and contains handle extreme coordinates without overflow" {
    const a: Rect = .{ .x = 1000, .y = 0, .w = 100, .h = 100 };
    const b: Rect = .{ .x = std.math.minInt(i32), .y = 0, .w = 10, .h = 10 };
    const empty = a.intersect(b);
    try std.testing.expectEqual(@as(i32, 0), empty.w);
    try std.testing.expectEqual(@as(i32, 0), empty.h);

    const wide: Rect = .{ .x = 1000, .y = 0, .w = std.math.maxInt(i32), .h = 10 };
    try std.testing.expect(wide.contains(std.math.maxInt(i32), 5));
    try std.testing.expect(!wide.contains(999, 5));

    try std.testing.expectEqual(@as(?u32, null), blit_formats.read(&.{ 1, 2, 3, 4 }, std.math.maxInt(usize), .argb8888));
    try std.testing.expectError(error.InvalidDimensions, Surface.init(std.testing.allocator, @as(u32, std.math.maxInt(i32)) + 1, 1, white));

    var s = try surface(4, 4);
    defer s.deinit(std.testing.allocator);
    s.fillAlpha(.{ .x = 1000, .y = 0, .w = 10, .h = 4 }, 0x000000, 128);
    try std.testing.expectEqual(@as(u32, 0xFFFF_FFFF), s.at(0, 0));
}

test "over shift-add matches exact division by 255 across full channel range" {
    const samples = [_]u8{ 0, 1, 2, 17, 64, 127, 128, 129, 200, 253, 254, 255 };
    var a: u32 = 0;
    while (a <= 255) : (a += 1) {
        const alpha: u8 = @intCast(a);
        for (samples) |tr| {
            for (samples) |br| {
                const under: u32 = 0xFF00_0000 | (@as(u32, br) << 16) | (@as(u32, 255 - br) << 8) | br;
                const color: u32 = (@as(u32, tr) << 16) | (@as(u32, 255 - tr) << 8) | tr;
                var expected: u32 = 0xFF00_0000;
                inline for (.{ 16, 8, 0 }) |shift| {
                    const top = (color >> shift) & 0xFF;
                    const bot = (under >> shift) & 0xFF;
                    const mixed = (top * a + bot * (255 - a) + 127) / 255;
                    expected |= mixed << shift;
                }
                try std.testing.expectEqual(expected, over(under, color, alpha));
            }
        }
    }
}

test "surface blit handles negative origin clip, multi-row stride, and alpha blend" {
    var s = try surface(4, 3);
    defer s.deinit(std.testing.allocator);
    s.fill(s.bounds(), 0x102030);

    // 3x2 argb8888 image placed at (-1, 0): column 0 clipped off, columns 1..2 land at x=0..1.
    const argb = [_]u8{
        // row 0: px0(ignored), px1(semi-red), px2(transparent)
        0x00, 0x00, 0x00, 0xFF, 0x00, 0x00, 0xFF, 0x80, 0xFF, 0xFF, 0xFF, 0x00,
        // row 1: px0(ignored), px1(opaque green), px2(semi-blue)
        0x00, 0x00, 0x00, 0xFF, 0x00, 0xFF, 0x00, 0xFF, 0xFF, 0x00, 0x00, 0x40,
    };
    s.blit(.{ .x = -1, .y = 0, .w = 3, .h = 2 }, &argb, 12, .argb8888);
    try std.testing.expectEqual(over(0xFF10_2030, 0xFF0000, 0x80), s.at(0, 0));
    try std.testing.expectEqual(@as(u32, 0xFF10_2030), s.at(1, 0));
    try std.testing.expectEqual(@as(u32, 0xFF00_FF00), s.at(0, 1));
    try std.testing.expectEqual(over(0xFF10_2030, 0x0000FF, 0x40), s.at(1, 1));
}
