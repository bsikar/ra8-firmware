//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! ARM cross-build SOUP & shared_libs rules matching `cmake/ra8_app/sources.cmake`,
//! `cmake/ra8_app/vendored.cmake`, and `cmake/ra8_webp_vendor.cmake` (RA8FW-1478).

const std = @import("std");
const migrated_libs = @import("migrated_libs.zig");
const vendored_soup = @import("vendored_soup.zig");

const stbtt_src = "apps/shared_libs/third_party/stb/stb_truetype_impl.c";
const stbimg_src = "apps/shared_libs/third_party/stb/stb_image_impl.c";
const miniz_src = "apps/shared_libs/third_party/miniz/miniz.c";
const webp_prefix = "apps/shared_libs/third_party/libwebp/src/";
const xz_prefix = "apps/shared_libs/third_party/xz_embedded/";

pub const epub_archives = [_][]const u8{
    "ra8_epub_img_tiles",
    "ra8_epub_img_import",
    "ra8_epub_entry",
    "ra8_epub_chapter",
    "ra8_epub_toc",
    "ra8_epub_xml",
    "ra8_epub_miniz",
    "ra8_epub_open",
    "ra8_epub_fs",
    "ra8_epub",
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

pub fn usesWebpVendor(libs: []const []const u8) bool {
    return hasLib(libs, "webp") or hasLib(libs, "jof") or
        hasLib(libs, "rabook_compile") or hasLib(libs, "reflow");
}

pub fn usesXzVendor(libs: []const []const u8) bool {
    return hasLib(libs, "unarch") or hasLib(libs, "comic");
}

pub fn needsMathLib(libs: []const []const u8) bool {
    return hasLib(libs, "reflow") or hasLib(libs, "ra8_zig_npu");
}

/// Vendored third-party C translation units pulled in by `LIBS`, in
/// `cmake/ra8_app/sources.cmake` order.
pub fn extraSources(b: *std.Build, libs: []const []const u8) []const []const u8 {
    var out: std.ArrayList([]const u8) = .empty;
    if (hasLib(libs, "reflow")) {
        appendUnique(b.allocator, &out, stbtt_src);
        appendUnique(b.allocator, &out, stbimg_src);
    } else if (hasLib(libs, "rabook_compile")) {
        appendUnique(b.allocator, &out, stbimg_src);
    }
    if (hasLib(libs, "epub")) {
        appendUnique(b.allocator, &out, miniz_src);
    } else if (hasLib(libs, "rabook_compile") and !hasLib(libs, "miniz")) {
        appendUnique(b.allocator, &out, miniz_src);
    } else if (hasLib(libs, "miniz")) {
        appendUnique(b.allocator, &out, miniz_src);
    }
    if (usesWebpVendor(libs)) {
        for (vendored_soup.webp_vendor_sources) |rel| {
            appendUnique(b.allocator, &out, b.fmt("{s}{s}", .{ webp_prefix, rel }));
        }
    }
    if (usesXzVendor(libs)) {
        for (vendored_soup.c_sources) |src| {
            appendUnique(b.allocator, &out, src);
        }
    }
    return out.items;
}

/// Transitive include directories pulled in alongside `extraSources`.
pub fn extraIncludeDirs(b: *std.Build, libs: []const []const u8) []const []const u8 {
    var out: std.ArrayList([]const u8) = .empty;
    if (hasLib(libs, "reflow")) {
        for ([_][]const u8{
            "apps/shared_libs/third_party/stb",
            "apps/shared_libs/reflow/src",
            "libs/ra8_imgdec/inc",
            "libs/ra8_jpeg/inc",
            "apps/shared_libs/webp/inc",
        }) |dir| appendUnique(b.allocator, &out, dir);
    } else if (hasLib(libs, "rabook_compile")) {
        for ([_][]const u8{
            "apps/shared_libs/third_party/stb",
            "apps/shared_libs/reflow/inc",
            "apps/shared_libs/reflow/src",
            "libs/ra8_imgdec/inc",
            "libs/ra8_jpeg/inc",
            "apps/shared_libs/webp/inc",
        }) |dir| appendUnique(b.allocator, &out, dir);
    }
    if (hasLib(libs, "rabook_compile")) {
        for ([_][]const u8{
            "apps/shared_libs/compress/inc",
            "apps/shared_libs/third_party/miniz",
            "apps/shared_libs/webp/inc",
        }) |dir| appendUnique(b.allocator, &out, dir);
    }
    if (hasLib(libs, "epub") or hasLib(libs, "rabook_compile")) {
        appendUnique(b.allocator, &out, "apps/shared_libs/xml/inc");
    }
    if (hasLib(libs, "epub")) {
        appendUnique(b.allocator, &out, "apps/shared_libs/third_party/miniz");
        appendUnique(b.allocator, &out, "apps/shared_libs/epub/src");
    }
    if (hasLib(libs, "jof")) {
        for ([_][]const u8{
            "apps/shared_libs/third_party/miniz",
            "apps/shared_libs/compress/inc",
            "libs/ra8_jpeg/inc",
            "libs/ra8_io/inc",
            "apps/shared_libs/webp/inc",
        }) |dir| appendUnique(b.allocator, &out, dir);
    }
    if (usesWebpVendor(libs)) {
        for ([_][]const u8{
            "apps/shared_libs/third_party/libwebp",
            "libs/ra8_imgdec/inc",
            "libs/ra8_mem/inc",
        }) |dir| appendUnique(b.allocator, &out, dir);
    }
    if (usesXzVendor(libs)) {
        for ([_][]const u8{
            "apps/shared_libs/third_party/xz_embedded",
            "apps/shared_libs/unarch/inc",
            "apps/shared_libs/third_party/miniz",
            "libs/ra8_imgdec/inc",
        }) |dir| appendUnique(b.allocator, &out, dir);
    }
    if (hasLib(libs, "miniz") and !hasLib(libs, "epub")) {
        appendUnique(b.allocator, &out, "apps/shared_libs/third_party/miniz");
    }
    if (hasLib(libs, "ra8_mem")) {
        appendUnique(b.allocator, &out, "libs/ra8_mem/inc");
    }
    return out.items;
}

/// Target-scope MINIZ_* ABI defines matching `cmake/ra8_app/vendored.cmake`.
pub fn definesForLibraries(libs: []const []const u8) []const []const u8 {
    if (hasLib(libs, "epub")) return &vendored_soup.miniz_common_defines;
    if (hasLib(libs, "miniz")) return &vendored_soup.miniz_bare_defines;
    return &.{};
}

/// Per-TU ARM SOUP flags for vendored C files, empty for first-party TUs.
pub fn compileOptionsFor(source: []const u8) []const []const u8 {
    if (std.mem.eql(u8, source, stbtt_src)) return &vendored_soup.stbtt_arm_flags;
    if (std.mem.eql(u8, source, stbimg_src)) return &vendored_soup.soup_c_arm_flags;
    if (std.mem.eql(u8, source, miniz_src)) return &vendored_soup.soup_c_arm_flags;
    if (std.mem.startsWith(u8, source, webp_prefix)) return &vendored_soup.webp_arm_gnu_flags;
    if (std.mem.startsWith(u8, source, xz_prefix)) return &vendored_soup.xz_arm_flags;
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
    if (hasLib(libraries, "compress") and hasLib(libraries, "ra8_io")) {
        addArchiveUnique(b, archives, seen, arm_target, optimize, .{ .dep = "compress", .artifact = "vfs_compress" });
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
        if (std.mem.eql(u8, library, "unarch")) {
            for (unarch_archives) |art| {
                addArchiveUnique(b, archives, seen, arm_target, optimize, .{ .dep = "unarch", .artifact = art });
            }
            continue;
        }
        if (std.mem.eql(u8, library, "reflow")) {
            addArchiveUnique(b, archives, seen, arm_target, optimize, .{ .dep = "reflow", .artifact = "ra8_reflow_parse" });
            continue;
        }
        if (std.mem.eql(u8, library, "epub")) {
            for (epub_archives) |art| {
                addArchiveUnique(b, archives, seen, arm_target, optimize, .{ .dep = "epub", .artifact = art });
            }
            continue;
        }
        if (std.mem.eql(u8, library, "book")) {
            addArchiveUnique(b, archives, seen, arm_target, optimize, .{ .dep = "book", .artifact = "ra8_book" });
            continue;
        }
        if (std.mem.eql(u8, library, "xml")) {
            addArchiveUnique(b, archives, seen, arm_target, optimize, .{ .dep = "xml_reader", .artifact = "xml_reader" });
            continue;
        }
        if (!migrated_libs.contributesArchive(b, library)) continue;
        const dep = if (std.mem.eql(u8, library, "ra8_epd_cal")) b.dependency(library, .{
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
    if (hasLib(libraries, "reflow") or hasLib(libraries, "jof") or hasLib(libraries, "rabook_compile")) {
        addArchiveUnique(b, archives, seen, arm_target, optimize, .{ .dep = "webp", .artifact = "webp" });
        addArchiveUnique(b, archives, seen, arm_target, optimize, .{ .dep = "ra8_jpeg", .artifact = "ra8_jpeg" });
    }
    if (hasLib(libraries, "epub") or hasLib(libraries, "rabook_compile")) {
        addArchiveUnique(b, archives, seen, arm_target, optimize, .{ .dep = "xml_reader", .artifact = "xml_reader" });
    }
    if (hasLib(libraries, "jof") or hasLib(libraries, "rabook_compile")) {
        addArchiveUnique(b, archives, seen, arm_target, optimize, .{ .dep = "compress", .artifact = "compress" });
    }
    if (usesWebpVendor(libraries) or hasLib(libraries, "rabook_compile") or usesXzVendor(libraries)) {
        addArchiveUnique(b, archives, seen, arm_target, optimize, .{ .dep = "ra8_imgdec", .artifact = "ra8_imgdec" });
        addArchiveUnique(b, archives, seen, arm_target, optimize, .{ .dep = "ra8_mem", .artifact = "ra8_mem" });
    }
    if (hasLib(libraries, "comic")) {
        for (unarch_archives) |art| {
            addArchiveUnique(b, archives, seen, arm_target, optimize, .{ .dep = "unarch", .artifact = art });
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
