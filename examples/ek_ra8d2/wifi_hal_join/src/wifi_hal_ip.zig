//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! NetX Duo DHCP provider the fw_wifi facade calls for an address.

const core = @import("wifi_hal_core.zig");
const nt = @import("net_types");

const k_ra8_ok: u16 = 0;
const k_ra8_err_null_ptr: u16 = 1284;

const k_wifi_hal_pkt_payload: u32 = 1568;
const k_wifi_hal_pool_bytes: usize = 40960;
const k_wifi_hal_ip_stack: usize = 2048;
const k_wifi_hal_arp_bytes: usize = 1040;
const k_wifi_hal_ip_prio: u32 = 3;
const k_wifi_hal_dhcp_wait_ms: u32 = 25000;

const Ra8IpifCfg = extern struct {
    name: [*:0]const u8,
    driver: ?*const anyopaque = null,
    pool_mem: ?*anyopaque = null,
    pool_bytes: u32 = 0,
    pkt_payload: u32 = 0,
    ip_stack: ?*anyopaque = null,
    ip_stack_bytes: u32 = 0,
    ip_prio: u32 = 0,
    arp_cache: ?*anyopaque = null,
    arp_bytes: u32 = 0,
    ip_address: u32 = 0,
    ip_netmask: u32 = 0,
    enable_tcp: bool = false,
    disable_udp: bool = false,
    dhcp_wait_ms: u32 = 0,
};

const Ra8IpifWifi = extern struct {
    ipif: ?*anyopaque = null,
    cfg: ?*const Ra8IpifCfg = null,
    link: ?*anyopaque = null,
};

fn ra8_ipif_down(ipif: *anyopaque) u16 {
    return nt.ra8_ipif_down(@ptrCast(@alignCast(ipif)));
}
fn ra8_ipif_wifi_bind(ip_ctx: *Ra8IpifWifi, mac: *const core.Ra8WifiMac, out: *core.Ra8WifiLease) callconv(.c) u16 {
    return nt.ra8_ipif_wifi_bind(ip_ctx, @ptrCast(@alignCast(mac)), @ptrCast(@alignCast(out)));
}

var s_pool_mem: [k_wifi_hal_pool_bytes]u8 align(4) = @splat(0);
var s_ip_stack: [k_wifi_hal_ip_stack]u8 align(8) = @splat(0);
var s_arp_cache: [k_wifi_hal_arp_bytes]u8 align(4) = @splat(0);
var s_ipif: [11980]u8 align(4) = @splat(0);
var s_bind = Ra8IpifWifi{};

const k_ipif_cfg = Ra8IpifCfg{
    .name = "wifi_hal",
    .driver = null,
    .pool_mem = &s_pool_mem,
    .pool_bytes = s_pool_mem.len,
    .pkt_payload = k_wifi_hal_pkt_payload,
    .ip_stack = &s_ip_stack,
    .ip_stack_bytes = s_ip_stack.len,
    .ip_prio = k_wifi_hal_ip_prio,
    .arp_cache = &s_arp_cache,
    .arp_bytes = s_arp_cache.len,
    .enable_tcp = false,
    .dhcp_wait_ms = k_wifi_hal_dhcp_wait_ms,
};

pub fn wifi_hal_ip_bind(ip_ctx: ?*anyopaque, mac_opt: ?*const core.Ra8WifiMac, out_opt: ?*core.Ra8WifiLease) callconv(.c) u16 {
    const ctx = ip_ctx orelse return k_ra8_err_null_ptr;
    const mac = mac_opt orelse return k_ra8_err_null_ptr;
    const out = out_opt orelse return k_ra8_err_null_ptr;
    s_bind = .{
        .ipif = &s_ipif,
        .cfg = &k_ipif_cfg,
        .link = ctx,
    };
    _ = ra8_ipif_down(&s_ipif);
    const leased = ra8_ipif_wifi_bind(&s_bind, mac, out);
    if (leased != k_ra8_ok) return leased;
    out.bound = (out.ip != 0);
    return k_ra8_ok;
}
