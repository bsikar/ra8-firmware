//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! RFC 1951 canonical Huffman decoding tables and bounded length-limited
//! Huffman code-length generation (zero heap allocation, freestanding).

const std = @import("std");
const bits = @import("bits.zig");

pub const max_litlen_syms: usize = 288;
pub const max_active_litlen_syms: usize = 286;
pub const max_dist_syms: usize = 32;
pub const max_active_dist_syms: usize = 30;
pub const max_cl_syms: usize = 19;
pub const max_code_bits: u5 = 15;
pub const max_cl_bits: u5 = 7;

/// Base match lengths for literal/length symbols 257..285 (RFC 1951 section 3.2.5).
pub const len_base = [29]u16{
    3,  4,  5,  6,   7,   8,   9,   10,  11,  13,
    15, 17, 19, 23,  27,  31,  35,  43,  51,  59,
    67, 83, 99, 115, 131, 163, 195, 227, 258,
};

/// Extra bit counts for literal/length symbols 257..285.
pub const len_extra = [29]u5{
    0, 0, 0, 0, 0, 0, 0, 0, 1, 1,
    1, 1, 2, 2, 2, 2, 3, 3, 3, 3,
    4, 4, 4, 4, 5, 5, 5, 5, 0,
};

/// Base match distances for distance symbols 0..29 (RFC 1951 section 3.2.5).
pub const dist_base = [30]u16{
    1,    2,    3,    4,    5,    7,    9,    13,    17,    25,
    33,   49,   65,   97,   129,  193,  257,  385,   513,   769,
    1025, 1537, 2049, 3073, 4097, 6145, 8193, 12289, 16385, 24577,
};

/// Extra bit counts for distance symbols 0..29.
pub const dist_extra = [30]u5{
    0, 0, 0,  0,  1,  1,  2,  2,  3,  3,
    4, 4, 5,  5,  6,  6,  7,  7,  8,  8,
    9, 9, 10, 10, 11, 11, 12, 12, 13, 13,
};

/// Order of code-length alphabet symbols in dynamic Huffman block headers.
pub const cl_order = [19]u8{
    16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15,
};

/// Fixed Huffman literal/length bit lengths (RFC 1951 section 3.2.6).
pub const fixed_litlen_lengths: [max_litlen_syms]u8 = blk: {
    var lens: [max_litlen_syms]u8 = undefined;
    for (0..144) |i| lens[i] = 8;
    for (144..256) |i| lens[i] = 9;
    for (256..280) |i| lens[i] = 7;
    for (280..288) |i| lens[i] = 8;
    break :blk lens;
};

/// Fixed Huffman distance bit lengths (RFC 1951 section 3.2.6).
pub const fixed_dist_lengths: [max_dist_syms]u8 = @splat(5);

pub const EncodedSymbol = struct {
    sym: u16,
    extra_bits: u5,
    extra_val: u16,
};

/// Map a match length (3..258) to its RFC 1951 symbol (257..285) and extra bits.
pub fn encodeLength(length: u16) EncodedSymbol {
    std.debug.assert(length >= 3 and length <= 258);
    if (length == 258) {
        return .{ .sym = 285, .extra_bits = 0, .extra_val = 0 };
    }
    var idx: usize = 0;
    while (idx + 1 < 28 and length >= len_base[idx + 1]) : (idx += 1) {}
    return .{
        .sym = @intCast(257 + idx),
        .extra_bits = len_extra[idx],
        .extra_val = length - len_base[idx],
    };
}

/// Map a match distance (1..32768) to its RFC 1951 symbol (0..29) and extra bits.
pub fn encodeDistance(distance: u16) EncodedSymbol {
    std.debug.assert(distance >= 1 and distance <= 32768);
    var lo: usize = 0;
    var hi: usize = 29;
    while (lo < hi) {
        const mid = lo + (hi - lo + 1) / 2;
        if (dist_base[mid] <= distance) {
            lo = mid;
        } else {
            hi = mid - 1;
        }
    }
    return .{
        .sym = @intCast(lo),
        .extra_bits = dist_extra[lo],
        .extra_val = distance - dist_base[lo],
    };
}

pub const TableError = error{
    OversubscribedTree,
    IncompleteTree,
    InvalidCodeLength,
};

pub const Decoded = struct {
    sym: u16,
    bits: u5,
};

pub const DecodeResult = union(enum) {
    ok: Decoded,
    need_more_bits,
    invalid,
};

