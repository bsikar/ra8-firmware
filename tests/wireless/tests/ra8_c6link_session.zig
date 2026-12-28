// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Session, Wi-Fi, and event facade tests against the C6 model.

const std = @import("std");
const fw_core = @import("fw_core");
const ra8_c6proto = @import("ra8_c6proto");
const fw_c6link = @import("fw_c6link");
const c6_model = @import("ra8_c6_model");
const c6link_model = @import("ra8_c6link_model");
const fw_err = fw_core.err;

const test_ssid_len: u8 = 9;
const junk_octet: u8 = 0xFF;
const pin_first: u8 = 0xDE;
const pin_last: u8 = 0xAD;
const pin_last_i: usize = 5;
const caps_tlv_bytes: u8 = 15;
const throttle_high: u8 = 80;
const throttle_low: u8 = 60;

fn errCode(val: anytype) fw_err.Err {
    return @intCast(val);
}

fn assertTxCleared(link: ?*const fw_c6link.Link) !void {
    try std.testing.expect(std.mem.allEqual(u8, &link.?.*.tx, 0));
}

fn exerciseJoinRpcFailures(sta: *const fw_c6link.rpc_types.StaCfg) !void {
    c6link_model.bringup();
    var link = c6link_model.link();
    c6_model.ra8_c6_model().*.fail_req = @intCast(@as(i32, @intCast(@backingInt(ra8_c6proto.RpcId.req_wifi_set_config))));
    @memset(&link.tx, junk_octet);
    try std.testing.expectEqual(errCode(fw_err.protocol_error), fw_c6link.abi.fw_c6link_wifi_join(link, sta));
    try assertTxCleared(link);

    c6link_model.bringup();
    link = c6link_model.link();
    c6_model.ra8_c6_model().*.fail_transfer = true;
    @memset(&link.tx, junk_octet);
    try std.testing.expectEqual(errCode(fw_err.spi_error), fw_c6link.abi.fw_c6link_wifi_join(link, sta));
    try assertTxCleared(link);

    c6link_model.bringup();
    link = c6link_model.link();
    c6_model.ra8_c6_model().*.mute = true;
    @memset(&link.tx, junk_octet);
    try std.testing.expectEqual(errCode(fw_err.timeout), fw_c6link.abi.fw_c6link_wifi_join(link, sta));
    try assertTxCleared(link);
}

fn exerciseJoinGuards(sta: *const fw_c6link.rpc_types.StaCfg) !void {
    const link = c6link_model.link();
    var bad = sta.*;
    bad.ssid_len = 0;
    try std.testing.expectEqual(errCode(fw_err.invalid_size), fw_c6link.abi.fw_c6link_wifi_join(link, &bad));

    bad = sta.*;
    bad.ssid_len = @as(u8, @intCast(@as(u16, 32))) + 1;
    try std.testing.expectEqual(errCode(fw_err.invalid_size), fw_c6link.abi.fw_c6link_wifi_join(link, &bad));

    bad = sta.*;
    bad.pass_len = @as(u8, @intCast(@as(u8, 64))) + 1;
    try std.testing.expectEqual(errCode(fw_err.invalid_size), fw_c6link.abi.fw_c6link_wifi_join(link, &bad));

    try std.testing.expectEqual(errCode(fw_err.null_ptr), fw_c6link.abi.fw_c6link_wifi_join(link, null));
    try std.testing.expectEqual(errCode(fw_err.null_ptr), fw_c6link.abi.fw_c6link_wifi_join(null, sta));
}

