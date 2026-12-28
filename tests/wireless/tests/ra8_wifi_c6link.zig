// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! End-to-end host tests for the `fw_wifi` facade over the real ESP32-C6
//! backend and `fw_c6link`, answered by `ra8_c6_model`.

const std = @import("std");
const c = @import("wireless_api");
const c6m = @import("c6_model_api").forC(c);

const test_arena: usize = 4096;
const test_ip: u32 = 0xC0A80164; // 192.168.1.100
const gw: u32 = 0xC0A80101; // 192.168.1.1
const test_channel: u8 = 6;

var test_link: c.FwC6link = .{};
var c6: c.FwWifiC6link = .{};
var wifi: c.FwWifi = .{};
var test_arena_val: [test_arena]u8 align(16) = @splat(0);
var test_lease: c.FwWifiLease = .{};
var ip_ret: c.Ra8Err = 0;
var ip_calls: i32 = 0;

fn errCode(val: anytype) c.Ra8Err {
    return @intCast(val);
}

fn tIpBind(
    ctx: ?*anyopaque,
    mac: ?*const c.FwWifiMac,
    out: ?*c.FwWifiLease,
) callconv(.c) c.Ra8Err {
    _ = ctx;
    _ = mac;
    ip_calls += 1;
    if (ip_ret != errCode(c.k_ra8_ok)) {
        return ip_ret;
    }
    out.?.* = test_lease;
    return errCode(c.k_ra8_ok);
}

fn tBcfg() c.FwWifiC6linkCfg {
    var bcfg: c.FwWifiC6linkCfg = .{};
    bcfg.link = &test_link;
    bcfg.arena = &test_arena_val;
    bcfg.arena_bytes = @intCast(test_arena_val.len);
    bcfg.rx_cb = null;
    c6m.ra8_c6_model_bind(&bcfg.transport);
    return bcfg;
}

fn tUp() c.Ra8Err {
    c6m.ra8_c6_model_reset();
    c6m.ra8_c6_model().*.silent_boot = true;
    ip_calls = 0;
    ip_ret = errCode(c.k_ra8_ok);
    test_lease = .{};
    test_lease.ip = test_ip;
    test_lease.gateway = gw;
    test_link = .{};
    const bcfg = tBcfg();

    var cfg: c.FwWifiCfg = .{};
    const setup = c.fw_wifi_c6link_setup(&c6, &bcfg, &cfg);
    if (setup != errCode(c.k_ra8_ok)) {
        return setup;
    }
    cfg.ip_bind = tIpBind;
    cfg.ip_ctx = &test_link;
    return c.fw_wifi_init(&wifi, &cfg);
}

test "wifi-c6 setup validation" {
    var self: c.FwWifiC6link = .{};
    const bcfg = tBcfg();
    var cfg: c.FwWifiCfg = .{};

    try std.testing.expectEqual(errCode(c.k_ra8_err_null_ptr), c.fw_wifi_c6link_setup(null, &bcfg, &cfg));
    try std.testing.expectEqual(errCode(c.k_ra8_err_null_ptr), c.fw_wifi_c6link_setup(&self, null, &cfg));
    try std.testing.expectEqual(errCode(c.k_ra8_err_null_ptr), c.fw_wifi_c6link_setup(&self, &bcfg, null));

    var no_link = bcfg;
    no_link.link = null;
    try std.testing.expectEqual(errCode(c.k_ra8_err_null_ptr), c.fw_wifi_c6link_setup(&self, &no_link, &cfg));

    var tiny = bcfg;
    tiny.arena_bytes = @as(u32, @intCast(c.k_ra8_c6link_arena_min)) - 1;
    try std.testing.expectEqual(errCode(c.k_ra8_err_invalid_size), c.fw_wifi_c6link_setup(&self, &tiny, &cfg));

    try std.testing.expectEqual(errCode(c.k_ra8_ok), c.fw_wifi_c6link_setup(&self, &bcfg, &cfg));
    try std.testing.expect(cfg.backend == c.k_ra8_wifi_backend_c6link);
    try std.testing.expect(cfg.backend_ctx == @as(?*anyopaque, @ptrCast(&self)));
}

