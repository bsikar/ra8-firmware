//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Ethernet II framing and RFC 826 Address Resolution Protocol (ARP) codec
//! with a bounded static ARP cache table and retry pacing.

const std = @import("std");
const types = @import("types.zig");

pub const EtherType = enum(u16) {
    ipv4 = 0x0800,
    arp = 0x0806,
    ipv6 = 0x86dd,
    vlan = 0x8100,
    _,
};

pub const EthHeader = struct {
    dst: types.MacAddr,
    src: types.MacAddr,
    ethertype: EtherType,
};

pub const EthFrame = struct {
    header: EthHeader,
    payload: []const u8,
};

/// Parse an Ethernet II frame. Rejects frames shorter than 14 bytes or
/// longer than `ethernet_frame_max`.
pub fn parseEth(frame: []const u8) types.Error!EthFrame {
    if (frame.len < types.ethernet_header_len or frame.len > types.ethernet_frame_max) {
        return error.MalformedPacket;
    }
    const ethertype_raw = std.mem.readInt(u16, frame[12..14], .big);
    return .{
        .header = .{
            .dst = types.MacAddr.init(frame[0..6].*),
            .src = types.MacAddr.init(frame[6..12].*),
            .ethertype = @fromBackingInt(@intCast(ethertype_raw)),
        },
        .payload = frame[types.ethernet_header_len..],
    };
}

/// Write an Ethernet II header into `out[0..14]`.
pub fn encodeEthHeader(out: []u8, header: EthHeader) types.Error!usize {
    if (out.len < types.ethernet_header_len) return error.BufferTooSmall;
    @memcpy(out[0..6], &header.dst.bytes);
    @memcpy(out[6..12], &header.src.bytes);
    std.mem.writeInt(u16, out[12..14], @backingInt(header.ethertype), .big);
    return types.ethernet_header_len;
}

/// Encode a complete Ethernet II frame (header + payload).
pub fn encodeEthFrame(out: []u8, header: EthHeader, payload: []const u8) types.Error!usize {
    const total = types.ethernet_header_len + payload.len;
    if (total > types.ethernet_frame_max) return error.MessageTooLarge;
    if (out.len < total) return error.BufferTooSmall;
    _ = try encodeEthHeader(out, header);
    @memcpy(out[types.ethernet_header_len..total], payload);
    return total;
}

pub const arp_packet_len: usize = 28;
pub const arp_htype_ethernet: u16 = 1;
pub const arp_ptype_ipv4: u16 = 0x0800;

pub const ArpOp = enum(u16) {
    request = 1,
    reply = 2,
    _,
};

pub const ArpPacket = struct {
    operation: ArpOp,
    sender_mac: types.MacAddr,
    sender_ip: types.Ipv4Addr,
    target_mac: types.MacAddr,
    target_ip: types.Ipv4Addr,
};

/// Parse an Ethernet/IPv4 ARP payload (minimum 28 bytes; trailing Ethernet
/// padding up to 46 bytes is ignored per RFC 826 / IEEE 802.3).
pub fn parseArp(payload: []const u8) types.Error!ArpPacket {
    if (payload.len < arp_packet_len) return error.MalformedPacket;
    const htype = std.mem.readInt(u16, payload[0..2], .big);
    const ptype = std.mem.readInt(u16, payload[2..4], .big);
    const hlen = payload[4];
    const plen = payload[5];
    if (htype != arp_htype_ethernet or ptype != arp_ptype_ipv4 or hlen != 6 or plen != 4) {
        return error.UnsupportedProtocol;
    }
    const op_raw = std.mem.readInt(u16, payload[6..8], .big);
    if (op_raw != @backingInt(ArpOp.request) and op_raw != @backingInt(ArpOp.reply)) {
        return error.UnsupportedProtocol;
    }
    return .{
        .operation = @fromBackingInt(@intCast(op_raw)),
        .sender_mac = types.MacAddr.init(payload[8..14].*),
        .sender_ip = types.Ipv4Addr.fromBytes(payload[14..18].*),
        .target_mac = types.MacAddr.init(payload[18..24].*),
        .target_ip = types.Ipv4Addr.fromBytes(payload[24..28].*),
    };
}

