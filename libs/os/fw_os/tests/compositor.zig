//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie

const std = @import("std");
const testing = std.testing;
const os = @import("fw_os");

test "Compositor default 1072x1448 layout and mini-player viewport reservation" {
    var comp = os.Compositor.init(.{});
    try testing.expectEqual(os.Rect.init(0, 0, 1072, 40), comp.statusBarRect());
    try testing.expectEqual(os.Rect.init(0, 40, 1072, 1408), comp.appViewport());
    try testing.expect(!comp.isMiniPlayerVisible());

    // Active audio behind Reader reveals persistent mini-player bar.
    var audio = os.AudioStatus{ .state = .playing, .route = .bal_4_4mm };
    audio.setTitle("Kind of Blue");
    const changed = comp.syncMiniPlayer(audio, "reader");
    try testing.expect(changed);
    try testing.expect(comp.isMiniPlayerVisible());
    try testing.expectEqual(os.Rect.init(0, 1384, 1072, 64), comp.miniPlayerRect());
    try testing.expectEqual(os.Rect.init(0, 40, 1072, 1344), comp.appViewport());

    // Switching to DAP hides the redundant mini-player bar automatically.
    try testing.expect(comp.syncMiniPlayer(audio, "dap"));
    try testing.expect(!comp.isMiniPlayerVisible());
    try testing.expectEqual(os.Rect.init(0, 40, 1072, 1408), comp.appViewport());

    // Switching to Settings re-shows it; stopping audio hides it.
    try testing.expect(comp.syncMiniPlayer(audio, "settings"));
    try testing.expect(comp.isMiniPlayerVisible());
    audio.state = .stopped;
    try testing.expect(comp.syncMiniPlayer(audio, "settings"));
    try testing.expect(!comp.isMiniPlayerVisible());
}

test "Compositor touch routing: status bar, mini-player controls, and viewport-local coordinates" {
    var comp = os.Compositor.init(.{});
    var audio = os.AudioStatus{ .state = .playing };
    audio.setTitle("Track");
    _ = comp.syncMiniPlayer(audio, "reader");

    // Status bar tap -> quick shade; long-press -> switcher.
    try testing.expectEqual(os.CompositorAction.open_quick_shade, comp.routeTouch(.{
        .action = .tap,
        .x = 500,
        .y = 20,
    }));
    try testing.expectEqual(os.CompositorAction.open_switcher, comp.routeTouch(.{
        .action = .long_press,
        .x = 500,
        .y = 20,
    }));

    // Mini-player left 60% -> open DAP; right 40% -> prev / play-pause / next.
    try testing.expectEqual(os.CompositorAction.open_dap, comp.routeTouch(.{
        .action = .tap,
        .x = 200,
        .y = 1410,
    }));
    try testing.expectEqual(os.CompositorAction.audio_prev, comp.routeTouch(.{
        .action = .tap,
        .x = 680,
        .y = 1410,
    }));
    try testing.expectEqual(os.CompositorAction.audio_toggle_play_pause, comp.routeTouch(.{
        .action = .tap,
        .x = 840,
        .y = 1410,
    }));
    try testing.expectEqual(os.CompositorAction.audio_next, comp.routeTouch(.{
        .action = .tap,
        .x = 1000,
        .y = 1410,
    }));

    // App viewport touch is translated into viewport-local coordinates (y - 40).
    const routed = comp.routeTouch(.{ .action = .tap, .x = 123, .y = 240 });
    switch (routed) {
        .app_touch => |t| {
            try testing.expectEqual(@as(u16, 123), t.x);
            try testing.expectEqual(@as(u16, 200), t.y);
        },
        else => return error.UnexpectedAction,
    }
}

test "DirtyTracker coalesces nearby rects and collapses cleanly on saturation" {
    var dt = os.DirtyTracker.init(1072, 1448, 16);

    // Adjacent/nearby rects within 16px merge into one bounding rect.
    dt.mark(os.Rect.init(10, 10, 40, 40), .a2);
    dt.mark(os.Rect.init(60, 10, 40, 40), .du);
    try testing.expectEqual(@as(usize, 1), dt.slice().len);
    try testing.expectEqual(os.Rect.init(10, 10, 90, 40), dt.slice()[0]);
    try testing.expectEqual(os.RefreshMode.du, dt.requested_mode);

    // Distant rect remains separate.
    dt.mark(os.Rect.init(500, 800, 50, 50), .a2);
    try testing.expectEqual(@as(usize, 2), dt.slice().len);

    // Adding MAX_DIRTY_RECTS + 1 disjoint rects collapses into one bounding box.
    dt.clear();
    var i: u16 = 0;
    while (i < os.MAX_DIRTY_RECTS + 1) : (i += 1) {
        dt.mark(os.Rect.init(0, i * 60, 20, 20), .du);
    }
    try testing.expectEqual(@as(usize, 1), dt.slice().len);
    try testing.expectEqual(@as(u16, 0), dt.slice()[0].x);
    try testing.expectEqual(@as(u16, 0), dt.slice()[0].y);
}

