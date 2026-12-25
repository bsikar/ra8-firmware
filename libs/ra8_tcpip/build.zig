//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Standalone freestanding Zig 0.17.0 build graph for `ra8_tcpip`, the
//! first-party embedded IPv4/ARP/ICMP/UDP/DHCP/DNS/TCP stack replacing NetX Duo.
//! Also exports the NetX Duo C-ABI compatibility archive (`ra8_tcpip_runtime`).

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

const Deps = struct {
    fw_core: *std.Build.Module,
    fw_wifi: *std.Build.Module,
    fw_c6link: *std.Build.Module,
    ra8_hal: *std.Build.Module,
    ra8_io: *std.Build.Module,
    ra8_net_pal: *std.Build.Module,
    nt: *std.Build.Module,
    common: *std.Build.Module,
};

fn resolveDeps(b: *std.Build, target: std.Build.ResolvedTarget, optimize: std.lang.OptimizeMode) Deps {
    const nt = b.createModule(.{
        .root_source_file = b.path("src/net_types.zig"),
        .target = target,
        .optimize = optimize,
    });
    const common = b.createModule(.{
        .root_source_file = b.path("src/nx_ether_common.zig"),
        .target = target,
        .optimize = optimize,
    });
    common.addImport("net_types", nt);
    return .{
        .fw_core = b.dependency("fw_core", .{ .target = target, .optimize = optimize }).module("fw_core"),
        .fw_wifi = b.dependency("fw_wifi", .{ .target = target, .optimize = optimize }).module("fw_wifi"),
        .fw_c6link = b.dependency("fw_c6link", .{ .target = target, .optimize = optimize }).module("fw_c6link"),
        .ra8_hal = b.dependency("ra8_hal", .{ .target = target, .optimize = optimize }).module("ra8_hal"),
        .ra8_io = b.dependency("ra8_io", .{ .target = target, .optimize = optimize }).module("ra8_io"),
        .ra8_net_pal = b.dependency("ra8_net_pal", .{ .target = target, .optimize = optimize }).module("ra8_net_pal"),
        .nt = nt,
        .common = common,
    };
}

fn addDriverObject(
    b: *std.Build,
    step: *std.Build.Step,
    name: []const u8,
    src: []const u8,
    target: std.Build.ResolvedTarget,
    deps: Deps,
) void {
    const mod = b.createModule(.{
        .root_source_file = b.path(src),
        .target = target,
        .optimize = .ReleaseSmall,
        .unwind_tables = .none,
        .single_threaded = true,
    });
    mod.addImport("fw_core", deps.fw_core);
    mod.addImport("fw_wifi", deps.fw_wifi);
    mod.addImport("fw_c6link", deps.fw_c6link);
    mod.addImport("ra8_hal", deps.ra8_hal);
    mod.addImport("ra8_io", deps.ra8_io);
    mod.addImport("ra8_net_pal", deps.ra8_net_pal);
    mod.addImport("net_types", deps.nt);
    mod.addImport("nx_ether_common", deps.common);
    step.dependOn(&b.addObject(.{ .name = name, .root_module = mod }).step);
}

fn addUnitTests(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.lang.OptimizeMode,
    module: *std.Build.Module,
    nt_mod: *std.Build.Module,
    test_step: *std.Build.Step,
) void {
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = module })).step);

    const roots = [_][]const u8{
        "tests/checksum_arp_ip_test.zig",
        "tests/icmp_udp_test.zig",
        "tests/dhcp_dns_test.zig",
        "tests/virtual_net_test.zig",
        "tests/tcp_torture_test.zig",
        "tests/resilience_stress_test.zig",
        "tests/fuzz_test.zig",
    };
    for (roots) |root| {
        const test_module = b.createModule(.{
            .root_source_file = b.path(root),
            .target = target,
            .optimize = optimize,
        });
        test_module.addImport("ra8_tcpip", module);
        test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = test_module })).step);
    }

    const np_mod = b.createModule(.{
        .root_source_file = b.path("src/net_pool.zig"),
        .target = target,
        .optimize = optimize,
    });
    np_mod.addImport("net_types", nt_mod);
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = np_mod })).step);

    const net_rt_mod = b.createModule(.{
        .root_source_file = b.path("src/net_runtime.zig"),
        .target = target,
        .optimize = optimize,
    });
    net_rt_mod.addImport("ra8_tcpip", module);
    net_rt_mod.addImport("net_types", nt_mod);

    const net_sock_test_mod = b.createModule(.{
        .root_source_file = b.path("tests/host/net_sock_test.zig"),
        .target = target,
        .optimize = optimize,
    });
    net_sock_test_mod.addImport("ra8_tcpip", module);
    net_sock_test_mod.addImport("net_types", nt_mod);
    net_sock_test_mod.addImport("net_runtime", net_rt_mod);
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = net_sock_test_mod })).step);
}

