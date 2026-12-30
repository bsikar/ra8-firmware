//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig entry points for the URL and peer-address safety policy.

const std = @import("std");

pub const policy = @import("internal/policy.zig");
pub const root = @import("internal/root.zig");
pub const url_policy = @import("internal/url.zig");

pub const AddrClass = root.AddrClass;
pub const err = root.err;
pub const limits = root.limits;

/// Whether the URL carries a scheme the guard will fetch over.
pub fn schemeAllowed(url: []const u8) bool {
    return url_policy.schemeAllowed(url);
}

/// Classify a peer address literal.
pub fn classifyIp(ip: []const u8) AddrClass {
    return policy.classifyIp(ip);
}

/// Whether an address of this class may be fetched.
pub fn addrFetchable(class: AddrClass, allow_private: bool) bool {
    return policy.fetchable(class, allow_private);
}

/// Whether an integer class value may be fetched; unrecognized values fail closed.
pub fn addrFetchableRaw(cls: u8, allow_private: bool) bool {
    const class = std.enums.fromInt(AddrClass, cls) orelse return false;
    return policy.fetchable(class, allow_private);
}

/// Whether `add` more bytes would carry `have` past `cap`.
pub fn sizeExceeds(have: u64, add: u64, cap: u64) bool {
    return policy.sizeExceeds(have, add, cap);
}

/// Copy the lower-cased authority of the URL into `out` (NUL-terminated).
pub fn copyHost(url: []const u8, out: []u8) u16 {
    if (out.len == 0) return err.invalid_arg;
    out[0] = 0;
    return url_policy.copyHost(url, out);
}

/// Copy the path of the URL into `out` (NUL-terminated), query and fragment cut.
pub fn copyPath(url: []const u8, out: []u8) u16 {
    if (out.len == 0) return err.invalid_arg;
    out[0] = 0;
    return url_policy.copyPath(url, out);
}

test "urlguard pure-Zig guards capacities, schemes, and classification" {
    const testing = std.testing;
    try testing.expect(schemeAllowed("https://example.test/book"));
    try testing.expect(!schemeAllowed("file:///etc/passwd"));
    try testing.expectEqual(AddrClass.loopback, classifyIp("127.0.0.1"));
    try testing.expectEqual(AddrClass.public, classifyIp("93.184.216.34"));
    try testing.expect(addrFetchable(.public, false));
    try testing.expect(!addrFetchable(.private, false));
    try testing.expect(addrFetchable(.private, true));
    try testing.expect(!addrFetchableRaw(255, false));
    try testing.expect(!addrFetchableRaw(255, true));
    try testing.expect(sizeExceeds(10, 5, 14));
    try testing.expect(!sizeExceeds(10, 4, 14));

    var buf: [64]u8 = @splat(0xAA);
    try testing.expectEqual(err.invalid_arg, copyHost("https://example.test/a", buf[0..0]));
    try testing.expectEqual(err.ok, copyHost("https://Example.Test:8443/book?q=1", &buf));
    try testing.expectEqualStrings("example.test:8443", std.mem.sliceTo(&buf, 0));

    try testing.expectEqual(err.invalid_arg, copyPath("https://example.test/a", buf[0..0]));
    try testing.expectEqual(err.ok, copyPath("https://example.test/book/ch1?q=1#top", &buf));
    try testing.expectEqualStrings("/book/ch1", std.mem.sliceTo(&buf, 0));
}

test "urlguard hardens special-use IPv6, embedded NUL, double-@ userinfo, backslash, and CRLF" {
    const testing = std.testing;
    // Special-use IPv6 classifications (IPv4-compatible, NAT64, 6to4, Teredo, site-local).
    try testing.expectEqual(AddrClass.loopback, classifyIp("::127.0.0.1"));
    try testing.expectEqual(AddrClass.loopback, classifyIp("64:ff9b::127.0.0.1"));
    try testing.expectEqual(AddrClass.private, classifyIp("64:ff9b::10.0.0.1"));
    try testing.expectEqual(AddrClass.loopback, classifyIp("2002:7f00:0001::1"));
    try testing.expectEqual(AddrClass.unknown, classifyIp("2001:0000::1"));
    try testing.expectEqual(AddrClass.private, classifyIp("fec0::1"));
    // Embedded NUL in IPv6 literal must fail parse -> .unknown.
    try testing.expectEqual(AddrClass.unknown, classifyIp("2606:2800::1\x00junk"));

    // Authority splits on last @ and rejects backslash/CRLF/CTLs.
    var buf: [64]u8 = @splat(0);
    try testing.expectEqual(err.ok, copyHost("https://a@evil.example@real.example/p", &buf));
    try testing.expectEqualStrings("real.example", std.mem.sliceTo(&buf, 0));
    try testing.expectEqual(err.invalid_arg, copyHost("https://evil.example\\@real.example/", &buf));
    try testing.expectEqual(err.invalid_arg, copyHost("https://example.com\r\nX-Inj: 1/", &buf));
    try testing.expectEqual(err.invalid_arg, copyPath("https://example.com/ok\r\nInjected", &buf));
}
