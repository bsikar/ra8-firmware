//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pull-down Quick Settings shade: dual warm/cool frontlight sliders,
//! dark-mode invert, Wi-Fi/BT/audio-route toggles, and manual GC16 refresh.

const types = @import("../types.zig");
const canvas_mod = @import("../canvas.zig");
const services_mod = @import("../services.zig");
const os_mod = @import("../os.zig");
const theme_mod = @import("theme.zig");

const Rect = types.Rect;
const RefreshMode = types.RefreshMode;
const TouchEvent = types.TouchEvent;
const Canvas = canvas_mod.Canvas;
const OutputRoute = services_mod.OutputRoute;
const Os = os_mod.Os;
const Theme = theme_mod.Theme;
const ThemeMode = theme_mod.ThemeMode;

pub const ShadeSnapshot = struct {
    warm: u8 = 0,
    cool: u8 = 0,
    theme_mode: ThemeMode = .light,
    wifi_enabled: bool = false,
    bt_enabled: bool = false,
    audio_route: OutputRoute = .se_3_5mm,
};

pub const ShadeAction = union(enum) {
    none,
    dismissed,
    set_frontlight: struct { warm: u8, cool: u8 },
    toggle_dark_mode,
    toggle_wifi,
    toggle_bt,
    cycle_audio_route,
    force_gc16,
};

