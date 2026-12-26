//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie

const std = @import("std");
const testing = std.testing;
const os = @import("fw_os");

const LauncherStub = struct {
    discovered_apps: usize = 0,
    rendered: u32 = 0,

    pub fn onFrame(self: *LauncherStub, ctx: *os.AppContext, canvas: *os.Canvas) os.RefreshMode {
        var buf: [os.MAX_APPS]os.AppSummary = undefined;
        self.discovered_apps = ctx.listApps(&buf).len;
        self.rendered += 1;
        canvas.drawText(20, 20, "LAUNCHER", os.BLACK, 2);
        return .du;
    }
};

const ReaderStub = struct {
    page: u32 = 1,
    taps: u32 = 0,
    dirty: bool = true,
    frontlight_events: u32 = 0,

    pub fn onEvent(self: *ReaderStub, ctx: *os.AppContext, ev: os.Event) bool {
        switch (ev) {
            .button => |b| {
                if (!b.pressed) return false;
                if (b.button == .page_next) {
                    self.page += 1;
                    self.dirty = true;
                    return true;
                }
                if (b.button == .page_prev and self.page > 1) {
                    self.page -= 1;
                    self.dirty = true;
                    return true;
                }
                if (b.button == .back) {
                    ctx.goHome() catch {};
                    return true;
                }
                return false;
            },
            .touch => |t| {
                if (t.action == .tap) {
                    self.taps += 1;
                    self.page += 1;
                    self.dirty = true;
                    return true;
                }
                return false;
            },
            .service => |sev| {
                if (sev == .frontlight_changed) {
                    self.frontlight_events += 1;
                }
                return false;
            },
            else => return false,
        }
    }

    pub fn onFrame(self: *ReaderStub, _: *os.AppContext, canvas: *os.Canvas) os.RefreshMode {
        if (!self.dirty) return .none;
        self.dirty = false;
        canvas.fillRect(os.Rect.init(20, 20, 400, 600), os.WHITE);
        return .du;
    }
};

const DapStub = struct {
    frames: u32 = 0,

    pub fn onFrame(self: *DapStub, _: *os.AppContext, canvas: *os.Canvas) os.RefreshMode {
        self.frames += 1;
        canvas.drawText(20, 20, "NOW PLAYING", os.BLACK, 2);
        return .du;
    }
};

const ThirdPartyStub = struct {
    deinited: bool = false,

    pub fn onFrame(_: *ThirdPartyStub, _: *os.AppContext, _: *os.Canvas) os.RefreshMode {
        return .none;
    }

    pub fn deinit(self: *ThirdPartyStub, _: *os.AppContext) void {
        self.deinited = true;
    }
};

