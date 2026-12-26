//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Host unit tests for `fw_os.status_bar`: model formatting, `Services` bridge,
//! Light/Dark theme polarity, non-overlapping segment layout across wide and
//! narrow viewports, hit-testing, and dirty-diffing `StatusBarController`.

const std = @import("std");
const os = @import("fw_os");

const StatusBarModel = os.StatusBarModel;
const StatusBarRenderer = os.StatusBarRenderer;
const StatusBarController = os.StatusBarController;
const StatusBarLayout = os.StatusBarLayout;
const BtCodec = os.BtCodec;
const Theme = os.ui.Theme;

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
