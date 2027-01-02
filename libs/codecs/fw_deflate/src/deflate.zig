//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zero-heap, bounded-memory RFC 1951 DEFLATE compressor (Deflater).
//! Implements LZ77 hash-chain matching over a full 32 KiB sliding history window
//! and optimal block selection across stored (BTYPE=00), fixed Huffman (BTYPE=01),
//! and dynamic Huffman (BTYPE=10) blocks.

const std = @import("std");
const bits = @import("bits.zig");
const huffman = @import("huffman.zig");

pub const window_size: usize = 32768;
pub const window_mask: usize = window_size - 1;
const window_buf_size: usize = 65536 + 512;
const max_match_len: usize = 258;
const min_match_len: usize = 3;
const hash_bits: usize = 12;
const hash_size: usize = 1 << hash_bits;
const hash_mask: usize = hash_size - 1;
const max_block_tokens: usize = 8192;
const max_block_raw: usize = 16384;

pub const DeflateError = error{
    OutputTooSmall,
    AlreadyFinished,
};

pub const Level = enum {
    /// Stored blocks only (no LZ77 search).
    store,
    /// Fast greedy matching with short hash chain.
    fast,
    /// Balanced lazy matching (default).
    default,
    /// Deeper hash-chain search with lazy matching.
    best,
};

pub const BlockMode = enum {
    /// Emit whichever of stored, fixed Huffman, or dynamic Huffman is smallest.
    auto,
    /// Force stored blocks (BTYPE=00).
    stored_only,
    /// Force fixed Huffman blocks (BTYPE=01).
    fixed_only,
    /// Force dynamic Huffman blocks (BTYPE=10).
    dynamic_only,
};

pub const Options = struct {
    level: Level = .default,
    block_mode: BlockMode = .auto,
};

const Token = struct {
    /// 0 for literal byte (in `lit_or_len`), 1..32768 for back-reference distance.
    dist: u16,
    /// Literal byte (0..255) when `dist == 0`, or match length (3..258) when `dist > 0`.
    lit_or_len: u16,
};

const Match = struct {
    len: u16 = 0,
    dist: u16 = 0,
};

const LevelParams = struct {
    max_probes: usize,
    good_len: usize,
    lazy: bool,
};

fn levelParams(level: Level) LevelParams {
    return switch (level) {
        .store => .{ .max_probes = 0, .good_len = 0, .lazy = false },
        .fast => .{ .max_probes = 8, .good_len = 32, .lazy = false },
        .default => .{ .max_probes = 32, .good_len = 128, .lazy = true },
        .best => .{ .max_probes = 128, .good_len = 258, .lazy = true },
    };
}

