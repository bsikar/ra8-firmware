// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Unit tests for `ra8_net_urlguard`.

const std = @import("std");
const fw_net_policy = @import("fw_net_policy");
const err = @import("fw_core").err;

const Ra8NetAddrClass = u8;
const ra8_net_addr_public: Ra8NetAddrClass = @backingInt(fw_net_policy.AddrClass.public);
const ra8_net_addr_loopback: Ra8NetAddrClass = @backingInt(fw_net_policy.AddrClass.loopback);
const ra8_net_addr_private: Ra8NetAddrClass = @backingInt(fw_net_policy.AddrClass.private);
const ra8_net_addr_linklocal: Ra8NetAddrClass = @backingInt(fw_net_policy.AddrClass.linklocal);
const ra8_net_addr_unknown: Ra8NetAddrClass = @backingInt(fw_net_policy.AddrClass.unknown);

fn urlguardSchemeAllowed(url: ?[*:0]const u8) bool {
    const text = url orelse return false;
    return fw_net_policy.schemeAllowed(std.mem.span(text));
}
fn urlguardClassifyIp(ip: ?[*:0]const u8) Ra8NetAddrClass {
    const text = ip orelse return ra8_net_addr_unknown;
    return @backingInt(fw_net_policy.classifyIp(std.mem.span(text)));
}
fn urlguardAddrFetchable(cls: Ra8NetAddrClass, allow_private: bool) bool {
    return fw_net_policy.addrFetchableRaw(cls, allow_private);
}
fn urlguardSizeExceeds(have: u64, add: u64, cap: u64) bool {
    return fw_net_policy.sizeExceeds(have, add, cap);
}
fn urlguardHost(url: ?[*:0]const u8, out: ?[*]u8, cap: usize) err.Err {
    const buffer = out orelse return err.invalid_arg;
    if (cap == 0) return err.invalid_arg;
    buffer[0] = 0;
    const text = url orelse return err.invalid_arg;
    return fw_net_policy.copyHost(std.mem.span(text), buffer[0..cap]);
}
fn urlguardPath(url: ?[*:0]const u8, out: ?[*]u8, cap: usize) err.Err {
    const buffer = out orelse return err.invalid_arg;
    if (cap == 0) return err.invalid_arg;
    buffer[0] = 0;
    const text = url orelse return err.invalid_arg;
    return fw_net_policy.copyPath(std.mem.span(text), buffer[0..cap]);
}

const urlguard_test_buf: usize = 64;

test "urlguard: only http and https pass the allowlist" {
    try std.testing.expect(urlguardSchemeAllowed("http://example.com/a"));
    try std.testing.expect(urlguardSchemeAllowed("https://example.com/a"));
    try std.testing.expect(urlguardSchemeAllowed("HTTPS://EXAMPLE.COM/a"));
    try std.testing.expect(!urlguardSchemeAllowed("file:///etc/passwd"));
    try std.testing.expect(!urlguardSchemeAllowed("ftp://example.com"));
    try std.testing.expect(!urlguardSchemeAllowed("data:text/plain,hi"));
    try std.testing.expect(!urlguardSchemeAllowed(""));
    try std.testing.expect(!urlguardSchemeAllowed(null));
    try std.testing.expect(!urlguardSchemeAllowed("http:/example.com"));
}

test "urlguard: IPv4 literals land in the right class" {
    try std.testing.expectEqual(ra8_net_addr_public, urlguardClassifyIp("93.184.216.34"));
    try std.testing.expectEqual(ra8_net_addr_loopback, urlguardClassifyIp("127.0.0.1"));
    try std.testing.expectEqual(ra8_net_addr_loopback, urlguardClassifyIp("127.255.255.254"));
    try std.testing.expectEqual(ra8_net_addr_private, urlguardClassifyIp("10.0.0.1"));
    try std.testing.expectEqual(ra8_net_addr_private, urlguardClassifyIp("172.16.0.1"));
    try std.testing.expectEqual(ra8_net_addr_private, urlguardClassifyIp("172.31.255.254"));
    try std.testing.expectEqual(ra8_net_addr_public, urlguardClassifyIp("172.15.0.1"));
    try std.testing.expectEqual(ra8_net_addr_public, urlguardClassifyIp("172.32.0.1"));
    try std.testing.expectEqual(ra8_net_addr_private, urlguardClassifyIp("192.168.1.1"));
    try std.testing.expectEqual(ra8_net_addr_public, urlguardClassifyIp("192.167.1.1"));
    try std.testing.expectEqual(ra8_net_addr_private, urlguardClassifyIp("100.64.0.1"));
    try std.testing.expectEqual(ra8_net_addr_private, urlguardClassifyIp("100.127.0.1"));
    try std.testing.expectEqual(ra8_net_addr_public, urlguardClassifyIp("100.63.0.1"));
    try std.testing.expectEqual(ra8_net_addr_public, urlguardClassifyIp("100.128.0.1"));
    try std.testing.expectEqual(ra8_net_addr_linklocal, urlguardClassifyIp("169.254.169.254"));
    try std.testing.expectEqual(ra8_net_addr_public, urlguardClassifyIp("169.253.0.1"));
    try std.testing.expectEqual(ra8_net_addr_unknown, urlguardClassifyIp("0.0.0.0"));
    try std.testing.expectEqual(ra8_net_addr_unknown, urlguardClassifyIp("224.0.0.1"));
    try std.testing.expectEqual(ra8_net_addr_unknown, urlguardClassifyIp("255.255.255.255"));
}