test "wifi-c6 init open failure" {
    c6m.ra8_c6_model_reset();
    test_link = .{};
    const bcfg = tBcfg();
    c6m.ra8_c6_model().*.handshake = false;

    var cfg: c.FwWifiCfg = .{};
    try std.testing.expectEqual(errCode(c.k_ra8_ok), c.fw_wifi_c6link_setup(&c6, &bcfg, &cfg));
    cfg.ip_bind = tIpBind;
    try std.testing.expectEqual(errCode(c.k_ra8_err_hw_timeout), c.fw_wifi_init(&wifi, &cfg));
}

test "wifi-c6 backend guards" {
    const b = c.k_ra8_wifi_backend_c6link;

    var mac: c.FwWifiMac = .{};
    var ap: c.FwWifiAp = .{};
    var aps: [4]c.FwWifiAp = @splat(c.FwWifiAp{});
    var found: u16 = 0;
    var link: c.FwWifiLink = @intCast(c.k_ra8_wifi_link_down);

    try std.testing.expectEqual(errCode(c.k_ra8_err_null_ptr), b.open.?(null));
    try std.testing.expectEqual(errCode(c.k_ra8_err_null_ptr), b.close.?(null));
    try std.testing.expectEqual(errCode(c.k_ra8_err_null_ptr), b.radio_up.?(null));
    try std.testing.expectEqual(errCode(c.k_ra8_err_null_ptr), b.radio_down.?(null));
    try std.testing.expectEqual(errCode(c.k_ra8_err_null_ptr), b.join.?(null, "x", "y"));
    try std.testing.expectEqual(errCode(c.k_ra8_err_null_ptr), b.leave.?(null));
    try std.testing.expectEqual(errCode(c.k_ra8_err_null_ptr), b.service.?(null, &link));
    try std.testing.expectEqual(errCode(c.k_ra8_err_null_ptr), b.get_mac.?(null, &mac));
    try std.testing.expectEqual(errCode(c.k_ra8_err_null_ptr), b.get_ap.?(null, &ap));
    try std.testing.expectEqual(errCode(c.k_ra8_err_null_ptr), b.scan.?(null, &aps, 4, &found));

    var no_link: c.FwWifiC6link = .{};
    try std.testing.expectEqual(errCode(c.k_ra8_err_null_ptr), b.open.?(&no_link));
    try std.testing.expectEqual(errCode(c.k_ra8_err_null_ptr), b.close.?(&no_link));
    try std.testing.expectEqual(errCode(c.k_ra8_err_null_ptr), b.radio_up.?(&no_link));
    try std.testing.expectEqual(errCode(c.k_ra8_err_null_ptr), b.radio_down.?(&no_link));
    try std.testing.expectEqual(errCode(c.k_ra8_err_null_ptr), b.leave.?(&no_link));
    try std.testing.expectEqual(errCode(c.k_ra8_err_null_ptr), b.scan.?(&no_link, &aps, 4, &found));

    try std.testing.expectEqual(errCode(c.k_ra8_ok), tUp());
    try std.testing.expectEqual(errCode(c.k_ra8_err_null_ptr), b.join.?(&c6, null, null));
    try std.testing.expectEqual(errCode(c.k_ra8_err_null_ptr), b.service.?(&c6, null));
    try std.testing.expectEqual(errCode(c.k_ra8_err_null_ptr), b.get_mac.?(&c6, null));
    try std.testing.expectEqual(errCode(c.k_ra8_err_null_ptr), b.get_ap.?(&c6, null));
    try std.testing.expectEqual(errCode(c.k_ra8_err_null_ptr), b.scan.?(&c6, null, 4, &found));
    try std.testing.expectEqual(errCode(c.k_ra8_err_null_ptr), b.scan.?(&c6, &aps, 4, null));

    try std.testing.expectEqual(errCode(c.k_ra8_err_invalid_state), b.open.?(&c6));

    const before = c6m.ra8_c6_model().*.delays;
    b.idle.?(null, 1);
    var no_transport: c.FwWifiC6link = .{};
    b.idle.?(&no_transport, 1);
    try std.testing.expectEqual(before, c6m.ra8_c6_model().*.delays);

    try std.testing.expectEqual(errCode(c.k_ra8_ok), c.fw_wifi_deinit(&wifi));
}

