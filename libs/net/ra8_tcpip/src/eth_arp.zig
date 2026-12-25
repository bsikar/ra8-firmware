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
