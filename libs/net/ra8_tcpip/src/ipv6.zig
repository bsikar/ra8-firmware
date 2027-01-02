//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! RFC 8200 / RFC 4291 / RFC 5952 freestanding IPv6 core layer, EUI-64
//! interface identifiers, solicited-node multicast MAC mapping, extension
//! header walking, and unified dual-stack (IPv4 + IPv6) socket primitives.

const std = @import("std");
const types = @import("types.zig");
const checksum = @import("checksum.zig");

pub const ethertype_ipv6: u16 = 0x86dd;
pub const header_len: usize = 40;
pub const min_mtu: u16 = 1280;
pub const default_hop_limit: u8 = 64;

pub const next_hop_by_hop: u8 = 0;
pub const next_tcp: u8 = 6;
pub const next_udp: u8 = 17;
pub const next_routing: u8 = 43;
pub const next_fragment: u8 = 44;
pub const next_icmpv6: u8 = 58;
pub const next_no_next: u8 = 59;
pub const next_dest_opts: u8 = 60;

/// 128-bit IPv6 address in network byte order.
pub const Ipv6Addr = extern struct {
    bytes: [16]u8,

    pub const unspecified: Ipv6Addr = .{ .bytes = @splat(0) };
    pub const loopback: Ipv6Addr = .{ .bytes = .{ 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1 } };
    pub const all_nodes_link_local: Ipv6Addr = .{ .bytes = .{ 0xff, 0x02, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1 } };
    pub const all_routers_link_local: Ipv6Addr = .{ .bytes = .{ 0xff, 0x02, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 2 } };
    pub const mdns_multicast: Ipv6Addr = .{ .bytes = .{ 0xff, 0x02, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0xfb } };

    pub fn fromBytes(b: [16]u8) Ipv6Addr {
        return .{ .bytes = b };
    }

    pub fn fromWords(words: [8]u16) Ipv6Addr {
        var out: [16]u8 = undefined;
        for (words, 0..) |w, i| {
            std.mem.writeInt(u16, out[i * 2 ..][0..2], w, .big);
        }
        return .{ .bytes = out };
    }

    pub fn toWords(self: Ipv6Addr) [8]u16 {
        var out: [8]u16 = undefined;
        for (0..8) |i| {
            out[i] = std.mem.readInt(u16, self.bytes[i * 2 ..][0..2], .big);
        }
        return out;
    }

    pub fn eql(self: Ipv6Addr, other: Ipv6Addr) bool {
        return std.mem.eql(u8, &self.bytes, &other.bytes);
    }

    pub fn isUnspecified(self: Ipv6Addr) bool {
        return self.eql(unspecified);
    }

    pub fn isLoopback(self: Ipv6Addr) bool {
        return self.eql(loopback);
    }

    pub fn isMulticast(self: Ipv6Addr) bool {
        return self.bytes[0] == 0xff;
    }

    pub fn isLinkLocal(self: Ipv6Addr) bool {
        return self.bytes[0] == 0xfe and (self.bytes[1] & 0xc0) == 0x80;
    }

    pub fn isGlobalUnicast(self: Ipv6Addr) bool {
        return !self.isUnspecified() and !self.isLoopback() and
            !self.isMulticast() and !self.isLinkLocal();
    }

    /// RFC 4291 Appendix A Modified EUI-64 address from a /64 prefix and 48-bit MAC.
    pub fn fromEui64(prefix64: [8]u8, mac: types.MacAddr) Ipv6Addr {
        var out: [16]u8 = undefined;
        @memcpy(out[0..8], &prefix64);
        out[8] = mac.bytes[0] ^ 0x02; // Flip universal/local bit.
        out[9] = mac.bytes[1];
        out[10] = mac.bytes[2];
        out[11] = 0xff;
        out[12] = 0xfe;
        out[13] = mac.bytes[3];
        out[14] = mac.bytes[4];
        out[15] = mac.bytes[5];
        return .{ .bytes = out };
    }

    /// Construct link-local `fe80::/64` address from MAC via Modified EUI-64.
    pub fn linkLocalFromMac(mac: types.MacAddr) Ipv6Addr {
        return fromEui64(.{ 0xfe, 0x80, 0, 0, 0, 0, 0, 0 }, mac);
    }

    /// RFC 4291 Section 2.7.1 Solicited-Node Multicast Address (`ff02::1:ffXX:XXXX`).
    pub fn solicitedNodeMulticast(self: Ipv6Addr) Ipv6Addr {
        return .{ .bytes = .{
            0xff, 0x02, 0, 0, 0,    0,              0,              0,
            0,    0,    0, 1, 0xff, self.bytes[13], self.bytes[14], self.bytes[15],
        } };
    }

    /// RFC 2464 Section 7 multicast IPv6-to-Ethernet MAC mapping (`33:33:xx:xx:xx:xx`).
    pub fn multicastMac(self: Ipv6Addr) types.MacAddr {
        return types.MacAddr.init(.{
            0x33, 0x33, self.bytes[12], self.bytes[13], self.bytes[14], self.bytes[15],
        });
    }

    /// True if `self` and `other` share the top `prefix_len` bits (0..128).
    pub fn inSamePrefix(self: Ipv6Addr, other: Ipv6Addr, prefix_len: u8) bool {
        if (prefix_len == 0) return true;
        const clamped = @min(prefix_len, 128);
        const full_bytes = clamped / 8;
        const rem_bits: u3 = @intCast(clamped % 8);
        if (!std.mem.eql(u8, self.bytes[0..full_bytes], other.bytes[0..full_bytes])) return false;
        if (rem_bits == 0) return true;
        const mask: u8 = @as(u8, 0xff) << @intCast(8 - @as(u4, rem_bits));
        return (self.bytes[full_bytes] & mask) == (other.bytes[full_bytes] & mask);
    }

    /// Parse canonical RFC 5952 IPv6 text literal (including `::` compression).
    pub fn parse(text: []const u8) types.Error!Ipv6Addr {
        if (text.len < 2 or text.len > 39) return error.InvalidAddress;
        var head_words: [8]u16 = @splat(0);
        var tail_words: [8]u16 = @splat(0);
        var head_len: usize = 0;
        var tail_len: usize = 0;
        var seen_double = false;
        var i: usize = 0;

        if (text[0] == ':') {
            if (text.len < 2 or text[1] != ':') return error.InvalidAddress;
            seen_double = true;
            i = 2;
            if (i == text.len) return unspecified;
        }

        while (i < text.len) {
            if (head_len + tail_len >= 8) return error.InvalidAddress;
            var val: u32 = 0;
            var digits: usize = 0;
            while (i < text.len and text[i] != ':') : (i += 1) {
                const nib = hexDigit(text[i]) orelse return error.InvalidAddress;
                digits += 1;
                if (digits > 4) return error.InvalidAddress;
                val = (val << 4) | nib;
            }
            if (digits == 0) return error.InvalidAddress;
            if (!seen_double) {
                head_words[head_len] = @intCast(val);
                head_len += 1;
            } else {
                tail_words[tail_len] = @intCast(val);
                tail_len += 1;
            }
            if (i == text.len) break;
            // Expect ':'
            i += 1;
            if (i == text.len) return error.InvalidAddress; // Trailing single ':'
            if (text[i] == ':') {
                if (seen_double) return error.InvalidAddress; // Multiple '::'
                seen_double = true;
                i += 1;
                if (i == text.len) break; // Trailing '::'
            }
        }

        if (!seen_double and head_len != 8) return error.InvalidAddress;
        if (seen_double and head_len + tail_len >= 8) return error.InvalidAddress;

        var words: [8]u16 = @splat(0);
        for (0..head_len) |idx| words[idx] = head_words[idx];
        const tail_start = 8 - tail_len;
        for (0..tail_len) |idx| words[tail_start + idx] = tail_words[idx];
        return fromWords(words);
    }
};