test "wifi-c6 backend operations" {
    const b = c.k_ra8_wifi_backend_c6link;

    try std.testing.expectEqual(errCode(c.k_ra8_ok), tUp());
    try std.testing.expectEqual(errCode(c.k_ra8_ok), b.radio_up.?(&c6));
    var mac: c.FwWifiMac = .{};
    try std.testing.expectEqual(errCode(c.k_ra8_ok), b.get_mac.?(&c6, &mac));
    try std.testing.expectEqual(errCode(c.k_ra8_ok), c.fw_wifi_deinit(&wifi));

    try std.testing.expectEqual(errCode(c.k_ra8_ok), tUp());
    try std.testing.expectEqual(errCode(c.k_ra8_ok), b.join.?(&c6, "ra8-bench", "hunter2hunter2"));

    const before = c6m.ra8_c6_model().*.delays;
    b.idle.?(&c6, @intCast(c.k_ra8_wifi_poll_gap_ms));
    try std.testing.expectEqual(before + 1, c6m.ra8_c6_model().*.delays);
    try std.testing.expectEqual(@as(u32, @intCast(c.k_ra8_wifi_poll_gap_ms)), c6m.ra8_c6_model().*.last_delay_ms);

    try std.testing.expectEqual(errCode(c.k_ra8_ok), c.fw_wifi_deinit(&wifi));
}

test "wifi-c6 quiet line" {
    const b = c.k_ra8_wifi_backend_c6link;

    try std.testing.expectEqual(errCode(c.k_ra8_ok), tUp());
    var link: c.FwWifiLink = @intCast(c.k_ra8_wifi_link_up);

    c6m.ra8_c6_model().*.handshake = false;
    try std.testing.expectEqual(errCode(c.k_ra8_err_hw_timeout), b.service.?(&c6, &link));

    c6m.ra8_c6_model().*.handshake = true;
    try std.testing.expectEqual(errCode(c.k_ra8_ok), b.service.?(&c6, &link));
    try std.testing.expectEqual(@as(c.FwWifiLink, @intCast(c.k_ra8_wifi_link_down)), link);

    try std.testing.expectEqual(errCode(c.k_ra8_ok), c.fw_wifi_deinit(&wifi));
}

test "wifi-c6 service transitions" {
    try std.testing.expectEqual(errCode(c.k_ra8_ok), tUp());

    var link: c.FwWifiLink = @intCast(c.k_ra8_wifi_link_up);

    c6m.ra8_c6_model_emit_boot();
    try std.testing.expectEqual(errCode(c.k_ra8_ok), c.fw_wifi_poll(&wifi, &link));
    try std.testing.expectEqual(@as(c.FwWifiLink, @intCast(c.k_ra8_wifi_link_down)), link);

    c6m.ra8_c6_model_emit_connected();
    try std.testing.expectEqual(errCode(c.k_ra8_ok), c.fw_wifi_poll(&wifi, &link));
    try std.testing.expectEqual(@as(c.FwWifiLink, @intCast(c.k_ra8_wifi_link_up)), link);

    c6m.ra8_c6_model_emit_disconnected();
    try std.testing.expectEqual(errCode(c.k_ra8_ok), c.fw_wifi_poll(&wifi, &link));
    try std.testing.expectEqual(@as(c.FwWifiLink, @intCast(c.k_ra8_wifi_link_down)), link);

    c6m.ra8_c6_model().*.fail_transfer = true;
    try std.testing.expectEqual(errCode(c.k_ra8_err_spi_error), c.fw_wifi_poll(&wifi, &link));
    c6m.ra8_c6_model().*.fail_transfer = false;

    try std.testing.expectEqual(errCode(c.k_ra8_ok), c.fw_wifi_deinit(&wifi));
}

