//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig freestanding package for `ra8_tcpip`:
//!   - Core IPv4/IPv6/ARP/NDP/ICMP/UDP/DHCP/DNS/TCP/HTTP/WS/MQTT/mDNS/SNTP stack
//!   - Unified NetX-compatible runtime, `ra8_ipif`, and Ethernet/C6/netif drivers

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

const Modules = struct {
    stack: *std.Build.Module,
    nt: *std.Build.Module,
    root: *std.Build.Module,
    fw_core: *std.Build.Module,
    ra8_hal: *std.Build.Module,
    ra8_io: *std.Build.Module,
    ra8_net_pal: *std.Build.Module,
};

fn buildModules(b: *std.Build, target: std.Build.ResolvedTarget, optimize: std.lang.OptimizeMode, public: bool, pal_hooks_only: bool) Modules {
    const fw_core = b.dependency("fw_core", .{ .target = target, .optimize = optimize }).module("fw_core");
    const fw_wifi = b.dependency("fw_wifi", .{ .target = target, .optimize = optimize }).module("fw_wifi");
    const fw_c6link = b.dependency("fw_c6link", .{ .target = target, .optimize = optimize }).module("fw_c6link");
    const c6proto_dep = b.dependency("ra8_c6proto", .{ .target = target, .optimize = optimize });
    const ra8_hal = b.dependency("ra8_hal", .{ .target = target, .optimize = optimize }).module("ra8_hal");
    const ra8_io = b.dependency("ra8_io", .{ .target = target, .optimize = optimize }).module("ra8_io");
    const ra8_net_pal = b.dependency("ra8_net_pal", .{ .target = target, .optimize = optimize, .hooks_only = pal_hooks_only }).module("ra8_net_pal");

    const stack = b.createModule(.{
        .root_source_file = b.path("src/stack_root.zig"),
        .target = target,
        .optimize = optimize,
    });
    const nt = if (public)
        b.addModule("net_types", .{
            .root_source_file = b.path("src/net_types.zig"),
            .target = target,
            .optimize = optimize,
        })
    else
        b.createModule(.{
            .root_source_file = b.path("src/net_types.zig"),
            .target = target,
            .optimize = optimize,
        });
    nt.addImport("ra8_tcpip_stack", stack);
    nt.addImport("tx_types", c6proto_dep.module("tx_types"));
    nt.addImport("ra8_c6proto", c6proto_dep.module("ra8_c6proto"));
    nt.addImport("fw_core", fw_core);
    nt.addImport("fw_wifi", fw_wifi);
    nt.addImport("fw_c6link", fw_c6link);
    nt.addImport("ra8_hal", ra8_hal);
    nt.addImport("ra8_io", ra8_io);
    nt.addImport("ra8_net_pal", ra8_net_pal);

    const root = if (public)
        b.addModule("ra8_tcpip", .{
            .root_source_file = b.path("src/root.zig"),
            .target = target,
            .optimize = optimize,
        })
    else
        b.createModule(.{
            .root_source_file = b.path("src/root.zig"),
            .target = target,
            .optimize = optimize,
        });
    root.addImport("ra8_tcpip_stack", stack);
    root.addImport("net_types", nt);

    return .{
        .stack = stack,
        .nt = nt,
        .root = root,
        .fw_core = fw_core,
        .ra8_hal = ra8_hal,
        .ra8_io = ra8_io,
        .ra8_net_pal = ra8_net_pal,
    };
}

fn addFreestandingChecks(b: *std.Build) void {
    const cm85_target = b.resolveTargetQuery(.{
        .cpu_arch = .thumb,
        .os_tag = .freestanding,
        .abi = .eabihf,
        .cpu_model = .{ .explicit = &std.Target.arm.cpu.cortex_m85 },
    });
    const mods = buildModules(b, cm85_target, .ReleaseSmall, false, false);
    const check_step = b.step(
        "check-freestanding",
        "Verify freestanding Cortex-M85 compilation of ra8_tcpip stack, runtime, and drivers",
    );
    check_step.dependOn(&b.addObject(.{ .name = "ra8_tcpip_cm85_check", .root_module = mods.root }).step);
    check_step.dependOn(&b.addObject(.{ .name = "ra8_tcpip_nt_cm85_check", .root_module = mods.nt }).step);
}

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});
    const is_freestanding = target.result.os.tag == .freestanding;

    const mods = buildModules(b, target, optimize, true, false);

    addFreestandingChecks(b);
    const test_step = b.step("test", "Run Zig ra8_tcpip unit, virtual-net, netx-compat, and fuzz tests");
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = mods.stack })).step);

    const roots = [_][]const u8{
        "tests/checksum_arp_ip.zig",
        "tests/icmp_udp.zig",
        "tests/dhcp_dns.zig",
        "tests/virtual_net.zig",
        "tests/tcp_torture.zig",
        "tests/resilience_stress.zig",
        "tests/fuzz.zig",
    };
    for (roots) |root| {
        const test_module = b.createModule(.{
            .root_source_file = b.path(root),
            .target = target,
            .optimize = optimize,
        });
        test_module.addImport("ra8_tcpip", mods.root);
        test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = test_module })).step);
    }

    if (!is_freestanding) {
        const test_mods = buildModules(b, target, optimize, false, true);
        const net_sock_test_mod = b.createModule(.{
            .root_source_file = b.path("tests/host/net_sock.zig"),
            .target = target,
            .optimize = optimize,
        });
        net_sock_test_mod.addImport("ra8_tcpip", mods.root);
        net_sock_test_mod.addImport("net_types", mods.nt);
        test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = net_sock_test_mod })).step);

        const netif_test_mod = b.createModule(.{
            .root_source_file = b.path("tests/host/nx_ether_driver_netif.zig"),
            .target = target,
            .optimize = optimize,
        });
        netif_test_mod.addImport("fw_core", mods.fw_core);
        netif_test_mod.addImport("ra8_io", mods.ra8_io);
        netif_test_mod.addImport("ra8_net_pal", test_mods.ra8_net_pal);
        netif_test_mod.addImport("net_types", test_mods.nt);
        test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = netif_test_mod })).step);

        const drv_test_mod = b.createModule(.{
            .root_source_file = b.path("tests/host/ra8_eth_driver.zig"),
            .target = target,
            .optimize = optimize,
        });
        drv_test_mod.addImport("fw_core", mods.fw_core);
        drv_test_mod.addImport("ra8_hal", mods.ra8_hal);
        drv_test_mod.addImport("net_types", mods.nt);
        test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = drv_test_mod })).step);
    }
}
