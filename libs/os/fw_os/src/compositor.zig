//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! 1072x1448 16-gray E-Ink Compositor with persistent top status bar,
//! optional persistent mini-player bar, dirty-rect coalescing, smart
//! A2/DU/GC4/GC16 refresh policy with periodic GC16 ghosting cleanup,
//! touch/button hit routing, and cool/warm frontlight control.

const std = @import("std");
const types = @import("types.zig");
const canvas_mod = @import("canvas.zig");
const services_mod = @import("services.zig");

const Rect = types.Rect;
const RefreshMode = types.RefreshMode;
const TouchEvent = types.TouchEvent;
const ButtonEvent = types.ButtonEvent;
const FrontlightState = types.FrontlightState;
const FrontlightPreset = types.FrontlightPreset;
const DirtyTracker = canvas_mod.DirtyTracker;
const Canvas = canvas_mod.Canvas;
const PixelFormat = canvas_mod.PixelFormat;
const ThermalState = services_mod.ThermalState;
const AudioStatus = services_mod.AudioStatus;
const OutputRoute = services_mod.OutputRoute;

pub const StatusBarState = struct {
    battery_pct: u8 = 0,
    battery_known: bool = true,
    charging: bool = false,
    pd_desktop_mode: bool = false,
    wifi_connected: bool = false,
    wifi_rssi_bars: u8 = 0,
    bt_connected: bool = false,
    bt_audio_active: bool = false,
    hour: u8 = 0,
    minute: u8 = 0,
    clock_known: bool = true,
    thermal_state: ThermalState = .nominal,
    active_app_title_buf: [24]u8 = @splat(0),
    active_app_title_len: u8 = 0,
    dark_mode: bool = false,

    pub fn activeAppTitle(self: *const StatusBarState) []const u8 {
        return self.active_app_title_buf[0..self.active_app_title_len];
    }

    pub fn setActiveAppTitle(self: *StatusBarState, title: []const u8) void {
        const n: usize = @min(title.len, self.active_app_title_buf.len);
        @memcpy(self.active_app_title_buf[0..n], title[0..n]);
        self.active_app_title_len = @intCast(n);
    }

    pub fn eql(self: *const StatusBarState, other: *const StatusBarState) bool {
        return std.meta.eql(self.*, other.*);
    }
};

pub const FrameFlush = struct {
    rect: Rect = .{},
    mode: RefreshMode = .none,
    full_screen: bool = false,
    dirty_rect_count: u8 = 0,
};

pub const DisplaySink = struct {
    ptr: *anyopaque,
    flush: *const fn (ptr: *anyopaque, flush: FrameFlush) void,
};

pub const FrontlightSink = struct {
    ptr: *anyopaque,
    apply: *const fn (ptr: *anyopaque, state: FrontlightState) void,
};

pub const CompositorConfig = struct {
    width: u16 = types.DISPLAY_WIDTH,
    height: u16 = types.DISPLAY_HEIGHT,
    framebuffer: ?[]u8 = null,
    pixel_format: PixelFormat = .gray4_packed,
    gc16_cadence: u16 = 12,
    coalesce_margin: u16 = 16,
    display_sink: ?DisplaySink = null,
    frontlight_sink: ?FrontlightSink = null,
    dark_mode: bool = false,
};

/// Result of routing a touch event through system chrome vs. app viewport.
pub const CompositorAction = union(enum) {
    none,
    open_quick_shade,
    open_switcher,
    open_dap,
    audio_prev,
    audio_toggle_play_pause,
    audio_next,
    app_touch: TouchEvent,
};

