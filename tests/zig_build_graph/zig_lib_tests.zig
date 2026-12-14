//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Wires migrated-library `test` steps whose redundant host C test suites were
//! deleted (RA8FW-1563) into the root `test-zig` step so `zig build test`
//! preserves full coverage across every affected library.

const std = @import("std");

const zig_only_test_deps = [_][]const u8{
    "ra8_app",
    "ra8_ui",
    "ra8_widget",
    "ra8_gfx",
    "ra8_mpu",
    "ra8_net_pal",
    "ra8_ota",
    "ra8_wifi",
    "ra8_usb_pal",
    "ra8_sdmmc_spi",
    "if",
    "ra8_batt",
    "ra8_xml",
    "ra8_num",
    "ra8_lsm6dso",
    "ra8_ov5640",
    "ra8_touch_cal",
    "ra8_audio",
    "ra8_wdt_supervisor",
    "ra8_modem_at",
    "ra8_camera",
    "ra8_display_pal",
    "ra8_ftl",
    "ra8_box_pair_zig",
    "ra8_zig_npu",
    "ra8_zig_levelx",
    "ra8_zig_tls",
    "ra8_zig_c6proto",
};

/// Wire `test` steps for the Zig-only-tested slice archives and all migrated
/// libraries whose duplicated C suites were removed.
pub fn wire(
    b: *std.Build,
    zig_test_step: *std.Build.Step,
    target: std.Build.ResolvedTarget,
    optimize: std.builtin.OptimizeMode,
    production_build: bool,
) void {
    const slice_zig_only = [_]struct {
        dep: []const u8,
        artifact: []const u8,
        has_production_build: bool = false,
    }{
        .{ .dep = "ra8_box", .artifact = "ra8_box" },
        .{ .dep = "ra8_power_profile", .artifact = "ra8_power_profile" },
        .{ .dep = "ra8_epd_cal", .artifact = "ra8_epd_cal", .has_production_build = true },
        .{ .dep = "ra8_fmt", .artifact = "ra8_fmt" },
        .{ .dep = "ra8_translate", .artifact = "ra8_translate" },
    };

    for (slice_zig_only) |entry| {
        const dep = if (entry.has_production_build)
            b.dependency(entry.dep, .{
                .target = target,
                .optimize = optimize,
                .@"production-build" = production_build,
            })
        else
            b.dependency(entry.dep, .{
                .target = target,
                .optimize = optimize,
            });
        b.installArtifact(dep.artifact(entry.artifact));
        zig_test_step.dependOn(&dep.builder.top_level_steps.get("test").?.step);
    }

    for (zig_only_test_deps) |dep_name| {
        const dep = b.dependency(dep_name, .{});
        zig_test_step.dependOn(&dep.builder.top_level_steps.get("test").?.step);
    }
}
