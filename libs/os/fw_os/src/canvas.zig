//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Clipped 16-gray E-Ink drawing canvas, coalescing dirty-rect tracker, and a
//! compact built-in 5x7 ASCII bitmap font for status bar, mini-player, and apps.

const std = @import("std");
const types = @import("types.zig");

const Rect = types.Rect;
const Gray = types.Gray;
const RefreshMode = types.RefreshMode;

pub const PixelFormat = enum(u8) {
    /// Two 4-bit pixels per byte: high nibble = even x, low nibble = odd x.
    gray4_packed = 0,
    /// One pixel per byte (upper/lower nibbles hold `Gray`).
    gray8 = 1,
};

/// Fixed-capacity coalescing dirty-rectangle tracker (zero heap allocation).
pub const DirtyTracker = struct {
    rects: [types.MAX_DIRTY_RECTS]Rect = @splat(.{}),
    count: usize = 0,
    bounds_w: u16 = types.DISPLAY_WIDTH,
    bounds_h: u16 = types.DISPLAY_HEIGHT,
    coalesce_margin: u16 = 16,
    requested_mode: RefreshMode = .none,

    pub fn init(bounds_w: u16, bounds_h: u16, coalesce_margin: u16) DirtyTracker {
        return .{
            .bounds_w = bounds_w,
            .bounds_h = bounds_h,
            .coalesce_margin = coalesce_margin,
        };
    }

    pub fn clear(self: *DirtyTracker) void {
        self.count = 0;
        self.requested_mode = .none;
    }

    pub fn isDirty(self: *const DirtyTracker) bool {
        return self.count > 0;
    }

    pub fn slice(self: *const DirtyTracker) []const Rect {
        return self.rects[0..self.count];
    }

    pub fn mark(self: *DirtyTracker, raw: Rect, hint: RefreshMode) void {
        const clamped = raw.clampTo(self.bounds_w, self.bounds_h);
        if (clamped.isEmpty()) return;

        self.requested_mode = RefreshMode.merge(self.requested_mode, hint);

        var candidate = clamped;
        var merged = true;
        while (merged) {
            merged = false;
            var i: usize = 0;
            while (i < self.count) {
                if (self.rects[i].intersectsExpanded(candidate, self.coalesce_margin)) {
                    candidate = self.rects[i].unionWith(candidate);
                    self.count -= 1;
                    self.rects[i] = self.rects[self.count];
                    merged = true;
                } else {
                    i += 1;
                }
            }
        }

        if (self.count < self.rects.len) {
            self.rects[self.count] = candidate;
            self.count += 1;
        } else {
            // Saturated: collapse all rects into one bounding box.
            var total = candidate;
            for (self.rects[0..self.count]) |r| {
                total = total.unionWith(r);
            }
            self.rects[0] = total;
            self.count = 1;
        }
    }

    pub fn markAll(self: *DirtyTracker, hint: RefreshMode) void {
        self.rects[0] = Rect.init(0, 0, self.bounds_w, self.bounds_h);
        self.count = 1;
        self.requested_mode = RefreshMode.merge(self.requested_mode, hint);
    }

    pub fn boundingBox(self: *const DirtyTracker) Rect {
        var acc = Rect{};
        for (self.rects[0..self.count]) |r| {
            acc = acc.unionWith(r);
        }
        return acc;
    }
};

