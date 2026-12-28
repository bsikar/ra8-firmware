// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Unit tests for `ra8_path`.

const std = @import("std");
const fw_if_api = @import("fw_if_api");
const err = @import("fw_core").err;
const policy = fw_if_api.path;

const ra8_path_cap: usize = fw_if_api.err.path_cap;

fn pathErr(fault: policy.Fault) err.Err {
    return switch (fault) {
        error.CapTooSmall => err.invalid_size,
        error.NotOneSegment, error.EmptyParent => err.invalid_arg,
        error.WouldTruncate => err.no_mem,
    };
}

fn pathSanitizeSegment(raw: ?[*:0]const u8, out: ?[*]u8, cap: usize, out_verbatim: ?*bool) err.Err {
    const buf_ptr = out orelse return err.null_ptr;
    const buffer = buf_ptr[0..cap];
    const in_slice = if (raw) |r| std.mem.span(r) else null;
    const seg = policy.sanitizeSegment(in_slice, buffer) catch |fault| return pathErr(fault);
    buffer[seg.len] = 0;
    if (out_verbatim) |slot| slot.* = seg.verbatim;
    return err.ok;
}

fn pathJoinUnder(parent: ?[*:0]const u8, seg: ?[*:0]const u8, out: ?[*]u8, cap: usize) err.Err {
    const buf_ptr = out orelse return err.null_ptr;
    if (cap == 0) return err.invalid_size;
    const buffer = buf_ptr[0..cap];
    buffer[0] = 0;
    const p_str = parent orelse return err.null_ptr;
    const s_str = seg orelse return err.null_ptr;
    const len = policy.joinUnder(std.mem.span(p_str), std.mem.span(s_str), buffer) catch |fault| return pathErr(fault);
    buffer[len] = 0;
    return err.ok;
}

fn pathContained(parent: ?[*:0]const u8, candidate: ?[*:0]const u8, out_contained: ?*bool) err.Err {
    const p_str = parent orelse return err.null_ptr;
    const c_str = candidate orelse return err.null_ptr;
    const slot = out_contained orelse return err.null_ptr;
    slot.* = policy.contained(std.mem.span(p_str), std.mem.span(c_str)) catch |fault| return pathErr(fault);
    return err.ok;
}

const path_test_cap: usize = 64;
const path_test_tiny: usize = 5;

fn expectCString(expected: []const u8, buf: []const u8) !void {
    const actual = std.mem.sliceTo(buf, 0);
    try std.testing.expectEqualStrings(expected, actual);
}

test "path: sanitize null out rejected" {
    try std.testing.expectEqual(
        err.null_ptr,
        pathSanitizeSegment("ok", null, 8, null),
    );
}

test "path: sanitize sub-minimum cap rejected" {
    var out = [2]u8{ 'Z', 'Z' };
    try std.testing.expectEqual(
        err.invalid_size,
        pathSanitizeSegment("ok", &out, 1, null),
    );
    try std.testing.expectEqual(@as(u8, 'Z'), out[0]);
}

test "path: clean name copied verbatim" {
    var out: [path_test_cap]u8 = @splat(0);
    var verbatim = false;
    try std.testing.expectEqual(
        err.ok,
        pathSanitizeSegment("chapter-012.cbz", &out, out.len, &verbatim),
    );
    try std.testing.expect(verbatim);
    try expectCString("chapter-012.cbz", &out);
}

test "path: traversal neutralised" {
    var out: [path_test_cap]u8 = @splat(0);
    var verbatim = true;

    try std.testing.expectEqual(
        err.ok,
        pathSanitizeSegment("../../etc/passwd", &out, out.len, &verbatim),
    );
    try std.testing.expect(!verbatim);
    try std.testing.expect(std.mem.indexOfScalar(u8, std.mem.sliceTo(&out, 0), '/') == null);
    try expectCString(".._.._etc_passwd", &out);

    try std.testing.expectEqual(
        err.ok,
        pathSanitizeSegment("..", &out, out.len, &verbatim),
    );
    try std.testing.expect(!verbatim);
    try expectCString("item", &out);

    try std.testing.expectEqual(
        err.ok,
        pathSanitizeSegment("", &out, out.len, &verbatim),
    );
    try expectCString("item", &out);

    try std.testing.expectEqual(
        err.ok,
        pathSanitizeSegment(null, &out, out.len, &verbatim),
    );
    try std.testing.expect(!verbatim);
    try expectCString("item", &out);
}

