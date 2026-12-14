// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Session, Wi-Fi, and event facade tests against the C6 model.

const std = @import("std");
const c = @import("c");
const c6m = @import("c6_model_api").forC(c);

const k_ssid_len: u8 = 9;
const k_junk_octet: u8 = 0xFF;
const k_pin_first: u8 = 0xDE;
const k_pin_last: u8 = 0xAD;
const k_pin_last_i: usize = 5;
const k_caps_tlv_bytes: u8 = 15;
const k_throttle_high: u8 = 80;
const k_throttle_low: u8 = 60;

fn errCode(val: anytype) c.ra8_err_t {
    return @intCast(val);
}

fn assertTxCleared(link: [*c]const c.ra8_c6link_t) !void {
    try std.testing.expect(std.mem.allEqual(u8, &link.*.tx, 0));
}

fn exerciseJoinRpcFailures(sta: *const c.ra8_c6link_sta_cfg_t) !void {
    c6m.priv_c6link_test_bringup();
    var link = &c6m.priv_c6link_test_link()[0];
    c6m.ra8_c6_model().*.fail_req = @intCast(c.RPC_ID__Req_WifiSetConfig);
    @memset(&link.tx, k_junk_octet);
    try std.testing.expectEqual(errCode(c.k_ra8_err_protocol_error), c.ra8_c6link_wifi_join(link, sta));
    try assertTxCleared(link);

    c6m.priv_c6link_test_bringup();
    link = &c6m.priv_c6link_test_link()[0];
    c6m.ra8_c6_model().*.fail_transfer = true;
    @memset(&link.tx, k_junk_octet);
    try std.testing.expectEqual(errCode(c.k_ra8_err_spi_error), c.ra8_c6link_wifi_join(link, sta));
    try assertTxCleared(link);

    c6m.priv_c6link_test_bringup();
    link = &c6m.priv_c6link_test_link()[0];
    c6m.ra8_c6_model().*.mute = true;
    @memset(&link.tx, k_junk_octet);
    try std.testing.expectEqual(errCode(c.k_ra8_err_timeout), c.ra8_c6link_wifi_join(link, sta));
    try assertTxCleared(link);
}

fn exerciseJoinGuards(sta: *const c.ra8_c6link_sta_cfg_t) !void {
    const link = c6m.priv_c6link_test_link();
    var bad = sta.*;
    bad.ssid_len = 0;
    try std.testing.expectEqual(errCode(c.k_ra8_err_invalid_size), c.ra8_c6link_wifi_join(link, &bad));

    bad = sta.*;
    bad.ssid_len = @as(u8, @intCast(c.k_ra8_c6link_ssid_max)) + 1;
    try std.testing.expectEqual(errCode(c.k_ra8_err_invalid_size), c.ra8_c6link_wifi_join(link, &bad));

    bad = sta.*;
    bad.pass_len = @as(u8, @intCast(c.k_ra8_c6link_pass_max)) + 1;
    try std.testing.expectEqual(errCode(c.k_ra8_err_invalid_size), c.ra8_c6link_wifi_join(link, &bad));

    try std.testing.expectEqual(errCode(c.k_ra8_err_null_ptr), c.ra8_c6link_wifi_join(link, null));
    try std.testing.expectEqual(errCode(c.k_ra8_err_null_ptr), c.ra8_c6link_wifi_join(null, sta));
}