fn addNetifHostTest(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.lang.OptimizeMode,
    deps: Deps,
    test_step: *std.Build.Step,
) void {
    const netif_mod = b.createModule(.{ .root_source_file = b.path("src/nx_ether_driver_netif.zig"), .target = target, .optimize = optimize });
    netif_mod.addImport("fw_core", deps.fw_core);
    netif_mod.addImport("ra8_io", deps.ra8_io);
    netif_mod.addImport("net_types", deps.nt);
    netif_mod.addImport("nx_ether_common", deps.common);

    const glue_c6_mod = b.createModule(.{ .root_source_file = b.path("src/nx_ether_driver_netif_glue_c6.zig"), .target = target, .optimize = optimize });
    glue_c6_mod.addImport("fw_core", deps.fw_core);
    glue_c6_mod.addImport("net_types", deps.nt);

    const glue_np_mod = b.createModule(.{ .root_source_file = b.path("src/nx_ether_driver_netif_glue_net_pal.zig"), .target = target, .optimize = optimize });
    glue_np_mod.addImport("fw_core", deps.fw_core);
    glue_np_mod.addImport("ra8_net_pal", deps.ra8_net_pal);
    glue_np_mod.addImport("net_types", deps.nt);

    const test_mod = b.createModule(.{ .root_source_file = b.path("tests/host/nx_ether_driver_netif_test.zig"), .target = target, .optimize = optimize });
    test_mod.addImport("fw_core", deps.fw_core);
    test_mod.addImport("ra8_io", deps.ra8_io);
    test_mod.addImport("ra8_net_pal", deps.ra8_net_pal);
    test_mod.addImport("net_types", deps.nt);
    test_mod.addImport("nx_ether_driver_netif", netif_mod);
    test_mod.addImport("glue_c6", glue_c6_mod);
    test_mod.addImport("glue_net_pal", glue_np_mod);
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = test_mod })).step);
}

