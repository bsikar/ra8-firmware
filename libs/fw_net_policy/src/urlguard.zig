//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Exported entry points for the URL and peer-address safety policy.
//!
//! This is the only file that speaks NUL-terminated strings and raw pointers.
//! It validates raw pointers and capacities at the ABI boundary,
//! turns the caller's storage into slices, and hands the decision to the rings
//! below, which work on slices throughout.

const std = @import("std");

const policy = @import("internal/policy.zig");
const root = @import("internal/root.zig");
const url_policy = @import("internal/url.zig");

const AddrClass = root.AddrClass;
const err = root.err;

/// Whether the URL carries a scheme the guard will fetch over.
export fn fw_net_urlguard_scheme_allowed(url: ?[*:0]const u8) bool {
    const text = url orelse return false;
    return url_policy.schemeAllowed(std.mem.span(text));
}

/// Classify a peer address literal.
export fn fw_net_urlguard_classify_ip(ip: ?[*:0]const u8) u8 {
    const text = ip orelse return @backingInt(AddrClass.unknown);
    return @backingInt(policy.classifyIp(std.mem.span(text)));
}

/// Whether an address of this class may be fetched.
///
/// An unrecognized class value is treated as neither
/// public nor unknown, so it rides the caller's opt-in rather than being let
/// through on its own.
export fn fw_net_urlguard_addr_fetchable(cls: u8, allow_private: bool) bool {
    const class = std.enums.fromInt(AddrClass, cls) orelse return allow_private;
    return policy.fetchable(class, allow_private);
}

/// Whether `add` more bytes would carry `have` past `cap`.
export fn fw_net_urlguard_size_exceeds(have: u64, add: u64, cap: u64) bool {
    return policy.sizeExceeds(have, add, cap);
}

/// Copy the lower-cased authority of the URL into the caller's buffer.
export fn fw_net_urlguard_host(url: ?[*:0]const u8, out: ?[*]u8, cap: usize) u16 {
    const buffer = out orelse return err.invalid_arg;
    if (cap == 0) return err.invalid_arg;
    buffer[0] = 0;
    const text = url orelse return err.invalid_arg;
    return url_policy.copyHost(std.mem.span(text), buffer[0..cap]);
}

/// Copy the path of the URL into the caller's buffer, query and fragment cut.
export fn fw_net_urlguard_path(url: ?[*:0]const u8, out: ?[*]u8, cap: usize) u16 {
    const buffer = out orelse return err.invalid_arg;
    if (cap == 0) return err.invalid_arg;
    buffer[0] = 0;
    const text = url orelse return err.invalid_arg;
    return url_policy.copyPath(std.mem.span(text), buffer[0..cap]);
}

test "urlguard C ABI guards null pointers, capacities, and classification" {
    const testing = std.testing;
    try testing.expect(!fw_net_urlguard_scheme_allowed(null));
    try testing.expect(fw_net_urlguard_scheme_allowed("https://example.test/book"));
    try testing.expect(!fw_net_urlguard_scheme_allowed("file:///etc/passwd"));
    try testing.expectEqual(@backingInt(AddrClass.unknown), fw_net_urlguard_classify_ip(null));
    try testing.expectEqual(@backingInt(AddrClass.public), fw_net_urlguard_classify_ip("198.51.100.1"));
    try testing.expect(fw_net_urlguard_addr_fetchable(@backingInt(AddrClass.public), false));
    try testing.expect(!fw_net_urlguard_addr_fetchable(@backingInt(AddrClass.loopback), false));
    try testing.expect(fw_net_urlguard_size_exceeds(100, 1, 100));
    try testing.expect(!fw_net_urlguard_size_exceeds(50, 50, 100));

    var buf: [64]u8 = @splat(0);
    try testing.expectEqual(err.invalid_arg, fw_net_urlguard_host(null, &buf, buf.len));
    try testing.expectEqual(err.invalid_arg, fw_net_urlguard_host("https://example.test/", &buf, 0));
    try testing.expectEqual(err.ok, fw_net_urlguard_host("https://Example.Test/a?q=1", &buf, buf.len));
    try testing.expectEqualStrings("example.test", std.mem.sliceTo(&buf, 0));
    try testing.expectEqual(err.ok, fw_net_urlguard_path("https://example.test/a/b?q=1#frag", &buf, buf.len));
    try testing.expectEqualStrings("/a/b", std.mem.sliceTo(&buf, 0));
}