// MC/DC: `(transfer == nullptr) || (handshake_active == nullptr) || (delay_ms == nullptr) || (arena == nullptr)`.
test "c6link open validation" {
    c6m.ra8_c6_model_reset();
    var link = std.mem.zeroes(c.ra8_c6link_t);
    var cfg = std.mem.zeroes(c.ra8_c6link_cfg_t);
    c6m.priv_c6link_test_cfg(&cfg);
    try std.testing.expectEqual(errCode(c.k_ra8_err_null_ptr), c.ra8_c6link_open(null, &cfg));
    try std.testing.expectEqual(errCode(c.k_ra8_err_null_ptr), c.ra8_c6link_open(&link, null));

    var broken = cfg;
    broken.transport.transfer = null;
    try std.testing.expectEqual(errCode(c.k_ra8_err_null_ptr), c.ra8_c6link_open(&link, &broken));

    broken = cfg;
    broken.transport.handshake_active = null;
    try std.testing.expectEqual(errCode(c.k_ra8_err_null_ptr), c.ra8_c6link_open(&link, &broken));

    broken = cfg;
    broken.transport.delay_ms = null;
    try std.testing.expectEqual(errCode(c.k_ra8_err_null_ptr), c.ra8_c6link_open(&link, &broken));

    broken = cfg;
    broken.arena = null;
    try std.testing.expectEqual(errCode(c.k_ra8_err_null_ptr), c.ra8_c6link_open(&link, &broken));

    broken = cfg;
    broken.arena_bytes = @as(u32, @intCast(c.k_ra8_c6link_arena_min)) - 1;
    try std.testing.expectEqual(errCode(c.k_ra8_err_invalid_size), c.ra8_c6link_open(&link, &broken));

    try std.testing.expect(!c.ra8_c6link_is_open(&link));
    try std.testing.expect(!c.ra8_c6link_is_open(null));
    try std.testing.expectEqual(errCode(c.k_ra8_ok), c.ra8_c6link_open(&link, &cfg));
    try std.testing.expect(c.ra8_c6link_is_open(&link));
    try std.testing.expectEqual(errCode(c.k_ra8_err_invalid_state), c.ra8_c6link_open(&link, &cfg));
    try std.testing.expectEqual(errCode(c.k_ra8_ok), c.ra8_c6link_close(&link));
    try std.testing.expectEqual(errCode(c.k_ra8_err_not_initialized), c.ra8_c6link_close(&link));
    try std.testing.expectEqual(errCode(c.k_ra8_err_null_ptr), c.ra8_c6link_close(null));
}

test "c6link host announcement" {
    c6m.priv_c6link_test_reset();
    c6m.ra8_c6_model().*.silent_boot = true;
    var fw = std.mem.zeroes(c.ra8_c6link_fw_version_t);
    try std.testing.expectEqual(
        errCode(c.k_ra8_err_timeout),
        c.ra8_c6link_fw_version(c6m.priv_c6link_test_link(), &fw),
    );

    c6m.priv_c6link_test_bringup();
    try std.testing.expectEqual(
        errCode(c.k_ra8_ok),
        c.ra8_c6link_fw_version(c6m.priv_c6link_test_link(), &fw),
    );
    try std.testing.expectEqual(@as(u32, @intCast(c6m.k_c6m_fw_major)), fw.major);

    const c6 = &c6m.ra8_c6_model()[0];
    try std.testing.expectEqual(@as(u16, @intCast(c6m.k_c6m_caps_bytes)), c6.caps_len);
    try std.testing.expectEqual(@as(u8, @intCast(c.ESP_PRIV_EVENT_INIT)), c6.caps[0]);
    try std.testing.expectEqual(k_caps_tlv_bytes, c6.caps[1]);
    try std.testing.expectEqual(@as(u8, @intCast(c.HOST_CAPABILITIES)), c6.caps[2]);
    try std.testing.expectEqual(@as(u8, 1), c6.caps[3]);
    try std.testing.expectEqual(@as(u8, 0), c6.caps[4]);
    try std.testing.expectEqual(@as(u8, @intCast(c.RCVD_ESP_FIRMWARE_CHIP_ID)), c6.caps[5]);
    try std.testing.expectEqual(@as(u8, @intCast(c6m.k_c6m_chip_id)), c6.caps[7]);
    try std.testing.expectEqual(@as(u8, @intCast(c.SLV_CONFIG_TEST_RAW_TP)), c6.caps[8]);
    try std.testing.expectEqual(@as(u8, @intCast(c.SLV_CONFIG_THROTTLE_HIGH_THRESHOLD)), c6.caps[11]);
    try std.testing.expectEqual(k_throttle_high, c6.caps[13]);
    try std.testing.expectEqual(@as(u8, @intCast(c.SLV_CONFIG_THROTTLE_LOW_THRESHOLD)), c6.caps[14]);
    try std.testing.expectEqual(k_throttle_low, c6.caps[16]);
}

