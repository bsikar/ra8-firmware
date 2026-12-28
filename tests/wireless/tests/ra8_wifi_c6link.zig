// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! End-to-end host tests for the `fw_wifi` facade over the real ESP32-C6
//! backend and `fw_c6link`, answered by `ra8_c6_model`.

const std = @import("std");
const fw_core = @import("fw_core");
const ra8_c6proto = @import("ra8_c6proto");
const fw_c6link = @import("fw_c6link");
const fw_wifi = @import("fw_wifi");
const c6_model = @import("ra8_c6_model");
const fw_err = fw_core.err;

const FwWifiC6link = @typeInfo(@typeInfo(@typeInfo(
    @TypeOf(fw_wifi.c6link.fw_wifi_c6link_setup),
).@"fn".params[0].type.?).optional.child).pointer.child;

const FwWifiC6linkCfg = @typeInfo(@typeInfo(@typeInfo(
    @TypeOf(fw_wifi.c6link.fw_wifi_c6link_setup),
).@"fn".params[1].type.?).optional.child).pointer.child;

const test_arena: usize = 4096;
const test_ip: u32 = 0xC0A80164; // 192.168.1.100
const gw: u32 = 0xC0A80101; // 192.168.1.1
const test_channel: u8 = 6;

var test_link: fw_c6link.Link = .{};
var c6: FwWifiC6link = .{};
var wifi: fw_wifi.Wifi = .{};
var test_arena_val: [test_arena]u8 align(16) = @splat(0);
var test_lease: fw_wifi.Lease = .{};
var ip_ret: fw_err.Err = 0;
var ip_calls: i32 = 0;

fn errCode(val: anytype) fw_err.Err {
    return @intCast(val);
}

fn tIpBind(
    ctx: ?*anyopaque,
    mac: ?*const fw_wifi.Mac,
    out: ?*fw_wifi.Lease,
) callconv(.c) fw_err.Err {
    _ = ctx;
    _ = mac;
    ip_calls += 1;
    if (ip_ret != errCode(fw_err.ok)) {
        return ip_ret;
    }
    out.?.* = test_lease;
    return errCode(fw_err.ok);
}

fn tBcfg() FwWifiC6linkCfg {
    var bcfg: FwWifiC6linkCfg = .{};
    bcfg.link = &test_link;
    bcfg.arena = &test_arena_val;
    bcfg.arena_bytes = @intCast(test_arena_val.len);
    bcfg.rx_cb = null;
    c6_model.ra8_c6_model_bind(@ptrCast(&bcfg.transport));
    return bcfg;
}

fn tUp() fw_err.Err {
    c6_model.ra8_c6_model_reset();
    c6_model.ra8_c6_model().*.silent_boot = true;
    ip_calls = 0;
    ip_ret = errCode(fw_err.ok);
    test_lease = .{};
    test_lease.ip = test_ip;
    test_lease.gateway = gw;
    test_link = .{};
    const bcfg = tBcfg();

    var cfg: fw_wifi.Config = .{};
    const setup = fw_wifi.abi.fw_wifi_c6link_setup(&c6, &bcfg, &cfg);
    if (setup != errCode(fw_err.ok)) {
        return setup;
    }
    cfg.ip_bind = tIpBind;
    cfg.ip_ctx = &test_link;
    return fw_wifi.abi.fw_wifi_init(&wifi, &cfg);
}

