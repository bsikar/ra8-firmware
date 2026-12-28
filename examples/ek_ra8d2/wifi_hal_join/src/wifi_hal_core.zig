//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! The example's join+DHCP journey, hardware-free so it is host-testable.

const fw_wifi = @import("fw_wifi");
const k_ra8_ok: u16 = 0;
const k_ra8_err_not_initialized: u16 = 271;
const k_ra8_wifi_link_down: u8 = 0;

const k_wifi_hal_pass_text = "wifi_hal: PASS fw_wifi joined the bench Wi-Fi and DHCP leased an address\r\n";
const k_wifi_hal_fail_text = "wifi_hal: FAIL Wi-Fi join to a DHCP lease did not complete\r\n";

pub export const k_wifi_hal_pass_line: [k_wifi_hal_pass_text.len:0]u8 = k_wifi_hal_pass_text.*;
pub export const k_wifi_hal_fail_line: [k_wifi_hal_fail_text.len:0]u8 = k_wifi_hal_fail_text.*;

pub const Ra8WifiMac = extern struct {
    octet: [6]u8 = @splat(0),
};

pub const Ra8WifiAp = extern struct {
    bssid: Ra8WifiMac = .{},
    ssid: [33]u8 = @splat(0),
    ssid_len: u8 = 0,
    channel: u8 = 0,
    rssi: i8 = 0,
    authmode: i32 = 0,
};

pub const Ra8WifiLease = extern struct {
    ip: u32 = 0,
    mask: u32 = 0,
    gateway: u32 = 0,
    dhcp_server: u32 = 0,
    bound: bool = false,
};

const Ra8WifiStatus = extern struct {
    state: u8 = 0,
    associated: bool = false,
    ip_bound: bool = false,
    rssi: i8 = 0,
    ip: Ra8WifiLease = .{},
};

pub const Ra8WifiCfg = extern struct {
    backend: ?*const anyopaque = null,
    backend_ctx: ?*anyopaque = null,
    ip_bind: ?*const fn (?*anyopaque, *const Ra8WifiMac, *Ra8WifiLease) callconv(.c) u16 = null,
    ip_ctx: ?*anyopaque = null,
};

pub const Ra8Wifi = extern struct {
    backend: ?*const anyopaque = null,
    backend_ctx: ?*anyopaque = null,
    ip_bind: ?*const fn (?*anyopaque, *const Ra8WifiMac, *Ra8WifiLease) callconv(.c) u16 = null,
    ip_ctx: ?*anyopaque = null,
    mac: Ra8WifiMac = .{},
    lease: Ra8WifiLease = .{},
    state: u8 = 0,
    rssi: i8 = 0,
    open: bool = false,
    radio_on: bool = false,
    mac_valid: bool = false,
};

pub const WifiHalResult = extern struct {
    init_ok: bool = false,
    associated: bool = false,
    ip_bound: bool = false,
    passed: bool = false,
    init_err: u16 = 0,
    connect_err: u16 = 0,
    ip_err: u16 = 0,
    mac: Ra8WifiMac = .{},
    ap: Ra8WifiAp = .{},
    lease: Ra8WifiLease = .{},
};

pub const WifiHalRunCfg = extern struct {
    wifi_cfg: ?*const Ra8WifiCfg = null,
    wifi: ?*Ra8Wifi = null,
    ssid: ?[*:0]const u8 = null,
    psk: ?[*:0]const u8 = null,
    poll_budget: u32 = 0,
};

pub const WifiHalScanResult = extern struct {
    init_ok: bool = false,
    scan_ok: bool = false,
    init_err: u16 = 0,
    scan_err: u16 = 0,
    count: u16 = 0,
};

pub const WifiHalScanCfg = extern struct {
    wifi_cfg: ?*const Ra8WifiCfg = null,
    wifi: ?*Ra8Wifi = null,
    out_aps: ?[*]Ra8WifiAp = null,
    max_aps: u16 = 0,
};

