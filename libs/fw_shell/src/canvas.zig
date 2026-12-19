//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Deterministic zero-heap framebuffer canvas, theme palette, drawing primitives,
//! and freestanding P6 PPM encoder.

const std = @import("std");
const font = @import("font.zig");

pub const Color = enum(u8) {
    paper_bg = 0,
    paper_surface = 1,
    paper_card = 2,
    paper_border = 3,
    paper_muted = 4,
    paper_ink = 5,

    sepia_bg = 6,
    sepia_surface = 7,
    sepia_card = 8,
    sepia_border = 9,
    sepia_muted = 10,
    sepia_ink = 11,

    dark_bg = 12,
    dark_surface = 13,
    dark_card = 14,
    dark_border = 15,
    dark_muted = 16,
    dark_ink = 17,

    accent_blue = 18,
    accent_blue_soft = 19,
    accent_teal = 20,
    accent_amber = 21,
    accent_yellow = 22,
    accent_green = 23,
    accent_red = 24,
    accent_purple = 25,
    pure_white = 26,
    pure_black = 27,
    status_light_bg = 28,
    status_dark_bg = 29,
};

pub const palette_rgb = [30][3]u8{
    .{ 0xF7, 0xF6, 0xF2 }, // paper_bg
    .{ 0xEA, 0xE7, 0xDF }, // paper_surface
    .{ 0xFF, 0xFF, 0xFF }, // paper_card
    .{ 0xC6, 0xC1, 0xB4 }, // paper_border
    .{ 0x6A, 0x66, 0x5C }, // paper_muted
    .{ 0x1A, 0x19, 0x16 }, // paper_ink

    .{ 0xF4, 0xEC, 0xD8 }, // sepia_bg
    .{ 0xE7, 0xDC, 0xC1 }, // sepia_surface
    .{ 0xFA, 0xF4, 0xE6 }, // sepia_card
    .{ 0xC5, 0xB5, 0x94 }, // sepia_border
    .{ 0x73, 0x62, 0x48 }, // sepia_muted
    .{ 0x38, 0x2B, 0x1B }, // sepia_ink

    .{ 0x13, 0x17, 0x1D }, // dark_bg
    .{ 0x1C, 0x22, 0x2B }, // dark_surface
    .{ 0x24, 0x2B, 0x36 }, // dark_card
    .{ 0x3D, 0x47, 0x57 }, // dark_border
    .{ 0x95, 0xA1, 0xB3 }, // dark_muted
    .{ 0xEE, 0xF2, 0xF7 }, // dark_ink

    .{ 0x25, 0x63, 0xEB }, // accent_blue
    .{ 0xDB, 0xEA, 0xFE }, // accent_blue_soft
    .{ 0x0D, 0x94, 0x88 }, // accent_teal
    .{ 0xD9, 0x77, 0x06 }, // accent_amber
    .{ 0xFD, 0xE0, 0x47 }, // accent_yellow
    .{ 0x16, 0xA3, 0x4A }, // accent_green
    .{ 0xDC, 0x26, 0x26 }, // accent_red
    .{ 0x7C, 0x3A, 0xED }, // accent_purple
    .{ 0xFF, 0xFF, 0xFF }, // pure_white
    .{ 0x00, 0x00, 0x00 }, // pure_black
    .{ 0x23, 0x29, 0x33 }, // status_light_bg
    .{ 0x0B, 0x0E, 0x13 }, // status_dark_bg
};

pub fn colorToRgb(color: Color, eink_grayscale: bool) [3]u8 {
    const rgb = palette_rgb[@backingInt(color)];
    if (!eink_grayscale) return rgb;
    const luma: u8 = @intCast((@as(u32, rgb[0]) * 77 + @as(u32, rgb[1]) * 150 + @as(u32, rgb[2]) * 29) >> 8);
    // Quantize to 16-level e-ink grayscale.
    const q: u8 = (luma & 0xF0) | (luma >> 4);
    return .{ q, q, q };
}

