//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Lexical URL policy: the scheme allowlist, and the authority and path the
//! caller is handed back. Purely lexical over caller-owned storage, so no
//! allocation, no network call, and no name resolution happen here.

const ascii = @import("ascii.zig");
const root = @import("root.zig");

const err = root.err;

/// Schemes the guard will fetch over, and the separator anchoring every parse.
const scheme = struct {
    pub const http = "http://";
    pub const https = "https://";
    pub const authority_sep = "://";
};

/// Whether `url` carries a scheme the guard will fetch over.
pub fn schemeAllowed(url: []const u8) bool {
    if (url.len == 0) return false;
    return ascii.startsWithCi(url, scheme.http) or ascii.startsWithCi(url, scheme.https);
}

fn hasCtlOrBackslash(s: []const u8) bool {
    for (s) |ch| {
        if (ch <= 0x20 or ch >= 0x7f or ch == '\\') return true;
    }
    return false;
}

/// The authority of `url`: everything after the first `://` and after any
/// userinfo (split on the *last* `@` before any authority delimiter).
pub fn authority(url: []const u8) ?[]const u8 {
    if (hasCtlOrBackslash(url)) return null;
    const sep = indexOfSep(url) orelse return null;
    const host = url[sep + scheme.authority_sep.len ..];
    const end = indexOfAny(host, "/?#\\") orelse host.len;
    const auth_part = host[0..end];
    const last_at = lastIndexOfScalar(auth_part, '@') orelse return host;
    return host[last_at + 1 ..];
}

/// Copy the lower-cased authority of `url` into `out`, NUL-terminated.
///
/// The port is kept: a politeness policy and a same-origin redirect check are
/// both scoped per (scheme, host, port), so a different port is a different
/// origin. Only userinfo is dropped, in `authority`.
pub fn copyHost(url: []const u8, out: []u8) u16 {
    out[0] = 0;
    if (hasCtlOrBackslash(url)) return err.invalid_arg;
    const host = authority(url) orelse return err.not_found;
    var n: usize = 0;
    while (n < host.len and host[n] != '/' and host[n] != '?' and host[n] != '#' and host[n] != '\\') {
        if ((n + 1) >= out.len) {
            out[0] = 0;
            return err.no_mem;
        }
        out[n] = ascii.lower(host[n]);
        n += 1;
    }
    out[n] = 0;
    if (n == 0) return err.not_found;
    return err.ok;
}

/// Copy the path of `url` into `out`, NUL-terminated, query and fragment cut.
///
/// A URL with no path at all yields `/`, so a caller never has to special-case
/// the empty path when it builds a request line.
pub fn copyPath(url: []const u8, out: []u8) u16 {
    out[0] = 0;
    if (hasCtlOrBackslash(url)) return err.invalid_arg;
    const sep = indexOfSep(url) orelse return err.not_found;
    const host = url[sep + scheme.authority_sep.len ..];
    const start = indexOfScalar(host, '/') orelse return emptyPath(out);
    const path = host[start..];
    var n: usize = 0;
    while (n < path.len and path[n] != '?' and path[n] != '#') {
        if ((n + 1) >= out.len) {
            out[0] = 0;
            return err.no_mem;
        }
        out[n] = path[n];
        n += 1;
    }
    out[n] = 0;
    return err.ok;
}

fn emptyPath(out: []u8) u16 {
    if (out.len < 2) return err.no_mem;
    out[0] = '/';
    out[1] = 0;
    return err.ok;
}

fn indexOfSep(url: []const u8) ?usize {
    const sep = scheme.authority_sep;
    if (url.len < sep.len) return null;
    for (0..(url.len - sep.len) + 1) |i| {
        if (std_eql(url[i..][0..sep.len], sep)) return i;
    }
    return null;
}

fn std_eql(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    for (a, b) |x, y| {
        if (x != y) return false;
    }
    return true;
}

fn indexOfScalar(s: []const u8, needle: u8) ?usize {
    for (s, 0..) |c, i| {
        if (c == needle) return i;
    }
    return null;
}

fn lastIndexOfScalar(s: []const u8, needle: u8) ?usize {
    var i = s.len;
    while (i > 0) {
        i -= 1;
        if (s[i] == needle) return i;
    }
    return null;
}

fn indexOfAny(s: []const u8, set: []const u8) ?usize {
    for (s, 0..) |c, i| {
        for (set) |want| {
            if (c == want) return i;
        }
    }
    return null;
}

const std = @import("std");
const testing = std.testing;

const ok: u16 = 0;
const no_mem: u16 = 0x102;
const not_found: u16 = 0x106;

fn testHost(buf: []u8, text: []const u8) u16 {
    return copyHost(text, buf);
}

fn testPath(buf: []u8, text: []const u8) u16 {
    return copyPath(text, buf);
}