/// Bounded canonical Huffman decoder with an O(1) fast prefix table and exact
/// streaming slow path for longer codes.
pub fn DecodeTable(comptime max_syms: usize, comptime max_bits: u5, comptime fast_bits: u5) type {
    const fast_size: usize = @as(usize, 1) << fast_bits;
    const fast_mask: u32 = @as(u32, fast_size - 1);

    return struct {
        const Self = @This();

        counts: [max_bits + 1]u16 = @splat(0),
        symbols: [max_syms]u16 = @splat(0),
        fast: [fast_size]u16 = @splat(0),
        max_len: u5 = 0,
        empty: bool = true,

        /// Build a canonical Huffman table from symbol bit lengths.
        /// When `allow_empty` is true (distance table), an all-zero table is permitted.
        pub fn build(self: *Self, lengths: []const u8, allow_empty: bool) TableError!void {
            if (lengths.len > max_syms) return error.InvalidCodeLength;

            @memset(&self.counts, 0);
            @memset(&self.fast, 0);
            self.max_len = 0;
            self.empty = true;

            var num_used: usize = 0;
            for (lengths) |len| {
                if (len > max_bits) return error.InvalidCodeLength;
                if (len != 0) {
                    self.counts[len] += 1;
                    num_used += 1;
                    if (len > self.max_len) self.max_len = @intCast(len);
                }
            }

            if (num_used == 0) {
                if (allow_empty) return;
                return error.IncompleteTree;
            }

            // Validate Kraft inequality.
            var left: i32 = 1;
            var bit_len: usize = 1;
            while (bit_len <= max_bits) : (bit_len += 1) {
                left <<= 1;
                left -= @as(i32, self.counts[bit_len]);
                if (left < 0) return error.OversubscribedTree;
            }

            // RFC 1951 allows a degenerate 1-code tree of length 1 (Kraft sum = 1/2).
            if (left > 0) {
                if (!(num_used == 1 and self.counts[1] == 1)) {
                    return error.IncompleteTree;
                }
            }

            var offsets: [max_bits + 1]u16 = @splat(0);
            var next_code: [max_bits + 1]u16 = @splat(0);
            var acc_off: u16 = 0;
            var code: u32 = 0;
            bit_len = 1;
            while (bit_len <= max_bits) : (bit_len += 1) {
                offsets[bit_len] = acc_off;
                acc_off += self.counts[bit_len];
                code = (code + self.counts[bit_len - 1]) << 1;
                next_code[bit_len] = @intCast(code);
            }

            for (lengths, 0..) |len, sym| {
                if (len == 0) continue;
                const pos = offsets[len];
                offsets[len] = pos + 1;
                self.symbols[pos] = @intCast(sym);

                const c = next_code[len];
                next_code[len] = c + 1;

                if (len <= fast_bits) {
                    const rev: usize = bits.reverseBits(c, @intCast(len));
                    const step: usize = @as(usize, 1) << @intCast(len);
                    const packed_entry: u16 = (@as(u16, len) << 12) | @as(u16, @intCast(sym));
                    var slot = rev;
                    while (slot < fast_size) : (slot += step) {
                        self.fast[slot] = packed_entry;
                    }
                }
            }

            self.empty = false;
        }

        /// Decode one symbol from LSB-first `raw_bits` with `avail_bits` valid low bits
        /// (all bits above `avail_bits` must be 0). Does not mutate caller state.
        pub fn decodePeek(self: *const Self, raw_bits: u32, avail_bits: u7) DecodeResult {
            if (self.empty) return .invalid;
            if (avail_bits == 0) return .need_more_bits;

            const entry = self.fast[raw_bits & fast_mask];
            if (entry != 0) {
                const len: u5 = @intCast(entry >> 12);
                if (avail_bits >= len) {
                    return .{ .ok = .{
                        .sym = entry & 0x0FFF,
                        .bits = len,
                    } };
                }
                return .need_more_bits;
            }

            var code: u32 = 0;
            var first: u32 = 0;
            var index: usize = 0;
            var len: u5 = 1;
            while (len <= self.max_len) : (len += 1) {
                if (avail_bits < len) return .need_more_bits;
                const shift: u5 = len - 1;
                const bit: u32 = (raw_bits >> shift) & 1;
                code = (code << 1) | bit;
                const count: u32 = self.counts[len];
                if (code >= first and code - first < count) {
                    return .{ .ok = .{
                        .sym = self.symbols[index + @as(usize, @intCast(code - first))],
                        .bits = len,
                    } };
                }
                index += count;
                first = (first + count) << 1;
            }
            return .invalid;
        }
    };
}

pub const LitLenTable = DecodeTable(max_litlen_syms, max_code_bits, 9);
pub const DistTable = DecodeTable(max_dist_syms, max_code_bits, 7);
pub const CodeLenTable = DecodeTable(max_cl_syms, max_cl_bits, 7);

pub fn initFixedLitLenTable(table: *LitLenTable) void {
    table.build(&fixed_litlen_lengths, false) catch unreachable;
}

pub fn initFixedDistTable(table: *DistTable) void {
    table.build(&fixed_dist_lengths, false) catch unreachable;
}