fn hexDigit(c: u8) ?u4 {
    if (c >= '0' and c <= '9') return @intCast(c - '0');
    if (c >= 'a' and c <= 'f') return @intCast(c - 'a' + 10);
    if (c >= 'A' and c <= 'F') return @intCast(c - 'A' + 10);
    return null;
}

/// Dual-stack IP address (IPv4 or IPv6).
pub const IpAddr = union(enum) {
    v4: types.Ipv4Addr,
    v6: Ipv6Addr,

    pub fn eql(self: IpAddr, other: IpAddr) bool {
        return switch (self) {
            .v4 => |a| switch (other) {
                .v4 => |b| a.eql(b),
                .v6 => false,
            },
            .v6 => |a| switch (other) {
                .v4 => false,
                .v6 => |b| a.eql(b),
            },
        };
    }

    pub fn isUnspecified(self: IpAddr) bool {
        return switch (self) {
            .v4 => |a| a.isUnspecified(),
            .v6 => |a| a.isUnspecified(),
        };
    }

    pub fn isV6(self: IpAddr) bool {
        return self == .v6;
    }

    /// Parse either a dotted-quad IPv4 literal or an RFC 5952 IPv6 literal.
    pub fn parse(text: []const u8) types.Error!IpAddr {
        if (std.mem.indexOfScalar(u8, text, ':') != null) {
            return .{ .v6 = try Ipv6Addr.parse(text) };
        }
        return .{ .v4 = types.Ipv4Addr.parse(text) orelse return error.InvalidAddress };
    }
};

