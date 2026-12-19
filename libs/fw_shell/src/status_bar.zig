//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Persistent top status bar renderer (title, playback badge, Wi-Fi, clock, battery, lock).

const std = @import("std");
const canvas_mod = @import("canvas.zig");
const services_mod = @import("services.zig");

pub const Canvas = canvas_mod.Canvas;
pub const Theme = canvas_mod.Theme;
pub const Rect = canvas_mod.Rect;
pub const SystemInfo = services_mod.SystemInfo;

pub const bar_height: u16 = 22;

pub const StatusBar = struct {
    pub fn render(
        canvas: *Canvas,
        theme: Theme,
        title: []const u8,
        sys: SystemInfo,
        audio_playing: bool,
    ) void {
        const w = canvas.width;
        canvas.fillRect(.{ .x = 0, .y = 0, .w = w, .h = bar_height }, theme.status_bg);
        canvas.drawHLine(0, @intCast(bar_height - 1), w, theme.border);

        // Left: lock icon (when locked) + screen title.
        var left_x: i16 = 6;
        if (sys.locked) {
            canvas.drawLockIcon(left_x, 5, .accent_amber);
            left_x += 14;
        }
        canvas.drawTextInRect(
            .{ .x = left_x, .y = 0, .w = w -| @as(u16, @intCast(left_x)) -| 116, .h = bar_height - 1 },
            title,
            .left,
            theme.status_fg,
            1,
        );

        // Right cluster: optional music icon, Wi-Fi bars, HH:MM clock, battery icon + %.
        const right_edge: i16 = @intCast(w);
        const batt_fill: canvas_mod.Color = if (sys.battery_pct <= 20)
            .accent_red
        else if (sys.charging)
            .accent_green
        else
            theme.status_fg;

        canvas.drawBatteryIcon(right_edge - 26, 6, sys.battery_pct, sys.charging, theme.status_fg, batt_fill);

        var pct_buf: [6]u8 = undefined;
        const pct_str = std.fmt.bufPrint(&pct_buf, "{d}%", .{sys.battery_pct}) catch "??%";
        canvas.drawTextInRect(
            .{ .x = right_edge - 56, .y = 0, .w = 27, .h = bar_height - 1 },
            pct_str,
            .right,
            theme.status_fg,
            1,
        );

        var time_buf: [8]u8 = undefined;
        const time_str = std.fmt.bufPrint(&time_buf, "{d:0>2}:{d:0>2}", .{ sys.hour % 24, sys.minute % 60 }) catch "00:00";
        canvas.drawTextInRect(
            .{ .x = right_edge - 92, .y = 0, .w = 34, .h = bar_height - 1 },
            time_str,
            .center,
            theme.status_fg,
            1,
        );

        const wifi_bars: u8 = if (sys.wifi_connected) sys.wifi_bars else 0;
        canvas.drawWifiIcon(right_edge - 109, 6, wifi_bars, theme.status_fg, theme.border);

        if (audio_playing) {
            canvas.drawMusicIcon(right_edge - 124, 6, theme.audio_accent);
        }
    }
};

// --- tests ---

test "status bar renders deterministically within its 22px strip" {
    var fb = canvas_mod.StaticFramebuffer(320, 40){};
    var c = fb.canvas();
    c.clear(.paper_bg);
    const theme = Theme.fromMode(.light);
    StatusBar.render(&c, theme, "Home", .{}, true);

    try std.testing.expectEqual(theme.status_bg, c.getPixel(1, 1));
    try std.testing.expectEqual(theme.border, c.getPixel(10, bar_height - 1));
    try std.testing.expectEqual(canvas_mod.Color.paper_bg, c.getPixel(10, bar_height + 2));
}
