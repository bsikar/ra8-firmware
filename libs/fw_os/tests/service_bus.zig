//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie

const std = @import("std");
const testing = std.testing;
const os = @import("fw_os");

test "ServiceBus topic filtering, unsubscribe generation safety, and overflow accounting" {
    const Counter = struct {
        power_events: u32 = 0,
        audio_events: u32 = 0,

        fn onEvent(raw: *anyopaque, ev: os.ServiceEvent) void {
            const self: *@This() = @ptrCast(@alignCast(raw));
            switch (ev) {
                .power_changed => self.power_events += 1,
                .audio_changed => self.audio_events += 1,
                else => {},
            }
        }
    };

    var bus = os.ServiceBus.init();
    var c1 = Counter{};
    var c2 = Counter{};

    const h1 = try bus.subscribe(os.TopicMask.of(.power), @ptrCast(&c1), Counter.onEvent);
    const h2 = try bus.subscribe(os.TopicMask.of(.power).with(.audio), @ptrCast(&c2), Counter.onEvent);

    try testing.expect(bus.publish(.{ .power_changed = .{ .battery_pct = 77 } }));
    try testing.expect(bus.publish(.{ .audio_changed = .{ .state = .playing } }));
    try testing.expectEqual(@as(u16, 2), bus.drain());

    try testing.expectEqual(@as(u32, 1), c1.power_events);
    try testing.expectEqual(@as(u32, 0), c1.audio_events);
    try testing.expectEqual(@as(u32, 1), c2.power_events);
    try testing.expectEqual(@as(u32, 1), c2.audio_events);

    bus.unsubscribe(h1);
    try testing.expect(bus.publish(.{ .power_changed = .{ .battery_pct = 76 } }));
    _ = bus.drain();
    try testing.expectEqual(@as(u32, 1), c1.power_events);
    try testing.expectEqual(@as(u32, 2), c2.power_events);
    bus.unsubscribe(h2);

    // Fill queue past capacity and verify clean drop accounting.
    var i: usize = 0;
    while (i < os.BUS_QUEUE_CAPACITY) : (i += 1) {
        try testing.expect(bus.publish(.{ .setting_changed = .frontlight_warm }));
    }
    try testing.expect(!bus.publish(.{ .setting_changed = .frontlight_cool }));
    try testing.expectEqual(@as(u32, 1), bus.dropped_count);
    try testing.expectEqual(@as(u16, os.BUS_QUEUE_CAPACITY), bus.drain());
}