test "urlguard: malformed literals are unknown" {
    try std.testing.expectEqual(ra8_net_addr_unknown, urlguardClassifyIp(null));
    try std.testing.expectEqual(ra8_net_addr_unknown, urlguardClassifyIp(""));
    try std.testing.expectEqual(ra8_net_addr_unknown, urlguardClassifyIp("example.com"));
    try std.testing.expectEqual(ra8_net_addr_unknown, urlguardClassifyIp("1.2.3"));
    try std.testing.expectEqual(ra8_net_addr_unknown, urlguardClassifyIp("1.2.3.4.5"));
    try std.testing.expectEqual(ra8_net_addr_unknown, urlguardClassifyIp("1.2.3.256"));
    try std.testing.expectEqual(ra8_net_addr_unknown, urlguardClassifyIp("1.2.3.4 "));
    try std.testing.expectEqual(ra8_net_addr_unknown, urlguardClassifyIp("1.2.3.04"));
    try std.testing.expectEqual(ra8_net_addr_unknown, urlguardClassifyIp("0177.0.0.1"));
    try std.testing.expectEqual(ra8_net_addr_unknown, urlguardClassifyIp("fe80::1%eth0"));
    try std.testing.expectEqual(ra8_net_addr_unknown, urlguardClassifyIp("12345::1"));
    try std.testing.expectEqual(ra8_net_addr_unknown, urlguardClassifyIp("1::2::3"));
    try std.testing.expectEqual(ra8_net_addr_unknown, urlguardClassifyIp("1:2:3:4:5:6:7"));
    try std.testing.expectEqual(ra8_net_addr_unknown, urlguardClassifyIp("1:2:3:4:5:6:7:8:9"));
    try std.testing.expectEqual(ra8_net_addr_unknown, urlguardClassifyIp(":1:2:3:4:5:6:7:8"));
    try std.testing.expectEqual(ra8_net_addr_unknown, urlguardClassifyIp("1:2:3:4:5:6:7:8:"));
}

test "urlguard: IPv6 and mapped IPv4 classify correctly" {
    try std.testing.expectEqual(ra8_net_addr_loopback, urlguardClassifyIp("::1"));
    try std.testing.expectEqual(ra8_net_addr_unknown, urlguardClassifyIp("::"));
    try std.testing.expectEqual(
        ra8_net_addr_public,
        urlguardClassifyIp("2606:2800:220:1:248:1893:25c8:1946"),
    );
    try std.testing.expectEqual(ra8_net_addr_public, urlguardClassifyIp("2001:db8::1"));
    try std.testing.expectEqual(ra8_net_addr_linklocal, urlguardClassifyIp("fe80::1"));
    try std.testing.expectEqual(ra8_net_addr_linklocal, urlguardClassifyIp("febf::1"));
    try std.testing.expectEqual(ra8_net_addr_private, urlguardClassifyIp("fc00::1"));
    try std.testing.expectEqual(ra8_net_addr_private, urlguardClassifyIp("fd12:3456::1"));
    try std.testing.expectEqual(ra8_net_addr_unknown, urlguardClassifyIp("ff02::1"));
    try std.testing.expectEqual(ra8_net_addr_loopback, urlguardClassifyIp("::ffff:127.0.0.1"));
    try std.testing.expectEqual(ra8_net_addr_private, urlguardClassifyIp("::ffff:10.0.0.1"));
    try std.testing.expectEqual(ra8_net_addr_public, urlguardClassifyIp("::ffff:93.184.216.34"));
    try std.testing.expectEqual(ra8_net_addr_public, urlguardClassifyIp("::FFFF:93.184.216.34"));
}

