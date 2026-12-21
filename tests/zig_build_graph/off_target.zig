//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! `OFF_TARGET_LIBS`: compiles listed libraries with `-DRA8_OFF_TARGET`
//! (source-scoped) while exposing their `inc/` directories app-wide.

const std = @import("std");
const src_tree = @import("src_tree.zig");

/// Source-scoped define applied only to translation units of `OFF_TARGET_LIBS`.
pub const off_target_define = "-DRA8_OFF_TARGET";

/// True when `source` belongs to `libs/<lib>/src/` for one of `libraries`.
pub fn isOffTargetSource(libraries: []const []const u8, source: []const u8) bool {
    for (libraries) |library| {
        var buffer: [256]u8 = undefined;
        const prefix = std.fmt.bufPrint(&buffer, "libs/{s}/src/", .{library}) catch continue;
        if (std.mem.startsWith(u8, source, prefix)) return true;
    }
    return false;
}

/// Appends translation units from each listed library in declaration order.
pub fn appendSources(b: *std.Build, libraries: []const []const u8, out: *std.ArrayList([]const u8), collect: fn (*std.Build, []const u8, *std.ArrayList([]const u8)) void) void {
    for (libraries) |library| {
        const dir = b.fmt("libs/{s}/src", .{library});
        const exists = src_tree.exists(b, dir);
        if (exists) collect(b, dir, out);
    }
}

/// Appends `libs/<lib>/inc` for each listed library.
pub fn appendIncludeDirs(b: *std.Build, libraries: []const []const u8, out: *std.ArrayList([]const u8)) void {
    for (libraries) |library| {
        const dir = b.fmt("libs/{s}/inc", .{library});
        const exists = src_tree.exists(b, dir);
        if (exists) out.append(b.allocator, dir) catch @panic("OOM");
    }
}

test "the define is the one CMake hangs on those sources, and it is scoped to them" {
    try std.testing.expectEqualStrings("-DRA8_OFF_TARGET", off_target_define);
    const declared: []const []const u8 = &.{"fw_crypto"};
    try std.testing.expect(isOffTargetSource(declared, "libs/fw_crypto/src/fw_crypto.c"));
    try std.testing.expect(!isOffTargetSource(declared, "libs/fw_crypto/inc/fw_crypto.h"));
    try std.testing.expect(!isOffTargetSource(declared, "libs/fw_core/src/ra8_scb.c"));
    try std.testing.expect(!isOffTargetSource(&.{}, "libs/fw_crypto/src/fw_crypto.c"));
}