// MC/DC: `(transfer == nullptr) || (handshake_active == nullptr) || (delay_ms == nullptr) || (arena == nullptr)`.
test "c6link open validation" {
    c6_model.ra8_c6_model_reset();
    var link: fw_c6link.Link = .{};
    var cfg: fw_c6link.Cfg = .{};
    c6link_model.cfg(&cfg);
    try std.testing.expectEqual(errCode(fw_err.null_ptr), fw_c6link.abi.fw_c6link_open(null, &cfg));
    try std.testing.expectEqual(errCode(fw_err.null_ptr), fw_c6link.abi.fw_c6link_open(&link, null));

    var broken = cfg;
    broken.transport.transfer = null;
    try std.testing.expectEqual(errCode(fw_err.null_ptr), fw_c6link.abi.fw_c6link_open(&link, &broken));

    broken = cfg;
    broken.transport.handshake_active = null;
    try std.testing.expectEqual(errCode(fw_err.null_ptr), fw_c6link.abi.fw_c6link_open(&link, &broken));

    broken = cfg;
    broken.transport.delay_ms = null;
    try std.testing.expectEqual(errCode(fw_err.null_ptr), fw_c6link.abi.fw_c6link_open(&link, &broken));

    broken = cfg;
    broken.arena = null;
    try std.testing.expectEqual(errCode(fw_err.null_ptr), fw_c6link.abi.fw_c6link_open(&link, &broken));

    broken = cfg;
    broken.arena_bytes = @as(u32, @intCast(fw_c6link.types.ra8_c6link_arena_min)) - 1;
    try std.testing.expectEqual(errCode(fw_err.invalid_size), fw_c6link.abi.fw_c6link_open(&link, &broken));

    try std.testing.expect(!fw_c6link.abi.fw_c6link_is_open(&link));
    try std.testing.expect(!fw_c6link.abi.fw_c6link_is_open(null));
    try std.testing.expectEqual(errCode(fw_err.ok), fw_c6link.abi.fw_c6link_open(&link, &cfg));
    try std.testing.expect(fw_c6link.abi.fw_c6link_is_open(&link));
    try std.testing.expectEqual(errCode(fw_err.invalid_state), fw_c6link.abi.fw_c6link_open(&link, &cfg));
    try std.testing.expectEqual(errCode(fw_err.ok), fw_c6link.abi.fw_c6link_close(&link));
    try std.testing.expectEqual(errCode(fw_err.not_initialized), fw_c6link.abi.fw_c6link_close(&link));
    try std.testing.expectEqual(errCode(fw_err.null_ptr), fw_c6link.abi.fw_c6link_close(null));
}

test "c6link host announcement" {
    c6link_model.reset();
    c6_model.ra8_c6_model().*.silent_boot = true;
    var fw: fw_c6link.FwVersion = .{};
    try std.testing.expectEqual(
        errCode(fw_err.timeout),
        fw_c6link.abi.fw_c6link_fw_version(c6link_model.link(), &fw),
    );

    c6link_model.bringup();
    try std.testing.expectEqual(
        errCode(fw_err.ok),
        fw_c6link.abi.fw_c6link_fw_version(c6link_model.link(), &fw),
    );
    try std.testing.expectEqual(@as(u32, @intCast(c6_model.c6m_fw_major)), fw.major);

    const c6 = c6_model.ra8_c6_model();
    try std.testing.expectEqual(@as(u16, @intCast(c6_model.c6m_caps_bytes)), c6.caps_len);
    try std.testing.expectEqual(@as(u8, @intCast(ra8_c6proto.PrivInit.event_init)), c6.caps[0]);
    try std.testing.expectEqual(caps_tlv_bytes, c6.caps[1]);
    try std.testing.expectEqual(@as(u8, @intCast(@as(u32, @backingInt(ra8_c6proto.PrivInit.Tag.host_capabilities)))), c6.caps[2]);
    try std.testing.expectEqual(@as(u8, 1), c6.caps[3]);
    try std.testing.expectEqual(@as(u8, 0), c6.caps[4]);
    try std.testing.expectEqual(@as(u8, @intCast(@as(u32, @backingInt(ra8_c6proto.PrivInit.Tag.chip_id)))), c6.caps[5]);
    try std.testing.expectEqual(@as(u8, @intCast(c6_model.c6m_chip_id)), c6.caps[7]);
    try std.testing.expectEqual(@as(u8, @intCast(@as(u32, @backingInt(ra8_c6proto.PrivInit.Tag.test_raw_tp)))), c6.caps[8]);
    try std.testing.expectEqual(@as(u8, @intCast(@as(u32, @backingInt(ra8_c6proto.PrivInit.Tag.throttle_high)))), c6.caps[11]);
    try std.testing.expectEqual(throttle_high, c6.caps[13]);
    try std.testing.expectEqual(@as(u8, @intCast(@as(u32, @backingInt(ra8_c6proto.PrivInit.Tag.throttle_low)))), c6.caps[14]);
    try std.testing.expectEqual(throttle_low, c6.caps[16]);
}

