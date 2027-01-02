//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! `ra8_tcpip` bring-up: packet pool, IP, DHCP client, and ICMP reachability check.

const rtos_rt = @import("rtos_runtime");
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

const ok: u16 = 0;
const null_ptr: u16 = 1284;

const c6_join_pkt_payload: u32 = 1568;
const c6_join_pool_bytes: usize = 40960;
const c6_join_ip_stack: usize = 2048;
const c6_join_arp_bytes: usize = 1040;
const c6_join_ip_prio: u32 = 3;
const c6_join_ping_len: usize = 12;
const c6_join_dhcp_wait_ms: u32 = 25000;
const c6_join_ping_tries: u32 = 4;
const c6_join_ping_wait_ms: usize = 2000;
const c6_join_ping_gap_ms: u32 = 250;

var pool_mem_val: [c6_join_pool_bytes]u8 align(8) = @splat(0);
var ip_stack_val: [c6_join_ip_stack]u8 align(8) = @splat(0);
var arp_cache_val: [c6_join_arp_bytes]u8 align(4) = @splat(0);
var ping_payload: [c6_join_ping_len]u8 = "ra8-c6-ping\x00".*;
var ipif_val: nt.Ra8Ipif = .{};
var bind: nt.Ra8IpifWifi = .{};

const ipif_cfg = nt.Ra8IpifCfg{
    .name = "c6_join",
    .driver = null,
    .pool_mem = &pool_mem_val,
    .pool_bytes = pool_mem_val.len,
    .pkt_payload = c6_join_pkt_payload,
    .ip_stack = &ip_stack_val,
    .ip_stack_bytes = ip_stack_val.len,
    .ip_prio = c6_join_ip_prio,
    .arp_cache = &arp_cache_val,
    .arp_bytes = arp_cache_val.len,
    .enable_tcp = false,
    .dhcp_wait_ms = c6_join_dhcp_wait_ms,
};

fn privNetPing(gateway: u32) bool {
    if (gateway == 0) return false;
    for (0..c6_join_ping_tries) |_| {
        if (nt.IcmpClient.ping(&ipif_val.ip, gateway, &ping_payload, c6_join_ping_wait_ms)) |resp| {
            if (resp) |pkt| pkt.release() catch {};
            return true;
        } else |_| {}
        rtos_rt.sleepTicks(c6_join_ping_gap_ms);
    }
    return false;
}

pub fn c6_join_net_up(link: ?*anyopaque, mac: ?*const con.Ra8C6linkMac, out: ?*C6JoinLease) u16 {
    const l = link orelse return null_ptr;
    const m = mac orelse return null_ptr;
    const dst = out orelse return null_ptr;
    dst.* = .{};

    const station = Ra8WifiMac{ .octet = m.octet };
    bind = .{
        .ipif = &ipif_val,
        .cfg = &ipif_cfg,
        .link = l,
    };
    _ = nt.ra8_ipif_down(&ipif_val);

    var lease = Ra8WifiLease{};
    const leased = nt.ra8_ipif_wifi_bind(&bind, @ptrCast(&station), @ptrCast(&lease));
    if (leased != ok) return leased;
    dst.ip = lease.ip;
    dst.mask = lease.mask;
    dst.gateway = lease.gateway;
    dst.dhcp_server = lease.dhcp_server;
    dst.ping_ok = privNetPing(dst.gateway);
    return ok;
}
