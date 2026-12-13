//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Shared NetX Duo packet pool / IP / ARP / UDP / TCP / ICMP / DHCP bring-up.

const std = @import("std");
const c = @import("c");

const k_unbound_ip: u32 = 0;
const k_default_name = "ra8_ipif";
const k_pool_suffix = "_pool";
const k_ip_suffix = "_ip";
const k_dhcp_suffix = "_dhcp";

fn composeName(dst: *[c.k_ra8_ipif_name_max]c.CHAR, base: [*:0]const u8, suffix: []const u8) void {
    const base_slice = std.mem.span(base);
    const room = c.k_ra8_ipif_name_max - suffix.len - 1;
    const take = @min(base_slice.len, room);
    const out: [*]u8 = @ptrCast(dst);
    @memcpy(out[0..take], base_slice[0..take]);
    @memcpy(out[take..][0..suffix.len], suffix);
    out[take + suffix.len] = 0;
}

fn checkCfg(cfg: *const c.ra8_ipif_cfg_t) c.ra8_err_t {
    if (cfg.driver == null or cfg.pool_mem == null or cfg.ip_stack == null or cfg.arp_cache == null) {
        return c.k_ra8_err_null_ptr;
    }
    if (cfg.pool_bytes == 0 or cfg.ip_stack_bytes == 0 or cfg.arp_bytes == 0) {
        return c.k_ra8_err_invalid_size;
    }
    if (cfg.pkt_payload < c.k_ra8_ipif_pkt_payload_min) {
        return c.k_ra8_err_invalid_size;
    }
    if (cfg.ip_address != k_unbound_ip and cfg.ip_netmask == k_unbound_ip) {
        return c.k_ra8_err_invalid_arg;
    }
    return c.k_ra8_ok;
}

fn enableProtocols(ipif: *c.ra8_ipif_t, cfg: *const c.ra8_ipif_cfg_t) c.UINT {
    var status = c.nx_arp_enable(&ipif.ip, cfg.arp_cache, cfg.arp_bytes);
    if (status != c.NX_SUCCESS) return status;
    if (!cfg.disable_udp) {
        status = c.nx_udp_enable(&ipif.ip);
        if (status != c.NX_SUCCESS) return status;
    }
    if (cfg.enable_tcp) {
        status = c.nx_tcp_enable(&ipif.ip);
        if (status != c.NX_SUCCESS) return status;
    }
    return c.nx_icmp_enable(&ipif.ip);
}

pub export fn ra8_ipif_up(ipif_opt: ?*c.ra8_ipif_t, cfg_opt: ?*const c.ra8_ipif_cfg_t) callconv(.c) c.ra8_err_t {
    const ipif = ipif_opt orelse return c.k_ra8_err_null_ptr;
    const cfg = cfg_opt orelse return c.k_ra8_err_null_ptr;
    if (ipif.up) return c.k_ra8_err_invalid_state;

    const checked = checkCfg(cfg);
    if (checked != c.k_ra8_ok) return checked;

    const base: [*:0]const u8 = if (cfg.name) |n| @ptrCast(n) else k_default_name;
    composeName(&ipif.pool_name, base, k_pool_suffix);
    composeName(&ipif.ip_name, base, k_ip_suffix);
    composeName(&ipif.dhcp_name, base, k_dhcp_suffix);
    ipif.dhcp_wait_ms = cfg.dhcp_wait_ms;

    c.nx_system_initialize();

    var status = if (comptime @hasDecl(c, "_nxe_packet_pool_create"))
        c._nxe_packet_pool_create(
            &ipif.pool,
            &ipif.pool_name[0],
            cfg.pkt_payload,
            cfg.pool_mem,
            cfg.pool_bytes,
            @intCast(@sizeOf(c.NX_PACKET_POOL)),
        )
    else
        c.nx_packet_pool_create(&ipif.pool, &ipif.pool_name[0], cfg.pkt_payload, cfg.pool_mem, cfg.pool_bytes);
    if (status != c.NX_SUCCESS) return c.k_ra8_err_not_initialized;

    status = if (comptime @hasDecl(c, "_nxe_ip_create"))
        c._nxe_ip_create(
            &ipif.ip,
            &ipif.ip_name[0],
            cfg.ip_address,
            cfg.ip_netmask,
            &ipif.pool,
            cfg.driver,
            cfg.ip_stack,
            cfg.ip_stack_bytes,
            cfg.ip_prio,
            @intCast(@sizeOf(c.NX_IP)),
        )
    else
        c.nx_ip_create(&ipif.ip, &ipif.ip_name[0], cfg.ip_address, cfg.ip_netmask, &ipif.pool, cfg.driver, cfg.ip_stack, cfg.ip_stack_bytes, cfg.ip_prio);
    if (status != c.NX_SUCCESS) {
        _ = c.nx_packet_pool_delete(&ipif.pool);
        return c.k_ra8_err_not_initialized;
    }

    if (enableProtocols(ipif, cfg) != c.NX_SUCCESS) {
        _ = c.nx_ip_delete(&ipif.ip);
        _ = c.nx_packet_pool_delete(&ipif.pool);
        return c.k_ra8_err_not_initialized;
    }

    ipif.up = true;
    return c.k_ra8_ok;
}

