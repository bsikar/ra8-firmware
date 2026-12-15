//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Standalone freestanding Zig 0.17.0 build graph for `ra8_zig_tcpip`, the
//! first-party embedded IPv4/ARP/ICMP/UDP/DHCP/DNS/TCP stack replacing NetX Duo.
//! Also exports the NetX Duo C-ABI compatibility archive (`ra8_zig_tcpip_compat`)
//! and generated headers (`tcpip_headers`, `tcpip_host_stubs`) from `.h.in`.

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

const HeaderCopy = struct { src: []const u8, dst: []const u8 };

const tcpip_header_copies = [_]HeaderCopy{
    .{ .src = "inc/nx_api.h.in", .dst = "nx_api.h" },
    .{ .src = "inc/nx_arp.h.in", .dst = "nx_arp.h" },
    .{ .src = "inc/nx_ip.h.in", .dst = "nx_ip.h" },
    .{ .src = "inc/nx_rarp.h.in", .dst = "nx_rarp.h" },
    .{ .src = "inc/nxd_dhcp_client.h.in", .dst = "nxd_dhcp_client.h" },
    .{ .src = "inc/nx_ether_driver_c6.h.in", .dst = "nx_ether_driver_c6.h" },
    .{ .src = "inc/nx_ether_driver_netif.h.in", .dst = "nx_ether_driver_netif.h" },
    .{ .src = "inc/nx_ether_driver_ra8_eth.h.in", .dst = "nx_ether_driver_ra8_eth.h" },
    .{ .src = "inc/ra8_ipif.h.in", .dst = "ra8_ipif.h" },
    .{ .src = "inc/ra8_ipif_wifi.h.in", .dst = "ra8_ipif_wifi.h" },
};

const host_stub_copies = [_]HeaderCopy{
    .{ .src = "inc/host_stubs/nx_api.h.in", .dst = "nx_api.h" },
    .{ .src = "inc/host_stubs/nx_arp.h.in", .dst = "nx_arp.h" },
    .{ .src = "inc/host_stubs/nx_ip.h.in", .dst = "nx_ip.h" },
    .{ .src = "inc/host_stubs/nx_rarp.h.in", .dst = "nx_rarp.h" },
    .{ .src = "inc/host_stubs/tx_api.h.in", .dst = "tx_api.h" },
};

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});
    const is_freestanding = target.result.os.tag == .freestanding;

    const tcpip_hdr_wf = b.addNamedWriteFiles("tcpip_headers");
    for (tcpip_header_copies) |h| {
        _ = tcpip_hdr_wf.addCopyFile(b.path(h.src), h.dst);
    }
    const stub_wf = b.addNamedWriteFiles("tcpip_host_stubs");
    for (host_stub_copies) |h| {
        _ = stub_wf.addCopyFile(b.path(h.src), h.dst);
    }
    const drv_hdr_wf = b.addNamedWriteFiles("tcpip_driver_headers");
    for (tcpip_header_copies[5..]) |h| {
        _ = drv_hdr_wf.addCopyFile(b.path(h.src), h.dst);
    }

    const module = b.addModule("ra8_zig_tcpip", .{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
    });

    const lib_step = b.step("check-lib", "Compile ra8_zig_tcpip as a static library object");
    const lib = b.addLibrary(.{
        .name = "ra8_zig_tcpip",
        .linkage = .static,
        .root_module = module,
    });
    lib.bundle_compiler_rt = !is_freestanding;
    if (!is_freestanding) lib.root_module.pic = true;
    lib.link_function_sections = true;
    lib.link_data_sections = true;
    b.installArtifact(lib);
    lib_step.dependOn(&lib.step);

    const compat_mod = b.createModule(.{
        .root_source_file = b.path("src/compat_root.zig"),
        .target = target,
        .optimize = optimize,
        .pic = if (!is_freestanding) true else null,
        .unwind_tables = if (is_freestanding) .none else null,
    });
    compat_mod.addImport("ra8_zig_tcpip", module);
    const compat_lib = b.addLibrary(.{
        .name = "ra8_zig_tcpip_compat",
        .linkage = .static,
        .root_module = compat_mod,
    });
    compat_lib.bundle_compiler_rt = !is_freestanding;
    compat_lib.link_function_sections = true;
    compat_lib.link_data_sections = true;
    b.installArtifact(compat_lib);

    const cm85_target = b.resolveTargetQuery(.{
        .cpu_arch = .thumb,
        .os_tag = .freestanding,
        .abi = .eabihf,
        .cpu_model = .{ .explicit = &std.Target.arm.cpu.cortex_m85 },
    });
    const cm85_mod = b.createModule(.{
        .root_source_file = b.path("src/root.zig"),
        .target = cm85_target,
        .optimize = .ReleaseSmall,
    });
    const cm85_compat_mod = b.createModule(.{
        .root_source_file = b.path("src/compat_root.zig"),
        .target = cm85_target,
        .optimize = .ReleaseSmall,
    });
    cm85_compat_mod.addImport("ra8_zig_tcpip", cm85_mod);
    const check_freestanding = b.step("check-freestanding", "Verify freestanding Cortex-M85 compilation");
    check_freestanding.dependOn(&b.addObject(.{ .name = "ra8_zig_tcpip_cm85_check", .root_module = cm85_mod }).step);
    check_freestanding.dependOn(&b.addObject(.{ .name = "ra8_zig_tcpip_compat_cm85_check", .root_module = cm85_compat_mod }).step);

    const test_step = b.step("test", "Run Zig ra8_zig_tcpip unit, virtual-net, netx-compat, and fuzz tests");
    const roots = [_][]const u8{
        "tests/packet_pool_test.zig",
        "tests/checksum_arp_ip_test.zig",
        "tests/icmp_udp_test.zig",
        "tests/dhcp_dns_test.zig",
        "tests/tcp_test.zig",
        "tests/virtual_net_test.zig",
        "tests/fuzz_test.zig",
    };
    for (roots) |root| {
        const test_module = b.createModule(.{
            .root_source_file = b.path(root),
            .target = target,
            .optimize = optimize,
        });
        test_module.addImport("ra8_zig_tcpip", module);
        test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = test_module })).step);
    }

    const np_mod = b.createModule(.{ .root_source_file = b.path("src/netx_compat_pool.zig"), .target = target, .optimize = optimize });
    const n_test_mod = b.createModule(.{ .root_source_file = b.path("tests/netx_compat_test.zig"), .target = target, .optimize = optimize });
    n_test_mod.addImport("netx_compat_pool", np_mod);
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = n_test_mod })).step);

    if (!is_freestanding) {
        addNetifHostTest(b, target, optimize, drv_hdr_wf.getDirectory(), stub_wf.getDirectory(), test_step);
    }
}

