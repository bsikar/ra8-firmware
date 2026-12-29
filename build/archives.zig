//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Static archive wiring for core (`fw_core`, `fw_arch_armv8m`), board layers,
//! `if`, and per-app declared `LIBS` archives built via `build/workspace`.

const std = @import("std");
const workspace = @import("workspace/all.zig");
const arm_flags = @import("arm_flags.zig");
const src_tree = @import("src_tree.zig");

pub const core_lib_name = "fw_core";
pub const arch_lib_name = "fw_arch_armv8m";
pub const interface_name = "if";
pub const chip_clock_adapter = "if_ra8_cgc";
pub const chip_gpt_adapter = "if_ra8_gpt";

const lib_domains = [_][]const u8{
    "core", "os", "drivers", "boards", "hal", "codecs", "net", "security",
};

/// Pure-Zig libraries consumed strictly via Zig `@import` (zero C-ABI `.a`
/// archive emission). Only two Wave 1 libraries still require a thin `.a`
/// bridge due to untouched external consumers outside `libs/` W3 bridge scope:
/// - `fw_ov5640`: `fw_ov5640_probe`, `fw_ov5640_configure` (called via
///   `extern fn` by `libs/hal/ra8_hal/src/camera_ov5640_open.zig`).
/// - `fw_audio`: `fw_audio_frame_validate`, `fw_audio_source_get_info`,
///   `fw_audio_source_capture`, `fw_audio_source_stream_start`,
///   `fw_audio_source_stop` (called via `extern fn` by
///   `examples/ek_ra8d2/common/c6_camera_server/src/c6_api.zig` and linked by
///   `libs/hal/ra8_hal/build.zig` for `tests/audio_source_pdm.zig`).
pub const archive_free_libs = [_][]const u8{
    "fw_update",
    // Wave 1: drivers, policy, and core
    "fw_batt",
    "fw_power_profile",
    "fw_epd_cal",
    "fw_touch_cal",
    "fw_lsm6dso",
    "fw_camera",
    "fw_camera_io",
    "ra8_sdfont",
    "ra8_devcfg",
    "ra8_display_pal",
    "ra8_wear_level",
    "fw_ftl",
    "fw_xml",
    "fw_cache_store",
    "fw_npu",
    "ra8_sdmmc_spi",
    "ra8_usb_pal",
    "ra8_usb_core",
    // Wave 1: codecs
    "fw_compress",
    "fw_deflate",
    "fw_jpeg",
    "fw_unarch",
    "fw_imgdec",
    "fw_ttf",
    "fw_webp",
    "fw_xz",
    // Wave 1: UI, OS, and layout
    "fw_app",
    "fw_box",
    "fw_ui",
    "fw_widget",
    "fw_gfx",
    "fw_keyboard",
    "fw_ota",
    "fw_wdt_supervisor",
    "fw_layout",
    // Wave 1: networking and security
    "fw_c6link",
    "fw_net_policy",
    "fw_modem_at",
    "fw_wifi",
    "ra8_c6proto",
    "ra8_ble_host",
    "ra8_nimble_c6link",
    "ra8_net_pal",
    "ra8_tcpip",
    "fw_crypto",
    "fw_tls",
    "fw_secure_app",
    "ra8_dfu",
    "ra8_dfu_device",
    "ra8_rot",
    "ra8_tz_secure_boot",
    // Wave 5A: already pure-Zig (0 export fn, 0 extern fn)
    "fw_diag",
    "fw_log",
    "fw_fonts",
    "fw_os",
    "fw_os_audio",
    "fw_os_diagnostics",
    "fw_os_security",
    "fw_os_sync",
    "fw_rpc_rtos",
    "fw_drv_audio",
    "fw_drv_camera",
    "fw_drv_comms",
    "fw_drv_display",
    "fw_drv_power",
    "fw_drv_rtc",
    "fw_drv_sensors",
    // Wave 5C: dissolved bridges and newly archive-free libs
    "fw_ov5640",
    "fw_audio",
    "ra8_rot_launch",
    "if_ra8_vfs",
    "fw_board_rp2350",
    "ra8_mpu",
    "if_ra8_cgc",
    "if_ra8_gpt",
    "ra8_nsc",
    "fw_fs",
    "fw_mem",
    "if",
    "ra8_posix",
    "ra8_io",
    "fw_core",
    "fw_arch_armv8m",
    "fw_rtos",
    "ra8_hal",
    "ra8_board_ek_ra8d2",
    "ra8_board_ra8p1",
    "ra8_board_fpb_ra4t1",
    "ra8_board_fpb_ra8e1",
    "ra8_c6_camera_server",
    "ra8_net_provision",
};

const ArchiveRef = struct { dep: []const u8, artifact: []const u8 };

pub fn isArchiveFree(library: []const u8) bool {
    for (archive_free_libs) |name| {
        if (std.mem.eql(u8, library, name)) return true;
    }
    return false;
}