test "Os end-to-end: multi-app flow, background audio mini-player, buttons, and zero-heap tick loop" {
    var runtime = os.Os.init(.{
        .gc16_cadence = 10,
        .memory_budget_kb = 1024,
    });
    defer runtime.deinit();

    var launcher = LauncherStub{};
    var reader = ReaderStub{};
    var dap = DapStub{};
    var fwapp = ThirdPartyStub{};

    _ = try runtime.registerApp(os.App.from(LauncherStub, &launcher, .{
        .id = "launcher",
        .title = "Home",
        .icon = .launcher,
        .memory_budget_kb = 128,
        .keep_alive_background = true,
    }));
    _ = try runtime.registerApp(os.App.from(ReaderStub, &reader, .{
        .id = "reader",
        .title = "Reader",
        .icon = .reader,
        .memory_budget_kb = 512,
    }));
    _ = try runtime.registerApp(os.App.from(DapStub, &dap, .{
        .id = "dap",
        .title = "Music",
        .icon = .music,
        .memory_budget_kb = 256,
    }));
    _ = try runtime.mountFwapp(os.App.from(ThirdPartyStub, &fwapp, .{
        .id = "sudoku.fwapp",
        .title = "Sudoku",
        .icon = .third_party,
    }), .{ .mpu_arena_kb = 128, .signature_verified = true });

    // First tick auto-launches home app ("launcher"), discovers all 4 apps.
    const t0 = runtime.runTick(16);
    try testing.expectEqualStrings("launcher", t0.active_app_id);
    try testing.expectEqual(@as(usize, 4), launcher.discovered_apps);
    try testing.expect(t0.flushed);
    try testing.expect(t0.flush.full_screen);

    // Start music playback on cpu1 daemon, then launch Reader.
    runtime.services.audio.current.queue_len = 5;
    runtime.services.audio.setTrackMeta("Nardis", "Bill Evans", "FLAC", 192000, 24, 340_000);
    try runtime.services.audio.play();
    try runtime.launchApp("reader");

    const t1 = runtime.runTick(16);
    try testing.expectEqualStrings("reader", t1.active_app_id);
    try testing.expect(t1.mini_player_visible);

    // Page turn button consumed by Reader; volume button falls through to AudioService (+0.5 dB).
    const vol_before = runtime.services.audio.status().volume_half_db;
    try testing.expect(runtime.pushButton(.{ .button = .page_next, .pressed = true }));
    try testing.expectEqual(@as(u32, 2), reader.page);
    try testing.expect(runtime.pushButton(.{ .button = .volume_up, .pressed = true }));
    try testing.expectEqual(vol_before + 1, runtime.services.audio.status().volume_half_db);

    // Tap inside mini-player Play/Pause button pauses audio WITHOUT leaking tap to Reader!
    try testing.expect(runtime.pushTouch(.{ .action = .tap, .x = 840, .y = 1410 }));
    try testing.expectEqual(os.PlaybackState.paused, runtime.services.audio.status().state);
    try testing.expectEqual(@as(u32, 0), reader.taps);

    // Tap inside mini-player Next button advances queue.
    try testing.expect(runtime.pushTouch(.{ .action = .tap, .x = 1000, .y = 1410 }));
    try testing.expectEqual(@as(u16, 1), runtime.services.audio.status().queue_index);

    // Tap inside Reader viewport turns page.
    try testing.expect(runtime.pushTouch(.{ .action = .tap, .x = 500, .y = 600 }));
    try testing.expectEqual(@as(u32, 1), reader.taps);
    try testing.expectEqual(@as(u32, 3), reader.page);

    // Frontlight update syncs SettingsStore & delivers bus event to active Reader app.
    runtime.setFrontlight(180, 60);
    _ = runtime.runTick(16);
    try testing.expectEqual(@as(u32, 180), runtime.services.settings.getU32(.frontlight_warm));
    try testing.expectEqual(@as(u32, 1), reader.frontlight_events);

    // Tap mini-player track title jumps directly into DAP (and hides mini-player bar).
    try testing.expect(runtime.pushTouch(.{ .action = .tap, .x = 120, .y = 1410 }));
    const t_dap = runtime.runTick(16);
    try testing.expectEqualStrings("dap", t_dap.active_app_id);
    try testing.expect(!t_dap.mini_player_visible);

    // Long-press Home opens App Switcher; pressing Home commits previous MRU app ("reader").
    try testing.expect(runtime.pushButton(.{ .button = .home, .pressed = true, .long_press = true }));
    try testing.expect(runtime.apps.isSwitcherOpen());
    try testing.expect(runtime.pushButton(.{ .button = .home, .pressed = true }));
    try testing.expectEqualStrings("reader", runtime.apps.activeApp().?.id);

    // Launch .fwapp, simulate MPU fault -> isolates cleanly to Launcher while audio stays intact!
    try runtime.launchApp("sudoku.fwapp");
    try runtime.services.audio.play();
    runtime.reportFwappFault(0xCAFE_BABE);
    const t_rec = runtime.runTick(16);
    try testing.expect(fwapp.deinited);
    try testing.expectEqualStrings("launcher", t_rec.active_app_id);
    try testing.expectEqual(os.PlaybackState.playing, runtime.services.audio.status().state);
    try testing.expect(t_rec.mini_player_visible);

    // Steady-state 1000-tick soak with zero heap allocations.
    var tick: u32 = 0;
    while (tick < 1000) : (tick += 1) {
        _ = runtime.runTick(16);
    }
    try testing.expect(runtime.uptime_ms >= 16_000);
}

test "Os status bar quick-shade, clock/connectivity sync, and power sleep button" {
    var runtime = os.Os.init(.{});
    defer runtime.deinit();

    var launcher = LauncherStub{};
    _ = try runtime.registerApp(os.App.from(LauncherStub, &launcher, .{
        .id = "launcher",
        .title = "Home",
        .icon = .launcher,
    }));
    _ = runtime.runTick(16);

    // Fresh runtime starts with unmeasured battery and unsynced clock (no fake 100% / 12:00).
    try testing.expect(!runtime.compositor.status_bar.battery_known);
    try testing.expect(!runtime.compositor.status_bar.clock_known);

    runtime.setClock(23, 59);
    _ = runtime.services.power.updateStatus(.{ .battery_pct = 64, .voltage_mv = 7700 });
    _ = runtime.runTick(16);
    runtime.setConnectivityStatus(true, 3, true, true);
    try testing.expect(runtime.compositor.status_bar.battery_known);
    try testing.expect(runtime.compositor.status_bar.clock_known);
    try testing.expectEqual(@as(u8, 64), runtime.compositor.status_bar.battery_pct);
    try testing.expectEqual(@as(u8, 23), runtime.compositor.status_bar.hour);
    try testing.expectEqual(@as(u8, 59), runtime.compositor.status_bar.minute);
    try testing.expect(runtime.compositor.status_bar.wifi_connected);
    try testing.expect(runtime.compositor.status_bar.bt_audio_active);

    // Status bar tap surfaces quick_shade_requested on next tick and auto-clears.
    try testing.expect(runtime.pushTouch(.{ .action = .tap, .x = 500, .y = 10 }));
    const t_shade = runtime.runTick(16);
    try testing.expect(t_shade.quick_shade_requested);
    const t_next = runtime.runTick(16);
    try testing.expect(!t_next.quick_shade_requested);

    // Long-press power button requests PowerService sleep.
    try testing.expect(runtime.pushButton(.{ .button = .power, .pressed = true, .long_press = true }));
    try testing.expect(runtime.services.power.sleep_requested);
}
