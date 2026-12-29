//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! `os.Os` -- single zero-heap steady-state entry point combining `AppManager`,
//! `Compositor`, `Services`, and `ServiceBus`.

const types = @import("types.zig");
const canvas_mod = @import("canvas.zig");
const bus_mod = @import("service_bus.zig");
const services_mod = @import("services.zig");
const app_mod = @import("app.zig");
const app_mgr_mod = @import("app_manager.zig");
const comp_mod = @import("compositor.zig");

const Error = types.Error;
const RefreshMode = types.RefreshMode;
const TouchEvent = types.TouchEvent;
const ButtonEvent = types.ButtonEvent;
const FrontlightPreset = types.FrontlightPreset;
const PixelFormat = canvas_mod.PixelFormat;
const ServiceBus = bus_mod.ServiceBus;
const ServiceEvent = bus_mod.ServiceEvent;
const Services = services_mod.Services;
const SettingKey = services_mod.SettingKey;
const App = app_mod.App;
const AppContext = app_mod.AppContext;
const AppSummary = app_mod.AppSummary;
const FwappSlotInfo = app_mod.FwappSlotInfo;
const HostOps = app_mod.HostOps;
const AppHandle = app_mgr_mod.AppHandle;
const AppManager = app_mgr_mod.AppManager;
const Compositor = comp_mod.Compositor;
const FrameFlush = comp_mod.FrameFlush;
const DisplaySink = comp_mod.DisplaySink;
const FrontlightSink = comp_mod.FrontlightSink;

pub const OsConfig = struct {
    display_width: u16 = types.DISPLAY_WIDTH,
    display_height: u16 = types.DISPLAY_HEIGHT,
    framebuffer: ?[]u8 = null,
    pixel_format: PixelFormat = .gray4_packed,
    gc16_cadence: u16 = 12,
    coalesce_margin: u16 = 16,
    memory_budget_kb: u32 = 1024,
    home_app_id: []const u8 = "launcher",
    display_sink: ?DisplaySink = null,
    frontlight_sink: ?FrontlightSink = null,
    power_backend: ?services_mod.PowerBackend = null,
    thermal_backend: ?services_mod.ThermalBackend = null,
    storage_backend: ?services_mod.StorageBackend = null,
    audio_backend: ?services_mod.AudioBackend = null,
    sync_backend: ?services_mod.SyncBackend = null,
    ota_backend: ?services_mod.OtaBackend = null,
    settings_backend: ?services_mod.SettingsBackend = null,
    dark_mode: bool = false,
};

pub const TickResult = struct {
    flushed: bool = false,
    flush: FrameFlush = .{},
    events_dispatched: u16 = 0,
    active_app_id: []const u8 = "",
    mini_player_visible: bool = false,
    quick_shade_requested: bool = false,
    switcher_open: bool = false,
};

