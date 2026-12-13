//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Clean-room freestanding LZMA range decoder and symbol state machine used by
//! LZMA2 chunks inside XZ blocks. Zero dynamic allocation; all probability
//! tables live in fixed-size arrays (~28.5 KiB total, lc + lp <= 4 per LZMA2).

const std = @import("std");

pub const Error = error{
    DataError,
};

pub const k_num_states: usize = 12;
pub const k_pos_states_max: usize = 16;
pub const k_num_len_to_pos_states: usize = 4;
pub const k_lit_coder_size: usize = 0x300;
pub const k_lit_coders_max: usize = 16; // LZMA2 requires lc + lp <= 4
pub const k_prob_init: u16 = 1024;
pub const k_bit_model_total: u32 = 2048;
pub const k_move_bits: u5 = 5;
pub const k_top_value: u32 = 1 << 24;

/// Maximum input bytes a single LZMA symbol can consume from the range coder.
pub const k_in_required: usize = 21;

/// Circular sliding-window dictionary over a caller-supplied byte slice.
pub const Dict = struct {
    buf: []u8 = &.{},
    /// Active dictionary size for the current block (<= buf.len, >= 4096).
    size: usize = 0,
    /// Next write offset in `buf[0..size]` (`0 <= pos <= size`).
    pos: usize = 0,
    /// Number of valid history bytes written since last reset (`0 <= full <= size`).
    full: usize = 0,
    /// Start of bytes in `buf[flush_pos..pos]` not yet copied to output.
    flush_pos: usize = 0,
    /// Monotonic byte count since last dict reset (for LZMA pos_state / lp_mask).
    total_pos: u64 = 0,

    pub fn bind(buf: []u8, active_size: usize) Dict {
        return .{
            .buf = buf,
            .size = active_size,
            .pos = 0,
            .full = 0,
            .flush_pos = 0,
            .total_pos = 0,
        };
    }

    pub fn reset(self: *Dict) void {
        self.pos = 0;
        self.full = 0;
        self.flush_pos = 0;
        self.total_pos = 0;
    }

    /// Retrieve byte at 0-based backward distance `dist` (`dist < self.full`).
    pub inline fn getByte(self: *const Dict, dist: u32) u8 {
        const d: usize = @intCast(dist);
        const idx = if (self.pos > d)
            self.pos - 1 - d
        else
            self.size + self.pos - 1 - d;
        return self.buf[idx];
    }

    pub inline fn putByte(self: *Dict, b: u8) void {
        self.buf[self.pos] = b;
        self.pos += 1;
        if (self.full < self.pos) self.full = self.pos;
        self.total_pos += 1;
    }

    /// Unflushed slice ready to be handed to BCJ / output.
    pub fn pendingSlice(self: *const Dict) []const u8 {
        return self.buf[self.flush_pos..self.pos];
    }

    /// Advance `flush_pos` after `n` bytes were copied out; wraps `pos` at `size`.
    pub fn advanceFlush(self: *Dict, n: usize) void {
        self.flush_pos += n;
        if (self.flush_pos == self.size and self.pos == self.size) {
            self.pos = 0;
            self.flush_pos = 0;
        }
    }

    pub fn hasPending(self: *const Dict) bool {
        return self.flush_pos < self.pos;
    }

    /// Contiguous writable space before ring end.
    pub fn contiguousSpace(self: *const Dict) usize {
        return self.size - self.pos;
    }
};

