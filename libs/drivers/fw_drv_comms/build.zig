//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build graph for `fw_drv_comms`: standalone Zig library for ESP32-C6 Wi-Fi
//! bridge, reconnect/captive-portal policy, HTTP/1.1 chunked/keep-alive
//! streaming client, OPDS TLS pinning, SDHI block device, LAN drop server,
//! and FAT32 reader + atomic temp-file writer.

const std = @import("std");

pub fn build(b: *std.Build) void {
    const fw_if_mod = b.dependency("if", .{}).module("fw_if");

    const module = b.addModule("fw_drv_comms", .{
        .root_source_file = b.path("src/root.zig"),
        .imports = &.{.{ .name = "fw_if", .module = fw_if_mod }},
    });

    if (b.dep_prefix.len != 0) return;

    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    const test_step = b.step("test", "Run Zig fw_drv_comms unit tests");

    const unit_mod = b.createModule(.{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{.{ .name = "fw_if", .module = fw_if_mod }},
    });
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = unit_mod })).step);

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
        .imports = &.{.{ .name = "fw_if", .module = fw_if_mod }},
    });
    const m85_obj = b.addObject(.{
        .name = "fw_drv_comms_m85",
        .root_module = m85_mod,
    });
    const freestanding_step = b.step("freestanding-check", "Verify freestanding Cortex-M85 compilation");
    freestanding_step.dependOn(&m85_obj.step);

    _ = module;
}
