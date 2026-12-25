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

const unarch_archives = [_][]const u8{
    "unarch_io", "unarch_tar", "unarch_gzip", "unarch_xz", "unarch_xz_pool",
};

const ArchiveRef = struct { dep: []const u8, artifact: []const u8 };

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
    if (std.mem.eql(u8, library, "fw_update")) return false;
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
    if (needsVfsCompress(libraries)) {
        addUnique(b, out, seen, target, optimize, .{ .dep = "ra8_io", .artifact = "vfs_compress" });
    }
    for (zig_libraries) |named| {
        seen.put(b.fmt("{s}|{s}", .{ named, named }), {}) catch @panic("OOM");
    }
    for (libraries) |library| {
        if (std.mem.eql(u8, library, skip_a) or std.mem.eql(u8, library, skip_b)) continue;
        if (hasLib(zig_libraries, library)) continue;
        if (std.mem.eql(u8, library, "fw_unarch")) {
            for (unarch_archives) |art| addUnique(b, out, seen, target, optimize, .{ .dep = "fw_unarch", .artifact = art });
            continue;
        }
        if (std.mem.eql(u8, library, "ra8_nimble_c6link")) {
            addUnique(b, out, seen, target, optimize, .{ .dep = "ra8_ble_host", .artifact = "ra8_nimble_c6link" });
            continue;
        }
        if (!contributesArchive(b, library)) continue;
        const dep = if (std.mem.eql(u8, library, "fw_epd_cal")) workspace.dependency(b, library, .{
            .target = target,
            .optimize = optimize,
            .production_build = production_build,
        }) else if (std.mem.eql(u8, library, "ra8_devcfg") and !production_build) workspace.dependency(b, library, .{
            .target = target,
            .optimize = optimize,
            .enable_test_hooks = true,
        }) else workspace.dependency(b, library, .{
            .target = target,
            .optimize = optimize,
        });
        const key = b.fmt("{s}|{s}", .{ library, library });
        if (!seen.contains(key)) {
            seen.put(key, {}) catch @panic("OOM");
            out.append(b.allocator, dep.artifact(library).getEmittedBin()) catch @panic("OOM");
        }
    }
    if (hasLib(libraries, "fw_unarch") or hasLib(libraries, "miniz")) {
        addUnique(b, out, seen, target, optimize, .{ .dep = "fw_deflate", .artifact = "fw_deflate_archive_api" });
    }
    if (hasLib(libraries, "fw_webp") or hasLib(libraries, "fw_unarch")) {
        addUnique(b, out, seen, target, optimize, .{ .dep = "fw_imgdec", .artifact = "fw_imgdec" });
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
