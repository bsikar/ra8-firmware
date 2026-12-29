//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Light / Inverted-Dark E-Ink theme tokens and pluggable `FontRenderer` vtable
//! (connects `fw_ttf`/`fw_fonts` seamlessly while falling back to the built-in
//! 5x7 ASCII bitmap renderer when unset).

const types = @import("../types.zig");
const canvas_mod = @import("../canvas.zig");

const Gray = types.Gray;
const Canvas = canvas_mod.Canvas;

pub const ThemeMode = enum(u8) {
    light = 0,
    dark = 1,

    pub fn toggled(self: ThemeMode) ThemeMode {
        return if (self == .light) .dark else .light;
    }
};

/// 16-gray E-Ink semantic color & scale tokens.
pub const Theme = struct {
    mode: ThemeMode = .light,
    bg: Gray = types.WHITE,
    surface: Gray = 14,
    surface_alt: Gray = types.LIGHT_GRAY,
    fg: Gray = types.BLACK,
    muted: Gray = 6,
    accent: Gray = types.DARK_GRAY,
    border: Gray = types.BLACK,
    highlight_bg: Gray = types.BLACK,
    highlight_fg: Gray = types.WHITE,
    font_scale: u8 = 2,
    font: ?FontRenderer = null,

    pub fn light() Theme {
        return .{ .mode = .light };
    }

    pub fn dark() Theme {
        return .{
            .mode = .dark,
            .bg = types.BLACK,
            .surface = 2,
            .surface_alt = types.DARK_GRAY,
            .fg = types.WHITE,
            .muted = 10,
            .accent = types.LIGHT_GRAY,
            .border = types.WHITE,
            .highlight_bg = types.WHITE,
            .highlight_fg = types.BLACK,
            .font_scale = 2,
            .font = null,
        };
    }

    pub fn forMode(mode: ThemeMode) Theme {
        return switch (mode) {
            .light => light(),
            .dark => dark(),
        };
    }

    pub fn withFont(self: Theme, renderer: ?FontRenderer) Theme {
        var copy = self;
        copy.font = renderer;
        return copy;
    }

    pub fn withScale(self: Theme, scale: u8) Theme {
        var copy = self;
        copy.font_scale = @max(@as(u8, 1), scale);
        return copy;
    }

    /// Measure `text` in pixels using the plugged `FontRenderer` or built-in 5x7 fallback.
    pub fn measureText(self: *const Theme, text: []const u8, size_px: u16) TextMetrics {
        if (self.font) |f| {
            if (f.measureText) |m_fn| {
                return m_fn(f.ptr, text, size_px);
            }
        }
        const scale = fallbackScale(size_px, self.font_scale);
        const w: u32 = @as(u32, @intCast(@min(text.len, 1024))) * 6 * scale;
        return .{
            .width = @intCast(@min(w, 65535)),
            .height = @intCast(@min(@as(u32, 7) * scale, 65535)),
            .ascent = @intCast(@min(@as(u32, 6) * scale, 65535)),
        };
    }

    /// Draw `text` using the plugged `FontRenderer` or built-in 5x7 fallback.
    pub fn drawText(
        self: *const Theme,
        canvas: *Canvas,
        x: u16,
        y: u16,
        text: []const u8,
        color: Gray,
        size_px: u16,
    ) void {
        if (text.len == 0) return;
        if (self.font) |f| {
            f.drawText(f.ptr, canvas, x, y, text, color, size_px);
            return;
        }
        const scale = fallbackScale(size_px, self.font_scale);
        canvas.drawText(x, y, text, color, scale);
    }
};

pub const TextMetrics = struct {
    width: u16 = 0,
    height: u16 = 0,
    ascent: u16 = 0,
};

/// Pluggable external font renderer vtable (e.g. `fw_ttf` / `fw_fonts`).
pub const FontRenderer = struct {
    ptr: *anyopaque,
    drawText: *const fn (
        ptr: *anyopaque,
        canvas: *Canvas,
        x: u16,
        y: u16,
        text: []const u8,
        color: Gray,
        size_px: u16,
    ) void,
    measureText: ?*const fn (ptr: *anyopaque, text: []const u8, size_px: u16) TextMetrics = null,
};

fn fallbackScale(size_px: u16, default_scale: u8) u8 {
    if (size_px == 0) return @max(@as(u8, 1), default_scale);
    const s = (size_px + 4) / 8;
    return @intCast(@max(@as(u16, 1), @min(s, 6)));
}

test "ui.Theme light/dark tokens and pluggable FontRenderer with 5x7 fallback" {
    const light = os.ui.Theme.light();
    const dark = os.ui.Theme.dark();
    try testing.expectEqual(os.WHITE, light.bg);
    try testing.expectEqual(os.BLACK, light.fg);
    try testing.expectEqual(os.BLACK, dark.bg);
    try testing.expectEqual(os.WHITE, dark.fg);
    try testing.expectEqual(os.ui.ThemeMode.dark, os.ui.ThemeMode.light.toggled());

    // Fallback measurement without external FontRenderer.
    const m = light.measureText("HELLO", 16);
    try testing.expect(m.width > 0);
    try testing.expect(m.height > 0);

    // Pluggable FontRenderer vtable intercepts measureText and drawText.
    const MockFont = struct {
        draws: u32 = 0,
        last_size: u16 = 0,

        fn draw(
            raw: *anyopaque,
            canvas: *os.Canvas,
            x: u16,
            y: u16,
            text: []const u8,
            color: os.Gray,
            size_px: u16,
        ) void {
            const self: *@This() = @ptrCast(@alignCast(raw));
            self.draws += 1;
            self.last_size = size_px;
            canvas.fillRect(os.Rect.init(x, y, @intCast(@min(text.len * 8, 200)), size_px), color);
        }

        fn measure(_: *anyopaque, text: []const u8, size_px: u16) os.ui.TextMetrics {
            return .{ .width = @intCast(text.len * 10), .height = size_px, .ascent = size_px };
        }
    };

    var mock = MockFont{};
    const themed = light.withFont(.{
        .ptr = @ptrCast(&mock),
        .drawText = MockFont.draw,
        .measureText = MockFont.measure,
    });
    try testing.expectEqual(@as(u16, 40), themed.measureText("TEST", 24).width);

    var dirty = os.DirtyTracker.init(200, 200, 8);
    var canvas = os.Canvas{ .viewport = os.Rect.init(0, 0, 200, 200), .dirty = &dirty };
    themed.drawText(&canvas, 10, 10, "TEST", os.BLACK, 24);
    try testing.expectEqual(@as(u32, 1), mock.draws);
    try testing.expectEqual(@as(u16, 24), mock.last_size);
    try testing.expect(dirty.isDirty());
}

const std = @import("std");
const testing = std.testing;
const os = @import("../fw_os.zig");
