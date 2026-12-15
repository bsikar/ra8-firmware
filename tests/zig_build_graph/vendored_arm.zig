//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! ARM cross-build SOUP & shared_libs rules matching `cmake/ra8_app/sources.cmake`,
//! `cmake/ra8_app/vendored.cmake`, and `cmake/ra8_webp_vendor.cmake` (RA8FW-1478).

const std = @import("std");
const migrated_libs = @import("migrated_libs.zig");
const vendored_soup = @import("vendored_soup.zig");

pub const epub_archives = [_][]const u8{
    "fw_epub_img_tiles",
    "fw_epub_img_import",
    "fw_epub_entry",
    "fw_epub_chapter",
    "fw_epub_toc",
    "fw_epub_xml",
    "fw_epub_miniz",
    "fw_epub_open",
    "fw_epub_fs",
    "fw_epub",
};

pub const unarch_archives = [_][]const u8{
    "unarch_io",
    "unarch_tar",
    "unarch_gzip",
    "unarch_xz",
    "unarch_xz_pool",
};

fn hasLib(libs: []const []const u8, name: []const u8) bool {
    for (libs) |lib| {
        if (std.mem.eql(u8, lib, name)) return true;
    }
    return false;
}

fn appendUnique(allocator: std.mem.Allocator, list: *std.ArrayList([]const u8), item: []const u8) void {
    for (list.items) |existing| {
        if (std.mem.eql(u8, existing, item)) return;
    }
    list.append(allocator, item) catch @panic("OOM");
}

pub fn usesWebp(libs: []const []const u8) bool {
    return hasLib(libs, "fw_webp") or hasLib(libs, "fw_jof") or
        hasLib(libs, "fw_rabook_compile") or hasLib(libs, "fw_reflow");
}

pub fn usesUnarch(libs: []const []const u8) bool {
    return hasLib(libs, "fw_unarch") or hasLib(libs, "fw_comic");
}

pub fn needsMathLib(libs: []const []const u8) bool {
    return hasLib(libs, "fw_reflow") or hasLib(libs, "fw_npu");
}

/// Vendored third-party C translation units pulled in by `LIBS`, in
/// `cmake/ra8_app/sources.cmake` order.
pub fn extraSources(_: *std.Build, _: []const []const u8) []const []const u8 {
    return &.{};
}

/// Transitive include directories pulled in alongside `extraSources`.
pub fn extraIncludeDirs(b: *std.Build, libs: []const []const u8) []const []const u8 {
    var out: std.ArrayList([]const u8) = .empty;
    if (hasLib(libs, "fw_reflow")) {
        for ([_][]const u8{
            "gen:fw_imgdec:stb_image_headers",
            "gen:fw_ttf:stb_truetype_headers",
            "apps/shared_libs/fw_reflow/src",
            "libs/fw_imgdec/inc",
            "libs/fw_jpeg/inc",
            "apps/shared_libs/fw_webp/inc",
        }) |dir| appendUnique(b.allocator, &out, dir);
    } else if (hasLib(libs, "fw_rabook_compile")) {
        for ([_][]const u8{
            "gen:fw_imgdec:stb_image_headers",
            "apps/shared_libs/fw_reflow/inc",
            "apps/shared_libs/fw_reflow/src",
            "libs/fw_imgdec/inc",
            "libs/fw_jpeg/inc",
            "apps/shared_libs/fw_webp/inc",
        }) |dir| appendUnique(b.allocator, &out, dir);
    }
    if (hasLib(libs, "fw_rabook_compile")) {
        for ([_][]const u8{
            "apps/shared_libs/fw_compress/inc",
            "gen:fw_deflate:miniz_headers",
            "apps/shared_libs/fw_webp/inc",
        }) |dir| appendUnique(b.allocator, &out, dir);
    }
    if (hasLib(libs, "fw_epub") or hasLib(libs, "fw_rabook_compile")) {
        appendUnique(b.allocator, &out, "libs/fw_xml/inc");
    }
    if (hasLib(libs, "fw_epub")) {
        appendUnique(b.allocator, &out, "gen:fw_deflate:miniz_headers");
        appendUnique(b.allocator, &out, "apps/shared_libs/fw_epub/src");
    }
    if (hasLib(libs, "fw_jof")) {
        for ([_][]const u8{
            "gen:fw_deflate:miniz_headers",
            "apps/shared_libs/fw_compress/inc",
            "libs/fw_jpeg/inc",
            "libs/ra8_io/inc",
            "apps/shared_libs/fw_webp/inc",
        }) |dir| appendUnique(b.allocator, &out, dir);
    }
    if (usesWebp(libs)) {
        for ([_][]const u8{
            "libs/fw_imgdec/inc",
            "libs/fw_mem/inc",
        }) |dir| appendUnique(b.allocator, &out, dir);
    }
    if (usesUnarch(libs)) {
        for ([_][]const u8{
            "apps/shared_libs/fw_unarch/inc",
            "gen:fw_deflate:miniz_headers",
            "libs/fw_imgdec/inc",
        }) |dir| appendUnique(b.allocator, &out, dir);
    }
    if (hasLib(libs, "miniz") and !hasLib(libs, "fw_epub")) {
        appendUnique(b.allocator, &out, "gen:fw_deflate:miniz_headers");
    }
    if (hasLib(libs, "fw_mem")) {
        appendUnique(b.allocator, &out, "libs/fw_mem/inc");
    }
    return out.items;
}