test "wifi-c6 setup validation" {
    var self: FwWifiC6link = .{};
    const bcfg = tBcfg();
    var cfg: fw_wifi.Config = .{};

    try std.testing.expectEqual(errCode(fw_err.null_ptr), fw_wifi.abi.fw_wifi_c6link_setup(null, &bcfg, &cfg));
    try std.testing.expectEqual(errCode(fw_err.null_ptr), fw_wifi.abi.fw_wifi_c6link_setup(&self, null, &cfg));
    try std.testing.expectEqual(errCode(fw_err.null_ptr), fw_wifi.abi.fw_wifi_c6link_setup(&self, &bcfg, null));

    var no_link = bcfg;
    no_link.link = null;
    try std.testing.expectEqual(errCode(fw_err.null_ptr), fw_wifi.abi.fw_wifi_c6link_setup(&self, &no_link, &cfg));

    var tiny = bcfg;
    tiny.arena_bytes = @as(u32, @intCast(fw_c6link.types.ra8_c6link_arena_min)) - 1;
    try std.testing.expectEqual(errCode(fw_err.invalid_size), fw_wifi.abi.fw_wifi_c6link_setup(&self, &tiny, &cfg));

    try std.testing.expectEqual(errCode(fw_err.ok), fw_wifi.abi.fw_wifi_c6link_setup(&self, &bcfg, &cfg));
    try std.testing.expect(cfg.backend == &fw_wifi.c6link.ra8_wifi_backend_c6link);
    try std.testing.expect(cfg.backend_ctx == @as(?*anyopaque, @ptrCast(&self)));
}

test "wifi-c6 init open failure" {
    c6_model.ra8_c6_model_reset();
    test_link = .{};
    const bcfg = tBcfg();
    c6_model.ra8_c6_model().*.handshake = false;

    var cfg: fw_wifi.Config = .{};
    try std.testing.expectEqual(errCode(fw_err.ok), fw_wifi.abi.fw_wifi_c6link_setup(&c6, &bcfg, &cfg));
    cfg.ip_bind = tIpBind;
    try std.testing.expectEqual(errCode(fw_err.hw_timeout), fw_wifi.abi.fw_wifi_init(&wifi, &cfg));
}

test "wifi-c6 backend guards" {
    const b = &fw_wifi.c6link.ra8_wifi_backend_c6link;

    var mac: fw_wifi.Mac = fw_wifi.Mac.zero;
    var ap: fw_wifi.impl.Ap = .{};
    var aps: [4]fw_wifi.impl.Ap = @splat(fw_wifi.impl.Ap{});
    var found: u16 = 0;
    var link: u8 = @intCast(@as(u8, @backingInt(fw_wifi.impl.Link.down)));

    try std.testing.expectEqual(errCode(fw_err.null_ptr), b.open.?(null));
    try std.testing.expectEqual(errCode(fw_err.null_ptr), b.close.?(null));
    try std.testing.expectEqual(errCode(fw_err.null_ptr), b.radio_up.?(null));
    try std.testing.expectEqual(errCode(fw_err.null_ptr), b.radio_down.?(null));
    try std.testing.expectEqual(errCode(fw_err.null_ptr), b.join.?(null, "x", "y"));
    try std.testing.expectEqual(errCode(fw_err.null_ptr), b.leave.?(null));
    try std.testing.expectEqual(errCode(fw_err.null_ptr), b.service.?(null, &link));
    try std.testing.expectEqual(errCode(fw_err.null_ptr), b.get_mac.?(null, &mac));
    try std.testing.expectEqual(errCode(fw_err.null_ptr), b.get_ap.?(null, &ap));
    try std.testing.expectEqual(errCode(fw_err.null_ptr), b.scan.?(null, &aps, 4, &found));

    var no_link: FwWifiC6link = .{};
    try std.testing.expectEqual(errCode(fw_err.null_ptr), b.open.?(&no_link));
    try std.testing.expectEqual(errCode(fw_err.null_ptr), b.close.?(&no_link));
    try std.testing.expectEqual(errCode(fw_err.null_ptr), b.radio_up.?(&no_link));
    try std.testing.expectEqual(errCode(fw_err.null_ptr), b.radio_down.?(&no_link));
    try std.testing.expectEqual(errCode(fw_err.null_ptr), b.leave.?(&no_link));
    try std.testing.expectEqual(errCode(fw_err.null_ptr), b.scan.?(&no_link, &aps, 4, &found));

    try std.testing.expectEqual(errCode(fw_err.ok), tUp());
    try std.testing.expectEqual(errCode(fw_err.null_ptr), b.join.?(&c6, null, null));
    try std.testing.expectEqual(errCode(fw_err.null_ptr), b.service.?(&c6, null));
    try std.testing.expectEqual(errCode(fw_err.null_ptr), b.get_mac.?(&c6, null));
    try std.testing.expectEqual(errCode(fw_err.null_ptr), b.get_ap.?(&c6, null));
    try std.testing.expectEqual(errCode(fw_err.null_ptr), b.scan.?(&c6, null, 4, &found));
    try std.testing.expectEqual(errCode(fw_err.null_ptr), b.scan.?(&c6, &aps, 4, null));

    try std.testing.expectEqual(errCode(fw_err.invalid_state), b.open.?(&c6));

    const before = c6_model.ra8_c6_model().*.delays;
    b.idle.?(null, 1);
    var no_transport: FwWifiC6link = .{};
    b.idle.?(&no_transport, 1);
    try std.testing.expectEqual(before, c6_model.ra8_c6_model().*.delays);

    try std.testing.expectEqual(errCode(fw_err.ok), fw_wifi.abi.fw_wifi_deinit(&wifi));
}

