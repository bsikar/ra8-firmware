//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for RFC 1071 checksums, Ethernet II / ARP codecs & table,
//! and IPv4 validation, routing, and fragment rejection.

const std = @import("std");
const testing = std.testing;
const net = @import("ra8_tcpip");

test "RFC 1071 checksum matches canonical IPv4 header vector and odd-length buffers" {
    // Classic RFC 1071 / Wikipedia IPv4 header vector: checksum = 0xB861.
    var hdr = [_]u8{
        0x45, 0x00, 0x00, 0x73, 0x00, 0x00, 0x40, 0x00,
        0x40, 0x11, 0x00, 0x00, 0xc0, 0xa8, 0x00, 0x01,
        0xc0, 0xa8, 0x00, 0xc7,
    };
    const csum = net.checksum.internetChecksum(&hdr);
    try testing.expectEqual(@as(u16, 0xb861), csum);

    hdr[10] = @truncate(csum >> 8);
    hdr[11] = @truncate(csum & 0xff);
    try testing.expect(net.checksum.verifyChecksum(&hdr));

    // Odd length payload verification.
    const odd = [_]u8{ 0x01, 0x02, 0x03, 0x04, 0x05 };
    const odd_csum = net.checksum.internetChecksum(&odd);
    var acc: net.checksum.Checksum = .{};
    acc.update(&odd);
    acc.updateU16Be(odd_csum);
    try testing.expectEqual(@as(u16, 0), acc.finalize());
}

test "Ipv4Addr parse and NetConfig routing nextHop" {
    try testing.expect(net.types.Ipv4Addr.parse("192.168.1.42").?.eql(net.types.Ipv4Addr.init(192, 168, 1, 42)));
    try testing.expectEqual(@as(?net.types.Ipv4Addr, null), net.types.Ipv4Addr.parse("01.2.3.4"));
    try testing.expectEqual(@as(?net.types.Ipv4Addr, null), net.types.Ipv4Addr.parse("256.0.0.1"));
    try testing.expectEqual(@as(?net.types.Ipv4Addr, null), net.types.Ipv4Addr.parse("1.2.3"));
    try testing.expectEqual(@as(?net.types.Ipv4Addr, null), net.types.Ipv4Addr.parse("1.2.3.4.5"));

    const cfg: net.types.NetConfig = .{
        .mac = net.types.MacAddr.init(.{ 0x02, 0x00, 0x00, 0x00, 0x00, 0x01 }),
        .ip = net.types.Ipv4Addr.init(10, 0, 1, 10),
        .subnet_mask = net.types.Ipv4Addr.init(255, 255, 255, 0),
        .gateway = net.types.Ipv4Addr.init(10, 0, 1, 1),
    };
    try testing.expect(cfg.nextHop(net.types.Ipv4Addr.init(10, 0, 1, 99)).?.eql(net.types.Ipv4Addr.init(10, 0, 1, 99)));
    try testing.expect(cfg.nextHop(net.types.Ipv4Addr.init(8, 8, 8, 8)).?.eql(net.types.Ipv4Addr.init(10, 0, 1, 1)));
    try testing.expect(cfg.nextHop(net.types.Ipv4Addr.init(10, 0, 1, 255)).?.eql(net.types.Ipv4Addr.broadcast));
}

test "Ethernet and ARP encode/decode round-trip and malformed rejection" {
    const src_mac = net.types.MacAddr.init(.{ 0x02, 0x11, 0x22, 0x33, 0x44, 0x55 });
    const src_ip = net.types.Ipv4Addr.init(192, 168, 10, 5);
    const dst_ip = net.types.Ipv4Addr.init(192, 168, 10, 1);

    var frame: [64]u8 = undefined;
    const len = try net.eth_arp.buildArpRequestFrame(&frame, src_mac, src_ip, dst_ip);
    const eth = try net.eth_arp.parseEth(frame[0..len]);
    try testing.expect(eth.header.dst.isBroadcast());
    try testing.expect(eth.header.src.eql(src_mac));
    try testing.expectEqual(net.eth_arp.EtherType.arp, eth.header.ethertype);

    const arp = try net.eth_arp.parseArp(eth.payload);
    try testing.expectEqual(net.eth_arp.ArpOp.request, arp.operation);
    try testing.expect(arp.sender_mac.eql(src_mac));
    try testing.expect(arp.sender_ip.eql(src_ip));
    try testing.expect(arp.target_ip.eql(dst_ip));

    // Short Ethernet frame rejected.
    try testing.expectError(error.MalformedPacket, net.eth_arp.parseEth(frame[0..13]));
    // Short ARP payload rejected.
    try testing.expectError(error.MalformedPacket, net.eth_arp.parseArp(eth.payload[0..20]));
}

