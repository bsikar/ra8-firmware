//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zero-heap RFC 1950 (zlib) + RFC 1951 (DEFLATE) decompressor for PDF
//! `FlateDecode` streams (RA8FW-1762).

const std = @import("std");
const types = @import("types.zig");
const PdfError = types.PdfError;

const max_bits = 15;
const max_litlen_syms = 288;
const max_dist_syms = 32;

const BitReader = struct {
    data: []const u8,
    byte_pos: usize = 0,
    bit_buf: u64 = 0,
    bit_count: u6 = 0,

    fn ensure(self: *BitReader, n: u6) void {
        while (self.bit_count < n and self.byte_pos < self.data.len) {
            self.bit_buf |= @as(u64, self.data[self.byte_pos]) << self.bit_count;
            self.byte_pos += 1;
            self.bit_count += 8;
        }
    }

    fn readBits(self: *BitReader, n: u5) PdfError!u32 {
        if (n == 0) return 0;
        self.ensure(n);
        if (self.bit_count < n) return PdfError.CorruptStream;
        const mask: u64 = (@as(u64, 1) << n) - 1;
        const val: u32 = @intCast(self.bit_buf & mask);
        self.bit_buf >>= n;
        self.bit_count -= n;
        return val;
    }

    fn alignToByte(self: *BitReader) void {
        const drop: u6 = @intCast(self.bit_count & 7);
        self.bit_buf >>= drop;
        self.bit_count -= drop;
    }

    fn readAlignedByte(self: *BitReader) PdfError!u8 {
        if (self.bit_count >= 8) {
            const b: u8 = @intCast(self.bit_buf & 0xFF);
            self.bit_buf >>= 8;
            self.bit_count -= 8;
            return b;
        }
        if (self.byte_pos >= self.data.len) return PdfError.CorruptStream;
        const b = self.data[self.byte_pos];
        self.byte_pos += 1;
        return b;
    }
};

fn HuffTable(comptime max_syms: usize) type {
    return struct {
        const Self = @This();
        counts: [max_bits + 1]u16 = @splat(0),
        symbols: [max_syms]u16 = @splat(0),

        fn build(self: *Self, lengths: []const u8) PdfError!void {
            if (lengths.len > max_syms) return PdfError.CorruptStream;
            self.counts = @splat(0);
            for (lengths) |l| {
                if (l > max_bits) return PdfError.CorruptStream;
                self.counts[l] += 1;
            }
            if (self.counts[0] == lengths.len) return;

            var left: i32 = 1;
            for (1..max_bits + 1) |len| {
                left <<= 1;
                left -= self.counts[len];
                if (left < 0) return PdfError.CorruptStream;
            }

            var offsets: [max_bits + 1]u16 = @splat(0);
            var sum: u16 = 0;
            for (1..max_bits + 1) |len| {
                offsets[len] = sum;
                sum += self.counts[len];
            }

            for (lengths, 0..) |l, sym| {
                if (l != 0) {
                    self.symbols[offsets[l]] = @intCast(sym);
                    offsets[l] += 1;
                }
            }
        }

        fn decode(self: *const Self, br: *BitReader) PdfError!u16 {
            var code: i32 = 0;
            var first: i32 = 0;
            var index: usize = 0;
            for (1..max_bits + 1) |len| {
                const bit = try br.readBits(1);
                code |= @intCast(bit);
                const count: i32 = self.counts[len];
                if (code - count < first) {
                    return self.symbols[index + @as(usize, @intCast(code - first))];
                }
                index += @intCast(count);
                first += count;
                first <<= 1;
                code <<= 1;
            }
            return PdfError.CorruptStream;
        }
    };
}

const len_base = [29]u16{
    3,  4,  5,  6,  7,  8,  9,  10,  11,  13,  15,  17,  19,  23, 27, 31,
    35, 43, 51, 59, 67, 83, 99, 115, 131, 163, 195, 227, 258,
};
const len_extra = [29]u5{
    0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 2, 2,
    3, 3, 3, 3, 4, 4, 4, 4, 5, 5, 5, 5, 0,
};
const dist_base = [30]u16{
    1,    2,    3,    4,    5,    7,    9,    13,    17,    25,
    33,   49,   65,   97,   129,  193,  257,  385,   513,   769,
    1025, 1537, 2049, 3073, 4097, 6145, 8193, 12289, 16385, 24577,
};
const dist_extra = [30]u5{
    0, 0, 0,  0,  1,  1,  2,  2,  3,  3,
    4, 4, 5,  5,  6,  6,  7,  7,  8,  8,
    9, 9, 10, 10, 11, 11, 12, 12, 13, 13,
};
const clen_order = [19]u8{
    16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15,
};

