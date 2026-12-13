//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Host harness for `ra8_ipif` running over the vendored NetX Duo + ThreadX
//! Linux port (invoked via `zig build netxduo-host`).

const std = @import("std");
const c = @import("c");

extern var _nx_ip_created_count: c.ULONG;

var g_pass: i32 = 0;
var g_fail: i32 = 0;

var pool_mem: [40960]u8 align(4) = @splat(0);
var ip_stack: [32768]u8 align(8) = @splat(0);
var arp_cache: [1040]u8 align(4) = @splat(0);
var app_stack: [131072]u8 align(8) = @splat(0);
var dhcp_block: c.NX_DHCP = std.mem.zeroes(c.NX_DHCP);
var app_thread: c.TX_THREAD = std.mem.zeroes(c.TX_THREAD);

fn check(idx: i32, cond: bool, what: [*:0]const u8) void {
    if (cond) {
        g_pass += 1;
        _ = c.printf("PASS %2d: %s\n", idx, what);
    } else {
        g_fail += 1;
        _ = c.printf("FAIL %2d: %s\n", idx, what);
        _ = c.fflush(c.stdout);
    }
}

fn dn(tag: [*:0]const u8, ipif: *c.ra8_ipif_t) void {
    _ = c.tx_thread_sleep(10);
    const e = c.ra8_ipif_down(ipif);
    _ = c.printf("  down %s -> 0x%x, ip_created_count=%lu\n", tag, @as(c_uint, e), _nx_ip_created_count);
}

fn fakeDriver(req_opt: ?*c.NX_IP_DRIVER) callconv(.c) void {
    if (req_opt) |req| {
        req.nx_ip_driver_status = c.NX_SUCCESS;
    }
}

fn makeCfg() c.ra8_ipif_cfg_t {
    var cfg = std.mem.zeroes(c.ra8_ipif_cfg_t);
    cfg.name = "harness";
    cfg.driver = fakeDriver;
    cfg.pool_mem = &pool_mem[0];
    cfg.pool_bytes = pool_mem.len;
    cfg.pkt_payload = 1568;
    cfg.ip_stack = &ip_stack[0];
    cfg.ip_stack_bytes = ip_stack.len;
    cfg.ip_prio = 31;
    cfg.arp_cache = &arp_cache[0];
    cfg.arp_bytes = arp_cache.len;
    cfg.enable_tcp = false;
    cfg.disable_udp = false;
    cfg.dhcp_wait_ms = 2000;
    return cfg;
}

var s_ipif: c.ra8_ipif_t = std.mem.zeroes(c.ra8_ipif_t);
var u1_ipif: c.ra8_ipif_t = std.mem.zeroes(c.ra8_ipif_t);
var u2_ipif: c.ra8_ipif_t = std.mem.zeroes(c.ra8_ipif_t);
var n1_ipif: c.ra8_ipif_t = std.mem.zeroes(c.ra8_ipif_t);
var d1_ipif: c.ra8_ipif_t = std.mem.zeroes(c.ra8_ipif_t);
var d2_ipif: c.ra8_ipif_t = std.mem.zeroes(c.ra8_ipif_t);