test "Compositor smart refresh policy promotes periodic GC16 ghosting cleanup" {
    const SinkProbe = struct {
        flushes: u32 = 0,
        last: os.FrameFlush = .{},

        fn onFlush(raw: *anyopaque, flush: os.FrameFlush) void {
            const self: *@This() = @ptrCast(@alignCast(raw));
            self.flushes += 1;
            self.last = flush;
        }
    };

    var sink_probe = SinkProbe{};
    var comp = os.Compositor.init(.{
        .gc16_cadence = 3,
        .display_sink = .{ .ptr = @ptrCast(&sink_probe), .flush = SinkProbe.onFlush },
    });

    // First frame forces full-screen GC16 boot clear.
    const f0 = comp.commitFrame(.du);
    try testing.expect(f0.full_screen);
    try testing.expectEqual(os.RefreshMode.gc16, f0.mode);

    // Clean frame does not flush.
    const idle = comp.commitFrame(.none);
    try testing.expectEqual(os.RefreshMode.none, idle.mode);
    try testing.expectEqual(@as(u32, 1), sink_probe.flushes);

    // 3 partial updates run in A2/DU without full-screen GC16.
    var k: u32 = 0;
    while (k < 3) : (k += 1) {
        comp.markDirty(os.Rect.init(100, 200, 80, 40), .a2);
        const f = comp.commitFrame(.a2);
        try testing.expect(!f.full_screen);
        try testing.expectEqual(os.RefreshMode.a2, f.mode);
    }

    // 4th update hits gc16_cadence -> automatic full-screen GC16 cleanup!
    comp.markDirty(os.Rect.init(100, 200, 80, 40), .a2);
    const cleanup = comp.commitFrame(.a2);
    try testing.expect(cleanup.full_screen);
    try testing.expectEqual(os.RefreshMode.gc16, cleanup.mode);
    try testing.expectEqual(os.Rect.init(0, 0, 1072, 1448), cleanup.rect);
    try testing.expectEqual(@as(u16, 0), comp.partial_updates_since_gc16);

    // Explicit forceFullRefresh works immediately.
    comp.forceFullRefresh();
    const forced = comp.commitFrame(.none);
    try testing.expect(forced.full_screen);
    try testing.expectEqual(os.RefreshMode.gc16, forced.mode);
}

test "Compositor and Canvas render real 4bpp pixels for status bar, mini-player, and app" {
    const W: u16 = 160;
    const H: u16 = 160;
    var fb: [(W / 2) * H]u8 = @splat(0xFF);

    var comp = os.Compositor.init(.{
        .width = W,
        .height = H,
        .framebuffer = &fb,
        .pixel_format = .gray4_packed,
    });

    var sb = os.StatusBarState{
        .battery_pct = 85,
        .charging = true,
        .pd_desktop_mode = true,
        .wifi_connected = true,
        .bt_connected = true,
        .hour = 9,
        .minute = 41,
        .thermal_state = .warm,
    };
    sb.setActiveAppTitle("READER");
    comp.setStatusBar(sb);

    var audio = os.AudioStatus{ .state = .playing, .position_ms = 5000, .duration_ms = 10000 };
    audio.setTitle("BLUE");
    _ = comp.syncMiniPlayer(audio, "reader");

    // Draw into app canvas and verify clipping + pixel readback.
    var canvas = comp.beginAppCanvas();
    canvas.clear(os.WHITE);
    canvas.fillRect(os.Rect.init(10, 10, 20, 10), os.DARK_GRAY);
    canvas.strokeRect(os.Rect.init(40, 10, 10, 10), 2, os.BLACK);
    canvas.drawText(4, 30, "HI", os.BLACK, 1);

    const src8 = [_]u8{ 0x00, 0x80, 0xF0, 0x40 };
    canvas.blitGray8(os.Rect.init(60, 10, 2, 2), &src8, 2);
    try testing.expectEqual(os.DARK_GRAY, canvas.getPixel(15, 15));
    try testing.expectEqual(os.BLACK, canvas.getPixel(40, 10));
    try testing.expectEqual(os.BLACK, canvas.getPixel(60, 10));
    try testing.expectEqual(os.MID_GRAY, canvas.getPixel(61, 10));
    try testing.expectEqual(os.WHITE, canvas.getPixel(60, 11));
    try testing.expectEqual(os.DARK_GRAY, canvas.getPixel(61, 11));

    const flush = comp.commitFrame(.du);
    try testing.expectEqual(os.RefreshMode.gc16, flush.mode);

    // Verify status bar bottom divider line (y = statusBarHeight - 1) was painted BLACK.
    const sb_div_row = @as(usize, comp.statusBarHeight() - 1) * (W / 2);
    try testing.expectEqual(@as(u8, 0x00), fb[sb_div_row]);

    // Verify mini-player top divider line (y = H - miniPlayerHeight) was painted BLACK.
    const mp_div_row = @as(usize, H - comp.miniPlayerHeight()) * (W / 2);
    try testing.expectEqual(@as(u8, 0x00), fb[mp_div_row]);
}