test "ArpTable lookup, TTL expiration, rate limiting, and oldest eviction" {
    var table = net.eth_arp.ArpTable.init(5_000);
    const ip1 = net.types.Ipv4Addr.init(10, 0, 0, 2);
    const mac1 = net.types.MacAddr.init(.{ 0x02, 0xaa, 0xbb, 0xcc, 0xdd, 0x02 });

    try testing.expectEqual(@as(?net.types.MacAddr, null), table.lookup(ip1, 100));
    try testing.expect(table.shouldSendRequest(ip1, 100));
    try testing.expect(!table.shouldSendRequest(ip1, 500)); // within 1000ms cooldown
    try testing.expect(table.shouldSendRequest(ip1, 1_100)); // cooldown elapsed

    table.insert(ip1, mac1, 1_200);
    try testing.expect(table.lookup(ip1, 2_000).?.eql(mac1));
    try testing.expect(!table.shouldSendRequest(ip1, 2_000));

    // Expires after TTL.
    try testing.expectEqual(@as(?net.types.MacAddr, null), table.lookup(ip1, 7_000));
    try testing.expectEqual(@as(usize, 1), table.expire(7_000));

    // Fill beyond capacity (16) and verify oldest is evicted.
    for (0..20) |i| {
        const ip = net.types.Ipv4Addr.init(10, 0, 0, @intCast(10 + i));
        const mac = net.types.MacAddr.init(.{ 0x02, 0x00, 0x00, 0x00, 0x01, @intCast(i + 1) });
        table.insert(ip, mac, 10_000 + i * 10);
    }
    try testing.expectEqual(@as(usize, net.eth_arp.ArpTable.capacity), table.countResolved(10_500));
    try testing.expectEqual(@as(?net.types.MacAddr, null), table.lookup(net.types.Ipv4Addr.init(10, 0, 0, 10), 10_500));
    try testing.expect(table.lookup(net.types.Ipv4Addr.init(10, 0, 0, 29), 10_500) != null);
}

test "IPv4 encode/parse validates checksum, version, IHL, TTL, and rejects fragments" {
    const src = net.types.Ipv4Addr.init(10, 1, 2, 3);
    const dst = net.types.Ipv4Addr.init(10, 1, 2, 4);
    const payload = "test-ipv4-payload";

    var buf: [128]u8 = undefined;
    const len = try net.ipv4.encode(&buf, src, dst, .udp, 0x1234, 64, payload);
    const pkt = try net.ipv4.parse(buf[0..len]);
    try testing.expect(pkt.header.src.eql(src));
    try testing.expect(pkt.header.dst.eql(dst));
    try testing.expectEqual(net.ipv4.Protocol.udp, pkt.header.protocol);
    try testing.expectEqualStrings(payload, pkt.payload);

    // Corrupt checksum.
    var bad_csum = buf;
    bad_csum[11] ^= 0xff;
    try testing.expectError(error.BadChecksum, net.ipv4.parse(bad_csum[0..len]));

    // Bad version (IPv6 nibble).
    var bad_ver = buf;
    bad_ver[0] = 0x65;
    try testing.expectError(error.MalformedPacket, net.ipv4.parse(bad_ver[0..len]));

    // Fragmented packet (MF flag set + valid checksum).
    var frag = buf;
    frag[6] = 0x20; // MF = 1
    frag[10] = 0;
    frag[11] = 0;
    const fcsum = net.checksum.internetChecksum(frag[0..20]);
    std.mem.writeInt(u16, frag[10..12], fcsum, .big);
    try testing.expectError(error.FragmentedPacket, net.ipv4.parse(frag[0..len]));

    // TTL == 0 rejected even with valid checksum.
    var zero_ttl = buf;
    zero_ttl[8] = 0;
    zero_ttl[10] = 0;
    zero_ttl[11] = 0;
    const zcsum = net.checksum.internetChecksum(zero_ttl[0..20]);
    std.mem.writeInt(u16, zero_ttl[10..12], zcsum, .big);
    try testing.expectError(error.MalformedPacket, net.ipv4.parse(zero_ttl[0..len]));

    // IPv4 header with 4 bytes of NOP options (IHL=6 -> 24-byte header).
    var opt_pkt: [32]u8 = @splat(0);
    opt_pkt[0] = 0x46; // version=4, ihl=6
    std.mem.writeInt(u16, opt_pkt[2..4], 28, .big); // 24 hdr + 4 payload
    opt_pkt[6] = 0x40; // DF
    opt_pkt[8] = 64; // TTL
    opt_pkt[9] = @backingInt(net.ipv4.Protocol.udp);
    @memcpy(opt_pkt[12..16], &src.octets);
    @memcpy(opt_pkt[16..20], &dst.octets);
    @memset(opt_pkt[20..24], 0x01); // 4x NOP option
    @memcpy(opt_pkt[24..28], "ABCD");
    const opt_csum = net.checksum.internetChecksum(opt_pkt[0..24]);
    std.mem.writeInt(u16, opt_pkt[10..12], opt_csum, .big);
    const parsed_opt = try net.ipv4.parse(opt_pkt[0..28]);
    try testing.expectEqual(@as(u4, 6), parsed_opt.header.ihl);
    try testing.expectEqualStrings("ABCD", parsed_opt.payload);
}