pub export fn ra8_ipif_dhcp(ipif_opt: ?*c.ra8_ipif_t, out_opt: ?*c.ra8_wifi_lease_t) callconv(.c) c.ra8_err_t {
    const ipif = ipif_opt orelse return c.k_ra8_err_null_ptr;
    const out = out_opt orelse return c.k_ra8_err_null_ptr;
    out.* = std.mem.zeroes(c.ra8_wifi_lease_t);
    if (!ipif.up) return c.k_ra8_err_not_initialized;
    if (ipif.dhcp_started) return c.k_ra8_err_invalid_state;

    if (c.nx_dhcp_create(&ipif.dhcp, &ipif.ip, &ipif.dhcp_name[0]) != c.NX_SUCCESS) {
        return c.k_ra8_err_timeout;
    }
    ipif.dhcp_started = true;

    var actual: c.ULONG = 0;
    if (c.nx_dhcp_start(&ipif.dhcp) != c.NX_SUCCESS or
        c.nx_ip_status_check(&ipif.ip, c.NX_IP_ADDRESS_RESOLVED, &actual, ipif.dhcp_wait_ms) != c.NX_SUCCESS)
    {
        _ = c.nx_dhcp_delete(&ipif.dhcp);
        ipif.dhcp_started = false;
        return c.k_ra8_err_timeout;
    }

    var ip: c.ULONG = 0;
    var mask: c.ULONG = 0;
    var gateway: c.ULONG = 0;
    var server: c.ULONG = 0;
    _ = c.nx_ip_address_get(&ipif.ip, &ip, &mask);
    _ = c.nx_ip_gateway_address_get(&ipif.ip, &gateway);
    _ = c.nx_dhcp_server_address_get(&ipif.dhcp, &server);

    out.ip = @truncate(ip);
    out.mask = @truncate(mask);
    out.gateway = @truncate(gateway);
    out.dhcp_server = @truncate(server);
    out.bound = (out.ip != 0);
    if (!out.bound) {
        out.* = std.mem.zeroes(c.ra8_wifi_lease_t);
        _ = c.nx_dhcp_delete(&ipif.dhcp);
        ipif.dhcp_started = false;
        return c.k_ra8_err_timeout;
    }
    return c.k_ra8_ok;
}

pub export fn ra8_ipif_down(ipif_opt: ?*c.ra8_ipif_t) callconv(.c) c.ra8_err_t {
    const ipif = ipif_opt orelse return c.k_ra8_err_null_ptr;
    var refused = false;
    if (ipif.dhcp_started) {
        if (c.nx_dhcp_delete(&ipif.dhcp) != c.NX_SUCCESS) refused = true;
        ipif.dhcp_started = false;
    }
    if (ipif.up) {
        if (c.nx_ip_delete(&ipif.ip) != c.NX_SUCCESS) refused = true;
        if (c.nx_packet_pool_delete(&ipif.pool) != c.NX_SUCCESS) refused = true;
        ipif.up = false;
    }
    return if (refused) c.k_ra8_err_busy else c.k_ra8_ok;
}
