//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! NetX Duo bring-up: packet pool, IP, DHCP client, and ICMP reachability check.

const nt = @import("net_types");
const con = @import("c6_join_console.zig");

pub const C6JoinLease = extern struct {
    ip: u32 = 0,
    mask: u32 = 0,
    gateway: u32 = 0,
    dhcp_server: u32 = 0,
    ping_ok: bool = false,
};

const Ra8WifiMac = extern struct {
    octet: [6]u8 = @splat(0),
};

const Ra8WifiLease = extern struct {
    ip: u32 = 0,
    mask: u32 = 0,
    gateway: u32 = 0,
    dhcp_server: u32 = 0,
    bound: bool = false,
};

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

const k_ra8_ok: u16 = 0;
const k_ra8_err_null_ptr: u16 = 1284;
const NX_SUCCESS: u32 = 0;

const k_c6_join_pkt_payload: u32 = 1568;
const k_c6_join_pool_bytes: usize = 40960;
const k_c6_join_ip_stack: usize = 2048;
const k_c6_join_arp_bytes: usize = 1040;
const k_c6_join_ip_prio: u32 = 3;
const k_c6_join_ping_len: u32 = 12;
const k_c6_join_dhcp_wait_ms: u32 = 25000;
const k_c6_join_ping_tries: u32 = 4;
const k_c6_join_ping_wait_ms: u32 = 2000;
const k_c6_join_ping_gap_ms: u32 = 250;
const k_ra8_ipif_ip_offset: usize = 60;

fn ra8_ipif_down(ipif: *anyopaque) u16 {
    return nt.ra8_ipif_down(@ptrCast(@alignCast(ipif)));
}
fn ra8_ipif_wifi_bind(ip_ctx: *Ra8IpifWifi, mac: *const Ra8WifiMac, out: *Ra8WifiLease) u16 {
    return nt.ra8_ipif_wifi_bind(ip_ctx, @ptrCast(@alignCast(mac)), @ptrCast(@alignCast(out)));
}
fn _nxe_icmp_ping(
    ip_ptr: *anyopaque,
    ip_address: u32,
    data: [*]u8,
    data_size: u32,
    response_ptr: *?*anyopaque,
    wait_option: u32,
) u32 {
    return nt._nxe_icmp_ping(@ptrCast(@alignCast(ip_ptr)), ip_address, data, data_size, @ptrCast(@alignCast(response_ptr)), wait_option);
}
fn _nxe_packet_release(packet_ptr: *anyopaque) u32 {
    return nt._nxe_packet_release(@ptrCast(@alignCast(packet_ptr)));
}
extern fn _tx_thread_sleep(ticks: u32) callconv(.c) u32;

var s_pool_mem: [k_c6_join_pool_bytes]u8 align(4) = @splat(0);
var s_ip_stack: [k_c6_join_ip_stack]u8 align(8) = @splat(0);
var s_arp_cache: [k_c6_join_arp_bytes]u8 align(4) = @splat(0);
var s_ping_payload: [k_c6_join_ping_len]u8 = "ra8-c6-ping\x00".*;
var s_ipif: [11980]u8 align(4) = @splat(0);
var s_bind = Ra8IpifWifi{};

const k_ipif_cfg = Ra8IpifCfg{
    .name = "c6_join",
    .driver = null,
    .pool_mem = &s_pool_mem,
    .pool_bytes = s_pool_mem.len,
    .pkt_payload = k_c6_join_pkt_payload,
    .ip_stack = &s_ip_stack,
    .ip_stack_bytes = s_ip_stack.len,
    .ip_prio = k_c6_join_ip_prio,
    .arp_cache = &s_arp_cache,
    .arp_bytes = s_arp_cache.len,
    .enable_tcp = false,
    .dhcp_wait_ms = k_c6_join_dhcp_wait_ms,
};

fn privNetPing(gateway: u32) bool {
    if (gateway == 0) return false;
    const ip_ptr: *anyopaque = @ptrCast(@alignCast(&s_ipif[k_ra8_ipif_ip_offset]));
    for (0..k_c6_join_ping_tries) |_| {
        var resp: ?*anyopaque = null;
        if (_nxe_icmp_ping(ip_ptr, gateway, &s_ping_payload, k_c6_join_ping_len, &resp, k_c6_join_ping_wait_ms) == NX_SUCCESS) {
            if (resp) |pkt| _ = _nxe_packet_release(pkt);
            return true;
        }
        _ = _tx_thread_sleep(k_c6_join_ping_gap_ms);
    }
    return false;
}

pub fn c6_join_net_up(link: ?*anyopaque, mac: ?*const con.Ra8C6linkMac, out: ?*C6JoinLease) callconv(.c) u16 {
    const l = link orelse return k_ra8_err_null_ptr;
    const m = mac orelse return k_ra8_err_null_ptr;
    const dst = out orelse return k_ra8_err_null_ptr;
    dst.* = .{};

    const station = Ra8WifiMac{ .octet = m.octet };
    s_bind = .{
        .ipif = &s_ipif,
        .cfg = &k_ipif_cfg,
        .link = l,
    };
    _ = ra8_ipif_down(&s_ipif);

    var lease = Ra8WifiLease{};
    const leased = ra8_ipif_wifi_bind(&s_bind, &station, &lease);
    if (leased != k_ra8_ok) return leased;
    dst.ip = lease.ip;
    dst.mask = lease.mask;
    dst.gateway = lease.gateway;
    dst.dhcp_server = lease.dhcp_server;
    dst.ping_ok = privNetPing(dst.gateway);
    return k_ra8_ok;
}
