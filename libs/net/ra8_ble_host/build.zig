//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig freestanding package providing:
//!   - First-party BLE host stack (`ra8_ble_host`)
//!   - NimBLE runtime, static SRAM pool, ThreadX NPL, `ra8_ble` & `fw_c6link` HCI bridges

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

fn wireBleImports(
    b: *std.Build,
    mod: *std.Build.Module,
    target: std.Build.ResolvedTarget,
    optimize: std.lang.OptimizeMode,
    link_hal_externs: bool,
) void {
    const fw_core = b.dependency("fw_core", .{ .target = target, .optimize = optimize }).module("fw_core");
    const fw_c6link = b.dependency("fw_c6link", .{ .target = target, .optimize = optimize }).module("fw_c6link");
    const c6proto_dep = b.dependency("ra8_c6proto", .{ .target = target, .optimize = optimize });
    const opts = b.addOptions();
    opts.addOption(bool, "link_hal_externs", link_hal_externs);
    opts.addOption([]const u8, "pkg_id", if (link_hal_externs) "ra8_ble_host" else "ra8_ble_host_mock");
    mod.addOptions("ble_host_options", opts);
    mod.addImport("fw_core", fw_core);
    mod.addImport("fw_c6link", fw_c6link);
    mod.addImport("ra8_c6proto", c6proto_dep.module("ra8_c6proto"));
    mod.addImport("tx_types", c6proto_dep.module("tx_types"));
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
    wireBleImports(b, cm85_ble_mod, cm85_target, .ReleaseSmall, true);
    const check_freestanding = b.step(
        "check-freestanding",
        "Verify freestanding Cortex-M85 compilation with zero OS/heap dependencies",
    );
    check_freestanding.dependOn(&b.addObject(.{ .name = "ra8_ble_host_cm85_check", .root_module = cm85_ble_mod }).step);
}

fn registerTests(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.lang.OptimizeMode,
    ble_module: *std.Build.Module,
    ble_mock_module: *std.Build.Module,
    c6proto_mod: *std.Build.Module,
) void {
    const test_step = b.step("test", "Run all ra8_ble_host unit, loopback, port, and fuzz tests");
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .name = "unit", .root_module = ble_module })).step);

    const suites = [_]struct { name: []const u8, root: []const u8, mock_hal: bool }{
        .{ .name = "att_gatt", .root = "tests/att_gatt.zig", .mock_hal = false },
        .{ .name = "loopback", .root = "tests/loopback.zig", .mock_hal = false },
        .{ .name = "conformance_torture", .root = "tests/conformance_torture.zig", .mock_hal = false },
        .{ .name = "fuzz", .root = "tests/fuzz.zig", .mock_hal = false },
        .{ .name = "nimble_port", .root = "tests/nimble_port.zig", .mock_hal = true },
        .{ .name = "ble_runtime", .root = "tests/runtime.zig", .mock_hal = true },
        .{ .name = "ble_hci_ra8_ble", .root = "tests/ble_hci_ra8_ble.zig", .mock_hal = true },
    };
    for (suites) |suite| {
        const test_mod = b.createModule(.{
            .root_source_file = b.path(suite.root),
            .target = target,
            .optimize = optimize,
        });
        test_mod.addImport("ra8_ble_host", if (suite.mock_hal) ble_mock_module else ble_module);
        test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .name = suite.name, .root_module = test_mod })).step);
    }

    const c6_bridge_mod = b.createModule(.{
        .root_source_file = b.path("tests/c6proto_bridge.zig"),
        .target = target,
        .optimize = optimize,
    });
    c6_bridge_mod.addImport("ra8_ble_host", ble_module);
    c6_bridge_mod.addImport("ra8_c6proto", c6proto_mod);
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .name = "c6proto_bridge", .root_module = c6_bridge_mod })).step);
}

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});

    const c6proto_dep = b.dependency("ra8_c6proto", .{ .target = target, .optimize = optimize });
    const ble_module = b.addModule("ra8_ble_host", .{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
    });
    wireBleImports(b, ble_module, target, optimize, true);

    const ble_mock_module = b.createModule(.{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
    });
    wireBleImports(b, ble_mock_module, target, optimize, false);

    registerFreestandingCheck(b);
    registerTests(b, target, optimize, ble_module, ble_mock_module, c6proto_dep.module("ra8_c6proto"));
}