test "c6link identity round trip" {
    c6m.priv_c6link_test_bringup();
    var fw = std.mem.zeroes(c.ra8_c6link_fw_version_t);
    try std.testing.expectEqual(
        errCode(c.k_ra8_ok),
        c.ra8_c6link_fw_version(c6m.priv_c6link_test_link(), &fw),
    );
    try std.testing.expectEqual(@as(u32, @intCast(c6m.k_c6m_fw_major)), fw.major);
    try std.testing.expectEqual(@as(u32, @intCast(c6m.k_c6m_fw_minor)), fw.minor);
    try std.testing.expectEqual(@as(u32, @intCast(c6m.k_c6m_fw_patch)), fw.patch);
    try std.testing.expectEqual(@as(u32, @intCast(c6m.k_c6m_chip_id)), fw.chip_id);
    try std.testing.expectEqualStrings("esp32c6", std.mem.sliceTo(&fw.target, 0));
    try std.testing.expectEqual(@as(u8, 1), c6m.ra8_c6_model().*.seen_n);
    try std.testing.expectEqual(
        @as(u32, @intCast(c.RPC_ID__Req_GetCoprocessorFwVersion)),
        c6m.ra8_c6_model().*.seen[0],
    );

    try std.testing.expectEqual(errCode(c.k_ra8_err_null_ptr), c.ra8_c6link_fw_version(null, &fw));
    try std.testing.expectEqual(
        errCode(c.k_ra8_err_null_ptr),
        c.ra8_c6link_fw_version(c6m.priv_c6link_test_link(), null),
    );
    try std.testing.expectEqual(errCode(c.k_ra8_ok), c.ra8_c6link_close(c6m.priv_c6link_test_link()));
    try std.testing.expectEqual(
        errCode(c.k_ra8_err_not_initialized),
        c.ra8_c6link_fw_version(c6m.priv_c6link_test_link(), &fw),
    );
}

// MC/DC: `!armed || (msg->uid != wait.uid) || (msg->msg_id != wait.resp_id)`.
test "c6link answer correlation" {
    var fw = std.mem.zeroes(c.ra8_c6link_fw_version_t);

    c6m.priv_c6link_test_bringup();
    c6m.ra8_c6_model().*.wrong_uid = true;
    try std.testing.expectEqual(
        errCode(c.k_ra8_err_timeout),
        c.ra8_c6link_fw_version(c6m.priv_c6link_test_link(), &fw),
    );

    c6m.priv_c6link_test_bringup();
    c6m.ra8_c6_model().*.wrong_id = true;
    try std.testing.expectEqual(
        errCode(c.k_ra8_err_timeout),
        c.ra8_c6link_fw_version(c6m.priv_c6link_test_link(), &fw),
    );

    c6m.priv_c6link_test_bringup();
    c6m.ra8_c6_model().*.mute = true;
    try std.testing.expectEqual(
        errCode(c.k_ra8_err_timeout),
        c.ra8_c6link_fw_version(c6m.priv_c6link_test_link(), &fw),
    );

    c6m.priv_c6link_test_bringup();
    c6m.ra8_c6_model_emit_stray();
    var stats = std.mem.zeroes(c.ra8_c6link_stats_t);
    try std.testing.expectEqual(errCode(c.k_ra8_ok), c.ra8_c6link_poll(c6m.priv_c6link_test_link(), 2, &stats));
    try std.testing.expectEqual(@as(u32, 1), stats.rpc_in);
    try std.testing.expectEqual(@as(u32, 0), stats.events);
}

