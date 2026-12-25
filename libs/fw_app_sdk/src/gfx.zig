//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zero-heap immediate-mode 2D graphics & 5x7 bitmap text helper for `.fwapp`
//! SDK apps (`RA8FW-1807`). Renders exclusively via `drawRect` syscalls so it
//! requires zero dynamic memory and works identically across any display size.

const std = @import("std");
const sys = @import("syscall.zig");

pub const Rect = sys.Rect;

/// Standard ARGB8888 UI palette.
pub const Color = struct {
    pub const black: u32 = 0xFF000000;
    pub const white: u32 = 0xFFFFFFFF;
    pub const bg_dark: u32 = 0xFF141820;
    pub const panel: u32 = 0xFF1F2633;
    pub const border: u32 = 0xFF394457;
    pub const accent: u32 = 0xFF3B82F6;
    pub const accent_warm: u32 = 0xFFF59E0B;
    pub const success: u32 = 0xFF22C55E;
    pub const danger: u32 = 0xFFEF4444;
    pub const text_muted: u32 = 0xFF94A3B8;
};

/// Minimal 3x5 pixel bitmaps for ASCII digits, uppercase letters, and punctuation.
/// Packed as 5 rows of 3 bits (bits 2..0 = left..right), 15 bits total in u16.
fn glyph3x5(ch: u8) u16 {
    const c = std.ascii.toUpper(ch);
    return switch (c) {
        '0' => 0b111_101_101_101_111,
        '1' => 0b010_110_010_010_111,
        '2' => 0b111_001_111_100_111,
        '3' => 0b111_001_111_001_111,
        '4' => 0b101_101_111_001_001,
        '5' => 0b111_100_111_001_111,
        '6' => 0b111_100_111_101_111,
        '7' => 0b111_001_010_010_010,
        '8' => 0b111_101_111_101_111,
        '9' => 0b111_101_111_001_111,
        'A' => 0b010_101_111_101_101,
        'B' => 0b110_101_110_101_110,
        'C' => 0b011_100_100_100_011,
        'D' => 0b110_101_101_101_110,
        'E' => 0b111_100_110_100_111,
        'F' => 0b111_100_110_100_100,
        'G' => 0b011_100_101_101_011,
        'H' => 0b101_101_111_101_101,
        'I' => 0b111_010_010_010_111,
        'J' => 0b001_001_001_101_010,
        'K' => 0b101_101_110_101_101,
        'L' => 0b100_100_100_100_111,
        'M' => 0b101_111_111_101_101,
        'N' => 0b110_101_101_101_101,
        'O' => 0b010_101_101_101_010,
        'P' => 0b110_101_110_100_100,
        'Q' => 0b010_101_101_111_011,
        'R' => 0b110_101_110_101_101,
        'S' => 0b011_100_010_001_110,
        'T' => 0b111_010_010_010_010,
        'U' => 0b101_101_101_101_111,
        'V' => 0b101_101_101_101_010,
        'W' => 0b101_101_111_111_101,
        'X' => 0b101_101_010_101_101,
        'Y' => 0b101_101_010_010_010,
        'Z' => 0b111_001_010_100_111,
        '+' => 0b000_010_111_010_000,
        '-' => 0b000_000_111_000_000,
        '*' => 0b101_010_111_010_101,
        '/' => 0b001_001_010_100_100,
        '=' => 0b000_111_000_111_000,
        ':' => 0b000_010_000_010_000,
        '.' => 0b000_000_000_000_010,
        '<' => 0b001_010_100_010_001,
        '>' => 0b100_010_001_010_100,
        '%' => 0b101_001_010_100_101,
        '!' => 0b010_010_010_000_010,
        '?' => 0b110_001_010_000_010,
        '_' => 0b000_000_000_000_111,
        else => 0,
    };
}

