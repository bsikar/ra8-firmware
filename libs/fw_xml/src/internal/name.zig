//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! The XML Name production, as much of it as this emitter accepts.
//!
//! ASCII only, which is narrower than the specification's NameStartChar. A
//! firmware document names its own elements, so the wider Unicode ranges buy
//! nothing and would cost a decoder in a library that otherwise never looks
//! past a byte.

/// Name-length bounds (`fw_xml_writer_limits_t`).
pub const limits = struct {
    /// Element name bytes a frame holds, NUL included.
    pub const name_cap: usize = 64;
    /// Longest name the emitter accepts, terminator excluded.
    pub const name_bytes: usize = name_cap - 1;
};

/// Whether `byte` may open a Name.
fn isStart(byte: u8) bool {
    return switch (byte) {
        'A'...'Z', 'a'...'z', '_', ':' => true,
        else => false,
    };
}

/// Whether `byte` may continue a Name.
fn isChar(byte: u8) bool {
    return switch (byte) {
        '0'...'9', '.', '-' => true,
        else => isStart(byte),
    };
}

/// Whether `text` is a legal, non-empty Name.
pub fn isValid(text: []const u8) bool {
    if (text.len == 0) return false;
    if (!isStart(text[0])) return false;
    for (text[1..]) |byte| {
        if (!isChar(byte)) return false;
    }
    return true;
}

// --- tests ---

const std = @import("std");
const name = @This();

test "a Name opens with a letter, an underscore or a colon" {
    for ("AZaz_:") |byte| try std.testing.expect(name.isStart(byte));
    for ("09.- \t<&/") |byte| try std.testing.expect(!name.isStart(byte));
}

test "a Name continues with digits, dots and hyphens as well" {
    for ("AZaz_:09.-") |byte| try std.testing.expect(name.isChar(byte));
    for (" \t<&/\"") |byte| try std.testing.expect(!name.isChar(byte));
}

test "legal names are accepted" {
    const legal = [_][]const u8{ "a", "_", ":", "item", "ns:tag", "x-1", "a.b.c", "_private9" };
    for (legal) |text| try std.testing.expect(name.isValid(text));
}

test "illegal names are rejected" {
    const illegal = [_][]const u8{ "", "1tag", "-tag", ".tag", "has space", "has<angle", "a/b" };
    for (illegal) |text| try std.testing.expect(!name.isValid(text));
}

test "the frame cap leaves room for the terminator" {
    try std.testing.expectEqual(@as(usize, 64), name.limits.name_cap);
    try std.testing.expectEqual(name.limits.name_cap - 1, name.limits.name_bytes);
}