pub fn adler32(data: []const u8) u32 {
    const mod: u32 = 65521;
    var s1: u32 = 1;
    var s2: u32 = 0;
    for (data) |b| {
        s1 = (s1 + b) % mod;
        s2 = (s2 + s1) % mod;
    }
    return (s2 << 16) | s1;
}

/// Decompresses an RFC 1950 zlib stream (or falls back to raw DEFLATE).
pub fn inflateZlib(src: []const u8, out: []u8) PdfError![]u8 {
    if (src.len >= 2) {
        const cmf = src[0];
        const flg = src[1];
        const cm = cmf & 0x0F;
        const cinfo = cmf >> 4;
        const check = (@as(u16, cmf) * 256 + flg) % 31;
        if (cm == 8 and cinfo <= 7 and check == 0) {
            var start: usize = 2;
            if ((flg & 0x20) != 0) {
                if (src.len < 6) return PdfError.CorruptStream;
                start = 6;
            }
            return inflateRaw(src[start..], out);
        }
    }
    return inflateRaw(src, out);
}

pub fn inflateRaw(src: []const u8, out: []u8) PdfError![]u8 {
    var br = BitReader{ .data = src };
    var out_pos: usize = 0;

    var lit_tbl: HuffTable(max_litlen_syms) = .{};
    var dist_tbl: HuffTable(max_dist_syms) = .{};

    var is_final: u32 = 0;
    while (is_final == 0) {
        is_final = try br.readBits(1);
        const btype = try br.readBits(2);
        switch (btype) {
            0 => try decodeStored(&br, out, &out_pos),
            1 => {
                try buildFixedTables(&lit_tbl, &dist_tbl);
                try decodeHuffmanBlock(&br, &lit_tbl, &dist_tbl, out, &out_pos);
            },
            2 => {
                try readDynamicTables(&br, &lit_tbl, &dist_tbl);
                try decodeHuffmanBlock(&br, &lit_tbl, &dist_tbl, out, &out_pos);
            },
            else => return PdfError.CorruptStream,
        }
    }
    return out[0..out_pos];
}

fn decodeStored(br: *BitReader, out: []u8, out_pos: *usize) PdfError!void {
    br.alignToByte();
    const lo = try br.readAlignedByte();
    const hi = try br.readAlignedByte();
    const nlo = try br.readAlignedByte();
    const nhi = try br.readAlignedByte();
    const len: u16 = @as(u16, lo) | (@as(u16, hi) << 8);
    const nlen: u16 = @as(u16, nlo) | (@as(u16, nhi) << 8);
    if (len != ~nlen) return PdfError.CorruptStream;
    if (out_pos.* + len > out.len) return PdfError.BufferTooSmall;
    var i: usize = 0;
    while (i < len) : (i += 1) {
        out[out_pos.*] = try br.readAlignedByte();
        out_pos.* += 1;
    }
}

fn buildFixedTables(
    lit_tbl: *HuffTable(max_litlen_syms),
    dist_tbl: *HuffTable(max_dist_syms),
) PdfError!void {
    var lit_lens: [288]u8 = undefined;
    for (0..144) |i| lit_lens[i] = 8;
    for (144..256) |i| lit_lens[i] = 9;
    for (256..280) |i| lit_lens[i] = 7;
    for (280..288) |i| lit_lens[i] = 8;
    try lit_tbl.build(&lit_lens);

    var dist_lens: [32]u8 = @splat(5);
    try dist_tbl.build(&dist_lens);
}