test "wifi-c6 backend operations" {
    const b = &fw_wifi.c6link.ra8_wifi_backend_c6link;

    try std.testing.expectEqual(errCode(fw_err.ok), tUp());
    try std.testing.expectEqual(errCode(fw_err.ok), b.radio_up.?(&c6));
    var mac: fw_wifi.Mac = fw_wifi.Mac.zero;
    try std.testing.expectEqual(errCode(fw_err.ok), b.get_mac.?(&c6, &mac));
    try std.testing.expectEqual(errCode(fw_err.ok), fw_wifi.abi.fw_wifi_deinit(&wifi));

    try std.testing.expectEqual(errCode(fw_err.ok), tUp());
    try std.testing.expectEqual(errCode(fw_err.ok), b.join.?(&c6, "ra8-bench", "hunter2hunter2"));

    const before = c6_model.ra8_c6_model().*.delays;
    b.idle.?(&c6, @intCast(fw_wifi.impl.poll_gap_ms));
    try std.testing.expectEqual(before + 1, c6_model.ra8_c6_model().*.delays);
    try std.testing.expectEqual(@as(u32, @intCast(fw_wifi.impl.poll_gap_ms)), c6_model.ra8_c6_model().*.last_delay_ms);

    try std.testing.expectEqual(errCode(fw_err.ok), fw_wifi.abi.fw_wifi_deinit(&wifi));
}

test "wifi-c6 quiet line" {
    const b = &fw_wifi.c6link.ra8_wifi_backend_c6link;

    try std.testing.expectEqual(errCode(fw_err.ok), tUp());
    var link: u8 = @intCast(@as(u8, @backingInt(fw_wifi.impl.Link.up)));

    c6_model.ra8_c6_model().*.handshake = false;
    try std.testing.expectEqual(errCode(fw_err.hw_timeout), b.service.?(&c6, &link));

    c6_model.ra8_c6_model().*.handshake = true;
    try std.testing.expectEqual(errCode(fw_err.ok), b.service.?(&c6, &link));
    try std.testing.expectEqual(@as(u8, @intCast(@as(u8, @backingInt(fw_wifi.impl.Link.down)))), link);

    try std.testing.expectEqual(errCode(fw_err.ok), fw_wifi.abi.fw_wifi_deinit(&wifi));
}

