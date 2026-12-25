//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Per-app extra Zig archives, defines, and standalone board flags beyond
//! standard `app.zon` fields.

const std = @import("std");

pub const ZigArchive = struct {
    dep: []const u8,
    artifact: []const u8,
    periph_ns_alias: bool = false,
};

pub const AppLocal = struct {
    defines: []const []const u8 = &.{},
    extra_sources: []const []const u8 = &.{},
    ns_memory_map: bool = false,
    zig_archives: []const ZigArchive = &.{},
    zig_objects: []const []const u8 = &.{},
    standalone_board_zig: bool = false,
};

pub fn appDefines(local: AppLocal) []const []const u8 {
    return local.defines;
}

pub fn appendExtraSources(
    allocator: std.mem.Allocator,
    local: AppLocal,
    sources: *std.ArrayList([]const u8),
) void {
    sources.appendSlice(allocator, local.extra_sources) catch @panic("OOM");
}
