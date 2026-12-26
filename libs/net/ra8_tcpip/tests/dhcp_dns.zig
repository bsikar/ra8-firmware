//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for DHCPv4 client state machine (DORA, NAK, T1/T2, RELEASE) and
//! DNS stub resolver (wire name codec, compression pointer loop defense, cache).

const std = @import("std");
const testing = std.testing;
const net = @import("ra8_tcpip");

test "DHCP client completes DORA, renews at T1, rebinds at T2, handles NAK and RELEASE" {
    const mac = net.types.MacAddr.init(.{ 0x02, 0xde, 0xad, 0xbe, 0xef, 0x01 });
    const server_ip = net.types.Ipv4Addr.init(192, 168, 50, 1);
    const offered_ip = net.types.Ipv4Addr.init(192, 168, 50, 100);
    const mask = net.types.Ipv4Addr.init(255, 255, 255, 0);
    const dns_ip = net.types.Ipv4Addr.init(192, 168, 50, 53);

    var client = net.dhcp.DhcpClient.init(mac, 0x1122_3344);
    client.start(1_000);
    try testing.expectEqual(net.dhcp.State.selecting, client.state);

    var tx_buf: [512]u8 = undefined;
    const disc = (try client.poll(&tx_buf, 1_000)).?;
    try testing.expect(disc.use_zero_src_ip);
    try testing.expect(disc.dst_ip.isBroadcast());
    const parsed_disc = try net.dhcp.parseMessage(tx_buf[0..disc.len]);
    try testing.expectEqual(net.dhcp.MessageType.discover, parsed_disc.msg_type.?);

    // Server replies OFFER.
    var srv_buf: [512]u8 = undefined;
    const offer_len = try net.dhcp.encodeServerMessage(
        &srv_buf,
        .offer,
        parsed_disc.xid,
        mac,
        offered_ip,
        server_ip,
        mask,
        server_ip,
        dns_ip,
        60,
    );
    try client.handleMessage(srv_buf[0..offer_len], 1_100);
    try testing.expectEqual(net.dhcp.State.requesting, client.state);

    // Client emits REQUEST.
    const req = (try client.poll(&tx_buf, 1_100)).?;
    const parsed_req = try net.dhcp.parseMessage(tx_buf[0..req.len]);
    try testing.expectEqual(net.dhcp.MessageType.request, parsed_req.msg_type.?);
    try testing.expect(parsed_req.requested_ip.?.eql(offered_ip));
    try testing.expect(parsed_req.server_id.?.eql(server_ip));

    // Server replies ACK (60s lease => T1=30s, T2=52s).
    const ack_len = try net.dhcp.encodeServerMessage(
        &srv_buf,
        .ack,
        parsed_req.xid,
        mac,
        offered_ip,
        server_ip,
        mask,
        server_ip,
        dns_ip,
        60,
    );
    try client.handleMessage(srv_buf[0..ack_len], 1_200);
    try testing.expectEqual(net.dhcp.State.bound, client.state);
    const lease = client.takeLeaseUpdate().?;
    try testing.expect(lease.ip.eql(offered_ip));
    try testing.expect(lease.dns_server.eql(dns_ip));

    // Advance to T1 (30s -> 31_200ms) -> renewing unicast REQUEST.
    const renew = (try client.poll(&tx_buf, 31_200)).?;
    try testing.expectEqual(net.dhcp.State.renewing, client.state);
    try testing.expect(!renew.use_zero_src_ip);
    try testing.expect(renew.dst_ip.eql(server_ip));

    // Advance to T2 (52s -> 53_500ms) -> rebinding broadcast REQUEST.
    const rebind = (try client.poll(&tx_buf, 53_500)).?;
    try testing.expectEqual(net.dhcp.State.rebinding, client.state);
    try testing.expect(rebind.dst_ip.isBroadcast());

    // NAK restarts discovery with a fresh XID.
    const old_xid = client.xid;
    const nak_len = try net.dhcp.encodeServerMessage(
        &srv_buf,
        .nak,
        client.xid,
        mac,
        net.types.Ipv4Addr.unspecified,
        server_ip,
        mask,
        server_ip,
        dns_ip,
        0,
    );
    try client.handleMessage(srv_buf[0..nak_len], 54_000);
    try testing.expectEqual(net.dhcp.State.selecting, client.state);
    try testing.expect(client.xid != old_xid);

    // Re-bind and test RELEASE.
    const offer2_len = try net.dhcp.encodeServerMessage(
        &srv_buf,
        .offer,
        client.xid,
        mac,
        offered_ip,
        server_ip,
        mask,
        server_ip,
        dns_ip,
        60,
    );
    try client.handleMessage(srv_buf[0..offer2_len], 54_100);
    const ack2_len = try net.dhcp.encodeServerMessage(
        &srv_buf,
        .ack,
        client.xid,
        mac,
        offered_ip,
        server_ip,
        mask,
        server_ip,
        dns_ip,
        60,
    );
    try client.handleMessage(srv_buf[0..ack2_len], 54_200);
    const rel = (try client.release(&tx_buf)).?;
    const parsed_rel = try net.dhcp.parseMessage(tx_buf[0..rel.len]);
    try testing.expectEqual(net.dhcp.MessageType.release, parsed_rel.msg_type.?);
    try testing.expectEqual(net.dhcp.State.idle, client.state);
}