pub const QuickShade = struct {
    open: bool = false,

    pub fn isOpen(self: *const QuickShade) bool {
        return self.open;
    }

    pub fn openShade(self: *QuickShade) void {
        self.open = true;
    }

    pub fn closeShade(self: *QuickShade) void {
        self.open = false;
    }

    pub fn panelRect(viewport: Rect) Rect {
        const h: u16 = @min(@as(u16, 360), viewport.h);
        return Rect.init(0, 0, viewport.w, h);
    }

    pub fn warmSliderRect(viewport: Rect) Rect {
        const p = panelRect(viewport);
        return Rect.init(24, 56, p.w -| 48, 36);
    }

    pub fn coolSliderRect(viewport: Rect) Rect {
        const p = panelRect(viewport);
        return Rect.init(24, 128, p.w -| 48, 36);
    }

    pub fn toggleRowRect(viewport: Rect) Rect {
        const p = panelRect(viewport);
        return Rect.init(24, 200, p.w -| 48, 96);
    }

    pub fn handleTouch(
        self: *QuickShade,
        viewport: Rect,
        touch: TouchEvent,
        current: ShadeSnapshot,
    ) ShadeAction {
        if (!self.open) return .none;
        const p = panelRect(viewport);

        if (touch.action == .swipe_up) {
            self.open = false;
            return .dismissed;
        }
        if (!p.contains(touch.x, touch.y)) {
            if (touch.action == .tap or touch.action == .up) {
                self.open = false;
                return .dismissed;
            }
            return .none;
        }

        // Sliders react to down, move, tap, and up for immediate tactile feedback.
        const warm_r = warmSliderRect(viewport);
        if (warm_r.contains(touch.x, touch.y)) {
            const level = sliderValue(warm_r, touch.x);
            return .{ .set_frontlight = .{ .warm = level, .cool = current.cool } };
        }
        const cool_r = coolSliderRect(viewport);
        if (cool_r.contains(touch.x, touch.y)) {
            const level = sliderValue(cool_r, touch.x);
            return .{ .set_frontlight = .{ .warm = current.warm, .cool = level } };
        }

        if (touch.action != .tap and touch.action != .up) return .none;

        // 5 equal toggle tiles: [DARK] [WIFI] [BT] [ROUTE] [GC16]
        const row = toggleRowRect(viewport);
        if (row.contains(touch.x, touch.y) and row.w > 0) {
            const idx = (@as(usize, touch.x - row.x) * 5) / @as(usize, row.w);
            return switch (@min(idx, 4)) {
                0 => .toggle_dark_mode,
                1 => .toggle_wifi,
                2 => .toggle_bt,
                3 => .cycle_audio_route,
                else => .force_gc16,
            };
        }
        return .none;
    }

    /// Apply a `ShadeAction` directly to an `os.Os` instance and mutable theme mode.
    pub fn applyToOs(os_inst: *Os, theme_mode: *ThemeMode, action: ShadeAction) void {
        switch (action) {
            .none, .dismissed => {},
            .set_frontlight => |fl| os_inst.setFrontlight(fl.warm, fl.cool),
            .toggle_dark_mode => {
                theme_mode.* = theme_mode.toggled();
                os_inst.compositor.forceFullRefresh();
            },
            .toggle_wifi => {
                const next = !os_inst.services.settings.getBool(.wifi_enabled);
                _ = os_inst.services.settings.setBool(.wifi_enabled, next);
                os_inst.setConnectivityStatus(next, 0, os_inst.bt_connected, os_inst.bt_audio_active);
            },
            .toggle_bt => {
                const next = !os_inst.services.settings.getBool(.bt_enabled);
                _ = os_inst.services.settings.setBool(.bt_enabled, next);
                os_inst.setConnectivityStatus(os_inst.wifi_connected, os_inst.wifi_rssi_bars, next, os_inst.bt_audio_active and next);
            },
            .cycle_audio_route => {
                const next_route: OutputRoute = switch (os_inst.services.audio.status().route) {
                    .se_3_5mm => .bal_4_4mm,
                    .bal_4_4mm => .bluetooth,
                    .bluetooth => .usb_dac,
                    .usb_dac => .se_3_5mm,
                };
                os_inst.services.audio.setOutputRoute(next_route) catch {};
            },
            .force_gc16 => os_inst.compositor.forceFullRefresh(),
        }
    }

    pub fn render(
        self: *const QuickShade,
        canvas: *Canvas,
        theme: *const Theme,
        snap: ShadeSnapshot,
    ) RefreshMode {
        if (!self.open) return .none;
        const b = canvas.bounds();
        const p = panelRect(b);
        canvas.fillRect(p, theme.surface);
        canvas.drawHLine(p.x, p.y + p.h -| 2, p.w, theme.border);
        canvas.drawHLine(p.x, p.y + p.h -| 1, p.w, theme.border);

        theme.drawText(canvas, 24, 16, "QUICK SETTINGS", theme.fg, 18);

        theme.drawText(canvas, 24, 38, "WARM LIGHT", theme.muted, 12);
        drawSlider(canvas, theme, warmSliderRect(b), snap.warm);

        theme.drawText(canvas, 24, 110, "COOL LIGHT", theme.muted, 12);
        drawSlider(canvas, theme, coolSliderRect(b), snap.cool);

        const row = toggleRowRect(b);
        const tile_w: u16 = @max(@as(u16, 16), row.w / 5);
        const route_label: []const u8 = switch (snap.audio_route) {
            .se_3_5mm => "3.5SE",
            .bal_4_4mm => "4.4BAL",
            .bluetooth => "BT",
            .usb_dac => "USB",
        };
        drawTile(canvas, theme, Rect.init(row.x + 2, row.y, tile_w -| 6, row.h), "DARK", snap.theme_mode == .dark);
        drawTile(canvas, theme, Rect.init(row.x + tile_w + 2, row.y, tile_w -| 6, row.h), "WIFI", snap.wifi_enabled);
        drawTile(canvas, theme, Rect.init(row.x + tile_w * 2 + 2, row.y, tile_w -| 6, row.h), "BT", snap.bt_enabled);
        drawTile(canvas, theme, Rect.init(row.x + tile_w * 3 + 2, row.y, tile_w -| 6, row.h), route_label, true);
        drawTile(canvas, theme, Rect.init(row.x + tile_w * 4 + 2, row.y, tile_w -| 6, row.h), "GC16", false);

        return .du;
    }
};

fn sliderValue(rect: Rect, x: u16) u8 {
    if (rect.w <= 1) return 0;
    const clamped_x = @min(@max(x, rect.x), rect.x + rect.w - 1);
    const rel = clamped_x - rect.x;
    return @intCast((@as(u32, rel) * 255) / @as(u32, rect.w - 1));
}

fn drawSlider(canvas: *Canvas, theme: *const Theme, rect: Rect, val: u8) void {
    canvas.fillRect(rect, theme.bg);
    canvas.strokeRect(rect, 2, theme.border);
    const inner_w = rect.w -| 4;
    const fill_w: u16 = @intCast((@as(u32, inner_w) * val) / 255);
    if (fill_w > 0) {
        canvas.fillRect(Rect.init(rect.x + 2, rect.y + 2, fill_w, rect.h -| 4), theme.accent);
    }
}