pub const Compositor = struct {
    width: u16 = types.DISPLAY_WIDTH,
    height: u16 = types.DISPLAY_HEIGHT,
    framebuffer: ?[]u8 = null,
    pixel_format: PixelFormat = .gray4_packed,
    dirty: DirtyTracker = DirtyTracker.init(types.DISPLAY_WIDTH, types.DISPLAY_HEIGHT, 16),

    status_bar: StatusBarState = .{
        .battery_known = false,
        .clock_known = false,
    },
    status_bar_dirty: bool = true,
    dark_mode: bool = false,

    mini_player_visible: bool = false,
    mini_player_suppressed: bool = false,
    mini_player_dirty: bool = false,
    last_audio: AudioStatus = .{},

    gc16_cadence: u16 = 12,
    partial_updates_since_gc16: u16 = 0,
    force_full_refresh: bool = true,
    total_flushes: u32 = 0,
    total_gc16_flushes: u32 = 0,

    frontlight: FrontlightState = .{},
    display_sink: ?DisplaySink = null,
    frontlight_sink: ?FrontlightSink = null,

    pub fn init(cfg: CompositorConfig) Compositor {
        return .{
            .width = cfg.width,
            .height = cfg.height,
            .framebuffer = cfg.framebuffer,
            .pixel_format = cfg.pixel_format,
            .dirty = DirtyTracker.init(cfg.width, cfg.height, cfg.coalesce_margin),
            .gc16_cadence = cfg.gc16_cadence,
            .status_bar = .{
                .battery_known = false,
                .clock_known = false,
                .dark_mode = cfg.dark_mode,
            },
            .dark_mode = cfg.dark_mode,
            .display_sink = cfg.display_sink,
            .frontlight_sink = cfg.frontlight_sink,
        };
    }

    pub fn statusBarHeight(self: *const Compositor) u16 {
        return @min(types.STATUS_BAR_HEIGHT, self.height / 4);
    }

    pub fn miniPlayerHeight(self: *const Compositor) u16 {
        return @min(types.MINI_PLAYER_HEIGHT, self.height / 4);
    }

    pub fn statusBarRect(self: *const Compositor) Rect {
        return Rect.init(0, 0, self.width, self.statusBarHeight());
    }

    pub fn miniPlayerRect(self: *const Compositor) Rect {
        if (!self.mini_player_visible) return .{};
        const h = self.miniPlayerHeight();
        return Rect.init(0, self.height - h, self.width, h);
    }

    /// Active app viewport below status bar and above optional mini-player bar.
    pub fn appViewport(self: *const Compositor) Rect {
        const top = self.statusBarHeight();
        const bottom_reserve = if (self.mini_player_visible) self.miniPlayerHeight() else 0;
        const avail_h = if (self.height > top + bottom_reserve)
            self.height - top - bottom_reserve
        else
            0;
        return Rect.init(0, top, self.width, avail_h);
    }

    pub fn isMiniPlayerVisible(self: *const Compositor) bool {
        return self.mini_player_visible;
    }

    pub fn setMiniPlayerSuppressed(self: *Compositor, suppressed: bool) void {
        if (self.mini_player_suppressed == suppressed) return;
        self.mini_player_suppressed = suppressed;
        self.mini_player_dirty = true;
    }

    /// Synchronize persistent mini-player visibility & metadata with AudioService.
    /// Automatically hides when `"dap"` is foreground or when audio is stopped.
    pub fn syncMiniPlayer(self: *Compositor, audio: AudioStatus, active_app_id: []const u8) bool {
        const audio_active = (audio.state == .playing or audio.state == .paused or audio.state == .buffering);
        const on_dap = std.mem.eql(u8, active_app_id, "dap");
        const next_visible = audio_active and !on_dap and !self.mini_player_suppressed;

        var layout_changed = false;
        if (next_visible != self.mini_player_visible) {
            self.mini_player_visible = next_visible;
            self.mini_player_dirty = true;
            self.dirty.markAll(.du);
            layout_changed = true;
        }
        if (!self.last_audio.eql(&audio)) {
            self.last_audio = audio;
            if (self.mini_player_visible) {
                self.mini_player_dirty = true;
            }
        }
        return layout_changed;
    }

    pub fn setStatusBar(self: *Compositor, next: StatusBarState) void {
        if (self.status_bar.eql(&next)) return;
        if (next.dark_mode != self.status_bar.dark_mode) {
            self.dark_mode = next.dark_mode;
            self.mini_player_dirty = true;
        }
        self.status_bar = next;
        self.status_bar_dirty = true;
    }

    pub fn setDarkMode(self: *Compositor, enabled: bool) void {
        if (self.dark_mode == enabled and self.status_bar.dark_mode == enabled) return;
        self.dark_mode = enabled;
        self.status_bar.dark_mode = enabled;
        self.status_bar_dirty = true;
        self.mini_player_dirty = true;
        const sb = self.statusBarRect();
        if (!sb.isEmpty()) self.dirty.mark(sb, .gc16);
        if (self.mini_player_visible) {
            const mp = self.miniPlayerRect();
            if (!mp.isEmpty()) self.dirty.mark(mp, .gc16);
        }
    }

    pub fn setGc16Cadence(self: *Compositor, cadence: u16) void {
        self.gc16_cadence = cadence;
    }

    pub fn forceFullRefresh(self: *Compositor) void {
        self.force_full_refresh = true;
        self.dirty.markAll(.gc16);
    }

    pub fn markDirty(self: *Compositor, rect: Rect, hint: RefreshMode) void {
        self.dirty.mark(rect, hint);
    }

    pub fn setFrontlight(self: *Compositor, warm: u8, cool: u8) bool {
        const next = FrontlightState{
            .warm = warm,
            .cool = cool,
            .enabled = (warm > 0 or cool > 0),
            .preset = if (warm == 0 and cool == 0) .off else .custom,
        };
        if (self.frontlight.eql(next)) return false;
        self.frontlight = next;
        if (self.frontlight_sink) |sink| {
            sink.apply(sink.ptr, next);
        }
        return true;
    }

    pub fn setFrontlightPreset(self: *Compositor, preset: FrontlightPreset) bool {
        const next: FrontlightState = switch (preset) {
            .off => .{ .warm = 0, .cool = 0, .enabled = false, .preset = .off },
            .day => .{ .warm = 40, .cool = 180, .enabled = true, .preset = .day },
            .night => .{ .warm = 140, .cool = 20, .enabled = true, .preset = .night },
            .warm_read => .{ .warm = 200, .cool = 40, .enabled = true, .preset = .warm_read },
            .custom => .{
                .warm = self.frontlight.warm,
                .cool = self.frontlight.cool,
                .enabled = (self.frontlight.warm > 0 or self.frontlight.cool > 0),
                .preset = .custom,
            },
        };
        if (self.frontlight.eql(next)) return false;
        self.frontlight = next;
        if (self.frontlight_sink) |sink| {
            sink.apply(sink.ptr, next);
        }
        return true;
    }

    /// Route display-coordinate touch into status bar, mini-player, or viewport-local app touch.
    pub fn routeTouch(self: *const Compositor, touch: TouchEvent) CompositorAction {
        const sb = self.statusBarRect();
        if (sb.contains(touch.x, touch.y)) {
            if (touch.action == .swipe_down or touch.action == .tap) {
                return .open_quick_shade;
            }
            if (touch.action == .long_press) {
                return .open_switcher;
            }
            return .none;
        }

        if (self.mini_player_visible) {
            const mp = self.miniPlayerRect();
            if (mp.contains(touch.x, touch.y)) {
                if (touch.action == .tap or touch.action == .up) {
                    const controls_x: u16 = @intCast((@as(u32, mp.w) * 60) / 100);
                    if (touch.x < controls_x) return .open_dap;
                    const ctrl_w: u16 = @max(@as(u16, 3), mp.w - controls_x);
                    const rel_x: u16 = touch.x - controls_x;
                    const third: u16 = ctrl_w / 3;
                    if (rel_x < third) return .audio_prev;
                    if (rel_x < third * 2) return .audio_toggle_play_pause;
                    return .audio_next;
                }
                return .none;
            }
        }

        const vp = self.appViewport();
        if (!vp.contains(touch.x, touch.y)) return .none;

        var local = touch;
        local.x = touch.x - vp.x;
        local.y = touch.y - vp.y;
        return .{ .app_touch = local };
    }

    /// Create a viewport-clipped Canvas for the active foreground app.
    pub fn beginAppCanvas(self: *Compositor) Canvas {
        return .{
            .pixels = self.framebuffer,
            .fb_width = self.width,
            .fb_height = self.height,
            .format = self.pixel_format,
            .viewport = self.appViewport(),
            .dirty = &self.dirty,
        };
    }

    /// Render persistent chrome (status bar + optional mini-player) and commit
    /// coalesced dirty rects with smart E-Ink refresh policy.
    pub fn commitFrame(self: *Compositor, app_hint: RefreshMode) FrameFlush {
        if (self.status_bar_dirty) {
            self.renderStatusBar();
            self.status_bar_dirty = false;
        }
        if (self.mini_player_visible and self.mini_player_dirty) {
            self.renderMiniPlayer();
            self.mini_player_dirty = false;
        }

        if (!self.dirty.isDirty() and !self.force_full_refresh) {
            return .{};
        }

        const merged_hint = RefreshMode.merge(self.dirty.requested_mode, app_hint);
        const dirty_count: u8 = @intCast(@min(self.dirty.count, 255));
        const cadence_due = (self.gc16_cadence > 0 and self.partial_updates_since_gc16 >= self.gc16_cadence);

        var flush = FrameFlush{
            .rect = self.dirty.boundingBox(),
            .mode = if (merged_hint == .none) .du else merged_hint,
            .full_screen = false,
            .dirty_rect_count = dirty_count,
        };

        if (self.force_full_refresh or cadence_due) {
            flush.rect = Rect.init(0, 0, self.width, self.height);
            flush.mode = .gc16;
            flush.full_screen = true;
            self.force_full_refresh = false;
            self.partial_updates_since_gc16 = 0;
            self.total_gc16_flushes += 1;
        } else if (flush.mode == .gc16) {
            const full_area = @as(u32, self.width) * @as(u32, self.height);
            if (flush.rect.area() * 2 >= full_area) {
                self.partial_updates_since_gc16 = 0;
            }
            self.total_gc16_flushes += 1;
        } else {
            self.partial_updates_since_gc16 += 1;
        }

        self.total_flushes += 1;
        self.dirty.clear();

        if (self.display_sink) |sink| {
            sink.flush(sink.ptr, flush);
        }
        return flush;
    }

    fn renderStatusBar(self: *Compositor) void {
        const rect = self.statusBarRect();
        if (rect.isEmpty()) return;
        var c = Canvas{
            .pixels = self.framebuffer,
            .fb_width = self.width,
            .fb_height = self.height,
            .format = self.pixel_format,
            .viewport = rect,
            .dirty = &self.dirty,
        };
        const is_dark = self.dark_mode or self.status_bar.dark_mode;
        const bg = if (is_dark) types.BLACK else types.WHITE;
        const fg = if (is_dark) types.WHITE else types.BLACK;
        const divider = if (is_dark) types.DARK_GRAY else types.BLACK;

        c.clear(bg);
        c.drawHLine(0, rect.h - 1, rect.w, divider);

        const scale: u8 = if (rect.h >= 32) 2 else 1;
        const text_h: u16 = 7 * @as(u16, scale);
        const text_y: u16 = if (rect.h > text_h) (rect.h - text_h) / 2 else 1;

        // Left: active app title.
        const title = self.status_bar.activeAppTitle();
        if (title.len > 0) {
            c.drawText(8, text_y, title, fg, scale);
        }

        // Right: compact telemetry string (thermal, PD, BT, Wi-Fi, battery %, clock).
        var right_buf: [48]u8 = undefined;
        var pos: usize = 0;
        const thermal_tag: []const u8 = switch (self.status_bar.thermal_state) {
            .nominal => "",
            .warm => "WARM ",
            .hot => "HOT! ",
            .critical => "CRIT! ",
        };
        pos += copySlice(right_buf[pos..], thermal_tag);
        if (self.status_bar.pd_desktop_mode) pos += copySlice(right_buf[pos..], "PD ");
        if (self.status_bar.wifi_connected) pos += copySlice(right_buf[pos..], "WF ");
        if (self.status_bar.bt_connected) pos += copySlice(right_buf[pos..], "BT ");

        if (self.status_bar.battery_known) {
            const batt_str = std.fmt.bufPrint(right_buf[pos..], "{d}%{s} ", .{
                @min(self.status_bar.battery_pct, 100),
                if (self.status_bar.charging) "+" else "",
            }) catch "";
            pos += batt_str.len;
        } else {
            pos += copySlice(right_buf[pos..], if (self.status_bar.charging) "--%+ " else "--% ");
        }
        if (self.status_bar.clock_known) {
            const clk_str = std.fmt.bufPrint(right_buf[pos..], "{d:0>2}:{d:0>2}", .{
                self.status_bar.hour % 24,
                self.status_bar.minute % 60,
            }) catch "";
            pos += clk_str.len;
        } else {
            pos += copySlice(right_buf[pos..], "--:--");
        }

        const char_w: u16 = 6 * @as(u16, scale);
        const text_w: u16 = @intCast(@min(@as(u64, pos) * char_w, rect.w));
        const right_x: u16 = if (rect.w > @as(u32, text_w) + 8) rect.w - text_w - 8 else 0;
        c.drawText(right_x, text_y, right_buf[0..pos], fg, scale);
    }

    fn renderMiniPlayer(self: *Compositor) void {
        const rect = self.miniPlayerRect();
        if (rect.isEmpty()) return;
        var c = Canvas{
            .pixels = self.framebuffer,
            .fb_width = self.width,
            .fb_height = self.height,
            .format = self.pixel_format,
            .viewport = rect,
            .dirty = &self.dirty,
        };
        const is_dark = self.dark_mode or self.status_bar.dark_mode;
        const bg = if (is_dark) types.BLACK else types.LIGHT_GRAY;
        const fg = if (is_dark) types.WHITE else types.BLACK;
        const sub_fg = if (is_dark) types.LIGHT_GRAY else types.DARK_GRAY;
        const divider = if (is_dark) types.DARK_GRAY else types.BLACK;

        c.clear(bg);
        c.drawHLine(0, 0, rect.w, divider);

        const scale: u8 = if (rect.h >= 48) 2 else 1;
        const track = if (self.last_audio.title().len > 0) self.last_audio.title() else "AUDIO";
        c.drawText(12, 8, track, fg, scale);

        const route_tag: []const u8 = switch (self.last_audio.route) {
            .se_3_5mm => "SE",
            .bal_4_4mm => "BAL",
            .bluetooth => "BT",
            .usb_dac => "USB",
        };
        const controls_x: u16 = @intCast((@as(u32, rect.w) * 60) / 100);
        const ctrl_w: u16 = rect.w - controls_x;
        const third: u16 = ctrl_w / 3;
        const btn_h: u16 = 7 * @as(u16, scale);
        const btn_y: u16 = if (rect.h > btn_h) (rect.h - btn_h) / 2 else 2;

        c.drawText(controls_x +| 4, btn_y, "<", fg, scale);
        c.drawText(
            controls_x +| third +| 4,
            btn_y,
            if (self.last_audio.state == .playing) "||" else ">",
            fg,
            scale,
        );
        c.drawText(controls_x +| (third *| 2) +| 4, btn_y, ">", fg, scale);

        if (rect.h >= 24) {
            c.drawText(12, rect.h - 14, route_tag, sub_fg, 1);
            // Thin progress bar along bottom edge.
            if (self.last_audio.duration_ms > 0) {
                const pct = @min(self.last_audio.position_ms, self.last_audio.duration_ms);
                const fill_w: u16 = @intCast((@as(u64, rect.w) * pct) / self.last_audio.duration_ms);
                c.fillRect(Rect.init(0, rect.h - 4, fill_w, 4), fg);
            }
        }
    }

    fn copySlice(dst: []u8, src: []const u8) usize {
        const n = @min(dst.len, src.len);
        @memcpy(dst[0..n], src[0..n]);
        return n;
    }
};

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

const testing = std.testing;
const os = @import("fw_os.zig");