fn asText(buf: []const u8) []const u8 {
    return buf[0 .. std.mem.indexOfScalar(u8, buf, 0) orelse buf.len];
}

test "only http and https are allowed, in any case" {
    try testing.expect(schemeAllowed("http://a"));
    try testing.expect(schemeAllowed("https://a"));
    try testing.expect(schemeAllowed("HTTP://a"));
    try testing.expect(schemeAllowed("HtTpS://a"));
    try testing.expect(!schemeAllowed(""));
    try testing.expect(!schemeAllowed("ftp://a"));
    try testing.expect(!schemeAllowed("file:///etc/passwd"));
    try testing.expect(!schemeAllowed("http:/a"));
    try testing.expect(!schemeAllowed("http"));
}

test "the authority comes back lower-cased" {
    var buf: [64]u8 = undefined;
    try testing.expectEqual(ok, testHost(&buf, "http://Example.COM/Path"));
    try testing.expectEqualStrings("example.com", asText(&buf));
}

test "the port is part of the origin and is kept" {
    var buf: [64]u8 = undefined;
    try testing.expectEqual(ok, testHost(&buf, "https://example.com:8443/x"));
    try testing.expectEqualStrings("example.com:8443", asText(&buf));
}

test "userinfo is dropped" {
    var buf: [64]u8 = undefined;
    try testing.expectEqual(ok, testHost(&buf, "http://user:pw@example.com/x"));
    try testing.expectEqualStrings("example.com", asText(&buf));
}

test "an at sign after the path start is not userinfo" {
    var buf: [64]u8 = undefined;
    try testing.expectEqual(ok, testHost(&buf, "http://example.com/mail@host"));
    try testing.expectEqualStrings("example.com", asText(&buf));
}

test "the authority ends at the first path, query or fragment byte" {
    var buf: [64]u8 = undefined;
    try testing.expectEqual(ok, testHost(&buf, "http://example.com?q=1"));
    try testing.expectEqualStrings("example.com", asText(&buf));
    try testing.expectEqual(ok, testHost(&buf, "http://example.com#frag"));
    try testing.expectEqualStrings("example.com", asText(&buf));
}

test "no separator and an empty authority are both not found" {
    var buf: [64]u8 = undefined;
    try testing.expectEqual(not_found, testHost(&buf, "example.com/x"));
    try testing.expectEqual(not_found, testHost(&buf, "http:///just/a/path"));
}

test "a short buffer refuses and leaves an empty string behind" {
    var buf: [4]u8 = undefined;
    try testing.expectEqual(no_mem, testHost(&buf, "http://example.com/"));
    try testing.expectEqualStrings("", asText(&buf));
}

test "the authority fits exactly when the buffer has room for the NUL" {
    var buf: [12]u8 = undefined;
    try testing.expectEqual(ok, testHost(&buf, "http://example.com/"));
    try testing.expectEqualStrings("example.com", asText(&buf));
    var tight: [11]u8 = undefined;
    try testing.expectEqual(no_mem, testHost(&tight, "http://example.com/"));
}

test "the path comes back with query and fragment cut" {
    var buf: [64]u8 = undefined;
    try testing.expectEqual(ok, testPath(&buf, "http://example.com/a/b?q=1"));
    try testing.expectEqualStrings("/a/b", asText(&buf));
    try testing.expectEqual(ok, testPath(&buf, "http://example.com/a/b#frag"));
    try testing.expectEqualStrings("/a/b", asText(&buf));
}

test "a URL with no path yields a bare slash" {
    var buf: [64]u8 = undefined;
    try testing.expectEqual(ok, testPath(&buf, "http://example.com"));
    try testing.expectEqualStrings("/", asText(&buf));
    try testing.expectEqual(ok, testPath(&buf, "http://example.com?q=1"));
    try testing.expectEqualStrings("/", asText(&buf));
}

test "the bare slash still needs room for its NUL" {
    var buf: [1]u8 = undefined;
    try testing.expectEqual(no_mem, testPath(&buf, "http://example.com"));
}

test "the path is case-preserving, unlike the authority" {
    var buf: [64]u8 = undefined;
    try testing.expectEqual(ok, testPath(&buf, "http://EXAMPLE.com/CaseKept"));
    try testing.expectEqualStrings("/CaseKept", asText(&buf));
}

test "no separator means no path" {
    var buf: [64]u8 = undefined;
    try testing.expectEqual(not_found, testPath(&buf, "example.com/x"));
}

test "a short buffer refuses the path and empties the output" {
    var buf: [4]u8 = undefined;
    try testing.expectEqual(no_mem, testPath(&buf, "http://example.com/long/path"));
    try testing.expectEqualStrings("", asText(&buf));
}