test "urlguard: unknown is never fetchable" {
    try std.testing.expect(urlguardAddrFetchable(ra8_net_addr_public, false));
    try std.testing.expect(urlguardAddrFetchable(ra8_net_addr_public, true));
    try std.testing.expect(!urlguardAddrFetchable(ra8_net_addr_loopback, false));
    try std.testing.expect(urlguardAddrFetchable(ra8_net_addr_loopback, true));
    try std.testing.expect(!urlguardAddrFetchable(ra8_net_addr_private, false));
    try std.testing.expect(urlguardAddrFetchable(ra8_net_addr_private, true));
    try std.testing.expect(!urlguardAddrFetchable(ra8_net_addr_linklocal, false));
    try std.testing.expect(urlguardAddrFetchable(ra8_net_addr_linklocal, true));
    try std.testing.expect(!urlguardAddrFetchable(ra8_net_addr_unknown, false));
    try std.testing.expect(!urlguardAddrFetchable(ra8_net_addr_unknown, true));
}

test "urlguard: the size cap cannot overflow" {
    const u64_max = std.math.maxInt(u64);
    try std.testing.expect(!urlguardSizeExceeds(0, 0, 0));
    try std.testing.expect(!urlguardSizeExceeds(u64_max, u64_max, 0));
    try std.testing.expect(!urlguardSizeExceeds(10, 90, 100));
    try std.testing.expect(urlguardSizeExceeds(10, 91, 100));
    try std.testing.expect(urlguardSizeExceeds(101, 0, 100));
    try std.testing.expect(urlguardSizeExceeds(u64_max - 1, 2, u64_max));
    try std.testing.expect(!urlguardSizeExceeds(u64_max - 1, 1, u64_max));
}

test "urlguard: authority keeps its port, drops userinfo" {
    var out: [urlguard_test_buf]u8 = @splat(0);

    try std.testing.expectEqual(err.ok, urlguardHost("https://Example.COM/a/b?q=1", &out, out.len));
    try std.testing.expectEqualStrings("example.com", std.mem.sliceTo(&out, 0));

    try std.testing.expectEqual(err.ok, urlguardHost("http://example.com:8080/a", &out, out.len));
    try std.testing.expectEqualStrings("example.com:8080", std.mem.sliceTo(&out, 0));

    try std.testing.expectEqual(
        err.ok,
        urlguardHost("https://user:pw@evil.example/a", &out, out.len),
    );
    try std.testing.expectEqualStrings("evil.example", std.mem.sliceTo(&out, 0));

    try std.testing.expectEqual(err.ok, urlguardHost("https://example.com/a@b", &out, out.len));
    try std.testing.expectEqualStrings("example.com", std.mem.sliceTo(&out, 0));

    try std.testing.expectEqual(err.ok, urlguardHost("https://example.com", &out, out.len));
    try std.testing.expectEqualStrings("example.com", std.mem.sliceTo(&out, 0));
}

test "urlguard: each authority refusal is distinct" {
    var out: [urlguard_test_buf]u8 = @splat(0);
    var tiny: [4]u8 = @splat(0);

    try std.testing.expectEqual(err.invalid_arg, urlguardHost(null, &out, out.len));
    try std.testing.expectEqual(@as(u8, 0), out[0]);
    try std.testing.expectEqual(err.invalid_arg, urlguardHost("https://a.example", null, 8));
    try std.testing.expectEqual(err.invalid_arg, urlguardHost("https://a.example", &out, 0));

    try std.testing.expectEqual(err.not_found, urlguardHost("example.com/a", &out, out.len));
    try std.testing.expectEqual(@as(u8, 0), out[0]);
    try std.testing.expectEqual(err.not_found, urlguardHost("https:///a", &out, out.len));
    try std.testing.expectEqual(@as(u8, 0), out[0]);

    try std.testing.expectEqual(err.no_mem, urlguardHost("https://example.com/a", &tiny, tiny.len));
    try std.testing.expectEqual(@as(u8, 0), tiny[0]);
}

test "urlguard: path drops query and fragment" {
    var out: [urlguard_test_buf]u8 = @splat(0);
    var tiny: [4]u8 = @splat(0);

    try std.testing.expectEqual(err.ok, urlguardPath("https://example.com/a/b?q=1#f", &out, out.len));
    try std.testing.expectEqualStrings("/a/b", std.mem.sliceTo(&out, 0));

    try std.testing.expectEqual(err.ok, urlguardPath("https://example.com", &out, out.len));
    try std.testing.expectEqualStrings("/", std.mem.sliceTo(&out, 0));

    try std.testing.expectEqual(err.ok, urlguardPath("https://example.com/", &out, out.len));
    try std.testing.expectEqualStrings("/", std.mem.sliceTo(&out, 0));

    try std.testing.expectEqual(err.not_found, urlguardPath("example.com/a", &out, out.len));
    try std.testing.expectEqual(@as(u8, 0), out[0]);
    try std.testing.expectEqual(err.invalid_arg, urlguardPath(null, &out, out.len));
    try std.testing.expectEqual(
        err.no_mem,
        urlguardPath("https://example.com/abcdef", &tiny, tiny.len),
    );
    try std.testing.expectEqual(@as(u8, 0), tiny[0]);
}
