// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Host test for the wifi_hal_join example's core wiring.

const std = @import("std");
const c = @import("mocks_part2_api");
const wifi_hal = @import("wifi_hal_core");

const t_ip: u32 = 0xC0A8_0164;
const t_gw: u32 = 0xC0A8_0101;
const t_channel: u8 = 6;
const t_budget: u32 = 8;
const t_mac_first: u8 = 0x02;
const t_mac_last: usize = 5;
const t_mac_low: u8 = 0x2A;
const t_rssi_dbm: i8 = -55;

var link_up: bool = false;
var ip_ret: c.Ra8Err = c.k_ra8_ok;
var ip_lease: c.FwWifiLease = .{};
var join_invalidation_target: ?*c.FwWifi = null;
var scan_ret: c.Ra8Err = c.k_ra8_ok;
var scan_fixture: [4]c.FwWifiAp = @splat(.{});
var scan_fixture_count: u16 = 0;
var close_calls: u32 = 0;

fn mOk(ctx: ?*anyopaque) callconv(.c) c.Ra8Err {
    _ = ctx;
    return c.k_ra8_ok;
}

fn mClose(ctx: ?*anyopaque) callconv(.c) c.Ra8Err {
    _ = ctx;
    close_calls += 1;
    return c.k_ra8_ok;
}

fn mJoin(ctx: ?*anyopaque, ssid: ?[*:0]const u8, psk: ?[*]const u8) callconv(.c) c.Ra8Err {
    _ = ctx;
    _ = ssid;
    _ = psk;
    if (join_invalidation_target) |target| {
        target.open = false;
    }
    return c.k_ra8_ok;
}

fn mService(ctx: ?*anyopaque, out: ?*c.FwWifiLink) callconv(.c) c.Ra8Err {
    _ = ctx;
    out.?.* = if (link_up) c.k_ra8_wifi_link_up else c.k_ra8_wifi_link_down;
    return c.k_ra8_ok;
}

fn mGetMac(ctx: ?*anyopaque, out: ?*c.FwWifiMac) callconv(.c) c.Ra8Err {
    _ = ctx;
    out.?.* = .{};
    out.?.*.octet[0] = t_mac_first;
    out.?.*.octet[t_mac_last] = t_mac_low;
    return c.k_ra8_ok;
}

fn mGetAp(ctx: ?*anyopaque, out: ?*c.FwWifiAp) callconv(.c) c.Ra8Err {
    _ = ctx;
    out.?.* = .{};
    out.?.*.channel = t_channel;
    out.?.*.rssi = t_rssi_dbm;
    return c.k_ra8_ok;
}

fn mScan(ctx: ?*anyopaque, out: ?[*]c.FwWifiAp, max: u16, count: ?*u16) callconv(.c) c.Ra8Err {
    _ = ctx;
    if (scan_ret != c.k_ra8_ok) {
        count.?.* = 0;
        return scan_ret;
    }
    const take: u16 = if (scan_fixture_count < max) scan_fixture_count else max;
    var i: u16 = 0;
    while (i < take) : (i += 1) {
        out.?[i] = scan_fixture[i];
    }
    count.?.* = take;
    return c.k_ra8_ok;
}

fn mIdle(ctx: ?*anyopaque, ms: u16) callconv(.c) void {
    _ = ctx;
    _ = ms;
}

const mock: c.FwWifiBackend = .{
    .open = mOk,
    .close = mClose,
    .radio_up = mOk,
    .radio_down = mOk,
    .join = mJoin,
    .leave = mOk,
    .service = mService,
    .get_mac = mGetMac,
    .get_ap = mGetAp,
    .scan = mScan,
    .idle = mIdle,
};

fn mIpBind(ctx: ?*anyopaque, mac: ?*const c.FwWifiMac, out: ?*c.FwWifiLease) callconv(.c) c.Ra8Err {
    _ = ctx;
    _ = mac;
    if (ip_ret != c.k_ra8_ok) {
        return ip_ret;
    }
    out.?.* = ip_lease;
    return c.k_ra8_ok;
}

fn tReset() c.FwWifiCfg {
    link_up = true;
    ip_ret = c.k_ra8_ok;
    ip_lease = .{};
    ip_lease.ip = t_ip;
    ip_lease.gateway = t_gw;
    join_invalidation_target = null;
    scan_ret = c.k_ra8_ok;
    scan_fixture_count = 0;
    close_calls = 0;
    scan_fixture = @splat(.{});

    var cfg: c.FwWifiCfg = .{};
    cfg.backend = &mock;
    cfg.backend_ctx = null;
    cfg.ip_bind = mIpBind;
    cfg.ip_ctx = null;
    return cfg;
}

