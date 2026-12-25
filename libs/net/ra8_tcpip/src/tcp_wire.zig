//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! RFC 9293 / RFC 7323 / RFC 2018 TCP wire codec, full options support
//! (MSS/WScale/SACK/Timestamps), IPv4 & IPv6 pseudo-header checksum
//! verification, and wrapping 32-bit sequence number arithmetic.

const std = @import("std");
const types = @import("types.zig");
const checksum = @import("checksum.zig");
const opts = @import("tcp_options.zig");

pub const flag_fin: u8 = 0x01;
pub const flag_syn: u8 = 0x02;
pub const flag_rst: u8 = 0x04;
pub const flag_psh: u8 = 0x08;
pub const flag_ack: u8 = 0x10;
pub const flag_urg: u8 = 0x20;

pub const opt_eol: u8 = opts.opt_eol;
pub const opt_nop: u8 = opts.opt_nop;
pub const opt_mss: u8 = opts.opt_mss;

pub const Header = struct {
    src_port: u16,
    dst_port: u16,
    seq_num: u32,
    ack_num: u32,
    flags: u8,
    window: u16,
    urgent_ptr: u16 = 0,
    mss: ?u16 = null,
    wscale: ?u8 = null,
    sack_permitted: bool = false,
    timestamp: ?opts.Timestamp = null,
    sack_blocks: opts.SackBlocks = .{},

    pub fn hasFlag(self: Header, flag: u8) bool {
        return (self.flags & flag) != 0;
    }

    pub fn toOptions(self: Header) opts.Options {
        return .{
            .mss = self.mss,
            .wscale = self.wscale,
            .sack_permitted = self.sack_permitted,
            .timestamp = self.timestamp,
            .sack_blocks = self.sack_blocks,
        };
    }

    pub fn headerLenBytes(self: Header) usize {
        return types.tcp_header_min_len + self.toOptions().encodedLen();
    }
};

pub const Segment = struct {
    header: Header,
    payload: []const u8,

    /// RFC 9293 segment sequence length (`SEG.LEN`): payload bytes + SYN + FIN.
    pub fn segLen(self: Segment) u32 {
        var n: u32 = @intCast(self.payload.len);
        if (self.header.hasFlag(flag_syn)) n += 1;
        if (self.header.hasFlag(flag_fin)) n += 1;
        return n;
    }
};

/// Signed modular difference `a - b` in 32-bit TCP sequence space.
pub fn seqDiff(a: u32, b: u32) i32 {
    return @bitCast(a -% b);
}

pub fn seqLt(a: u32, b: u32) bool {
    return seqDiff(a, b) < 0;
}

pub fn seqLe(a: u32, b: u32) bool {
    return seqDiff(a, b) <= 0;
}

pub fn seqGt(a: u32, b: u32) bool {
    return seqDiff(a, b) > 0;
}

pub fn seqGe(a: u32, b: u32) bool {
    return seqDiff(a, b) >= 0;
}

/// True if `lo <= x < hi` in wrapping 32-bit sequence space.
pub fn seqInHalfOpen(x: u32, lo: u32, hi: u32) bool {
    return (x -% lo) < (hi -% lo);
}

fn parseBody(buf: []const u8) types.Error!Segment {
    if (buf.len < types.tcp_header_min_len) return error.MalformedPacket;
    const data_offset_words: usize = @as(usize, buf[12] >> 4);
    const hdr_len: usize = data_offset_words * 4;
    if (data_offset_words < 5 or hdr_len > buf.len) return error.MalformedPacket;

    const parsed_opts = try opts.parse(buf[types.tcp_header_min_len..hdr_len]);
    return .{
        .header = .{
            .src_port = std.mem.readInt(u16, buf[0..2], .big),
            .dst_port = std.mem.readInt(u16, buf[2..4], .big),
            .seq_num = std.mem.readInt(u32, buf[4..8], .big),
            .ack_num = std.mem.readInt(u32, buf[8..12], .big),
            .flags = buf[13] & 0x3f,
            .window = std.mem.readInt(u16, buf[14..16], .big),
            .urgent_ptr = std.mem.readInt(u16, buf[18..20], .big),
            .mss = parsed_opts.mss,
            .wscale = parsed_opts.wscale,
            .sack_permitted = parsed_opts.sack_permitted,
            .timestamp = parsed_opts.timestamp,
            .sack_blocks = parsed_opts.sack_blocks,
        },
        .payload = buf[hdr_len..],
    };
}

