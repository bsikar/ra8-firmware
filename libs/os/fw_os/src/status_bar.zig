//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unified zero-heap top status-bar model and `Canvas` renderer (`HH:MM`,
//! 2S battery %/charging/PD, Wi-Fi RSSI bars, Bluetooth codec badge,
//! audio route/mute indicator, frontlight %, sync/thermal badges across
//! Light and Dark E-Ink themes).

const std = @import("std");
const types = @import("types.zig");
const canvas_mod = @import("canvas.zig");
const services_mod = @import("services.zig");
const compositor_mod = @import("compositor.zig");
const theme_mod = @import("ui/theme.zig");

const Gray = types.Gray;
const Rect = types.Rect;
const RefreshMode = types.RefreshMode;
const FrontlightState = types.FrontlightState;
const Canvas = canvas_mod.Canvas;
const OutputRoute = services_mod.OutputRoute;
const ThermalState = services_mod.ThermalState;
const SyncState = services_mod.SyncState;
const PowerStatus = services_mod.PowerStatus;
const Services = services_mod.Services;
const Theme = theme_mod.Theme;
const ThemeMode = theme_mod.ThemeMode;

/// Active Bluetooth audio codec badge shown in the status bar.
pub const BtCodec = enum(u8) {
    none = 0,
    sbc = 1,
    aac = 2,
    aptx = 3,
    aptx_hd = 4,
    ldac = 5,
    lc3 = 6,

    pub fn label(self: BtCodec) []const u8 {
        return switch (self) {
            .none => "",
            .sbc => "SBC",
            .aac => "AAC",
            .aptx => "APTX",
            .aptx_hd => "APTX+",
            .ldac => "LDAC",
            .lc3 => "LC3",
        };
    }

    pub fn parseCodecName(name: []const u8) BtCodec {
        if (eqlAsciiIgnoreCase(name, "LDAC")) return .ldac;
        if (eqlAsciiIgnoreCase(name, "APTX-HD") or eqlAsciiIgnoreCase(name, "APTX_HD") or eqlAsciiIgnoreCase(name, "APTX+")) return .aptx_hd;
        if (eqlAsciiIgnoreCase(name, "APTX")) return .aptx;
        if (eqlAsciiIgnoreCase(name, "AAC")) return .aac;
        if (eqlAsciiIgnoreCase(name, "LC3")) return .lc3;
        if (eqlAsciiIgnoreCase(name, "SBC")) return .sbc;
        return .none;
    }
};

/// Wi-Fi radio / link status for the RSSI glyph.
pub const WifiState = enum(u8) {
    off = 0,
    disconnected = 1,
    connecting = 2,
    connected = 3,
};

/// 2S Li-Ion battery pack snapshot displayed in the top status bar.
/// Defaults to unmeasured (`pct == null`, zero voltages) so the bar never
/// fabricates a full battery before live fuel-gauge telemetry arrives.
pub const Battery2S = struct {
    pct: ?u8 = null,
    pack_mv: u16 = 0,
    cell1_mv: u16 = 0,
    cell2_mv: u16 = 0,
    charging: bool = false,
    pd_desktop: bool = false,

    pub fn knownPct(self: Battery2S) ?u8 {
        return if (self.pct) |p| @min(p, 100) else null;
    }

    pub fn isMeasured(self: Battery2S) bool {
        return self.pct != null;
    }

    pub fn clampedPct(self: Battery2S) u8 {
        return self.knownPct() orelse 0;
    }

    pub fn lowBattery(self: Battery2S) bool {
        const p = self.knownPct() orelse return false;
        return !self.charging and p <= 15;
    }

    pub fn criticalBattery(self: Battery2S) bool {
        const p = self.knownPct() orelse return false;
        return !self.charging and p <= 5;
    }

    pub fn imbalanceMv(self: Battery2S) u16 {
        return if (self.cell1_mv >= self.cell2_mv)
            self.cell1_mv - self.cell2_mv
        else
            self.cell2_mv - self.cell1_mv;
    }

    pub fn fromPowerStatus(p: PowerStatus) Battery2S {
        return .{
            .pct = @min(p.battery_pct, 100),
            .pack_mv = p.voltage_mv,
            .cell1_mv = p.cell1_mv,
            .cell2_mv = p.cell2_mv,
            .charging = p.charging,
            .pd_desktop = p.pd_desktop_ready,
        };
    }

    pub fn eql(self: Battery2S, other: Battery2S) bool {
        return std.meta.eql(self, other);
    }
};