/// Dual-stack transport endpoint `(IpAddr, port)`.
pub const DualEndpoint = struct {
    ip: IpAddr,
    port: u16,

    pub fn eql(self: DualEndpoint, other: DualEndpoint) bool {
        return self.port == other.port and self.ip.eql(other.ip);
    }
};

/// RFC 8200 40-byte fixed IPv6 header.
pub const Header = struct {
    traffic_class: u8 = 0,
    flow_label: u20 = 0,
    payload_len: u16 = 0,
    next_header: u8,
    hop_limit: u8 = default_hop_limit,
    src: Ipv6Addr,
    dst: Ipv6Addr,
};

pub const Packet = struct {
    header: Header,
    upper_proto: u8,
    payload: []const u8,
};

/// Parse an RFC 8200 IPv6 packet and walk safe extension headers.
/// Rejects fragmented packets (`next_fragment`) and truncated extension headers.
pub fn parse(buf: []const u8) types.Error!Packet {
    if (buf.len < header_len) return error.MalformedPacket;
    const version = buf[0] >> 4;
    if (version != 6) return error.MalformedPacket;

    const traffic_class: u8 = ((buf[0] & 0x0f) << 4) | (buf[1] >> 4);
    const flow_label: u20 = (@as(u20, buf[1] & 0x0f) << 16) |
        (@as(u20, buf[2]) << 8) |
        @as(u20, buf[3]);
    const payload_len = std.mem.readInt(u16, buf[4..6], .big);
    if (header_len + @as(usize, payload_len) > buf.len) return error.MalformedPacket;

    const hdr: Header = .{
        .traffic_class = traffic_class,
        .flow_label = flow_label,
        .payload_len = payload_len,
        .next_header = buf[6],
        .hop_limit = buf[7],
        .src = Ipv6Addr.fromBytes(buf[8..24].*),
        .dst = Ipv6Addr.fromBytes(buf[24..40].*),
    };

    var proto = hdr.next_header;
    var pos: usize = header_len;
    const end: usize = header_len + payload_len;
    var ext_hops: usize = 0;
    while (proto == next_hop_by_hop or proto == next_routing or proto == next_dest_opts or proto == next_fragment) {
        if (proto == next_fragment) return error.FragmentedPacket;
        ext_hops += 1;
        if (ext_hops > 8 or end - pos < 2) return error.MalformedPacket;
        const next_hdr = buf[pos];
        const ext_len: usize = (@as(usize, buf[pos + 1]) + 1) * 8;
        if (ext_len > end - pos) return error.MalformedPacket;
        pos += ext_len;
        proto = next_hdr;
    }

    return .{
        .header = hdr,
        .upper_proto = proto,
        .payload = buf[pos..end],
    };
}