fn addFreestandingChecks(b: *std.Build) void {
    const cm85_target = b.resolveTargetQuery(.{
        .cpu_arch = .thumb,
        .os_tag = .freestanding,
        .abi = .eabihf,
        .cpu_model = .{ .explicit = &std.Target.arm.cpu.cortex_m85 },
    });
    const cm85_deps = resolveDeps(b, cm85_target, .ReleaseSmall);
    const cm85_mod = b.createModule(.{ .root_source_file = b.path("src/root.zig"), .target = cm85_target, .optimize = .ReleaseSmall });
    const cm85_compat_mod = b.createModule(.{ .root_source_file = b.path("src/net_runtime.zig"), .target = cm85_target, .optimize = .ReleaseSmall });
    cm85_compat_mod.addImport("ra8_tcpip", cm85_mod);
    cm85_compat_mod.addImport("net_types", cm85_deps.nt);

    const check_freestanding = b.step("check-freestanding", "Verify freestanding Cortex-M85 compilation");
    check_freestanding.dependOn(&b.addObject(.{ .name = "ra8_tcpip_cm85_check", .root_module = cm85_mod }).step);
    check_freestanding.dependOn(&b.addObject(.{ .name = "ra8_tcpip_runtime_cm85_check", .root_module = cm85_compat_mod }).step);
    addDriverObject(b, check_freestanding, "nx_ether_driver_netif_cm85", "src/nx_ether_driver_netif.zig", cm85_target, cm85_deps);
    addDriverObject(b, check_freestanding, "nx_ether_driver_netif_glue_c6_cm85", "src/nx_ether_driver_netif_glue_c6.zig", cm85_target, cm85_deps);
    addDriverObject(b, check_freestanding, "nx_ether_driver_netif_glue_net_pal_cm85", "src/nx_ether_driver_netif_glue_net_pal.zig", cm85_target, cm85_deps);
    addDriverObject(b, check_freestanding, "nx_ether_driver_c6_cm85", "src/nx_ether_driver_c6.zig", cm85_target, cm85_deps);
    addDriverObject(b, check_freestanding, "nx_ether_driver_ra8_eth_cm85", "src/nx_ether_driver_ra8_eth.zig", cm85_target, cm85_deps);
    addDriverObject(b, check_freestanding, "ra8_ipif_cm85", "src/ra8_ipif.zig", cm85_target, cm85_deps);
    addDriverObject(b, check_freestanding, "ra8_ipif_wifi_cm85", "src/ra8_ipif_wifi.zig", cm85_target, cm85_deps);
}

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});
    const is_freestanding = target.result.os.tag == .freestanding;

    const host_deps = resolveDeps(b, target, optimize);
    const exported_nt = b.addModule("net_types", .{ .root_source_file = b.path("src/net_types.zig"), .target = target, .optimize = optimize });
    const exported_common = b.addModule("nx_ether_common", .{ .root_source_file = b.path("src/nx_ether_common.zig"), .target = target, .optimize = optimize });
    exported_common.addImport("net_types", exported_nt);

    const module = b.addModule("ra8_tcpip", .{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
    });
    const lib = b.addLibrary(.{ .name = "ra8_tcpip", .linkage = .static, .root_module = module });
    lib.bundle_compiler_rt = !is_freestanding;
    if (!is_freestanding) lib.root_module.pic = true;
    lib.link_function_sections = true;
    lib.link_data_sections = true;
    b.installArtifact(lib);
    b.step("check-lib", "Compile ra8_tcpip as a static library object").dependOn(&lib.step);

    const compat_mod = b.createModule(.{
        .root_source_file = b.path("src/net_runtime.zig"),
        .target = target,
        .optimize = optimize,
        .pic = if (!is_freestanding) true else null,
        .unwind_tables = if (is_freestanding) .none else null,
    });
    compat_mod.addImport("ra8_tcpip", module);
    compat_mod.addImport("net_types", host_deps.nt);
    const compat_lib = b.addLibrary(.{ .name = "ra8_tcpip_runtime", .linkage = .static, .root_module = compat_mod });
    compat_lib.bundle_compiler_rt = !is_freestanding;
    compat_lib.link_function_sections = true;
    compat_lib.link_data_sections = true;
    b.installArtifact(compat_lib);

    addFreestandingChecks(b);
    const test_step = b.step("test", "Run Zig ra8_tcpip unit, virtual-net, netx-compat, and fuzz tests");
    addUnitTests(b, target, optimize, module, host_deps.nt, test_step);
    if (!is_freestanding) {
        addNetifHostTest(b, target, optimize, host_deps, test_step);
        const ra8_eth_mod = b.createModule(.{ .root_source_file = b.path("src/nx_ether_driver_ra8_eth.zig"), .target = target, .optimize = optimize });
        ra8_eth_mod.addImport("fw_core", host_deps.fw_core);
        ra8_eth_mod.addImport("ra8_hal", host_deps.ra8_hal);
        ra8_eth_mod.addImport("net_types", host_deps.nt);
        ra8_eth_mod.addImport("nx_ether_common", host_deps.common);
        const ip_mod = b.createModule(.{ .root_source_file = b.path("src/net_ip.zig"), .target = target, .optimize = optimize });
        ip_mod.addImport("ra8_tcpip", module);
        ip_mod.addImport("net_types", host_deps.nt);
        const drv_test_mod = b.createModule(.{ .root_source_file = b.path("tests/host/ra8_eth_driver_test.zig"), .target = target, .optimize = optimize });
        drv_test_mod.addImport("fw_core", host_deps.fw_core);
        drv_test_mod.addImport("ra8_hal", host_deps.ra8_hal);
        drv_test_mod.addImport("net_types", host_deps.nt);
        drv_test_mod.addImport("nx_ether_driver_ra8_eth", ra8_eth_mod);
        drv_test_mod.addImport("net_ip", ip_mod);
        test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = drv_test_mod })).step);
    }
}