/// Unified zero-heap status bar state model.
/// Telemetry fields default to `null` / off so unpolled hardware renders
/// honestly (`--:--`, `--%`, 0 signal bars, omitted unwired audio route).
pub const StatusBarModel = struct {
    hour: ?u8 = null,
    minute: ?u8 = null,
    clock_24h: bool = true,

    title_buf: [24]u8 = @splat(0),
    title_len: u8 = 0,

    battery: Battery2S = .{},

    wifi_state: WifiState = .off,
    wifi_rssi_dbm: ?i8 = null,
    wifi_snr_db: ?u8 = null,
    wifi_bars_override: ?u8 = null,

    bt_enabled: bool = false,
    bt_connected: bool = false,
    bt_codec: BtCodec = .none,
    bt_rssi_dbm: ?i8 = null,
    bt_snr_db: ?u8 = null,
    bt_link_quality_pct: ?u8 = null,
    bt_bars_override: ?u8 = null,

    audio_route: ?OutputRoute = null,
    audio_playing: bool = false,
    audio_muted: bool = false,
    audio_amp_desktop: bool = false,

    frontlight_enabled: bool = false,
    frontlight_pct: u8 = 0,

    sync_state: SyncState = .idle,
    sync_progress_pct: u8 = 0,
    thermal_state: ThermalState = .nominal,
    dark_mode: bool = false,

    pub fn hasClock(self: *const StatusBarModel) bool {
        return self.hour != null and self.minute != null;
    }

    pub fn title(self: *const StatusBarModel) []const u8 {
        return self.title_buf[0..self.title_len];
    }

    pub fn setTitle(self: *StatusBarModel, text: []const u8) void {
        const n: usize = @min(text.len, self.title_buf.len);
        @memcpy(self.title_buf[0..n], text[0..n]);
        self.title_len = @intCast(n);
    }

    /// Map measured Wi-Fi RSSI (dBm) into `0..4` bars (`null` when disconnected
    /// or unmeasured with no override).
    pub fn wifiBarsMeasured(self: *const StatusBarModel) ?u8 {
        if (self.wifi_state != .connected) return null;
        if (self.wifi_bars_override) |ov| return @min(ov, 4);
        const rssi = self.wifi_rssi_dbm orelse return null;
        if (rssi >= -55) return 4;
        if (rssi >= -67) return 3;
        if (rssi >= -75) return 2;
        if (rssi >= -85) return 1;
        return 0;
    }

    /// Map RSSI (dBm) into 0..4 signal bars (honoring `wifi_bars_override`; `0` when unmeasured).
    pub fn wifiBars(self: *const StatusBarModel) u8 {
        return self.wifiBarsMeasured() orelse 0;
    }

    /// Map measured Bluetooth/BLE RSSI (dBm) or link quality (%) into `0..4`
    /// signal bars (`null` when disconnected or unmeasured).
    pub fn btBarsMeasured(self: *const StatusBarModel) ?u8 {
        if (!self.bt_connected) return null;
        if (self.bt_bars_override) |ov| return @min(ov, 4);
        if (self.bt_rssi_dbm) |rssi| {
            if (rssi >= -60) return 4;
            if (rssi >= -70) return 3;
            if (rssi >= -80) return 2;
            if (rssi >= -90) return 1;
            return 0;
        }
        if (self.bt_link_quality_pct) |lq| {
            if (lq >= 75) return 4;
            if (lq >= 50) return 3;
            if (lq >= 25) return 2;
            if (lq > 0) return 1;
            return 0;
        }
        return null;
    }

    /// Map Bluetooth/BLE signal telemetry into 0..4 bars (`0` when disconnected or unmeasured).
    pub fn btBars(self: *const StatusBarModel) u8 {
        return self.btBarsMeasured() orelse 0;
    }

    /// Compute normalized frontlight percentage (`0..100`) from `FrontlightState`.
    pub fn setFrontlight(self: *StatusBarModel, fl: FrontlightState) void {
        self.frontlight_enabled = fl.enabled and (fl.warm > 0 or fl.cool > 0);
        if (!self.frontlight_enabled) {
            self.frontlight_pct = 0;
            return;
        }
        const peak: u32 = @max(fl.warm, fl.cool);
        self.frontlight_pct = @intCast((peak * 100 + 127) / 255);
    }

    /// Populate a `StatusBarModel` directly from `fw_os.Services` and frontlight state.
    pub fn fromServices(
        svc: *const Services,
        fl: FrontlightState,
        hour: ?u8,
        minute: ?u8,
    ) StatusBarModel {
        var m = StatusBarModel{
            .hour = if (hour) |h| h % 24 else null,
            .minute = if (minute) |min| min % 60 else null,
            .battery = if (svc.power.isMeasured())
                Battery2S.fromPowerStatus(svc.power.status())
            else
                .{},
            .thermal_state = svc.thermal.status().state,
            .sync_state = svc.sync.status().state,
            .sync_progress_pct = @min(svc.sync.status().progress_pct, 100),
        };
        const audio = svc.audio.status();
        const audio_active = svc.audio.isMeasured() or
            audio.state != .stopped or
            audio.muted or
            audio.route != .se_3_5mm;
        if (audio_active) {
            m.audio_route = audio.route;
            m.audio_playing = (audio.state == .playing);
            m.audio_muted = audio.muted;
            m.audio_amp_desktop = (audio.amp_mode == .desktop);
            if (audio.route == .bluetooth) {
                m.bt_enabled = true;
                m.bt_connected = true;
                m.bt_codec = BtCodec.parseCodecName(audio.codec());
            }
        }
        m.setFrontlight(fl);
        return m;
    }

    /// Convert into `compositor.StatusBarState` for drop-in Compositor interoperability.
    pub fn toCompositorState(self: *const StatusBarModel) compositor_mod.StatusBarState {
        var out = compositor_mod.StatusBarState{
            .battery_pct = self.battery.clampedPct(),
            .battery_known = self.battery.isMeasured(),
            .charging = self.battery.charging,
            .pd_desktop_mode = self.battery.pd_desktop,
            .wifi_connected = (self.wifi_state == .connected),
            .wifi_rssi_bars = self.wifiBars(),
            .bt_connected = self.bt_connected,
            .bt_audio_active = (self.bt_connected and (self.bt_codec != .none or self.audio_route == .bluetooth)),
            .hour = if (self.hour) |h| h % 24 else 0,
            .minute = if (self.minute) |min| min % 60 else 0,
            .clock_known = self.hasClock(),
            .thermal_state = self.thermal_state,
            .dark_mode = self.dark_mode,
        };
        out.setActiveAppTitle(self.title());
        return out;
    }

    /// Format clock into `buf` (`"HH:MM"` in 24h mode, `"HH:MM A"`/`"HH:MM P"` in 12h mode,
    /// or `"--:--"` when clock telemetry is unavailable).
    pub fn formatClock(self: *const StatusBarModel, buf: *[8]u8) []const u8 {
        const raw_h = self.hour orelse {
            @memcpy(buf[0..5], "--:--");
            return buf[0..5];
        };
        const raw_m = self.minute orelse {
            @memcpy(buf[0..5], "--:--");
            return buf[0..5];
        };
        const h24 = raw_h % 24;
        const min = raw_m % 60;
        if (self.clock_24h) {
            writeTwoDigit(buf[0..2], h24);
            buf[2] = ':';
            writeTwoDigit(buf[3..5], min);
            return buf[0..5];
        }
        const is_pm = h24 >= 12;
        var h12 = h24 % 12;
        if (h12 == 0) h12 = 12;
        writeTwoDigit(buf[0..2], h12);
        buf[2] = ':';
        writeTwoDigit(buf[3..5], min);
        buf[5] = ' ';
        buf[6] = if (is_pm) 'P' else 'A';
        return buf[0..7];
    }

    /// Format concise single-line ASCII telemetry summary into `buf` (zero heap).
    pub fn formatSummary(self: *const StatusBarModel, buf: []u8) []const u8 {
        var pos: usize = 0;
        var clk_buf: [8]u8 = @splat(0);
        appendStr(buf, &pos, self.formatClock(&clk_buf));
        appendStr(buf, &pos, " BAT:");
        if (self.battery.knownPct()) |pct| {
            appendUint(buf, &pos, pct);
            appendStr(buf, &pos, "%");
        } else {
            appendStr(buf, &pos, "--%");
        }
        if (self.battery.charging) appendStr(buf, &pos, "+");
        if (self.battery.pd_desktop) appendStr(buf, &pos, " PD");
        if (self.wifi_state == .connected) {
            appendStr(buf, &pos, " WIFI:");
            if (self.wifiBarsMeasured()) |bars| {
                appendUint(buf, &pos, bars);
            } else {
                appendStr(buf, &pos, "--");
            }
        }
        if (self.bt_connected) {
            appendStr(buf, &pos, " BT");
            const cl = self.bt_codec.label();
            if (cl.len > 0) {
                appendStr(buf, &pos, ":");
                appendStr(buf, &pos, cl);
            }
            if (self.btBarsMeasured()) |bars| {
                appendStr(buf, &pos, "/");
                appendUint(buf, &pos, bars);
            }
        }
        if (self.audio_route) |route| {
            appendStr(buf, &pos, " AUD:");
            appendStr(buf, &pos, routeLabel(route, self.audio_amp_desktop));
            if (self.audio_muted) appendStr(buf, &pos, "(MUTE)");
        } else if (self.audio_muted) {
            appendStr(buf, &pos, " AUD:MUTE");
        } else if (self.audio_playing) {
            appendStr(buf, &pos, " AUD:PLAY");
        }
        if (self.frontlight_enabled) {
            appendStr(buf, &pos, " FL:");
            appendUint(buf, &pos, @min(self.frontlight_pct, 100));
            appendStr(buf, &pos, "%");
        }
        if (self.sync_state != .idle and self.sync_state != .complete) {
            appendStr(buf, &pos, " SYNC");
        }
        if (self.thermal_state != .nominal) {
            appendStr(buf, &pos, " ");
            appendStr(buf, &pos, thermalLabel(self.thermal_state));
        }
        return buf[0..pos];
    }

    pub fn eql(self: *const StatusBarModel, other: *const StatusBarModel) bool {
        return std.meta.eql(self.*, other.*);
    }
};

