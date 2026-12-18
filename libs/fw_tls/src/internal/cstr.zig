//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! The one place that writes a NUL-terminated C string. The facade works in
//! slices; this is where a caller's fixed `char[]` gets filled.

/// Copy as much of `text` as fits into `dst`, always terminating. `dst` is a
/// valid C string on return even when `text` was longer and had to be cut.
pub fn write(dst: []u8, text: []const u8) void {
    if (dst.len == 0) return;
    const room = dst.len - 1;
    const taken = @min(room, text.len);
    @memcpy(dst[0..taken], text[0..taken]);
    dst[taken] = 0;
}

// --- tests ---

const std = @import("std");

// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

test "a short name is copied and terminated" {
    var out: [8]u8 = @splat(0xAA);
    write(&out, "abc");
    try std.testing.expectEqualStrings("abc", out[0..3]);
    try std.testing.expectEqual(@as(u8, 0), out[3]);
}

test "a long name is truncated and still terminated" {
    var out: [4]u8 = @splat(0xAA);
    write(&out, "abcdefgh");
    try std.testing.expectEqualStrings("abc", out[0..3]);
    try std.testing.expectEqual(@as(u8, 0), out[3]);
}

test "a one byte buffer holds only the terminator" {
    var out: [1]u8 = @splat(0xAA);
    write(&out, "abc");
    try std.testing.expectEqual(@as(u8, 0), out[0]);
}

test "an empty buffer is left alone" {
    var out: [0]u8 = undefined;
    write(&out, "abc");
}