pub const ThemeMode = enum(u8) {
    light = 0,
    sepia = 1,
    dark = 2,

    pub fn label(self: ThemeMode) []const u8 {
        return switch (self) {
            .light => "Light",
            .sepia => "Sepia",
            .dark => "Dark",
        };
    }

    pub fn next(self: ThemeMode) ThemeMode {
        return switch (self) {
            .light => .sepia,
            .sepia => .dark,
            .dark => .light,
        };
    }
};

pub const Theme = struct {
    mode: ThemeMode,
    bg: Color,
    surface: Color,
    card: Color,
    border: Color,
    text_primary: Color,
    text_secondary: Color,
    accent: Color,
    accent_soft: Color,
    accent_fg: Color,
    highlight: Color,
    ok: Color,
    warn: Color,
    err: Color,
    audio_accent: Color,
    status_bg: Color,
    status_fg: Color,

    pub fn fromMode(mode: ThemeMode) Theme {
        return switch (mode) {
            .light => .{
                .mode = .light,
                .bg = .paper_bg,
                .surface = .paper_surface,
                .card = .paper_card,
                .border = .paper_border,
                .text_primary = .paper_ink,
                .text_secondary = .paper_muted,
                .accent = .accent_blue,
                .accent_soft = .accent_blue_soft,
                .accent_fg = .pure_white,
                .highlight = .accent_yellow,
                .ok = .accent_green,
                .warn = .accent_amber,
                .err = .accent_red,
                .audio_accent = .accent_teal,
                .status_bg = .status_light_bg,
                .status_fg = .pure_white,
            },
            .sepia => .{
                .mode = .sepia,
                .bg = .sepia_bg,
                .surface = .sepia_surface,
                .card = .sepia_card,
                .border = .sepia_border,
                .text_primary = .sepia_ink,
                .text_secondary = .sepia_muted,
                .accent = .accent_amber,
                .accent_soft = .sepia_surface,
                .accent_fg = .pure_white,
                .highlight = .accent_yellow,
                .ok = .accent_green,
                .warn = .accent_amber,
                .err = .accent_red,
                .audio_accent = .accent_teal,
                .status_bg = .sepia_ink,
                .status_fg = .sepia_card,
            },
            .dark => .{
                .mode = .dark,
                .bg = .dark_bg,
                .surface = .dark_surface,
                .card = .dark_card,
                .border = .dark_border,
                .text_primary = .dark_ink,
                .text_secondary = .dark_muted,
                .accent = .accent_blue,
                .accent_soft = .dark_surface,
                .accent_fg = .pure_white,
                .highlight = .accent_amber,
                .ok = .accent_green,
                .warn = .accent_amber,
                .err = .accent_red,
                .audio_accent = .accent_teal,
                .status_bg = .status_dark_bg,
                .status_fg = .dark_ink,
            },
        };
    }
};

pub const Rect = struct {
    x: i16,
    y: i16,
    w: u16,
    h: u16,

    pub fn right(self: Rect) i32 {
        return @as(i32, self.x) + @as(i32, self.w);
    }

    pub fn bottom(self: Rect) i32 {
        return @as(i32, self.y) + @as(i32, self.h);
    }

    pub fn contains(self: Rect, px: i16, py: i16) bool {
        return px >= self.x and py >= self.y and
            @as(i32, px) < self.right() and @as(i32, py) < self.bottom();
    }

    pub fn inset(self: Rect, pad: u16) Rect {
        const double_pad = pad *| 2;
        return .{
            .x = self.x +| @as(i16, @intCast(@min(pad, std.math.maxInt(i16)))),
            .y = self.y +| @as(i16, @intCast(@min(pad, std.math.maxInt(i16)))),
            .w = self.w -| double_pad,
            .h = self.h -| double_pad,
        };
    }

    pub fn intersect(self: Rect, other: Rect) Rect {
        const x0 = @max(@as(i32, self.x), @as(i32, other.x));
        const y0 = @max(@as(i32, self.y), @as(i32, other.y));
        const x1 = @min(self.right(), other.right());
        const y1 = @min(self.bottom(), other.bottom());
        if (x1 <= x0 or y1 <= y0) return .{ .x = 0, .y = 0, .w = 0, .h = 0 };
        return .{
            .x = @intCast(x0),
            .y = @intCast(y0),
            .w = @intCast(x1 - x0),
            .h = @intCast(y1 - y0),
        };
    }
};

