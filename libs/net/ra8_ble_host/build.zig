//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zig freestanding package providing:
//!   - BLE host stack (`ra8_ble_host`)
//!   - Native Zig host runtime, `ra8_ble` HCI ring bridge, and `fw_c6link` HCI bridge

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

fn wireBleImports(
    b: *std.Build,
    mod: *std.Build.Module,
    target: std.Build.ResolvedTarget,
    optimize: std.lang.OptimizeMode,
    link_hal_externs: bool,
    has_rtos_runtime: bool,
) void {
    const fw_core = b.dependency("fw_core", .{ .target = target, .optimize = optimize }).module("fw_core");
    const fw_c6link = b.dependency("fw_c6link", .{ .target = target, .optimize = optimize }).module("fw_c6link");
    const c6proto_dep = b.dependency("ra8_c6proto", .{ .target = target, .optimize = optimize });
    const opts = b.addOptions();
    opts.addOption(bool, "link_hal_externs", link_hal_externs);
    opts.addOption(bool, "has_rtos_runtime", has_rtos_runtime);
    opts.addOption([]const u8, "pkg_id", if (link_hal_externs) "ra8_ble_host" else "ra8_ble_host_mock");
    mod.addOptions("ble_host_options", opts);
    mod.addImport("fw_core", fw_core);
    mod.addImport("fw_c6link", fw_c6link);
    mod.addImport("ra8_c6proto", c6proto_dep.module("ra8_c6proto"));
    if (has_rtos_runtime) {
        const fw_rtos_dep = b.dependency("fw_rtos", .{ .target = target, .optimize = optimize });
        mod.addImport("fw_rtos", fw_rtos_dep.module("fw_rtos"));
        mod.addImport("rtos_runtime", fw_rtos_dep.module("rtos_runtime"));
    }
}

fn registerFreestandingCheck(b: *std.Build) void {
    const cm85_target = b.resolveTargetQuery(.{
        .cpu_arch = .thumb,
        .os_tag = .freestanding,
        .abi = .eabihf,
        .cpu_model = .{ .explicit = &std.Target.arm.cpu.cortex_m85 },
    });
    const cm85_ble_mod = b.createModule(.{
        .root_source_file = b.path("src/root.zig"),
        .target = cm85_target,
        .optimize = .ReleaseSmall,
    });
    wireBleImports(b, cm85_ble_mod, cm85_target, .ReleaseSmall, true, true);
    const check_freestanding = b.step(
        "check-freestanding",
        "Verify freestanding Cortex-M85 compilation with zero OS/heap dependencies",
    );
    check_freestanding.dependOn(&b.addObject(.{ .name = "ra8_ble_host_cm85_check", .root_module = cm85_ble_mod }).step);
}

fn registerTests(
    b: *std.Build,
    ble_module: *std.Build.Module,
    ble_mock_module: *std.Build.Module,
) void {
    const test_step = b.step("test", "Run all ra8_ble_host unit, loopback, port, and fuzz tests");
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .name = "unit", .root_module = ble_module })).step);
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .name = "mock_hal", .root_module = ble_mock_module })).step);
}

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});

    const ble_module = b.addModule("ra8_ble_host", .{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
    });
    wireBleImports(b, ble_module, target, optimize, true, false);

    const ble_mock_module = b.createModule(.{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
    });
    wireBleImports(b, ble_mock_module, target, optimize, false, false);

    registerFreestandingCheck(b);
    registerTests(b, ble_module, ble_mock_module);
}