fn readDynamicTables(
    br: *BitReader,
    lit_tbl: *HuffTable(max_litlen_syms),
    dist_tbl: *HuffTable(max_dist_syms),
) PdfError!void {
    const hlit: usize = @as(usize, try br.readBits(5)) + 257;
    const hdist: usize = @as(usize, try br.readBits(5)) + 1;
    const hclen: usize = @as(usize, try br.readBits(4)) + 4;
    if (hlit > 286 or hdist > 30) return PdfError.CorruptStream;

    var clen_lens: [19]u8 = @splat(0);
    for (0..hclen) |i| {
        clen_lens[clen_order[i]] = @intCast(try br.readBits(3));
    }
    var clen_tbl: HuffTable(19) = .{};
    try clen_tbl.build(&clen_lens);

    var lengths: [max_litlen_syms + max_dist_syms]u8 = @splat(0);
    const total = hlit + hdist;
    var idx: usize = 0;
    while (idx < total) {
        const sym = try clen_tbl.decode(br);
        if (sym < 16) {
            lengths[idx] = @intCast(sym);
            idx += 1;
        } else if (sym == 16) {
            if (idx == 0) return PdfError.CorruptStream;
            const rep: usize = @as(usize, try br.readBits(2)) + 3;
            if (idx + rep > total) return PdfError.CorruptStream;
            const prev = lengths[idx - 1];
            @memset(lengths[idx .. idx + rep], prev);
            idx += rep;
        } else if (sym == 17) {
            const rep: usize = @as(usize, try br.readBits(3)) + 3;
            if (idx + rep > total) return PdfError.CorruptStream;
            @memset(lengths[idx .. idx + rep], 0);
            idx += rep;
        } else if (sym == 18) {
            const rep: usize = @as(usize, try br.readBits(7)) + 11;
            if (idx + rep > total) return PdfError.CorruptStream;
            @memset(lengths[idx .. idx + rep], 0);
            idx += rep;
        } else {
            return PdfError.CorruptStream;
        }
    }
    if (lengths[256] == 0) return PdfError.CorruptStream;
    try lit_tbl.build(lengths[0..hlit]);
    try dist_tbl.build(lengths[hlit .. hlit + hdist]);
}

fn decodeHuffmanBlock(
    br: *BitReader,
    lit_tbl: *const HuffTable(max_litlen_syms),
    dist_tbl: *const HuffTable(max_dist_syms),
    out: []u8,
    out_pos: *usize,
) PdfError!void {
    while (true) {
        const sym = try lit_tbl.decode(br);
        if (sym < 256) {
            if (out_pos.* >= out.len) return PdfError.BufferTooSmall;
            out[out_pos.*] = @intCast(sym);
            out_pos.* += 1;
        } else if (sym == 256) {
            return;
        } else {
            const len_idx = sym - 257;
            if (len_idx >= 29) return PdfError.CorruptStream;
            const extra_l = try br.readBits(len_extra[len_idx]);
            const match_len: usize = @as(usize, len_base[len_idx]) + extra_l;

            const dist_sym = try dist_tbl.decode(br);
            if (dist_sym >= 30) return PdfError.CorruptStream;
            const extra_d = try br.readBits(dist_extra[dist_sym]);
            const dist: usize = @as(usize, dist_base[dist_sym]) + extra_d;
            if (dist == 0 or dist > out_pos.*) return PdfError.CorruptStream;
            if (out_pos.* + match_len > out.len) return PdfError.BufferTooSmall;

            var k: usize = 0;
            while (k < match_len) : (k += 1) {
                out[out_pos.*] = out[out_pos.* - dist];
                out_pos.* += 1;
            }
        }
    }
}

/// Wraps raw data into a valid RFC 1950 zlib stream using stored DEFLATE blocks.
pub fn zlibCompressStored(src: []const u8, out: []u8) PdfError![]u8 {
    var w: usize = 0;
    if (out.len < 6) return PdfError.BufferTooSmall;
    out[w] = 0x78;
    out[w + 1] = 0x01;
    w += 2;

    var pos: usize = 0;
    while (true) {
        const chunk = @min(src.len - pos, 65535);
        const is_last: u8 = if (pos + chunk == src.len) 1 else 0;
        if (w + 5 + chunk + 4 > out.len) return PdfError.BufferTooSmall;
        out[w] = is_last;
        const len16: u16 = @intCast(chunk);
        const nlen16: u16 = ~len16;
        out[w + 1] = @truncate(len16);
        out[w + 2] = @truncate(len16 >> 8);
        out[w + 3] = @truncate(nlen16);
        out[w + 4] = @truncate(nlen16 >> 8);
        w += 5;
        @memcpy(out[w .. w + chunk], src[pos .. pos + chunk]);
        w += chunk;
        pos += chunk;
        if (is_last == 1) break;
    }

    const chk = adler32(src);
    std.mem.writeInt(u32, out[w..][0..4], chk, .big);
    w += 4;
    return out[0..w];
}

test "pdf flate roundtrips stored zlib stream and checks adler32" {
    const testing = std.testing;
    try testing.expectEqual(@as(u32, 0x11E6_0398), adler32("Wikipedia"));
    const payload = "RA8 PDF flate inline test payload";
    var compressed: [128]u8 = undefined;
    const z = try zlibCompressStored(payload, &compressed);
    var decoded: [128]u8 = undefined;
    const plain = try inflateZlib(z, &decoded);
    try testing.expectEqualStrings(payload, plain);
    try testing.expectError(PdfError.CorruptStream, inflateZlib(&[_]u8{ 0x78, 0x00 }, &decoded));
}