/// Encode an RFC 8200 40-byte IPv6 header and payload into `out`.
pub fn encode(out: []u8, hdr: Header, payload: []const u8) types.Error!usize {
    if (payload.len > 65535 or payload.len > types.ethernet_mtu - header_len) return error.MessageTooLarge;
    const total = header_len + payload.len;
    if (out.len < total) return error.BufferTooSmall;

    out[0] = (6 << 4) | (hdr.traffic_class >> 4);
    out[1] = (hdr.traffic_class << 4) | @as(u8, @truncate(hdr.flow_label >> 16));
    out[2] = @truncate(hdr.flow_label >> 8);
    out[3] = @truncate(hdr.flow_label);
    std.mem.writeInt(u16, out[4..6], @intCast(payload.len), .big);
    out[6] = hdr.next_header;
    out[7] = hdr.hop_limit;
    @memcpy(out[8..24], &hdr.src.bytes);
    @memcpy(out[24..40], &hdr.dst.bytes);
    @memcpy(out[header_len..total], payload);
    return total;
}

/// Encode a UDP datagram with IPv6 pseudo-header checksum (RFC 8200 Section 8.1).
pub fn encodeUdpV6(
    out: []u8,
    src_ip: Ipv6Addr,
    dst_ip: Ipv6Addr,
    src_port: u16,
    dst_port: u16,
    payload: []const u8,
) types.Error!usize {
    const total = types.udp_header_len + payload.len;
    if (total > types.ethernet_mtu - header_len) return error.MessageTooLarge;
    if (out.len < total) return error.BufferTooSmall;

    std.mem.writeInt(u16, out[0..2], src_port, .big);
    std.mem.writeInt(u16, out[2..4], dst_port, .big);
    std.mem.writeInt(u16, out[4..6], @intCast(total), .big);
    out[6] = 0;
    out[7] = 0;
    @memcpy(out[types.udp_header_len..total], payload);
    const csum = checksum.udpChecksumV6(src_ip.bytes, dst_ip.bytes, out[0..total]);
    std.mem.writeInt(u16, out[6..8], csum, .big);
    return total;
}

pub const UdpV6Datagram = struct {
    src_port: u16,
    dst_port: u16,
    payload: []const u8,
};

/// Parse an IPv6 UDP datagram; unlike IPv4, zero checksum is ALWAYS invalid in IPv6.
pub fn parseUdpV6(src_ip: Ipv6Addr, dst_ip: Ipv6Addr, buf: []const u8) types.Error!UdpV6Datagram {
    if (buf.len < types.udp_header_len) return error.MalformedPacket;
    const wire_len = std.mem.readInt(u16, buf[4..6], .big);
    if (wire_len < types.udp_header_len or wire_len > buf.len) return error.MalformedPacket;
    const wire_csum = std.mem.readInt(u16, buf[6..8], .big);
    if (wire_csum == 0) return error.BadChecksum;
    if (checksum.pseudoHeaderChecksumV6(src_ip.bytes, dst_ip.bytes, next_udp, buf[0..wire_len]) != 0) {
        return error.BadChecksum;
    }
    return .{
        .src_port = std.mem.readInt(u16, buf[0..2], .big),
        .dst_port = std.mem.readInt(u16, buf[2..4], .big),
        .payload = buf[types.udp_header_len..wire_len],
    };
}