/// Encode an Ethernet/IPv4 ARP packet into `out[0..28]`.
pub fn encodeArp(out: []u8, pkt: ArpPacket) types.Error!usize {
    if (out.len < arp_packet_len) return error.BufferTooSmall;
    std.mem.writeInt(u16, out[0..2], arp_htype_ethernet, .big);
    std.mem.writeInt(u16, out[2..4], arp_ptype_ipv4, .big);
    out[4] = 6;
    out[5] = 4;
    std.mem.writeInt(u16, out[6..8], @backingInt(pkt.operation), .big);
    @memcpy(out[8..14], &pkt.sender_mac.bytes);
    @memcpy(out[14..18], &pkt.sender_ip.octets);
    @memcpy(out[18..24], &pkt.target_mac.bytes);
    @memcpy(out[24..28], &pkt.target_ip.octets);
    return arp_packet_len;
}

/// Build an Ethernet frame carrying an ARP Request for `target_ip`.
pub fn buildArpRequestFrame(
    out: []u8,
    local_mac: types.MacAddr,
    local_ip: types.Ipv4Addr,
    target_ip: types.Ipv4Addr,
) types.Error!usize {
    var arp_buf: [arp_packet_len]u8 = undefined;
    _ = try encodeArp(&arp_buf, .{
        .operation = .request,
        .sender_mac = local_mac,
        .sender_ip = local_ip,
        .target_mac = types.MacAddr.zero,
        .target_ip = target_ip,
    });
    return encodeEthFrame(out, .{
        .dst = types.MacAddr.broadcast,
        .src = local_mac,
        .ethertype = .arp,
    }, &arp_buf);
}

/// Build an Ethernet frame carrying an ARP Reply to `target_mac`/`target_ip`.
pub fn buildArpReplyFrame(
    out: []u8,
    local_mac: types.MacAddr,
    local_ip: types.Ipv4Addr,
    target_mac: types.MacAddr,
    target_ip: types.Ipv4Addr,
) types.Error!usize {
    var arp_buf: [arp_packet_len]u8 = undefined;
    _ = try encodeArp(&arp_buf, .{
        .operation = .reply,
        .sender_mac = local_mac,
        .sender_ip = local_ip,
        .target_mac = target_mac,
        .target_ip = target_ip,
    });
    return encodeEthFrame(out, .{
        .dst = target_mac,
        .src = local_mac,
        .ethertype = .arp,
    }, &arp_buf);
}