/// Touch hit zones for status-bar segments.
pub const StatusBarHitZone = enum(u8) {
    none = 0,
    clock = 1,
    title = 2,
    thermal = 3,
    sync = 4,
    wifi = 5,
    bluetooth = 6,
    audio = 7,
    frontlight = 8,
    battery = 9,
};

/// Non-overlapping bounding rectangles emitted by `StatusBarRenderer.render`.
pub const StatusBarLayout = struct {
    bar: Rect = .{},
    clock: Rect = .{},
    thermal: Rect = .{},
    sync: Rect = .{},
    title: Rect = .{},
    wifi: Rect = .{},
    bluetooth: Rect = .{},
    audio: Rect = .{},
    frontlight: Rect = .{},
    battery: Rect = .{},

    pub fn hitTest(self: *const StatusBarLayout, x: u16, y: u16) StatusBarHitZone {
        if (!self.bar.contains(x, y)) return .none;
        if (self.clock.contains(x, y)) return .clock;
        if (self.thermal.contains(x, y)) return .thermal;
        if (self.sync.contains(x, y)) return .sync;
        if (self.title.contains(x, y)) return .title;
        if (self.wifi.contains(x, y)) return .wifi;
        if (self.bluetooth.contains(x, y)) return .bluetooth;
        if (self.audio.contains(x, y)) return .audio;
        if (self.frontlight.contains(x, y)) return .frontlight;
        if (self.battery.contains(x, y)) return .battery;
        return .none;
    }
};

/// Rendering configuration for `StatusBarRenderer`.
pub const StatusBarOptions = struct {
    pad_x: u16 = 12,
    gap_x: u16 = 12,
    always_show_audio_route: bool = true,
    show_frontlight_when_off: bool = false,
    show_sync_complete: bool = false,
    draw_bottom_border: bool = true,
    dark_mode: bool = false,
};

/// Stateless zero-heap E-Ink top status-bar renderer supporting Light & Dark themes.
pub const StatusBarRenderer = struct {
    pub fn render(
        model: *const StatusBarModel,
        theme: *const Theme,
        canvas: *Canvas,
        opts: StatusBarOptions,
    ) StatusBarLayout {
        const w = canvas.width();
        const h = canvas.height();
        var layout = StatusBarLayout{
            .bar = Rect.init(0, 0, w, h),
        };
        if (w < 32 or h < 12) return layout;

        const force_dark = (opts.dark_mode or model.dark_mode) and theme.mode == .light;
        var dark_theme = Theme.dark().withFont(theme.font).withScale(theme.font_scale);
        const eff_theme: *const Theme = if (force_dark) &dark_theme else theme;

        canvas.clear(eff_theme.bg);
        if (opts.draw_bottom_border) {
            const border_col = if (force_dark) types.DARK_GRAY else eff_theme.border;
            canvas.drawHLine(0, h - 1, w, border_col);
        }

        const usable_h: u16 = if (opts.draw_bottom_border) h - 1 else h;
        const size_px: u16 = if (usable_h >= 34) 16 else 8;
        const sample_m = eff_theme.measureText("0", size_px);
        const text_h: u16 = @min(sample_m.height, usable_h);
        const text_y: u16 = (usable_h - text_h) / 2;
        const pad_x: u16 = @min(opts.pad_x, w / 8);
        const gap_x: u16 = @min(opts.gap_x, 24);

        // --- Left cluster: Clock -> Thermal pill -> Sync badge ---
        var left_x: u16 = pad_x;

        var clk_buf: [8]u8 = @splat(0);
        const clk_str = model.formatClock(&clk_buf);
        const clk_w = eff_theme.measureText(clk_str, size_px).width;
        if (@as(u32, left_x) + @as(u32, clk_w) <= w) {
            eff_theme.drawText(canvas, left_x, text_y, clk_str, eff_theme.fg, size_px);
            layout.clock = Rect.init(left_x, 0, clk_w, usable_h);
            left_x = saturatingAddU16(left_x, clk_w + gap_x);
        }

        if (model.thermal_state != .nominal) {
            const lbl = thermalLabel(model.thermal_state);
            const pill_w = measurePillWidth(eff_theme, lbl, size_px);
            if (left_x + pill_w + pad_x <= w) {
                layout.thermal = drawPill(canvas, eff_theme, left_x, usable_h, text_y, text_h, lbl, size_px, true);
                left_x = saturatingAddU16(left_x, layout.thermal.w + gap_x);
            }
        }

        var sync_buf: [16]u8 = @splat(0);
        if (formatSyncBadge(model, opts.show_sync_complete, &sync_buf)) |sync_str| {
            const is_alert = (model.sync_state == .failed);
            const seg_w = if (is_alert)
                measurePillWidth(eff_theme, sync_str, size_px)
            else
                eff_theme.measureText(sync_str, size_px).width;
            if (left_x + seg_w + pad_x <= w) {
                if (is_alert) {
                    layout.sync = drawPill(canvas, eff_theme, left_x, usable_h, text_y, text_h, sync_str, size_px, true);
                } else {
                    eff_theme.drawText(canvas, left_x, text_y, sync_str, eff_theme.accent, size_px);
                    layout.sync = Rect.init(left_x, 0, seg_w, usable_h);
                }
                left_x = saturatingAddU16(left_x, layout.sync.w + gap_x);
            }
        }

        // --- Right cluster (packed right-to-left for stable alignment) ---
        var right_x: u16 = if (w > pad_x) w - pad_x else w;

        // 1. 2S Battery cluster (icon + % + optional PD badge).
        {
            var bat_buf: [8]u8 = @splat(0);
            const bat_str = formatBatteryText(model.battery, &bat_buf);
            const is_low = model.battery.lowBattery();
            const txt_w = if (is_low)
                measurePillWidth(eff_theme, bat_str, size_px)
            else
                eff_theme.measureText(bat_str, size_px).width;

            const icon_w: u16 = if (usable_h >= 30) 28 else 20;
            const icon_h: u16 = if (usable_h >= 30) 14 else 10;
            const icon_gap: u16 = 6;

            const pd_w: u16 = if (model.battery.pd_desktop)
                measurePillWidth(eff_theme, "PD", size_px) + 6
            else
                0;

            const total_bat_w = pd_w + icon_w + icon_gap + txt_w;
            if (right_x >= left_x + total_bat_w) {
                const start_x = right_x - total_bat_w;
                var cur_x = start_x;

                if (model.battery.pd_desktop) {
                    const pd_rect = drawPill(canvas, eff_theme, cur_x, usable_h, text_y, text_h, "PD", size_px, false);
                    cur_x = saturatingAddU16(cur_x, pd_rect.w + 6);
                }

                const icon_y: u16 = (usable_h - icon_h) / 2;
                drawBattery2SIcon(canvas, eff_theme, cur_x, icon_y, icon_w, icon_h, model.battery);
                cur_x = saturatingAddU16(cur_x, icon_w + icon_gap);

                if (is_low) {
                    _ = drawPill(canvas, eff_theme, cur_x, usable_h, text_y, text_h, bat_str, size_px, true);
                } else {
                    eff_theme.drawText(canvas, cur_x, text_y, bat_str, eff_theme.fg, size_px);
                }

                layout.battery = Rect.init(start_x, 0, total_bat_w, usable_h);
                right_x = if (start_x > gap_x) start_x - gap_x else 0;
            }
        }

        // 2. Frontlight % badge.
        if (model.frontlight_enabled or opts.show_frontlight_when_off) {
            var fl_buf: [10]u8 = @splat(0);
            const fl_str = formatFrontlightText(model.frontlight_enabled, model.frontlight_pct, &fl_buf);
            const sun_w: u16 = if (usable_h >= 30) 11 else 9;
            const txt_w = eff_theme.measureText(fl_str, size_px).width;
            const total_w = sun_w + 4 + txt_w;
            if (right_x >= left_x + total_w) {
                const start_x = right_x - total_w;
                const sun_y: u16 = (usable_h - sun_w) / 2;
                drawFrontlightIcon(canvas, eff_theme, start_x, sun_y, sun_w, model.frontlight_enabled);
                const col = if (model.frontlight_enabled) eff_theme.fg else eff_theme.muted;
                eff_theme.drawText(canvas, start_x + sun_w + 4, text_y, fl_str, col, size_px);
                layout.frontlight = Rect.init(start_x, 0, total_w, usable_h);
                right_x = if (start_x > gap_x) start_x - gap_x else 0;
            }
        }

        // 3. Audio route / mute badge (omitted when route is unattached and idle).
        if (model.audio_muted or model.audio_playing or (opts.always_show_audio_route and model.audio_route != null)) {
            var aud_buf: [12]u8 = @splat(0);
            const aud_str = formatAudioText(model, &aud_buf);
            const is_muted = model.audio_muted;
            const seg_w = if (is_muted)
                measurePillWidth(eff_theme, aud_str, size_px)
            else
                eff_theme.measureText(aud_str, size_px).width;
            if (right_x >= left_x + seg_w) {
                const start_x = right_x - seg_w;
                if (is_muted) {
                    layout.audio = drawPill(canvas, eff_theme, start_x, usable_h, text_y, text_h, aud_str, size_px, true);
                } else {
                    const col = if (model.audio_playing) eff_theme.fg else eff_theme.accent;
                    eff_theme.drawText(canvas, start_x, text_y, aud_str, col, size_px);
                    layout.audio = Rect.init(start_x, 0, seg_w, usable_h);
                }
                right_x = if (start_x > gap_x) start_x - gap_x else 0;
            }
        }

        // 4. Bluetooth + codec + optional live BLE/BT signal bars.
        if (model.bt_enabled or model.bt_connected or model.bt_codec != .none) {
            var bt_buf: [12]u8 = @splat(0);
            const bt_str = formatBtText(model, &bt_buf);
            const txt_w = eff_theme.measureText(bt_str, size_px).width;
            const bt_bars_opt = model.btBarsMeasured();
            const bars_w: u16 = if (bt_bars_opt != null) 14 else 0;
            const bars_gap: u16 = if (bt_bars_opt != null) 4 else 0;
            const seg_w = txt_w + bars_gap + bars_w;
            if (right_x >= left_x + seg_w) {
                const start_x = right_x - seg_w;
                const col = if (model.bt_connected or model.bt_codec != .none) eff_theme.fg else eff_theme.muted;
                eff_theme.drawText(canvas, start_x, text_y, bt_str, col, size_px);
                if (bt_bars_opt) |bars| {
                    const bars_h: u16 = if (usable_h >= 30) 12 else 8;
                    const bars_y: u16 = (usable_h - bars_h) / 2;
                    drawSignalBars(canvas, eff_theme, start_x + txt_w + bars_gap, bars_y, bars_w, bars_h, signalMask(bars), 2, 2);
                }
                layout.bluetooth = Rect.init(start_x, 0, seg_w, usable_h);
                right_x = if (start_x > gap_x) start_x - gap_x else 0;
            }
        }

        // 5. Wi-Fi RSSI signal bars.
        if (model.wifi_state != .off) {
            const wifi_w: u16 = 18;
            const wifi_h: u16 = if (usable_h >= 30) 14 else 10;
            if (right_x >= left_x + wifi_w) {
                const start_x = right_x - wifi_w;
                const wifi_y: u16 = (usable_h - wifi_h) / 2;
                drawWifiBars(canvas, eff_theme, start_x, wifi_y, wifi_w, wifi_h, model.wifi_state, model.wifiBars());
                layout.wifi = Rect.init(start_x, 0, wifi_w, usable_h);
                right_x = if (start_x > gap_x) start_x - gap_x else 0;
            }
        }

        // --- Optional App Title (fills remaining middle gap cleanly) ---
        const title_str = model.title();
        if (title_str.len > 0 and right_x > left_x + 24) {
            const avail_w = right_x - left_x;
            var fit_len = title_str.len;
            while (fit_len > 0 and eff_theme.measureText(title_str[0..fit_len], size_px).width > avail_w) {
                fit_len -= 1;
            }
            if (fit_len > 0) {
                const drawn = title_str[0..fit_len];
                const drawn_w = eff_theme.measureText(drawn, size_px).width;
                eff_theme.drawText(canvas, left_x, text_y, drawn, eff_theme.accent, size_px);
                layout.title = Rect.init(left_x, 0, drawn_w, usable_h);
            }
        }

        canvas.requestRefresh(layout.bar, .du);
        return layout;
    }
};

