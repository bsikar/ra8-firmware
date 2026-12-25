//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! `OFF_TARGET_LIBS`: compiles listed libraries with `-DRA8_OFF_TARGET`
//! (source-scoped).

const std = @import("std");
const src_tree = @import("src_tree.zig");

/// Source-scoped define applied only to translation units of `OFF_TARGET_LIBS`.
pub const off_target_define = "-DRA8_OFF_TARGET";

/// True when `source` belongs to `libs/<lib>/src/` for one of `libraries`.
const lib_domains = [_][]const u8{ "core", "os", "drivers", "boards", "hal", "codecs", "net", "security" };

pub fn isOffTargetSource(libraries: []const []const u8, source: []const u8) bool {
    for (libraries) |library| {
        var buffer: [256]u8 = undefined;
        for (lib_domains) |dom| {
            const prefix = std.fmt.bufPrint(&buffer, "libs/{s}/{s}/src/", .{ dom, library }) catch continue;
            if (std.mem.startsWith(u8, source, prefix)) return true;
        }
    }
    return false;
}

/// Appends translation units from each listed library in declaration order.
pub fn appendSources(b: *std.Build, libraries: []const []const u8, out: *std.ArrayList([]const u8), collect: fn (*std.Build, []const u8, *std.ArrayList([]const u8)) void) void {
    for (libraries) |library| {
        for (lib_domains) |dom| {
            const dir = b.fmt("libs/{s}/{s}/src", .{ dom, library });
            if (src_tree.exists(b, dir)) {
                collect(b, dir, out);
                break;
            }
        }
    }
}

test "the off-target define is scoped strictly to declared library sources" {
    try std.testing.expectEqualStrings("-DRA8_OFF_TARGET", off_target_define);
    const declared: []const []const u8 = &.{"fw_crypto"};
    try std.testing.expect(isOffTargetSource(declared, "libs/security/fw_crypto/src/fw_crypto.zig"));
    try std.testing.expect(!isOffTargetSource(declared, "libs/security/fw_crypto/tests/fw_crypto.zig"));
    try std.testing.expect(!isOffTargetSource(declared, "libs/core/fw_core/src/ra8_scb.zig"));
    try std.testing.expect(!isOffTargetSource(&.{}, "libs/security/fw_crypto/src/fw_crypto.zig"));
}