/// LZMA range decoder operating over a temporary input slice.
pub const RangeDecoder = struct {
    range: u32 = 0xFFFFFFFF,
    code: u32 = 0,

    pub fn initFromFive(bytes: *const [5]u8) Error!RangeDecoder {
        if (bytes[0] != 0) return error.DataError;
        return .{
            .range = 0xFFFFFFFF,
            .code = std.mem.readInt(u32, bytes[1..5], .big),
        };
    }

    pub inline fn isFinished(self: *const RangeDecoder) bool {
        return self.code == 0;
    }

    inline fn normalize(self: *RangeDecoder, src: []const u8, pos: *usize) Error!void {
        if (self.range < k_top_value) {
            if (pos.* >= src.len) return error.DataError;
            self.range <<= 8;
            self.code = (self.code << 8) | src[pos.*];
            pos.* += 1;
        }
    }

    pub inline fn decodeBit(self: *RangeDecoder, prob: *u16, src: []const u8, pos: *usize) Error!u1 {
        const bound = (self.range >> 11) * @as(u32, prob.*);
        if (self.code < bound) {
            self.range = bound;
            prob.* += @intCast((k_bit_model_total - prob.*) >> k_move_bits);
            try self.normalize(src, pos);
            return 0;
        } else {
            self.range -= bound;
            self.code -= bound;
            prob.* -= prob.* >> k_move_bits;
            try self.normalize(src, pos);
            return 1;
        }
    }

    pub fn decodeDirectBits(self: *RangeDecoder, count: u5, src: []const u8, pos: *usize) Error!u32 {
        var res: u32 = 0;
        var i: u5 = count;
        while (i > 0) : (i -= 1) {
            self.range >>= 1;
            if (self.code >= self.range) {
                self.code -= self.range;
                res = (res << 1) | 1;
            } else {
                res <<= 1;
            }
            try self.normalize(src, pos);
        }
        return res;
    }

    pub fn decodeBitTree(self: *RangeDecoder, probs: []u16, num_bits: u4, src: []const u8, pos: *usize) Error!u32 {
        var sym: u32 = 1;
        var i: u4 = 0;
        while (i < num_bits) : (i += 1) {
            sym = (sym << 1) | try self.decodeBit(&probs[sym], src, pos);
        }
        return sym - (@as(u32, 1) << num_bits);
    }

    pub fn decodeReverseBitTree(self: *RangeDecoder, probs: []u16, num_bits: u4, src: []const u8, pos: *usize) Error!u32 {
        var sym: u32 = 1;
        var res: u32 = 0;
        var i: u4 = 0;
        while (i < num_bits) : (i += 1) {
            const bit = try self.decodeBit(&probs[sym], src, pos);
            sym = (sym << 1) | bit;
            res |= @as(u32, bit) << @intCast(i);
        }
        return res;
    }
};

const LenDecoder = struct {
    choice: u16 = k_prob_init,
    choice2: u16 = k_prob_init,
    low: [k_pos_states_max][8]u16 = @splat(@splat(k_prob_init)),
    mid: [k_pos_states_max][8]u16 = @splat(@splat(k_prob_init)),
    high: [256]u16 = @splat(k_prob_init),

    fn reset(self: *LenDecoder) void {
        self.choice = k_prob_init;
        self.choice2 = k_prob_init;
        for (&self.low) |*row| @memset(row, k_prob_init);
        for (&self.mid) |*row| @memset(row, k_prob_init);
        @memset(&self.high, k_prob_init);
    }

    fn decode(self: *LenDecoder, rc: *RangeDecoder, pos_state: usize, src: []const u8, pos: *usize) Error!u32 {
        if (try rc.decodeBit(&self.choice, src, pos) == 0) {
            return 2 + try rc.decodeBitTree(&self.low[pos_state], 3, src, pos);
        }
        if (try rc.decodeBit(&self.choice2, src, pos) == 0) {
            return 10 + try rc.decodeBitTree(&self.mid[pos_state], 3, src, pos);
        }
        return 18 + try rc.decodeBitTree(&self.high, 8, src, pos);
    }
};