test "c6link identity round trip" {
    c6link_model.bringup();
    var fw: fw_c6link.FwVersion = .{};
    try std.testing.expectEqual(
        errCode(fw_err.ok),
        fw_c6link.abi.fw_c6link_fw_version(c6link_model.link(), &fw),
    );
    try std.testing.expectEqual(@as(u32, @intCast(c6_model.c6m_fw_major)), fw.major);
    try std.testing.expectEqual(@as(u32, @intCast(c6_model.c6m_fw_minor)), fw.minor);
    try std.testing.expectEqual(@as(u32, @intCast(c6_model.c6m_fw_patch)), fw.patch);
    try std.testing.expectEqual(@as(u32, @intCast(c6_model.c6m_chip_id)), fw.chip_id);
    try std.testing.expectEqualStrings("esp32c6", std.mem.sliceTo(&fw.target, 0));
    try std.testing.expectEqual(@as(u8, 1), c6_model.ra8_c6_model().*.seen_n);
    try std.testing.expectEqual(
        @as(u32, @intCast(@as(i32, @intCast(@backingInt(ra8_c6proto.RpcId.req_get_coprocessor_fw_version))))),
        c6_model.ra8_c6_model().*.seen[0],
    );

    try std.testing.expectEqual(errCode(fw_err.null_ptr), fw_c6link.abi.fw_c6link_fw_version(null, &fw));
    try std.testing.expectEqual(
        errCode(fw_err.null_ptr),
        fw_c6link.abi.fw_c6link_fw_version(c6link_model.link(), null),
    );
    try std.testing.expectEqual(errCode(fw_err.ok), fw_c6link.abi.fw_c6link_close(c6link_model.link()));
    try std.testing.expectEqual(
        errCode(fw_err.not_initialized),
        fw_c6link.abi.fw_c6link_fw_version(c6link_model.link(), &fw),
    );
}

// MC/DC: `!armed || (msg->uid != wait.uid) || (msg->msg_id != wait.resp_id)`.
test "c6link answer correlation" {
    var fw: fw_c6link.FwVersion = .{};

    c6link_model.bringup();
    c6_model.ra8_c6_model().*.wrong_uid = true;
    try std.testing.expectEqual(
        errCode(fw_err.timeout),
        fw_c6link.abi.fw_c6link_fw_version(c6link_model.link(), &fw),
    );

    c6link_model.bringup();
    c6_model.ra8_c6_model().*.wrong_id = true;
    try std.testing.expectEqual(
        errCode(fw_err.timeout),
        fw_c6link.abi.fw_c6link_fw_version(c6link_model.link(), &fw),
    );

    c6link_model.bringup();
    c6_model.ra8_c6_model().*.mute = true;
    try std.testing.expectEqual(
        errCode(fw_err.timeout),
        fw_c6link.abi.fw_c6link_fw_version(c6link_model.link(), &fw),
    );

    c6link_model.bringup();
    c6_model.ra8_c6_model_emit_stray();
    var stats: fw_c6link.Stats = .{};
    try std.testing.expectEqual(errCode(fw_err.ok), fw_c6link.abi.fw_c6link_poll(c6link_model.link(), 2, &stats));
    try std.testing.expectEqual(@as(u32, 1), stats.rpc_in);
    try std.testing.expectEqual(@as(u32, 0), stats.events);
}

