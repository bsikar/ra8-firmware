//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! RFC 792 ICMP Echo Request / Echo Reply codec and outbound ping tracker.

const std = @import("std");
const types = @import("types.zig");
const checksum = @import("checksum.zig");

pub const header_len: usize = 8;

pub const Type = enum(u8) {
    echo_reply = 0,
    dest_unreachable = 3,
    echo_request = 8,
    time_exceeded = 11,
    _,
};

pub const DestUnreachableCode = enum(u8) {
    net_unreachable = 0,
    host_unreachable = 1,
    protocol_unreachable = 2,
    port_unreachable = 3,
    frag_needed = 4,
};

pub const Message = struct {
    msg_type: Type,
    code: u8,
    checksum: u16,
    identifier: u16,
    sequence: u16,
    payload: []const u8,
};

/// Parse and verify checksum of an ICMP message.
pub fn parse(buf: []const u8) types.Error!Message {
    if (buf.len < header_len) return error.MalformedPacket;
    if (!checksum.verifyChecksum(buf)) return error.BadChecksum;

    return .{
        .msg_type = @fromBackingInt(@intCast(buf[0])),
        .code = buf[1],
        .checksum = std.mem.readInt(u16, buf[2..4], .big),
        .identifier = std.mem.readInt(u16, buf[4..6], .big),
        .sequence = std.mem.readInt(u16, buf[6..8], .big),
        .payload = buf[header_len..],
    };
}

/// Encode an ICMP Echo Request or Echo Reply with computed RFC 1071 checksum.
pub fn encodeEcho(
    out: []u8,
    msg_type: Type,
    identifier: u16,
    sequence: u16,
    payload: []const u8,
) types.Error!usize {
    const total = header_len + payload.len;
    if (total > types.ethernet_mtu - types.ipv4_header_min_len) return error.MessageTooLarge;
    if (out.len < total) return error.BufferTooSmall;

    out[0] = @backingInt(msg_type);
    out[1] = 0;
    out[2] = 0;
    out[3] = 0;
    std.mem.writeInt(u16, out[4..6], identifier, .big);
    std.mem.writeInt(u16, out[6..8], sequence, .big);
    @memcpy(out[header_len..total], payload);

    const csum = checksum.internetChecksum(out[0..total]);
    std.mem.writeInt(u16, out[2..4], csum, .big);
    return total;
}

/// Encode an ICMP Destination Unreachable message quoting up to 28 bytes of
/// the offending IPv4 header + original transport header per RFC 792.
pub fn encodeDestUnreachable(
    out: []u8,
    code: DestUnreachableCode,
    original_ip_packet: []const u8,
) types.Error!usize {
    const quote_len = @min(original_ip_packet.len, 28);
    const total = header_len + quote_len;
    if (out.len < total) return error.BufferTooSmall;

    out[0] = @backingInt(Type.dest_unreachable);
    out[1] = @backingInt(code);
    out[2] = 0;
    out[3] = 0;
    @memset(out[4..8], 0);
    @memcpy(out[header_len..total], original_ip_packet[0..quote_len]);

    const csum = checksum.internetChecksum(out[0..total]);
    std.mem.writeInt(u16, out[2..4], csum, .big);
    return total;
}

/// Bounded tracker for outbound ICMP Echo requests and observed replies.
pub const PingTracker = struct {
    pub const max_pending: usize = 8;

    pub const Pending = struct {
        active: bool = false,
        replied: bool = false,
        target: types.Ipv4Addr = types.Ipv4Addr.unspecified,
        identifier: u16 = 0,
        sequence: u16 = 0,
        sent_ms: u64 = 0,
        rtt_ms: u64 = 0,
    };

    entries: [max_pending]Pending = @splat(.{}),
    next_slot: usize = 0,

    pub fn recordSent(self: *PingTracker, target: types.Ipv4Addr, id: u16, seq: u16, now_ms: u64) void {
        const slot = &self.entries[self.next_slot];
        self.next_slot = (self.next_slot + 1) % max_pending;
        slot.* = .{
            .active = true,
            .replied = false,
            .target = target,
            .identifier = id,
            .sequence = seq,
            .sent_ms = now_ms,
            .rtt_ms = 0,
        };
    }

    pub fn recordReply(self: *PingTracker, src: types.Ipv4Addr, id: u16, seq: u16, now_ms: u64) ?u64 {
        for (&self.entries) |*entry| {
            if (entry.active and !entry.replied and entry.target.eql(src) and
                entry.identifier == id and entry.sequence == seq)
            {
                entry.replied = true;
                entry.rtt_ms = if (now_ms >= entry.sent_ms) now_ms - entry.sent_ms else 0;
                return entry.rtt_ms;
            }
        }
        return null;
    }

    pub fn getReplyRtt(self: *const PingTracker, id: u16, seq: u16) ?u64 {
        for (&self.entries) |*entry| {
            if (entry.active and entry.replied and entry.identifier == id and entry.sequence == seq) {
                return entry.rtt_ms;
            }
        }
        return null;
    }
};