/// Full LZMA decoder state (all probability models + rep registers + pending match).
pub const Decoder = struct {
    lc: u4 = 3,
    lp: u4 = 0,
    pb: u4 = 2,
    pos_mask: u32 = 3,
    lp_mask: u32 = 0,

    state: u4 = 0,
    rep0: u32 = 0,
    rep1: u32 = 0,
    rep2: u32 = 0,
    rep3: u32 = 0,

    /// Remaining bytes of a match that was paused due to dictionary/output limit.
    pending_len: u32 = 0,

    rc: RangeDecoder = .{},

    is_match: [k_num_states][k_pos_states_max]u16 = undefined,
    is_rep: [k_num_states]u16 = undefined,
    is_rep0: [k_num_states]u16 = undefined,
    is_rep1: [k_num_states]u16 = undefined,
    is_rep2: [k_num_states]u16 = undefined,
    is_rep0_long: [k_num_states][k_pos_states_max]u16 = undefined,
    dist_slot: [k_num_len_to_pos_states][64]u16 = undefined,
    dist_special: [115]u16 = undefined, // 1-indexed: slots [1..114]
    dist_align: [16]u16 = undefined,
    match_len: LenDecoder = .{},
    rep_len: LenDecoder = .{},
    literal: [k_lit_coders_max][k_lit_coder_size]u16 = undefined,

    /// Parse and apply one LZMA2 properties byte (`lc + lp <= 4`, `pb <= 4`).
    pub fn setProps(self: *Decoder, prop_byte: u8) Error!void {
        if (prop_byte >= 9 * 5 * 5) return error.DataError;
        const lc: u4 = @intCast(prop_byte % 9);
        const rem: u8 = prop_byte / 9;
        const lp: u4 = @intCast(rem % 5);
        const pb: u4 = @intCast(rem / 5);
        if (@as(u8, lc) + @as(u8, lp) > 4) return error.DataError;

        self.lc = lc;
        self.lp = lp;
        self.pb = pb;
        self.pos_mask = (@as(u32, 1) << pb) - 1;
        self.lp_mask = (@as(u32, 1) << lp) - 1;
    }

    /// Reset all LZMA probabilities, state, and rep distances.
    pub fn resetState(self: *Decoder) void {
        self.state = 0;
        self.rep0 = 0;
        self.rep1 = 0;
        self.rep2 = 0;
        self.rep3 = 0;
        self.pending_len = 0;

        for (&self.is_match) |*row| @memset(row, k_prob_init);
        @memset(&self.is_rep, k_prob_init);
        @memset(&self.is_rep0, k_prob_init);
        @memset(&self.is_rep1, k_prob_init);
        @memset(&self.is_rep2, k_prob_init);
        for (&self.is_rep0_long) |*row| @memset(row, k_prob_init);
        for (&self.dist_slot) |*row| @memset(row, k_prob_init);
        @memset(&self.dist_special, k_prob_init);
        @memset(&self.dist_align, k_prob_init);
        self.match_len.reset();
        self.rep_len.reset();
        const lit_count: usize = @as(usize, 1) << @intCast(@as(u8, self.lc) + @as(u8, self.lp));
        for (self.literal[0..lit_count]) |*row| @memset(row, k_prob_init);
    }

    /// Copy any paused match bytes into `dict` up to `limit_pos`.
    pub fn flushPendingMatch(self: *Decoder, dict: *Dict, limit_pos: usize) Error!usize {
        if (self.pending_len == 0) return 0;
        if (self.rep0 >= dict.full) return error.DataError;
        var written: usize = 0;
        while (self.pending_len > 0 and dict.pos < limit_pos) {
            const b = dict.getByte(self.rep0);
            dict.putByte(b);
            self.pending_len -= 1;
            written += 1;
        }
        return written;
    }

    /// Decode LZMA symbols from `src` into `dict` until:
    /// - `dict.pos == limit_pos`, OR
    /// - `src_pos > safe_limit` (fewer than `k_in_required` bytes left before chunk end).
    /// `uncomp_rem` is decremented by exact bytes written to `dict`.
    pub fn decodeLoop(
        self: *Decoder,
        dict: *Dict,
        limit_pos: usize,
        uncomp_rem: *u32,
        src: []const u8,
        src_pos: *usize,
        safe_limit: usize,
    ) Error!void {
        if (self.pending_len > 0) {
            const w = try self.flushPendingMatch(dict, limit_pos);
            uncomp_rem.* -= @intCast(w);
        }

        while (dict.pos < limit_pos and src_pos.* <= safe_limit) {
            const pos_state: usize = @intCast(dict.total_pos & self.pos_mask);

            if (try self.rc.decodeBit(&self.is_match[self.state][pos_state], src, src_pos) == 0) {
                const b = try self.decodeLiteral(dict, src, src_pos);
                dict.putByte(b);
                uncomp_rem.* -= 1;
                if (self.state < 4) {
                    self.state = 0;
                } else if (self.state < 10) {
                    self.state -= 3;
                } else {
                    self.state -= 6;
                }
                continue;
            }

            var len: u32 = 0;
            if (try self.rc.decodeBit(&self.is_rep[self.state], src, src_pos) == 0) {
                self.rep3 = self.rep2;
                self.rep2 = self.rep1;
                self.rep1 = self.rep0;
                len = try self.match_len.decode(&self.rc, pos_state, src, src_pos);
                self.state = if (self.state < 7) 7 else 10;
                const dist = try self.decodeDistance(len, src, src_pos);
                if (dist >= dict.full) return error.DataError;
                self.rep0 = dist;
            } else {
                if (dict.full == 0) return error.DataError;
                if (try self.rc.decodeBit(&self.is_rep0[self.state], src, src_pos) == 0) {
                    if (try self.rc.decodeBit(&self.is_rep0_long[self.state][pos_state], src, src_pos) == 0) {
                        if (self.rep0 >= dict.full) return error.DataError;
                        self.state = if (self.state < 7) 9 else 11;
                        dict.putByte(dict.getByte(self.rep0));
                        uncomp_rem.* -= 1;
                        continue;
                    }
                } else {
                    const dist = blk: {
                        if (try self.rc.decodeBit(&self.is_rep1[self.state], src, src_pos) == 0) {
                            break :blk self.rep1;
                        }
                        if (try self.rc.decodeBit(&self.is_rep2[self.state], src, src_pos) == 0) {
                            const d = self.rep2;
                            self.rep2 = self.rep1;
                            break :blk d;
                        }
                        const d = self.rep3;
                        self.rep3 = self.rep2;
                        self.rep2 = self.rep1;
                        break :blk d;
                    };
                    self.rep1 = self.rep0;
                    self.rep0 = dist;
                }
                if (self.rep0 >= dict.full) return error.DataError;
                len = try self.rep_len.decode(&self.rc, pos_state, src, src_pos);
                self.state = if (self.state < 7) 8 else 11;
            }

            if (len > uncomp_rem.*) return error.DataError;

            self.pending_len = len;
            const w = try self.flushPendingMatch(dict, limit_pos);
            uncomp_rem.* -= @intCast(w);
        }
    }

    fn decodeLiteral(self: *Decoder, dict: *const Dict, src: []const u8, src_pos: *usize) Error!u8 {
        const prev: u32 = if (dict.full == 0) 0 else dict.getByte(0);
        const low_bits: usize = @intCast((dict.total_pos & self.lp_mask) << self.lc);
        const high_bits: usize = @intCast(prev >> @intCast(8 - @as(u8, self.lc)));
        const probs = &self.literal[low_bits + high_bits];

        var sym: u32 = 1;
        if (self.state >= 7) {
            if (self.rep0 >= dict.full) return error.DataError;
            var match_byte: u32 = dict.getByte(self.rep0);
            var offset: u32 = 0x100;
            while (sym < 0x100) {
                match_byte <<= 1;
                const match_bit = match_byte & offset;
                const bit = try self.rc.decodeBit(&probs[offset + match_bit + sym], src, src_pos);
                sym = (sym << 1) | bit;
                offset &= ~((@as(u32, bit) << 8) ^ match_bit);
            }
        } else {
            while (sym < 0x100) {
                sym = (sym << 1) | try self.rc.decodeBit(&probs[sym], src, src_pos);
            }
        }
        return @truncate(sym);
    }

    fn decodeDistance(self: *Decoder, len: u32, src: []const u8, src_pos: *usize) Error!u32 {
        const len_state: usize = @min(len - 2, k_num_len_to_pos_states - 1);
        const slot = try self.rc.decodeBitTree(&self.dist_slot[len_state], 6, src, src_pos);
        if (slot < 4) return slot;

        const limit_bits: u5 = @intCast((slot >> 1) - 1);
        var dist: u32 = (2 | (slot & 1)) << limit_bits;
        if (slot < 14) {
            const base: usize = @intCast(dist - slot);
            dist += try self.rc.decodeReverseBitTree(self.dist_special[base..], @intCast(limit_bits), src, src_pos);
        } else {
            dist += (try self.rc.decodeDirectBits(limit_bits - 4, src, src_pos)) << 4;
            dist += try self.rc.decodeReverseBitTree(&self.dist_align, 4, src, src_pos);
        }
        return dist;
    }
};