/// Bounded-memory RFC 1951 Deflater (~180 KiB footprint, zero heap allocation).
/// Supports both streaming (`update` + `finish`) and one-shot (`compress`) APIs.
pub const Deflater = struct {
    opts: Options = .{},
    window: [window_buf_size]u8 = undefined,
    win_pos: usize = 0,
    win_end: usize = 0,
    block_start: usize = 0,
    abs_base: u32 = 1,

    head: [hash_size]u32 = @splat(0),
    prev: [window_size]u16 = @splat(0),

    tokens: [max_block_tokens]Token = undefined,
    num_tokens: usize = 0,
    lit_freqs: [huffman.max_active_litlen_syms]u32 = @splat(0),
    dist_freqs: [huffman.max_active_dist_syms]u32 = @splat(0),

    // Scratch buffers owned by Deflater to keep flushBlock/buildDynamicPlan off RTOS stacks.
    dyn_plan: DynamicPlan = undefined,
    huff_scratch: huffman.BuildScratch(huffman.max_active_litlen_syms) = undefined,

    // Persistent bit accumulator across streaming update/finish calls.
    bit_buf: u64 = 0,
    bit_count: u7 = 0,
    finished: bool = false,

    /// Initialize or reset a caller-owned Deflater in place (avoids stack copies).
    pub fn initInPlace(self: *Deflater, opts: Options) void {
        self.opts = opts;
        self.win_pos = 0;
        self.win_end = 0;
        self.block_start = 0;
        self.abs_base = 1;
        @memset(&self.head, 0);
        @memset(&self.prev, 0);
        self.num_tokens = 0;
        @memset(&self.lit_freqs, 0);
        @memset(&self.dist_freqs, 0);
        self.bit_buf = 0;
        self.bit_count = 0;
        self.finished = false;
    }

    inline fn hash3(b0: u8, b1: u8, b2: u8) usize {
        const v: u32 = (@as(u32, b0) << 16) | (@as(u32, b1) << 8) | @as(u32, b2);
        return @intCast(((v *% 0x1E35_A7BD) >> (32 - hash_bits)) & hash_mask);
    }

    inline fn insertHash(self: *Deflater, pos: usize) void {
        if (pos + 2 >= self.win_end) return;
        const h = hash3(self.window[pos], self.window[pos + 1], self.window[pos + 2]);
        const cur_abs: u32 = self.abs_base + @as(u32, @intCast(pos));
        const old_abs = self.head[h];
        if (old_abs != 0 and cur_abs > old_abs) {
            const diff = cur_abs - old_abs;
            self.prev[cur_abs & window_mask] = if (diff <= window_size) @intCast(diff) else 0;
        } else {
            self.prev[cur_abs & window_mask] = 0;
        }
        self.head[h] = cur_abs;
    }

    fn findBestMatch(self: *const Deflater, pos: usize, max_probes: usize, good_len: usize) Match {
        const avail = self.win_end - pos;
        if (avail < min_match_len or max_probes == 0) return .{};
        const max_len = @min(avail, max_match_len);

        const h = hash3(self.window[pos], self.window[pos + 1], self.window[pos + 2]);
        const cur_abs: u32 = self.abs_base + @as(u32, @intCast(pos));
        var cand_abs = self.head[h];

        var best: Match = .{};
        var probes: usize = 0;
        while (cand_abs != 0 and cand_abs < cur_abs and probes < max_probes) : (probes += 1) {
            const dist = cur_abs - cand_abs;
            if (dist > window_size) break;
            if (cand_abs < self.abs_base) break;
            const cand_pos: usize = @intCast(cand_abs - self.abs_base);

            // Fast rejection on best_len byte and first 3 bytes.
            if (best.len < max_len and
                self.window[cand_pos + best.len] == self.window[pos + best.len] and
                self.window[cand_pos] == self.window[pos] and
                self.window[cand_pos + 1] == self.window[pos + 1] and
                self.window[cand_pos + 2] == self.window[pos + 2])
            {
                var mlen: usize = 3;
                while (mlen + 4 <= max_len) {
                    const a = std.mem.readInt(u32, self.window[cand_pos + mlen ..][0..4], .little);
                    const b = std.mem.readInt(u32, self.window[pos + mlen ..][0..4], .little);
                    const diff = a ^ b;
                    if (diff != 0) {
                        mlen += @as(usize, @ctz(diff)) >> 3;
                        break;
                    }
                    mlen += 4;
                } else {
                    while (mlen < max_len and self.window[cand_pos + mlen] == self.window[pos + mlen]) : (mlen += 1) {}
                }
                if (mlen > best.len) {
                    best = .{ .len = @intCast(mlen), .dist = @intCast(dist) };
                    if (mlen >= good_len or mlen == max_len) break;
                }
            }

            const delta = self.prev[cand_abs & window_mask];
            if (delta == 0 or delta >= cand_abs) break;
            cand_abs -= delta;
        }
        return best;
    }

    inline fn recordLiteral(self: *Deflater, b: u8) void {
        self.tokens[self.num_tokens] = .{ .dist = 0, .lit_or_len = b };
        self.num_tokens += 1;
        self.lit_freqs[b] += 1;
    }

    inline fn recordMatch(self: *Deflater, length: u16, dist: u16) void {
        self.tokens[self.num_tokens] = .{ .dist = dist, .lit_or_len = length };
        self.num_tokens += 1;
        const lenc = huffman.encodeLength(length);
        const distc = huffman.encodeDistance(dist);
        self.lit_freqs[lenc.sym] += 1;
        self.dist_freqs[distc.sym] += 1;
    }

    fn slideWindowIfNeeded(self: *Deflater) void {
        if (self.win_pos < 65536) return;
        std.debug.assert(self.block_start >= window_size);
        const keep = self.win_end - window_size;
        std.mem.copyForwards(u8, self.window[0..keep], self.window[window_size..self.win_end]);
        self.win_pos -= window_size;
        self.win_end -= window_size;
        self.block_start -= window_size;
        self.abs_base += window_size;

        // Rebase absolute offsets well before u32 wraparound.
        if (self.abs_base >= 0x8000_0000) {
            const shift: u32 = 0x4000_0000;
            for (&self.head) |*h| {
                h.* = if (h.* > shift) h.* - shift else 0;
            }
            self.abs_base -= shift;
        }
    }

    fn isBlockReadyToFlush(self: *const Deflater) bool {
        return self.num_tokens >= max_block_tokens or
            (self.win_pos - self.block_start) >= max_block_raw or
            self.win_pos >= 65536;
    }

    /// Feed input bytes in streaming fashion; emits completed blocks into `dst`
    /// and returns the number of compressed bytes written to `dst`.
    /// Callers must ensure `dst` has headroom for blocks emitted during this call
    /// (typically at least `src.len + 64 + max_block_raw`).
    pub fn update(self: *Deflater, src: []const u8, dst: []u8) DeflateError!usize {
        if (self.finished) return error.AlreadyFinished;

        var bw = bits.BitWriter{
            .dst = dst,
            .pos = 0,
            .buf = self.bit_buf,
            .count = self.bit_count,
        };

        var in_pos: usize = 0;
        while (in_pos < src.len) {
            const space = window_buf_size - self.win_end;
            const take = @min(space, src.len - in_pos);
            @memcpy(self.window[self.win_end .. self.win_end + take], src[in_pos .. in_pos + take]);
            self.win_end += take;
            in_pos += take;

            try self.compressBuffered(&bw, false);
        }

        self.bit_buf = bw.buf;
        self.bit_count = bw.count;
        return bw.pos;
    }

    /// Flush all buffered input, emit the final RFC 1951 block (`bfinal=1`),
    /// and pad to a byte boundary. Returns bytes written to `dst`.
    pub fn finish(self: *Deflater, dst: []u8) DeflateError!usize {
        if (self.finished) return error.AlreadyFinished;

        var bw = bits.BitWriter{
            .dst = dst,
            .pos = 0,
            .buf = self.bit_buf,
            .count = self.bit_count,
        };

        try self.compressBuffered(&bw, true);
        try self.flushBlock(&bw, true);
        const written = try bw.finish();

        self.bit_buf = 0;
        self.bit_count = 0;
        self.finished = true;
        return written;
    }

    fn compressBuffered(self: *Deflater, bw: *bits.BitWriter, drain_all: bool) DeflateError!void {
        const min_lookahead: usize = if (drain_all) 1 else max_match_len + 1;

        if (self.opts.level == .store or self.opts.block_mode == .stored_only) {
            while (self.win_end - self.win_pos >= min_lookahead) {
                const max_step = max_block_raw - (self.win_pos - self.block_start);
                const avail = self.win_end - self.win_pos;
                const step = @min(max_step, avail);
                self.win_pos += step;
                if (self.win_pos - self.block_start >= max_block_raw or self.win_pos >= 65536) {
                    const more_follows = !drain_all or (self.win_pos < self.win_end);
                    if (more_follows) {
                        try self.flushBlock(bw, false);
                        self.slideWindowIfNeeded();
                    }
                }
            }
            return;
        }

        const params = levelParams(self.opts.level);
        while (self.win_end - self.win_pos >= min_lookahead) {
            const avail = self.win_end - self.win_pos;
            if (avail < min_match_len) {
                self.recordLiteral(self.window[self.win_pos]);
                self.win_pos += 1;
            } else {
                const m = self.findBestMatch(self.win_pos, params.max_probes, params.good_len);
                self.insertHash(self.win_pos);

                if (m.len >= min_match_len) {
                    // Lazy match evaluation: check if pos + 1 has a strictly better match.
                    var use_lazy = false;
                    if (params.lazy and m.len < params.good_len and self.win_pos + 1 + min_match_len <= self.win_end) {
                        const next_m = self.findBestMatch(self.win_pos + 1, params.max_probes / 2, params.good_len);
                        if (next_m.len > m.len + 1) {
                            use_lazy = true;
                        }
                    }

                    if (use_lazy) {
                        self.recordLiteral(self.window[self.win_pos]);
                        self.win_pos += 1;
                    } else {
                        self.recordMatch(m.len, m.dist);
                        var k: usize = 1;
                        while (k < m.len) : (k += 1) {
                            self.insertHash(self.win_pos + k);
                        }
                        self.win_pos += m.len;
                    }
                } else {
                    self.recordLiteral(self.window[self.win_pos]);
                    self.win_pos += 1;
                }
            }

            if (self.isBlockReadyToFlush()) {
                const more_follows = !drain_all or (self.win_pos < self.win_end);
                if (more_follows) {
                    try self.flushBlock(bw, false);
                    self.slideWindowIfNeeded();
                } else {
                    break;
                }
            }
        }
    }

    fn flushBlock(self: *Deflater, bw: *bits.BitWriter, bfinal: bool) DeflateError!void {
        const raw = self.window[self.block_start..self.win_pos];
        const final_bit: u32 = if (bfinal) 1 else 0;

        if (self.opts.level == .store or self.opts.block_mode == .stored_only) {
            try emitStoredBlock(bw, raw, final_bit);
            self.resetBlock();
            return;
        }

        // Ensure EOB symbol (256) is counted.
        self.lit_freqs[256] = 1;

        const stored_bits: usize = blk: {
            const after_hdr = (@as(usize, bw.bitOffsetInByte()) + 3) & 7;
            const pad = (8 - after_hdr) & 7;
            break :blk 3 + pad + 32 + raw.len * 8;
        };

        const fixed_bits = computeHuffmanCost(
            &self.lit_freqs,
            &self.dist_freqs,
            huffman.fixed_litlen_lengths[0..huffman.max_active_litlen_syms],
            huffman.fixed_dist_lengths[0..huffman.max_active_dist_syms],
        ) + 3;

        // Build candidate dynamic trees if mode allows dynamic.
        var dyn_bits: usize = std.math.maxInt(usize);
        if (self.opts.block_mode == .auto or self.opts.block_mode == .dynamic_only) {
            buildDynamicPlan(&self.lit_freqs, &self.dist_freqs, &self.dyn_plan, &self.huff_scratch);
            dyn_bits = self.dyn_plan.total_bits;
        }

        const chosen: enum { stored, fixed, dynamic } = switch (self.opts.block_mode) {
            .stored_only => .stored,
            .fixed_only => .fixed,
            .dynamic_only => .dynamic,
            .auto => blk: {
                if (raw.len <= 65535 and stored_bits <= fixed_bits and stored_bits <= dyn_bits) {
                    break :blk .stored;
                } else if (fixed_bits <= dyn_bits) {
                    break :blk .fixed;
                } else {
                    break :blk .dynamic;
                }
            },
        };

        switch (chosen) {
            .stored => try emitStoredBlock(bw, raw, final_bit),
            .fixed => {
                try bw.writeBits(final_bit | (1 << 1), 3);
                try self.emitTokens(
                    bw,
                    &huffman.fixed_litlen_codes,
                    &huffman.fixed_litlen_lengths,
                    &huffman.fixed_dist_codes,
                    &huffman.fixed_dist_lengths,
                );
            },
            .dynamic => {
                const dyn_plan = &self.dyn_plan;
                var lit_codes: [huffman.max_active_litlen_syms]u16 = undefined;
                var dist_codes: [huffman.max_active_dist_syms]u16 = undefined;
                var cl_codes: [huffman.max_cl_syms]u16 = undefined;
                huffman.assignCanonicalCodes(huffman.max_code_bits, &dyn_plan.lit_lens, &lit_codes);
                huffman.assignCanonicalCodes(huffman.max_code_bits, &dyn_plan.dist_lens, &dist_codes);
                huffman.assignCanonicalCodes(huffman.max_cl_bits, &dyn_plan.cl_lens, &cl_codes);

                try bw.writeBits(final_bit | (2 << 1), 3);
                try bw.writeBits(@intCast(dyn_plan.hlit - 257), 5);
                try bw.writeBits(@intCast(dyn_plan.hdist - 1), 5);
                try bw.writeBits(@intCast(dyn_plan.hclen - 4), 4);

                for (0..dyn_plan.hclen) |i| {
                    try bw.writeBits(dyn_plan.cl_lens[huffman.cl_order[i]], 3);
                }

                for (0..dyn_plan.rle_count) |i| {
                    const sym = dyn_plan.rle_syms[i];
                    try bw.writeBits(cl_codes[sym], @intCast(dyn_plan.cl_lens[sym]));
                    switch (sym) {
                        16 => try bw.writeBits(dyn_plan.rle_extra[i], 2),
                        17 => try bw.writeBits(dyn_plan.rle_extra[i], 3),
                        18 => try bw.writeBits(dyn_plan.rle_extra[i], 7),
                        else => {},
                    }
                }

                try self.emitTokens(bw, &lit_codes, &dyn_plan.lit_lens, &dist_codes, &dyn_plan.dist_lens);
            },
        }

        self.resetBlock();
    }

    fn emitTokens(
        self: *const Deflater,
        bw: *bits.BitWriter,
        lit_codes: []const u16,
        lit_lens: []const u8,
        dist_codes: []const u16,
        dist_lens: []const u8,
    ) DeflateError!void {
        for (self.tokens[0..self.num_tokens]) |tok| {
            if (tok.dist == 0) {
                const sym = tok.lit_or_len;
                try bw.writeBits(lit_codes[sym], @intCast(lit_lens[sym]));
            } else {
                const lenc = huffman.encodeLength(tok.lit_or_len);
                try bw.writeBits(lit_codes[lenc.sym], @intCast(lit_lens[lenc.sym]));
                if (lenc.extra_bits > 0) {
                    try bw.writeBits(lenc.extra_val, @as(u6, lenc.extra_bits));
                }
                const distc = huffman.encodeDistance(tok.dist);
                try bw.writeBits(dist_codes[distc.sym], @intCast(dist_lens[distc.sym]));
                if (distc.extra_bits > 0) {
                    try bw.writeBits(distc.extra_val, @as(u6, distc.extra_bits));
                }
            }
        }
        // Emit EOB symbol (256).
        try bw.writeBits(lit_codes[256], @intCast(lit_lens[256]));
    }

    fn resetBlock(self: *Deflater) void {
        self.block_start = self.win_pos;
        self.num_tokens = 0;
        @memset(&self.lit_freqs, 0);
        @memset(&self.dist_freqs, 0);
    }

    /// One-shot compress using this Deflater instance (re-initializes it first).
    pub fn compress(self: *Deflater, src: []const u8, dst: []u8, opts: Options) DeflateError!usize {
        self.initInPlace(opts);
        const n1 = try self.update(src, dst);
        const n2 = try self.finish(dst[n1..]);
        return n1 + n2;
    }
};