/// Dual-stack (IPv4 + IPv6) static UDP socket table for unified socket APIs.
pub const DualUdpTable = struct {
    pub const max_sockets: usize = 8;
    pub const queue_depth: usize = 4;
    pub const max_payload: usize = types.ethernet_mtu - header_len - types.udp_header_len;

    pub const Handle = struct {
        index: u8,
        generation: u16,
    };

    pub const RxDatagram = struct {
        src: DualEndpoint,
        len: usize,
    };

    const QueuedDgram = struct {
        src: DualEndpoint = .{ .ip = .{ .v6 = Ipv6Addr.unspecified }, .port = 0 },
        len: u16 = 0,
        data: [max_payload]u8 = @splat(0),
    };

    const Slot = struct {
        in_use: bool = false,
        generation: u16 = 1,
        local_port: u16 = 0,
        v6_only: bool = false,
        head: usize = 0,
        count: usize = 0,
        rx: [queue_depth]QueuedDgram = @splat(.{}),
    };

    slots: [max_sockets]Slot = @splat(.{}),
    dropped_rx: u64 = 0,

    pub fn bind(self: *DualUdpTable, port: u16, v6_only: bool) types.Error!Handle {
        if (port == 0) return error.InvalidAddress;
        for (&self.slots) |*s| {
            if (s.in_use and s.local_port == port) return error.PortInUse;
        }
        for (&self.slots, 0..) |*s, idx| {
            if (!s.in_use) {
                s.in_use = true;
                s.local_port = port;
                s.v6_only = v6_only;
                s.head = 0;
                s.count = 0;
                return .{ .index = @intCast(idx), .generation = s.generation };
            }
        }
        return error.SocketLimitReached;
    }

    pub fn close(self: *DualUdpTable, h: Handle) types.Error!void {
        const s = try self.getMut(h);
        s.in_use = false;
        s.count = 0;
        const next_gen = s.generation +% 1;
        s.generation = if (next_gen == 0) 1 else next_gen;
    }

    pub fn deliver(self: *DualUdpTable, dst_port: u16, src: DualEndpoint, payload: []const u8) bool {
        if (payload.len > max_payload) return false;
        for (&self.slots) |*s| {
            if (!s.in_use or s.local_port != dst_port) continue;
            if (s.v6_only and !src.ip.isV6()) return false;
            if (s.count >= queue_depth) {
                self.dropped_rx +|= 1;
                return false;
            }
            const idx = (s.head + s.count) % queue_depth;
            s.rx[idx].src = src;
            s.rx[idx].len = @intCast(payload.len);
            @memcpy(s.rx[idx].data[0..payload.len], payload);
            s.count += 1;
            return true;
        }
        return false;
    }

    pub fn recvFrom(self: *DualUdpTable, h: Handle, out: []u8) types.Error!?RxDatagram {
        const s = try self.getMut(h);
        if (s.count == 0) return null;
        const item = &s.rx[s.head];
        const n: usize = item.len;
        if (out.len < n) return error.BufferTooSmall;
        @memcpy(out[0..n], item.data[0..n]);
        const src = item.src;
        s.head = (s.head + 1) % queue_depth;
        s.count -= 1;
        return .{ .src = src, .len = n };
    }

    fn getMut(self: *DualUdpTable, h: Handle) types.Error!*Slot {
        if (h.index >= max_sockets) return error.InvalidHandle;
        const s = &self.slots[h.index];
        if (!s.in_use or s.generation != h.generation) return error.InvalidHandle;
        return s;
    }
};

const testing = std.testing;

