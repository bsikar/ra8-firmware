//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! The five XML predefined entities and the escaping policy built on them.
//!
//! Every metacharacter is escaped in both text and attribute positions, which
//! is more than element content strictly requires. That is deliberate: one
//! policy for both positions means a string cannot become unsafe by being
//! moved from one to the other.

/// Byte counts the emitter reasons about (`fw_xml_writer_limits_t`).
pub const limits = struct {
    /// Longest entity form, `&quot;`, without a terminator.
    pub const entity_bytes: usize = 6;
};

/// The entity form of `byte`, or null when it may be copied verbatim.
pub fn form(byte: u8) ?[]const u8 {
    return switch (byte) {
        '&' => "&amp;",
        '<' => "&lt;",
        '>' => "&gt;",
        '"' => "&quot;",
        '\'' => "&apos;",
        else => null,
    };
}

/// Bytes `src` occupies once escaped, terminator excluded.
fn escapedLen(src: []const u8) usize {
    var total: usize = 0;
    for (src) |byte| total += if (form(byte)) |ent| ent.len else 1;
    return total;
}

/// Escape `src` into `out`, returning the bytes written.
///
/// Refuses as a whole: when the escaped form does not fit, nothing of `out` is
/// considered written, so no caller can be handed a truncated fragment that
/// happens to still parse.
pub fn escape(src: []const u8, out: []u8) error{NoSpace}![]u8 {
    const needed = escapedLen(src);
    if (needed > out.len) return error.NoSpace;

    var written: usize = 0;
    for (src) |byte| {
        if (form(byte)) |ent| {
            @memcpy(out[written..][0..ent.len], ent);
            written += ent.len;
        } else {
            out[written] = byte;
            written += 1;
        }
    }
    return out[0..written];
}

// --- tests ---

const std = @import("std");
const entity = @This();

test "every metacharacter has an entity form and nothing else does" {
    try std.testing.expectEqualStrings("&amp;", entity.form('&').?);
    try std.testing.expectEqualStrings("&lt;", entity.form('<').?);
    try std.testing.expectEqualStrings("&gt;", entity.form('>').?);
    try std.testing.expectEqualStrings("&quot;", entity.form('"').?);
    try std.testing.expectEqualStrings("&apos;", entity.form('\'').?);

    for ("azAZ09 _-.:/\\\n\t") |byte| try std.testing.expect(entity.form(byte) == null);
}

test "the longest entity fits the published cap" {
    try std.testing.expectEqual(@as(usize, 6), entity.form('"').?.len);
    try std.testing.expect(entity.form('"').?.len <= entity.limits.entity_bytes);
}

test "escaped length is what escaping writes" {
    const cases = [_][]const u8{ "", "plain", "a&b", "<<>>", "\"'\"'", "mixed <tag attr=\"v\">" };
    var buffer: [128]u8 = undefined;
    for (cases) |case| {
        const written = try entity.escape(case, &buffer);
        try std.testing.expectEqual(entity.escapedLen(case), written.len);
    }
}

test "escaping substitutes all five in one pass" {
    var buffer: [64]u8 = undefined;
    const written = try entity.escape("a&b<c>d\"e'f", &buffer);
    try std.testing.expectEqualStrings("a&amp;b&lt;c&gt;d&quot;e&apos;f", written);
}

test "a value that does not fit is refused whole" {
    var buffer: [4]u8 = undefined;
    try std.testing.expectError(error.NoSpace, entity.escape("&", &buffer));

    // Exactly enough is not a refusal.
    var exact: [5]u8 = undefined;
    try std.testing.expectEqualStrings("&amp;", try entity.escape("&", &exact));
}

test "an empty source escapes to an empty result" {
    var buffer: [1]u8 = undefined;
    try std.testing.expectEqual(@as(usize, 0), (try entity.escape("", &buffer)).len);
}