/// Static fixed-capacity ARP table with TTL expiration, oldest-entry eviction,
/// and per-IP ARP request rate limiting.
pub const ArpTable = struct {
    pub const capacity: usize = 16;
    pub const default_ttl_ms: u64 = 60_000;
    pub const request_cooldown_ms: u64 = 1_000;

    pub const Entry = struct {
        valid: bool = false,
        resolved: bool = false,
        ip: types.Ipv4Addr = types.Ipv4Addr.unspecified,
        mac: types.MacAddr = types.MacAddr.zero,
        updated_ms: u64 = 0,
        last_request_ms: u64 = 0,
    };

    entries: [capacity]Entry = @splat(.{}),
    ttl_ms: u64 = default_ttl_ms,

    pub fn init(ttl_ms: u64) ArpTable {
        return .{ .ttl_ms = ttl_ms };
    }

    pub fn clear(self: *ArpTable) void {
        self.entries = @splat(.{});
    }

    /// Look up a resolved, non-expired MAC address for `ip`.
    pub fn lookup(self: *const ArpTable, ip: types.Ipv4Addr, now_ms: u64) ?types.MacAddr {
        if (ip.isBroadcast()) return types.MacAddr.broadcast;
        for (&self.entries) |*entry| {
            if (!entry.valid or !entry.resolved) continue;
            if (!entry.ip.eql(ip)) continue;
            if (now_ms >= entry.updated_ms and (now_ms - entry.updated_ms) > self.ttl_ms) {
                return null;
            }
            return entry.mac;
        }
        return null;
    }

    /// Insert or refresh a resolved IP->MAC mapping.
    /// Rejects unspecified/broadcast/multicast sender IPs or multicast/zero MACs.
    pub fn insert(self: *ArpTable, ip: types.Ipv4Addr, mac: types.MacAddr, now_ms: u64) void {
        if (ip.isUnspecified() or ip.isBroadcast() or ip.isMulticast()) return;
        if (mac.isZero() or mac.isBroadcast() or mac.isMulticast()) return;

        for (&self.entries) |*entry| {
            if (entry.valid and entry.ip.eql(ip)) {
                entry.resolved = true;
                entry.mac = mac;
                entry.updated_ms = now_ms;
                return;
            }
        }

        const slot = self.selectSlot(now_ms);
        slot.* = .{
            .valid = true,
            .resolved = true,
            .ip = ip,
            .mac = mac,
            .updated_ms = now_ms,
            .last_request_ms = 0,
        };
    }

    /// Check whether an ARP request for `ip` should be transmitted now, and
    /// record the request timestamp if so (rate-limited to once per cooldown).
    pub fn shouldSendRequest(self: *ArpTable, ip: types.Ipv4Addr, now_ms: u64) bool {
        if (ip.isUnspecified() or ip.isBroadcast() or ip.isMulticast()) return false;
        for (&self.entries) |*entry| {
            if (entry.valid and entry.ip.eql(ip)) {
                if (entry.resolved and now_ms >= entry.updated_ms and (now_ms - entry.updated_ms) <= self.ttl_ms) {
                    return false;
                }
                if (entry.last_request_ms != 0 and now_ms >= entry.last_request_ms and
                    (now_ms - entry.last_request_ms) < request_cooldown_ms)
                {
                    return false;
                }
                entry.last_request_ms = now_ms;
                return true;
            }
        }

        const slot = self.selectSlot(now_ms);
        slot.* = .{
            .valid = true,
            .resolved = false,
            .ip = ip,
            .mac = types.MacAddr.zero,
            .updated_ms = now_ms,
            .last_request_ms = now_ms,
        };
        return true;
    }

    /// Expire stale entries older than `ttl_ms`.
    pub fn expire(self: *ArpTable, now_ms: u64) usize {
        var expired: usize = 0;
        for (&self.entries) |*entry| {
            if (!entry.valid) continue;
            if (now_ms >= entry.updated_ms and (now_ms - entry.updated_ms) > self.ttl_ms) {
                entry.valid = false;
                entry.resolved = false;
                expired += 1;
            }
        }
        return expired;
    }

    pub fn countResolved(self: *const ArpTable, now_ms: u64) usize {
        var total: usize = 0;
        for (&self.entries) |*entry| {
            if (!entry.valid or !entry.resolved) continue;
            if (now_ms >= entry.updated_ms and (now_ms - entry.updated_ms) <= self.ttl_ms) {
                total += 1;
            }
        }
        return total;
    }

    fn selectSlot(self: *ArpTable, now_ms: u64) *Entry {
        for (&self.entries) |*entry| {
            if (!entry.valid) return entry;
            if (now_ms >= entry.updated_ms and (now_ms - entry.updated_ms) > self.ttl_ms) {
                return entry;
            }
        }
        var oldest: *Entry = &self.entries[0];
        for (self.entries[1..]) |*entry| {
            if (entry.updated_ms < oldest.updated_ms) {
                oldest = entry;
            }
        }
        return oldest;
    }
};

test {
    std.testing.refAllDecls(checksum_arp_ip_tests);
}

const checksum_arp_ip_tests = struct {
    const net = @import("stack_root.zig");

    const testing = std.testing;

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
};