test "c6link station start sequence" {
    c6link_model.bringup();
    try std.testing.expectEqual(errCode(fw_err.ok), fw_c6link.abi.fw_c6link_wifi_start(c6link_model.link()));
    const model = c6_model.ra8_c6_model();
    try std.testing.expectEqual(@as(u8, 3), model.seen_n);
    try std.testing.expectEqual(@as(u32, @intCast(@as(i32, @intCast(@backingInt(ra8_c6proto.RpcId.req_wifi_init))))), model.seen[0]);
    try std.testing.expectEqual(@as(u32, @intCast(@as(i32, @intCast(@backingInt(ra8_c6proto.RpcId.req_set_wifi_mode))))), model.seen[1]);
    try std.testing.expectEqual(@as(u32, @intCast(@as(i32, @intCast(@backingInt(ra8_c6proto.RpcId.req_wifi_start))))), model.seen[2]);

    c6link_model.bringup();
    c6_model.ra8_c6_model().*.fail_req = @intCast(@as(i32, @intCast(@backingInt(ra8_c6proto.RpcId.req_set_wifi_mode))));
    try std.testing.expectEqual(
        errCode(fw_err.protocol_error),
        fw_c6link.abi.fw_c6link_wifi_start(c6link_model.link()),
    );
    try std.testing.expectEqual(@as(u8, 2), c6_model.ra8_c6_model().*.seen_n);

    var fault: fw_c6link.Fault = .{};
    try std.testing.expectEqual(errCode(fw_err.ok), fw_c6link.abi.fw_c6link_last_fault(c6link_model.link(), &fault));
    try std.testing.expectEqual(@as(u32, @intCast(@as(i32, @intCast(@backingInt(ra8_c6proto.RpcId.req_set_wifi_mode))))), fault.rpc_id);
    try std.testing.expectEqual(@as(i32, @intCast(c6_model.c6m_esp_fail)), fault.resp);
    try std.testing.expectEqual(errCode(fw_err.null_ptr), fw_c6link.abi.fw_c6link_last_fault(c6link_model.link(), null));

    c6link_model.bringup();
    c6_model.ra8_c6_model().*.fail_req = @intCast(@as(i32, @intCast(@backingInt(ra8_c6proto.RpcId.req_wifi_stop))));
    try std.testing.expectEqual(
        errCode(fw_err.protocol_error),
        fw_c6link.abi.fw_c6link_wifi_stop(c6link_model.link()),
    );
    try std.testing.expectEqual(@as(u8, 2), c6_model.ra8_c6_model().*.seen_n);
    try std.testing.expectEqual(@as(u32, @intCast(@as(i32, @intCast(@backingInt(ra8_c6proto.RpcId.req_wifi_deinit))))), c6_model.ra8_c6_model().*.seen[1]);

    c6link_model.bringup();
    try std.testing.expectEqual(errCode(fw_err.ok), fw_c6link.abi.fw_c6link_wifi_stop(c6link_model.link()));

    try std.testing.expectEqual(errCode(fw_err.null_ptr), fw_c6link.abi.fw_c6link_wifi_start(null));
    try std.testing.expectEqual(errCode(fw_err.null_ptr), fw_c6link.abi.fw_c6link_wifi_stop(null));
    try std.testing.expectEqual(errCode(fw_err.null_ptr), fw_c6link.abi.fw_c6link_wifi_leave(null));
}

// MC/DC: `(ssid_len == 0) || (ssid_len > 32) || (pass_len > 64)`.
test "c6link credentials reach the co-processor" {
    c6link_model.bringup();
    var sta: fw_c6link.rpc_types.StaCfg = .{};
    try std.testing.expectEqual(errCode(fw_err.ok), fw_c6link.abi.fw_c6link_sta_cfg_set(&sta, "ra8-bench", "hunter2hunter2"));
    sta.channel = @intCast(c6_model.c6m_channel);

    const link = c6link_model.link();
    @memset(&link.tx, junk_octet);
    try std.testing.expectEqual(errCode(fw_err.ok), fw_c6link.abi.fw_c6link_wifi_join(link, &sta));
    const model = c6_model.ra8_c6_model();
    try std.testing.expectEqual(@as(u8, 2), model.seen_n);
    try std.testing.expectEqual(@as(u32, @intCast(@as(i32, @intCast(@backingInt(ra8_c6proto.RpcId.req_wifi_set_config))))), model.seen[0]);
    try std.testing.expectEqual(@as(u32, @intCast(@as(i32, @intCast(@backingInt(ra8_c6proto.RpcId.req_wifi_connect))))), model.seen[1]);
    try std.testing.expectEqualStrings("ra8-bench", std.mem.sliceTo(@as([*]const u8, @ptrCast(&model.ssid))[0..model.ssid.len], 0));
    try std.testing.expectEqualStrings("hunter2hunter2", std.mem.sliceTo(@as([*]const u8, @ptrCast(&model.pass))[0..model.pass.len], 0));
    try assertTxCleared(link);

    try exerciseJoinRpcFailures(&sta);
    try exerciseJoinGuards(&sta);

    c6link_model.bringup();
    try std.testing.expectEqual(errCode(fw_err.ok), fw_c6link.abi.fw_c6link_wifi_leave(c6link_model.link()));
    try std.testing.expectEqual(@as(u32, @intCast(@as(i32, @intCast(@backingInt(ra8_c6proto.RpcId.req_wifi_disconnect))))), c6_model.ra8_c6_model().*.seen[0]);
}