/// Stateful dirty-diffing controller that redraws the status bar only when
/// the `StatusBarModel` or active `ThemeMode` changes.
pub const StatusBarController = struct {
    options: StatusBarOptions = .{},
    last_model: ?StatusBarModel = null,
    last_theme_mode: ?ThemeMode = null,
    last_layout: StatusBarLayout = .{},
    render_count: u32 = 0,

    pub fn init(opts: StatusBarOptions) StatusBarController {
        return .{ .options = opts };
    }

    pub fn invalidate(self: *StatusBarController) void {
        self.last_model = null;
        self.last_theme_mode = null;
    }

    /// Re-render onto `canvas` only if `model` or `theme.mode` changed since the
    /// last render. Returns `true` when pixels were updated.
    pub fn renderIfChanged(
        self: *StatusBarController,
        model: *const StatusBarModel,
        theme: *const Theme,
        canvas: *Canvas,
    ) bool {
        if (self.last_model) |*prev| {
            if (self.last_theme_mode == theme.mode and prev.eql(model)) {
                return false;
            }
        }
        self.last_layout = StatusBarRenderer.render(model, theme, canvas, self.options);
        self.last_model = model.*;
        self.last_theme_mode = theme.mode;
        self.render_count +|= 1;
        return true;
    }

    pub fn hitTest(self: *const StatusBarController, x: u16, y: u16) StatusBarHitZone {
        return self.last_layout.hitTest(x, y);
    }
};

// ---------------------------------------------------------------------------
// Internal Drawing & Formatting Helpers
// ---------------------------------------------------------------------------

fn measurePillWidth(theme: *const Theme, text: []const u8, size_px: u16) u16 {
    return theme.measureText(text, size_px).width + 8;
}

fn drawPill(
    canvas: *Canvas,
    theme: *const Theme,
    x: u16,
    usable_h: u16,
    text_y: u16,
    text_h: u16,
    text: []const u8,
    size_px: u16,
    inverted: bool,
) Rect {
    const tw = theme.measureText(text, size_px).width;
    const pill_w = tw +| 8;
    const pill_h: u16 = @min(text_h +| 6, usable_h);
    const pill_y: u16 = (usable_h - pill_h) / 2;
    const rect = Rect.init(x, pill_y, pill_w, pill_h);

    if (inverted) {
        canvas.fillRect(rect, theme.highlight_bg);
        theme.drawText(canvas, x + 4, text_y, text, theme.highlight_fg, size_px);
    } else {
        canvas.fillRect(rect, theme.surface);
        canvas.strokeRect(rect, 1, theme.border);
        theme.drawText(canvas, x + 4, text_y, text, theme.fg, size_px);
    }
    return Rect.init(x, 0, pill_w, usable_h);
}