fn drawTile(canvas: *Canvas, theme: *const Theme, rect: Rect, label: []const u8, active: bool) void {
    canvas.fillRect(rect, if (active) theme.highlight_bg else theme.bg);
    canvas.strokeRect(rect, 2, theme.border);
    theme.drawText(
        canvas,
        rect.x + 8,
        rect.y + rect.h / 2 -| 7,
        label,
        if (active) theme.highlight_fg else theme.fg,
        14,
    );
}

test "ui.QuickShade sliders, toggles, dismissal, and applyToOs wiring" {
    const vp = os.Rect.init(0, 0, 1072, 1408);
    var shade = os.ui.QuickShade{};
    shade.openShade();
    try testing.expect(shade.isOpen());

    var runtime = os.Os.init(.{});
    defer runtime.deinit();
    var mode: os.ui.ThemeMode = .light;

    const snap = os.ui.ShadeSnapshot{ .warm = 0, .cool = 0, .theme_mode = mode };

    // Drag warm slider to midpoint -> ~127.
    const warm_r = os.ui.QuickShade.warmSliderRect(vp);
    const a_warm = shade.handleTouch(vp, .{
        .action = .move,
        .x = warm_r.x + warm_r.w / 2,
        .y = warm_r.y + warm_r.h / 2,
    }, snap);
    os.ui.QuickShade.applyToOs(&runtime, &mode, a_warm);
    try testing.expect(runtime.compositor.frontlight.warm >= 125 and runtime.compositor.frontlight.warm <= 129);

    // Tap toggle tiles: Dark mode, Wi-Fi, BT, Audio Route, GC16.
    const row = os.ui.QuickShade.toggleRowRect(vp);
    const tile_w = row.w / 5;
    const ty = row.y + row.h / 2;

    const a_dark = shade.handleTouch(vp, .{ .action = .tap, .x = row.x + tile_w / 2, .y = ty }, snap);
    try testing.expectEqual(os.ui.ShadeAction.toggle_dark_mode, a_dark);
    os.ui.QuickShade.applyToOs(&runtime, &mode, a_dark);
    try testing.expectEqual(os.ui.ThemeMode.dark, mode);

    const a_wifi = shade.handleTouch(vp, .{ .action = .tap, .x = row.x + tile_w + tile_w / 2, .y = ty }, snap);
    os.ui.QuickShade.applyToOs(&runtime, &mode, a_wifi);
    try testing.expect(runtime.wifi_connected);
    try testing.expectEqual(@as(u8, 0), runtime.wifi_rssi_bars);

    const a_bt = shade.handleTouch(vp, .{ .action = .tap, .x = row.x + tile_w * 2 + tile_w / 2, .y = ty }, snap);
    os.ui.QuickShade.applyToOs(&runtime, &mode, a_bt);
    try testing.expect(runtime.bt_connected);

    const a_route = shade.handleTouch(vp, .{ .action = .tap, .x = row.x + tile_w * 3 + tile_w / 2, .y = ty }, snap);
    os.ui.QuickShade.applyToOs(&runtime, &mode, a_route);
    try testing.expectEqual(os.OutputRoute.bal_4_4mm, runtime.services.audio.status().route);

    const a_gc16 = shade.handleTouch(vp, .{ .action = .tap, .x = row.x + tile_w * 4 + tile_w / 2, .y = ty }, snap);
    try testing.expectEqual(os.ui.ShadeAction.force_gc16, a_gc16);
    os.ui.QuickShade.applyToOs(&runtime, &mode, a_gc16);
    try testing.expect(runtime.compositor.force_full_refresh);

    // Render shade onto canvas.
    var canvas = runtime.compositor.beginAppCanvas();
    const theme = os.ui.Theme.forMode(mode);
    try testing.expectEqual(os.RefreshMode.du, shade.render(&canvas, &theme, snap));

    // Swipe up dismisses shade.
    try testing.expectEqual(os.ui.ShadeAction.dismissed, shade.handleTouch(vp, .{
        .action = .swipe_up,
        .x = 500,
        .y = 200,
    }, snap));
    try testing.expect(!shade.isOpen());
}

const std = @import("std");
const testing = std.testing;
const os = @import("../fw_os.zig");
