//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Native Zig `std.zon` parser for `<app>/app.zon` manifests.
//! Extracts verification-relevant metadata (`name`, `board`, `stack_bytes`,
//! `trust_zone`, `ns`, `cpu1`, `rtos_mod_manager`, and library dependencies) with
//! zero regexes or custom ZON parsers.

const std = @import("std");
const fs_util = @import("fs_util.zig");

pub const BlockMarker = struct {};

pub const RawAppZon = struct {
    name: ?[]const u8 = null,
    description: ?[]const u8 = null,
    board: ?[]const u8 = null,
    stack_bytes: ?u64 = null,
    trust_zone: bool = false,
    ns: ?BlockMarker = null,
    ns_inline_image: bool = false,
    cpu1_image: bool = false,
    cpu1: ?BlockMarker = null,
    rtos_mod_manager: bool = false,
    libs: []const []const u8 = &.{},
    uses: []const []const u8 = &.{},
    zig_libraries: []const []const u8 = &.{},
    aux_srcs: []const []const u8 = &.{},
    extra_sources: []const []const u8 = &.{},
};

pub const AppMeta = struct {
    has_app_zon: bool = false,
    name: []const u8,
    board: ?[]const u8 = null,
    stack_bytes: ?u64 = null,
    trust_zone: bool = false,
    has_ns: bool = false,
    has_ns_elf: bool = false,
    has_cpu1: bool = false,
    rtos_mod_manager: bool = false,
    libs: []const []const u8 = &.{},
    extra_sources: []const []const u8 = &.{},
};

pub fn parseAppZonSource(
    gpa: std.mem.Allocator,
    arena: std.mem.Allocator,
    source: [:0]const u8,
    fallback_name: []const u8,
    diagnostics: *std.zon.parse.Diagnostics,
) !AppMeta {
    const raw = try std.zon.parse.fromSlice(RawAppZon, .{
        .gpa = gpa,
        .arena = arena,
        .source = source,
        .diagnostics = diagnostics,
        .ignore_unknown_fields = true,
    });

    var lib_list: std.ArrayList([]const u8) = .empty;
    for (raw.libs) |l| try appendUnique(arena, &lib_list, l);
    for (raw.uses) |l| try appendUnique(arena, &lib_list, l);
    for (raw.zig_libraries) |l| try appendUnique(arena, &lib_list, l);
    fs_util.sortStrings(lib_list.items);

    var src_list: std.ArrayList([]const u8) = .empty;
    for (raw.aux_srcs) |s| try appendUnique(arena, &src_list, s);
    for (raw.extra_sources) |s| try appendUnique(arena, &src_list, s);
    fs_util.sortStrings(src_list.items);

    var mod_mgr = raw.rtos_mod_manager;
    if (!mod_mgr) {
        for (lib_list.items) |l| {
            if (std.mem.eql(u8, l, "fw_app") or std.mem.indexOf(u8, l, "mod_manager") != null) {
                mod_mgr = true;
                break;
            }
        }
    }

    return .{
        .has_app_zon = true,
        .name = raw.name orelse fallback_name,
        .board = raw.board,
        .stack_bytes = raw.stack_bytes,
        .trust_zone = raw.trust_zone,
        .has_ns = (raw.ns != null) or raw.ns_inline_image,
        .has_ns_elf = raw.ns != null,
        .has_cpu1 = raw.cpu1_image or (raw.cpu1 != null),
        .rtos_mod_manager = mod_mgr,
        .libs = try lib_list.toOwnedSlice(arena),
        .extra_sources = try src_list.toOwnedSlice(arena),
    };
}

pub fn loadAppMeta(
    gpa: std.mem.Allocator,
    arena: std.mem.Allocator,
    io: std.Io,
    app_dir_abs: []const u8,
    fallback_name: []const u8,
    diagnostics: *std.zon.parse.Diagnostics,
) !AppMeta {
    const app_zon_path = try fs_util.joinRel(arena, app_dir_abs, "app.zon");
    if (!fs_util.fileExists(io, app_zon_path)) {
        return .{
            .has_app_zon = false,
            .name = fallback_name,
        };
    }
    const source = try fs_util.readFileAllocZ(arena, io, app_zon_path);
    return parseAppZonSource(gpa, arena, source, fallback_name, diagnostics);
}

pub fn normalizeBoardName(raw: []const u8) []const u8 {
    if (std.mem.eql(u8, raw, "ek_ra8d2") or std.mem.eql(u8, raw, "ek-ra8d2") or std.mem.eql(u8, raw, "ra8d2")) return "ek-ra8d2";
    if (std.mem.eql(u8, raw, "fpb_ra8e1") or std.mem.eql(u8, raw, "fpb-ra8e1") or std.mem.eql(u8, raw, "ra8e1")) return "fpb-ra8e1";
    if (std.mem.eql(u8, raw, "fpb_ra4t1") or std.mem.eql(u8, raw, "fpb-ra4t1") or std.mem.eql(u8, raw, "ra4t1")) return "fpb-ra4t1";
    if (std.mem.eql(u8, raw, "ra8p1") or std.mem.eql(u8, raw, "ek-ra8p1") or std.mem.eql(u8, raw, "ek_ra8p1")) return "ra8p1";
    return raw;
}

pub fn inferBoardFromRelDir(rel_dir: []const u8) []const u8 {
    if (std.mem.startsWith(u8, rel_dir, "examples/fpb_ra8e1/")) return "fpb-ra8e1";
    if (std.mem.startsWith(u8, rel_dir, "examples/fpb_ra4t1/")) return "fpb-ra4t1";
    if (std.mem.startsWith(u8, rel_dir, "examples/ra8p1_foundation/")) return "ra8p1";
    return "ek-ra8d2";
}

fn appendUnique(alloc: std.mem.Allocator, list: *std.ArrayList([]const u8), item: []const u8) !void {
    if (item.len == 0) return;
    for (list.items) |existing| {
        if (std.mem.eql(u8, existing, item)) return;
    }
    try list.append(alloc, item);
}