fn addNetifHostTest(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.lang.OptimizeMode,
    hdr_dir: std.Build.LazyPath,
    stub_dir: std.Build.LazyPath,
    test_step: *std.Build.Step,
) void {
    const translate_c = b.lazyImport(@This(), "translate_c") orelse return;
    const tc_dep = b.lazyDependency("translate_c", .{}) orelse return;
    const wf = b.addWriteFiles();
    const header = wf.add("nx_ether_netif_host_c.h",
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "tx_api.h"
        \\#include "nx_ether_driver_netif.h"
        \\#include "nx_api.h"
        \\#include "nx_arp.h"
        \\#include "nx_ip.h"
        \\#include "nx_rarp.h"
        \\#include "ra8_attributes.h"
        \\#include "ra8_err.h"
        \\#include "ra8_net_pal.h"
        \\
    );
    const translator: translate_c.Translator = .init(tc_dep, .{
        .c_source_file = header,
        .target = target,
        .optimize = optimize,
        .link_libc = true,
    });
    translator.defineCMacro("static_assert", "_Static_assert");
    translator.defineCMacro("alignas", "_Alignas");
    translator.defineCMacro("alignof", "_Alignof");
    translator.defineCMacro("nullptr", "((void*)0)");
    translator.addIncludePath(stub_dir);
    translator.addIncludePath(hdr_dir);
    translator.addIncludePath(b.path("../../libs/ra8_core/inc"));
    translator.addIncludePath(b.path("../../libs/ra8_io/inc"));
    translator.addIncludePath(b.path("../../libs/ra8_net_pal/inc"));

    const netif_mod = b.createModule(.{ .root_source_file = b.path("src/nx_ether_driver_netif.zig"), .target = target, .optimize = optimize });
    netif_mod.addImport("c", translator.mod);
    const glue_c6_mod = b.createModule(.{ .root_source_file = b.path("src/nx_ether_driver_netif_glue_c6.zig"), .target = target, .optimize = optimize });
    glue_c6_mod.addImport("c", translator.mod);
    const glue_np_mod = b.createModule(.{ .root_source_file = b.path("src/nx_ether_driver_netif_glue_net_pal.zig"), .target = target, .optimize = optimize });
    glue_np_mod.addImport("c", translator.mod);
    const test_mod = b.createModule(.{ .root_source_file = b.path("tests/host/nx_ether_driver_netif_test.zig"), .target = target, .optimize = optimize });
    test_mod.addImport("c", translator.mod);
    test_mod.addImport("nx_ether_driver_netif", netif_mod);
    test_mod.addImport("glue_c6", glue_c6_mod);
    test_mod.addImport("glue_net_pal", glue_np_mod);
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = test_mod })).step);
}