test "DNS encodeName, decodeName compression pointer and loop defense" {
    var wire: [256]u8 = undefined;
    const n = try net.dns.encodeName(&wire, "api.ra8.example.com");
    try testing.expectEqual(@as(u8, 3), wire[0]);
    try testing.expectEqual(@as(u8, 0), wire[n - 1]);

    var decoded: [256]u8 = undefined;
    const dec = try net.dns.decodeName(wire[0..n], 0, &decoded);
    try testing.expectEqualStrings("api.ra8.example.com", decoded[0..dec.name_len]);
    try testing.expectEqual(n, dec.next_offset);

    // Malformed empty label rejected.
    try testing.expectError(error.MalformedPacket, net.dns.encodeName(&wire, "bad..name"));

    // Crafted self-referential compression pointer loop must return CompressionLoop.
    const loop_pkt = [_]u8{ 0xc0, 0x00 };
    try testing.expectError(error.CompressionLoop, net.dns.decodeName(&loop_pkt, 0, &decoded));

    // Mutual 2-byte ping-pong compression loop.
    const mutual_loop = [_]u8{ 0xc0, 0x02, 0xc0, 0x00 };
    try testing.expectError(error.CompressionLoop, net.dns.decodeName(&mutual_loop, 0, &decoded));
}

test "DnsResolver resolves A records, caches with TTL, and times out cleanly" {
    var resolver = net.dns.DnsResolver.init(0x7001);
    const qh = try resolver.startQuery("ra8.example.org", 1_000);
    try testing.expectEqual(net.dns.QueryStatus.pending, try resolver.queryStatus(qh));

    var qbuf: [256]u8 = undefined;
    const qtx = (try resolver.poll(&qbuf, 1_000)).?;
    try testing.expect(qtx.len > net.dns.header_len);

    var rbuf: [256]u8 = undefined;
    const expected_ip = net.types.Ipv4Addr.init(93, 184, 216, 34);
    const rlen = try net.dns.buildResponseA(&rbuf, qh.id, "ra8.example.org", expected_ip, 30);
    try testing.expect(try resolver.handleResponse(rbuf[0..rlen], 1_050));

    switch (try resolver.queryStatus(qh)) {
        .resolved => |ip| try testing.expect(ip.eql(expected_ip)),
        else => return error.TestUnexpectedResult,
    }
    try resolver.releaseQuery(qh);

    // Second query hits cache immediately (case-insensitive).
    const qh_cached = try resolver.startQuery("RA8.EXAMPLE.ORG", 10_000);
    switch (try resolver.queryStatus(qh_cached)) {
        .resolved => |ip| try testing.expect(ip.eql(expected_ip)),
        else => return error.TestUnexpectedResult,
    }
    try resolver.releaseQuery(qh_cached);

    // After TTL expiry (31_050ms), cache misses and unresponded query times out after 3 retries.
    const qh_timeout = try resolver.startQuery("timeout.example.org", 40_000);
    var t: u64 = 40_000;
    var tx_count: usize = 0;
    while (t <= 50_000) : (t += 1_000) {
        if (try resolver.poll(&qbuf, t) != null) tx_count += 1;
    }
    try testing.expectEqual(@as(usize, net.dns.DnsResolver.max_retries), tx_count);
    switch (try resolver.queryStatus(qh_timeout)) {
        .failed => |err| try testing.expectEqual(error.Timeout, err),
        else => return error.TestUnexpectedResult,
    }
    try resolver.releaseQuery(qh_timeout);
}