// MC/DC: `(ssid_len == 0) || (ssid_len > k_ra8_c6link_ssid_max)`.
test "c6link station configuration builder" {
    var cfg: fw_c6link.rpc_types.StaCfg = .{};
    try std.testing.expectEqual(errCode(fw_err.null_ptr), fw_c6link.abi.fw_c6link_sta_cfg_set(null, "x", null));
    @memset(std.mem.asBytes(&cfg), junk_octet);
    try std.testing.expectEqual(errCode(fw_err.null_ptr), fw_c6link.abi.fw_c6link_sta_cfg_set(&cfg, null, null));
    try std.testing.expect(std.mem.allEqual(u8, std.mem.asBytes(&cfg), 0));

    try std.testing.expectEqual(errCode(fw_err.ok), fw_c6link.abi.fw_c6link_sta_cfg_set(&cfg, "ra8-bench", null));
    try std.testing.expectEqual(test_ssid_len, cfg.ssid_len);
    try std.testing.expectEqual(@as(u8, 0), cfg.pass_len);

    try std.testing.expectEqual(errCode(fw_err.invalid_size), fw_c6link.abi.fw_c6link_sta_cfg_set(&cfg, "", null));

    var too_long: [@as(usize, @intCast(@as(u16, 32))) + 2]u8 = @splat('a');
    too_long[too_long.len - 1] = 0;
    try std.testing.expectEqual(
        errCode(fw_err.invalid_size),
        fw_c6link.abi.fw_c6link_sta_cfg_set(&cfg, @ptrCast(&too_long), null),
    );

    var long_pass: [@as(usize, @intCast(@as(u8, 64))) + 2]u8 = @splat('b');
    long_pass[long_pass.len - 1] = 0;
    try std.testing.expectEqual(
        errCode(fw_err.invalid_size),
        fw_c6link.abi.fw_c6link_sta_cfg_set(&cfg, "ra8-bench", @ptrCast(&long_pass)),
    );
}

test "c6link station address and AP record" {
    const want = [6]u8{ 9, 8, 7, 6, 5, 4 };

    c6link_model.bringup();
    var mac: fw_c6link.Mac = .{};
    try std.testing.expectEqual(errCode(fw_err.ok), fw_c6link.abi.fw_c6link_wifi_mac(c6link_model.link(), &mac));
    try std.testing.expectEqualSlices(u8, &want, &mac.octet);
    try std.testing.expectEqual(
        errCode(fw_err.null_ptr),
        fw_c6link.abi.fw_c6link_wifi_mac(c6link_model.link(), null),
    );
    try std.testing.expectEqual(errCode(fw_err.null_ptr), fw_c6link.abi.fw_c6link_wifi_mac(null, &mac));

    c6link_model.bringup();
    c6_model.ra8_c6_model().*.fail_req = @intCast(@as(i32, @intCast(@backingInt(ra8_c6proto.RpcId.req_get_mac_address))));
    try std.testing.expectEqual(
        errCode(fw_err.protocol_error),
        fw_c6link.abi.fw_c6link_wifi_mac(c6link_model.link(), &mac),
    );

    c6link_model.bringup();
    var ap: fw_c6link.rpc_types.ApInfo = .{};
    try std.testing.expectEqual(errCode(fw_err.ok), fw_c6link.abi.fw_c6link_wifi_ap_info(c6link_model.link(), &ap));
    try std.testing.expectEqualStrings("benc", std.mem.sliceTo(&ap.ssid, 0));
    try std.testing.expectEqual(@as(u8, @intCast(c6_model.c6m_channel)), ap.channel);
    try std.testing.expectEqual(-@as(i8, @intCast(c6_model.c6m_rssi_mag)), ap.rssi);
    try std.testing.expectEqualSlices(u8, &want, &ap.bssid.octet);

    c6link_model.bringup();
    c6_model.ra8_c6_model().*.fail_req = @intCast(@as(i32, @intCast(@backingInt(ra8_c6proto.RpcId.req_wifi_sta_get_ap_info))));
    try std.testing.expectEqual(
        errCode(fw_err.protocol_error),
        fw_c6link.abi.fw_c6link_wifi_ap_info(c6link_model.link(), &ap),
    );
    try std.testing.expectEqual(errCode(fw_err.null_ptr), fw_c6link.abi.fw_c6link_wifi_ap_info(null, &ap));
    try std.testing.expectEqual(
        errCode(fw_err.null_ptr),
        fw_c6link.abi.fw_c6link_wifi_ap_info(c6link_model.link(), null),
    );
}