test "Ipv6Addr parse RFC 5952 formats and reject malformed literals" {
    try testing.expect((try Ipv6Addr.parse("::")).eql(Ipv6Addr.unspecified));
    try testing.expect((try Ipv6Addr.parse("::1")).eql(Ipv6Addr.loopback));
    const ll = try Ipv6Addr.parse("fe80::1");
    try testing.expect(ll.isLinkLocal());
    try testing.expectEqual(@as(u8, 1), ll.bytes[15]);

    const full = try Ipv6Addr.parse("2001:0db8:85a3:0000:0000:8a2e:0370:7334");
    const comp = try Ipv6Addr.parse("2001:db8:85a3::8a2e:370:7334");
    try testing.expect(full.eql(comp));
    try testing.expect(full.isGlobalUnicast());

    try testing.expectError(error.InvalidAddress, Ipv6Addr.parse("2001::db8::1"));
    try testing.expectError(error.InvalidAddress, Ipv6Addr.parse("2001:db8:1:"));
    try testing.expectError(error.InvalidAddress, Ipv6Addr.parse("2001:db8:zzzz::1"));
    try testing.expectError(error.InvalidAddress, Ipv6Addr.parse("1:2:3:4:5:6:7"));
}

test "Ipv6Addr EUI-64, solicited-node multicast, and multicast MAC mapping" {
    const mac = types.MacAddr.init(.{ 0x02, 0x11, 0x22, 0x33, 0x44, 0x55 });
    const ll = Ipv6Addr.linkLocalFromMac(mac);
    try testing.expect(ll.isLinkLocal());
    // 0x02 ^ 0x02 = 0x00, ff:fe inserted in the middle.
    try testing.expectEqualSlices(u8, &.{ 0x00, 0x11, 0x22, 0xff, 0xfe, 0x33, 0x44, 0x55 }, ll.bytes[8..16]);

    const sol = ll.solicitedNodeMulticast();
    try testing.expect(sol.isMulticast());
    try testing.expectEqualSlices(u8, &.{ 0xff, 0x33, 0x44, 0x55 }, sol.bytes[12..16]);

    const m_mac = sol.multicastMac();
    try testing.expect(m_mac.isMulticast());
    try testing.expectEqualSlices(u8, &.{ 0x33, 0x33, 0xff, 0x33, 0x44, 0x55 }, &m_mac.bytes);
}

test "IPv6 header + UDPv6 encode/parse and DualUdpTable v4/v6 delivery" {
    const src = try Ipv6Addr.parse("fe80::1");
    const dst = try Ipv6Addr.parse("fe80::2");
    var udp_buf: [128]u8 = undefined;
    const ulen = try encodeUdpV6(&udp_buf, src, dst, 5000, 6000, "hello-v6");
    var pkt_buf: [256]u8 = undefined;
    const plen = try encode(&pkt_buf, .{
        .next_header = next_udp,
        .src = src,
        .dst = dst,
    }, udp_buf[0..ulen]);

    const parsed_pkt = try parse(pkt_buf[0..plen]);
    try testing.expectEqual(next_udp, parsed_pkt.upper_proto);
    const dgram = try parseUdpV6(parsed_pkt.header.src, parsed_pkt.header.dst, parsed_pkt.payload);
    try testing.expectEqualStrings("hello-v6", dgram.payload);

    // Zero UDP checksum must be rejected in IPv6.
    udp_buf[6] = 0;
    udp_buf[7] = 0;
    try testing.expectError(error.BadChecksum, parseUdpV6(src, dst, udp_buf[0..ulen]));

    // Dual-stack socket table accepts both IPv4 and IPv6 on a dual-stack socket.
    var tbl: DualUdpTable = .{};
    const sock = try tbl.bind(6000, false);
    try testing.expect(tbl.deliver(6000, .{ .ip = .{ .v4 = types.Ipv4Addr.init(10, 0, 0, 1) }, .port = 4000 }, "v4"));
    try testing.expect(tbl.deliver(6000, .{ .ip = .{ .v6 = src }, .port = 5000 }, "v6"));
    var rx: [32]u8 = undefined;
    const r1 = (try tbl.recvFrom(sock, &rx)).?;
    try testing.expect(!r1.src.ip.isV6());
    try testing.expectEqualStrings("v4", rx[0..r1.len]);
    const r2 = (try tbl.recvFrom(sock, &rx)).?;
    try testing.expect(r2.src.ip.isV6());
    try testing.expectEqualStrings("v6", rx[0..r2.len]);
}