test "wifi-c6 service transitions" {
    try std.testing.expectEqual(errCode(fw_err.ok), tUp());

    var link: u8 = @intCast(@as(u8, @backingInt(fw_wifi.impl.Link.up)));

    c6_model.ra8_c6_model_emit_boot();
    try std.testing.expectEqual(errCode(fw_err.ok), fw_wifi.abi.fw_wifi_poll(&wifi, &link));
    try std.testing.expectEqual(@as(u8, @intCast(@as(u8, @backingInt(fw_wifi.impl.Link.down)))), link);

    c6_model.ra8_c6_model_emit_connected();
    try std.testing.expectEqual(errCode(fw_err.ok), fw_wifi.abi.fw_wifi_poll(&wifi, &link));
    try std.testing.expectEqual(@as(u8, @intCast(@as(u8, @backingInt(fw_wifi.impl.Link.up)))), link);

    c6_model.ra8_c6_model_emit_disconnected();
    try std.testing.expectEqual(errCode(fw_err.ok), fw_wifi.abi.fw_wifi_poll(&wifi, &link));
    try std.testing.expectEqual(@as(u8, @intCast(@as(u8, @backingInt(fw_wifi.impl.Link.down)))), link);

    c6_model.ra8_c6_model().*.fail_transfer = true;
    try std.testing.expectEqual(errCode(fw_err.spi_error), fw_wifi.abi.fw_wifi_poll(&wifi, &link));
    c6_model.ra8_c6_model().*.fail_transfer = false;

    try std.testing.expectEqual(errCode(fw_err.ok), fw_wifi.abi.fw_wifi_deinit(&wifi));
}

test "wifi-c6 journey to IP" {
    try std.testing.expectEqual(errCode(fw_err.ok), tUp());

    c6_model.ra8_c6_model_emit_connected();
    var link: u8 = @intCast(@as(u8, @backingInt(fw_wifi.impl.Link.down)));
    try std.testing.expectEqual(errCode(fw_err.ok), fw_wifi.abi.fw_wifi_poll(&wifi, &link));
    try std.testing.expectEqual(@as(u8, @intCast(@as(u8, @backingInt(fw_wifi.impl.Link.up)))), link);

    var st: fw_wifi.impl.Status = .{};
    try std.testing.expectEqual(errCode(fw_err.ok), fw_wifi.abi.fw_wifi_status(&wifi, &st));
    try std.testing.expect(st.associated);
    try std.testing.expect(!st.ip_bound);

    var ap: fw_wifi.impl.Ap = .{};
    try std.testing.expectEqual(errCode(fw_err.ok), fw_wifi.abi.fw_wifi_get_ap(&wifi, &ap));
    try std.testing.expectEqual(test_channel, ap.channel);
    try std.testing.expect(ap.rssi < 0);

    var lease: fw_wifi.Lease = .{};
    try std.testing.expectEqual(errCode(fw_err.ok), fw_wifi.abi.fw_wifi_wait_ip(&wifi, &lease));
    try std.testing.expect(lease.bound);
    try std.testing.expectEqual(test_ip, lease.ip);
    try std.testing.expectEqual(@as(i32, 1), ip_calls);

    try std.testing.expectEqual(errCode(fw_err.invalid_state), fw_wifi.abi.fw_wifi_poll(&wifi, &link));

    try std.testing.expectEqual(errCode(fw_err.ok), fw_wifi.abi.fw_wifi_disconnect(&wifi));
    try std.testing.expectEqual(errCode(fw_err.ok), fw_wifi.abi.fw_wifi_status(&wifi, &st));
    try std.testing.expectEqual(@as(u8, @intCast(@as(u8, @backingInt(fw_wifi.impl.State.down)))), st.state);
    try std.testing.expectEqual(errCode(fw_err.ok), fw_wifi.abi.fw_wifi_deinit(&wifi));
}