fn runTests(_: c.ULONG) callconv(.c) void {
    // Checks 1-5: static path.
    var cfg = makeCfg();
    cfg.ip_address = 0xC0A84D2A;
    cfg.ip_netmask = 0xFFFFFF00;
    var e = c.ra8_ipif_up(&s_ipif, &cfg);
    check(1, e == c.k_ra8_ok, "static up ok");
    var addr: c.ULONG = 0;
    var mask: c.ULONG = 0;
    var st = c.nx_ip_address_get(&s_ipif.ip, &addr, &mask);
    check(2, st == c.NX_SUCCESS and addr == 0xC0A84D2A, "address readback exact");
    check(3, mask == 0xFFFFFF00, "netmask readback exact");
    var actual: c.ULONG = 0;
    st = c.nx_ip_status_check(&s_ipif.ip, c.NX_IP_ADDRESS_RESOLVED, &actual, 50);
    check(4, st == c.NX_SUCCESS, "timed status check survives (static, wait>0)");
    e = c.ra8_ipif_down(&s_ipif);
    check(5, e == c.k_ra8_ok, "down ok");

    // Check 6: UDP enabled by default.
    cfg = makeCfg();
    e = c.ra8_ipif_up(&u1_ipif, &cfg);
    var sock = std.mem.zeroes(c.NX_UDP_SOCKET);
    st = c._nxe_udp_socket_create(&u1_ipif.ip, &sock, @constCast("s1"), c.NX_IP_NORMAL, c.NX_FRAGMENT_OKAY, 0x80, 5, @intCast(@sizeOf(c.NX_UDP_SOCKET)));
    check(6, e == c.k_ra8_ok and st == c.NX_SUCCESS, "UDP socket create by default");
    _ = c.nx_udp_socket_delete(&sock);
    dn("u1", &u1_ipif);

    // Check 7: disable_udp refuses socket create.
    cfg = makeCfg();
    cfg.disable_udp = true;
    e = c.ra8_ipif_up(&u2_ipif, &cfg);
    var sock2 = std.mem.zeroes(c.NX_UDP_SOCKET);
    st = c._nxe_udp_socket_create(&u2_ipif.ip, &sock2, @constCast("s2"), c.NX_IP_NORMAL, c.NX_FRAGMENT_OKAY, 0x80, 5, @intCast(@sizeOf(c.NX_UDP_SOCKET)));
    check(7, e == c.k_ra8_ok and st == c.NX_NOT_ENABLED, "disable_udp -> NX_NOT_ENABLED");
    dn("u2", &u2_ipif);

    // Check 8: static address with no mask rejected up front.
    cfg = makeCfg();
    cfg.ip_address = 0xC0A84D2A;
    cfg.ip_netmask = 0;
    e = c.ra8_ipif_up(&n1_ipif, &cfg);
    check(8, e == c.k_ra8_err_invalid_arg, "no-mask rejected (0x103)");
    dn("n1", &n1_ipif);

    // Checks 9-13: unbound path with live DHCP client.
    cfg = makeCfg();
    e = c.ra8_ipif_up(&d1_ipif, &cfg);
    addr = 0xdeadbeef;
    mask = 0;
    st = c.nx_ip_address_get(&d1_ipif.ip, &addr, &mask);
    check(9, e == c.k_ra8_ok and st == c.NX_SUCCESS and addr == 0, "zero-address created unbound");
    dhcp_block = std.mem.zeroes(c.NX_DHCP);
    st = c.nx_dhcp_create(&dhcp_block, &d1_ipif.ip, @constCast("dh"));
    check(10, st == c.NX_SUCCESS, "DHCP create NX_SUCCESS");
    st = c.nx_dhcp_start(&dhcp_block);
    check(11, st == c.NX_SUCCESS, "DHCP start NX_SUCCESS");
    const slept = c.tx_thread_sleep(300);
    check(12, slept == c.TX_SUCCESS, "plain 3 s sleep survives with DHCP running");
    actual = 0;
    st = c.nx_ip_status_check(&d1_ipif.ip, c.NX_IP_ADDRESS_RESOLVED, &actual, 100);
    check(13, st == c.NX_NOT_SUCCESSFUL, "timed status check after sleep returns 0x43 clean");
    st = c.nx_dhcp_delete(&dhcp_block);
    _ = c.printf("  harness dhcp_delete -> 0x%x\n", st);
    dn("d1", &d1_ipif);

    // Check 14: facade DHCP path times out on dead link and zeroes lease.
    cfg = makeCfg();
    e = c.ra8_ipif_up(&d2_ipif, &cfg);
    var lease: c.ra8_wifi_lease_t = undefined;
    @memset(std.mem.asBytes(&lease), 0xAA);
    e = c.ra8_ipif_dhcp(&d2_ipif, &lease);
    check(
        14,
        e == c.k_ra8_err_timeout and !lease.bound and lease.ip == 0 and lease.mask == 0 and lease.gateway == 0 and lease.dhcp_server == 0,
        "DHCP path times out on the dead link, lease stays zeroed",
    );
    dn("d2", &d2_ipif);

    _ = c.printf("%d/%d PASS, %d FAIL\n", g_pass, g_pass + g_fail, g_fail);
    _ = c.fflush(c.stdout);
    std.process.exit(if (g_fail == 0) 0 else 1);
}

pub export fn tx_application_define(_: ?*anyopaque) callconv(.c) void {
    _ = c._txe_thread_create(
        &app_thread,
        @constCast("app"),
        runTests,
        0,
        &app_stack[0],
        app_stack.len,
        20,
        20,
        c.TX_NO_TIME_SLICE,
        c.TX_AUTO_START,
        @intCast(@sizeOf(c.TX_THREAD)),
    );
}

pub fn main() void {
    c.tx_kernel_enter();
}
