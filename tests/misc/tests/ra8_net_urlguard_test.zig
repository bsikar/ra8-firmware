// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/misc/src/test_ra8_net_urlguard.c`.

const std = @import("std");
const c = @import("c");

const k_urlguard_test_buf: usize = 64;

test "urlguard: only http and https pass the allowlist" {
    try std.testing.expect(c.ra8_net_urlguard_scheme_allowed("http://example.com/a"));
    try std.testing.expect(c.ra8_net_urlguard_scheme_allowed("https://example.com/a"));
    try std.testing.expect(c.ra8_net_urlguard_scheme_allowed("HTTPS://EXAMPLE.COM/a"));
    try std.testing.expect(!c.ra8_net_urlguard_scheme_allowed("file:///etc/passwd"));
    try std.testing.expect(!c.ra8_net_urlguard_scheme_allowed("ftp://example.com"));
    try std.testing.expect(!c.ra8_net_urlguard_scheme_allowed("data:text/plain,hi"));
    try std.testing.expect(!c.ra8_net_urlguard_scheme_allowed(""));
    try std.testing.expect(!c.ra8_net_urlguard_scheme_allowed(null));
    try std.testing.expect(!c.ra8_net_urlguard_scheme_allowed("http:/example.com"));
}

test "urlguard: IPv4 literals land in the right class" {
    try std.testing.expectEqual(c.k_ra8_net_addr_public, c.ra8_net_urlguard_classify_ip("93.184.216.34"));
    try std.testing.expectEqual(c.k_ra8_net_addr_loopback, c.ra8_net_urlguard_classify_ip("127.0.0.1"));
    try std.testing.expectEqual(c.k_ra8_net_addr_loopback, c.ra8_net_urlguard_classify_ip("127.255.255.254"));
    try std.testing.expectEqual(c.k_ra8_net_addr_private, c.ra8_net_urlguard_classify_ip("10.0.0.1"));
    try std.testing.expectEqual(c.k_ra8_net_addr_private, c.ra8_net_urlguard_classify_ip("172.16.0.1"));
    try std.testing.expectEqual(c.k_ra8_net_addr_private, c.ra8_net_urlguard_classify_ip("172.31.255.254"));
    try std.testing.expectEqual(c.k_ra8_net_addr_public, c.ra8_net_urlguard_classify_ip("172.15.0.1"));
    try std.testing.expectEqual(c.k_ra8_net_addr_public, c.ra8_net_urlguard_classify_ip("172.32.0.1"));
    try std.testing.expectEqual(c.k_ra8_net_addr_private, c.ra8_net_urlguard_classify_ip("192.168.1.1"));
    try std.testing.expectEqual(c.k_ra8_net_addr_public, c.ra8_net_urlguard_classify_ip("192.167.1.1"));
    try std.testing.expectEqual(c.k_ra8_net_addr_private, c.ra8_net_urlguard_classify_ip("100.64.0.1"));
    try std.testing.expectEqual(c.k_ra8_net_addr_private, c.ra8_net_urlguard_classify_ip("100.127.0.1"));
    try std.testing.expectEqual(c.k_ra8_net_addr_public, c.ra8_net_urlguard_classify_ip("100.63.0.1"));
    try std.testing.expectEqual(c.k_ra8_net_addr_public, c.ra8_net_urlguard_classify_ip("100.128.0.1"));
    try std.testing.expectEqual(c.k_ra8_net_addr_linklocal, c.ra8_net_urlguard_classify_ip("169.254.169.254"));
    try std.testing.expectEqual(c.k_ra8_net_addr_public, c.ra8_net_urlguard_classify_ip("169.253.0.1"));
    try std.testing.expectEqual(c.k_ra8_net_addr_unknown, c.ra8_net_urlguard_classify_ip("0.0.0.0"));
    try std.testing.expectEqual(c.k_ra8_net_addr_unknown, c.ra8_net_urlguard_classify_ip("224.0.0.1"));
    try std.testing.expectEqual(c.k_ra8_net_addr_unknown, c.ra8_net_urlguard_classify_ip("255.255.255.255"));
}