fn fw_wifi_init(wifi: *Ra8Wifi, cfg: *const Ra8WifiCfg) u16 {
    return fw_wifi.abi.fw_wifi_init(wifi, cfg);
}
fn fw_wifi_deinit(wifi: *Ra8Wifi) u16 {
    return fw_wifi.abi.fw_wifi_deinit(wifi);
}
fn fw_wifi_connect(wifi: *Ra8Wifi, ssid: [*:0]const u8, psk: ?[*:0]const u8) u16 {
    return fw_wifi.abi.fw_wifi_connect(wifi, ssid, psk);
}
fn fw_wifi_disconnect(wifi: *Ra8Wifi) u16 {
    return fw_wifi.abi.fw_wifi_disconnect(wifi);
}
fn fw_wifi_wait_ip(wifi: *Ra8Wifi, out_lease: *Ra8WifiLease) u16 {
    return fw_wifi.abi.fw_wifi_wait_ip(wifi, out_lease);
}
fn fw_wifi_status(wifi: *Ra8Wifi, out: *Ra8WifiStatus) u16 {
    return fw_wifi.abi.fw_wifi_status(wifi, out);
}
fn fw_wifi_poll(wifi: *Ra8Wifi, out_link: *u8) u16 {
    return fw_wifi.abi.fw_wifi_poll(wifi, out_link);
}
fn fw_wifi_get_mac(wifi: *Ra8Wifi, out_mac: *Ra8WifiMac) u16 {
    return fw_wifi.abi.fw_wifi_get_mac(wifi, out_mac);
}
fn fw_wifi_get_ap(wifi: *Ra8Wifi, out_ap: *Ra8WifiAp) u16 {
    return fw_wifi.abi.fw_wifi_get_ap(wifi, out_ap);
}
fn fw_wifi_scan(wifi: *Ra8Wifi, out_aps: [*]Ra8WifiAp, max_aps: u16, out_count: *u16) u16 {
    return fw_wifi.abi.fw_wifi_scan(wifi, @ptrCast(out_aps), max_aps, out_count);
}

fn wifiHalSettle(wifi: *Ra8Wifi, budget: u32) bool {
    var st = Ra8WifiStatus{};
    for (0..budget) |_| {
        if (fw_wifi_status(wifi, &st) != k_ra8_ok) return false;
        if (st.associated) return true;
        var link: u8 = k_ra8_wifi_link_down;
        _ = fw_wifi_poll(wifi, &link);
    }
    if (fw_wifi_status(wifi, &st) != k_ra8_ok) return false;
    return st.associated;
}

pub export fn wifi_hal_join_run(cfg_opt: ?*const WifiHalRunCfg, out_opt: ?*WifiHalResult) callconv(.c) bool {
    const out = out_opt orelse return false;
    out.* = .{};
    out.init_err = k_ra8_err_not_initialized;
    out.connect_err = k_ra8_err_not_initialized;
    out.ip_err = k_ra8_err_not_initialized;

    const cfg = cfg_opt orelse return false;
    const wifi = cfg.wifi orelse return false;
    const wifi_cfg = cfg.wifi_cfg orelse return false;
    const ssid = cfg.ssid orelse return false;

    out.init_err = fw_wifi_init(wifi, wifi_cfg);
    if (out.init_err != k_ra8_ok) return false;
    out.init_ok = true;

    if (ssid[0] == 0) return false;

    out.connect_err = fw_wifi_connect(wifi, ssid, cfg.psk);
    out.associated = wifiHalSettle(wifi, cfg.poll_budget);
    if (!out.associated) return false;

    _ = fw_wifi_get_mac(wifi, &out.mac);
    _ = fw_wifi_get_ap(wifi, &out.ap);

    out.ip_err = fw_wifi_wait_ip(wifi, &out.lease);
    if (out.ip_err != k_ra8_ok) return false;
    out.ip_bound = true;
    out.passed = true;
    return true;
}

pub export fn wifi_hal_scan_run(cfg_opt: ?*const WifiHalScanCfg, out_opt: ?*WifiHalScanResult) callconv(.c) bool {
    const out = out_opt orelse return false;
    out.* = .{};
    out.init_err = k_ra8_err_not_initialized;
    out.scan_err = k_ra8_err_not_initialized;

    const cfg = cfg_opt orelse return false;
    const wifi = cfg.wifi orelse return false;
    const wifi_cfg = cfg.wifi_cfg orelse return false;
    const out_aps = cfg.out_aps orelse return false;
    if (cfg.max_aps == 0) return false;

    out.init_err = fw_wifi_init(wifi, wifi_cfg);
    if (out.init_err != k_ra8_ok) return false;
    out.init_ok = true;
    out.scan_err = fw_wifi_scan(wifi, out_aps, cfg.max_aps, &out.count);
    out.scan_ok = (out.scan_err == k_ra8_ok);
    _ = fw_wifi_disconnect(wifi);
    _ = fw_wifi_deinit(wifi);
    return out.scan_ok;
}