/// Immediate-mode canvas parameterized by a `syscall.Client` type.
pub fn Canvas(comptime Host: type) type {
    return struct {
        const Self = @This();

        width: u16,
        height: u16,

        pub fn query() sys.Error!Self {
            const info = try Host.screenInfo();
            return .{ .width = info.width, .height = info.height };
        }

        pub fn clear(self: Self, argb: u32) sys.Error!void {
            if (self.width == 0 or self.height == 0) return;
            try Host.drawRect(.{ .x = 0, .y = 0, .w = self.width, .h = self.height }, argb);
        }

        pub fn fillRect(self: Self, r: Rect, argb: u32) sys.Error!void {
            if (r.w == 0 or r.h == 0) return;
            if (r.x >= self.width or r.y >= self.height) return;
            const cw: u16 = @intCast(@min(@as(u32, r.w), @as(u32, self.width - r.x)));
            const ch: u16 = @intCast(@min(@as(u32, r.h), @as(u32, self.height - r.y)));
            if (cw == 0 or ch == 0) return;
            try Host.drawRect(.{ .x = r.x, .y = r.y, .w = cw, .h = ch }, argb);
        }

        pub fn drawBorder(self: Self, r: Rect, thickness: u16, argb: u32) sys.Error!void {
            if (r.w == 0 or r.h == 0 or thickness == 0) return;
            const t = @min(thickness, @min(r.w, r.h));
            try self.fillRect(.{ .x = r.x, .y = r.y, .w = r.w, .h = t }, argb);
            if (std.math.add(u16, r.y, r.h - t)) |by| {
                try self.fillRect(.{ .x = r.x, .y = by, .w = r.w, .h = t }, argb);
            } else |_| {}
            try self.fillRect(.{ .x = r.x, .y = r.y, .w = t, .h = r.h }, argb);
            if (std.math.add(u16, r.x, r.w - t)) |rx| {
                try self.fillRect(.{ .x = rx, .y = r.y, .w = t, .h = r.h }, argb);
            } else |_| {}
        }

        pub fn drawChar(self: Self, x: u16, y: u16, ch: u8, scale: u16, argb: u32) sys.Error!void {
            const bits = glyph3x5(ch);
            if (bits == 0 or scale == 0) return;
            var row: u16 = 0;
            while (row < 5) : (row += 1) {
                var col: u16 = 0;
                while (col < 3) : (col += 1) {
                    const shift: u4 = @intCast(14 - (row * 3 + col));
                    if (((bits >> shift) & 1) != 0) {
                        const dx = std.math.mul(u16, col, scale) catch continue;
                        const dy = std.math.mul(u16, row, scale) catch continue;
                        const px = std.math.add(u16, x, dx) catch continue;
                        const py = std.math.add(u16, y, dy) catch continue;
                        try self.fillRect(.{ .x = px, .y = py, .w = scale, .h = scale }, argb);
                    }
                }
            }
        }

        pub fn drawText(self: Self, x: u16, y: u16, text: []const u8, scale: u16, argb: u32) sys.Error!void {
            if (scale == 0) return;
            const advance = std.math.mul(u16, 4, scale) catch return;
            var cx = x;
            for (text) |ch| {
                if (cx >= self.width) break;
                try self.drawChar(cx, y, ch, scale, argb);
                cx = std.math.add(u16, cx, advance) catch break;
            }
        }

        pub fn drawButton(
            self: Self,
            r: Rect,
            label: []const u8,
            bg: u32,
            fg: u32,
            scale: u16,
        ) sys.Error!void {
            try self.fillRect(r, bg);
            try self.drawBorder(r, 1, Color.border);
            const scaled_len = std.math.mul(usize, label.len, 4) catch r.w;
            const total_w = std.math.mul(usize, scaled_len, scale) catch r.w;
            const text_w: u16 = @intCast(@min(@as(usize, r.w), total_w));
            const text_h: u16 = @intCast(@min(@as(u32, 5) * scale, r.h));
            const tx = r.x +| (r.w -| text_w) / 2;
            const ty = r.y +| (r.h -| text_h) / 2;
            try self.drawText(tx, ty, label, scale, fg);
        }

        pub fn drawProgressBar(
            self: Self,
            r: Rect,
            numerator: u32,
            denominator: u32,
            bg: u32,
            fill: u32,
        ) sys.Error!void {
            try self.fillRect(r, bg);
            if (denominator == 0 or r.w <= 2 or r.h <= 2) return;
            const inner_w: u32 = r.w - 2;
            const clamped = @min(numerator, denominator);
            const fw: u16 = @intCast((@as(u64, inner_w) * clamped) / denominator);
            if (fw > 0 and r.x < std.math.maxInt(u16) and r.y < std.math.maxInt(u16)) {
                try self.fillRect(.{ .x = r.x + 1, .y = r.y + 1, .w = fw, .h = r.h - 2 }, fill);
            }
            try self.drawBorder(r, 1, Color.border);
        }
    };
}

test "glyph3x5 folds ASCII case and returns zero for unmapped characters" {
    try std.testing.expectEqual(glyph3x5('A'), glyph3x5('a'));
    try std.testing.expectEqual(glyph3x5('Z'), glyph3x5('z'));
    try std.testing.expect(glyph3x5('0') != 0);
    try std.testing.expect(glyph3x5('+') != 0);
    try std.testing.expectEqual(@as(u16, 0), glyph3x5(' '));
    try std.testing.expectEqual(@as(u16, 0), glyph3x5(0x7F));
}