test "c6link station start sequence" {
    c6m.priv_c6link_test_bringup();
    try std.testing.expectEqual(errCode(c.k_ra8_ok), c.ra8_c6link_wifi_start(c6m.priv_c6link_test_link()));
    const model = &c6m.ra8_c6_model()[0];
    try std.testing.expectEqual(@as(u8, 3), model.seen_n);
    try std.testing.expectEqual(@as(u32, @intCast(c.RPC_ID__Req_WifiInit)), model.seen[0]);
    try std.testing.expectEqual(@as(u32, @intCast(c.RPC_ID__Req_SetWifiMode)), model.seen[1]);
    try std.testing.expectEqual(@as(u32, @intCast(c.RPC_ID__Req_WifiStart)), model.seen[2]);

    c6m.priv_c6link_test_bringup();
    c6m.ra8_c6_model().*.fail_req = @intCast(c.RPC_ID__Req_SetWifiMode);
    try std.testing.expectEqual(
        errCode(c.k_ra8_err_protocol_error),
        c.ra8_c6link_wifi_start(c6m.priv_c6link_test_link()),
    );
    try std.testing.expectEqual(@as(u8, 2), c6m.ra8_c6_model().*.seen_n);

    var fault = std.mem.zeroes(c.ra8_c6link_fault_t);
    try std.testing.expectEqual(errCode(c.k_ra8_ok), c.ra8_c6link_last_fault(c6m.priv_c6link_test_link(), &fault));
    try std.testing.expectEqual(@as(u32, @intCast(c.RPC_ID__Req_SetWifiMode)), fault.rpc_id);
    try std.testing.expectEqual(@as(i32, @intCast(c6m.k_c6m_esp_fail)), fault.resp);
    try std.testing.expectEqual(errCode(c.k_ra8_err_null_ptr), c.ra8_c6link_last_fault(c6m.priv_c6link_test_link(), null));

    c6m.priv_c6link_test_bringup();
    c6m.ra8_c6_model().*.fail_req = @intCast(c.RPC_ID__Req_WifiStop);
    try std.testing.expectEqual(
        errCode(c.k_ra8_err_protocol_error),
        c.ra8_c6link_wifi_stop(c6m.priv_c6link_test_link()),
    );
    try std.testing.expectEqual(@as(u8, 2), c6m.ra8_c6_model().*.seen_n);
    try std.testing.expectEqual(@as(u32, @intCast(c.RPC_ID__Req_WifiDeinit)), c6m.ra8_c6_model().*.seen[1]);

    c6m.priv_c6link_test_bringup();
    try std.testing.expectEqual(errCode(c.k_ra8_ok), c.ra8_c6link_wifi_stop(c6m.priv_c6link_test_link()));

    try std.testing.expectEqual(errCode(c.k_ra8_err_null_ptr), c.ra8_c6link_wifi_start(null));
    try std.testing.expectEqual(errCode(c.k_ra8_err_null_ptr), c.ra8_c6link_wifi_stop(null));
    try std.testing.expectEqual(errCode(c.k_ra8_err_null_ptr), c.ra8_c6link_wifi_leave(null));
}

// MC/DC: `(ssid_len == 0) || (ssid_len > 32) || (pass_len > 64)`.
test "c6link credentials reach the co-processor" {
    c6m.priv_c6link_test_bringup();
    var sta = std.mem.zeroes(c.ra8_c6link_sta_cfg_t);
    try std.testing.expectEqual(errCode(c.k_ra8_ok), c.ra8_c6link_sta_cfg_set(&sta, "ra8-bench", "hunter2hunter2"));
    sta.channel = @intCast(c6m.k_c6m_channel);

    const link = &c6m.priv_c6link_test_link()[0];
    @memset(&link.tx, k_junk_octet);
    try std.testing.expectEqual(errCode(c.k_ra8_ok), c.ra8_c6link_wifi_join(link, &sta));
    const model = &c6m.ra8_c6_model()[0];
    try std.testing.expectEqual(@as(u8, 2), model.seen_n);
    try std.testing.expectEqual(@as(u32, @intCast(c.RPC_ID__Req_WifiSetConfig)), model.seen[0]);
    try std.testing.expectEqual(@as(u32, @intCast(c.RPC_ID__Req_WifiConnect)), model.seen[1]);
    try std.testing.expectEqualStrings("ra8-bench", std.mem.sliceTo(@as([*]const u8, @ptrCast(&model.ssid))[0..model.ssid.len], 0));
    try std.testing.expectEqualStrings("hunter2hunter2", std.mem.sliceTo(@as([*]const u8, @ptrCast(&model.pass))[0..model.pass.len], 0));
    try assertTxCleared(link);

    try exerciseJoinRpcFailures(&sta);
    try exerciseJoinGuards(&sta);

    c6m.priv_c6link_test_bringup();
    try std.testing.expectEqual(errCode(c.k_ra8_ok), c.ra8_c6link_wifi_leave(c6m.priv_c6link_test_link()));
    try std.testing.expectEqual(@as(u32, @intCast(c.RPC_ID__Req_WifiDisconnect)), c6m.ra8_c6_model().*.seen[0]);
}

