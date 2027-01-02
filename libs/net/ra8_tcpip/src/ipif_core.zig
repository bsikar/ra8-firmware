//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Shared `ra8_tcpip` packet pool / IP / ARP / UDP / TCP / ICMP / DHCP bring-up.

const std = @import("std");
const fw_core = @import("fw_core");
const fw_wifi = @import("fw_wifi");
const nt = @import("net_types.zig");

const unbound_ip: u32 = 0;
const default_name = "ra8_ipif";
const pool_suffix = "_pool";
const ip_suffix = "_ip";
const dhcp_suffix = "_dhcp";

fn composeName(dst: *[nt.ra8_ipif_name_max]u8, base: []const u8, suffix: []const u8) []const u8 {
    if (suffix.len + 1 > dst.len) {
        dst[0] = 0;
        return dst[0..0];
    }
    const room = dst.len - suffix.len - 1;
    const take = @min(room, base.len);
    @memcpy(dst[0..take], base[0..take]);
    @memcpy(dst[take..][0..suffix.len], suffix);
    dst[take + suffix.len] = 0;
    return dst[0 .. take + suffix.len];
}

fn checkCfg(cfg: *const nt.Ra8IpifCfg) u16 {
    if (cfg.driver == null or cfg.pool_mem == null or cfg.ip_stack == null or cfg.arp_cache == null) {
        return fw_core.err.null_ptr;
    }
    if (cfg.pool_bytes == 0 or cfg.ip_stack_bytes == 0 or cfg.arp_bytes == 0) {
        return fw_core.err.invalid_size;
    }
    if (cfg.pkt_payload < nt.ra8_ipif_pkt_payload_min) {
        return fw_core.err.invalid_size;
    }
    if (cfg.ip_address != unbound_ip and cfg.ip_netmask == unbound_ip) {
        return fw_core.err.invalid_arg;
    }
    return fw_core.err.ok;
}

fn enableProtocols(ipif: *nt.Ra8Ipif, cfg: *const nt.Ra8IpifCfg) nt.NetError!void {
    try ipif.ip.enableArp(cfg.arp_bytes);
    if (!cfg.disable_udp) {
        try ipif.ip.enableUdp();
    }
    if (cfg.enable_tcp) {
        try ipif.ip.enableTcp();
    }
    try ipif.ip.enableIcmp();
}

fn createPoolAndIp(ipif: *nt.Ra8Ipif, cfg: *const nt.Ra8IpifCfg, pool_name: []const u8, ip_name: []const u8) bool {
    const pool_mem = (cfg.pool_mem orelse return false)[0..cfg.pool_bytes];
    const stack_mem = (cfg.ip_stack orelse return false)[0..cfg.ip_stack_bytes];
    const driver = cfg.driver orelse return false;

    ipif.pool.init(pool_name, cfg.pkt_payload, pool_mem) catch return false;
    ipif.ip.init(.{
        .name = ip_name,
        .ip_address = cfg.ip_address,
        .subnet_mask = cfg.ip_netmask,
        .pool = &ipif.pool,
        .driver = driver,
        .worker_stack = stack_mem,
        .worker_priority = cfg.ip_prio,
    }) catch {
        ipif.pool.deinit() catch {};
        return false;
    };
    return true;
}

pub fn ra8_ipif_up(ipif_opt: ?*nt.Ra8Ipif, cfg_opt: ?*const nt.Ra8IpifCfg) u16 {
    const ipif = ipif_opt orelse return fw_core.err.null_ptr;
    const cfg = cfg_opt orelse return fw_core.err.null_ptr;
    if (ipif.up) return fw_core.err.invalid_state;

    const checked = checkCfg(cfg);
    if (checked != fw_core.err.ok) return checked;

    const base: []const u8 = if (cfg.name) |n| std.mem.sliceTo(n, 0) else default_name;
    const pool_name = composeName(&ipif.pool_name, base, pool_suffix);
    const ip_name = composeName(&ipif.ip_name, base, ip_suffix);
    _ = composeName(&ipif.dhcp_name, base, dhcp_suffix);
    ipif.dhcp_wait_ms = cfg.dhcp_wait_ms;

    if (!createPoolAndIp(ipif, cfg, pool_name, ip_name)) return fw_core.err.not_initialized;

    enableProtocols(ipif, cfg) catch {
        ipif.ip.deinit() catch {};
        ipif.pool.deinit() catch {};
        return fw_core.err.not_initialized;
    };

    ipif.up = true;
    return fw_core.err.ok;
}

pub fn ra8_ipif_dhcp(ipif_opt: ?*nt.Ra8Ipif, out_opt: ?*fw_wifi.Lease) u16 {
    const ipif = ipif_opt orelse return fw_core.err.null_ptr;
    const out = out_opt orelse return fw_core.err.null_ptr;
    out.* = .{};
    if (!ipif.up) return fw_core.err.not_initialized;
    if (ipif.dhcp_started) return fw_core.err.invalid_state;

    const dhcp_name = std.mem.sliceTo(&ipif.dhcp_name, 0);
    ipif.dhcp.init(&ipif.ip, dhcp_name) catch return fw_core.err.timeout;
    ipif.dhcp_started = true;

    ipif.dhcp.start() catch {
        ipif.dhcp.deinit() catch {};
        ipif.dhcp_started = false;
        return fw_core.err.timeout;
    };
    _ = ipif.ip.waitStatus(.{ .address_resolved = true }, ipif.dhcp_wait_ms) catch {
        ipif.dhcp.deinit() catch {};
        ipif.dhcp_started = false;
        return fw_core.err.timeout;
    };

    const addr = ipif.ip.getAddress() catch nt.AddressInfo{};
    const gateway = ipif.ip.getGateway() catch 0;
    const server = ipif.dhcp.serverAddress() catch 0;

    out.ip = addr.ip;
    out.mask = addr.mask;
    out.gateway = gateway;
    out.dhcp_server = server;
    out.bound = (out.ip != 0);
    if (!out.bound) {
        out.* = .{};
        ipif.dhcp.deinit() catch {};
        ipif.dhcp_started = false;
        return fw_core.err.timeout;
    }
    return fw_core.err.ok;
}

pub fn ra8_ipif_down(ipif_opt: ?*nt.Ra8Ipif) u16 {
    const ipif = ipif_opt orelse return fw_core.err.null_ptr;
    var refused = false;
    if (ipif.dhcp_started) {
        ipif.dhcp.deinit() catch {
            refused = true;
        };
        ipif.dhcp_started = false;
    }
    if (ipif.up) {
        ipif.ip.deinit() catch {
            refused = true;
        };
        ipif.pool.deinit() catch {
            refused = true;
        };
        ipif.up = false;
    }
    return if (refused) fw_core.err.busy else fw_core.err.ok;
}