// MC/DC: `if ((link == nullptr) || (out == nullptr))`.
test "c6link announcements" {
    c6link_model.reset();
    var fw: fw_c6link.FwVersion = .{};
    try std.testing.expectEqual(
        errCode(fw_err.ok),
        fw_c6link.abi.fw_c6link_await_ready(c6link_model.link(), @intCast(@as(u16, 8)), &fw),
    );
    try std.testing.expect(c6_model.ra8_c6_model().*.caps_seen);
    try std.testing.expectEqual(@as(u8, 1), c6link_model.eventCount());
    try std.testing.expectEqual(@as(fw_c6link.types.EventKind, @intCast(fw_c6link.types.ra8_c6link_event_boot)), c6link_model.event(0).?.kind);

    c6_model.ra8_c6_model_emit_disconnected();
    var stats: fw_c6link.Stats = .{};
    try std.testing.expectEqual(errCode(fw_err.ok), fw_c6link.abi.fw_c6link_poll(c6link_model.link(), 4, &stats));
    try std.testing.expectEqual(@as(u8, 2), c6link_model.eventCount());
    const ev1 = c6link_model.event(1).?;
    try std.testing.expectEqual(@as(fw_c6link.types.EventKind, @intCast(fw_c6link.types.ra8_c6link_event_sta_disconnected)), ev1.kind);
    try std.testing.expectEqual(@as(u16, @intCast(c6_model.c6m_reason)), ev1.reason);
    try std.testing.expectEqual(-@as(i8, @intCast(c6_model.c6m_rssi_mag)), ev1.rssi);
    try std.testing.expectEqualStrings("benc", std.mem.sliceTo(@as([*]const u8, @ptrCast(&ev1.ssid))[0..ev1.ssid.len], 0));

    c6link_model.reset();
    c6_model.ra8_c6_model().*.silent_boot = true;
    var quiet: fw_c6link.FwVersion = .{};
    try std.testing.expectEqual(
        errCode(fw_err.ok),
        fw_c6link.abi.fw_c6link_await_ready(c6link_model.link(), @intCast(@as(u16, 8)), &quiet),
    );
    try std.testing.expectEqual(@as(u8, 0), c6link_model.eventCount());
    try std.testing.expectEqual(@as(u32, @intCast(c6_model.c6m_chip_id)), quiet.chip_id);
    try std.testing.expect(c6_model.ra8_c6_model().*.caps_seen);

    c6link_model.reset();
    const polls_per_wait: u16 = @as(u16, @intCast(fw_c6link.types.ra8_c6link_hs_wait_ms)) /
        @as(u16, @intCast(fw_c6link.types.ra8_c6link_hs_poll_ms));
    c6_model.ra8_c6_model().*.hs_quiet_polls = polls_per_wait * @as(u16, @intCast(fw_c6link.types.ra8_c6link_hs_giveup));
    var busy: fw_c6link.FwVersion = .{};
    try std.testing.expectEqual(
        errCode(fw_err.ok),
        fw_c6link.abi.fw_c6link_await_ready(c6link_model.link(), @intCast(@as(u16, 8)), &busy),
    );
    try std.testing.expectEqual(@as(u16, 0), c6_model.ra8_c6_model().*.hs_quiet_polls);
    try std.testing.expectEqual(@as(u32, @intCast(c6_model.c6m_chip_id)), busy.chip_id);
    try std.testing.expect(c6_model.ra8_c6_model().*.caps_len != 0);
    try std.testing.expect(c6_model.ra8_c6_model().*.caps_seen);

    c6link_model.reset();
    c6_model.ra8_c6_model().*.handshake = false;
    var absent: fw_c6link.FwVersion = .{};
    try std.testing.expectEqual(
        errCode(fw_err.hw_timeout),
        fw_c6link.abi.fw_c6link_await_ready(c6link_model.link(), @intCast(@as(u16, 8)), &absent),
    );
    try std.testing.expect(!c6_model.ra8_c6_model().*.caps_seen);

    c6link_model.reset();
    try std.testing.expectEqual(errCode(fw_err.null_ptr), fw_c6link.abi.fw_c6link_await_ready(null, 2, &quiet));
    try std.testing.expectEqual(
        errCode(fw_err.null_ptr),
        fw_c6link.abi.fw_c6link_await_ready(c6link_model.link(), 2, null),
    );
    try std.testing.expectEqual(
        errCode(fw_err.invalid_arg),
        fw_c6link.abi.fw_c6link_await_ready(c6link_model.link(), 0, &quiet),
    );
    try std.testing.expectEqual(errCode(fw_err.ok), fw_c6link.abi.fw_c6link_close(c6link_model.link()));
    try std.testing.expectEqual(
        errCode(fw_err.not_initialized),
        fw_c6link.abi.fw_c6link_await_ready(c6link_model.link(), 2, &quiet),
    );
}

