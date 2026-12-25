//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Shared NetX Duo packet pool / IP / ARP / UDP / TCP / ICMP / DHCP bring-up.

const std = @import("std");
const fw_core = @import("fw_core");
const fw_wifi = @import("fw_wifi");
const nt = @import("net_types");

const k_unbound_ip: u32 = 0;
const k_default_name = "ra8_ipif";
const k_pool_suffix = "_pool";
const k_ip_suffix = "_ip";
const k_dhcp_suffix = "_dhcp";

fn composeName(dst: *[nt.k_ra8_ipif_name_max]nt.CHAR, base: [*:0]const u8, suffix: []const u8) void {
    const out: [*]u8 = @ptrCast(dst);
    if (suffix.len + 1 > nt.k_ra8_ipif_name_max) {
        out[0] = 0;
        return;
    }
    const room = nt.k_ra8_ipif_name_max - suffix.len - 1;
    var take: usize = 0;
    while (take < room and base[take] != 0) : (take += 1) {}
    @memcpy(out[0..take], base[0..take]);
    @memcpy(out[take..][0..suffix.len], suffix);
    out[take + suffix.len] = 0;
}

fn checkCfg(cfg: *const nt.Ra8IpifCfg) u16 {
    if (cfg.driver == null or cfg.pool_mem == null or cfg.ip_stack == null or cfg.arp_cache == null) {
        return fw_core.err.k_ra8_err_null_ptr;
    }
    if (cfg.pool_bytes == 0 or cfg.ip_stack_bytes == 0 or cfg.arp_bytes == 0) {
        return fw_core.err.k_ra8_err_invalid_size;
    }
    if (cfg.pkt_payload < nt.k_ra8_ipif_pkt_payload_min) {
        return fw_core.err.k_ra8_err_invalid_size;
    }
    if (cfg.ip_address != k_unbound_ip and cfg.ip_netmask == k_unbound_ip) {
        return fw_core.err.k_ra8_err_invalid_arg;
    }
    return fw_core.err.k_ra8_ok;
}

fn enableProtocols(ipif: *nt.Ra8Ipif, cfg: *const nt.Ra8IpifCfg) nt.UINT {
    var status = nt.nx_arp_enable(&ipif.ip, cfg.arp_cache, cfg.arp_bytes);
    if (status != nt.NX_SUCCESS) return status;
    if (!cfg.disable_udp) {
        status = nt.nx_udp_enable(&ipif.ip);
        if (status != nt.NX_SUCCESS) return status;
    }
    if (cfg.enable_tcp) {
        status = nt.nx_tcp_enable(&ipif.ip);
        if (status != nt.NX_SUCCESS) return status;
    }
    return nt.nx_icmp_enable(&ipif.ip);
}

fn createPoolAndIp(ipif: *nt.Ra8Ipif, cfg: *const nt.Ra8IpifCfg) bool {
    var status = nt._nxe_packet_pool_create(
        &ipif.pool,
        @ptrCast(&ipif.pool_name),
        cfg.pkt_payload,
        cfg.pool_mem,
        cfg.pool_bytes,
        @intCast(@sizeOf(nt.NxPacketPool)),
    );
    if (status != nt.NX_SUCCESS) return false;

    status = nt._nxe_ip_create(
        &ipif.ip,
        @ptrCast(&ipif.ip_name),
        cfg.ip_address,
        cfg.ip_netmask,
        &ipif.pool,
        cfg.driver,
        cfg.ip_stack,
        cfg.ip_stack_bytes,
        cfg.ip_prio,
        @intCast(@sizeOf(nt.NxIp)),
    );
    if (status != nt.NX_SUCCESS) {
        _ = nt.nx_packet_pool_delete(&ipif.pool);
        return false;
    }
    return true;
}