test "wifi-c6 operation failures" {
    const b = &fw_wifi.c6link.ra8_wifi_backend_c6link;

    try std.testing.expectEqual(errCode(fw_err.ok), tUp());
    c6_model.ra8_c6_model().*.fail_req = @intCast(@as(i32, @intCast(@backingInt(ra8_c6proto.RpcId.req_wifi_start))));
    try std.testing.expectEqual(errCode(fw_err.protocol_error), b.radio_up.?(&c6));
    try std.testing.expectEqual(errCode(fw_err.ok), fw_wifi.abi.fw_wifi_deinit(&wifi));

    try std.testing.expectEqual(errCode(fw_err.ok), tUp());
    c6_model.ra8_c6_model().*.fail_req = @intCast(@as(i32, @intCast(@backingInt(ra8_c6proto.RpcId.req_get_mac_address))));
    var mac: fw_wifi.Mac = fw_wifi.Mac.zero;
    try std.testing.expectEqual(errCode(fw_err.protocol_error), b.get_mac.?(&c6, &mac));
    try std.testing.expectEqual(errCode(fw_err.ok), fw_wifi.abi.fw_wifi_deinit(&wifi));

    try std.testing.expectEqual(errCode(fw_err.ok), tUp());
    try std.testing.expectEqual(errCode(fw_err.invalid_size), b.join.?(&c6, "", "pw"));
    try std.testing.expectEqual(errCode(fw_err.ok), fw_wifi.abi.fw_wifi_deinit(&wifi));

    try std.testing.expectEqual(errCode(fw_err.ok), tUp());
    c6_model.ra8_c6_model().*.fail_req = @intCast(@as(i32, @intCast(@backingInt(ra8_c6proto.RpcId.req_wifi_connect))));
    try std.testing.expectEqual(errCode(fw_err.protocol_error), b.join.?(&c6, "ra8-bench", "pw"));
    try std.testing.expectEqual(errCode(fw_err.ok), fw_wifi.abi.fw_wifi_deinit(&wifi));

    try std.testing.expectEqual(errCode(fw_err.ok), tUp());
    c6_model.ra8_c6_model().*.fail_req = @intCast(@as(i32, @intCast(@backingInt(ra8_c6proto.RpcId.req_wifi_sta_get_ap_info))));
    var ap: fw_wifi.impl.Ap = .{};
    try std.testing.expectEqual(errCode(fw_err.protocol_error), b.get_ap.?(&c6, &ap));
    try std.testing.expectEqual(errCode(fw_err.ok), fw_wifi.abi.fw_wifi_deinit(&wifi));

    try std.testing.expectEqual(errCode(fw_err.ok), tUp());
    c6_model.ra8_c6_model().*.fail_transfer = true;
    var link: u8 = @intCast(@as(u8, @backingInt(fw_wifi.impl.Link.up)));
    try std.testing.expectEqual(errCode(fw_err.spi_error), b.service.?(&c6, &link));
    c6_model.ra8_c6_model().*.fail_transfer = false;

    c6_model.ra8_c6_model_emit_connected();
    try std.testing.expectEqual(errCode(fw_err.ok), fw_wifi.abi.fw_wifi_poll(&wifi, &link));
    ip_ret = errCode(fw_err.timeout);
    var lease: fw_wifi.Lease = .{};
    try std.testing.expectEqual(errCode(fw_err.timeout), fw_wifi.abi.fw_wifi_wait_ip(&wifi, &lease));
    try std.testing.expect(!lease.bound);
    try std.testing.expectEqual(errCode(fw_err.ok), fw_wifi.abi.fw_wifi_deinit(&wifi));
}

