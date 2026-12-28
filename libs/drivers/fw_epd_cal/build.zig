//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build graph for `fw_epd_cal`: pure-Zig e-paper calibration module (no static archive).

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});
    const core_mod = b.dependency("fw_core", .{ .target = target, .optimize = optimize }).module("fw_core");

    const bench_vcom_mv = b.option(
        u16,
        "bench-vcom-mv",
        "Bench-only fallback VCOM magnitude in millivolts (refused with -Dproduction-build=true)",
    );
    const production_build = b.option(
        bool,
        "production-build",
        "Refuse the bench-vcom-mv escape hatch at compile time",
    ) orelse false;

    const build_config = b.addOptions();
    build_config.addOption(?u16, "bench_vcom_mv", bench_vcom_mv);
    build_config.addOption(bool, "production_build", production_build);

    const root_mod = b.addModule("fw_epd_cal", .{
        .imports = &.{.{ .name = "fw_core", .module = core_mod }},
        .root_source_file = b.path("src/fw_epd_cal.zig"),
        .target = target,
        .optimize = optimize,
    });
    root_mod.addOptions("build_config", build_config);

    const implementation_module = b.createModule(.{
        .root_source_file = b.path("src/internal/root.zig"),
        .target = target,
        .optimize = optimize,
    });

    const internal_tests = b.addTest(.{ .root_module = implementation_module });
    const abi_inline_tests = b.addTest(.{ .root_module = root_mod });

    const abi_test_module = b.createModule(.{
        .root_source_file = b.path("tests/abi.zig"),
        .target = target,
        .optimize = optimize,
    });
    abi_test_module.addImport("abi", root_mod);
    const abi_tests = b.addTest(.{ .root_module = abi_test_module });

    const test_step = b.step("test", "Run Zig fw_epd_cal tests");
    test_step.dependOn(&b.addRunArtifact(internal_tests).step);
    test_step.dependOn(&b.addRunArtifact(abi_tests).step);
    test_step.dependOn(&b.addRunArtifact(abi_inline_tests).step);
}
