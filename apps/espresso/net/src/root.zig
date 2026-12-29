//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Public entry point for `espresso_net` (RA8FW-2086): pure-Zig freestanding
//! HTTP/1.1 Web UI + REST + WebSocket telemetry, Home Assistant MQTT
//! auto-discovery, NTP -> VBATT RTC sync with POSIX TZ/DST, and dual-chip
//! (RA8D2 MRAM A/B + ESP32-C6 co-processor) OTA over ESP32-C6.

pub const state = @import("state.zig");
pub const web_ui_html = @import("web_ui_html.zig");
pub const web_server = @import("web_server.zig");
pub const ha_mqtt = @import("ha_mqtt.zig");
pub const ntp_sync = @import("ntp_sync.zig");
pub const ota_manager = @import("ota_manager.zig");

comptime {
    _ = state;
    _ = web_ui_html;
    _ = web_server;
    _ = ha_mqtt;
    _ = ntp_sync;
    _ = ota_manager;
}

// ============================================================================
// Root integration tests
// ============================================================================

test {
    _ = state;
    _ = web_ui_html;
    _ = web_server;
    _ = ha_mqtt;
    _ = ntp_sync;
    _ = ota_manager;
}

test "end-to-end espresso_net flow: HA preheat + Web API + NTP MRAM sync" {
    const std = @import("std");
    var st = state.EspressoNetState.init();

    // 1) Home Assistant remotely triggers preheat and sets target temp to 94.0 C.
    const bridge = try ha_mqtt.HaMqttBridge.init("e24_bench");
    try std.testing.expect(bridge.handleIncoming("espresso/e24_bench/power/set", "ON", &st));
    try std.testing.expect(bridge.handleIncoming("espresso/e24_bench/target_temp/set", "94.0", &st));
    try std.testing.expectEqual(state.MachineMode.preheat, st.telemetry.mode);
    try std.testing.expectEqual(@as(i32, 9400), st.telemetry.target_temp_c_x100);

    // 2) NTP sync packs MRAM VBATT RTC record for M33 autonomous wake survival.
    const tz = try ntp_sync.PosixTz.parse(st.tzSlice());
    const now_utc = ntp_sync.dateTimeToEpoch(.{
        .year = 2026,
        .month = 6,
        .day = 15,
        .weekday = 1,
        .hour = 9,
        .minute = 0,
        .second = 0,
    });
    const mram_rec = ntp_sync.MramRtcSyncRecord.pack(&st, tz, now_utc);
    try std.testing.expect(mram_rec.isValid());
    try std.testing.expect(mram_rec.next_wake_utc > now_utc);
}