test "urlguard: malformed literals are unknown" {
    try std.testing.expectEqual(c.k_ra8_net_addr_unknown, c.ra8_net_urlguard_classify_ip(null));
    try std.testing.expectEqual(c.k_ra8_net_addr_unknown, c.ra8_net_urlguard_classify_ip(""));
    try std.testing.expectEqual(c.k_ra8_net_addr_unknown, c.ra8_net_urlguard_classify_ip("example.com"));
    try std.testing.expectEqual(c.k_ra8_net_addr_unknown, c.ra8_net_urlguard_classify_ip("1.2.3"));
    try std.testing.expectEqual(c.k_ra8_net_addr_unknown, c.ra8_net_urlguard_classify_ip("1.2.3.4.5"));
    try std.testing.expectEqual(c.k_ra8_net_addr_unknown, c.ra8_net_urlguard_classify_ip("1.2.3.256"));
    try std.testing.expectEqual(c.k_ra8_net_addr_unknown, c.ra8_net_urlguard_classify_ip("1.2.3.4 "));
    try std.testing.expectEqual(c.k_ra8_net_addr_unknown, c.ra8_net_urlguard_classify_ip("1.2.3.04"));
    try std.testing.expectEqual(c.k_ra8_net_addr_unknown, c.ra8_net_urlguard_classify_ip("0177.0.0.1"));
    try std.testing.expectEqual(c.k_ra8_net_addr_unknown, c.ra8_net_urlguard_classify_ip("fe80::1%eth0"));
    try std.testing.expectEqual(c.k_ra8_net_addr_unknown, c.ra8_net_urlguard_classify_ip("12345::1"));
    try std.testing.expectEqual(c.k_ra8_net_addr_unknown, c.ra8_net_urlguard_classify_ip("1::2::3"));
    try std.testing.expectEqual(c.k_ra8_net_addr_unknown, c.ra8_net_urlguard_classify_ip("1:2:3:4:5:6:7"));
    try std.testing.expectEqual(c.k_ra8_net_addr_unknown, c.ra8_net_urlguard_classify_ip("1:2:3:4:5:6:7:8:9"));
    try std.testing.expectEqual(c.k_ra8_net_addr_unknown, c.ra8_net_urlguard_classify_ip(":1:2:3:4:5:6:7:8"));
    try std.testing.expectEqual(c.k_ra8_net_addr_unknown, c.ra8_net_urlguard_classify_ip("1:2:3:4:5:6:7:8:"));
}

test "urlguard: IPv6 and mapped IPv4 classify correctly" {
    try std.testing.expectEqual(c.k_ra8_net_addr_loopback, c.ra8_net_urlguard_classify_ip("::1"));
    try std.testing.expectEqual(c.k_ra8_net_addr_unknown, c.ra8_net_urlguard_classify_ip("::"));
    try std.testing.expectEqual(
        c.k_ra8_net_addr_public,
        c.ra8_net_urlguard_classify_ip("2606:2800:220:1:248:1893:25c8:1946"),
    );
    try std.testing.expectEqual(c.k_ra8_net_addr_public, c.ra8_net_urlguard_classify_ip("2001:db8::1"));
    try std.testing.expectEqual(c.k_ra8_net_addr_linklocal, c.ra8_net_urlguard_classify_ip("fe80::1"));
    try std.testing.expectEqual(c.k_ra8_net_addr_linklocal, c.ra8_net_urlguard_classify_ip("febf::1"));
    try std.testing.expectEqual(c.k_ra8_net_addr_private, c.ra8_net_urlguard_classify_ip("fc00::1"));
    try std.testing.expectEqual(c.k_ra8_net_addr_private, c.ra8_net_urlguard_classify_ip("fd12:3456::1"));
    try std.testing.expectEqual(c.k_ra8_net_addr_unknown, c.ra8_net_urlguard_classify_ip("ff02::1"));
    try std.testing.expectEqual(c.k_ra8_net_addr_loopback, c.ra8_net_urlguard_classify_ip("::ffff:127.0.0.1"));
    try std.testing.expectEqual(c.k_ra8_net_addr_private, c.ra8_net_urlguard_classify_ip("::ffff:10.0.0.1"));
    try std.testing.expectEqual(c.k_ra8_net_addr_public, c.ra8_net_urlguard_classify_ip("::ffff:93.184.216.34"));
    try std.testing.expectEqual(c.k_ra8_net_addr_public, c.ra8_net_urlguard_classify_ip("::FFFF:93.184.216.34"));
}

test "urlguard: unknown is never fetchable" {
    try std.testing.expect(c.ra8_net_urlguard_addr_fetchable(c.k_ra8_net_addr_public, false));
    try std.testing.expect(c.ra8_net_urlguard_addr_fetchable(c.k_ra8_net_addr_public, true));
    try std.testing.expect(!c.ra8_net_urlguard_addr_fetchable(c.k_ra8_net_addr_loopback, false));
    try std.testing.expect(c.ra8_net_urlguard_addr_fetchable(c.k_ra8_net_addr_loopback, true));
    try std.testing.expect(!c.ra8_net_urlguard_addr_fetchable(c.k_ra8_net_addr_private, false));
    try std.testing.expect(c.ra8_net_urlguard_addr_fetchable(c.k_ra8_net_addr_private, true));
    try std.testing.expect(!c.ra8_net_urlguard_addr_fetchable(c.k_ra8_net_addr_linklocal, false));
    try std.testing.expect(c.ra8_net_urlguard_addr_fetchable(c.k_ra8_net_addr_linklocal, true));
    try std.testing.expect(!c.ra8_net_urlguard_addr_fetchable(c.k_ra8_net_addr_unknown, false));
    try std.testing.expect(!c.ra8_net_urlguard_addr_fetchable(c.k_ra8_net_addr_unknown, true));
}