pub export fn ra8_ipif_up(ipif_opt: ?*nt.Ra8Ipif, cfg_opt: ?*const nt.Ra8IpifCfg) callconv(.c) u16 {
    const ipif = ipif_opt orelse return fw_core.err.k_ra8_err_null_ptr;
    const cfg = cfg_opt orelse return fw_core.err.k_ra8_err_null_ptr;
    if (ipif.up) return fw_core.err.k_ra8_err_invalid_state;

    const checked = checkCfg(cfg);
    if (checked != fw_core.err.k_ra8_ok) return checked;

    const base: [*:0]const u8 = if (cfg.name) |n| n else k_default_name;
    composeName(&ipif.pool_name, base, k_pool_suffix);
    composeName(&ipif.ip_name, base, k_ip_suffix);
    composeName(&ipif.dhcp_name, base, k_dhcp_suffix);
    ipif.dhcp_wait_ms = cfg.dhcp_wait_ms;

    nt.nx_system_initialize();
    if (!createPoolAndIp(ipif, cfg)) return fw_core.err.k_ra8_err_not_initialized;

    if (enableProtocols(ipif, cfg) != nt.NX_SUCCESS) {
        _ = nt.nx_ip_delete(&ipif.ip);
        _ = nt.nx_packet_pool_delete(&ipif.pool);
        return fw_core.err.k_ra8_err_not_initialized;
    }

    ipif.up = true;
    return fw_core.err.k_ra8_ok;
}

pub export fn ra8_ipif_dhcp(ipif_opt: ?*nt.Ra8Ipif, out_opt: ?*fw_wifi.Lease) callconv(.c) u16 {
    const ipif = ipif_opt orelse return fw_core.err.k_ra8_err_null_ptr;
    const out = out_opt orelse return fw_core.err.k_ra8_err_null_ptr;
    out.* = .{};
    if (!ipif.up) return fw_core.err.k_ra8_err_not_initialized;
    if (ipif.dhcp_started) return fw_core.err.k_ra8_err_invalid_state;

    if (nt.nx_dhcp_create(&ipif.dhcp, &ipif.ip, @ptrCast(&ipif.dhcp_name)) != nt.NX_SUCCESS) {
        return fw_core.err.k_ra8_err_timeout;
    }
    ipif.dhcp_started = true;

    var actual: nt.ULONG = 0;
    if (nt.nx_dhcp_start(&ipif.dhcp) != nt.NX_SUCCESS or
        nt.nx_ip_status_check(&ipif.ip, nt.NX_IP_ADDRESS_RESOLVED, &actual, ipif.dhcp_wait_ms) != nt.NX_SUCCESS)
    {
        _ = nt.nx_dhcp_delete(&ipif.dhcp);
        ipif.dhcp_started = false;
        return fw_core.err.k_ra8_err_timeout;
    }

    var ip: nt.ULONG = 0;
    var mask: nt.ULONG = 0;
    var gateway: nt.ULONG = 0;
    var server: nt.ULONG = 0;
    _ = nt.nx_ip_address_get(&ipif.ip, &ip, &mask);
    _ = nt.nx_ip_gateway_address_get(&ipif.ip, &gateway);
    _ = nt.nx_dhcp_server_address_get(&ipif.dhcp, &server);

    out.ip = @truncate(ip);
    out.mask = @truncate(mask);
    out.gateway = @truncate(gateway);
    out.dhcp_server = @truncate(server);
    out.bound = (out.ip != 0);
    if (!out.bound) {
        out.* = .{};
        _ = nt.nx_dhcp_delete(&ipif.dhcp);
        ipif.dhcp_started = false;
        return fw_core.err.k_ra8_err_timeout;
    }
    return fw_core.err.k_ra8_ok;
}

pub export fn ra8_ipif_down(ipif_opt: ?*nt.Ra8Ipif) callconv(.c) u16 {
    const ipif = ipif_opt orelse return fw_core.err.k_ra8_err_null_ptr;
    var refused = false;
    if (ipif.dhcp_started) {
        if (nt.nx_dhcp_delete(&ipif.dhcp) != nt.NX_SUCCESS) refused = true;
        ipif.dhcp_started = false;
    }
    if (ipif.up) {
        if (nt.nx_ip_delete(&ipif.ip) != nt.NX_SUCCESS) refused = true;
        if (nt.nx_packet_pool_delete(&ipif.pool) != nt.NX_SUCCESS) refused = true;
        ipif.up = false;
    }
    return if (refused) fw_core.err.k_ra8_err_busy else fw_core.err.k_ra8_ok;
}
