//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Freestanding 2D drawing primitives for the 1024x600 espresso dashboard:
//! rectangles, borders, progress bars, Bresenham thick polylines for live shot
//! curves, and an embedded 5x7 ASCII bitmap font with 1x..8x integer scaling.
//! Accepts an optional hardware DRW (Dave2D) fill hook on RA8D2 silicon while
//! providing bit-exact software rasterization for host and emulator previews.

const std = @import("std");
const fb = @import("framebuffer.zig");

pub const DrwFillFn = *const fn (ctx: *anyopaque, rect: fb.Rect, color: fb.ColorId) void;

pub const DrwAccel = struct {
    ctx: *anyopaque,
    fillRect: DrwFillFn,
};

pub fn fillRect(
    comptime mode: fb.BufferMode,
    surf: *fb.Surface(mode),
    rect: fb.Rect,
    color: fb.ColorId,
    drw: ?DrwAccel,
) void {
    const clamped = rect.clampToScreen();
    if (clamped.isEmpty()) return;
    if (drw) |accel| {
        accel.fillRect(accel.ctx, clamped, color);
        surf.dirty.mark(clamped);
        return;
    }
    surf.fillRectRaw(clamped, color);
}

pub fn drawRectOutline(
    comptime mode: fb.BufferMode,
    surf: *fb.Surface(mode),
    rect: fb.Rect,
    thickness: u16,
    color: fb.ColorId,
    drw: ?DrwAccel,
) void {
    if (rect.isEmpty() or thickness == 0) return;
    const t = @min(thickness, @min(rect.w, rect.h));
    fillRect(mode, surf, .{ .x = rect.x, .y = rect.y, .w = rect.w, .h = t }, color, drw);
    fillRect(mode, surf, .{ .x = rect.x, .y = rect.bottom() - t, .w = rect.w, .h = t }, color, drw);
    fillRect(mode, surf, .{ .x = rect.x, .y = rect.y, .w = t, .h = rect.h }, color, drw);
    fillRect(mode, surf, .{ .x = rect.right() - t, .y = rect.y, .w = t, .h = rect.h }, color, drw);
}

pub fn drawCard(
    comptime mode: fb.BufferMode,
    surf: *fb.Surface(mode),
    rect: fb.Rect,
    fill_color: fb.ColorId,
    border_color: fb.ColorId,
    focused: bool,
    drw: ?DrwAccel,
) void {
    fillRect(mode, surf, rect, fill_color, drw);
    drawRectOutline(
        mode,
        surf,
        rect,
        if (focused) 3 else 2,
        if (focused) .focus_ring else border_color,
        drw,
    );
}

pub fn drawProgressBar(
    comptime mode: fb.BufferMode,
    surf: *fb.Surface(mode),
    rect: fb.Rect,
    pct: u8,
    fill_color: fb.ColorId,
    drw: ?DrwAccel,
) void {
    fillRect(mode, surf, rect, .panel_alt, drw);
    drawRectOutline(mode, surf, rect, 1, .border, drw);
    const clamped_pct: u32 = @min(pct, 100);
    if (rect.w > 4 and rect.h > 4 and clamped_pct > 0) {
        const inner_w: u16 = @intCast((@as(u32, rect.w - 4) * clamped_pct) / 100);
        if (inner_w > 0) {
            fillRect(mode, surf, .{
                .x = rect.x + 2,
                .y = rect.y + 2,
                .w = inner_w,
                .h = rect.h - 4,
            }, fill_color, drw);
        }
    }
}