// MC/DC: `(ssid_len == 0) || (ssid_len > k_ra8_c6link_ssid_max)`.
test "c6link station configuration builder" {
    var cfg = std.mem.zeroes(c.ra8_c6link_sta_cfg_t);
    try std.testing.expectEqual(errCode(c.k_ra8_err_null_ptr), c.ra8_c6link_sta_cfg_set(null, "x", null));
    @memset(std.mem.asBytes(&cfg), k_junk_octet);
    try std.testing.expectEqual(errCode(c.k_ra8_err_null_ptr), c.ra8_c6link_sta_cfg_set(&cfg, null, null));
    try std.testing.expect(std.mem.allEqual(u8, std.mem.asBytes(&cfg), 0));

    try std.testing.expectEqual(errCode(c.k_ra8_ok), c.ra8_c6link_sta_cfg_set(&cfg, "ra8-bench", null));
    try std.testing.expectEqual(k_ssid_len, cfg.ssid_len);
    try std.testing.expectEqual(@as(u8, 0), cfg.pass_len);

    try std.testing.expectEqual(errCode(c.k_ra8_err_invalid_size), c.ra8_c6link_sta_cfg_set(&cfg, "", null));

    var too_long: [@as(usize, @intCast(c.k_ra8_c6link_ssid_max)) + 2]u8 = @splat('a');
    too_long[too_long.len - 1] = 0;
    try std.testing.expectEqual(
        errCode(c.k_ra8_err_invalid_size),
        c.ra8_c6link_sta_cfg_set(&cfg, @ptrCast(&too_long), null),
    );

    var long_pass: [@as(usize, @intCast(c.k_ra8_c6link_pass_max)) + 2]u8 = @splat('b');
    long_pass[long_pass.len - 1] = 0;
    try std.testing.expectEqual(
        errCode(c.k_ra8_err_invalid_size),
        c.ra8_c6link_sta_cfg_set(&cfg, "ra8-bench", @ptrCast(&long_pass)),
    );
}

test "c6link station address and AP record" {
    const want = [6]u8{ 9, 8, 7, 6, 5, 4 };

    c6m.priv_c6link_test_bringup();
    var mac = std.mem.zeroes(c.ra8_c6link_mac_t);
    try std.testing.expectEqual(errCode(c.k_ra8_ok), c.ra8_c6link_wifi_mac(c6m.priv_c6link_test_link(), &mac));
    try std.testing.expectEqualSlices(u8, &want, &mac.octet);
    try std.testing.expectEqual(
        errCode(c.k_ra8_err_null_ptr),
        c.ra8_c6link_wifi_mac(c6m.priv_c6link_test_link(), null),
    );
    try std.testing.expectEqual(errCode(c.k_ra8_err_null_ptr), c.ra8_c6link_wifi_mac(null, &mac));

    c6m.priv_c6link_test_bringup();
    c6m.ra8_c6_model().*.fail_req = @intCast(c.RPC_ID__Req_GetMACAddress);
    try std.testing.expectEqual(
        errCode(c.k_ra8_err_protocol_error),
        c.ra8_c6link_wifi_mac(c6m.priv_c6link_test_link(), &mac),
    );

    c6m.priv_c6link_test_bringup();
    var ap = std.mem.zeroes(c.ra8_c6link_ap_info_t);
    try std.testing.expectEqual(errCode(c.k_ra8_ok), c.ra8_c6link_wifi_ap_info(c6m.priv_c6link_test_link(), &ap));
    try std.testing.expectEqualStrings("benc", std.mem.sliceTo(&ap.ssid, 0));
    try std.testing.expectEqual(@as(u8, @intCast(c6m.k_c6m_channel)), ap.channel);
    try std.testing.expectEqual(-@as(i8, @intCast(c6m.k_c6m_rssi_mag)), ap.rssi);
    try std.testing.expectEqualSlices(u8, &want, &ap.bssid.octet);

    c6m.priv_c6link_test_bringup();
    c6m.ra8_c6_model().*.fail_req = @intCast(c.RPC_ID__Req_WifiStaGetApInfo);
    try std.testing.expectEqual(
        errCode(c.k_ra8_err_protocol_error),
        c.ra8_c6link_wifi_ap_info(c6m.priv_c6link_test_link(), &ap),
    );
    try std.testing.expectEqual(errCode(c.k_ra8_err_null_ptr), c.ra8_c6link_wifi_ap_info(null, &ap));
    try std.testing.expectEqual(
        errCode(c.k_ra8_err_null_ptr),
        c.ra8_c6link_wifi_ap_info(c6m.priv_c6link_test_link(), null),
    );
}

