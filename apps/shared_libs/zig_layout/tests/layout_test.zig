//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie

const std = @import("std");
const zig_layout = @import("zig_layout");

test "scaffold arena smoke test" {
    var buf: [256]u8 align(8) = undefined;
    var a = zig_layout.FixedArena.init(&buf);
    const s = try a.dupe(u8, "zig_layout");
    try std.testing.expectEqualStrings("zig_layout", s);
}
