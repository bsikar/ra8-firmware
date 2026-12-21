//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Host harness for `ra8_ipif` running over the vendored NetX Duo + ThreadX
//! Linux port (invoked via `zig build tcpip-host`, alias `netxduo-host`).

const std = @import("std");
const fw_core = @import("fw_core");
const fw_wifi = @import("fw_wifi");
const nt = @import("net_types");

extern fn printf(fmt: [*:0]const u8, ...) callconv(.c) i32;
extern fn fflush(stream: ?*anyopaque) callconv(.c) i32;
extern fn ra8_ipif_dhcp(ipif: ?*nt.Ra8Ipif, out: ?*fw_wifi.Lease) callconv(.c) u16;
extern var _nx_ip_created_count: nt.ULONG;

var g_pass: i32 = 0;
var g_fail: i32 = 0;

var pool_mem: [40960]u8 align(4) = @splat(0);
var ip_stack: [32768]u8 align(8) = @splat(0);
var arp_cache: [1040]u8 align(4) = @splat(0);
var app_stack: [131072]u8 align(8) = @splat(0);
var dhcp_block: nt.NxDhcp = .{};
var app_thread: nt.TxThread = .{};

fn check(idx: i32, cond: bool, what: [*:0]const u8) void {
    if (cond) {
        g_pass += 1;
        _ = printf("PASS %2d: %s\n", idx, what);
    } else {
        g_fail += 1;
        _ = printf("FAIL %2d: %s\n", idx, what);
        _ = fflush(null);
    }
}

fn dn(tag: [*:0]const u8, ipif: *nt.Ra8Ipif) void {
    _ = nt._tx_thread_sleep(10);
    const e = nt.ra8_ipif_down(ipif);
    _ = printf("  down %s -> 0x%x, ip_created_count=%lu\n", tag, @as(u32, e), _nx_ip_created_count);
}

fn fakeDriver(req_opt: ?*nt.NxIpDriver) callconv(.c) void {
    if (req_opt) |req| {
        req.nx_ip_driver_status = nt.NX_SUCCESS;
    }
}

fn makeCfg() nt.Ra8IpifCfg {
    return .{
        .name = "harness",
        .driver = fakeDriver,
        .pool_mem = &pool_mem[0],
        .pool_bytes = pool_mem.len,
        .pkt_payload = 1568,
        .ip_stack = &ip_stack[0],
        .ip_stack_bytes = ip_stack.len,
        .ip_prio = 31,
        .arp_cache = &arp_cache[0],
        .arp_bytes = arp_cache.len,
        .enable_tcp = false,
        .disable_udp = false,
        .dhcp_wait_ms = 2000,
    };
}

var s_ipif: nt.Ra8Ipif = .{};
var u1_ipif: nt.Ra8Ipif = .{};
var u2_ipif: nt.Ra8Ipif = .{};
var n1_ipif: nt.Ra8Ipif = .{};
var d1_ipif: nt.Ra8Ipif = .{};
var d2_ipif: nt.Ra8Ipif = .{};

fn checkStaticPath() void {
    var cfg = makeCfg();
    cfg.ip_address = 0xC0A84D2A;
    cfg.ip_netmask = 0xFFFFFF00;
    var e = nt.ra8_ipif_up(&s_ipif, &cfg);
    check(1, e == fw_core.err.k_ra8_ok, "static up ok");
    var addr: nt.ULONG = 0;
    var mask: nt.ULONG = 0;
    var st = nt.nx_ip_address_get(&s_ipif.ip, &addr, &mask);
    check(2, st == nt.NX_SUCCESS and addr == 0xC0A84D2A, "address readback exact");
    check(3, mask == 0xFFFFFF00, "netmask readback exact");
    var actual: nt.ULONG = 0;
    st = nt.nx_ip_status_check(&s_ipif.ip, nt.NX_IP_ADDRESS_RESOLVED, &actual, 50);
    check(4, st == nt.NX_SUCCESS, "timed status check survives (static, wait>0)");
    e = nt.ra8_ipif_down(&s_ipif);
    check(5, e == fw_core.err.k_ra8_ok, "down ok");
}