test "wifi-c6 journey to IP" {
    try std.testing.expectEqual(errCode(c.k_ra8_ok), tUp());

    c6m.ra8_c6_model_emit_connected();
    var link: c.FwWifiLink = @intCast(c.k_ra8_wifi_link_down);
    try std.testing.expectEqual(errCode(c.k_ra8_ok), c.fw_wifi_poll(&wifi, &link));
    try std.testing.expectEqual(@as(c.FwWifiLink, @intCast(c.k_ra8_wifi_link_up)), link);

    var st: c.FwWifiStatus = .{};
    try std.testing.expectEqual(errCode(c.k_ra8_ok), c.fw_wifi_status(&wifi, &st));
    try std.testing.expect(st.associated);
    try std.testing.expect(!st.ip_bound);

    var ap: c.FwWifiAp = .{};
    try std.testing.expectEqual(errCode(c.k_ra8_ok), c.fw_wifi_get_ap(&wifi, &ap));
    try std.testing.expectEqual(test_channel, ap.channel);
    try std.testing.expect(ap.rssi < 0);

    var lease: c.FwWifiLease = .{};
    try std.testing.expectEqual(errCode(c.k_ra8_ok), c.fw_wifi_wait_ip(&wifi, &lease));
    try std.testing.expect(lease.bound);
    try std.testing.expectEqual(test_ip, lease.ip);
    try std.testing.expectEqual(@as(i32, 1), ip_calls);

    try std.testing.expectEqual(errCode(c.k_ra8_err_invalid_state), c.fw_wifi_poll(&wifi, &link));

    try std.testing.expectEqual(errCode(c.k_ra8_ok), c.fw_wifi_disconnect(&wifi));
    try std.testing.expectEqual(errCode(c.k_ra8_ok), c.fw_wifi_status(&wifi, &st));
    try std.testing.expectEqual(@as(c.FwWifiState, @intCast(c.k_ra8_wifi_state_down)), st.state);
    try std.testing.expectEqual(errCode(c.k_ra8_ok), c.fw_wifi_deinit(&wifi));
}

test "wifi-c6 operation failures" {
    const b = c.k_ra8_wifi_backend_c6link;

    try std.testing.expectEqual(errCode(c.k_ra8_ok), tUp());
    c6m.ra8_c6_model().*.fail_req = @intCast(c.RPC_ID__Req_WifiStart);
    try std.testing.expectEqual(errCode(c.k_ra8_err_protocol_error), b.radio_up.?(&c6));
    try std.testing.expectEqual(errCode(c.k_ra8_ok), c.fw_wifi_deinit(&wifi));

    try std.testing.expectEqual(errCode(c.k_ra8_ok), tUp());
    c6m.ra8_c6_model().*.fail_req = @intCast(c.RPC_ID__Req_GetMACAddress);
    var mac: c.FwWifiMac = .{};
    try std.testing.expectEqual(errCode(c.k_ra8_err_protocol_error), b.get_mac.?(&c6, &mac));
    try std.testing.expectEqual(errCode(c.k_ra8_ok), c.fw_wifi_deinit(&wifi));

    try std.testing.expectEqual(errCode(c.k_ra8_ok), tUp());
    try std.testing.expectEqual(errCode(c.k_ra8_err_invalid_size), b.join.?(&c6, "", "pw"));
    try std.testing.expectEqual(errCode(c.k_ra8_ok), c.fw_wifi_deinit(&wifi));

    try std.testing.expectEqual(errCode(c.k_ra8_ok), tUp());
    c6m.ra8_c6_model().*.fail_req = @intCast(c.RPC_ID__Req_WifiConnect);
    try std.testing.expectEqual(errCode(c.k_ra8_err_protocol_error), b.join.?(&c6, "ra8-bench", "pw"));
    try std.testing.expectEqual(errCode(c.k_ra8_ok), c.fw_wifi_deinit(&wifi));

    try std.testing.expectEqual(errCode(c.k_ra8_ok), tUp());
    c6m.ra8_c6_model().*.fail_req = @intCast(c.RPC_ID__Req_WifiStaGetApInfo);
    var ap: c.FwWifiAp = .{};
    try std.testing.expectEqual(errCode(c.k_ra8_err_protocol_error), b.get_ap.?(&c6, &ap));
    try std.testing.expectEqual(errCode(c.k_ra8_ok), c.fw_wifi_deinit(&wifi));

    try std.testing.expectEqual(errCode(c.k_ra8_ok), tUp());
    c6m.ra8_c6_model().*.fail_transfer = true;
    var link: c.FwWifiLink = @intCast(c.k_ra8_wifi_link_up);
    try std.testing.expectEqual(errCode(c.k_ra8_err_spi_error), b.service.?(&c6, &link));
    c6m.ra8_c6_model().*.fail_transfer = false;

    c6m.ra8_c6_model_emit_connected();
    try std.testing.expectEqual(errCode(c.k_ra8_ok), c.fw_wifi_poll(&wifi, &link));
    ip_ret = errCode(c.k_ra8_err_timeout);
    var lease: c.FwWifiLease = .{};
    try std.testing.expectEqual(errCode(c.k_ra8_err_timeout), c.fw_wifi_wait_ip(&wifi, &lease));
    try std.testing.expect(!lease.bound);
    try std.testing.expectEqual(errCode(c.k_ra8_ok), c.fw_wifi_deinit(&wifi));
}