// MC/DC: `if ((link == nullptr) || (out == nullptr))`.
test "c6link announcements" {
    c6m.priv_c6link_test_reset();
    var fw = std.mem.zeroes(c.ra8_c6link_fw_version_t);
    try std.testing.expectEqual(
        errCode(c.k_ra8_ok),
        c.ra8_c6link_await_ready(c6m.priv_c6link_test_link(), @intCast(c.k_ra8_c6link_announce_transfers), &fw),
    );
    try std.testing.expect(c6m.ra8_c6_model().*.caps_seen);
    try std.testing.expectEqual(@as(u8, 1), c6m.priv_c6link_test_event_count());
    try std.testing.expectEqual(@as(c.ra8_c6link_event_kind_t, @intCast(c.k_ra8_c6link_event_boot)), c6m.priv_c6link_test_event(0).*.kind);

    c6m.ra8_c6_model_emit_disconnected();
    var stats = std.mem.zeroes(c.ra8_c6link_stats_t);
    try std.testing.expectEqual(errCode(c.k_ra8_ok), c.ra8_c6link_poll(c6m.priv_c6link_test_link(), 4, &stats));
    try std.testing.expectEqual(@as(u8, 2), c6m.priv_c6link_test_event_count());
    const ev1 = &c6m.priv_c6link_test_event(1)[0];
    try std.testing.expectEqual(@as(c.ra8_c6link_event_kind_t, @intCast(c.k_ra8_c6link_event_sta_disconnected)), ev1.kind);
    try std.testing.expectEqual(@as(u16, @intCast(c6m.k_c6m_reason)), ev1.reason);
    try std.testing.expectEqual(-@as(i8, @intCast(c6m.k_c6m_rssi_mag)), ev1.rssi);
    try std.testing.expectEqualStrings("benc", std.mem.sliceTo(@as([*]const u8, @ptrCast(&ev1.ssid))[0..ev1.ssid.len], 0));

    c6m.priv_c6link_test_reset();
    c6m.ra8_c6_model().*.silent_boot = true;
    var quiet = std.mem.zeroes(c.ra8_c6link_fw_version_t);
    try std.testing.expectEqual(
        errCode(c.k_ra8_ok),
        c.ra8_c6link_await_ready(c6m.priv_c6link_test_link(), @intCast(c.k_ra8_c6link_announce_transfers), &quiet),
    );
    try std.testing.expectEqual(@as(u8, 0), c6m.priv_c6link_test_event_count());
    try std.testing.expectEqual(@as(u32, @intCast(c6m.k_c6m_chip_id)), quiet.chip_id);
    try std.testing.expect(c6m.ra8_c6_model().*.caps_seen);

    c6m.priv_c6link_test_reset();
    const polls_per_wait: u16 = @as(u16, @intCast(c.k_ra8_c6link_hs_wait_ms)) /
        @as(u16, @intCast(c.k_ra8_c6link_hs_poll_ms));
    c6m.ra8_c6_model().*.hs_quiet_polls = polls_per_wait * @as(u16, @intCast(c.k_ra8_c6link_hs_giveup));
    var busy = std.mem.zeroes(c.ra8_c6link_fw_version_t);
    try std.testing.expectEqual(
        errCode(c.k_ra8_ok),
        c.ra8_c6link_await_ready(c6m.priv_c6link_test_link(), @intCast(c.k_ra8_c6link_announce_transfers), &busy),
    );
    try std.testing.expectEqual(@as(u16, 0), c6m.ra8_c6_model().*.hs_quiet_polls);
    try std.testing.expectEqual(@as(u32, @intCast(c6m.k_c6m_chip_id)), busy.chip_id);
    try std.testing.expect(c6m.ra8_c6_model().*.caps_len != 0);
    try std.testing.expect(c6m.ra8_c6_model().*.caps_seen);

    c6m.priv_c6link_test_reset();
    c6m.ra8_c6_model().*.handshake = false;
    var absent = std.mem.zeroes(c.ra8_c6link_fw_version_t);
    try std.testing.expectEqual(
        errCode(c.k_ra8_err_hw_timeout),
        c.ra8_c6link_await_ready(c6m.priv_c6link_test_link(), @intCast(c.k_ra8_c6link_announce_transfers), &absent),
    );
    try std.testing.expect(!c6m.ra8_c6_model().*.caps_seen);

    c6m.priv_c6link_test_reset();
    try std.testing.expectEqual(errCode(c.k_ra8_err_null_ptr), c.ra8_c6link_await_ready(null, 2, &quiet));
    try std.testing.expectEqual(
        errCode(c.k_ra8_err_null_ptr),
        c.ra8_c6link_await_ready(c6m.priv_c6link_test_link(), 2, null),
    );
    try std.testing.expectEqual(
        errCode(c.k_ra8_err_invalid_arg),
        c.ra8_c6link_await_ready(c6m.priv_c6link_test_link(), 0, &quiet),
    );
    try std.testing.expectEqual(errCode(c.k_ra8_ok), c.ra8_c6link_close(c6m.priv_c6link_test_link()));
    try std.testing.expectEqual(
        errCode(c.k_ra8_err_not_initialized),
        c.ra8_c6link_await_ready(c6m.priv_c6link_test_link(), 2, &quiet),
    );
}

