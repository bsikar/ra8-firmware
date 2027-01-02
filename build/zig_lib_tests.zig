//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Wires unit test suites for workspace libraries into the root `test-zig`
//! step so `zig build test` executes 100% of libraries under `libs/` without
//! silently skipping packages.

const std = @import("std");
const workspace = @import("workspace/all.zig");

pub const SliceTestSpec = struct {
    dep: []const u8,
    has_production_build: bool = false,
};

pub const slice_zig_only = [_]SliceTestSpec{
    .{ .dep = "fw_box" },
    .{ .dep = "fw_power_profile" },
    .{ .dep = "fw_epd_cal", .has_production_build = true },
};

/// Packages whose `test` steps are wired directly in `build.zig` or
/// `build/codec_suites.zig` (still executed by `zig build test`).
pub const direct_test_deps = [_][]const u8{
    "ra8_hal",
    "fw_arch_armv8m",
    "fw_update",
    "fw_layout",
    "fw_webp",
    "fw_compress",
};

/// Internal workspace aliases that share their package root directory (and
/// test suite) with another tested workspace package.
pub const shared_root_aliases = [_][]const u8{
    // Sub-package of `libs/core/fw_arch_armv8m` (tested via `fw_arch_armv8m`).
    "fw_fault_record",
};

pub const zig_only_test_deps = [_][]const u8{
    // Core
    "fw_core",
    "fw_diag",
    "fw_log",
    "fw_fs",
    "fw_ftl",
    "fw_cache_store",
    "fw_mem",
    "fw_npu",
    "fw_xml",
    "if",
    "ra8_io",
    "ra8_posix",
    // HAL
    "ra8_mpu",
    "if_ra8_cgc",
    "if_ra8_gpt",
    "if_ra8_vfs",
    // Boards
    "fw_board_rp2350",
    "ra8_board_ek_ra8d2",
    "ra8_board_fpb_ra4t1",
    "ra8_board_fpb_ra8e1",
    "ra8_board_ra8p1",
    // Drivers
    "fw_audio",
    "fw_batt",
    "fw_camera",
    "fw_camera_io",
    "fw_drv_audio",
    "fw_drv_camera",
    "fw_drv_comms",
    "fw_drv_display",
    "fw_drv_ext",
    "fw_drv_power",
    "fw_drv_rtc",
    "fw_drv_sensors",
    "fw_lsm6dso",
    "fw_ov5640",
    "fw_touch_cal",
    "ra8_devcfg",
    "ra8_display_pal",
    "ra8_ext_ic",
    "ra8_sdfont",
    "ra8_sdmmc_spi",
    "ra8_usb_core",
    "ra8_usb_pal",
    "ra8_wear_level",
    // Net
    "fw_c6link",
    "fw_modem_at",
    "fw_net_policy",
    "fw_wifi",
    "ra8_ble_host",
    "ra8_c6proto",
    "ra8_net_pal",
    "ra8_tcpip",
    // OS & UI
    "fw_app",
    "fw_fonts",
    "fw_gfx",
    "fw_keyboard",
    "fw_os",
    "fw_os_audio",
    "fw_os_diagnostics",
    "fw_os_security",
    "fw_os_sync",
    "fw_ota",
    "fw_rpc_rtos",
    "fw_rtos",
    "fw_ui",
    "fw_wdt_supervisor",
    "fw_widget",
    // Codecs
    "fw_deflate",
    "fw_imgdec",
    "fw_jpeg",
    "fw_ttf",
    "fw_unarch",
    "fw_xz",
    // Security
    "fw_crypto",
    "fw_secure_app",
    "fw_tls",
    "ra8_dfu",
    "ra8_dfu_device",
    "ra8_nsc",
    "ra8_rot",
    "ra8_rot_launch",
    "ra8_tz_secure_boot",
    // Example Zig test package
    "ra8_box_pair_zig",
};

pub fn isCovered(pkg_name: []const u8) bool {
    for (slice_zig_only) |entry| {
        if (std.mem.eql(u8, entry.dep, pkg_name)) return true;
    }
    for (zig_only_test_deps) |dep_name| {
        if (std.mem.eql(u8, dep_name, pkg_name)) return true;
    }
    for (direct_test_deps) |dep_name| {
        if (std.mem.eql(u8, dep_name, pkg_name)) return true;
    }
    for (shared_root_aliases) |dep_name| {
        if (std.mem.eql(u8, dep_name, pkg_name)) return true;
    }
    return false;
}

/// Wire `test` steps for all Zig workspace libraries.
pub fn wire(
    b: *std.Build,
    zig_test_step: *std.Build.Step,
    target: std.Build.ResolvedTarget,
    optimize: std.builtin.OptimizeMode,
    production_build: bool,
) void {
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
        zig_test_step.dependOn(dep.step("test"));
    }

    for (zig_only_test_deps) |dep_name| {
        const dep = workspace.dependency(b, dep_name, .{});
        zig_test_step.dependOn(dep.step("test"));
    }
}