pub fn drawLine(
    comptime mode: fb.BufferMode,
    surf: *fb.Surface(mode),
    x0_in: i32,
    y0_in: i32,
    x1_in: i32,
    y1_in: i32,
    thickness: u16,
    color: fb.ColorId,
) void {
    var x0 = x0_in;
    var y0 = y0_in;
    const dx: i32 = @intCast(@abs(x1_in - x0_in));
    const sx: i32 = if (x0_in < x1_in) 1 else -1;
    const dy: i32 = -@as(i32, @intCast(@abs(y1_in - y0_in)));
    const sy: i32 = if (y0_in < y1_in) 1 else -1;
    var err: i32 = dx + dy;
    const half: i32 = @intCast(thickness / 2);
    const span: i32 = @intCast(@max(@as(u16, 1), thickness));

    const min_x: i32 = @max(0, @min(x0_in, x1_in) - half);
    const min_y: i32 = @max(0, @min(y0_in, y1_in) - half);
    const max_x: i32 = @min(@as(i32, fb.width) - 1, @max(x0_in, x1_in) + span);
    const max_y: i32 = @min(@as(i32, fb.height) - 1, @max(y0_in, y1_in) + span);
    if (max_x >= min_x and max_y >= min_y) {
        surf.dirty.mark(.{
            .x = @intCast(min_x),
            .y = @intCast(min_y),
            .w = @intCast(max_x - min_x + 1),
            .h = @intCast(max_y - min_y + 1),
        });
    }

    var guard: u32 = 0;
    const max_steps: u32 = @intCast(@as(u32, fb.width) + @as(u32, fb.height) + 4);
    while (guard < max_steps) : (guard += 1) {
        var oy: i32 = 0;
        while (oy < span) : (oy += 1) {
            var ox: i32 = 0;
            while (ox < span) : (ox += 1) {
                const px = x0 + ox - half;
                const py = y0 + oy - half;
                if (px >= 0 and px < fb.width and py >= 0 and py < fb.height) {
                    surf.putPixel(@intCast(px), @intCast(py), color);
                }
            }
        }
        if (x0 == x1_in and y0 == y1_in) break;
        const e2 = err * 2;
        if (e2 >= dy) {
            err += dy;
            x0 += sx;
        }
        if (e2 <= dx) {
            err += dx;
            y0 += sy;
        }
    }
}

/// Draw crisp integer-scaled 5x7 ASCII text (uppercase/digits/punctuation).
pub fn drawText(
    comptime mode: fb.BufferMode,
    surf: *fb.Surface(mode),
    x: u16,
    y: u16,
    scale: u8,
    color: fb.ColorId,
    text: []const u8,
) void {
    const s: u16 = @max(@as(u16, 1), @min(@as(u16, scale), 8));
    const adv: u16 = 6 * s;
    const total_w: u16 = @intCast(@min(@as(u32, fb.width), @as(u32, @intCast(text.len)) * adv));
    surf.dirty.mark(.{ .x = x, .y = y, .w = total_w, .h = 7 * s });

    var cx: u16 = x;
    for (text) |raw_ch| {
        if (cx >= fb.width) break;
        const glyph = glyph5x7(std.ascii.toUpper(raw_ch));
        var row: u16 = 0;
        while (row < 7) : (row += 1) {
            const bits = glyph[row];
            var col: u16 = 0;
            while (col < 5) : (col += 1) {
                const shift: u3 = @intCast(4 - col);
                if (((bits >> shift) & 1) != 0) {
                    var sy: u16 = 0;
                    while (sy < s) : (sy += 1) {
                        var sx: u16 = 0;
                        while (sx < s) : (sx += 1) {
                            const px = cx +| (col * s + sx);
                            const py = y +| (row * s + sy);
                            if (px < fb.width and py < fb.height) {
                                surf.putPixel(px, py, color);
                            }
                        }
                    }
                }
            }
        }
        cx +|= adv;
    }
}

pub fn textWidthPx(len: usize, scale: u8) u16 {
    const s: u32 = @max(@as(u32, 1), @min(@as(u32, scale), 8));
    return @intCast(@min(@as(u32, fb.width), @as(u32, @intCast(len)) * 6 * s));
}