/// Viewport-scoped 16-gray drawing surface. Works identically with a real
/// framebuffer or `pixels = null` (headless dirty-rect tracking in host tests).
pub const Canvas = struct {
    pixels: ?[]u8 = null,
    fb_width: u16 = types.DISPLAY_WIDTH,
    fb_height: u16 = types.DISPLAY_HEIGHT,
    format: PixelFormat = .gray4_packed,
    viewport: Rect = Rect.init(0, 0, types.DISPLAY_WIDTH, types.DISPLAY_HEIGHT),
    dirty: *DirtyTracker,

    pub fn width(self: *const Canvas) u16 {
        return self.viewport.w;
    }

    pub fn height(self: *const Canvas) u16 {
        return self.viewport.h;
    }

    pub fn bounds(self: *const Canvas) Rect {
        return Rect.init(0, 0, self.viewport.w, self.viewport.h);
    }

    pub fn markDirty(self: *Canvas, local_rect: Rect) void {
        self.requestRefresh(local_rect, .du);
    }

    pub fn requestRefresh(self: *Canvas, local_rect: Rect, hint: RefreshMode) void {
        const clipped = local_rect.clampTo(self.viewport.w, self.viewport.h);
        if (clipped.isEmpty()) return;
        const ax = @as(u32, self.viewport.x) + clipped.x;
        const ay = @as(u32, self.viewport.y) + clipped.y;
        if (ax > std.math.maxInt(u16) or ay > std.math.maxInt(u16)) return;
        const abs = Rect.init(
            @intCast(ax),
            @intCast(ay),
            clipped.w,
            clipped.h,
        );
        self.dirty.mark(abs, hint);
    }

    pub fn clear(self: *Canvas, color: Gray) void {
        self.fillRect(self.bounds(), color);
    }

    pub fn setPixel(self: *Canvas, x: u16, y: u16, color: Gray) void {
        if (x >= self.viewport.w or y >= self.viewport.h) return;
        const gx = @as(u32, self.viewport.x) + x;
        const gy = @as(u32, self.viewport.y) + y;
        if (gx >= self.fb_width or gy >= self.fb_height) return;
        self.writeAbsPixel(@intCast(gx), @intCast(gy), color);
        self.dirty.mark(Rect.init(@intCast(gx), @intCast(gy), 1, 1), .du);
    }

    pub fn getPixel(self: *const Canvas, x: u16, y: u16) Gray {
        if (x >= self.viewport.w or y >= self.viewport.h) return types.WHITE;
        const gx = @as(u32, self.viewport.x) + x;
        const gy = @as(u32, self.viewport.y) + y;
        if (gx >= self.fb_width or gy >= self.fb_height) return types.WHITE;
        return self.readAbsPixel(@intCast(gx), @intCast(gy));
    }

    pub fn fillRect(self: *Canvas, local_rect: Rect, color: Gray) void {
        const clipped = local_rect.clampTo(self.viewport.w, self.viewport.h);
        if (clipped.isEmpty()) return;

        const gx0: u16 = self.viewport.x + clipped.x;
        const gy0: u16 = self.viewport.y + clipped.y;

        if (self.pixels != null) {
            var dy: u16 = 0;
            while (dy < clipped.h) : (dy += 1) {
                var dx: u16 = 0;
                while (dx < clipped.w) : (dx += 1) {
                    self.writeAbsPixel(gx0 + dx, gy0 + dy, color);
                }
            }
        }
        self.dirty.mark(Rect.init(gx0, gy0, clipped.w, clipped.h), .du);
    }

    pub fn strokeRect(self: *Canvas, local_rect: Rect, thickness: u16, color: Gray) void {
        if (local_rect.isEmpty() or thickness == 0) return;
        const t: u16 = @min(thickness, @min(local_rect.w, local_rect.h));
        self.fillRect(Rect.init(local_rect.x, local_rect.y, local_rect.w, t), color);
        if (local_rect.h > t) {
            self.fillRect(Rect.init(local_rect.x, local_rect.y + local_rect.h - t, local_rect.w, t), color);
        }
        if (local_rect.h > 2 * t) {
            const inner_h = local_rect.h - 2 * t;
            self.fillRect(Rect.init(local_rect.x, local_rect.y + t, t, inner_h), color);
            if (local_rect.w > t) {
                self.fillRect(Rect.init(local_rect.x + local_rect.w - t, local_rect.y + t, t, inner_h), color);
            }
        }
    }

    pub fn drawHLine(self: *Canvas, x: u16, y: u16, len: u16, color: Gray) void {
        self.fillRect(Rect.init(x, y, len, 1), color);
    }

    pub fn drawVLine(self: *Canvas, x: u16, y: u16, len: u16, color: Gray) void {
        self.fillRect(Rect.init(x, y, 1, len), color);
    }

    /// Draw ASCII text using the built-in 5x7 bitmap font (6x8 cell * scale).
    pub fn drawText(self: *Canvas, x: u16, y: u16, text: []const u8, color: Gray, scale_in: u8) void {
        if (text.len == 0) return;
        const scale: u16 = @max(@as(u16, 1), @as(u16, scale_in));
        const advance: u16 = 6 * scale;
        var cursor_x: u32 = x;
        const start_x: u16 = x;
        var max_w: u32 = 0;

        for (text) |ch| {
            if (cursor_x >= self.viewport.w) break;
            const glyph = glyph5x7(ch);
            if (self.pixels != null) {
                var row: u16 = 0;
                while (row < 7) : (row += 1) {
                    const bits = glyph[row];
                    var col: u16 = 0;
                    while (col < 5) : (col += 1) {
                        if ((bits & (@as(u8, 0x10) >> @intCast(col))) != 0) {
                            const px_base = cursor_x + col * scale;
                            const py_base = @as(u32, y) + row * scale;
                            var sy: u16 = 0;
                            while (sy < scale) : (sy += 1) {
                                var sx: u16 = 0;
                                while (sx < scale) : (sx += 1) {
                                    const lx = px_base + sx;
                                    const ly = py_base + sy;
                                    if (lx < self.viewport.w and ly < self.viewport.h) {
                                        const gx = @as(u32, self.viewport.x) + lx;
                                        const gy = @as(u32, self.viewport.y) + ly;
                                        if (gx < self.fb_width and gy < self.fb_height) {
                                            self.writeAbsPixel(@intCast(gx), @intCast(gy), color);
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
            cursor_x += advance;
            max_w = cursor_x - start_x;
        }

        if (max_w > 0) {
            const w16: u16 = @intCast(@min(max_w, self.viewport.w));
            const h16: u16 = @intCast(@min(@as(u32, 7) * scale, self.viewport.h));
            self.requestRefresh(Rect.init(start_x, y, w16, h16), .du);
        }
    }

    /// Blit packed 4-bit grayscale pixels (`src_stride_bytes` per row).
    pub fn blitGray4(self: *Canvas, dst: Rect, src: []const u8, src_stride_bytes: u16) void {
        const clipped = dst.clampTo(self.viewport.w, self.viewport.h);
        if (clipped.isEmpty()) return;

        if (self.pixels != null) {
            var dy: u16 = 0;
            while (dy < clipped.h) : (dy += 1) {
                const row_off: usize = @as(usize, dy) * @as(usize, src_stride_bytes);
                var dx: u16 = 0;
                while (dx < clipped.w) : (dx += 1) {
                    const byte_idx = row_off + (dx / 2);
                    if (byte_idx >= src.len) break;
                    const byte = src[byte_idx];
                    const shade: Gray = if ((dx & 1) == 0)
                        @truncate(byte >> 4)
                    else
                        @truncate(byte & 0x0F);
                    const gx = @as(u32, self.viewport.x) + clipped.x + dx;
                    const gy = @as(u32, self.viewport.y) + clipped.y + dy;
                    if (gx < self.fb_width and gy < self.fb_height) {
                        self.writeAbsPixel(@intCast(gx), @intCast(gy), shade);
                    }
                }
            }
        }
        self.requestRefresh(clipped, .gc16);
    }

    /// Blit 8-bit grayscale pixels (quantized to 4-bit grayscale).
    pub fn blitGray8(self: *Canvas, dst: Rect, src: []const u8, src_stride: u16) void {
        const clipped = dst.clampTo(self.viewport.w, self.viewport.h);
        if (clipped.isEmpty()) return;

        if (self.pixels != null) {
            var dy: u16 = 0;
            while (dy < clipped.h) : (dy += 1) {
                const row_off: usize = @as(usize, dy) * @as(usize, src_stride);
                var dx: u16 = 0;
                while (dx < clipped.w) : (dx += 1) {
                    const idx = row_off + dx;
                    if (idx >= src.len) break;
                    const shade: Gray = @truncate(src[idx] >> 4);
                    const gx = @as(u32, self.viewport.x) + clipped.x + dx;
                    const gy = @as(u32, self.viewport.y) + clipped.y + dy;
                    if (gx < self.fb_width and gy < self.fb_height) {
                        self.writeAbsPixel(@intCast(gx), @intCast(gy), shade);
                    }
                }
            }
        }
        self.requestRefresh(clipped, .gc16);
    }

    fn writeAbsPixel(self: *Canvas, gx: u16, gy: u16, color: Gray) void {
        const buf = self.pixels orelse return;
        if (gx >= self.fb_width or gy >= self.fb_height) return;
        switch (self.format) {
            .gray4_packed => {
                const row_bytes: usize = (@as(usize, self.fb_width) + 1) / 2;
                const idx = @as(usize, gy) * row_bytes + (@as(usize, gx) / 2);
                if (idx >= buf.len) return;
                if ((gx & 1) == 0) {
                    buf[idx] = (buf[idx] & 0x0F) | (@as(u8, color) << 4);
                } else {
                    buf[idx] = (buf[idx] & 0xF0) | @as(u8, color);
                }
            },
            .gray8 => {
                const idx = @as(usize, gy) * @as(usize, self.fb_width) + @as(usize, gx);
                if (idx >= buf.len) return;
                buf[idx] = @as(u8, color) | (@as(u8, color) << 4);
            },
        }
    }

    fn readAbsPixel(self: *const Canvas, gx: u16, gy: u16) Gray {
        const buf = self.pixels orelse return types.WHITE;
        if (gx >= self.fb_width or gy >= self.fb_height) return types.WHITE;
        switch (self.format) {
            .gray4_packed => {
                const row_bytes: usize = (@as(usize, self.fb_width) + 1) / 2;
                const idx = @as(usize, gy) * row_bytes + (@as(usize, gx) / 2);
                if (idx >= buf.len) return types.WHITE;
                return if ((gx & 1) == 0)
                    @truncate(buf[idx] >> 4)
                else
                    @truncate(buf[idx] & 0x0F);
            },
            .gray8 => {
                const idx = @as(usize, gy) * @as(usize, self.fb_width) + @as(usize, gx);
                if (idx >= buf.len) return types.WHITE;
                return @truncate(buf[idx] >> 4);
            },
        }
    }
};

/// Full printable ASCII (0x20..0x7E) 5x7 glyph lookup (freestanding, ROM-only).
/// Includes uppercase A-Z, lowercase a-z, digits 0-9, and all 32 ASCII punctuation glyphs.
pub fn glyph5x7(raw_ch: u8) [7]u8 {
    return switch (raw_ch) {
        ' ' => .{ 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00 },
        '!' => .{ 0x04, 0x04, 0x04, 0x04, 0x04, 0x00, 0x04 },
        '"' => .{ 0x0A, 0x0A, 0x0A, 0x00, 0x00, 0x00, 0x00 },
        '#' => .{ 0x0A, 0x0A, 0x1F, 0x0A, 0x1F, 0x0A, 0x0A },
        '$' => .{ 0x04, 0x0F, 0x14, 0x0E, 0x05, 0x1E, 0x04 },
        '%' => .{ 0x18, 0x19, 0x02, 0x04, 0x08, 0x13, 0x03 },
        '&' => .{ 0x0C, 0x12, 0x14, 0x08, 0x15, 0x12, 0x0D },
        '\'' => .{ 0x04, 0x04, 0x08, 0x00, 0x00, 0x00, 0x00 },
        '(' => .{ 0x02, 0x04, 0x08, 0x08, 0x08, 0x04, 0x02 },
        ')' => .{ 0x08, 0x04, 0x02, 0x02, 0x02, 0x04, 0x08 },
        '*' => .{ 0x00, 0x04, 0x15, 0x0E, 0x15, 0x04, 0x00 },
        '+' => .{ 0x00, 0x04, 0x04, 0x1F, 0x04, 0x04, 0x00 },
        ',' => .{ 0x00, 0x00, 0x00, 0x00, 0x04, 0x04, 0x08 },
        '-' => .{ 0x00, 0x00, 0x00, 0x1F, 0x00, 0x00, 0x00 },
        '.' => .{ 0x00, 0x00, 0x00, 0x00, 0x00, 0x0C, 0x0C },
        '/' => .{ 0x01, 0x02, 0x02, 0x04, 0x08, 0x08, 0x10 },
        '0' => .{ 0x0E, 0x11, 0x13, 0x15, 0x19, 0x11, 0x0E },
        '1' => .{ 0x04, 0x0C, 0x04, 0x04, 0x04, 0x04, 0x0E },
        '2' => .{ 0x0E, 0x11, 0x01, 0x06, 0x08, 0x10, 0x1F },
        '3' => .{ 0x1F, 0x02, 0x04, 0x02, 0x01, 0x11, 0x0E },
        '4' => .{ 0x02, 0x06, 0x0A, 0x12, 0x1F, 0x02, 0x02 },
        '5' => .{ 0x1F, 0x10, 0x1E, 0x01, 0x01, 0x11, 0x0E },
        '6' => .{ 0x06, 0x08, 0x10, 0x1E, 0x11, 0x11, 0x0E },
        '7' => .{ 0x1F, 0x01, 0x02, 0x04, 0x08, 0x08, 0x08 },
        '8' => .{ 0x0E, 0x11, 0x11, 0x0E, 0x11, 0x11, 0x0E },
        '9' => .{ 0x0E, 0x11, 0x11, 0x0F, 0x01, 0x02, 0x0C },
        ':' => .{ 0x00, 0x04, 0x04, 0x00, 0x04, 0x04, 0x00 },
        ';' => .{ 0x00, 0x04, 0x04, 0x00, 0x04, 0x04, 0x08 },
        '<' => .{ 0x02, 0x04, 0x08, 0x10, 0x08, 0x04, 0x02 },
        '=' => .{ 0x00, 0x00, 0x1F, 0x00, 0x1F, 0x00, 0x00 },
        '>' => .{ 0x10, 0x08, 0x04, 0x02, 0x04, 0x08, 0x10 },
        '?' => .{ 0x0E, 0x11, 0x01, 0x02, 0x04, 0x00, 0x04 },
        '@' => .{ 0x0E, 0x11, 0x17, 0x15, 0x17, 0x10, 0x0E },
        'A' => .{ 0x0E, 0x11, 0x11, 0x1F, 0x11, 0x11, 0x11 },
        'B' => .{ 0x1E, 0x11, 0x11, 0x1E, 0x11, 0x11, 0x1E },
        'C' => .{ 0x0E, 0x11, 0x10, 0x10, 0x10, 0x11, 0x0E },
        'D' => .{ 0x1C, 0x12, 0x11, 0x11, 0x11, 0x12, 0x1C },
        'E' => .{ 0x1F, 0x10, 0x10, 0x1E, 0x10, 0x10, 0x1F },
        'F' => .{ 0x1F, 0x10, 0x10, 0x1E, 0x10, 0x10, 0x10 },
        'G' => .{ 0x0E, 0x11, 0x10, 0x17, 0x11, 0x11, 0x0F },
        'H' => .{ 0x11, 0x11, 0x11, 0x1F, 0x11, 0x11, 0x11 },
        'I' => .{ 0x0E, 0x04, 0x04, 0x04, 0x04, 0x04, 0x0E },
        'J' => .{ 0x07, 0x02, 0x02, 0x02, 0x02, 0x12, 0x0C },
        'K' => .{ 0x11, 0x12, 0x14, 0x18, 0x14, 0x12, 0x11 },
        'L' => .{ 0x10, 0x10, 0x10, 0x10, 0x10, 0x10, 0x1F },
        'M' => .{ 0x11, 0x1B, 0x15, 0x15, 0x11, 0x11, 0x11 },
        'N' => .{ 0x11, 0x19, 0x15, 0x13, 0x11, 0x11, 0x11 },
        'O' => .{ 0x0E, 0x11, 0x11, 0x11, 0x11, 0x11, 0x0E },
        'P' => .{ 0x1E, 0x11, 0x11, 0x1E, 0x10, 0x10, 0x10 },
        'Q' => .{ 0x0E, 0x11, 0x11, 0x11, 0x15, 0x12, 0x0D },
        'R' => .{ 0x1E, 0x11, 0x11, 0x1E, 0x14, 0x12, 0x11 },
        'S' => .{ 0x0F, 0x10, 0x10, 0x0E, 0x01, 0x01, 0x1E },
        'T' => .{ 0x1F, 0x04, 0x04, 0x04, 0x04, 0x04, 0x04 },
        'U' => .{ 0x11, 0x11, 0x11, 0x11, 0x11, 0x11, 0x0E },
        'V' => .{ 0x11, 0x11, 0x11, 0x11, 0x11, 0x0A, 0x04 },
        'W' => .{ 0x11, 0x11, 0x11, 0x15, 0x15, 0x1B, 0x11 },
        'X' => .{ 0x11, 0x11, 0x0A, 0x04, 0x0A, 0x11, 0x11 },
        'Y' => .{ 0x11, 0x11, 0x0A, 0x04, 0x04, 0x04, 0x04 },
        'Z' => .{ 0x1F, 0x01, 0x02, 0x04, 0x08, 0x10, 0x1F },
        '[' => .{ 0x0E, 0x08, 0x08, 0x08, 0x08, 0x08, 0x0E },
        '\\' => .{ 0x10, 0x08, 0x08, 0x04, 0x02, 0x02, 0x01 },
        ']' => .{ 0x0E, 0x02, 0x02, 0x02, 0x02, 0x02, 0x0E },
        '^' => .{ 0x04, 0x0A, 0x11, 0x00, 0x00, 0x00, 0x00 },
        '_' => .{ 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x1F },
        '`' => .{ 0x08, 0x04, 0x02, 0x00, 0x00, 0x00, 0x00 },
        'a' => .{ 0x00, 0x00, 0x0E, 0x01, 0x0F, 0x11, 0x0F },
        'b' => .{ 0x10, 0x10, 0x1E, 0x11, 0x11, 0x11, 0x1E },
        'c' => .{ 0x00, 0x00, 0x0E, 0x10, 0x10, 0x10, 0x0E },
        'd' => .{ 0x01, 0x01, 0x0F, 0x11, 0x11, 0x11, 0x0F },
        'e' => .{ 0x00, 0x00, 0x0E, 0x11, 0x1F, 0x10, 0x0E },
        'f' => .{ 0x06, 0x08, 0x1E, 0x08, 0x08, 0x08, 0x08 },
        'g' => .{ 0x00, 0x00, 0x0F, 0x11, 0x0F, 0x01, 0x0E },
        'h' => .{ 0x10, 0x10, 0x1E, 0x11, 0x11, 0x11, 0x11 },
        'i' => .{ 0x04, 0x00, 0x0C, 0x04, 0x04, 0x04, 0x0E },
        'j' => .{ 0x02, 0x00, 0x06, 0x02, 0x02, 0x12, 0x0C },
        'k' => .{ 0x10, 0x10, 0x12, 0x14, 0x18, 0x14, 0x12 },
        'l' => .{ 0x0C, 0x04, 0x04, 0x04, 0x04, 0x04, 0x0E },
        'm' => .{ 0x00, 0x00, 0x1A, 0x15, 0x15, 0x15, 0x11 },
        'n' => .{ 0x00, 0x00, 0x1E, 0x11, 0x11, 0x11, 0x11 },
        'o' => .{ 0x00, 0x00, 0x0E, 0x11, 0x11, 0x11, 0x0E },
        'p' => .{ 0x00, 0x00, 0x1E, 0x11, 0x1E, 0x10, 0x10 },
        'q' => .{ 0x00, 0x00, 0x0F, 0x11, 0x0F, 0x01, 0x01 },
        'r' => .{ 0x00, 0x00, 0x16, 0x19, 0x10, 0x10, 0x10 },
        's' => .{ 0x00, 0x00, 0x0F, 0x10, 0x0E, 0x01, 0x1E },
        't' => .{ 0x08, 0x08, 0x1E, 0x08, 0x08, 0x09, 0x06 },
        'u' => .{ 0x00, 0x00, 0x11, 0x11, 0x11, 0x13, 0x0D },
        'v' => .{ 0x00, 0x00, 0x11, 0x11, 0x11, 0x0A, 0x04 },
        'w' => .{ 0x00, 0x00, 0x11, 0x15, 0x15, 0x15, 0x0A },
        'x' => .{ 0x00, 0x00, 0x11, 0x0A, 0x04, 0x0A, 0x11 },
        'y' => .{ 0x00, 0x00, 0x11, 0x11, 0x0F, 0x01, 0x0E },
        'z' => .{ 0x00, 0x00, 0x1F, 0x02, 0x04, 0x08, 0x1F },
        '{' => .{ 0x02, 0x04, 0x04, 0x08, 0x04, 0x04, 0x02 },
        '|' => .{ 0x04, 0x04, 0x04, 0x04, 0x04, 0x04, 0x04 },
        '}' => .{ 0x08, 0x04, 0x04, 0x02, 0x04, 0x04, 0x08 },
        '~' => .{ 0x00, 0x08, 0x15, 0x02, 0x00, 0x00, 0x00 },
        else => .{ 0x0E, 0x11, 0x01, 0x02, 0x04, 0x00, 0x04 },
    };
}

test "Canvas drawText and blitGray4/8 handle viewport offsets near maxInt(u16) without overflow" {
    var fb: [32 * 32]u8 = @splat(0xFF);
    var dirty = DirtyTracker.init(32, 32, 0);
    var c = Canvas{
        .pixels = &fb,
        .fb_width = 32,
        .fb_height = 32,
        .format = .gray8,
        .viewport = Rect.init(65_530, 65_530, 32, 32),
        .dirty = &dirty,
    };
    c.setPixel(10, 10, types.BLACK);
    try std.testing.expectEqual(types.WHITE, c.getPixel(10, 10));
    c.drawText(0, 0, "HI", types.BLACK, 2);
    const src = [_]u8{ 0x00, 0xFF, 0x00, 0xFF, 0x00, 0xFF, 0x00, 0xFF };
    c.blitGray4(Rect.init(10, 10, 4, 2), &src, 2);
    c.blitGray8(Rect.init(10, 10, 4, 2), &src, 4);
    try std.testing.expect(!dirty.isDirty());
    try std.testing.expectEqual(@as(u8, 0xFF), fb[0]);
}

test "glyph5x7 covers every printable ASCII character 0x20..0x7E without falling back to '?'" {
    const qmark = glyph5x7('?');
    var ch: u8 = 0x20;
    while (ch <= 0x7E) : (ch += 1) {
        const g = glyph5x7(ch);
        if (ch != '?') {
            try std.testing.expect(!std.mem.eql(u8, &g, &qmark));
        }
        var non_zero = false;
        for (g) |row| {
            try std.testing.expect(row <= 0x1F);
            if (row != 0) non_zero = true;
        }
        if (ch == ' ') {
            try std.testing.expect(!non_zero);
        } else {
            try std.testing.expect(non_zero);
        }
    }
    // Lowercase letters render distinct from uppercase letters.
    var lc: u8 = 'a';
    while (lc <= 'z') : (lc += 1) {
        const lower = glyph5x7(lc);
        const upper = glyph5x7(lc - 32);
        try std.testing.expect(!std.mem.eql(u8, &lower, &upper));
    }
    // Non-ascender lowercase letters (including descenders g, p, q, y) start at row 2 (x-height).
    for ("acegmnopqrsuvwxyz") |ch_x| {
        const g = glyph5x7(ch_x);
        try std.testing.expectEqual(@as(u8, 0x00), g[0]);
        try std.testing.expectEqual(@as(u8, 0x00), g[1]);
        try std.testing.expect(g[2] != 0x00);
    }
    // Dotted descender 'j' matches 'i' dot placement (row 0 dot, row 1 blank, row 2 stem).
    const gj = glyph5x7('j');
    try std.testing.expect(gj[0] != 0x00);
    try std.testing.expectEqual(@as(u8, 0x00), gj[1]);
    try std.testing.expect(gj[2] != 0x00);
}
