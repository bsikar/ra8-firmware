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
