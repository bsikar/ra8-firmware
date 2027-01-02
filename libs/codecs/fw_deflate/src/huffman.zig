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

const len_code_lut: [259]u8 = blk: {
    @setEvalBranchQuota(10_000);
    var tbl: [259]u8 = @splat(0);
    for (3..258) |length| {
        var idx: u8 = 0;
        while (idx + 1 < 28 and length >= len_base[idx + 1]) : (idx += 1) {}
        tbl[length] = idx;
    }
    tbl[258] = 28;
    break :blk tbl;
};

/// Map a match length (3..258) to its RFC 1951 symbol (257..285) and extra bits in O(1).
pub inline fn encodeLength(length: u16) EncodedSymbol {
    std.debug.assert(length >= 3 and length <= 258);
    const idx: usize = len_code_lut[length];
    return .{
        .sym = @intCast(257 + idx),
        .extra_bits = len_extra[idx],
        .extra_val = length - len_base[idx],
    };
}

/// Map a match distance (1..32768) to its RFC 1951 symbol (0..29) and extra bits in O(1).
pub inline fn encodeDistance(distance: u16) EncodedSymbol {
    std.debug.assert(distance >= 1 and distance <= 32768);
    const d: u16 = distance - 1;
    const idx: usize = if (d < 4)
        d
    else blk: {
        const msb: u4 = @intCast(15 - @clz(d));
        const second_bit: usize = @intCast((d >> (msb - 1)) & 1);
        break :blk (@as(usize, msb) << 1) + second_bit;
    };
    return .{
        .sym = @intCast(idx),
        .extra_bits = dist_extra[idx],
        .extra_val = distance - dist_base[idx],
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

/// Precomputed canonical LSB-first fixed Huffman literal/length codes (MRAM).
pub const fixed_litlen_codes: [max_litlen_syms]u16 = blk: {
    @setEvalBranchQuota(20000);
    var codes: [max_litlen_syms]u16 = undefined;
    assignCanonicalCodes(max_code_bits, &fixed_litlen_lengths, &codes);
    break :blk codes;
};

/// Precomputed canonical LSB-first fixed Huffman distance codes (MRAM).
pub const fixed_dist_codes: [max_dist_syms]u16 = blk: {
    @setEvalBranchQuota(5000);
    var codes: [max_dist_syms]u16 = undefined;
    assignCanonicalCodes(max_code_bits, &fixed_dist_lengths, &codes);
    break :blk codes;
};

/// Precomputed fixed Huffman literal/length decode table (MRAM).
pub const fixed_litlen_table: LitLenTable = blk: {
    @setEvalBranchQuota(50000);
    var tbl: LitLenTable = .{};
    tbl.build(&fixed_litlen_lengths, false) catch unreachable;
    break :blk tbl;
};

/// Precomputed fixed Huffman distance decode table (MRAM).
pub const fixed_dist_table: DistTable = blk: {
    @setEvalBranchQuota(10000);
    var tbl: DistTable = .{};
    tbl.build(&fixed_dist_lengths, false) catch unreachable;
    break :blk tbl;
};

pub fn initFixedLitLenTable(table: *LitLenTable) void {
    table.* = fixed_litlen_table;
}

pub fn initFixedDistTable(table: *DistTable) void {
    table.* = fixed_dist_table;
}

/// Reusable scratch buffers for `buildCodeLengthsWithScratch` (8 * max_syms bytes).
pub fn BuildScratch(comptime max_syms: usize) type {
    return struct {
        active_sym: [max_syms]u16,
        active_freq: [max_syms]u32,
        int_node: [max_syms]u16,
    };
}

/// Generate length-limited canonical Huffman code lengths (1..max_bits) using
/// caller-provided scratch (Moffat-Katajainen in-place two-queue merge +
/// internal-node-only in-place depth calculation + exact Kraft-preserving split).
pub fn buildCodeLengthsWithScratch(
    freqs: []const u32,
    out_lengths: []u8,
    comptime max_bits: u5,
    active_sym: []u16,
    active_freq: []u32,
    int_node: []u16,
) void {
    std.debug.assert(freqs.len <= active_sym.len and freqs.len <= active_freq.len and freqs.len <= int_node.len);
    std.debug.assert(freqs.len <= 16384 and out_lengths.len >= freqs.len);
    @memset(out_lengths[0..freqs.len], 0);

    var n: usize = 0;
    var total_freq: u64 = 0;
    for (freqs, 0..) |f, sym| {
        if (f > 0) {
            active_sym[n] = @intCast(sym);
            active_freq[n] = f;
            total_freq += f;
            n += 1;
        }
    }

    if (n == 0) return;
    if (n == 1) {
        out_lengths[active_sym[0]] = 1;
        return;
    }

    // Scale down only if sum of caller-supplied u32 frequencies would overflow u32.
    if (total_freq > std.math.maxInt(u32)) {
        var shift: u5 = 0;
        var scaled_total: u64 = total_freq;
        while (scaled_total > std.math.maxInt(u32)) {
            shift += 1;
            scaled_total = 0;
            for (active_freq[0..n]) |f| {
                scaled_total += @max(@as(u32, 1), f >> shift);
            }
        }
        for (active_freq[0..n]) |*f| {
            f.* = @max(@as(u32, 1), f.* >> shift);
        }
    }

    for (1..n) |i| {
        const key_sym = active_sym[i];
        const key_freq = active_freq[i];
        var j = i;
        while (j > 0 and (active_freq[j - 1] > key_freq or
            (active_freq[j - 1] == key_freq and active_sym[j - 1] > key_sym)))
        {
            active_sym[j] = active_sym[j - 1];
            active_freq[j] = active_freq[j - 1];
            j -= 1;
        }
        active_sym[j] = key_sym;
        active_freq[j] = key_freq;
    }

    // In-place Moffat-Katajainen two-queue merge: after step w pops two nodes,
    // leaf_idx >= w + 2 > w, so active_freq[w] is strictly consumed and reused
    // for internal node w's combined weight. int_node[w] packs (leaf_children << 14)
    // in bits 14..15 and its parent internal-node index in bits 0..13.
    var leaf_idx: usize = 0;
    var int_read: usize = 0;
    var int_write: usize = 0;

    for (0..n - 1) |_| {
        var w_sum: u32 = 0;
        var lc: u16 = 0;
        for (0..2) |_| {
            const has_leaf = leaf_idx < n;
            const has_int = int_read < int_write;
            if (has_leaf and (!has_int or active_freq[leaf_idx] <= active_freq[int_read])) {
                w_sum += active_freq[leaf_idx];
                leaf_idx += 1;
                lc += 1;
            } else {
                w_sum += active_freq[int_read];
                int_node[int_read] |= @as(u16, @intCast(int_write));
                int_read += 1;
            }
        }
        active_freq[int_write] = w_sum;
        int_node[int_write] = lc << 14;
        int_write += 1;
    }

    // Reverse pass converts parent indices to depths in-place and tallies leaf depths.
    const root = int_write - 1;
    var bl_count: [max_bits + 1]u16 = @splat(0);
    var idx: usize = root + 1;
    while (idx > 0) {
        idx -= 1;
        const entry = int_node[idx];
        const lc: u16 = entry >> 14;
        const d: u16 = if (idx == root) 0 else int_node[entry & 0x3FFF] + 1;
        int_node[idx] = d;
        if (lc > 0) {
            const leaf_d: usize = @min(d + 1, @as(u16, max_bits));
            bl_count[leaf_d] += lc;
        }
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
            out_lengths[active_sym[sym_cursor]] = @intCast(b);
        }
    }
}

/// Generate length-limited canonical Huffman code lengths (1..max_bits)
/// using a two-queue Huffman tree and exact Kraft-preserving tree splitting.
pub fn buildCodeLengths(
    comptime max_syms: usize,
    freqs: []const u32,
    out_lengths: []u8,
    comptime max_bits: u5,
) void {
    var scratch: BuildScratch(max_syms) = undefined;
    buildCodeLengthsWithScratch(
        freqs,
        out_lengths,
        max_bits,
        &scratch.active_sym,
        &scratch.active_freq,
        &scratch.int_node,
    );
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

test "buildCodeLengths handles u32-overflowing sums and comptime fixed tables match runtime" {
    var rt_lit_codes: [max_litlen_syms]u16 = undefined;
    var rt_dist_codes: [max_dist_syms]u16 = undefined;
    assignCanonicalCodes(max_code_bits, &fixed_litlen_lengths, &rt_lit_codes);
    assignCanonicalCodes(max_code_bits, &fixed_dist_lengths, &rt_dist_codes);
    try std.testing.expectEqualSlices(u16, &rt_lit_codes, &fixed_litlen_codes);
    try std.testing.expectEqualSlices(u16, &rt_dist_codes, &fixed_dist_codes);

    var rt_lit_tbl: LitLenTable = .{};
    try rt_lit_tbl.build(&fixed_litlen_lengths, false);
    try std.testing.expectEqualSlices(u16, &rt_lit_tbl.fast, &fixed_litlen_table.fast);
    try std.testing.expectEqualSlices(u16, &rt_lit_tbl.symbols, &fixed_litlen_table.symbols);

    var rt_dist_tbl: DistTable = .{};
    try rt_dist_tbl.build(&fixed_dist_lengths, false);
    try std.testing.expectEqualSlices(u16, &rt_dist_tbl.fast, &fixed_dist_table.fast);

    // Sum exceeds std.math.maxInt(u32) -> scaling guard prevents u32 overflow.
    var huge_freqs: [max_active_litlen_syms]u32 = @splat(0);
    for (0..16) |i| {
        huge_freqs[i] = 0x4000_0000;
    }
    var lens: [max_active_litlen_syms]u8 = undefined;
    buildCodeLengths(max_active_litlen_syms, &huge_freqs, &lens, max_code_bits);
    for (0..16) |i| {
        try std.testing.expectEqual(@as(u8, 4), lens[i]);
    }

    // Degenerate 0, 1, 2, 3 active symbols.
    var small_freqs: [8]u32 = @splat(0);
    var small_lens: [8]u8 = undefined;
    buildCodeLengths(8, &small_freqs, &small_lens, max_code_bits);
    for (small_lens) |l| try std.testing.expectEqual(@as(u8, 0), l);

    small_freqs[3] = 5;
    buildCodeLengths(8, &small_freqs, &small_lens, max_code_bits);
    try std.testing.expectEqual(@as(u8, 1), small_lens[3]);

    small_freqs[7] = 5;
    buildCodeLengths(8, &small_freqs, &small_lens, max_code_bits);
    try std.testing.expectEqual(@as(u8, 1), small_lens[3]);
    try std.testing.expectEqual(@as(u8, 1), small_lens[7]);

    small_freqs[1] = 20;
    buildCodeLengths(8, &small_freqs, &small_lens, max_code_bits);
    try std.testing.expectEqual(@as(u8, 1), small_lens[1]);
    try std.testing.expectEqual(@as(u8, 2), small_lens[3]);
    try std.testing.expectEqual(@as(u8, 2), small_lens[7]);
}

test "encodeLength LUT and encodeDistance clz match reference tables exhaustively" {
    for (3..259) |l| {
        const length: u16 = @intCast(l);
        const got = encodeLength(length);
        var expect_idx: usize = 0;
        if (length == 258) {
            expect_idx = 28;
        } else {
            while (expect_idx + 1 < 28 and length >= len_base[expect_idx + 1]) : (expect_idx += 1) {}
        }
        try std.testing.expectEqual(@as(u16, @intCast(257 + expect_idx)), got.sym);
        try std.testing.expectEqual(len_extra[expect_idx], got.extra_bits);
        try std.testing.expectEqual(length - len_base[expect_idx], got.extra_val);
    }

    for (1..32769) |d| {
        const dist: u16 = @intCast(d);
        const got = encodeDistance(dist);
        var lo: usize = 0;
        var hi: usize = 29;
        while (lo < hi) {
            const mid = lo + (hi - lo + 1) / 2;
            if (dist_base[mid] <= dist) lo = mid else hi = mid - 1;
        }
        try std.testing.expectEqual(@as(u16, @intCast(lo)), got.sym);
        try std.testing.expectEqual(dist_extra[lo], got.extra_bits);
        try std.testing.expectEqual(dist - dist_base[lo], got.extra_val);
    }
}
