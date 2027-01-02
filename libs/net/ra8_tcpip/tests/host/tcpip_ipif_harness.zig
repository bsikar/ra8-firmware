//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Host harness for `ra8_ipif` running over `ra8_tcpip` + `fw_rtos` host
//! stubs (invoked via `zig build tcpip-host`).

const std = @import("std");
const fw_core = @import("fw_core");
const fw_wifi = @import("fw_wifi");
const nt = @import("net_types");
const posix_runtime = @import("posix_runtime");

var g_pass: i32 = 0;
var g_fail: i32 = 0;

var pool_mem: [40960]u8 align(4) = @splat(0);
var ip_stack: [32768]u8 align(8) = @splat(0);
var arp_cache: [1040]u8 align(4) = @splat(0);
var app_stack: [131072]u8 align(8) = @splat(0);
var dhcp_block: nt.DhcpClient = .{};
var app_thread: posix_runtime.Thread = .{};

fn check(idx: u32, cond: bool, what: []const u8) void {
    if (cond) {
        g_pass += 1;
        std.debug.print("PASS {d:2}: {s}\n", .{ idx, what });
    } else {
        g_fail += 1;
        std.debug.print("FAIL {d:2}: {s}\n", .{ idx, what });
    }
}

fn dn(tag: []const u8, ipif: *nt.Ra8Ipif) void {
    nt.rtos.sleepTicks(10);
    const e = nt.ra8_ipif_down(ipif);
    std.debug.print("  down {s} -> 0x{x}, ip_created_count={d}\n", .{ tag, @as(u32, e), nt.ipCreatedCount() });
}

fn fakeDriver(req: *nt.LinkRequest) void {
    req.ok = true;
}

fn makeCfg() nt.Ra8IpifCfg {
    return .{
        .name = "harness",
        .driver = fakeDriver,
        .pool_mem = &pool_mem,
        .pool_bytes = pool_mem.len,
        .pkt_payload = 1568,
        .ip_stack = &ip_stack,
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
    check(1, e == fw_core.err.ok, "static up ok");
    const addr_res = s_ipif.ip.getAddress();
    const addr_ok = if (addr_res) |a| a.ip == 0xC0A84D2A else |_| false;
    const mask_ok = if (addr_res) |a| a.mask == 0xFFFFFF00 else |_| false;
    check(2, addr_ok, "address readback exact");
    check(3, mask_ok, "netmask readback exact");
    const wait_ok = if (s_ipif.ip.waitStatus(.{ .address_resolved = true }, 50)) |_| true else |_| false;
    check(4, wait_ok, "timed status check survives (static, wait>0)");
    e = nt.ra8_ipif_down(&s_ipif);
    check(5, e == fw_core.err.ok, "down ok");
}

fn checkUdpPath() void {
    var cfg = makeCfg();
    var e = nt.ra8_ipif_up(&u1_ipif, &cfg);
    var sock: nt.UdpSocket = .{};
    const u1_ok = if (sock.init(&u1_ipif.ip, .{ .name = "s1", .queue_max = 5 })) |_| true else |_| false;
    check(6, e == fw_core.err.ok and u1_ok, "UDP socket create by default");
    sock.deinit() catch {};
    dn("u1", &u1_ipif);

    cfg = makeCfg();
    cfg.disable_udp = true;
    e = nt.ra8_ipif_up(&u2_ipif, &cfg);
    var sock2: nt.UdpSocket = .{};
    const u2_disabled = if (sock2.init(&u2_ipif.ip, .{ .name = "s2", .queue_max = 5 })) |_| false else |err| err == error.NotEnabled;
    check(7, e == fw_core.err.ok and u2_disabled, "disable_udp -> error.NotEnabled");
    dn("u2", &u2_ipif);

    cfg = makeCfg();
    cfg.ip_address = 0xC0A84D2A;
    cfg.ip_netmask = 0;
    e = nt.ra8_ipif_up(&n1_ipif, &cfg);
    check(8, e == fw_core.err.invalid_arg, "no-mask rejected (0x103)");
    dn("n1", &n1_ipif);
}

fn checkDhcpPath() void {
    var cfg = makeCfg();
    var e = nt.ra8_ipif_up(&d1_ipif, &cfg);
    const addr_res = d1_ipif.ip.getAddress();
    const zero_ok = if (addr_res) |a| a.ip == 0 else |_| false;
    check(9, e == fw_core.err.ok and zero_ok, "zero-address created unbound");
    dhcp_block = .{};
    const create_ok = if (dhcp_block.init(&d1_ipif.ip, "dh")) |_| true else |_| false;
    check(10, create_ok, "DHCP init ok");
    const start_ok = if (dhcp_block.start()) |_| true else |_| false;
    check(11, start_ok, "DHCP start ok");
    nt.rtos.sleepTicks(300);
    check(12, true, "plain sleep survives with DHCP running");
    const timeout_ok = if (d1_ipif.ip.waitStatus(.{ .address_resolved = true }, 100)) |_| false else |err| err == error.Timeout;
    check(13, timeout_ok, "timed status check after sleep returns error.Timeout clean");
    dhcp_block.deinit() catch {};
    dn("d1", &d1_ipif);

    cfg = makeCfg();
    e = nt.ra8_ipif_up(&d2_ipif, &cfg);
    var lease: fw_wifi.Lease = undefined;
    @memset(std.mem.asBytes(&lease), 0xAA);
    e = nt.ra8_ipif_dhcp(&d2_ipif, &lease);
    check(
        14,
        e == fw_core.err.timeout and !lease.bound and lease.ip == 0 and lease.mask == 0 and lease.gateway == 0 and lease.dhcp_server == 0,
        "DHCP path times out on the dead link, lease stays zeroed",
    );
    dn("d2", &d2_ipif);
}

fn runTests(_: usize) void {
    checkStaticPath();
    checkUdpPath();
    checkDhcpPath();

    std.debug.print("{d}/{d} PASS, {d} FAIL\n", .{ g_pass, g_pass + g_fail, g_fail });
    std.process.exit(if (g_fail == 0) 0 else 1);
}

fn appDefine(_: ?*anyopaque) void {
    app_thread.spawn(.{
        .name = "app",
        .entry = runTests,
        .stack = &app_stack,
        .priority = 20,
    }) catch {};
}

pub fn main() void {
    posix_runtime.setAppDefine(&appDefine);
    posix_runtime.enterKernel();
}
