//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build graph for Zig `ra8_dfu_device` (no static archive).

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});
    const dfu_mod = b.dependency("ra8_dfu", .{ .target = target, .optimize = optimize }).module("ra8_dfu");
    const hal_mod = b.dependency("ra8_hal", .{ .target = target, .optimize = optimize }).module("ra8_hal");
    const usb_core_dep = b.dependency("ra8_usb_core", .{ .target = target, .optimize = optimize });
    const usb_rt_mod = usb_core_dep.module("ra8_usb_core_runtime");
    const usb_dcd_mod = usb_core_dep.module("ra8_usb_dcd");

    const device = b.createModule(.{
        .root_source_file = b.path("src/internal/device.zig"),
        .target = target,
        .optimize = optimize,
    });
    const usb_stack = b.createModule(.{
        .root_source_file = b.path("src/internal/usb_stack.zig"),
        .target = target,
        .optimize = optimize,
    });
    usb_stack.addImport("ra8_usb_core_runtime", usb_rt_mod);
    device.addImport("usb_stack", usb_stack);

    const abi = b.createModule(.{
        .root_source_file = b.path("src/device.zig"),
        .target = target,
        .optimize = optimize,
    });
    abi.addImport("device", device);
    abi.addImport("usb_stack", usb_stack);
    abi.addImport("ra8_dfu", dfu_mod);
    abi.addImport("ra8_hal", hal_mod);
    abi.addImport("ra8_usb_dcd", usb_dcd_mod);

    const root_module = b.addModule("ra8_dfu_device", .{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
    });
    root_module.addImport("device_api", abi);
    root_module.addImport("device", device);

    const abi_tests = b.addTest(.{ .root_module = abi });

    const test_step = b.step("test", "Run Zig ra8_dfu_device tests");
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = device })).step);
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = usb_stack })).step);
    test_step.dependOn(&b.addRunArtifact(abi_tests).step);
}
