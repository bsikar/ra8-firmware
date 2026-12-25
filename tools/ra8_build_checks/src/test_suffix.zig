//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Enforce the Zig test naming rule: forbid Go-style `*_test.zig` filenames
//! outside explicitly allowlisted functional source modules.

const std = @import("std");
const file_size = @import("file_size.zig");

const allowlist = [_][]const u8{
    "libs/drivers/fw_drv_audio/src/self_test.zig",
};

pub fn isAllowedPath(rel_path: []const u8) bool {
    for (allowlist) |allowed| {
        if (std.mem.eql(u8, rel_path, allowed)) return true;
    }
    return false;
}

pub fn isForbiddenPath(rel_path: []const u8) bool {
    if (file_size.isVendoredOrIgnored(rel_path)) return false;
    if (!std.mem.endsWith(u8, rel_path, "_test.zig")) return false;
    return !isAllowedPath(rel_path);
}

pub fn runRepo(
    allocator: std.mem.Allocator,
    io: std.Io,
    root: std.Io.Dir,
    out: *std.Io.Writer,
    err: *std.Io.Writer,
) !u8 {
    var walker = try root.walk(allocator);
    defer walker.deinit();

    var scanned: usize = 0;
    var violations: usize = 0;
    while (try walker.next(io)) |entry| {
        if (entry.kind != .file) continue;
        if (!std.mem.endsWith(u8, entry.path, ".zig")) continue;
        if (file_size.isVendoredOrIgnored(entry.path)) continue;
        scanned += 1;
        if (isForbiddenPath(entry.path)) {
            try err.print("test-suffix: forbidden *_test.zig filename: {s}\n", .{entry.path});
            violations += 1;
        }
    }
    try out.print("test-suffix: {d} Zig file(s) scanned, {d} violation(s)\n", .{ scanned, violations });
    return if (violations == 0) 0 else 1;
}

test "forbids *_test.zig except allowlisted functional modules" {
    try std.testing.expect(isForbiddenPath("libs/core/fw_core/tests/foo_test.zig"));
    try std.testing.expect(isForbiddenPath("tests/hal/tests/ra8_gpio_test.zig"));
    try std.testing.expect(!isForbiddenPath("libs/core/fw_core/tests/foo.zig"));
    try std.testing.expect(!isForbiddenPath("libs/drivers/fw_drv_audio/src/self_test.zig"));
    try std.testing.expect(!isForbiddenPath("third_party/foo/bar_test.zig"));
}