pub const Os = struct {
    apps: AppManager,
    compositor: Compositor,
    services: Services,
    bus: ServiceBus,
    uptime_ms: u64 = 0,
    quick_shade_requested: bool = false,
    wifi_connected: bool = false,
    wifi_rssi_bars: u8 = 0,
    bt_connected: bool = false,
    bt_audio_active: bool = false,
    clock_hour: u8 = 0,
    clock_minute: u8 = 0,
    clock_known: bool = false,
    dark_mode: bool = false,

    pub fn init(config: OsConfig) Os {
        return .{
            .apps = AppManager.init(.{
                .memory_budget_kb = config.memory_budget_kb,
                .home_app_id = config.home_app_id,
            }),
            .compositor = Compositor.init(.{
                .width = config.display_width,
                .height = config.display_height,
                .framebuffer = config.framebuffer,
                .pixel_format = config.pixel_format,
                .gc16_cadence = config.gc16_cadence,
                .coalesce_margin = config.coalesce_margin,
                .display_sink = config.display_sink,
                .frontlight_sink = config.frontlight_sink,
                .dark_mode = config.dark_mode,
            }),
            .services = Services.init(.{
                .power_backend = config.power_backend,
                .thermal_backend = config.thermal_backend,
                .storage_backend = config.storage_backend,
                .audio_backend = config.audio_backend,
                .sync_backend = config.sync_backend,
                .ota_backend = config.ota_backend,
                .settings_backend = config.settings_backend,
            }),
            .bus = ServiceBus.init(),
            .dark_mode = config.dark_mode,
        };
    }

    pub fn registerApp(self: *Os, app: App) Error!AppHandle {
        return self.apps.register(app);
    }

    pub fn launchApp(self: *Os, id: []const u8) Error!void {
        var ctx = self.makeContext();
        try self.apps.launch(id, &ctx, &self.bus);
        self.syncStatusBar();
        self.compositor.dirty.markAll(.du);
    }

    pub fn goHome(self: *Os) Error!void {
        var ctx = self.makeContext();
        try self.apps.goHome(&ctx, &self.bus);
        self.syncStatusBar();
        self.compositor.dirty.markAll(.du);
    }

    pub fn mountFwapp(self: *Os, app: App, info: FwappSlotInfo) Error!AppHandle {
        return self.apps.mountFwapp(app, info);
    }

    pub fn unmountFwapp(self: *Os) void {
        var ctx = self.makeContext();
        self.apps.unmountFwapp(&ctx, &self.bus);
        self.syncStatusBar();
    }

    pub fn reportFwappFault(self: *Os, fault_code: u32) void {
        var ctx = self.makeContext();
        self.apps.reportFwappFault(fault_code, &ctx, &self.bus);
        self.syncStatusBar();
        self.compositor.dirty.markAll(.gc16);
    }

    pub fn setClock(self: *Os, hour: u8, minute: u8) void {
        self.clock_hour = hour % 24;
        self.clock_minute = minute % 60;
        self.clock_known = true;
        self.syncStatusBar();
    }

    pub fn clearClock(self: *Os) void {
        self.clock_known = false;
        self.syncStatusBar();
    }

    pub fn setConnectivityStatus(self: *Os, wifi: bool, rssi_bars: u8, bt: bool, bt_audio: bool) void {
        self.wifi_connected = wifi;
        self.wifi_rssi_bars = @min(rssi_bars, 4);
        self.bt_connected = bt;
        self.bt_audio_active = bt_audio;
        self.syncStatusBar();
    }

    pub fn setFrontlight(self: *Os, warm: u8, cool: u8) void {
        if (self.compositor.setFrontlight(warm, cool)) {
            _ = self.services.settings.setU32(.frontlight_warm, warm);
            _ = self.services.settings.setU32(.frontlight_cool, cool);
            _ = self.services.settings.setBool(.frontlight_enabled, warm > 0 or cool > 0);
            _ = self.bus.publish(.{ .frontlight_changed = self.compositor.frontlight });
        }
    }

    pub fn setFrontlightPreset(self: *Os, preset: FrontlightPreset) void {
        if (self.compositor.setFrontlightPreset(preset)) {
            const fl = self.compositor.frontlight;
            _ = self.services.settings.setU32(.frontlight_warm, fl.warm);
            _ = self.services.settings.setU32(.frontlight_cool, fl.cool);
            _ = self.services.settings.setBool(.frontlight_enabled, fl.enabled);
            _ = self.bus.publish(.{ .frontlight_changed = fl });
        }
    }

    /// Route a display-coordinate touch through system chrome or the active app.
    pub fn pushTouch(self: *Os, touch: TouchEvent) bool {
        switch (self.compositor.routeTouch(touch)) {
            .none => return false,
            .open_quick_shade => {
                self.quick_shade_requested = true;
                return true;
            },
            .open_switcher => {
                self.apps.openSwitcher();
                self.compositor.dirty.markAll(.du);
                return true;
            },
            .open_dap => {
                self.launchApp("dap") catch {};
                return true;
            },
            .audio_prev => {
                self.services.audio.prev() catch {};
                return true;
            },
            .audio_toggle_play_pause => {
                self.services.audio.togglePlayPause() catch {};
                return true;
            },
            .audio_next => {
                self.services.audio.next() catch {};
                return true;
            },
            .app_touch => |local| {
                const active = self.apps.activeApp() orelse return false;
                const ev_fn = active.vtable.onEvent orelse return false;
                var ctx = self.makeContext();
                return ev_fn(active.ptr, &ctx, .{ .touch = local });
            },
        }
    }

    /// Route hardware buttons: switcher controls, Home, active app, and global
    /// volume / play-pause fallbacks so background audio always responds.
    pub fn pushButton(self: *Os, btn: ButtonEvent) bool {
        if (!btn.pressed) {
            if (self.apps.activeApp()) |active| {
                if (active.vtable.onEvent) |ev_fn| {
                    var ctx = self.makeContext();
                    return ev_fn(active.ptr, &ctx, .{ .button = btn });
                }
            }
            return false;
        }

        if (self.apps.isSwitcherOpen()) {
            switch (btn.button) {
                .page_next, .volume_down => {
                    self.apps.switcherNext();
                    return true;
                },
                .page_prev, .volume_up => {
                    self.apps.switcherPrev();
                    return true;
                },
                .home, .play_pause => {
                    var ctx = self.makeContext();
                    self.apps.switcherCommit(&ctx, &self.bus) catch {};
                    self.syncStatusBar();
                    self.compositor.dirty.markAll(.du);
                    return true;
                },
                .back => {
                    self.apps.closeSwitcher();
                    self.compositor.dirty.markAll(.du);
                    return true;
                },
                else => {},
            }
        }

        if (btn.button == .home) {
            if (btn.long_press) {
                self.apps.openSwitcher();
                self.compositor.dirty.markAll(.du);
            } else {
                self.goHome() catch {};
            }
            return true;
        }

        if (btn.button == .power and btn.long_press) {
            self.services.power.requestSleep() catch {};
            return true;
        }

        // Let the active app handle the button first.
        if (self.apps.activeApp()) |active| {
            if (active.vtable.onEvent) |ev_fn| {
                var ctx = self.makeContext();
                if (ev_fn(active.ptr, &ctx, .{ .button = btn })) {
                    return true;
                }
            }
        }

        // Global media fallbacks when foreground app does not consume the button.
        switch (btn.button) {
            .volume_up => {
                self.services.audio.adjustVolumeHalfDb(1) catch {};
                return true;
            },
            .volume_down => {
                self.services.audio.adjustVolumeHalfDb(-1) catch {};
                return true;
            },
            .play_pause => {
                self.services.audio.togglePlayPause() catch {};
                return true;
            },
            else => return false,
        }
    }

    /// Execute one deterministic, zero-heap OS tick:
    /// 1. Poll services & enforce desktop amp safety.
    /// 2. Drain service bus to subscribers and active foreground app.
    /// 3. Deliver `tick` event & invoke active app's `onFrame`.
    /// 4. Sync status bar + persistent mini-player and commit E-Ink flush.
    pub fn runTick(self: *Os, dt_ms: u32) TickResult {
        self.uptime_ms += dt_ms;

        // Auto-launch home app on first tick if apps exist and none is foreground.
        if (self.apps.activeApp() == null and self.apps.count > 0) {
            self.goHome() catch {};
        }

        _ = self.services.pollAll(&self.bus);

        var dispatched: u16 = 0;
        var budget: usize = self.bus.pendingCount();
        while (budget > 0) : (budget -= 1) {
            const ev = self.bus.pop() orelse break;
            self.bus.dispatchOne(ev);
            if (self.apps.activeApp()) |active| {
                if (active.vtable.onEvent) |ev_fn| {
                    var ctx = self.makeContext();
                    _ = ev_fn(active.ptr, &ctx, .{ .service = ev });
                }
            }
            dispatched += 1;
        }

        const active_id: []const u8 = if (self.apps.activeApp()) |a| a.id else "";
        _ = self.compositor.syncMiniPlayer(self.services.audio.status(), active_id);
        self.syncStatusBar();

        var app_hint: RefreshMode = .none;
        if (self.apps.activeApp()) |active| {
            if (active.vtable.onEvent) |ev_fn| {
                var ctx = self.makeContext();
                _ = ev_fn(active.ptr, &ctx, .{ .tick = dt_ms });
            }
            if (active.vtable.onFrame) |frame_fn| {
                var ctx = self.makeContext();
                var canvas = self.compositor.beginAppCanvas();
                app_hint = frame_fn(active.ptr, &ctx, &canvas);
            }
        }

        const flush = self.compositor.commitFrame(app_hint);
        const shade = self.quick_shade_requested;
        self.quick_shade_requested = false;

        return .{
            .flushed = (flush.mode != .none),
            .flush = flush,
            .events_dispatched = dispatched,
            .active_app_id = if (self.apps.activeApp()) |a| a.id else "",
            .mini_player_visible = self.compositor.isMiniPlayerVisible(),
            .quick_shade_requested = shade,
            .switcher_open = self.apps.isSwitcherOpen(),
        };
    }

    pub fn setDarkMode(self: *Os, enabled: bool) void {
        self.dark_mode = enabled;
        self.compositor.setDarkMode(enabled);
    }

    pub fn deinit(self: *Os) void {
        var ctx = self.makeContext();
        self.apps.deinitAll(&ctx);
    }

    pub fn makeContext(self: *Os) AppContext {
        return .{
            .services = &self.services,
            .bus = &self.bus,
            .viewport = self.compositor.appViewport(),
            .uptime_ms = self.uptime_ms,
            .host_ptr = @ptrCast(self),
            .host_ops = &HOST_OPS,
        };
    }

    fn syncStatusBar(self: *Os) void {
        const pwr = self.services.power.status();
        const thm = self.services.thermal.status();
        var sb = comp_mod.StatusBarState{
            .battery_pct = pwr.battery_pct,
            .battery_known = self.services.power.isMeasured(),
            .charging = pwr.charging,
            .pd_desktop_mode = pwr.pd_desktop_ready,
            .wifi_connected = self.wifi_connected,
            .wifi_rssi_bars = self.wifi_rssi_bars,
            .bt_connected = self.bt_connected,
            .bt_audio_active = self.bt_audio_active,
            .hour = self.clock_hour,
            .minute = self.clock_minute,
            .clock_known = self.clock_known,
            .thermal_state = thm.state,
            .dark_mode = self.dark_mode or self.compositor.dark_mode,
        };
        if (self.apps.activeApp()) |active| {
            sb.setActiveAppTitle(active.title);
        }
        self.compositor.setStatusBar(sb);
    }

    const HOST_OPS = HostOps{
        .launchApp = hostLaunchApp,
        .goHome = hostGoHome,
        .openSwitcher = hostOpenSwitcher,
        .requestRefresh = hostRequestRefresh,
        .setFrontlight = hostSetFrontlight,
        .setGc16Cadence = hostSetGc16Cadence,
        .listApps = hostListApps,
    };

    fn hostLaunchApp(raw: *anyopaque, id: []const u8) Error!void {
        const self: *Os = @ptrCast(@alignCast(raw));
        return self.launchApp(id);
    }

    fn hostGoHome(raw: *anyopaque) Error!void {
        const self: *Os = @ptrCast(@alignCast(raw));
        return self.goHome();
    }

    fn hostOpenSwitcher(raw: *anyopaque) void {
        const self: *Os = @ptrCast(@alignCast(raw));
        self.apps.openSwitcher();
        self.compositor.dirty.markAll(.du);
    }

    fn hostRequestRefresh(raw: *anyopaque, mode: RefreshMode) void {
        const self: *Os = @ptrCast(@alignCast(raw));
        if (mode == .gc16) {
            self.compositor.forceFullRefresh();
        } else {
            self.compositor.dirty.markAll(mode);
        }
    }

    fn hostSetFrontlight(raw: *anyopaque, warm: u8, cool: u8) void {
        const self: *Os = @ptrCast(@alignCast(raw));
        self.setFrontlight(warm, cool);
    }

    fn hostSetGc16Cadence(raw: *anyopaque, cadence: u16) void {
        const self: *Os = @ptrCast(@alignCast(raw));
        self.compositor.setGc16Cadence(cadence);
        _ = self.services.settings.setU32(.epd_gc16_cadence, cadence);
        _ = self.bus.publish(.{ .setting_changed = SettingKey.epd_gc16_cadence });
    }

    fn hostListApps(raw: *anyopaque, out: []AppSummary) []AppSummary {
        const self: *const Os = @ptrCast(@alignCast(raw));
        return self.apps.listApps(out);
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

const std = @import("std");
const testing = std.testing;
const os = @import("fw_os.zig");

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