/// Compact 5x7 uppercase + digit + symbol glyph table (each row is 5 MSB bits).
fn glyph5x7(ch: u8) [7]u5 {
    return switch (ch) {
        '0' => .{ 0x0E, 0x11, 0x13, 0x15, 0x19, 0x11, 0x0E },
        '1' => .{ 0x04, 0x0C, 0x04, 0x04, 0x04, 0x04, 0x0E },
        '2' => .{ 0x0E, 0x11, 0x01, 0x06, 0x08, 0x10, 0x1F },
        '3' => .{ 0x1E, 0x01, 0x01, 0x0E, 0x01, 0x01, 0x1E },
        '4' => .{ 0x02, 0x06, 0x0A, 0x12, 0x1F, 0x02, 0x02 },
        '5' => .{ 0x1F, 0x10, 0x1E, 0x01, 0x01, 0x11, 0x0E },
        '6' => .{ 0x0E, 0x10, 0x1E, 0x11, 0x11, 0x11, 0x0E },
        '7' => .{ 0x1F, 0x01, 0x02, 0x04, 0x08, 0x08, 0x08 },
        '8' => .{ 0x0E, 0x11, 0x11, 0x0E, 0x11, 0x11, 0x0E },
        '9' => .{ 0x0E, 0x11, 0x11, 0x0F, 0x01, 0x01, 0x0E },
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
        '.' => .{ 0x00, 0x00, 0x00, 0x00, 0x00, 0x0C, 0x0C },
        ':' => .{ 0x00, 0x0C, 0x0C, 0x00, 0x0C, 0x0C, 0x00 },
        '-' => .{ 0x00, 0x00, 0x00, 0x1F, 0x00, 0x00, 0x00 },
        '+' => .{ 0x00, 0x04, 0x04, 0x1F, 0x04, 0x04, 0x00 },
        '/' => .{ 0x01, 0x02, 0x02, 0x04, 0x08, 0x08, 0x10 },
        '%' => .{ 0x19, 0x1A, 0x02, 0x04, 0x08, 0x0B, 0x13 },
        '|' => .{ 0x04, 0x04, 0x04, 0x04, 0x04, 0x04, 0x04 },
        '>' => .{ 0x10, 0x08, 0x04, 0x02, 0x04, 0x08, 0x10 },
        '<' => .{ 0x02, 0x04, 0x08, 0x10, 0x08, 0x04, 0x02 },
        '!' => .{ 0x04, 0x04, 0x04, 0x04, 0x04, 0x00, 0x04 },
        '&' => .{ 0x0C, 0x12, 0x14, 0x08, 0x15, 0x12, 0x0D },
        ' ' => .{ 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00 },
        else => .{ 0x00, 0x0E, 0x0A, 0x0E, 0x00, 0x00, 0x00 },
    };
}

// ============================================================================
// Unit tests
// ============================================================================

test "drawText renders scaled 6:30 AM numerals into framebuffer" {
    const S = fb.Surface(.clut8_double);
    const surf = try std.testing.allocator.create(S);
    defer std.testing.allocator.destroy(surf);
    surf.initInPlace();

    drawText(.clut8_double, surf, 40, 80, 6, .text_primary, "93.0C");
    _ = surf.commitOnVsync();

    // Sample inside the drawn text bounding box to confirm lit pixels exist.
    var lit: usize = 0;
    const expected = fb.colorRgb888(.text_primary);
    var y: u16 = 80;
    while (y < 80 + 42) : (y += 1) {
        var x: u16 = 40;
        while (x < 40 + 180) : (x += 1) {
            const p = surf.getPixelRgb888(x, y, true);
            if (p.r == expected.r and p.g == expected.g and p.b == expected.b) lit += 1;
        }
    }
    try std.testing.expect(lit > 500);
}

test "drawLine plots diagonal trace and invokes optional DRW accel on fillRect" {
    const S = fb.Surface(.rgb565_single);
    const surf = try std.testing.allocator.create(S);
    defer std.testing.allocator.destroy(surf);
    surf.initInPlace();
    _ = surf.commitOnVsync();

    const AccelCtx = struct {
        calls: u32 = 0,
        fn fill(ctx: *anyopaque, _: fb.Rect, _: fb.ColorId) void {
            const self: *@This() = @ptrCast(@alignCast(ctx));
            self.calls += 1;
        }
    };
    var actx: AccelCtx = .{};
    fillRect(.rgb565_single, surf, .{ .x = 0, .y = 0, .w = 100, .h = 50 }, .panel, .{
        .ctx = &actx,
        .fillRect = AccelCtx.fill,
    });
    try std.testing.expectEqual(@as(u32, 1), actx.calls);

    drawLine(.rgb565_single, surf, 10, 100, 110, 200, 3, .pressure_cyan);
    const mid = surf.getPixelRgb888(60, 150, true);
    try std.testing.expectEqual(fb.colorRgb888(.pressure_cyan).r & 0xF8, mid.r);
}