test "wifi-c6 scan" {
    var aps: [4]fw_wifi.impl.Ap = @splat(fw_wifi.impl.Ap{});
    var found: u16 = 99;

    try std.testing.expectEqual(errCode(fw_err.ok), tUp());
    @memset(std.mem.sliceAsBytes(&aps), 0xA5);
    try std.testing.expectEqual(errCode(fw_err.ok), fw_wifi.abi.fw_wifi_scan(&wifi, &aps, 4, &found));
    try std.testing.expectEqual(@as(u16, @intCast(c6_model.c6m_scan_count)), found);
    try std.testing.expectEqualStrings("benc", std.mem.sliceTo(&aps[0].ssid, 0));
    try std.testing.expectEqual(@as(u8, @intCast(c6_model.c6m_channel)), aps[0].channel);
    try std.testing.expectEqual(-@as(i32, @intCast(c6_model.c6m_rssi_mag)), aps[0].rssi);
    try std.testing.expectEqualStrings("ra8b", std.mem.sliceTo(&aps[1].ssid, 0));
    try std.testing.expectEqual(@as(u8, @intCast(c6_model.c6m_scan_alt_ch)), aps[1].channel);
    try std.testing.expectEqual(-@as(i32, @intCast(c6_model.c6m_scan_alt_rssi)), aps[1].rssi);
    try std.testing.expectEqual(@as(u8, 0), aps[2].ssid[0]);
    try std.testing.expectEqual(@as(u8, 0), aps[3].ssid[0]);
    try std.testing.expectEqual(errCode(fw_err.ok), fw_wifi.abi.fw_wifi_deinit(&wifi));

    try std.testing.expectEqual(errCode(fw_err.ok), tUp());
    @memset(std.mem.sliceAsBytes(&aps), 0x5A);
    try std.testing.expectEqual(errCode(fw_err.ok), fw_wifi.abi.fw_wifi_scan(&wifi, &aps, 1, &found));
    try std.testing.expectEqual(@as(u16, 1), found);
    try std.testing.expectEqualStrings("benc", std.mem.sliceTo(&aps[0].ssid, 0));
    try std.testing.expectEqual(@as(u8, 0x5A), aps[1].ssid[0]);
    try std.testing.expectEqual(errCode(fw_err.ok), fw_wifi.abi.fw_wifi_deinit(&wifi));

    try std.testing.expectEqual(errCode(fw_err.ok), tUp());
    c6_model.ra8_c6_model().*.scan_empty = true;
    @memset(std.mem.sliceAsBytes(&aps), 0x3C);
    found = 7;
    try std.testing.expectEqual(errCode(fw_err.ok), fw_wifi.abi.fw_wifi_scan(&wifi, &aps, 4, &found));
    try std.testing.expectEqual(@as(u16, 0), found);
    try std.testing.expectEqual(@as(u8, 0), aps[0].ssid[0]);
    try std.testing.expectEqual(errCode(fw_err.ok), fw_wifi.abi.fw_wifi_deinit(&wifi));

    try std.testing.expectEqual(errCode(fw_err.ok), tUp());
    c6_model.ra8_c6_model().*.fail_req = @intCast(@as(i32, @intCast(@backingInt(ra8_c6proto.RpcId.req_wifi_scan_get_ap_records))));
    @memset(std.mem.sliceAsBytes(&aps), 0x7E);
    found = 11;
    try std.testing.expectEqual(errCode(fw_err.protocol_error), fw_wifi.abi.fw_wifi_scan(&wifi, &aps, 4, &found));
    try std.testing.expectEqual(@as(u16, 0), found);
    try std.testing.expectEqual(@as(u8, 0), aps[0].ssid[0]);
    try std.testing.expectEqual(errCode(fw_err.ok), fw_wifi.abi.fw_wifi_deinit(&wifi));

    try std.testing.expectEqual(errCode(fw_err.ok), tUp());
    c6_model.ra8_c6_model().*.silent_scan = true;
    @memset(std.mem.sliceAsBytes(&aps), 0x7E);
    found = 11;
    try std.testing.expectEqual(errCode(fw_err.timeout), fw_wifi.abi.fw_wifi_scan(&wifi, &aps, 4, &found));
    try std.testing.expectEqual(@as(u16, 0), found);
    try std.testing.expectEqual(@as(u8, 0), aps[0].ssid[0]);
    try std.testing.expectEqual(errCode(fw_err.ok), fw_wifi.abi.fw_wifi_deinit(&wifi));
}