const SymFreq = struct {
    sym: u16,
    freq: u32,
};

/// Generate length-limited canonical Huffman code lengths (1..max_bits)
/// using a two-queue Huffman tree and exact Kraft-preserving tree splitting.
pub fn buildCodeLengths(
    comptime max_syms: usize,
    freqs: []const u32,
    out_lengths: []u8,
    comptime max_bits: u5,
) void {
    std.debug.assert(freqs.len <= max_syms and out_lengths.len >= freqs.len);
    @memset(out_lengths[0..freqs.len], 0);

    var active: [max_syms]SymFreq = undefined;
    var n: usize = 0;
    for (freqs, 0..) |f, sym| {
        if (f > 0) {
            active[n] = .{ .sym = @intCast(sym), .freq = f };
            n += 1;
        }
    }

    if (n == 0) return;
    if (n == 1) {
        out_lengths[active[0].sym] = 1;
        return;
    }

    for (1..n) |i| {
        const key = active[i];
        var j = i;
        while (j > 0 and (active[j - 1].freq > key.freq or
            (active[j - 1].freq == key.freq and active[j - 1].sym > key.sym)))
        {
            active[j] = active[j - 1];
            j -= 1;
        }
        active[j] = key;
    }

    var weight: [2 * max_syms]u64 = undefined;
    var parent: [2 * max_syms]u16 = undefined;
    var depth: [2 * max_syms]u16 = undefined;

    for (0..n) |i| {
        weight[i] = active[i].freq;
        parent[i] = 0;
    }

    var leaf_idx: usize = 0;
    var int_read: usize = n;
    var int_write: usize = n;

    for (0..n - 1) |_| {
        var pair: [2]usize = undefined;
        for (0..2) |k| {
            const has_leaf = leaf_idx < n;
            const has_int = int_read < int_write;
            if (has_leaf and (!has_int or weight[leaf_idx] <= weight[int_read])) {
                pair[k] = leaf_idx;
                leaf_idx += 1;
            } else {
                pair[k] = int_read;
                int_read += 1;
            }
        }
        weight[int_write] = weight[pair[0]] + weight[pair[1]];
        parent[pair[0]] = @intCast(int_write);
        parent[pair[1]] = @intCast(int_write);
        parent[int_write] = 0;
        int_write += 1;
    }

    const root = int_write - 1;
    depth[root] = 0;
    var idx: usize = root;
    while (idx > 0) {
        idx -= 1;
        depth[idx] = depth[parent[idx]] + 1;
    }

    var bl_count: [max_bits + 1]u16 = @splat(0);
    for (0..n) |i| {
        const d: usize = @min(depth[i], @as(u16, max_bits));
        bl_count[d] += 1;
    }

    const max_kraft: u32 = @as(u32, 1) << max_bits;
    var kraft: u32 = 0;
    for (1..@as(usize, max_bits) + 1) |b| {
        const shift: u5 = @intCast(@as(usize, max_bits) - b);
        kraft += @as(u32, bl_count[b]) << shift;
    }

    while (kraft > max_kraft) {
        var b: usize = @as(usize, max_bits) - 1;
        while (b > 0 and bl_count[b] == 0) : (b -= 1) {}
        std.debug.assert(b > 0 and bl_count[max_bits] > 0);
        bl_count[b] -= 1;
        bl_count[b + 1] += 2;
        bl_count[max_bits] -= 1;
        kraft -= 1;
    }

    var sym_cursor: usize = n;
    for (1..@as(usize, max_bits) + 1) |b| {
        var rem = bl_count[b];
        while (rem > 0) : (rem -= 1) {
            sym_cursor -= 1;
            out_lengths[active[sym_cursor].sym] = @intCast(b);
        }
    }
}

/// Compute LSB-first bit-reversed canonical Huffman codes from bit lengths.
pub fn assignCanonicalCodes(
    comptime max_bits: u5,
    lengths: []const u8,
    out_codes: []u16,
) void {
    std.debug.assert(out_codes.len >= lengths.len);
    @memset(out_codes[0..lengths.len], 0);

    var bl_count: [max_bits + 1]u16 = @splat(0);
    for (lengths) |len| {
        if (len > 0) {
            std.debug.assert(len <= max_bits);
            bl_count[len] += 1;
        }
    }

    var next_code: [max_bits + 1]u16 = @splat(0);
    var code: u32 = 0;
    for (1..@as(usize, max_bits) + 1) |b| {
        code = (code + bl_count[b - 1]) << 1;
        next_code[b] = @intCast(code);
    }

    for (lengths, 0..) |len, sym| {
        if (len == 0) continue;
        const c = next_code[len];
        next_code[len] = c + 1;
        out_codes[sym] = bits.reverseBits(c, @intCast(len));
    }
}
