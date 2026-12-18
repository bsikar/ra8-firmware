// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/misc/src/test_ra8_path.c`.

const std = @import("std");
const c = @import("misc_part2_periph_compat");

const k_path_test_cap: usize = 64;
const k_path_test_tiny: usize = 5;

fn expectCString(expected: []const u8, buf: []const u8) !void {
    const actual = std.mem.sliceTo(buf, 0);
    try std.testing.expectEqualStrings(expected, actual);
}

test "path: sanitize null out rejected" {
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.ra8_path_sanitize_segment("ok", null, 8, null),
    );
}

test "path: sanitize sub-minimum cap rejected" {
    var out = [2]u8{ 'Z', 'Z' };
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_size,
        c.ra8_path_sanitize_segment("ok", &out, 1, null),
    );
    try std.testing.expectEqual(@as(u8, 'Z'), out[0]);
}

test "path: clean name copied verbatim" {
    var out: [k_path_test_cap]u8 = @splat(0);
    var verbatim = false;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_path_sanitize_segment("chapter-012.cbz", &out, out.len, &verbatim),
    );
    try std.testing.expect(verbatim);
    try expectCString("chapter-012.cbz", &out);
}

test "path: traversal neutralised" {
    var out: [k_path_test_cap]u8 = @splat(0);
    var verbatim = true;

    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_path_sanitize_segment("../../etc/passwd", &out, out.len, &verbatim),
    );
    try std.testing.expect(!verbatim);
    try std.testing.expect(std.mem.indexOfScalar(u8, std.mem.sliceTo(&out, 0), '/') == null);
    try expectCString(".._.._etc_passwd", &out);

    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_path_sanitize_segment("..", &out, out.len, &verbatim),
    );
    try std.testing.expect(!verbatim);
    try expectCString("item", &out);

    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_path_sanitize_segment("", &out, out.len, &verbatim),
    );
    try expectCString("item", &out);

    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_path_sanitize_segment(null, &out, out.len, &verbatim),
    );
    try std.testing.expect(!verbatim);
    try expectCString("item", &out);
}

test "path: reserved device base prefixed" {
    var out: [k_path_test_cap]u8 = @splat(0);
    var verbatim = true;

    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_path_sanitize_segment("NUL", &out, out.len, &verbatim),
    );
    try std.testing.expect(!verbatim);
    try expectCString("_NUL", &out);

    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_path_sanitize_segment("com4.txt", &out, out.len, &verbatim),
    );
    try expectCString("_com4.txt", &out);

    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_path_sanitize_segment("com0", &out, out.len, &verbatim),
    );
    try std.testing.expect(verbatim);
    try expectCString("com0", &out);
}

test "path: over-long candidate truncated" {
    var out: [k_path_test_tiny]u8 = @splat(0);
    var verbatim = true;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_path_sanitize_segment("abcdefghij", &out, out.len, &verbatim),
    );
    try std.testing.expect(!verbatim);
    try expectCString("abcd", &out);
}

test "path: unsafe join segment refused" {
    var out: [k_path_test_cap]u8 = @splat(0);

    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_path_join_under("/books", "/etc/passwd", &out, out.len),
    );
    try std.testing.expectEqual(@as(u8, 0), out[0]);

    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_path_join_under("/books", "..", &out, out.len),
    );
    try std.testing.expectEqual(@as(u8, 0), out[0]);

    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_path_join_under("/books", "a/b", &out, out.len),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_path_join_under("/books", "", &out, out.len),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.ra8_path_join_under("/books", null, &out, out.len),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.ra8_path_join_under("/books", "ok", null, out.len),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_size,
        c.ra8_path_join_under("/books", "ok", &out, 0),
    );
}

test "path: join composes, refuses truncation" {
    var out: [k_path_test_cap]u8 = @splat(0);
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_path_join_under("/books/incoming", "ch1.cbz", &out, out.len),
    );
    try expectCString("/books/incoming/ch1.cbz", &out);

    var tight: [10]u8 = @splat(0);
    try std.testing.expectEqual(
        c.k_ra8_err_no_mem,
        c.ra8_path_join_under("/books", "chapter.cbz", &tight, tight.len),
    );
    try std.testing.expectEqual(@as(u8, 0), tight[0]);
}

test "path: containment honours directory boundary" {
    var inside = false;

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_path_contained("/a/b", "/a/b", &inside));
    try std.testing.expect(inside);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_path_contained("/a/b", "/a/b/c", &inside));
    try std.testing.expect(inside);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_path_contained("/a/b", "/a/bb", &inside));
    try std.testing.expect(!inside);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_path_contained("/a/b///", "/a/b/c", &inside));
    try std.testing.expect(inside);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_path_contained("/a/b", "/etc/passwd", &inside));
    try std.testing.expect(!inside);
}

test "path: containment rejects bad arguments" {
    var inside = false;
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_path_contained(null, "/a", &inside));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_path_contained("/a", null, &inside));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_path_contained("/a", "/a", null));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_path_contained("", "/a", &inside));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_path_contained("///", "/a", &inside));
}

test "path: sanitise then join cannot escape" {
    const hostile = [_][*c]const u8{ "../../etc/passwd", "..", "/absolute", "a/b/c", "NUL" };

    for (hostile) |name| {
        var leaf: [k_path_test_cap]u8 = @splat(0);
        try std.testing.expectEqual(
            c.k_ra8_ok,
            c.ra8_path_sanitize_segment(name, &leaf, leaf.len, null),
        );

        var dest: [c.k_ra8_path_cap]u8 = @splat(0);
        try std.testing.expectEqual(
            c.k_ra8_ok,
            c.ra8_path_join_under("/books/in", &leaf, &dest, dest.len),
        );

        var inside = false;
        try std.testing.expectEqual(
            c.k_ra8_ok,
            c.ra8_path_contained("/books/in", &dest, &inside),
        );
        try std.testing.expect(inside);
    }
}
