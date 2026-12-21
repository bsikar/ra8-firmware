//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Wires migrated-library `test` steps whose redundant host C test suites were
//! deleted (RA8FW-1563) into the root `test-zig` step so `zig build test`
//! preserves full coverage across every affected library.

const std = @import("std");
const workspace = @import("workspace/all.zig");

const zig_only_test_deps = [_][]const u8{
    "fw_app",
    "fw_ui",
    "fw_widget",
    "fw_gfx",
    "ra8_mpu",
    "ra8_net_pal",
    "fw_ota",
    "fw_wifi",
    "ra8_usb_pal",
    "ra8_sdmmc_spi",
    "if",
    "fw_batt",
    "fw_xml",
    "fw_num",
    "fw_lsm6dso",
    "fw_ov5640",
    "fw_touch_cal",
    "fw_audio",
    "fw_wdt_supervisor",
    "fw_modem_at",
    "fw_camera",
    "ra8_display_pal",
    "fw_ftl",
    "ra8_box_pair_zig",
    "fw_npu",
    "ra8_wear_level",
    "fw_tls",
    "ra8_c6proto",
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
        .{ .dep = "fw_box", .artifact = "fw_box" },
        .{ .dep = "fw_power_profile", .artifact = "fw_power_profile" },
        .{ .dep = "fw_epd_cal", .artifact = "fw_epd_cal", .has_production_build = true },
        .{ .dep = "fw_fmt", .artifact = "fw_fmt" },
        .{ .dep = "fw_translate", .artifact = "fw_translate" },
    };

    for (slice_zig_only) |entry| {
        const dep = if (entry.has_production_build)
            workspace.dependency(b, entry.dep, .{
                .target = target,
                .optimize = optimize,
                .production_build = production_build,
            })
        else
            workspace.dependency(b, entry.dep, .{
                .target = target,
                .optimize = optimize,
            });
        b.installArtifact(dep.artifact(entry.artifact));
        zig_test_step.dependOn(dep.step("test"));
    }

    for (zig_only_test_deps) |dep_name| {
        const dep = workspace.dependency(b, dep_name, .{});
        zig_test_step.dependOn(dep.step("test"));
    }
}