test "c6link association announcements" {
    const want_bssid = [6]u8{ 2, 3, 4, 5, 6, 7 };

    c6link_model.reset();
    c6_model.ra8_c6_model_emit_connected();
    c6_model.ra8_c6_model_emit_wifi_event();
    var stats: fw_c6link.Stats = .{};
    try std.testing.expectEqual(errCode(fw_err.ok), fw_c6link.abi.fw_c6link_poll(c6link_model.link(), 4, &stats));
    try std.testing.expectEqual(@as(u8, 2), c6link_model.eventCount());
    try std.testing.expectEqual(@as(u32, 2), stats.events);

    const ev0 = c6link_model.event(0).?;
    try std.testing.expectEqual(@as(fw_c6link.types.EventKind, @intCast(fw_c6link.types.ra8_c6link_event_sta_connected)), ev0.kind);
    try std.testing.expectEqualStrings("benc", std.mem.sliceTo(@as([*]const u8, @ptrCast(&ev0.ssid))[0..ev0.ssid.len], 0));
    try std.testing.expectEqual(@as(u8, @intCast(c6_model.c6m_channel)), ev0.channel);
    try std.testing.expectEqualSlices(u8, &want_bssid, &ev0.bssid.octet);

    const ev1 = c6link_model.event(1).?;
    try std.testing.expectEqual(@as(fw_c6link.types.EventKind, @intCast(fw_c6link.types.ra8_c6link_event_wifi)), ev1.kind);
    try std.testing.expectEqual(@as(i32, @intCast(c6_model.c6m_wifi_ev)), ev1.wifi_event_id);
    try std.testing.expectEqual(@as(u8, 0), ev1.ssid_len);
}

test "c6link pinned BSSID and unknown bare request" {
    c6link_model.bringup();
    var sta: fw_c6link.rpc_types.StaCfg = .{};
    try std.testing.expectEqual(errCode(fw_err.ok), fw_c6link.abi.fw_c6link_sta_cfg_set(&sta, "ra8-bench", "hunter2hunter2"));
    sta.bssid_set = true;
    sta.bssid.octet[0] = pin_first;
    sta.bssid.octet[pin_last_i] = pin_last;
    try std.testing.expectEqual(errCode(fw_err.ok), fw_c6link.abi.fw_c6link_wifi_join(c6link_model.link(), &sta));
    try std.testing.expectEqual(@as(u32, @intCast(@as(i32, @intCast(@backingInt(ra8_c6proto.RpcId.req_wifi_set_config))))), c6_model.ra8_c6_model().*.seen[0]);

    try std.testing.expectEqual(
        errCode(fw_err.not_supported),
        fw_c6link.lib.bare.bareReqAbi(c6link_model.link(), @intCast(@as(i32, @intCast(@backingInt(ra8_c6proto.RpcId.req_wifi_init))))),
    );
    try std.testing.expectEqual(errCode(fw_err.null_ptr), fw_c6link.lib.bare.bareReqAbi(null, 0));
}