test "c6link association announcements" {
    const want_bssid = [6]u8{ 2, 3, 4, 5, 6, 7 };

    c6m.priv_c6link_test_reset();
    c6m.ra8_c6_model_emit_connected();
    c6m.ra8_c6_model_emit_wifi_event();
    var stats = std.mem.zeroes(c.ra8_c6link_stats_t);
    try std.testing.expectEqual(errCode(c.k_ra8_ok), c.ra8_c6link_poll(c6m.priv_c6link_test_link(), 4, &stats));
    try std.testing.expectEqual(@as(u8, 2), c6m.priv_c6link_test_event_count());
    try std.testing.expectEqual(@as(u32, 2), stats.events);

    const ev0 = &c6m.priv_c6link_test_event(0)[0];
    try std.testing.expectEqual(@as(c.ra8_c6link_event_kind_t, @intCast(c.k_ra8_c6link_event_sta_connected)), ev0.kind);
    try std.testing.expectEqualStrings("benc", std.mem.sliceTo(@as([*]const u8, @ptrCast(&ev0.ssid))[0..ev0.ssid.len], 0));
    try std.testing.expectEqual(@as(u8, @intCast(c6m.k_c6m_channel)), ev0.channel);
    try std.testing.expectEqualSlices(u8, &want_bssid, &ev0.bssid.octet);

    const ev1 = &c6m.priv_c6link_test_event(1)[0];
    try std.testing.expectEqual(@as(c.ra8_c6link_event_kind_t, @intCast(c.k_ra8_c6link_event_wifi)), ev1.kind);
    try std.testing.expectEqual(@as(i32, @intCast(c6m.k_c6m_wifi_ev)), ev1.wifi_event_id);
    try std.testing.expectEqual(@as(u8, 0), ev1.ssid_len);
}

test "c6link pinned BSSID and unknown bare request" {
    c6m.priv_c6link_test_bringup();
    var sta = std.mem.zeroes(c.ra8_c6link_sta_cfg_t);
    try std.testing.expectEqual(errCode(c.k_ra8_ok), c.ra8_c6link_sta_cfg_set(&sta, "ra8-bench", "hunter2hunter2"));
    sta.bssid_set = true;
    sta.bssid.octet[0] = k_pin_first;
    sta.bssid.octet[k_pin_last_i] = k_pin_last;
    try std.testing.expectEqual(errCode(c.k_ra8_ok), c.ra8_c6link_wifi_join(c6m.priv_c6link_test_link(), &sta));
    try std.testing.expectEqual(@as(u32, @intCast(c.RPC_ID__Req_WifiSetConfig)), c6m.ra8_c6_model().*.seen[0]);

    try std.testing.expectEqual(
        errCode(c.k_ra8_err_not_supported),
        c.priv_c6link_bare_req(c6m.priv_c6link_test_link(), @intCast(c.RPC_ID__Req_WifiInit)),
    );
    try std.testing.expectEqual(errCode(c.k_ra8_err_null_ptr), c.priv_c6link_bare_req(null, 0));
}