pub const TextAlign = enum(u8) { left, center, right };

pub fn StaticFramebuffer(comptime width: u16, comptime height: u16) type {
    return struct {
        const Self = @This();
        pub const fb_width: u16 = width;
        pub const fb_height: u16 = height;
        pub const pixel_count: usize = @as(usize, width) * @as(usize, height);

        pixels: [pixel_count]u8 = @splat(0),

        pub fn canvas(self: *Self) Canvas {
            return Canvas.init(width, height, &self.pixels);
        }
    };
}

pub const Canvas = struct {
    width: u16,
    height: u16,
    pixels: []u8,
    eink_grayscale: bool = false,
    clip_stack: [8]Rect = undefined,
    clip_depth: u8 = 0,

    pub fn init(width: u16, height: u16, pixels: []u8) Canvas {
        std.debug.assert(pixels.len >= @as(usize, width) * @as(usize, height));
        var c = Canvas{
            .width = width,
            .height = height,
            .pixels = pixels,
        };
        c.clip_stack[0] = .{ .x = 0, .y = 0, .w = width, .h = height };
        c.clip_depth = 1;
        return c;
    }

    pub fn bounds(self: *const Canvas) Rect {
        return .{ .x = 0, .y = 0, .w = self.width, .h = self.height };
    }

    pub fn currentClip(self: *const Canvas) Rect {
        return self.clip_stack[self.clip_depth - 1];
    }

    pub fn pushClip(self: *Canvas, rect: Rect) void {
        if (self.clip_depth >= self.clip_stack.len) return;
        const clipped = self.currentClip().intersect(rect);
        self.clip_stack[self.clip_depth] = clipped;
        self.clip_depth += 1;
    }

    pub fn popClip(self: *Canvas) void {
        if (self.clip_depth > 1) self.clip_depth -= 1;
    }

    pub fn clear(self: *Canvas, color: Color) void {
        const count = @as(usize, self.width) * @as(usize, self.height);
        @memset(self.pixels[0..count], @backingInt(color));
    }

    pub fn setPixel(self: *Canvas, x: i32, y: i32, color: Color) void {
        const clip = self.currentClip();
        if (x < clip.x or y < clip.y or x >= clip.right() or y >= clip.bottom()) return;
        const ux: usize = @intCast(x);
        const uy: usize = @intCast(y);
        self.pixels[uy * @as(usize, self.width) + ux] = @backingInt(color);
    }

    pub fn getPixel(self: *const Canvas, x: u16, y: u16) Color {
        if (x >= self.width or y >= self.height) return .pure_black;
        const raw = self.pixels[@as(usize, y) * @as(usize, self.width) + @as(usize, x)];
        return @fromBackingInt(@intCast(@min(raw, @as(u8, palette_rgb.len - 1))));
    }

    pub fn fillRect(self: *Canvas, rect: Rect, color: Color) void {
        const clipped = self.currentClip().intersect(rect);
        if (clipped.w == 0 or clipped.h == 0) return;
        const val = @backingInt(color);
        const stride: usize = self.width;
        const x0: usize = @intCast(clipped.x);
        const w: usize = clipped.w;
        var row: usize = @intCast(clipped.y);
        const row_end: usize = row + clipped.h;
        while (row < row_end) : (row += 1) {
            const start = row * stride + x0;
            @memset(self.pixels[start .. start + w], val);
        }
    }

    pub fn strokeRect(self: *Canvas, rect: Rect, thickness: u16, color: Color) void {
        if (rect.w == 0 or rect.h == 0 or thickness == 0) return;
        const t = @min(thickness, @min(rect.w, rect.h));
        self.fillRect(.{ .x = rect.x, .y = rect.y, .w = rect.w, .h = t }, color);
        self.fillRect(.{
            .x = rect.x,
            .y = @intCast(rect.bottom() - @as(i32, t)),
            .w = rect.w,
            .h = t,
        }, color);
        self.fillRect(.{ .x = rect.x, .y = rect.y, .w = t, .h = rect.h }, color);
        self.fillRect(.{
            .x = @intCast(rect.right() - @as(i32, t)),
            .y = rect.y,
            .w = t,
            .h = rect.h,
        }, color);
    }

    pub fn drawHLine(self: *Canvas, x: i16, y: i16, len: u16, color: Color) void {
        self.fillRect(.{ .x = x, .y = y, .w = len, .h = 1 }, color);
    }

    pub fn drawVLine(self: *Canvas, x: i16, y: i16, len: u16, color: Color) void {
        self.fillRect(.{ .x = x, .y = y, .w = 1, .h = len }, color);
    }

    pub fn drawLine(self: *Canvas, x0: i16, y0: i16, x1: i16, y1: i16, color: Color) void {
        var cx: i32 = x0;
        var cy: i32 = y0;
        const ex: i32 = x1;
        const ey: i32 = y1;
        const dx: i32 = @intCast(@abs(ex - cx));
        const dy: i32 = -@as(i32, @intCast(@abs(ey - cy)));
        const sx: i32 = if (cx < ex) 1 else -1;
        const sy: i32 = if (cy < ey) 1 else -1;
        var err_val: i32 = dx + dy;
        while (true) {
            self.setPixel(cx, cy, color);
            if (cx == ex and cy == ey) break;
            const e2 = err_val * 2;
            if (e2 >= dy) {
                err_val += dy;
                cx += sx;
            }
            if (e2 <= dx) {
                err_val += dx;
                cy += sy;
            }
        }
    }

    pub fn fillCircle(self: *Canvas, cx: i16, cy: i16, radius: u16, color: Color) void {
        const r: i32 = radius;
        const r2: i32 = r * r;
        var dy: i32 = -r;
        while (dy <= r) : (dy += 1) {
            var dx: i32 = -r;
            while (dx <= r) : (dx += 1) {
                if (dx * dx + dy * dy <= r2) {
                    self.setPixel(@as(i32, cx) + dx, @as(i32, cy) + dy, color);
                }
            }
        }
    }

    pub fn drawText(self: *Canvas, x: i16, y: i16, text: []const u8, color: Color, scale: u8) void {
        const s: u16 = @max(@as(u16, scale), 1);
        var cursor_x: i32 = x;
        for (text) |ch| {
            var row: u3 = 0;
            while (row < font.glyph_height) : (row += 1) {
                var col: u3 = 0;
                while (col < font.glyph_width) : (col += 1) {
                    if (font.pixelOn(ch, col, row)) {
                        const px = cursor_x + @as(i32, col) * @as(i32, s);
                        const py = @as(i32, y) + @as(i32, row) * @as(i32, s);
                        if (s == 1) {
                            self.setPixel(px, py, color);
                        } else {
                            self.fillRect(.{
                                .x = @intCast(std.math.clamp(px, std.math.minInt(i16), std.math.maxInt(i16))),
                                .y = @intCast(std.math.clamp(py, std.math.minInt(i16), std.math.maxInt(i16))),
                                .w = s,
                                .h = s,
                            }, color);
                        }
                    }
                }
            }
            cursor_x += @as(i32, font.advance_x) * @as(i32, s);
        }
    }

    pub fn drawTextInRect(
        self: *Canvas,
        rect: Rect,
        text: []const u8,
        alignment: TextAlign,
        color: Color,
        scale: u8,
    ) void {
        if (rect.w == 0 or rect.h == 0) return;
        self.pushClip(rect);
        defer self.popClip();
        const s: u16 = @max(@as(u16, scale), 1);
        const tw = font.measureWidth(text, scale);
        const th = font.glyph_height * s;
        const tx: i16 = switch (alignment) {
            .left => rect.x,
            .center => if (rect.w > tw) rect.x + @as(i16, @intCast((rect.w - tw) / 2)) else rect.x,
            .right => if (rect.w > tw) rect.x + @as(i16, @intCast(rect.w - tw)) else rect.x,
        };
        const ty: i16 = if (rect.h > th) rect.y + @as(i16, @intCast((rect.h - th) / 2)) else rect.y;
        self.drawText(tx, ty, text, color, scale);
    }

    pub fn drawWrappedText(
        self: *Canvas,
        rect: Rect,
        text: []const u8,
        color: Color,
        scale: u8,
        line_gap: u16,
    ) u16 {
        if (rect.w == 0 or rect.h == 0) return 0;
        self.pushClip(rect);
        defer self.popClip();

        const s: u16 = @max(@as(u16, scale), 1);
        const char_adv = font.advance_x * s;
        const max_chars: usize = @max(@as(usize, rect.w / char_adv), 1);
        const step_y: i32 = @as(i32, font.glyph_height * s + line_gap);

        var cur_y: i32 = rect.y;
        var lines_drawn: u16 = 0;
        var idx: usize = 0;

        while (idx < text.len and cur_y + @as(i32, font.glyph_height * s) <= rect.bottom()) {
            if (text[idx] == '\n') {
                idx += 1;
                cur_y += step_y;
                lines_drawn += 1;
                continue;
            }
            const remaining = text.len - idx;
            var take = @min(remaining, max_chars);
            if (std.mem.indexOfScalar(u8, text[idx .. idx + take], '\n')) |nl| {
                take = nl;
            } else if (idx + take < text.len and text[idx + take] != ' ') {
                if (std.mem.lastIndexOfScalar(u8, text[idx .. idx + take], ' ')) |sp| {
                    if (sp > 0) take = sp;
                }
            }
            const line = std.mem.trimEnd(u8, text[idx .. idx + take], " ");
            self.drawText(rect.x, @intCast(cur_y), line, color, scale);
            idx += take;
            while (idx < text.len and text[idx] == ' ') : (idx += 1) {}
            if (idx < text.len and text[idx] == '\n') idx += 1;
            cur_y += step_y;
            lines_drawn += 1;
        }
        return lines_drawn;
    }

    pub fn drawProgressBar(
        self: *Canvas,
        rect: Rect,
        pct: u8,
        track_color: Color,
        fill_color: Color,
        border_color: Color,
    ) void {
        self.fillRect(rect, track_color);
        const clamped: u32 = @min(pct, 100);
        const inner = rect.inset(1);
        const fill_w: u16 = @intCast((@as(u32, inner.w) * clamped) / 100);
        if (fill_w > 0 and inner.h > 0) {
            self.fillRect(.{ .x = inner.x, .y = inner.y, .w = fill_w, .h = inner.h }, fill_color);
        }
        self.strokeRect(rect, 1, border_color);
    }

    pub fn drawBadge(
        self: *Canvas,
        x: i16,
        y: i16,
        text: []const u8,
        bg: Color,
        fg: Color,
    ) u16 {
        const w: u16 = font.measureWidth(text, 1) + 8;
        const rect = Rect{ .x = x, .y = y, .w = w, .h = 13 };
        self.fillRect(rect, bg);
        self.drawTextInRect(rect, text, .center, fg, 1);
        return w;
    }

    pub fn drawBatteryIcon(self: *Canvas, x: i16, y: i16, pct: u8, charging: bool, fg: Color, fill: Color) void {
        self.strokeRect(.{ .x = x, .y = y, .w = 18, .h = 10 }, 1, fg);
        self.fillRect(.{ .x = x + 18, .y = y + 3, .w = 2, .h = 4 }, fg);
        const inner_w: u16 = @intCast((@as(u32, @min(pct, 100)) * 14) / 100);
        if (inner_w > 0) {
            self.fillRect(.{ .x = x + 2, .y = y + 2, .w = inner_w, .h = 6 }, fill);
        }
        if (charging) {
            self.drawLine(x + 10, y + 1, x + 7, y + 5, .accent_yellow);
            self.drawLine(x + 7, y + 5, x + 11, y + 5, .accent_yellow);
            self.drawLine(x + 11, y + 5, x + 8, y + 8, .accent_yellow);
        }
    }

    pub fn drawWifiIcon(self: *Canvas, x: i16, y: i16, bars: u8, active_color: Color, muted_color: Color) void {
        var i: u8 = 0;
        while (i < 4) : (i += 1) {
            const h: u16 = 3 + @as(u16, i) * 2;
            const bx: i16 = x + @as(i16, i) * 3;
            const by: i16 = y + 10 - @as(i16, @intCast(h));
            self.fillRect(.{ .x = bx, .y = by, .w = 2, .h = h }, if (i < bars) active_color else muted_color);
        }
    }

    pub fn drawLockIcon(self: *Canvas, x: i16, y: i16, color: Color) void {
        self.strokeRect(.{ .x = x + 2, .y = y, .w = 6, .h = 5 }, 1, color);
        self.fillRect(.{ .x = x, .y = y + 4, .w = 10, .h = 7 }, color);
    }

    pub fn drawMusicIcon(self: *Canvas, x: i16, y: i16, color: Color) void {
        self.drawVLine(x + 3, y + 1, 7, color);
        self.drawVLine(x + 8, y, 7, color);
        self.drawLine(x + 3, y + 1, x + 8, y, color);
        self.fillRect(.{ .x = x + 1, .y = y + 7, .w = 3, .h = 3 }, color);
        self.fillRect(.{ .x = x + 6, .y = y + 6, .w = 3, .h = 3 }, color);
    }

    pub fn frameHash(self: *const Canvas) u64 {
        var h: u64 = 0xcbf29ce484222325;
        const dims = [4]u8{
            @truncate(self.width),
            @truncate(self.width >> 8),
            @truncate(self.height),
            @truncate(self.height >> 8),
        };
        for (dims) |b| {
            h ^= b;
            h *%= 0x100000001b3;
        }
        const count = @as(usize, self.width) * @as(usize, self.height);
        for (self.pixels[0..count]) |p| {
            h ^= p;
            h *%= 0x100000001b3;
        }
        return h;
    }

    pub fn ppmMaxBytes(width: u16, height: u16) usize {
        return 32 + @as(usize, width) * @as(usize, height) * 3;
    }

    pub fn encodePpm(self: *const Canvas, out: []u8) error{BufferTooSmall}![]const u8 {
        var hdr_buf: [32]u8 = undefined;
        const header = std.fmt.bufPrint(&hdr_buf, "P6\n{d} {d}\n255\n", .{ self.width, self.height }) catch
            return error.BufferTooSmall;
        const pixel_count = @as(usize, self.width) * @as(usize, self.height);
        const total = header.len + pixel_count * 3;
        if (out.len < total) return error.BufferTooSmall;
        @memcpy(out[0..header.len], header);
        var pos: usize = header.len;
        for (self.pixels[0..pixel_count]) |raw| {
            const c: Color = @fromBackingInt(@intCast(@min(raw, @as(u8, palette_rgb.len - 1))));
            const rgb = colorToRgb(c, self.eink_grayscale);
            out[pos] = rgb[0];
            out[pos + 1] = rgb[1];
            out[pos + 2] = rgb[2];
            pos += 3;
        }
        return out[0..total];
    }
};

// --- tests ---

test "canvas drawing, clipping, hash determinism, and P6 PPM encoding" {
    var fb = StaticFramebuffer(32, 24){};
    var c = fb.canvas();
    c.clear(.paper_bg);
    c.pushClip(.{ .x = 4, .y = 4, .w = 10, .h = 10 });
    c.fillRect(.{ .x = 0, .y = 0, .w = 32, .h = 24 }, .accent_blue);
    c.popClip();

    try std.testing.expectEqual(Color.paper_bg, c.getPixel(0, 0));
    try std.testing.expectEqual(Color.accent_blue, c.getPixel(4, 4));
    try std.testing.expectEqual(Color.paper_bg, c.getPixel(14, 14));

    const h1 = c.frameHash();
    c.drawText(2, 16, "OK", .paper_ink, 1);
    const h2 = c.frameHash();
    try std.testing.expect(h1 != h2);

    var ppm_buf: [Canvas.ppmMaxBytes(32, 24)]u8 = undefined;
    const ppm = try c.encodePpm(&ppm_buf);
    try std.testing.expect(std.mem.startsWith(u8, ppm, "P6\n32 24\n255\n"));
    try std.testing.expectEqual(@as(usize, 13 + 32 * 24 * 3), ppm.len);
}
