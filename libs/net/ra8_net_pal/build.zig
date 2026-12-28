//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build graph for `ra8_net_pal` (pure-Zig module; no static archive).

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});
    const hooks_only = b.option(bool, "hooks_only", "Disable link-time HAL/log fallback in favor of pure-Zig Hooks") orelse false;
    const core_mod = b.dependency("fw_core", .{ .target = target, .optimize = optimize }).module("fw_core");
    const hal_mod = b.dependency("ra8_hal", .{ .target = target, .optimize = optimize }).module("ra8_hal");

    const build_options = b.addOptions();
    build_options.addOption([]const u8, "pkg", "ra8_net_pal");
    build_options.addOption(bool, "use_archive_state", false);
    build_options.addOption(bool, "hooks_only", hooks_only);

    const test_options = b.addOptions();
    test_options.addOption([]const u8, "pkg", "ra8_net_pal_test");
    test_options.addOption(bool, "use_archive_state", false);
    test_options.addOption(bool, "hooks_only", true);

    const library_module = b.addModule("ra8_net_pal", .{
        .imports = &.{
            .{ .name = "fw_core", .module = core_mod },
            .{ .name = "ra8_hal", .module = hal_mod },
        },
        .root_source_file = b.path("src/ra8_net_pal.zig"),
        .target = target,
        .optimize = optimize,
    });
    library_module.addOptions("build_config", build_options);

    const implementation_module = b.createModule(.{
        .root_source_file = b.path("src/internal/root.zig"),
        .target = target,
        .optimize = optimize,
    });
    const abi_module = b.createModule(.{
        .imports = &.{
            .{ .name = "fw_core", .module = core_mod },
            .{ .name = "ra8_hal", .module = hal_mod },
        },
        .root_source_file = b.path("src/net_pal.zig"),
        .target = target,
        .optimize = optimize,
    });
    abi_module.addOptions("build_config", test_options);

    const internal_tests = b.addTest(.{ .root_module = implementation_module });

    const abi_test_module = b.createModule(.{
        .root_source_file = b.path("tests/abi.zig"),
        .target = target,
        .optimize = optimize,
    });
    abi_test_module.addImport("abi", abi_module);
    const abi_tests = b.addTest(.{ .root_module = abi_test_module });

    const net_pal_inline_mod = b.createModule(.{
        .imports = &.{
            .{ .name = "fw_core", .module = core_mod },
            .{ .name = "ra8_hal", .module = hal_mod },
        },
        .root_source_file = b.path("src/net_pal.zig"),
        .target = target,
        .optimize = optimize,
    });
    net_pal_inline_mod.addOptions("build_config", test_options);
    const net_pal_inline_tests = b.addTest(.{ .root_module = net_pal_inline_mod });

    const facade_test_mod = b.createModule(.{
        .imports = &.{
            .{ .name = "fw_core", .module = core_mod },
            .{ .name = "ra8_hal", .module = hal_mod },
        },
        .root_source_file = b.path("src/ra8_net_pal.zig"),
        .target = target,
        .optimize = optimize,
    });
    facade_test_mod.addOptions("build_config", test_options);
    const facade_tests = b.addTest(.{ .root_module = facade_test_mod });

    const test_step = b.step("test", "Run Zig ra8_net_pal tests");
    test_step.dependOn(&b.addRunArtifact(internal_tests).step);
    test_step.dependOn(&b.addRunArtifact(abi_tests).step);
    test_step.dependOn(&b.addRunArtifact(net_pal_inline_tests).step);
    test_step.dependOn(&b.addRunArtifact(facade_tests).step);
}