test "wifi-c6 scan" {
    var aps: [4]c.FwWifiAp = @splat(c.FwWifiAp{});
    var found: u16 = 99;

    try std.testing.expectEqual(errCode(c.k_ra8_ok), tUp());
    @memset(std.mem.sliceAsBytes(&aps), 0xA5);
    try std.testing.expectEqual(errCode(c.k_ra8_ok), c.fw_wifi_scan(&wifi, &aps, 4, &found));
    try std.testing.expectEqual(@as(u16, @intCast(c6m.k_c6m_scan_count)), found);
    try std.testing.expectEqualStrings("benc", std.mem.sliceTo(&aps[0].ssid, 0));
    try std.testing.expectEqual(@as(u8, @intCast(c6m.k_c6m_channel)), aps[0].channel);
    try std.testing.expectEqual(-@as(i32, @intCast(c6m.k_c6m_rssi_mag)), aps[0].rssi);
    try std.testing.expectEqualStrings("ra8b", std.mem.sliceTo(&aps[1].ssid, 0));
    try std.testing.expectEqual(@as(u8, @intCast(c6m.k_c6m_scan_alt_ch)), aps[1].channel);
    try std.testing.expectEqual(-@as(i32, @intCast(c6m.k_c6m_scan_alt_rssi)), aps[1].rssi);
    try std.testing.expectEqual(@as(u8, 0), aps[2].ssid[0]);
    try std.testing.expectEqual(@as(u8, 0), aps[3].ssid[0]);
    try std.testing.expectEqual(errCode(c.k_ra8_ok), c.fw_wifi_deinit(&wifi));

    try std.testing.expectEqual(errCode(c.k_ra8_ok), tUp());
    @memset(std.mem.sliceAsBytes(&aps), 0x5A);
    try std.testing.expectEqual(errCode(c.k_ra8_ok), c.fw_wifi_scan(&wifi, &aps, 1, &found));
    try std.testing.expectEqual(@as(u16, 1), found);
    try std.testing.expectEqualStrings("benc", std.mem.sliceTo(&aps[0].ssid, 0));
    try std.testing.expectEqual(@as(u8, 0x5A), aps[1].ssid[0]);
    try std.testing.expectEqual(errCode(c.k_ra8_ok), c.fw_wifi_deinit(&wifi));

    try std.testing.expectEqual(errCode(c.k_ra8_ok), tUp());
    c6m.ra8_c6_model().*.scan_empty = true;
    @memset(std.mem.sliceAsBytes(&aps), 0x3C);
    found = 7;
    try std.testing.expectEqual(errCode(c.k_ra8_ok), c.fw_wifi_scan(&wifi, &aps, 4, &found));
    try std.testing.expectEqual(@as(u16, 0), found);
    try std.testing.expectEqual(@as(u8, 0), aps[0].ssid[0]);
    try std.testing.expectEqual(errCode(c.k_ra8_ok), c.fw_wifi_deinit(&wifi));

    try std.testing.expectEqual(errCode(c.k_ra8_ok), tUp());
    c6m.ra8_c6_model().*.fail_req = @intCast(c.RPC_ID__Req_WifiScanGetApRecords);
    @memset(std.mem.sliceAsBytes(&aps), 0x7E);
    found = 11;
    try std.testing.expectEqual(errCode(c.k_ra8_err_protocol_error), c.fw_wifi_scan(&wifi, &aps, 4, &found));
    try std.testing.expectEqual(@as(u16, 0), found);
    try std.testing.expectEqual(@as(u8, 0), aps[0].ssid[0]);
    try std.testing.expectEqual(errCode(c.k_ra8_ok), c.fw_wifi_deinit(&wifi));

    try std.testing.expectEqual(errCode(c.k_ra8_ok), tUp());
    c6m.ra8_c6_model().*.silent_scan = true;
    @memset(std.mem.sliceAsBytes(&aps), 0x7E);
    found = 11;
    try std.testing.expectEqual(errCode(c.k_ra8_err_timeout), c.fw_wifi_scan(&wifi, &aps, 4, &found));
    try std.testing.expectEqual(@as(u16, 0), found);
    try std.testing.expectEqual(@as(u8, 0), aps[0].ssid[0]);
    try std.testing.expectEqual(errCode(c.k_ra8_ok), c.fw_wifi_deinit(&wifi));
}
