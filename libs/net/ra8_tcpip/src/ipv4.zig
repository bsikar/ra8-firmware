//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! RFC 791 IPv4 header codec, strict validation, checksum verification, and
//! fragment rejection (embedded stack drops fragmented IPv4 safely without
//! allocating reassembly memory).

const std = @import("std");
const types = @import("types.zig");
const checksum = @import("checksum.zig");

pub const Protocol = enum(u8) {
    icmp = 1,
    tcp = 6,
    udp = 17,
    _,
};

pub const flag_df: u16 = 0x4000;
pub const flag_mf: u16 = 0x2000;
pub const frag_offset_mask: u16 = 0x1fff;
pub const default_ttl: u8 = 64;

pub const Header = struct {
    version: u4 = 4,
    ihl: u4 = 5,
    dscp_ecn: u8 = 0,
    total_len: u16,
    identification: u16 = 0,
    flags_frag: u16 = flag_df,
    ttl: u8 = default_ttl,
    protocol: Protocol,
    header_checksum: u16 = 0,
    src: types.Ipv4Addr,
    dst: types.Ipv4Addr,

    pub fn headerLenBytes(self: Header) usize {
        return @as(usize, self.ihl) * 4;
    }

    pub fn isFragmented(self: Header) bool {
        return ((self.flags_frag & flag_mf) != 0) or ((self.flags_frag & frag_offset_mask) != 0);
    }
};

pub const Packet = struct {
    header: Header,
    payload: []const u8,
};

/// Parse and strictly validate an IPv4 packet.
/// Checks: minimum length, version == 4, IHL >= 5, IHL*4 <= total_len <= buf.len,
/// TTL > 0, RFC 1071 header checksum, and rejects fragmented packets safely.
pub fn parse(buf: []const u8) types.Error!Packet {
    if (buf.len < types.ipv4_header_min_len) return error.MalformedPacket;

    const ver_ihl = buf[0];
    const version: u4 = @truncate(ver_ihl >> 4);
    const ihl: u4 = @truncate(ver_ihl & 0x0f);
    if (version != 4 or ihl < 5) return error.MalformedPacket;

    const hdr_len: usize = @as(usize, ihl) * 4;
    if (hdr_len > buf.len) return error.MalformedPacket;

    const total_len: usize = std.mem.readInt(u16, buf[2..4], .big);
    if (total_len < hdr_len or total_len > buf.len) return error.MalformedPacket;

    if (!checksum.verifyChecksum(buf[0..hdr_len])) {
        return error.BadChecksum;
    }

    const ttl = buf[8];
    if (ttl == 0) return error.MalformedPacket;

    const header: Header = .{
        .version = version,
        .ihl = ihl,
        .dscp_ecn = buf[1],
        .total_len = @intCast(total_len),
        .identification = std.mem.readInt(u16, buf[4..6], .big),
        .flags_frag = std.mem.readInt(u16, buf[6..8], .big),
        .ttl = ttl,
        .protocol = @fromBackingInt(@intCast(buf[9])),
        .header_checksum = std.mem.readInt(u16, buf[10..12], .big),
        .src = types.Ipv4Addr.fromBytes(buf[12..16].*),
        .dst = types.Ipv4Addr.fromBytes(buf[16..20].*),
    };

    if (header.isFragmented()) return error.FragmentedPacket;

    return .{
        .header = header,
        .payload = buf[hdr_len..total_len],
    };
}

/// Encode a 20-byte IPv4 header and copy `payload` immediately after it.
/// Computes and populates the RFC 1071 header checksum.
pub fn encode(
    out: []u8,
    src: types.Ipv4Addr,
    dst: types.Ipv4Addr,
    protocol: Protocol,
    identification: u16,
    ttl: u8,
    payload: []const u8,
) types.Error!usize {
    const total_len = types.ipv4_header_min_len + payload.len;
    if (total_len > types.ethernet_mtu) return error.MessageTooLarge;
    if (out.len < total_len) return error.BufferTooSmall;

    out[0] = 0x45; // version=4, ihl=5 (20 bytes)
    out[1] = 0x00; // DSCP/ECN
    std.mem.writeInt(u16, out[2..4], @intCast(total_len), .big);
    std.mem.writeInt(u16, out[4..6], identification, .big);
    std.mem.writeInt(u16, out[6..8], flag_df, .big);
    out[8] = if (ttl == 0) default_ttl else ttl;
    out[9] = @backingInt(protocol);
    out[10] = 0;
    out[11] = 0;
    @memcpy(out[12..16], &src.octets);
    @memcpy(out[16..20], &dst.octets);

    const csum = checksum.internetChecksum(out[0..20]);
    std.mem.writeInt(u16, out[10..12], csum, .big);

    @memcpy(out[20..total_len], payload);
    return total_len;
}

/// Check whether an inbound IPv4 packet's destination matches our interface.
pub fn isDestinationForUs(dst: types.Ipv4Addr, cfg: types.NetConfig) bool {
    if (dst.isBroadcast()) return true;
    if (cfg.ip.isUnspecified()) return false;
    if (dst.eql(cfg.ip)) return true;
    return dst.isSubnetBroadcast(cfg.ip, cfg.subnet_mask);
}
