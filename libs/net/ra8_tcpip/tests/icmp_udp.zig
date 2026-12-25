//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for ICMP echo/dest-unreachable + PingTracker and UDP codec/sockets.

const std = @import("std");
const testing = std.testing;
const net = @import("ra8_tcpip");

test "ICMP echo encode/parse, bad checksum rejection, and PingTracker RTT" {
    var buf: [64]u8 = undefined;
    const n = try net.icmp.encodeEcho(&buf, .echo_request, 0x4242, 7, "ping-body");
    const msg = try net.icmp.parse(buf[0..n]);
    try testing.expectEqual(net.icmp.Type.echo_request, msg.msg_type);
    try testing.expectEqual(@as(u16, 0x4242), msg.identifier);
    try testing.expectEqual(@as(u16, 7), msg.sequence);
    try testing.expectEqualStrings("ping-body", msg.payload);

    buf[n - 1] ^= 0x01;
    try testing.expectError(error.BadChecksum, net.icmp.parse(buf[0..n]));

    var tracker: net.icmp.PingTracker = .{};
    const peer = net.types.Ipv4Addr.init(10, 0, 0, 1);
    tracker.recordSent(peer, 0x4242, 7, 1_000);
    try testing.expectEqual(@as(?u64, 15), tracker.recordReply(peer, 0x4242, 7, 1_015));
    try testing.expectEqual(@as(?u64, 15), tracker.getReplyRtt(0x4242, 7));
    try testing.expectEqual(@as(?u64, null), tracker.recordReply(peer, 0x4242, 7, 1_020));
}

test "UDP encode/parse verifies pseudo-header checksum and allows RFC 768 zero checksum" {
    const src = net.types.Ipv4Addr.init(192, 168, 1, 10);
    const dst = net.types.Ipv4Addr.init(192, 168, 1, 20);
    var buf: [64]u8 = undefined;
    const n = try net.udp.encode(&buf, src, dst, 12345, 5000, "datagram!");

    const parsed = try net.udp.parse(src, dst, buf[0..n]);
    try testing.expectEqual(@as(u16, 12345), parsed.header.src_port);
    try testing.expectEqual(@as(u16, 5000), parsed.header.dst_port);
    try testing.expectEqualStrings("datagram!", parsed.payload);

    // Wrong source IP fails pseudo-header checksum.
    try testing.expectError(error.BadChecksum, net.udp.parse(net.types.Ipv4Addr.init(192, 168, 1, 99), dst, buf[0..n]));

    // RFC 768: zero checksum on IPv4 means disabled and must parse cleanly.
    buf[6] = 0;
    buf[7] = 0;
    const no_csum = try net.udp.parse(src, dst, buf[0..n]);
    try testing.expectEqualStrings("datagram!", no_csum.payload);
}

test "UDP SocketTable bind, ephemeral port, delivery, overflow drop, and stale handle" {
    var table = net.udp.SocketTable.init();
    const h1 = try table.bind(8000);
    try testing.expectError(error.PortInUse, table.bind(8000));

    const h2 = try table.bind(0);
    const eph_port = try table.localPort(h2);
    try testing.expect(eph_port >= net.udp.SocketTable.ephemeral_start);

    const peer = net.types.Ipv4Addr.init(10, 0, 0, 9);
    for (0..6) |i| {
        const msg = [_]u8{ 'm', @intCast('0' + i) };
        const accepted = table.deliver(peer, .{
            .header = .{ .src_port = 9999, .dst_port = 8000, .length = 10, .checksum = 0 },
            .payload = &msg,
        });
        try testing.expect(accepted);
    }
    // Queue depth is 4; oldest 4 kept, 2 dropped.
    try testing.expectEqual(@as(usize, 4), try table.pendingCount(h1));

    var rx: [32]u8 = undefined;
    for (0..4) |i| {
        const res = (try table.recvFrom(h1, &rx)).?;
        try testing.expect(res.src.ip.eql(peer));
        try testing.expectEqual(@as(u16, 9999), res.src.port);
        try testing.expectEqual(@as(u8, @intCast('0' + i)), rx[1]);
    }
    try testing.expectEqual(@as(?net.udp.RecvResult, null), try table.recvFrom(h1, &rx));

    try table.unbind(h1);
    try testing.expectError(error.InvalidHandle, table.recvFrom(h1, &rx));
    try table.unbind(h2);
}