fn emitStoredBlock(bw: *bits.BitWriter, raw: []const u8, final_bit: u32) DeflateError!void {
    if (raw.len == 0) {
        try bw.writeBits(final_bit, 3);
        try bw.alignToByte();
        var hdr: [4]u8 = undefined;
        std.mem.writeInt(u16, hdr[0..2], 0, .little);
        std.mem.writeInt(u16, hdr[2..4], 0xFFFF, .little);
        try bw.writeBytesAligned(&hdr);
        return;
    }
    var off: usize = 0;
    while (off < raw.len) {
        const chunk_len: usize = @min(raw.len - off, 65535);
        const is_last = (off + chunk_len == raw.len);
        const bfinal: u32 = if (is_last) final_bit else 0;
        try bw.writeBits(bfinal, 3);
        try bw.alignToByte();
        const len16: u16 = @intCast(chunk_len);
        var hdr: [4]u8 = undefined;
        std.mem.writeInt(u16, hdr[0..2], len16, .little);
        std.mem.writeInt(u16, hdr[2..4], ~len16, .little);
        try bw.writeBytesAligned(&hdr);
        try bw.writeBytesAligned(raw[off .. off + chunk_len]);
        off += chunk_len;
    }
}

fn computeHuffmanCost(
    lit_freqs: []const u32,
    dist_freqs: []const u32,
    lit_lens: []const u8,
    dist_lens: []const u8,
) usize {
    var total: usize = 0;
    for (lit_freqs, 0..) |f, sym| {
        if (f == 0) continue;
        var sym_bits: usize = lit_lens[sym];
        if (sym >= 257 and sym <= 285) {
            sym_bits += huffman.len_extra[sym - 257];
        }
        total += @as(usize, f) * sym_bits;
    }
    for (dist_freqs, 0..) |f, sym| {
        if (f == 0) continue;
        total += @as(usize, f) * (@as(usize, dist_lens[sym]) + @as(usize, huffman.dist_extra[sym]));
    }
    return total;
}