test "c6link Wi-Fi scan roundtrip via C6 model" {
    const want_bssid0 = [6]u8{ 9, 8, 7, 6, 5, 4 };
    const want_bssid1 = [6]u8{ 3, 4, 5, 6, 7, 8 };
    var aps: [4]fw_c6link.rpc_types.ApInfo = @splat(fw_c6link.rpc_types.ApInfo{});
    var found: u16 = 99;

    c6link_model.bringup();
    try std.testing.expectEqual(errCode(fw_err.null_ptr), fw_c6link.abi.fw_c6link_wifi_scan(null, &aps, 4, &found));
    try std.testing.expectEqual(
        errCode(fw_err.null_ptr),
        fw_c6link.abi.fw_c6link_wifi_scan(c6link_model.link(), null, 4, &found),
    );
    try std.testing.expectEqual(
        errCode(fw_err.null_ptr),
        fw_c6link.abi.fw_c6link_wifi_scan(c6link_model.link(), &aps, 4, null),
    );
    try std.testing.expectEqual(
        errCode(fw_err.invalid_arg),
        fw_c6link.abi.fw_c6link_wifi_scan(c6link_model.link(), &aps, 0, &found),
    );

    try std.testing.expectEqual(
        errCode(fw_err.ok),
        fw_c6link.abi.fw_c6link_wifi_scan(c6link_model.link(), &aps, 4, &found),
    );
    try std.testing.expectEqual(@as(u16, @intCast(c6_model.c6m_scan_count)), found);
    const model = c6_model.ra8_c6_model();
    try std.testing.expectEqual(@as(u8, 3), model.seen_n);
    try std.testing.expectEqual(@as(u32, @intCast(@as(i32, @intCast(@backingInt(ra8_c6proto.RpcId.req_wifi_scan_start))))), model.seen[0]);
    try std.testing.expectEqual(@as(u32, @intCast(@as(i32, @intCast(@backingInt(ra8_c6proto.RpcId.req_wifi_scan_get_ap_num))))), model.seen[1]);
    try std.testing.expectEqual(@as(u32, @intCast(@as(i32, @intCast(@backingInt(ra8_c6proto.RpcId.req_wifi_scan_get_ap_records))))), model.seen[2]);
    try std.testing.expectEqualStrings("benc", std.mem.sliceTo(&aps[0].ssid, 0));
    try std.testing.expectEqual(@as(u8, @intCast(c6_model.c6m_channel)), aps[0].channel);
    try std.testing.expectEqual(-@as(i8, @intCast(c6_model.c6m_rssi_mag)), aps[0].rssi);
    try std.testing.expectEqual(@as(i32, @intCast(c6_model.c6m_scan_wpa2)), aps[0].authmode);
    try std.testing.expectEqualSlices(u8, &want_bssid0, &aps[0].bssid.octet);
    try std.testing.expectEqualStrings("ra8b", std.mem.sliceTo(&aps[1].ssid, 0));
    try std.testing.expectEqual(@as(u8, @intCast(c6_model.c6m_scan_alt_ch)), aps[1].channel);
    try std.testing.expectEqual(-@as(i8, @intCast(c6_model.c6m_scan_alt_rssi)), aps[1].rssi);
    try std.testing.expectEqual(@as(i32, 0), aps[1].authmode);
    try std.testing.expectEqualSlices(u8, &want_bssid1, &aps[1].bssid.octet);
}

test "c6link Wi-Fi scan truncation empty and error paths" {
    var aps: [4]fw_c6link.rpc_types.ApInfo = @splat(fw_c6link.rpc_types.ApInfo{});
    var found: u16 = 99;

    c6link_model.bringup();
    @memset(std.mem.sliceAsBytes(&aps), junk_octet);
    try std.testing.expectEqual(
        errCode(fw_err.ok),
        fw_c6link.abi.fw_c6link_wifi_scan(c6link_model.link(), &aps, 1, &found),
    );
    try std.testing.expectEqual(@as(u16, 1), found);
    try std.testing.expectEqualStrings("benc", std.mem.sliceTo(&aps[0].ssid, 0));
    try std.testing.expectEqual(junk_octet, aps[1].ssid[0]);

    c6link_model.bringup();
    c6_model.ra8_c6_model().*.scan_empty = true;
    try std.testing.expectEqual(
        errCode(fw_err.ok),
        fw_c6link.abi.fw_c6link_wifi_scan(c6link_model.link(), &aps, 4, &found),
    );
    try std.testing.expectEqual(@as(u16, 0), found);
    try std.testing.expectEqual(@as(u8, 2), c6_model.ra8_c6_model().*.seen_n);

    c6link_model.bringup();
    c6_model.ra8_c6_model().*.fail_req = @intCast(@as(i32, @intCast(@backingInt(ra8_c6proto.RpcId.req_wifi_scan_get_ap_records))));
    try std.testing.expectEqual(
        errCode(fw_err.protocol_error),
        fw_c6link.abi.fw_c6link_wifi_scan(c6link_model.link(), &aps, 4, &found),
    );
    try std.testing.expectEqual(@as(u16, 0), found);
    try std.testing.expectEqual(@as(u8, 0), aps[0].ssid[0]);

    c6link_model.bringup();
    c6_model.ra8_c6_model().*.silent_scan = true;
    try std.testing.expectEqual(
        errCode(fw_err.timeout),
        fw_c6link.abi.fw_c6link_wifi_scan(c6link_model.link(), &aps, 4, &found),
    );
    try std.testing.expectEqual(@as(u16, 0), found);
    try std.testing.expectEqual(@as(u8, 0), aps[0].ssid[0]);
}