test "urlguard: the size cap cannot overflow" {
    const u64_max = std.math.maxInt(u64);
    try std.testing.expect(!c.ra8_net_urlguard_size_exceeds(0, 0, 0));
    try std.testing.expect(!c.ra8_net_urlguard_size_exceeds(u64_max, u64_max, 0));
    try std.testing.expect(!c.ra8_net_urlguard_size_exceeds(10, 90, 100));
    try std.testing.expect(c.ra8_net_urlguard_size_exceeds(10, 91, 100));
    try std.testing.expect(c.ra8_net_urlguard_size_exceeds(101, 0, 100));
    try std.testing.expect(c.ra8_net_urlguard_size_exceeds(u64_max - 1, 2, u64_max));
    try std.testing.expect(!c.ra8_net_urlguard_size_exceeds(u64_max - 1, 1, u64_max));
}

test "urlguard: authority keeps its port, drops userinfo" {
    var out: [k_urlguard_test_buf]u8 = @splat(0);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_net_urlguard_host("https://Example.COM/a/b?q=1", &out, out.len));
    try std.testing.expectEqualStrings("example.com", std.mem.sliceTo(&out, 0));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_net_urlguard_host("http://example.com:8080/a", &out, out.len));
    try std.testing.expectEqualStrings("example.com:8080", std.mem.sliceTo(&out, 0));

    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_net_urlguard_host("https://user:pw@evil.example/a", &out, out.len),
    );
    try std.testing.expectEqualStrings("evil.example", std.mem.sliceTo(&out, 0));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_net_urlguard_host("https://example.com/a@b", &out, out.len));
    try std.testing.expectEqualStrings("example.com", std.mem.sliceTo(&out, 0));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_net_urlguard_host("https://example.com", &out, out.len));
    try std.testing.expectEqualStrings("example.com", std.mem.sliceTo(&out, 0));
}

test "urlguard: each authority refusal is distinct" {
    var out: [k_urlguard_test_buf]u8 = @splat(0);
    var tiny: [4]u8 = @splat(0);

    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_net_urlguard_host(null, &out, out.len));
    try std.testing.expectEqual(@as(u8, 0), out[0]);
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_net_urlguard_host("https://a.example", null, 8));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_net_urlguard_host("https://a.example", &out, 0));

    try std.testing.expectEqual(c.k_ra8_err_not_found, c.ra8_net_urlguard_host("example.com/a", &out, out.len));
    try std.testing.expectEqual(@as(u8, 0), out[0]);
    try std.testing.expectEqual(c.k_ra8_err_not_found, c.ra8_net_urlguard_host("https:///a", &out, out.len));
    try std.testing.expectEqual(@as(u8, 0), out[0]);

    try std.testing.expectEqual(c.k_ra8_err_no_mem, c.ra8_net_urlguard_host("https://example.com/a", &tiny, tiny.len));
    try std.testing.expectEqual(@as(u8, 0), tiny[0]);
}

test "urlguard: path drops query and fragment" {
    var out: [k_urlguard_test_buf]u8 = @splat(0);
    var tiny: [4]u8 = @splat(0);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_net_urlguard_path("https://example.com/a/b?q=1#f", &out, out.len));
    try std.testing.expectEqualStrings("/a/b", std.mem.sliceTo(&out, 0));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_net_urlguard_path("https://example.com", &out, out.len));
    try std.testing.expectEqualStrings("/", std.mem.sliceTo(&out, 0));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_net_urlguard_path("https://example.com/", &out, out.len));
    try std.testing.expectEqualStrings("/", std.mem.sliceTo(&out, 0));

    try std.testing.expectEqual(c.k_ra8_err_not_found, c.ra8_net_urlguard_path("example.com/a", &out, out.len));
    try std.testing.expectEqual(@as(u8, 0), out[0]);
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_net_urlguard_path(null, &out, out.len));
    try std.testing.expectEqual(
        c.k_ra8_err_no_mem,
        c.ra8_net_urlguard_path("https://example.com/abcdef", &tiny, tiny.len),
    );
    try std.testing.expectEqual(@as(u8, 0), tiny[0]);
}