test "DNS parses CNAME followed by A record and reports NXDOMAIN as NoAnswer" {
    // Build a response with QDCOUNT=1, ANCOUNT=2 (CNAME -> A).
    var pkt: [256]u8 = @splat(0);
    std.mem.writeInt(u16, pkt[0..2], 0x55aa, .big);
    std.mem.writeInt(u16, pkt[2..4], 0x8180, .big); // QR=1, RCODE=0
    std.mem.writeInt(u16, pkt[4..6], 1, .big);
    std.mem.writeInt(u16, pkt[6..8], 2, .big);
    var pos: usize = net.dns.header_len;
    pos += try net.dns.encodeName(pkt[pos..], "www.ra8.test");
    std.mem.writeInt(u16, pkt[pos..][0..2], 1, .big);
    std.mem.writeInt(u16, pkt[pos + 2 ..][0..2], 1, .big);
    pos += 4;

    // Answer 1: CNAME -> target.ra8.test
    std.mem.writeInt(u16, pkt[pos..][0..2], 0xc00c, .big);
    std.mem.writeInt(u16, pkt[pos + 2 ..][0..2], @backingInt(net.dns.QType.cname), .big);
    std.mem.writeInt(u16, pkt[pos + 4 ..][0..2], 1, .big);
    std.mem.writeInt(u32, pkt[pos + 6 ..][0..4], 60, .big);
    var cname_wire: [64]u8 = undefined;
    const cname_len = try net.dns.encodeName(&cname_wire, "target.ra8.test");
    std.mem.writeInt(u16, pkt[pos + 10 ..][0..2], @intCast(cname_len), .big);
    pos += 12;
    @memcpy(pkt[pos .. pos + cname_len], cname_wire[0..cname_len]);
    pos += cname_len;

    // Answer 2: A -> 203.0.113.7
    std.mem.writeInt(u16, pkt[pos..][0..2], 0xc00c, .big);
    std.mem.writeInt(u16, pkt[pos + 2 ..][0..2], @backingInt(net.dns.QType.a), .big);
    std.mem.writeInt(u16, pkt[pos + 4 ..][0..2], 1, .big);
    std.mem.writeInt(u32, pkt[pos + 6 ..][0..4], 45, .big);
    std.mem.writeInt(u16, pkt[pos + 10 ..][0..2], 4, .big);
    pos += 12;
    @memcpy(pkt[pos .. pos + 4], &[_]u8{ 203, 0, 113, 7 });
    pos += 4;

    var addrs: [2]net.types.Ipv4Addr = undefined;
    const parsed = try net.dns.parseResponse(pkt[0..pos], 0x55aa, &addrs);
    try testing.expectEqual(@as(usize, 1), parsed.addr_count);
    try testing.expectEqual(@as(u32, 45), parsed.min_ttl_s);
    try testing.expect(addrs[0].eql(net.types.Ipv4Addr.init(203, 0, 113, 7)));

    // NXDOMAIN (RCODE=3) resolves to failed(NoAnswer) in DnsResolver.
    var resolver = net.dns.DnsResolver.init(0x9001);
    const qh = try resolver.startQuery("missing.ra8.test", 0);
    var nx: [128]u8 = @splat(0);
    const nx_len = try net.dns.buildResponseA(&nx, qh.id, "missing.ra8.test", net.types.Ipv4Addr.init(1, 2, 3, 4), 10);
    nx[3] = (nx[3] & 0xf0) | 3; // RCODE=3 (NXDOMAIN)
    try testing.expect(try resolver.handleResponse(nx[0..nx_len], 10));
    switch (try resolver.queryStatus(qh)) {
        .failed => |err| try testing.expectEqual(error.NoAnswer, err),
        else => return error.TestUnexpectedResult,
    }
    try resolver.releaseQuery(qh);
}