const DynamicPlan = struct {
    lit_lens: [huffman.max_active_litlen_syms]u8,
    dist_lens: [huffman.max_active_dist_syms]u8,
    cl_lens: [huffman.max_cl_syms]u8,
    hlit: usize,
    hdist: usize,
    hclen: usize,
    rle_syms: [huffman.max_active_litlen_syms + huffman.max_active_dist_syms]u8,
    rle_extra: [huffman.max_active_litlen_syms + huffman.max_active_dist_syms]u8,
    rle_count: usize,
    total_bits: usize,
};

inline fn planLenAt(plan: *const DynamicPlan, idx: usize) u8 {
    return if (idx < plan.hlit) plan.lit_lens[idx] else plan.dist_lens[idx - plan.hlit];
}

fn buildDynamicPlan(
    lit_freqs: []const u32,
    dist_freqs: []const u32,
    plan: *DynamicPlan,
    scratch: *huffman.BuildScratch(huffman.max_active_litlen_syms),
) void {
    huffman.buildCodeLengthsWithScratch(
        lit_freqs,
        &plan.lit_lens,
        huffman.max_code_bits,
        &scratch.active_sym,
        &scratch.active_freq,
        &scratch.int_node,
    );
    huffman.buildCodeLengthsWithScratch(
        dist_freqs,
        &plan.dist_lens,
        huffman.max_code_bits,
        &scratch.active_sym,
        &scratch.active_freq,
        &scratch.int_node,
    );

    // Ensure at least one valid distance code for maximum decoder compatibility.
    var any_dist = false;
    for (plan.dist_lens) |l| {
        if (l != 0) {
            any_dist = true;
            break;
        }
    }
    if (!any_dist) plan.dist_lens[0] = 1;

    var hlit: usize = huffman.max_active_litlen_syms;
    while (hlit > 257 and plan.lit_lens[hlit - 1] == 0) : (hlit -= 1) {}
    var hdist: usize = huffman.max_active_dist_syms;
    while (hdist > 1 and plan.dist_lens[hdist - 1] == 0) : (hdist -= 1) {}
    plan.hlit = hlit;
    plan.hdist = hdist;

    // RLE-encode lit_lens[0..hlit] ++ dist_lens[0..hdist] directly without a stack copy.
    const total_lens = hlit + hdist;

    var cl_freqs: [huffman.max_cl_syms]u32 = @splat(0);
    var rle_count: usize = 0;
    var i: usize = 0;
    while (i < total_lens) {
        const val = planLenAt(plan, i);
        var run: usize = 1;
        while (i + run < total_lens and planLenAt(plan, i + run) == val) : (run += 1) {}
        i += run;

        if (val == 0) {
            while (run >= 11) {
                const take = @min(run, 138);
                plan.rle_syms[rle_count] = 18;
                plan.rle_extra[rle_count] = @intCast(take - 11);
                rle_count += 1;
                cl_freqs[18] += 1;
                run -= take;
            }
            if (run >= 3) {
                plan.rle_syms[rle_count] = 17;
                plan.rle_extra[rle_count] = @intCast(run - 3);
                rle_count += 1;
                cl_freqs[17] += 1;
                run = 0;
            }
            while (run > 0) : (run -= 1) {
                plan.rle_syms[rle_count] = 0;
                plan.rle_extra[rle_count] = 0;
                rle_count += 1;
                cl_freqs[0] += 1;
            }
        } else {
            plan.rle_syms[rle_count] = val;
            plan.rle_extra[rle_count] = 0;
            rle_count += 1;
            cl_freqs[val] += 1;
            run -= 1;

            while (run >= 3) {
                const take = @min(run, 6);
                plan.rle_syms[rle_count] = 16;
                plan.rle_extra[rle_count] = @intCast(take - 3);
                rle_count += 1;
                cl_freqs[16] += 1;
                run -= take;
            }
            while (run > 0) : (run -= 1) {
                plan.rle_syms[rle_count] = val;
                plan.rle_extra[rle_count] = 0;
                rle_count += 1;
                cl_freqs[val] += 1;
            }
        }
    }
    plan.rle_count = rle_count;

    huffman.buildCodeLengthsWithScratch(
        &cl_freqs,
        &plan.cl_lens,
        huffman.max_cl_bits,
        &scratch.active_sym,
        &scratch.active_freq,
        &scratch.int_node,
    );

    var hclen: usize = huffman.max_cl_syms;
    while (hclen > 4 and plan.cl_lens[huffman.cl_order[hclen - 1]] == 0) : (hclen -= 1) {}
    plan.hclen = hclen;

    var header_bits: usize = 3 + 5 + 5 + 4 + hclen * 3;
    for (0..rle_count) |idx| {
        const sym = plan.rle_syms[idx];
        header_bits += plan.cl_lens[sym];
        header_bits += switch (sym) {
            16 => 2,
            17 => 3,
            18 => 7,
            else => 0,
        };
    }

    plan.total_bits = header_bits + computeHuffmanCost(lit_freqs, dist_freqs, &plan.lit_lens, &plan.dist_lens);
}

/// Conservative upper bound on raw DEFLATE output size for `src_len` input bytes.
pub fn maxCompressedSize(src_len: usize) usize {
    const blocks = if (src_len == 0) 1 else (src_len + 65534) / 65535;
    return src_len + blocks * 5 + 16;
}

/// One-shot raw DEFLATE compression using a caller-owned `Deflater` (zero heap).
pub fn deflateSliceWith(deflater: *Deflater, src: []const u8, dst: []u8, opts: Options) DeflateError!usize {
    return deflater.compress(src, dst, opts);
}