test "AudioService controls, clamping, and desktop amp safety lockouts" {
    var audio = os.AudioService.init(null);
    audio.current.queue_len = 3;
    audio.setTrackMeta("So What", "Miles Davis", "FLAC", 96000, 24, 562_000);
    try testing.expectEqualStrings("So What", audio.status().title());
    try testing.expectEqualStrings("Miles Davis", audio.status().artist());
    try testing.expectEqualStrings("FLAC", audio.status().codec());

    try audio.play();
    try testing.expect(audio.isMiniPlayerActive());
    try audio.seekMs(999_999);
    try testing.expectEqual(@as(u32, 562_000), audio.status().position_ms);

    try audio.next();
    try testing.expectEqual(@as(u16, 1), audio.status().queue_index);
    try audio.prev();
    try testing.expectEqual(@as(u16, 0), audio.status().queue_index);
    try audio.prev();
    try testing.expectEqual(@as(u16, 2), audio.status().queue_index);

    // 0.5 dB volume step clamping [-160, 0].
    try audio.setVolumeHalfDb(50);
    try testing.expectEqual(@as(i16, 0), audio.status().volume_half_db);
    try audio.setVolumeHalfDb(-300);
    try testing.expectEqual(@as(i16, -160), audio.status().volume_half_db);
    try audio.adjustVolumeHalfDb(10);
    try testing.expectEqual(@as(i16, -150), audio.status().volume_half_db);

    // 10-band EQ clamping [-12, +12].
    try audio.setEq(.custom, .{ 20, -20, 3, 0, -2, 1, 0, 4, 5, 6 });
    try testing.expectEqual(@as(i8, 12), audio.status().eq_bands_db[0]);
    try testing.expectEqual(@as(i8, -12), audio.status().eq_bands_db[1]);
    try audio.setCrossfeed(true);
    try audio.setLoudnessNorm(true);
    try testing.expect(audio.status().crossfeed_enabled);
    try testing.expect(audio.status().loudness_norm_enabled);

    // Desktop amp safety lockouts:
    const pd_ready = os.PowerStatus{ .pd_desktop_ready = true, .pd_negotiated_mv = 15000 };
    const no_pd = os.PowerStatus{ .pd_desktop_ready = false };
    const nominal = os.ThermalStatus.classify(320, 290, 330);
    const hot = os.ThermalStatus.classify(400, 350, 580);

    // 1. Blocked on 3.5mm SE even with PD & nominal thermal.
    try testing.expectError(os.Error.DesktopModeLockedOut, audio.setAmpModeGuarded(.desktop, pd_ready, nominal));
    try testing.expectEqual(os.DesktopLockout.se_headphone_connected, audio.status().desktop_lockout_reason);

    // 2. Switch to 4.4mm balanced, blocked without PD power.
    try audio.setOutputRoute(.bal_4_4mm);
    try testing.expectError(os.Error.DesktopModeLockedOut, audio.setAmpModeGuarded(.desktop, no_pd, nominal));
    try testing.expectEqual(os.DesktopLockout.no_pd_power, audio.status().desktop_lockout_reason);

    // 3. Blocked when thermal is hot.
    try testing.expectError(os.Error.DesktopModeLockedOut, audio.setAmpModeGuarded(.desktop, pd_ready, hot));
    try testing.expectEqual(os.DesktopLockout.thermal_limit, audio.status().desktop_lockout_reason);

    // 4. Allowed on 4.4mm balanced + PD ready + nominal thermal.
    try audio.setAmpModeGuarded(.desktop, pd_ready, nominal);
    try testing.expectEqual(os.AmpMode.desktop, audio.status().amp_mode);
    try testing.expectEqual(os.DesktopLockout.none, audio.status().desktop_lockout_reason);

    // 5. Live PD disconnect automatically drops desktop -> portable via enforceSafety!
    try testing.expect(audio.enforceSafety(no_pd, nominal));
    try testing.expectEqual(os.AmpMode.portable, audio.status().amp_mode);
    try testing.expectEqual(os.DesktopLockout.no_pd_power, audio.status().desktop_lockout_reason);

    // 6. Re-enable desktop, then switching route to 3.5mm SE forces portable immediately.
    try audio.setAmpModeGuarded(.desktop, pd_ready, nominal);
    try audio.setOutputRoute(.se_3_5mm);
    try testing.expectEqual(os.AmpMode.portable, audio.status().amp_mode);
    try testing.expectEqual(os.DesktopLockout.se_headphone_connected, audio.status().desktop_lockout_reason);
}

test "Services pollAll polls backends, enforces thermal desktop trip, and publishes bus events" {
    const MockHW = struct {
        power: os.PowerStatus = .{ .battery_pct = 92, .pd_desktop_ready = true },
        thermal: os.ThermalStatus = os.ThermalStatus.classify(340, 310, 350),
        storage: os.StorageStatus = .{ .sd_mounted = true, .sd_total_mb = 65536, .sd_free_mb = 42000 },

        fn pollPower(raw: *anyopaque, out: *os.PowerStatus) bool {
            const self: *@This() = @ptrCast(@alignCast(raw));
            out.* = self.power;
            return true;
        }
        fn pollThermal(raw: *anyopaque, out: *os.ThermalStatus) bool {
            const self: *@This() = @ptrCast(@alignCast(raw));
            out.* = self.thermal;
            return true;
        }
        fn pollStorage(raw: *anyopaque, out: *os.StorageStatus) bool {
            const self: *@This() = @ptrCast(@alignCast(raw));
            out.* = self.storage;
            return true;
        }
    };

    var hw = MockHW{};
    var services = os.Services.init(.{
        .power_backend = .{ .ptr = @ptrCast(&hw), .poll = MockHW.pollPower },
        .thermal_backend = .{ .ptr = @ptrCast(&hw), .poll = MockHW.pollThermal },
        .storage_backend = .{ .ptr = @ptrCast(&hw), .poll = MockHW.pollStorage },
    });
    var bus = os.ServiceBus.init();

    // First poll observes power, thermal, and storage updates.
    const n1 = services.pollAll(&bus);
    try testing.expectEqual(@as(u16, 3), n1);
    _ = bus.drain();

    // Enable desktop amp on 4.4mm BAL while cool & PD ready.
    try services.audio.setOutputRoute(.bal_4_4mm);
    try services.audio.setAmpModeGuarded(.desktop, services.power.status(), services.thermal.status());
    _ = services.pollAll(&bus);
    _ = bus.drain();

    // Amp overheats -> pollAll automatically trips desktop mode back to portable & emits thermal + audio events!
    hw.thermal = os.ThermalStatus.classify(420, 360, 600);
    const n2 = services.pollAll(&bus);
    try testing.expectEqual(@as(u16, 2), n2);
    try testing.expectEqual(os.AmpMode.portable, services.audio.status().amp_mode);
    try testing.expectEqual(os.DesktopLockout.thermal_limit, services.audio.status().desktop_lockout_reason);
    try testing.expect(!services.thermal.isDesktopAmpAllowed());

    // Sync & OTA state transitions.
    try services.sync.triggerSync();
    try testing.expectEqual(os.SyncState.syncing, services.sync.status().state);
    try services.sync.cancelSync();
    try testing.expectEqual(os.SyncState.idle, services.sync.status().state);

    try services.ota.checkUpdate();
    try testing.expectEqual(os.OtaState.checking, services.ota.status().state);
    try services.ota.startUpdate();
    try testing.expectEqual(os.OtaState.downloading, services.ota.status().state);
    try services.ota.applyAndReboot();
    try testing.expectEqual(os.OtaState.applying, services.ota.status().state);
}

