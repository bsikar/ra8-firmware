//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build graph for `espresso_net`: pure-Zig freestanding RA8D2 Cortex-M85
//! HTTP/1.1 Web UI, MQTT/Home Assistant auto-discovery, NTP->VBATT RTC sync,
//! and dual-chip (RA8D2 MRAM A/B + ESP32-C6 co-processor) OTA services (RA8FW-2086).

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});

    const tcpip_dep = b.dependency("ra8_tcpip", .{
        .target = target,
        .optimize = optimize,
    });
    const ra8_tcpip_mod = tcpip_dep.module("ra8_tcpip");

    const net_mod = b.addModule("espresso_net", .{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{
            .{ .name = "ra8_tcpip", .module = ra8_tcpip_mod },
        },
    });

    const unit_tests = b.addTest(.{ .root_module = net_mod });
    const test_step = b.step("test", "Run host unit tests for espresso_net");
    test_step.dependOn(&b.addRunArtifact(unit_tests).step);

    const cm85_target = b.resolveTargetQuery(.{
        .cpu_arch = .thumb,
        .os_tag = .freestanding,
        .abi = .eabihf,
        .cpu_model = .{ .explicit = &std.Target.arm.cpu.cortex_m85 },
    });
    const cm85_tcpip = b.dependency("ra8_tcpip", .{
        .target = cm85_target,
        .optimize = .ReleaseSmall,
    }).module("ra8_tcpip");

    const cm85_mod = b.createModule(.{
        .root_source_file = b.path("src/root.zig"),
        .target = cm85_target,
        .optimize = .ReleaseSmall,
        .imports = &.{
            .{ .name = "ra8_tcpip", .module = cm85_tcpip },
        },
    });
    const cm85_obj = b.addObject(.{
        .name = "espresso_net_cm85_check",
        .root_module = cm85_mod,
    });
    const check_step = b.step(
        "check-freestanding",
        "Verify freestanding Cortex-M85 compilation of espresso_net",
    );
    check_step.dependOn(&cm85_obj.step);
}