/// Target-scope MINIZ_* ABI defines matching `cmake/ra8_app/vendored.cmake`.
pub fn definesForLibraries(libs: []const []const u8) []const []const u8 {
    if (hasLib(libs, "fw_epub")) return &vendored_soup.miniz_common_defines;
    if (hasLib(libs, "miniz")) return &vendored_soup.miniz_bare_defines;
    return &.{};
}

/// Per-TU ARM SOUP flags for vendored C files, empty for first-party TUs.
pub fn compileOptionsFor(_: []const u8) []const []const u8 {
    return &.{};
}

const ArchiveSpec = struct {
    dep: []const u8,
    artifact: []const u8,
};

fn addArchiveUnique(
    b: *std.Build,
    archives: *std.ArrayList(std.Build.LazyPath),
    seen: *std.StringHashMap(void),
    arm_target: std.Build.ResolvedTarget,
    optimize: std.lang.OptimizeMode,
    spec: ArchiveSpec,
) void {
    const key = b.fmt("{s}|{s}", .{ spec.dep, spec.artifact });
    if (seen.contains(key)) return;
    seen.put(key, {}) catch @panic("OOM");
    const dependency = b.dependency(spec.dep, .{
        .target = arm_target,
        .optimize = optimize,
    });
    archives.append(b.allocator, dependency.artifact(spec.artifact).getEmittedBin()) catch @panic("OOM");
}