test "Compositor frontlight warm/cool control, presets, and sink callback" {
    const FlProbe = struct {
        calls: u32 = 0,
        last: os.FrontlightState = .{},

        fn apply(raw: *anyopaque, st: os.FrontlightState) void {
            const self: *@This() = @ptrCast(@alignCast(raw));
            self.calls += 1;
            self.last = st;
        }
    };

    var fl_probe = FlProbe{};
    var comp = os.Compositor.init(.{
        .frontlight_sink = .{ .ptr = @ptrCast(&fl_probe), .apply = FlProbe.apply },
    });

    try testing.expect(comp.setFrontlight(180, 75));
    try testing.expectEqual(@as(u32, 1), fl_probe.calls);
    try testing.expectEqual(@as(u8, 180), fl_probe.last.warm);
    try testing.expectEqual(@as(u8, 75), fl_probe.last.cool);
    try testing.expect(fl_probe.last.enabled);

    // Redundant call does not fire sink again.
    try testing.expect(!comp.setFrontlight(180, 75));
    try testing.expectEqual(@as(u32, 1), fl_probe.calls);

    try testing.expect(comp.setFrontlightPreset(.warm_read));
    try testing.expectEqual(@as(u8, 200), comp.frontlight.warm);
    try testing.expectEqual(@as(u8, 40), comp.frontlight.cool);
    try testing.expectEqual(os.FrontlightPreset.warm_read, comp.frontlight.preset);

    try testing.expect(comp.setFrontlightPreset(.off));
    try testing.expect(!comp.frontlight.enabled);
}

test "Compositor dark_mode renders black status bar, white text, and dark divider" {
    const W: u16 = 160;
    const H: u16 = 160;
    var fb: [W * H]u8 = @splat(0xFF);

    var comp = os.Compositor.init(.{
        .width = W,
        .height = H,
        .framebuffer = &fb,
        .pixel_format = .gray8,
        .dark_mode = true,
    });
    var sb = os.StatusBarState{
        .battery_pct = 88,
        .hour = 14,
        .minute = 5,
        .dark_mode = true,
    };
    sb.setActiveAppTitle("Reader");
    comp.setStatusBar(sb);

    const flush = comp.commitFrame(.du);
    try testing.expectEqual(os.RefreshMode.gc16, flush.mode);

    const sb_h = comp.statusBarHeight();
    // Background pixel (0, 0) is BLACK (0x00 in gray8).
    try testing.expectEqual(@as(u8, 0x00), fb[0]);
    // Bottom divider row (y = sb_h - 1) is DARK_GRAY (0x44 in gray8).
    try testing.expectEqual(@as(u8, @as(u8, os.DARK_GRAY) * 17), fb[@as(usize, sb_h - 1) * W]);

    // At least one status-bar text pixel is WHITE (0xFF).
    var saw_white = false;
    var y: usize = 1;
    while (y + 1 < sb_h) : (y += 1) {
        var x: usize = 0;
        while (x < W) : (x += 1) {
            if (fb[y * W + x] == 0xFF) {
                saw_white = true;
                break;
            }
        }
        if (saw_white) break;
    }
    try testing.expect(saw_white);

    // Toggling back to light mode restores WHITE background and BLACK divider.
    comp.setDarkMode(false);
    _ = comp.commitFrame(.du);
    try testing.expectEqual(@as(u8, 0xFF), fb[0]);
    try testing.expectEqual(@as(u8, 0x00), fb[@as(usize, sb_h - 1) * W]);
}
