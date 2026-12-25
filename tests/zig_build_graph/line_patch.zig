//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie

const std = @import("std");
const line_patch = @import("build_graph").middleware.line_patch;

const rewrites = [_]line_patch.Rewrite{
    .{ .old = "#define A 8", .new = "#define A 7" },
    .{ .old = "#define B 5", .new = "#define B 4" },
};

test "line_patch rewrites each matching line and keeps the rest" {
    const out = try line_patch.apply(std.testing.allocator, "/* x */\n#define A 8\n#define B 5\n", &rewrites);
    defer std.testing.allocator.free(out);
    try std.testing.expectEqualStrings("/* x */\n#define A 7\n#define B 4\n", out);
}

test "line_patch refuses a rewrite whose line is missing" {
    try std.testing.expectError(error.RewriteNotFound, line_patch.apply(std.testing.allocator, "#define A 8\n#define B  5\n", &rewrites));
}

test "line_patch refuses a rewrite whose line repeats" {
    try std.testing.expectError(error.RewriteNotUnique, line_patch.apply(std.testing.allocator, "#define A 8\n#define B 5\n#define A 8\n", &rewrites));
}

test "line_patch matches whole lines only" {
    try std.testing.expectEqual(@as(usize, 0), line_patch.count("#define A 80\n", "#define A 8"));
    try std.testing.expectEqual(@as(usize, 1), line_patch.count("x\n#define A 8", "#define A 8"));
}