pub fn boardNameFor(board_dir: []const u8) []const u8 {
    return std.fs.path.basename(board_dir);
}

pub fn hasBoard(b: *std.Build, board_dir: []const u8) bool {
    return src_tree.exists(b, b.fmt("{s}/build.zig", .{board_dir}));
}

pub fn hasInterface(b: *std.Build) bool {
    return src_tree.exists(b, "libs/core/if/build.zig");
}

pub fn hasChipAdapter(b: *std.Build, name: []const u8) bool {
    return src_tree.exists(b, b.fmt("libs/hal/{s}/build.zig", .{name}));
}

pub fn contributesArchive(b: *std.Build, library: []const u8) bool {
    if (isArchiveFree(library)) return false;
    for (lib_domains) |domain| {
        if (src_tree.exists(b, b.fmt("libs/{s}/{s}/build.zig", .{ domain, library }))) return true;
    }
    return false;
}

pub fn depArchive(
    b: *std.Build,
    name: []const u8,
    target: std.Build.ResolvedTarget,
    optimize: std.lang.OptimizeMode,
) std.Build.LazyPath {
    return workspace.dependency(b, name, .{ .target = target, .optimize = optimize }).artifact(name).getEmittedBin();
}

pub fn coreForCpu(
    b: *std.Build,
    cpu_model: *const std.Target.Cpu.Model,
    optimize: std.lang.OptimizeMode,
) std.Build.LazyPath {
    return depArchive(b, core_lib_name, b.resolveTargetQuery(arm_flags.hardFloatQuery(cpu_model, null)), optimize);
}

pub fn archForCpu(
    b: *std.Build,
    cpu_model: *const std.Target.Cpu.Model,
    optimize: std.lang.OptimizeMode,
) std.Build.LazyPath {
    return depArchive(b, arch_lib_name, b.resolveTargetQuery(arm_flags.hardFloatQuery(cpu_model, null)), optimize);
}

pub fn needsMathLib(libraries: []const []const u8) bool {
    for (libraries) |lib| {
        if (std.mem.eql(u8, lib, "fw_audio") or
            std.mem.eql(u8, lib, "fw_camera") or
            std.mem.eql(u8, lib, "fw_gfx") or
            std.mem.eql(u8, lib, "fw_npu") or
            std.mem.eql(u8, lib, "fw_ttf"))
        {
            return true;
        }
    }
    return false;
}

pub fn needsVfsCompress(libraries: []const []const u8) bool {
    return hasLib(libraries, "fw_compress") and hasLib(libraries, "ra8_io");
}

fn hasLib(libraries: []const []const u8, name: []const u8) bool {
    for (libraries) |lib| {
        if (std.mem.eql(u8, lib, name)) return true;
    }
    return false;
}

fn addUnique(
    b: *std.Build,
    out: *std.ArrayList(std.Build.LazyPath),
    seen: *std.StringHashMap(void),
    target: std.Build.ResolvedTarget,
    optimize: std.lang.OptimizeMode,
    ref: ArchiveRef,
) void {
    const key = b.fmt("{s}|{s}", .{ ref.dep, ref.artifact });
    if (seen.contains(key)) return;
    seen.put(key, {}) catch @panic("OOM");
    const dep = workspace.dependency(b, ref.dep, .{ .target = target, .optimize = optimize });
    out.append(b.allocator, dep.artifact(ref.artifact).getEmittedBin()) catch @panic("OOM");
}

pub fn appendLibraryArchives(
    b: *std.Build,
    out: *std.ArrayList(std.Build.LazyPath),
    seen: *std.StringHashMap(void),
    libraries: []const []const u8,
    zig_libraries: []const []const u8,
    target: std.Build.ResolvedTarget,
    optimize: std.lang.OptimizeMode,
    production_build: bool,
    skip_a: []const u8,
    skip_b: []const u8,
) void {
    _ = production_build;
    if (needsVfsCompress(libraries)) {
        addUnique(b, out, seen, target, optimize, .{ .dep = "ra8_io", .artifact = "vfs_compress" });
    }
    for (zig_libraries) |named| {
        seen.put(b.fmt("{s}|{s}", .{ named, named }), {}) catch @panic("OOM");
    }
    for (libraries) |library| {
        if (std.mem.eql(u8, library, skip_a) or std.mem.eql(u8, library, skip_b)) continue;
        if (hasLib(zig_libraries, library)) continue;
        if (!contributesArchive(b, library)) continue;
        const dep = workspace.dependency(b, library, .{
            .target = target,
            .optimize = optimize,
        });
        const key = b.fmt("{s}|{s}", .{ library, library });
        if (!seen.contains(key)) {
            seen.put(key, {}) catch @panic("OOM");
            out.append(b.allocator, dep.artifact(library).getEmittedBin()) catch @panic("OOM");
        }
    }
    if (hasLib(libraries, "fw_webp") or hasLib(libraries, "fw_unarch")) {
        addUnique(b, out, seen, target, optimize, .{ .dep = "fw_mem", .artifact = "fw_mem" });
    }
}