/// Parse a TCP segment, verify IPv4 pseudo-header checksum, and parse options.
pub fn parse(src_ip: types.Ipv4Addr, dst_ip: types.Ipv4Addr, buf: []const u8) types.Error!Segment {
    if (buf.len < types.tcp_header_min_len) return error.MalformedPacket;
    if (checksum.pseudoHeaderChecksum(src_ip, dst_ip, 6, buf) != 0) {
        return error.BadChecksum;
    }
    return parseBody(buf);
}

/// Parse a TCP segment over IPv6, verifying the IPv6 pseudo-header checksum.
pub fn parseV6(src_ip: [16]u8, dst_ip: [16]u8, buf: []const u8) types.Error!Segment {
    if (buf.len < types.tcp_header_min_len) return error.MalformedPacket;
    if (checksum.pseudoHeaderChecksumV6(src_ip, dst_ip, 6, buf) != 0) {
        return error.BadChecksum;
    }
    return parseBody(buf);
}

fn writeHeader(out: []u8, header: Header, hdr_len: usize) types.Error!void {
    std.mem.writeInt(u16, out[0..2], header.src_port, .big);
    std.mem.writeInt(u16, out[2..4], header.dst_port, .big);
    std.mem.writeInt(u32, out[4..8], header.seq_num, .big);
    std.mem.writeInt(u32, out[8..12], header.ack_num, .big);
    out[12] = @as(u8, @intCast(hdr_len / 4)) << 4;
    out[13] = header.flags & 0x3f;
    std.mem.writeInt(u16, out[14..16], header.window, .big);
    out[16] = 0;
    out[17] = 0;
    std.mem.writeInt(u16, out[18..20], header.urgent_ptr, .big);

    const opt_len = try opts.encode(out[types.tcp_header_min_len..hdr_len], header.toOptions());
    std.debug.assert(types.tcp_header_min_len + opt_len == hdr_len);
}

fn encodeBody(out: []u8, header: Header, payload: []const u8, max_total: usize) types.Error!usize {
    const hdr_len = header.headerLenBytes();
    const total = hdr_len + payload.len;
    if (total > max_total) return error.MessageTooLarge;
    if (out.len < total) return error.BufferTooSmall;

    try writeHeader(out, header, hdr_len);
    @memcpy(out[hdr_len..total], payload);
    return total;
}

/// Encode a TCP header (+ options) in-place ahead of `payload_len` bytes that
/// the caller has already written to `out[header.headerLenBytes()..]`.
pub fn encodeInPlace(
    out: []u8,
    src_ip: types.Ipv4Addr,
    dst_ip: types.Ipv4Addr,
    header: Header,
    payload_len: usize,
) types.Error!usize {
    const hdr_len = header.headerLenBytes();
    const total = hdr_len + payload_len;
    if (total > types.ethernet_mtu - types.ipv4_header_min_len) return error.MessageTooLarge;
    if (out.len < total) return error.BufferTooSmall;

    try writeHeader(out, header, hdr_len);
    const csum = checksum.pseudoHeaderChecksum(src_ip, dst_ip, 6, out[0..total]);
    std.mem.writeInt(u16, out[16..18], csum, .big);
    return total;
}

/// Encode a TCP header (+ options) and payload with IPv4 pseudo-header checksum.
pub fn encode(
    out: []u8,
    src_ip: types.Ipv4Addr,
    dst_ip: types.Ipv4Addr,
    header: Header,
    payload: []const u8,
) types.Error!usize {
    const total = try encodeBody(out, header, payload, types.ethernet_mtu - types.ipv4_header_min_len);
    const csum = checksum.pseudoHeaderChecksum(src_ip, dst_ip, 6, out[0..total]);
    std.mem.writeInt(u16, out[16..18], csum, .big);
    return total;
}

/// Encode a TCP header (+ options) and payload with IPv6 pseudo-header checksum.
pub fn encodeV6(
    out: []u8,
    src_ip: [16]u8,
    dst_ip: [16]u8,
    header: Header,
    payload: []const u8,
) types.Error!usize {
    const total = try encodeBody(out, header, payload, types.ethernet_mtu - 40);
    const csum = checksum.pseudoHeaderChecksumV6(src_ip, dst_ip, 6, out[0..total]);
    std.mem.writeInt(u16, out[16..18], csum, .big);
    return total;
}
