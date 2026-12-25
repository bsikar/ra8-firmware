//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build graph for `fw_drv_comms`: standalone zero-dep pure-Zig library for
//! ESP32-C6 Wi-Fi bridge, reconnect/captive-portal policy, HTTP/1.1 chunked
//! keep-alive streaming client, OPDS TLS pinning, SDHI block device, LAN drop
//! server, and FAT32 reader + atomic temp-file writer. Target-agnostic module
//! export with consumer guard so external repos import it cleanly via ZON.

const std = @import("std");

pub fn build(b: *std.Build) void {
    const module = b.addModule("fw_drv_comms", .{
        .root_source_file = b.path("src/root.zig"),
    });

    if (b.dep_prefix.len != 0) return;

    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    const test_step = b.step("test", "Run Zig fw_drv_comms unit tests");

    const unit_mod = b.createModule(.{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
    });
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = unit_mod })).step);

    const roots = [_][]const u8{
        "tests/esp32_c6_test.zig",
        "tests/http_client_test.zig",
        "tests/tls_pin_test.zig",
        "tests/wifi_policy_test.zig",
        "tests/sdhi_test.zig",
        "tests/lan_server_test.zig",
        "tests/fat32_test.zig",
        "tests/fat32_atomic_test.zig",
    };
    for (roots) |root| {
        const test_mod = b.createModule(.{
            .root_source_file = b.path(root),
            .target = target,
            .optimize = optimize,
        });
        test_mod.addImport("fw_drv_comms", module);
        test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = test_mod })).step);
    }

    const m85_target = b.resolveTargetQuery(.{
        .cpu_arch = .thumb,
        .os_tag = .freestanding,
        .abi = .eabihf,
        .cpu_model = .{ .explicit = &std.Target.arm.cpu.cortex_m85 },
    });
    const m85_mod = b.createModule(.{
        .root_source_file = b.path("src/root.zig"),
        .target = m85_target,
        .optimize = .ReleaseSmall,
    });
    const m85_obj = b.addObject(.{
        .name = "fw_drv_comms_m85",
        .root_module = m85_mod,
    });
    const freestanding_step = b.step("freestanding-check", "Verify freestanding Cortex-M85 compilation");
    freestanding_step.dependOn(&m85_obj.step);
}