test "c6link Wi-Fi scan roundtrip via C6 model" {
    const want_bssid0 = [6]u8{ 9, 8, 7, 6, 5, 4 };
    const want_bssid1 = [6]u8{ 3, 4, 5, 6, 7, 8 };
    var aps: [4]c.ra8_c6link_ap_info_t = @splat(std.mem.zeroes(c.ra8_c6link_ap_info_t));
    var found: u16 = 99;

    c6m.priv_c6link_test_bringup();
    try std.testing.expectEqual(errCode(c.k_ra8_err_null_ptr), c.ra8_c6link_wifi_scan(null, &aps, 4, &found));
    try std.testing.expectEqual(
        errCode(c.k_ra8_err_null_ptr),
        c.ra8_c6link_wifi_scan(c6m.priv_c6link_test_link(), null, 4, &found),
    );
    try std.testing.expectEqual(
        errCode(c.k_ra8_err_null_ptr),
        c.ra8_c6link_wifi_scan(c6m.priv_c6link_test_link(), &aps, 4, null),
    );
    try std.testing.expectEqual(
        errCode(c.k_ra8_err_invalid_arg),
        c.ra8_c6link_wifi_scan(c6m.priv_c6link_test_link(), &aps, 0, &found),
    );

    try std.testing.expectEqual(
        errCode(c.k_ra8_ok),
        c.ra8_c6link_wifi_scan(c6m.priv_c6link_test_link(), &aps, 4, &found),
    );
    try std.testing.expectEqual(@as(u16, @intCast(c6m.k_c6m_scan_count)), found);
    const model = &c6m.ra8_c6_model()[0];
    try std.testing.expectEqual(@as(u8, 3), model.seen_n);
    try std.testing.expectEqual(@as(u32, @intCast(c.RPC_ID__Req_WifiScanStart)), model.seen[0]);
    try std.testing.expectEqual(@as(u32, @intCast(c.RPC_ID__Req_WifiScanGetApNum)), model.seen[1]);
    try std.testing.expectEqual(@as(u32, @intCast(c.RPC_ID__Req_WifiScanGetApRecords)), model.seen[2]);
    try std.testing.expectEqualStrings("benc", std.mem.sliceTo(&aps[0].ssid, 0));
    try std.testing.expectEqual(@as(u8, @intCast(c6m.k_c6m_channel)), aps[0].channel);
    try std.testing.expectEqual(-@as(i8, @intCast(c6m.k_c6m_rssi_mag)), aps[0].rssi);
    try std.testing.expectEqual(@as(i32, @intCast(c6m.k_c6m_scan_wpa2)), aps[0].authmode);
    try std.testing.expectEqualSlices(u8, &want_bssid0, &aps[0].bssid.octet);
    try std.testing.expectEqualStrings("ra8b", std.mem.sliceTo(&aps[1].ssid, 0));
    try std.testing.expectEqual(@as(u8, @intCast(c6m.k_c6m_scan_alt_ch)), aps[1].channel);
    try std.testing.expectEqual(-@as(i8, @intCast(c6m.k_c6m_scan_alt_rssi)), aps[1].rssi);
    try std.testing.expectEqual(@as(i32, 0), aps[1].authmode);
    try std.testing.expectEqualSlices(u8, &want_bssid1, &aps[1].bssid.octet);
}

test "c6link Wi-Fi scan truncation empty and error paths" {
    var aps: [4]c.ra8_c6link_ap_info_t = @splat(std.mem.zeroes(c.ra8_c6link_ap_info_t));
    var found: u16 = 99;

    c6m.priv_c6link_test_bringup();
    @memset(std.mem.sliceAsBytes(&aps), k_junk_octet);
    try std.testing.expectEqual(
        errCode(c.k_ra8_ok),
        c.ra8_c6link_wifi_scan(c6m.priv_c6link_test_link(), &aps, 1, &found),
    );
    try std.testing.expectEqual(@as(u16, 1), found);
    try std.testing.expectEqualStrings("benc", std.mem.sliceTo(&aps[0].ssid, 0));
    try std.testing.expectEqual(k_junk_octet, aps[1].ssid[0]);

    c6m.priv_c6link_test_bringup();
    c6m.ra8_c6_model().*.scan_empty = true;
    try std.testing.expectEqual(
        errCode(c.k_ra8_ok),
        c.ra8_c6link_wifi_scan(c6m.priv_c6link_test_link(), &aps, 4, &found),
    );
    try std.testing.expectEqual(@as(u16, 0), found);
    try std.testing.expectEqual(@as(u8, 2), c6m.ra8_c6_model().*.seen_n);

    c6m.priv_c6link_test_bringup();
    c6m.ra8_c6_model().*.fail_req = @intCast(c.RPC_ID__Req_WifiScanGetApRecords);
    try std.testing.expectEqual(
        errCode(c.k_ra8_err_protocol_error),
        c.ra8_c6link_wifi_scan(c6m.priv_c6link_test_link(), &aps, 4, &found),
    );
    try std.testing.expectEqual(@as(u16, 0), found);
    try std.testing.expectEqual(@as(u8, 0), aps[0].ssid[0]);

    c6m.priv_c6link_test_bringup();
    c6m.ra8_c6_model().*.silent_scan = true;
    try std.testing.expectEqual(
        errCode(c.k_ra8_err_timeout),
        c.ra8_c6link_wifi_scan(c6m.priv_c6link_test_link(), &aps, 4, &found),
    );
    try std.testing.expectEqual(@as(u16, 0), found);
    try std.testing.expectEqual(@as(u8, 0), aps[0].ssid[0]);
}