/// Map a `LIBS` entry from `apps/shared_libs/*` or `libs/*` onto its real Zig
/// artifact name(s) per `cmake/ra8_app/sources.cmake:477-507`, plus transitive
/// archive dependencies for `reflow`, `epub`, `jof`, `rabook_compile`, `webp`.
pub fn appendLibraryArchives(
    b: *std.Build,
    archives: *std.ArrayList(std.Build.LazyPath),
    seen: *std.StringHashMap(void),
    libraries: []const []const u8,
    zig_libraries: []const []const u8,
    arm_target: std.Build.ResolvedTarget,
    optimize: std.lang.OptimizeMode,
    production_build: bool,
    skip_a: []const u8,
    skip_b: []const u8,
) void {
    if (hasLib(libraries, "fw_compress") and hasLib(libraries, "ra8_io")) {
        addArchiveUnique(b, archives, seen, arm_target, optimize, .{ .dep = "ra8_io", .artifact = "vfs_compress" });
    }
    for (zig_libraries) |named| {
        const key = b.fmt("{s}|{s}", .{ named, named });
        seen.put(key, {}) catch @panic("OOM");
    }
    for (libraries) |library| {
        if (std.mem.eql(u8, library, skip_a) or std.mem.eql(u8, library, skip_b)) continue;
        var already = false;
        for (zig_libraries) |named| {
            if (std.mem.eql(u8, named, library)) already = true;
        }
        if (already) continue;
        if (std.mem.eql(u8, library, "fw_unarch")) {
            for (unarch_archives) |art| {
                addArchiveUnique(b, archives, seen, arm_target, optimize, .{ .dep = "fw_unarch", .artifact = art });
            }
            continue;
        }
        if (std.mem.eql(u8, library, "fw_reflow")) {
            addArchiveUnique(b, archives, seen, arm_target, optimize, .{ .dep = "fw_reflow", .artifact = "fw_reflow_parse" });
            continue;
        }
        if (std.mem.eql(u8, library, "fw_epub")) {
            for (epub_archives) |art| {
                addArchiveUnique(b, archives, seen, arm_target, optimize, .{ .dep = "fw_epub", .artifact = art });
            }
            continue;
        }
        if (std.mem.eql(u8, library, "fw_book")) {
            addArchiveUnique(b, archives, seen, arm_target, optimize, .{ .dep = "fw_book", .artifact = "fw_book" });
            continue;
        }
        if (std.mem.eql(u8, library, "fw_xml")) {
            addArchiveUnique(b, archives, seen, arm_target, optimize, .{ .dep = "fw_xml", .artifact = "fw_xml" });
            continue;
        }
        if (std.mem.eql(u8, library, "ra8_nimble_c6link")) {
            addArchiveUnique(b, archives, seen, arm_target, optimize, .{ .dep = "ra8_ble_host", .artifact = "ra8_nimble_c6link" });
            continue;
        }
        if (!migrated_libs.contributesArchive(b, library)) continue;
        const dep = if (std.mem.eql(u8, library, "fw_epd_cal")) b.dependency(library, .{
            .target = arm_target,
            .optimize = optimize,
            .@"production-build" = production_build,
        }) else b.dependency(library, .{
            .target = arm_target,
            .optimize = optimize,
        });
        const key = b.fmt("{s}|{s}", .{ library, library });
        if (!seen.contains(key)) {
            seen.put(key, {}) catch @panic("OOM");
            archives.append(b.allocator, dep.artifact(library).getEmittedBin()) catch @panic("OOM");
        }
    }
    if (hasLib(libraries, "fw_reflow") or hasLib(libraries, "fw_jof") or hasLib(libraries, "fw_rabook_compile")) {
        addArchiveUnique(b, archives, seen, arm_target, optimize, .{ .dep = "fw_webp", .artifact = "fw_webp" });
        addArchiveUnique(b, archives, seen, arm_target, optimize, .{ .dep = "fw_jpeg", .artifact = "fw_jpeg" });
    }
    if (hasLib(libraries, "fw_epub") or hasLib(libraries, "fw_rabook_compile")) {
        addArchiveUnique(b, archives, seen, arm_target, optimize, .{ .dep = "fw_xml", .artifact = "fw_xml" });
    }
    if (hasLib(libraries, "fw_jof") or hasLib(libraries, "fw_rabook_compile")) {
        addArchiveUnique(b, archives, seen, arm_target, optimize, .{ .dep = "fw_compress", .artifact = "fw_compress" });
    }
    if (hasLib(libraries, "fw_reflow") or hasLib(libraries, "fw_rabook_compile")) {
        addArchiveUnique(b, archives, seen, arm_target, optimize, .{ .dep = "fw_imgdec", .artifact = "fw_imgdec_stb" });
    }
    if (hasLib(libraries, "fw_reflow") or hasLib(libraries, "fw_epub")) {
        addArchiveUnique(b, archives, seen, arm_target, optimize, .{ .dep = "fw_ttf", .artifact = "fw_ttf_stb_arena" });
    }
    if (hasLib(libraries, "fw_epub") or hasLib(libraries, "fw_rabook_compile") or hasLib(libraries, "fw_jof") or
        usesUnarch(libraries) or hasLib(libraries, "miniz"))
    {
        addArchiveUnique(b, archives, seen, arm_target, optimize, .{ .dep = "fw_deflate", .artifact = "fw_deflate_miniz" });
    }
    if (usesWebp(libraries) or hasLib(libraries, "fw_rabook_compile") or usesUnarch(libraries)) {
        addArchiveUnique(b, archives, seen, arm_target, optimize, .{ .dep = "fw_imgdec", .artifact = "fw_imgdec" });
        addArchiveUnique(b, archives, seen, arm_target, optimize, .{ .dep = "fw_mem", .artifact = "fw_mem" });
    }
    if (hasLib(libraries, "fw_comic")) {
        for (unarch_archives) |art| {
            addArchiveUnique(b, archives, seen, arm_target, optimize, .{ .dep = "fw_unarch", .artifact = art });
        }
    }
}

pub fn flagsForRow(
    allocator: std.mem.Allocator,
    source: []const u8,
    base_flags: []const []const u8,
) []const []const u8 {
    const extra_soup = compileOptionsFor(source);
    if (extra_soup.len == 0) return base_flags;
    var combined: std.ArrayList([]const u8) = .empty;
    combined.appendSlice(allocator, base_flags) catch @panic("OOM");
    combined.appendSlice(allocator, extra_soup) catch @panic("OOM");
    return combined.items;
}