test "needsVfsCompress requires both fw_compress and ra8_io" {
    try std.testing.expect(needsVfsCompress(&.{ "ra8_io", "fw_compress", "miniz" }));
    try std.testing.expect(!needsVfsCompress(&.{"ra8_io"}));
    try std.testing.expect(!needsVfsCompress(&.{"fw_compress"}));
    try std.testing.expect(!needsVfsCompress(&.{}));
}

test "needsMathLib covers audio, camera, gfx, npu, and ttf" {
    try std.testing.expect(needsMathLib(&.{"fw_npu"}));
    try std.testing.expect(needsMathLib(&.{"fw_audio"}));
    try std.testing.expect(needsMathLib(&.{"fw_camera"}));
    try std.testing.expect(needsMathLib(&.{"fw_gfx"}));
    try std.testing.expect(needsMathLib(&.{"fw_ttf"}));
    try std.testing.expect(!needsMathLib(&.{ "ra8_io", "fw_compress" }));
}

test "isArchiveFree skips dissolved Wave 1 pure-Zig libs and keeps documented bridges" {
    try std.testing.expect(isArchiveFree("fw_update"));
    try std.testing.expect(isArchiveFree("fw_deflate"));
    try std.testing.expect(isArchiveFree("fw_unarch"));
    try std.testing.expect(isArchiveFree("fw_widget"));
    try std.testing.expect(isArchiveFree("fw_crypto"));
    try std.testing.expect(isArchiveFree("ra8_ble_host"));
    try std.testing.expect(isArchiveFree("ra8_nimble_c6link"));
    try std.testing.expect(isArchiveFree("fw_compress"));
    try std.testing.expect(isArchiveFree("fw_jpeg"));
    try std.testing.expect(isArchiveFree("ra8_sdmmc_spi"));
    try std.testing.expect(isArchiveFree("ra8_usb_pal"));
    try std.testing.expect(isArchiveFree("ra8_usb_core"));
    try std.testing.expect(isArchiveFree("fw_c6link"));
    try std.testing.expect(isArchiveFree("ra8_net_pal"));
    try std.testing.expect(isArchiveFree("fw_secure_app"));
    try std.testing.expect(isArchiveFree("ra8_tz_secure_boot"));
    try std.testing.expect(isArchiveFree("fw_app"));
    try std.testing.expectEqual(@as(usize, 92), archive_free_libs.len);
    // Wave 5A pure-Zig libs:
    try std.testing.expect(isArchiveFree("fw_diag"));
    try std.testing.expect(isArchiveFree("fw_log"));
    try std.testing.expect(isArchiveFree("fw_fonts"));
    try std.testing.expect(isArchiveFree("fw_os"));
    try std.testing.expect(isArchiveFree("fw_os_audio"));
    try std.testing.expect(isArchiveFree("fw_os_diagnostics"));
    try std.testing.expect(isArchiveFree("fw_os_security"));
    try std.testing.expect(isArchiveFree("fw_os_sync"));
    try std.testing.expect(isArchiveFree("fw_rpc_rtos"));
    try std.testing.expect(isArchiveFree("fw_drv_audio"));
    try std.testing.expect(isArchiveFree("fw_drv_camera"));
    try std.testing.expect(isArchiveFree("fw_drv_comms"));
    try std.testing.expect(isArchiveFree("fw_drv_display"));
    try std.testing.expect(isArchiveFree("fw_drv_power"));
    try std.testing.expect(isArchiveFree("fw_drv_rtc"));
    try std.testing.expect(isArchiveFree("fw_drv_sensors"));
    // Wave 5C newly archive-free libs:
    try std.testing.expect(isArchiveFree("fw_ov5640"));
    try std.testing.expect(isArchiveFree("fw_audio"));
    try std.testing.expect(isArchiveFree("ra8_rot_launch"));
    try std.testing.expect(isArchiveFree("if_ra8_vfs"));
    try std.testing.expect(isArchiveFree("ra8_mpu"));
    try std.testing.expect(isArchiveFree("if_ra8_cgc"));
    try std.testing.expect(isArchiveFree("if_ra8_gpt"));
    try std.testing.expect(isArchiveFree("fw_core"));
    try std.testing.expect(isArchiveFree("fw_arch_armv8m"));
    try std.testing.expect(isArchiveFree("fw_rtos"));
    try std.testing.expect(isArchiveFree("ra8_hal"));
    try std.testing.expect(isArchiveFree("ra8_board_ek_ra8d2"));
    try std.testing.expect(isArchiveFree("ra8_board_ra8p1"));
    try std.testing.expect(isArchiveFree("ra8_io"));
}