fn checkUdpPath() void {
    var cfg = makeCfg();
    var e = nt.ra8_ipif_up(&u1_ipif, &cfg);
    var sock: nt.NxUdpSocket = .{};
    var st = nt._nxe_udp_socket_create(&u1_ipif.ip, &sock, @constCast("s1"), nt.NX_IP_NORMAL, nt.NX_FRAGMENT_OKAY, 0x80, 5, @intCast(@sizeOf(nt.NxUdpSocket)));
    check(6, e == fw_core.err.k_ra8_ok and st == nt.NX_SUCCESS, "UDP socket create by default");
    _ = nt.nx_udp_socket_delete(&sock);
    dn("u1", &u1_ipif);

    cfg = makeCfg();
    cfg.disable_udp = true;
    e = nt.ra8_ipif_up(&u2_ipif, &cfg);
    var sock2: nt.NxUdpSocket = .{};
    st = nt._nxe_udp_socket_create(&u2_ipif.ip, &sock2, @constCast("s2"), nt.NX_IP_NORMAL, nt.NX_FRAGMENT_OKAY, 0x80, 5, @intCast(@sizeOf(nt.NxUdpSocket)));
    check(7, e == fw_core.err.k_ra8_ok and st == nt.NX_NOT_ENABLED, "disable_udp -> NX_NOT_ENABLED");
    dn("u2", &u2_ipif);

    cfg = makeCfg();
    cfg.ip_address = 0xC0A84D2A;
    cfg.ip_netmask = 0;
    e = nt.ra8_ipif_up(&n1_ipif, &cfg);
    check(8, e == fw_core.err.k_ra8_err_invalid_arg, "no-mask rejected (0x103)");
    dn("n1", &n1_ipif);
}

fn checkDhcpPath() void {
    var cfg = makeCfg();
    var e = nt.ra8_ipif_up(&d1_ipif, &cfg);
    var addr: nt.ULONG = 0xdeadbeef;
    var mask: nt.ULONG = 0;
    var st = nt.nx_ip_address_get(&d1_ipif.ip, &addr, &mask);
    check(9, e == fw_core.err.k_ra8_ok and st == nt.NX_SUCCESS and addr == 0, "zero-address created unbound");
    dhcp_block = .{};
    st = nt.nx_dhcp_create(&dhcp_block, &d1_ipif.ip, @constCast("dh"));
    check(10, st == nt.NX_SUCCESS, "DHCP create NX_SUCCESS");
    st = nt.nx_dhcp_start(&dhcp_block);
    check(11, st == nt.NX_SUCCESS, "DHCP start NX_SUCCESS");
    const slept = nt._tx_thread_sleep(300);
    check(12, slept == nt.TX_SUCCESS, "plain 3 s sleep survives with DHCP running");
    var actual: nt.ULONG = 0;
    st = nt.nx_ip_status_check(&d1_ipif.ip, nt.NX_IP_ADDRESS_RESOLVED, &actual, 100);
    check(13, st == nt.NX_NOT_SUCCESSFUL, "timed status check after sleep returns 0x43 clean");
    st = nt.nx_dhcp_delete(&dhcp_block);
    _ = printf("  harness dhcp_delete -> 0x%x\n", st);
    dn("d1", &d1_ipif);

    cfg = makeCfg();
    e = nt.ra8_ipif_up(&d2_ipif, &cfg);
    var lease: fw_wifi.Lease = undefined;
    @memset(std.mem.asBytes(&lease), 0xAA);
    e = ra8_ipif_dhcp(&d2_ipif, &lease);
    check(
        14,
        e == fw_core.err.k_ra8_err_timeout and !lease.bound and lease.ip == 0 and lease.mask == 0 and lease.gateway == 0 and lease.dhcp_server == 0,
        "DHCP path times out on the dead link, lease stays zeroed",
    );
    dn("d2", &d2_ipif);
}

fn runTests(_: nt.ULONG) callconv(.c) void {
    checkStaticPath();
    checkUdpPath();
    checkDhcpPath();

    _ = printf("%d/%d PASS, %d FAIL\n", g_pass, g_pass + g_fail, g_fail);
    _ = fflush(null);
    std.process.exit(if (g_fail == 0) 0 else 1);
}

pub export fn tx_application_define(_: ?*anyopaque) callconv(.c) void {
    _ = nt._txe_thread_create(
        &app_thread,
        @constCast("app"),
        runTests,
        0,
        &app_stack[0],
        app_stack.len,
        20,
        20,
        nt.TX_NO_TIME_SLICE,
        nt.TX_AUTO_START,
        @intCast(@sizeOf(nt.TxThread)),
    );
}

pub fn main() void {
    nt._tx_initialize_kernel_enter();
}