test "path: reserved device base prefixed" {
    var out: [path_test_cap]u8 = @splat(0);
    var verbatim = true;

    try std.testing.expectEqual(
        err.ok,
        pathSanitizeSegment("NUL", &out, out.len, &verbatim),
    );
    try std.testing.expect(!verbatim);
    try expectCString("_NUL", &out);

    try std.testing.expectEqual(
        err.ok,
        pathSanitizeSegment("com4.txt", &out, out.len, &verbatim),
    );
    try expectCString("_com4.txt", &out);

    try std.testing.expectEqual(
        err.ok,
        pathSanitizeSegment("com0", &out, out.len, &verbatim),
    );
    try std.testing.expect(verbatim);
    try expectCString("com0", &out);
}

test "path: over-long candidate truncated" {
    var out: [path_test_tiny]u8 = @splat(0);
    var verbatim = true;
    try std.testing.expectEqual(
        err.ok,
        pathSanitizeSegment("abcdefghij", &out, out.len, &verbatim),
    );
    try std.testing.expect(!verbatim);
    try expectCString("abcd", &out);
}

test "path: unsafe join segment refused" {
    var out: [path_test_cap]u8 = @splat(0);

    try std.testing.expectEqual(
        err.invalid_arg,
        pathJoinUnder("/books", "/etc/passwd", &out, out.len),
    );
    try std.testing.expectEqual(@as(u8, 0), out[0]);

    try std.testing.expectEqual(
        err.invalid_arg,
        pathJoinUnder("/books", "..", &out, out.len),
    );
    try std.testing.expectEqual(@as(u8, 0), out[0]);

    try std.testing.expectEqual(
        err.invalid_arg,
        pathJoinUnder("/books", "a/b", &out, out.len),
    );
    try std.testing.expectEqual(
        err.invalid_arg,
        pathJoinUnder("/books", "", &out, out.len),
    );
    try std.testing.expectEqual(
        err.null_ptr,
        pathJoinUnder("/books", null, &out, out.len),
    );
    try std.testing.expectEqual(
        err.null_ptr,
        pathJoinUnder("/books", "ok", null, out.len),
    );
    try std.testing.expectEqual(
        err.invalid_size,
        pathJoinUnder("/books", "ok", &out, 0),
    );
}

test "path: join composes, refuses truncation" {
    var out: [path_test_cap]u8 = @splat(0);
    try std.testing.expectEqual(
        err.ok,
        pathJoinUnder("/books/incoming", "ch1.cbz", &out, out.len),
    );
    try expectCString("/books/incoming/ch1.cbz", &out);

    var tight: [10]u8 = @splat(0);
    try std.testing.expectEqual(
        err.no_mem,
        pathJoinUnder("/books", "chapter.cbz", &tight, tight.len),
    );
    try std.testing.expectEqual(@as(u8, 0), tight[0]);
}

test "path: containment honours directory boundary" {
    var inside = false;

    try std.testing.expectEqual(err.ok, pathContained("/a/b", "/a/b", &inside));
    try std.testing.expect(inside);

    try std.testing.expectEqual(err.ok, pathContained("/a/b", "/a/b/c", &inside));
    try std.testing.expect(inside);

    try std.testing.expectEqual(err.ok, pathContained("/a/b", "/a/bb", &inside));
    try std.testing.expect(!inside);

    try std.testing.expectEqual(err.ok, pathContained("/a/b///", "/a/b/c", &inside));
    try std.testing.expect(inside);

    try std.testing.expectEqual(err.ok, pathContained("/a/b", "/etc/passwd", &inside));
    try std.testing.expect(!inside);
}

test "path: containment rejects bad arguments" {
    var inside = false;
    try std.testing.expectEqual(err.null_ptr, pathContained(null, "/a", &inside));
    try std.testing.expectEqual(err.null_ptr, pathContained("/a", null, &inside));
    try std.testing.expectEqual(err.null_ptr, pathContained("/a", "/a", null));
    try std.testing.expectEqual(err.invalid_arg, pathContained("", "/a", &inside));
    try std.testing.expectEqual(err.invalid_arg, pathContained("///", "/a", &inside));
}

test "path: sanitise then join cannot escape" {
    const hostile = [_]?[*:0]const u8{ "../../etc/passwd", "..", "/absolute", "a/b/c", "NUL" };

    for (hostile) |name| {
        var leaf: [path_test_cap:0]u8 = @splat(0);
        try std.testing.expectEqual(
            err.ok,
            pathSanitizeSegment(name, &leaf, leaf.len, null),
        );

        var dest: [ra8_path_cap:0]u8 = @splat(0);
        try std.testing.expectEqual(
            err.ok,
            pathJoinUnder("/books/in", &leaf, &dest, dest.len),
        );

        var inside = false;
        try std.testing.expectEqual(
            err.ok,
            pathContained("/books/in", &dest, &inside),
        );
        try std.testing.expect(inside);
    }
}