fn drawBattery2SIcon(
    canvas: *Canvas,
    theme: *const Theme,
    x: u16,
    y: u16,
    w: u16,
    h: u16,
    bat: Battery2S,
) void {
    const nub_w: u16 = 3;
    const body_w: u16 = if (w > nub_w) w - nub_w else w;
    canvas.strokeRect(Rect.init(x, y, body_w, h), 1, theme.fg);

    // Positive terminal nub on right side.
    const nub_h: u16 = @min(h, @max(@as(u16, 4), h / 2));
    const nub_y: u16 = y +| (h -| nub_h) / 2;
    canvas.fillRect(Rect.init(x + body_w, nub_y, nub_w, nub_h), theme.fg);

    // Interior proportional charge bar (left empty when unmeasured).
    if (body_w > 4 and h > 4) {
        const inner_w = body_w - 4;
        const inner_h = h - 4;
        if (bat.knownPct()) |pct_u8| {
            const pct: u32 = pct_u8;
            const fill_w: u16 = @intCast((@as(u32, inner_w) * pct + 50) / 100);
            if (fill_w > 0) {
                canvas.fillRect(Rect.init(x + 2, y + 2, fill_w, inner_h), theme.fg);
            }
            // Subtle 2S cell midpoint notch on top/bottom border to denote 2-series pack.
            const mid_x = x + body_w / 2;
            canvas.setPixel(mid_x, y + 1, if (fill_w >= inner_w / 2) theme.bg else theme.muted);
            canvas.setPixel(mid_x, y + h - 2, if (fill_w >= inner_w / 2) theme.bg else theme.muted);

            // Charging indicator stripe centered inside battery body.
            if (bat.charging) {
                const cy = y + h / 2;
                const bolt_col: Gray = if (fill_w >= inner_w / 2) theme.bg else theme.fg;
                canvas.drawHLine(x + body_w / 2 - 2, cy, 5, bolt_col);
                canvas.drawVLine(x + body_w / 2, cy - 2, 5, bolt_col);
            }
        } else {
            const cy = y + h / 2;
            if (bat.charging) {
                canvas.drawHLine(x + body_w / 2 - 2, cy, 5, theme.fg);
                canvas.drawVLine(x + body_w / 2, cy - 2, 5, theme.fg);
            } else if (body_w > 8) {
                canvas.drawHLine(x + body_w / 2 - 1, cy, 3, theme.muted);
            }
        }
    }
}

fn drawSignalBars(canvas: *Canvas, theme: *const Theme, x: u16, y: u16, w: u16, h: u16, lit_mask: u4, bar_w: u16, gap: u16) void {
    var i: u16 = 0;
    while (i < 4) : (i += 1) {
        const bx = x + i * (bar_w + gap);
        if (bx + bar_w > x + w) break;
        const bh: u16 = @max(@as(u16, 3), @as(u16, @intCast((@as(u32, h) * (i + 1)) / 4)));
        const col: Gray = if (((lit_mask >> @intCast(i)) & 1) != 0) theme.fg else theme.muted;
        canvas.fillRect(Rect.init(bx, y + (h - bh), bar_w, bh), col);
    }
}

fn signalMask(bars: u8) u4 {
    return switch (@min(bars, 4)) {
        0 => 0b0000,
        1 => 0b0001,
        2 => 0b0011,
        3 => 0b0111,
        else => 0b1111,
    };
}

fn drawWifiBars(canvas: *Canvas, theme: *const Theme, x: u16, y: u16, w: u16, h: u16, state: WifiState, bars: u8) void {
    const mask: u4 = switch (state) {
        .connected => signalMask(bars),
        .connecting => 0b0101,
        .disconnected, .off => 0,
    };
    drawSignalBars(canvas, theme, x, y, w, h, mask, 3, 2);
    if (state == .disconnected) {
        var step: u16 = 0;
        const span = @min(w, h);
        while (step < span) : (step += 1) canvas.setPixel(x + step, y + step, theme.fg);
    }
}

fn drawFrontlightIcon(canvas: *Canvas, theme: *const Theme, x: u16, y: u16, size: u16, enabled: bool) void {
    const col: Gray = if (enabled) theme.fg else theme.muted;
    const cx = x + size / 2;
    const cy = y + size / 2;
    canvas.fillRect(Rect.init(cx - 1, cy - 1, 3, 3), col);
    if (enabled and size >= 9) {
        canvas.drawVLine(cx, y, 2, col);
        canvas.drawVLine(cx, y + size - 2, 2, col);
        canvas.drawHLine(x, cy, 2, col);
        canvas.drawHLine(x + size - 2, cy, 2, col);
    }
}

fn formatBatteryText(bat: Battery2S, buf: *[8]u8) []const u8 {
    var pos: usize = 0;
    if (bat.knownPct()) |pct| {
        appendUint(buf, &pos, pct);
        appendStr(buf, &pos, "%");
        if (bat.charging) {
            appendStr(buf, &pos, "+");
        } else if (bat.criticalBattery()) {
            appendStr(buf, &pos, "!");
        }
    } else {
        appendStr(buf, &pos, "--%");
        if (bat.charging) appendStr(buf, &pos, "+");
    }
    return buf[0..pos];
}

fn formatFrontlightText(enabled: bool, pct: u8, buf: *[10]u8) []const u8 {
    var pos: usize = 0;
    appendStr(buf, &pos, "FL ");
    if (!enabled) {
        appendStr(buf, &pos, "OFF");
    } else {
        appendUint(buf, &pos, @min(pct, 100));
        appendStr(buf, &pos, "%");
    }
    return buf[0..pos];
}

fn formatAudioText(model: *const StatusBarModel, buf: *[12]u8) []const u8 {
    var pos: usize = 0;
    if (model.audio_muted) {
        appendStr(buf, &pos, "MUTE");
        return buf[0..pos];
    }
    if (model.audio_playing) appendStr(buf, &pos, ">");
    if (model.audio_route) |route| {
        appendStr(buf, &pos, routeLabel(route, model.audio_amp_desktop));
    } else {
        appendStr(buf, &pos, "AUD");
    }
    return buf[0..pos];
}

fn formatBtText(model: *const StatusBarModel, buf: *[12]u8) []const u8 {
    var pos: usize = 0;
    if (!model.bt_connected and model.bt_codec == .none) {
        appendStr(buf, &pos, "BT?");
        return buf[0..pos];
    }
    appendStr(buf, &pos, "BT");
    const cl = model.bt_codec.label();
    if (cl.len > 0) {
        appendStr(buf, &pos, ":");
        appendStr(buf, &pos, cl);
    }
    return buf[0..pos];
}

fn formatSyncBadge(model: *const StatusBarModel, show_complete: bool, buf: *[16]u8) ?[]const u8 {
    var pos: usize = 0;
    switch (model.sync_state) {
        .idle => return null,
        .connecting => appendStr(buf, &pos, "SYNC..."),
        .syncing => {
            appendStr(buf, &pos, "SYNC ");
            appendUint(buf, &pos, @min(model.sync_progress_pct, 100));
            appendStr(buf, &pos, "%");
        },
        .complete => {
            if (!show_complete) return null;
            appendStr(buf, &pos, "SYNC OK");
        },
        .failed => appendStr(buf, &pos, "SYNC!"),
    }
    return buf[0..pos];
}