fn tRunCfg(cfg: *const c.FwWifiCfg, wifi: *c.FwWifi, ssid: ?[*:0]const u8, psk: ?[*:0]const u8) wifi_hal.WifiHalRunCfg {
    return .{
        .wifi_cfg = @ptrCast(cfg),
        .wifi = @ptrCast(wifi),
        .ssid = ssid,
        .psk = psk,
        .poll_budget = t_budget,
    };
}

test "wifi_hal_join reaches IP" {
    const cfg = tReset();
    var wifi: c.FwWifi = .{};
    const rcfg = tRunCfg(&cfg, &wifi, "ra8-bench", "hunter2hunter2");

    var res: wifi_hal.WifiHalResult = .{};
    try std.testing.expect(wifi_hal.wifi_hal_join_run(&rcfg, &res));
    try std.testing.expect(res.init_ok);
    try std.testing.expect(res.associated);
    try std.testing.expect(res.ip_bound);
    try std.testing.expect(res.passed);
    try std.testing.expect(res.lease.bound);
    try std.testing.expectEqual(t_ip, res.lease.ip);
    try std.testing.expectEqual(t_channel, res.ap.channel);

    const pass_line = std.mem.sliceTo(&wifi_hal.k_wifi_hal_pass_line, 0);
    try std.testing.expectEqualStrings(
        "wifi_hal: PASS fw_wifi joined the bench Wi-Fi and DHCP leased an address\r\n",
        pass_line,
    );
}

test "wifi_hal_join zero settle budget" {
    const cfg = tReset();
    var wifi: c.FwWifi = .{};
    var rcfg = tRunCfg(&cfg, &wifi, "ra8-bench", "hunter2hunter2");
    rcfg.poll_budget = 0;
    var res: wifi_hal.WifiHalResult = .{};
    try std.testing.expect(wifi_hal.wifi_hal_join_run(&rcfg, &res));
    try std.testing.expect(res.associated);
    try std.testing.expect(res.lease.bound);
}

test "wifi_hal_join settle status failures" {
    const loop_cfg = tReset();
    var loop_wifi: c.FwWifi = .{};
    const loop_run = tRunCfg(&loop_cfg, &loop_wifi, "ra8-bench", "pw");
    join_invalidation_target = &loop_wifi;

    var loop_result: wifi_hal.WifiHalResult = .{};
    try std.testing.expect(!wifi_hal.wifi_hal_join_run(&loop_run, &loop_result));
    try std.testing.expect(!loop_result.associated);
    try std.testing.expect(!loop_result.ip_bound);

    const final_cfg = tReset();
    var final_wifi: c.FwWifi = .{};
    var final_run = tRunCfg(&final_cfg, &final_wifi, "ra8-bench", "pw");
    final_run.poll_budget = 0;
    join_invalidation_target = &final_wifi;

    var final_result: wifi_hal.WifiHalResult = .{};
    try std.testing.expect(!wifi_hal.wifi_hal_join_run(&final_run, &final_result));
    try std.testing.expect(!final_result.associated);
    try std.testing.expect(!final_result.ip_bound);
}

test "wifi_hal_join no credentials" {
    const cfg = tReset();
    var wifi: c.FwWifi = .{};
    const rcfg = tRunCfg(&cfg, &wifi, "", "");

    var res: wifi_hal.WifiHalResult = .{};
    try std.testing.expect(!wifi_hal.wifi_hal_join_run(&rcfg, &res));
    try std.testing.expect(res.init_ok);
    try std.testing.expect(!res.associated);
    try std.testing.expect(!res.passed);
}

test "wifi_hal_join association fails" {
    const cfg = tReset();
    link_up = false;
    var wifi: c.FwWifi = .{};
    const rcfg = tRunCfg(&cfg, &wifi, "ra8-bench", "pw");

    var res: wifi_hal.WifiHalResult = .{};
    try std.testing.expect(!wifi_hal.wifi_hal_join_run(&rcfg, &res));
    try std.testing.expect(res.init_ok);
    try std.testing.expect(!res.associated);
    try std.testing.expect(!res.ip_bound);
    try std.testing.expect(!res.passed);
    try std.testing.expectEqual(c.k_ra8_err_timeout, res.connect_err);
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, res.ip_err);
}

test "wifi_hal_join dhcp fails" {
    const cfg = tReset();
    ip_ret = c.k_ra8_err_timeout;
    var wifi: c.FwWifi = .{};
    const rcfg = tRunCfg(&cfg, &wifi, "ra8-bench", "pw");

    var res: wifi_hal.WifiHalResult = .{};
    try std.testing.expect(!wifi_hal.wifi_hal_join_run(&rcfg, &res));
    try std.testing.expect(res.associated);
    try std.testing.expect(!res.ip_bound);
    try std.testing.expect(!res.passed);
    try std.testing.expectEqual(c.k_ra8_ok, res.init_err);
    try std.testing.expectEqual(c.k_ra8_ok, res.connect_err);
    try std.testing.expectEqual(c.k_ra8_err_timeout, res.ip_err);
}