test "adversarial DHCP infinite lease T2 calculation does not overflow u32" {
    const mac = net.types.MacAddr.init(.{ 0x02, 0x00, 0x5e, 0x10, 0x00, 0x01 });
    const server_ip = net.types.Ipv4Addr.init(192, 0, 2, 1);
    const offered_ip = net.types.Ipv4Addr.init(192, 0, 2, 50);
    const mask = net.types.Ipv4Addr.init(255, 255, 255, 0);
    const dns_ip = net.types.Ipv4Addr.init(198, 51, 100, 53);

    var client = net.dhcp.DhcpClient.init(mac, 0x5566_7788);
    client.start(0);
    var pkt: [512]u8 = undefined;
    const disc = (try client.poll(&pkt, 0)).?;
    const xid = (try net.dhcp.parseMessage(pkt[0..disc.len])).xid;

    const offer_len = try net.dhcp.encodeServerMessage(&pkt, .offer, xid, mac, offered_ip, server_ip, mask, server_ip, dns_ip, 0xFFFF_FFFF);
    try client.handleMessage(pkt[0..offer_len], 100);
    _ = try client.poll(&pkt, 100);

    const ack_len = try net.dhcp.encodeServerMessage(&pkt, .ack, xid, mac, offered_ip, server_ip, mask, server_ip, dns_ip, 0xFFFF_FFFF);
    try client.handleMessage(pkt[0..ack_len], 200);
    try testing.expectEqual(net.dhcp.State.bound, client.state);
    try testing.expectEqual(@as(u32, 0xFFFF_FFFF), client.lease.?.lease_time_s);
    try testing.expectEqual(@as(u32, @intCast((@as(u64, 0xFFFF_FFFF) * 7) / 8)), client.lease.?.t2_s);
}

test "adversarial DNS and mDNS reject RDATA name over-read and oversized qdcount" {
    // DNS response with CNAME whose rdlength=1 is shorter than the encoded name (3 bytes) -> MalformedPacket.
    const bad_cname = [_]u8{
        0x12, 0x34, 0x81, 0x80, // id, flags=response
        0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x00, // ancount=1
        0x01, 'a', 0x00, // name "a"
        0x00, 0x05, // type CNAME
        0x00, 0x01, // class IN
        0x00, 0x00, 0x00, 0x3c, // ttl=60
        0x00, 0x01, // rdlength=1 (truncated!)
        0x01, 'b', 0x00, // actual name extends past rdlength!
    };
    var addrs4: [2]net.types.Ipv4Addr = undefined;
    try testing.expectError(error.MalformedPacket, net.dns.parseResponse(&bad_cname, 0x1234, &addrs4));
    var addrs6: [2]net.ipv6.Ipv6Addr = undefined;
    try testing.expectError(error.MalformedPacket, net.dns.parseResponseV6(&bad_cname, 0x1234, &addrs6));

    // mDNS response with qdcount=17 (> 16) -> MalformedPacket (no parser desync).
    var browser = net.mdns_dnssd.MdnsBrowser{};
    const bad_qd = [_]u8{
        0x00, 0x00, 0x84, 0x00,
        0x00, 0x11, 0x00, 0x00,
        0x00, 0x00, 0x00, 0x00,
    };
    try testing.expectError(error.MalformedPacket, browser.ingestResponse(&bad_qd, 100));

    // mDNS PTR with rdlen=1 while name takes 3 bytes -> MalformedPacket.
    const bad_ptr = [_]u8{
        0x00, 0x00, 0x84, 0x00,
        0x00, 0x00, 0x00, 0x01,
        0x00, 0x00, 0x00, 0x00,
        0x01, 's', 0x00, // name
        0x00, 0x0c, // PTR
        0x00, 0x01, // IN
        0x00, 0x00,
        0x00, 0x3c,
        0x00, 0x01, // rdlen=1 (truncated!)
        0x01, 't',
        0x00,
    };
    try testing.expectError(error.MalformedPacket, browser.ingestResponse(&bad_ptr, 100));
}