fn routeLabel(route: OutputRoute, desktop_amp: bool) []const u8 {
    return switch (route) {
        .se_3_5mm => "3.5",
        .bal_4_4mm => if (desktop_amp) "4.4D" else "4.4",
        .bluetooth => "BT-A",
        .usb_dac => "DAC",
    };
}

fn thermalLabel(state: ThermalState) []const u8 {
    return switch (state) {
        .nominal => "",
        .warm => "WARM",
        .hot => "HOT!",
        .critical => "CRIT!",
    };
}

fn writeTwoDigit(dst: *[2]u8, value: u8) void {
    dst[0] = '0' + (value / 10) % 10;
    dst[1] = '0' + (value % 10);
}

fn appendStr(buf: []u8, pos: *usize, s: []const u8) void {
    const avail = if (buf.len > pos.*) buf.len - pos.* else 0;
    const n = @min(avail, s.len);
    @memcpy(buf[pos.* .. pos.* + n], s[0..n]);
    pos.* += n;
}

fn appendUint(buf: []u8, pos: *usize, value: u32) void {
    var tmp: [10]u8 = undefined;
    var n: usize = 0;
    var v = value;
    if (v == 0) {
        tmp[0] = '0';
        n = 1;
    } else {
        while (v > 0 and n < tmp.len) : (n += 1) {
            tmp[n] = @intCast('0' + (v % 10));
            v /= 10;
        }
    }
    while (n > 0) {
        n -= 1;
        if (pos.* < buf.len) {
            buf[pos.*] = tmp[n];
            pos.* += 1;
        }
    }
}

fn saturatingAddU16(a: u16, b: u16) u16 {
    return a +| b;
}

fn eqlAsciiIgnoreCase(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    for (a, b) |ca, cb| {
        const la: u8 = if (ca >= 'A' and ca <= 'Z') ca + 32 else ca;
        const lb: u8 = if (cb >= 'A' and cb <= 'Z') cb + 32 else cb;
        if (la != lb) return false;
    }
    return true;
}

test "status_bar drawBattery2SIcon handles tiny height < 4 without u16 underflow" {
    var fb: [64 * 16]u8 = @splat(0xFF);
    var dirty = canvas_mod.DirtyTracker.init(64, 16, 0);
    var canvas = Canvas{
        .pixels = &fb,
        .fb_width = 64,
        .fb_height = 16,
        .format = .gray8,
        .viewport = Rect.init(0, 0, 64, 16),
        .dirty = &dirty,
    };
    const th = Theme.light();
    drawBattery2SIcon(&canvas, &th, 2, 2, 16, 3, .{ .pct = 50, .charging = true });
    try std.testing.expect(dirty.isDirty());
}

const os = @import("fw_os.zig");

fn makeCanvas(fb: []u8, w: u16, h: u16, dirty: *os.DirtyTracker) os.Canvas {
    return .{
        .pixels = fb,
        .fb_width = w,
        .fb_height = h,
        .format = .gray8,
        .viewport = os.Rect.init(0, 0, w, h),
        .dirty = dirty,
    };
}

fn expectNoOverlaps(layout: *const StatusBarLayout) !void {
    const rects = [_]os.Rect{
        layout.clock,
        layout.thermal,
        layout.sync,
        layout.title,
        layout.wifi,
        layout.bluetooth,
        layout.audio,
        layout.frontlight,
        layout.battery,
    };
    for (rects, 0..) |a, i| {
        if (a.isEmpty()) continue;
        for (rects[i + 1 ..]) |b| {
            if (b.isEmpty()) continue;
            try std.testing.expect(!a.intersects(b));
        }
    }
}

test "model formats 24h/12h clocks, Wi-Fi RSSI bars, 2S battery, and summary" {
    var m = StatusBarModel{
        .hour = 19,
        .minute = 5,
        .clock_24h = true,
        .battery = .{
            .pct = 82,
            .pack_mv = 7920,
            .cell1_mv = 3970,
            .cell2_mv = 3950,
            .charging = true,
            .pd_desktop = true,
        },
        .wifi_state = .connected,
        .wifi_rssi_dbm = -62,
        .bt_enabled = true,
        .bt_connected = true,
        .bt_codec = .ldac,
        .audio_route = .bal_4_4mm,
        .audio_playing = true,
        .audio_amp_desktop = true,
        .frontlight_enabled = true,
        .frontlight_pct = 65,
        .sync_state = .syncing,
        .sync_progress_pct = 40,
        .thermal_state = .warm,
    };

    var clk: [8]u8 = @splat(0);
    try std.testing.expectEqualStrings("19:05", m.formatClock(&clk));
    m.clock_24h = false;
    try std.testing.expectEqualStrings("07:05 P", m.formatClock(&clk));
    m.hour = 0;
    try std.testing.expectEqualStrings("12:05 A", m.formatClock(&clk));

    try std.testing.expectEqual(@as(u8, 3), m.wifiBars());
    m.wifi_rssi_dbm = -50;
    try std.testing.expectEqual(@as(u8, 4), m.wifiBars());
    m.wifi_rssi_dbm = -88;
    try std.testing.expectEqual(@as(u8, 0), m.wifiBars());

    try std.testing.expectEqual(@as(u16, 20), m.battery.imbalanceMv());
    try std.testing.expect(!m.battery.lowBattery());

    var sum_buf: [128]u8 = @splat(0);
    const summary = m.formatSummary(&sum_buf);
    try std.testing.expect(std.mem.indexOf(u8, summary, "BAT:82%+ PD") != null);
    try std.testing.expect(std.mem.indexOf(u8, summary, "BT:LDAC") != null);
    try std.testing.expect(std.mem.indexOf(u8, summary, "AUD:4.4D") != null);
    try std.testing.expect(std.mem.indexOf(u8, summary, "FL:65%") != null);
    try std.testing.expect(std.mem.indexOf(u8, summary, "WARM") != null);

    // Codec parser and Compositor interop.
    try std.testing.expectEqual(BtCodec.aptx_hd, BtCodec.parseCodecName("aptx-hd"));
    const comp = m.toCompositorState();
    try std.testing.expectEqual(@as(u8, 82), comp.battery_pct);
    try std.testing.expect(comp.pd_desktop_mode);
    try std.testing.expect(comp.bt_audio_active);
}

test "fromServices populates battery, audio route, BT codec, frontlight, sync, and thermal" {
    var svc = os.Services.init(.{});
    _ = svc.power.updateStatus(.{
        .battery_pct = 12,
        .voltage_mv = 7020,
        .cell1_mv = 3510,
        .cell2_mv = 3510,
        .charging = false,
        .pd_desktop_ready = false,
    });
    _ = svc.thermal.updateStatus(os.ThermalStatus.classify(580, 400, 420));
    svc.sync.current = .{ .state = .failed, .last_error_code = 503 };

    var aud = os.AudioStatus{
        .state = .playing,
        .route = .bluetooth,
        .muted = true,
    };
    aud.setCodec("LDAC");
    svc.audio.current = aud;

    const fl = os.FrontlightState{ .warm = 128, .cool = 64, .enabled = true, .preset = .warm_read };
    const m = StatusBarModel.fromServices(&svc, fl, 22, 45);

    try std.testing.expectEqual(@as(?u8, 22), m.hour);
    try std.testing.expectEqual(@as(?u8, 45), m.minute);
    try std.testing.expect(m.battery.lowBattery());
    try std.testing.expectEqual(os.ThermalState.hot, m.thermal_state);
    try std.testing.expectEqual(os.SyncState.failed, m.sync_state);
    try std.testing.expectEqual(BtCodec.ldac, m.bt_codec);
    try std.testing.expect(m.audio_muted);
    try std.testing.expect(m.frontlight_enabled);
    try std.testing.expectEqual(@as(u8, 50), m.frontlight_pct);
}

