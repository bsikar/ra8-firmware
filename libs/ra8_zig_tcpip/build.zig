//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Standalone freestanding Zig 0.17.0 build graph for `ra8_zig_tcpip`, the
//! first-party embedded IPv4/ARP/ICMP/UDP/DHCP/DNS/TCP stack replacing NetX Duo.
//! Zero heap allocation; all packet pools, tables, and socket buffers are static.

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});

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
    lib.bundle_compiler_rt = lib.root_module.resolved_target.?.result.os.tag != .freestanding;
    lib.root_module.pic = true;
    b.installArtifact(lib);
    lib_step.dependOn(&lib.step);

    const test_step = b.step("test", "Run Zig ra8_zig_tcpip unit, virtual-net, and fuzz tests");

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
        const tests = b.addTest(.{ .root_module = test_module });
        test_step.dependOn(&b.addRunArtifact(tests).step);
    }
}