test "AudioBackend vtable delegation and Power/Storage control hooks" {
    const AudioMock = struct {
        plays: u32 = 0,
        pauses: u32 = 0,
        last_vol: i16 = 0,
        last_route: os.OutputRoute = .se_3_5mm,
        last_amp: os.AmpMode = .portable,
        polls: u32 = 0,

        fn play(raw: *anyopaque) os.Error!void {
            const self: *@This() = @ptrCast(@alignCast(raw));
            self.plays += 1;
        }
        fn pause(raw: *anyopaque) os.Error!void {
            const self: *@This() = @ptrCast(@alignCast(raw));
            self.pauses += 1;
        }
        fn setVol(raw: *anyopaque, v: i16) os.Error!void {
            const self: *@This() = @ptrCast(@alignCast(raw));
            self.last_vol = v;
        }
        fn setRoute(raw: *anyopaque, r: os.OutputRoute) os.Error!void {
            const self: *@This() = @ptrCast(@alignCast(raw));
            self.last_route = r;
        }
        fn setAmp(raw: *anyopaque, m: os.AmpMode) os.Error!void {
            const self: *@This() = @ptrCast(@alignCast(raw));
            self.last_amp = m;
        }
        fn poll(raw: *anyopaque, out: *os.AudioStatus) bool {
            const self: *@This() = @ptrCast(@alignCast(raw));
            self.polls += 1;
            out.position_ms = self.polls * 1000;
            return true;
        }
    };

    var mock = AudioMock{};
    var audio = os.AudioService.init(.{
        .ptr = @ptrCast(&mock),
        .play = AudioMock.play,
        .pause = AudioMock.pause,
        .setVolumeHalfDb = AudioMock.setVol,
        .setOutputRoute = AudioMock.setRoute,
        .setAmpMode = AudioMock.setAmp,
        .pollStatus = AudioMock.poll,
    });

    try audio.play();
    try audio.pause();
    try audio.setVolumeHalfDb(-25);
    try audio.setOutputRoute(.bal_4_4mm);
    try audio.setAmpMode(.desktop);
    try testing.expect(audio.poll());

    try testing.expectEqual(@as(u32, 1), mock.plays);
    try testing.expectEqual(@as(u32, 1), mock.pauses);
    try testing.expectEqual(@as(i16, -25), mock.last_vol);
    try testing.expectEqual(os.OutputRoute.bal_4_4mm, mock.last_route);
    try testing.expectEqual(os.AmpMode.desktop, mock.last_amp);
    try testing.expectEqual(@as(u32, 1000), audio.status().position_ms);

    // Power & Storage control methods clamp and update state cleanly.
    var pwr = os.PowerService.init(null);
    try pwr.setChargeLimitPct(20);
    try testing.expectEqual(@as(u8, 50), pwr.charge_limit_pct);
    try pwr.requestSleep();
    try testing.expect(pwr.sleep_requested);

    var stor = os.StorageService.init(null);
    try stor.remountSd();
    try stor.setUsbMsc(true);
    try testing.expect(stor.status().sd_mounted);
    try testing.expect(stor.status().usb_msc_active);
}
