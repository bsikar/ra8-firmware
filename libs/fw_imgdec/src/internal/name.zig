//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! The one naming table: a container bit to its canonical extension and
//! MIME type, and the sniff-then-name shortcut `identify`.

const abi = @import("types.zig");
const sniff_mod = @import("sniff.zig");
const vocab = @import("vocab.zig");

const Fault = vocab.Fault;
const Format = vocab.Format;

/// One row of the table, with slices rather than bare pointers.
pub const Row = struct {
    format: u32,
    ext: [:0]const u8,
    mime: [:0]const u8,
};

pub const rows = [_]Row{
    .{ .format = Format.jpeg, .ext = "jpg", .mime = "image/jpeg" },
    .{ .format = Format.png, .ext = "png", .mime = "image/png" },
    .{ .format = Format.webp, .ext = "webp", .mime = "image/webp" },
    .{ .format = Format.gif, .ext = "gif", .mime = "image/gif" },
    .{ .format = Format.bmp, .ext = "bmp", .mime = "image/bmp" },
    .{ .format = Format.tga, .ext = "tga", .mime = "image/x-tga" },
};

comptime {
    // Every defined format bit needs exactly one row, which is what makes
    // `Format.mask` and the table length two spellings of the same fact.
    if (Format.mask + 1 != @as(u32, 1) << rows.len) {
        @compileError("every defined format bit needs exactly one name row");
    }
}

/// The row naming `format`, or `Fault.NotFound` when nothing names it.
pub fn name(format: u32) Fault!Row {
    for (rows) |row| {
        if (row.format == format) return row;
    }
    return Fault.NotFound;
}

/// Sniff `bytes`, then name what was found.
pub fn identify(bytes: []const u8) Fault!Row {
    return name(try sniff_mod.sniff(bytes));
}

/// The row as the C record, with the two names NUL-terminated.
pub fn toAbi(row: Row) abi.Name {
    return .{ .format = row.format, .ext = row.ext.ptr, .mime = row.mime.ptr };
}

// --- tests ---

const std = @import("std");
const test_sut = @This();

test "every defined format bit has a row" {
    for ([_]u32{ Format.jpeg, Format.png, Format.webp, Format.gif, Format.bmp, Format.tga }) |bit| {
        const row = try test_sut.name(bit);
        try std.testing.expectEqual(bit, row.format);
        try std.testing.expect(row.ext.len != 0);
        try std.testing.expect(row.mime.len != 0);
    }
}

test "the table has one row per bit and no more" {
    try std.testing.expectEqual(@as(usize, 6), test_sut.rows.len);
}

test "the canonical names are the ones the tree already used" {
    try std.testing.expectEqualStrings("jpg", (try test_sut.name(Format.jpeg)).ext);
    try std.testing.expectEqualStrings("image/jpeg", (try test_sut.name(Format.jpeg)).mime);
    try std.testing.expectEqualStrings("x-tga", (try test_sut.name(Format.tga)).mime[6..]);
}

test "the empty set is not a format and has no row" {
    try std.testing.expectError(error.NotFound, test_sut.name(0));
}

test "a two-bit mask is not a format and has no row" {
    try std.testing.expectError(error.NotFound, test_sut.name(Format.png | Format.gif));
}

test "identify sniffs then names" {
    const row = try test_sut.identify("GIF89a");
    try std.testing.expectEqual(Format.gif, row.format);
    try std.testing.expectEqualStrings("gif", row.ext);
}

test "identify carries the sniff fault through unchanged" {
    try std.testing.expectError(error.NotFound, test_sut.identify(&[_]u8{ 1, 2, 3 }));
    try std.testing.expectError(error.InvalidSize, test_sut.identify(&[_]u8{}));
}

test "the c record ends both names with a nul" {
    const row = try test_sut.name(Format.webp);
    const record = test_sut.toAbi(row);
    try std.testing.expectEqualStrings("webp", std.mem.span(record.ext.?));
    try std.testing.expectEqualStrings("image/webp", std.mem.span(record.mime.?));
}