test "wifi_hal_join null guards" {
    const cfg = tReset();
    var wifi: c.FwWifi = .{};
    var rcfg = tRunCfg(&cfg, &wifi, "ra8-bench", "pw");

    var res: wifi_hal.WifiHalResult = .{};
    try std.testing.expect(!wifi_hal.wifi_hal_join_run(null, &res));
    try std.testing.expect(!wifi_hal.wifi_hal_join_run(&rcfg, null));
    rcfg.wifi = null;
    try std.testing.expect(!wifi_hal.wifi_hal_join_run(&rcfg, &res));
    rcfg.wifi = @ptrCast(&wifi);
    rcfg.wifi_cfg = null;
    try std.testing.expect(!wifi_hal.wifi_hal_join_run(&rcfg, &res));
    rcfg.wifi_cfg = @ptrCast(&cfg);
    rcfg.ssid = null;
    try std.testing.expect(!wifi_hal.wifi_hal_join_run(&rcfg, &res));
}

test "wifi_hal_join scan runs through fw_wifi_scan and tears down" {
    const cfg = tReset();
    scan_fixture_count = 3;
    @memcpy(scan_fixture[0].ssid[0..8], "bench-ap");
    scan_fixture[0].ssid_len = 8;
    scan_fixture[0].channel = 1;
    scan_fixture[0].rssi = -42;
    @memcpy(scan_fixture[1].ssid[0..8], "neighbor");
    scan_fixture[1].ssid_len = 8;
    scan_fixture[1].channel = 6;
    scan_fixture[1].rssi = -68;
    @memcpy(scan_fixture[2].ssid[0..6], "hidden");
    scan_fixture[2].ssid_len = 6;
    scan_fixture[2].channel = 11;
    scan_fixture[2].rssi = -81;

    var wifi: c.FwWifi = .{};
    var aps: [2]c.FwWifiAp = @splat(.{});
    const scfg: wifi_hal.WifiHalScanCfg = .{
        .wifi_cfg = @ptrCast(&cfg),
        .wifi = @ptrCast(&wifi),
        .out_aps = @ptrCast(&aps),
        .max_aps = 2,
    };
    var sres: wifi_hal.WifiHalScanResult = .{};
    try std.testing.expect(wifi_hal.wifi_hal_scan_run(&scfg, &sres));
    try std.testing.expect(sres.init_ok);
    try std.testing.expect(sres.scan_ok);
    try std.testing.expectEqual(c.k_ra8_ok, sres.scan_err);
    try std.testing.expectEqual(@as(u16, 2), sres.count);
    try std.testing.expectEqual(@as(u32, 1), close_calls);
    try std.testing.expectEqualStrings("bench-ap", aps[0].ssid[0..8]);
    try std.testing.expectEqual(@as(i8, -42), aps[0].rssi);
    try std.testing.expectEqualStrings("neighbor", aps[1].ssid[0..8]);

    const rcfg = tRunCfg(&cfg, &wifi, "ra8-bench", "pw");
    var jres: wifi_hal.WifiHalResult = .{};
    try std.testing.expect(wifi_hal.wifi_hal_join_run(&rcfg, &jres));
    try std.testing.expect(jres.passed);
}

test "wifi_hal_join scan failure and guards" {
    const cfg = tReset();
    scan_ret = c.k_ra8_err_timeout;
    var wifi: c.FwWifi = .{};
    var aps: [2]c.FwWifiAp = @splat(.{});

    var scfg: wifi_hal.WifiHalScanCfg = .{
        .wifi_cfg = @ptrCast(&cfg),
        .wifi = @ptrCast(&wifi),
        .out_aps = @ptrCast(&aps),
        .max_aps = 2,
    };
    var sres: wifi_hal.WifiHalScanResult = .{};
    try std.testing.expect(!wifi_hal.wifi_hal_scan_run(&scfg, &sres));
    try std.testing.expect(sres.init_ok);
    try std.testing.expect(!sres.scan_ok);
    try std.testing.expectEqual(c.k_ra8_err_timeout, sres.scan_err);
    try std.testing.expectEqual(@as(u16, 0), sres.count);
    try std.testing.expectEqual(@as(u32, 1), close_calls);

    try std.testing.expect(!wifi_hal.wifi_hal_scan_run(null, &sres));
    try std.testing.expect(!wifi_hal.wifi_hal_scan_run(&scfg, null));
    scfg.max_aps = 0;
    try std.testing.expect(!wifi_hal.wifi_hal_scan_run(&scfg, &sres));
    scfg.max_aps = 2;
    scfg.out_aps = null;
    try std.testing.expect(!wifi_hal.wifi_hal_scan_run(&scfg, &sres));
}