test "render across Light and Dark themes produces inverted polarity and non-overlapping zones" {
    const w: u16 = 1072;
    const h: u16 = 40;
    var fb_light: [w * h]u8 = @splat(0);
    var fb_dark: [w * h]u8 = @splat(0);
    var dirty_l = os.DirtyTracker.init(w, h, 8);
    var dirty_d = os.DirtyTracker.init(w, h, 8);
    var c_light = makeCanvas(&fb_light, w, h, &dirty_l);
    var c_dark = makeCanvas(&fb_dark, w, h, &dirty_d);

    var m = StatusBarModel{
        .hour = 9,
        .minute = 30,
        .battery = .{ .pct = 76, .charging = true, .pd_desktop = true },
        .wifi_state = .connected,
        .wifi_rssi_dbm = -58,
        .bt_enabled = true,
        .bt_connected = true,
        .bt_codec = .aptx_hd,
        .audio_route = .bal_4_4mm,
        .audio_playing = true,
        .audio_amp_desktop = true,
        .frontlight_enabled = true,
        .frontlight_pct = 45,
        .sync_state = .syncing,
        .sync_progress_pct = 75,
        .thermal_state = .hot,
    };
    m.setTitle("Library");

    const light = Theme.light();
    const dark = Theme.dark();

    const lay_l = StatusBarRenderer.render(&m, &light, &c_light, .{});
    const lay_d = StatusBarRenderer.render(&m, &dark, &c_dark, .{});

    try expectNoOverlaps(&lay_l);
    try expectNoOverlaps(&lay_d);

    // Every populated segment should be present at 1072px width.
    try std.testing.expect(!lay_l.clock.isEmpty());
    try std.testing.expect(!lay_l.thermal.isEmpty());
    try std.testing.expect(!lay_l.sync.isEmpty());
    try std.testing.expect(!lay_l.title.isEmpty());
    try std.testing.expect(!lay_l.wifi.isEmpty());
    try std.testing.expect(!lay_l.bluetooth.isEmpty());
    try std.testing.expect(!lay_l.audio.isEmpty());
    try std.testing.expect(!lay_l.frontlight.isEmpty());
    try std.testing.expect(!lay_l.battery.isEmpty());

    // Polarity check: top-left margin background and bottom 1px separator invert cleanly.
    try std.testing.expectEqual(os.WHITE, c_light.getPixel(1, 1));
    try std.testing.expectEqual(os.BLACK, c_light.getPixel(1, h - 1));
    try std.testing.expectEqual(os.BLACK, c_dark.getPixel(1, 1));
    try std.testing.expectEqual(os.WHITE, c_dark.getPixel(1, h - 1));

    // Hit-test every zone center.
    try std.testing.expectEqual(os.StatusBarHitZone.clock, lay_l.hitTest(lay_l.clock.x + 2, 10));
    try std.testing.expectEqual(os.StatusBarHitZone.thermal, lay_l.hitTest(lay_l.thermal.x + 2, 10));
    try std.testing.expectEqual(os.StatusBarHitZone.sync, lay_l.hitTest(lay_l.sync.x + 2, 10));
    try std.testing.expectEqual(os.StatusBarHitZone.title, lay_l.hitTest(lay_l.title.x + 2, 10));
    try std.testing.expectEqual(os.StatusBarHitZone.wifi, lay_l.hitTest(lay_l.wifi.x + 2, 10));
    try std.testing.expectEqual(os.StatusBarHitZone.bluetooth, lay_l.hitTest(lay_l.bluetooth.x + 2, 10));
    try std.testing.expectEqual(os.StatusBarHitZone.audio, lay_l.hitTest(lay_l.audio.x + 2, 10));
    try std.testing.expectEqual(os.StatusBarHitZone.frontlight, lay_l.hitTest(lay_l.frontlight.x + 2, 10));
    try std.testing.expectEqual(os.StatusBarHitZone.battery, lay_l.hitTest(lay_l.battery.x + 2, 10));
    try std.testing.expectEqual(os.StatusBarHitZone.none, lay_l.hitTest(10, h + 5));
}

test "narrow viewport elides gracefully with zero overlap and controller skips unchanged frames" {
    const w: u16 = 320;
    const h: u16 = 32;
    var fb: [w * h]u8 = @splat(0);
    var dirty = os.DirtyTracker.init(w, h, 8);
    var canvas = makeCanvas(&fb, w, h, &dirty);

    var m = StatusBarModel{
        .hour = 14,
        .minute = 20,
        .battery = .{ .pct = 5, .charging = false },
        .wifi_state = .disconnected,
        .bt_enabled = true,
        .bt_connected = true,
        .bt_codec = .aac,
        .audio_muted = true,
        .frontlight_enabled = true,
        .frontlight_pct = 80,
        .thermal_state = .critical,
    };
    m.setTitle("Very Long Application Title");

    var ctrl = StatusBarController.init(.{});
    const light = Theme.light();
    const dark = Theme.dark();

    // First render draws and marks dirty.
    try std.testing.expect(ctrl.renderIfChanged(&m, &light, &canvas));
    try expectNoOverlaps(&ctrl.last_layout);
    try std.testing.expect(!ctrl.last_layout.clock.isEmpty());
    try std.testing.expect(!ctrl.last_layout.battery.isEmpty());
    try std.testing.expect(dirty.isDirty());
    dirty.clear();

    // Identical model + same theme -> skipped (zero dirty rect!).
    try std.testing.expect(!ctrl.renderIfChanged(&m, &light, &canvas));
    try std.testing.expect(!dirty.isDirty());
    try std.testing.expectEqual(@as(u32, 1), ctrl.render_count);

    // Theme switch Light -> Dark triggers immediate redraw.
    try std.testing.expect(ctrl.renderIfChanged(&m, &dark, &canvas));
    try std.testing.expect(dirty.isDirty());
    try std.testing.expectEqual(@as(u32, 2), ctrl.render_count);
    dirty.clear();

    // Single field change (mute toggle) triggers redraw.
    m.audio_muted = false;
    try std.testing.expect(ctrl.renderIfChanged(&m, &dark, &canvas));
    try std.testing.expectEqual(@as(u32, 3), ctrl.render_count);
}

test "StatusBarModel dark_mode forwards to CompositorState and renders dark chrome" {
    const w: u16 = 320;
    const h: u16 = 40;
    var fb: [w * h]u8 = @splat(0xFF);
    var dirty = os.DirtyTracker.init(w, h, 8);
    var canvas = makeCanvas(&fb, w, h, &dirty);

    var m = StatusBarModel{ .hour = 21, .minute = 15, .dark_mode = true };
    m.setTitle("Settings");

    const cs = m.toCompositorState();
    try std.testing.expect(cs.dark_mode);

    const light = Theme.light();
    const lay = StatusBarRenderer.render(&m, &light, &canvas, .{});
    try expectNoOverlaps(&lay);
    try std.testing.expectEqual(os.BLACK, canvas.getPixel(1, 1));
    try std.testing.expectEqual(os.DARK_GRAY, canvas.getPixel(1, h - 1));
    // App title uses dark theme's LIGHT_GRAY accent (never DARK_GRAY on BLACK).
    try std.testing.expect(!lay.title.isEmpty());
    var saw_light_accent = false;
    var y: u16 = 0;
    while (y < lay.title.h) : (y += 1) {
        var x: u16 = lay.title.x;
        while (x < lay.title.x + lay.title.w) : (x += 1) {
            if (canvas.getPixel(x, y) == os.LIGHT_GRAY) {
                saw_light_accent = true;
                break;
            }
        }
        if (saw_light_accent) break;
    }
    try std.testing.expect(saw_light_accent);
}

test "default StatusBarModel is honest: unmeasured battery/clock/radios/audio never fabricate values" {
    const m = StatusBarModel{};

    try std.testing.expect(!m.hasClock());
    try std.testing.expectEqual(@as(?u8, null), m.hour);
    try std.testing.expectEqual(@as(?u8, null), m.minute);
    var clk: [8]u8 = @splat(0);
    try std.testing.expectEqualStrings("--:--", m.formatClock(&clk));

    try std.testing.expect(!m.battery.isMeasured());
    try std.testing.expectEqual(@as(?u8, null), m.battery.knownPct());
    try std.testing.expectEqual(@as(u8, 0), m.battery.clampedPct());
    try std.testing.expectEqual(@as(u16, 0), m.battery.pack_mv);
    try std.testing.expect(!m.battery.lowBattery());
    try std.testing.expect(!m.battery.criticalBattery());

    try std.testing.expectEqual(os.WifiState.off, m.wifi_state);
    try std.testing.expectEqual(@as(?i8, null), m.wifi_rssi_dbm);
    try std.testing.expectEqual(@as(?u8, null), m.wifi_snr_db);
    try std.testing.expectEqual(@as(?u8, null), m.wifiBarsMeasured());
    try std.testing.expectEqual(@as(u8, 0), m.wifiBars());

    try std.testing.expectEqual(@as(?i8, null), m.bt_rssi_dbm);
    try std.testing.expectEqual(@as(?u8, null), m.bt_snr_db);
    try std.testing.expectEqual(@as(?u8, null), m.bt_link_quality_pct);
    try std.testing.expectEqual(@as(?u8, null), m.btBarsMeasured());
    try std.testing.expectEqual(@as(u8, 0), m.btBars());

    try std.testing.expectEqual(@as(?os.OutputRoute, null), m.audio_route);

    var sum_buf: [128]u8 = @splat(0);
    try std.testing.expectEqualStrings("--:-- BAT:--%", m.formatSummary(&sum_buf));

    const cs = m.toCompositorState();
    try std.testing.expect(!cs.battery_known);
    try std.testing.expect(!cs.clock_known);
    try std.testing.expectEqual(@as(u8, 0), cs.battery_pct);

    // Rendering default model omits unwired wifi/bt/audio and keeps battery bar empty.
    const w: u16 = 640;
    const h: u16 = 40;
    var fb: [w * h]u8 = @splat(0);
    var dirty = os.DirtyTracker.init(w, h, 8);
    var canvas = makeCanvas(&fb, w, h, &dirty);
    const light = Theme.light();
    const lay = StatusBarRenderer.render(&m, &light, &canvas, .{});
    try expectNoOverlaps(&lay);
    try std.testing.expect(!lay.clock.isEmpty());
    try std.testing.expect(!lay.battery.isEmpty());
    try std.testing.expect(lay.wifi.isEmpty());
    try std.testing.expect(lay.bluetooth.isEmpty());
    try std.testing.expect(lay.audio.isEmpty());

    // Battery interior left column must stay background WHITE (not a full 100% BLACK fill).
    const icon_x = lay.battery.x;
    const icon_y: u16 = (39 - 14) / 2;
    try std.testing.expectEqual(os.WHITE, canvas.getPixel(icon_x + 3, icon_y + 3));

    // Unpolled Services produces honest unmeasured StatusBarModel.
    const svc = os.Services.init(.{});
    const from_svc = StatusBarModel.fromServices(&svc, .{}, null, null);
    try std.testing.expect(!from_svc.hasClock());
    try std.testing.expect(!from_svc.battery.isMeasured());
    try std.testing.expectEqual(@as(?os.OutputRoute, null), from_svc.audio_route);
}

test "optional Wi-Fi and BLE signal indicators render honestly without overlaps" {
    const w: u16 = 640;
    const h: u16 = 40;
    var fb: [w * h]u8 = @splat(0);
    var dirty = os.DirtyTracker.init(w, h, 8);
    var canvas = makeCanvas(&fb, w, h, &dirty);
    const light = Theme.light();

    // Connected Wi-Fi + BT with unmeasured RSSI/LQ -> 0 bars, null measured.
    var m = StatusBarModel{
        .wifi_state = .connected,
        .bt_enabled = true,
        .bt_connected = true,
        .bt_codec = .ldac,
    };
    try std.testing.expectEqual(@as(?u8, null), m.wifiBarsMeasured());
    try std.testing.expectEqual(@as(u8, 0), m.wifiBars());
    try std.testing.expectEqual(@as(?u8, null), m.btBarsMeasured());
    try std.testing.expectEqual(@as(u8, 0), m.btBars());

    var sum_buf: [128]u8 = @splat(0);
    const sum_unmeasured = m.formatSummary(&sum_buf);
    try std.testing.expect(std.mem.indexOf(u8, sum_unmeasured, "WIFI:--") != null);
    try std.testing.expect(std.mem.indexOf(u8, sum_unmeasured, "BT:LDAC") != null);

    const lay_unmeasured = StatusBarRenderer.render(&m, &light, &canvas, .{});
    try expectNoOverlaps(&lay_unmeasured);
    const bt_w_without_bars = lay_unmeasured.bluetooth.w;

    // Supply live RSSI/SNR/LQ telemetry -> bars activate and widen BT segment cleanly.
    m.wifi_rssi_dbm = -58;
    m.wifi_snr_db = 36;
    m.bt_rssi_dbm = -62;
    m.bt_snr_db = 28;
    m.bt_link_quality_pct = 94;
    try std.testing.expectEqual(@as(?u8, 3), m.wifiBarsMeasured());
    try std.testing.expectEqual(@as(?u8, 3), m.btBarsMeasured());
    try std.testing.expectEqual(@as(u8, 3), m.btBars());

    const sum_live = m.formatSummary(&sum_buf);
    try std.testing.expect(std.mem.indexOf(u8, sum_live, "WIFI:3") != null);
    try std.testing.expect(std.mem.indexOf(u8, sum_live, "BT:LDAC/3") != null);

    const lay_live = StatusBarRenderer.render(&m, &light, &canvas, .{});
    try expectNoOverlaps(&lay_live);
    try std.testing.expect(lay_live.bluetooth.w > bt_w_without_bars);

    // Fallback to bt_link_quality_pct when bt_rssi_dbm is null.
    m.bt_rssi_dbm = null;
    m.bt_link_quality_pct = 60;
    try std.testing.expectEqual(@as(?u8, 3), m.btBarsMeasured());
    m.bt_connected = false;
    try std.testing.expectEqual(@as(?u8, null), m.btBarsMeasured());
    try std.testing.expectEqual(@as(u8, 0), m.btBars());
}
