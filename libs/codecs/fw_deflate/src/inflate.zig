//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zero-heap, bounded-memory RFC 1951 DEFLATE streaming decompressor (Inflater).
//! Uses a 32 KiB sliding ring window and ~2.5 KiB of canonical Huffman tables.
//! Supports stored (BTYPE=00), fixed Huffman (BTYPE=01), and dynamic Huffman
//! (BTYPE=10) blocks with arbitrary chunked input and output slicing.

const std = @import("std");
const bits = @import("bits.zig");
const huffman = @import("huffman.zig");

pub const window_size: usize = 32768;
pub const window_mask: usize = window_size - 1;

pub const InflateError = error{
    InvalidBlockType,
    StoredLengthMismatch,
    InvalidDynamicHeader,
    OversubscribedTree,
    IncompleteTree,
    InvalidCodeLength,
    MissingEndOfBlock,
    InvalidSymbol,
    InvalidDistance,
    UnexpectedEof,
    OutputTooSmall,
};

pub const Status = enum {
    need_input,
    need_output,
    done,
};

pub const StepResult = struct {
    consumed: usize,
    written: usize,
    status: Status,
};

pub const SliceResult = struct {
    consumed: usize,
    written: usize,
};

const State = enum {
    block_header,
    stored_header,
    stored_copy,
    dynamic_header,
    dynamic_cl_lengths,
    dynamic_lengths,
    dynamic_rle_extra,
    decode_symbol,
    emit_literal,
    decode_len_extra,
    decode_dist,
    decode_dist_extra,
    copy_match,
    done,
};

/// Bounded-memory streaming RFC 1951 Inflater (~35 KiB total footprint, zero heap).
pub const Inflater = struct {
    br: bits.BitReader = .{},
    state: State = .block_header,
    bfinal: bool = false,

    stored_hdr_buf: [4]u8 = @splat(0),
    stored_hdr_pos: u8 = 0,
    stored_remaining: u16 = 0,

    hlit: u16 = 0,
    hdist: u16 = 0,
    hclen: u8 = 0,
    dyn_idx: u16 = 0,
    rle_sym: u8 = 0,
    cl_lengths: [huffman.max_cl_syms]u8 = @splat(0),
    code_lengths: [huffman.max_litlen_syms + huffman.max_dist_syms]u8 = @splat(0),

    cl_table: huffman.CodeLenTable = .{},
    lit_table: huffman.LitLenTable = .{},
    dist_table: huffman.DistTable = .{},

    pending_literal: u8 = 0,
    len_code_idx: u8 = 0,
    match_len: u16 = 0,
    dist_code_idx: u8 = 0,
    match_dist: u16 = 0,

    window_pos: usize = 0,
    window_filled: usize = 0,
    window: [window_size]u8 = undefined,

    /// Reset all state in place without copying the 32 KiB window on the stack.
    pub fn initInPlace(self: *Inflater) void {
        self.br.reset();
        self.state = .block_header;
        self.bfinal = false;
        self.stored_hdr_pos = 0;
        self.stored_remaining = 0;
        self.hlit = 0;
        self.hdist = 0;
        self.hclen = 0;
        self.dyn_idx = 0;
        self.rle_sym = 0;
        self.pending_literal = 0;
        self.len_code_idx = 0;
        self.match_len = 0;
        self.dist_code_idx = 0;
        self.match_dist = 0;
        self.window_pos = 0;
        self.window_filled = 0;
    }

    /// Return a freshly initialized Inflater value (prefer `initInPlace` on constrained stacks).
    pub fn init() Inflater {
        var inf: Inflater = undefined;
        inf.initInPlace();
        return inf;
    }

    inline fn pushWindowByte(self: *Inflater, b: u8) void {
        self.window[self.window_pos] = b;
        self.window_pos = (self.window_pos + 1) & window_mask;
        if (self.window_filled < window_size) {
            self.window_filled += 1;
        }
    }

    fn pushWindowSlice(self: *Inflater, src: []const u8) void {
        if (src.len == 0) return;
        if (src.len >= window_size) {
            @memcpy(&self.window, src[src.len - window_size ..]);
            self.window_pos = 0;
            self.window_filled = window_size;
            return;
        }
        const first = @min(src.len, window_size - self.window_pos);
        @memcpy(self.window[self.window_pos .. self.window_pos + first], src[0..first]);
        const rest = src.len - first;
        if (rest > 0) {
            @memcpy(self.window[0..rest], src[first..]);
        }
        self.window_pos = (self.window_pos + src.len) & window_mask;
        self.window_filled = @min(window_size, self.window_filled + src.len);
    }

    fn fillWindowByte(self: *Inflater, b: u8, count: usize) void {
        if (count == 0) return;
        if (count >= window_size) {
            @memset(&self.window, b);
            self.window_pos = 0;
            self.window_filled = window_size;
            return;
        }
        const first = @min(count, window_size - self.window_pos);
        @memset(self.window[self.window_pos .. self.window_pos + first], b);
        const rest = count - first;
        if (rest > 0) {
            @memset(self.window[0..rest], b);
        }
        self.window_pos = (self.window_pos + count) & window_mask;
        self.window_filled = @min(window_size, self.window_filled + count);
    }

    /// Advance decompression using `src` input bytes and `dst` output buffer.
    pub fn step(self: *Inflater, src: []const u8, dst: []u8) InflateError!StepResult {
        var in_pos: usize = 0;
        var out_pos: usize = 0;

        while (true) {
            switch (self.state) {
                .block_header => {
                    const hdr = self.br.readBits(src, &in_pos, 3) orelse {
                        return .{ .consumed = in_pos, .written = out_pos, .status = .need_input };
                    };
                    self.bfinal = (hdr & 1) != 0;
                    const btype: u2 = @intCast((hdr >> 1) & 3);
                    switch (btype) {
                        0 => {
                            self.br.alignToByte();
                            self.stored_hdr_pos = 0;
                            self.state = .stored_header;
                        },
                        1 => {
                            huffman.initFixedLitLenTable(&self.lit_table);
                            huffman.initFixedDistTable(&self.dist_table);
                            self.state = .decode_symbol;
                        },
                        2 => {
                            self.state = .dynamic_header;
                        },
                        3 => return error.InvalidBlockType,
                    }
                },

                .stored_header => {
                    const need = 4 - @as(usize, self.stored_hdr_pos);
                    const got = self.br.readAlignedBytes(
                        src,
                        &in_pos,
                        self.stored_hdr_buf[self.stored_hdr_pos..4],
                    );
                    self.stored_hdr_pos += @intCast(got);
                    if (got < need) {
                        return .{ .consumed = in_pos, .written = out_pos, .status = .need_input };
                    }
                    const len = std.mem.readInt(u16, self.stored_hdr_buf[0..2], .little);
                    const nlen = std.mem.readInt(u16, self.stored_hdr_buf[2..4], .little);
                    if ((len ^ nlen) != 0xFFFF) return error.StoredLengthMismatch;
                    self.stored_remaining = len;
                    if (len == 0) {
                        self.state = if (self.bfinal) .done else .block_header;
                    } else {
                        self.state = .stored_copy;
                    }
                },

                .stored_copy => {
                    if (self.stored_remaining == 0) {
                        self.state = if (self.bfinal) .done else .block_header;
                        continue;
                    }
                    if (out_pos == dst.len) {
                        {
                            self.br.returnWholeBytes(&in_pos);
                            return .{ .consumed = in_pos, .written = out_pos, .status = .need_output };
                        }
                    }
                    const want = @min(@as(usize, self.stored_remaining), dst.len - out_pos);
                    const got = self.br.readAlignedBytes(src, &in_pos, dst[out_pos .. out_pos + want]);
                    if (got == 0) {
                        return .{ .consumed = in_pos, .written = out_pos, .status = .need_input };
                    }
                    self.pushWindowSlice(dst[out_pos .. out_pos + got]);
                    out_pos += got;
                    self.stored_remaining -= @intCast(got);
                    if (self.stored_remaining == 0) {
                        self.state = if (self.bfinal) .done else .block_header;
                    }
                },

                .dynamic_header => {
                    const hdr = self.br.readBits(src, &in_pos, 14) orelse {
                        return .{ .consumed = in_pos, .written = out_pos, .status = .need_input };
                    };
                    const hlit: u16 = @intCast((hdr & 0x1F) + 257);
                    const hdist: u16 = @intCast(((hdr >> 5) & 0x1F) + 1);
                    const hclen: u8 = @intCast(((hdr >> 10) & 0x0F) + 4);
                    if (hlit > huffman.max_active_litlen_syms or hdist > huffman.max_active_dist_syms) {
                        return error.InvalidDynamicHeader;
                    }
                    self.hlit = hlit;
                    self.hdist = hdist;
                    self.hclen = hclen;
                    self.dyn_idx = 0;
                    @memset(&self.cl_lengths, 0);
                    self.state = .dynamic_cl_lengths;
                },

                .dynamic_cl_lengths => {
                    while (self.dyn_idx < self.hclen) {
                        const v = self.br.readBits(src, &in_pos, 3) orelse {
                            return .{ .consumed = in_pos, .written = out_pos, .status = .need_input };
                        };
                        self.cl_lengths[huffman.cl_order[self.dyn_idx]] = @intCast(v);
                        self.dyn_idx += 1;
                    }
                    try self.cl_table.build(&self.cl_lengths, false);
                    self.dyn_idx = 0;
                    self.state = .dynamic_lengths;
                },

                .dynamic_lengths => {
                    const total = self.hlit + self.hdist;
                    while (self.dyn_idx < total) {
                        self.br.fill(src, &in_pos);
                        switch (self.cl_table.decodePeek(@truncate(self.br.buf), self.br.count)) {
                            .need_more_bits => {
                                return .{ .consumed = in_pos, .written = out_pos, .status = .need_input };
                            },
                            .invalid => return error.InvalidSymbol,
                            .ok => |dec| {
                                self.br.consumeBits(@as(u6, dec.bits));
                                if (dec.sym < 16) {
                                    self.code_lengths[self.dyn_idx] = @intCast(dec.sym);
                                    self.dyn_idx += 1;
                                } else {
                                    if (dec.sym == 16 and self.dyn_idx == 0) {
                                        return error.InvalidDynamicHeader;
                                    }
                                    self.rle_sym = @intCast(dec.sym);
                                    self.state = .dynamic_rle_extra;
                                    break;
                                }
                            },
                        }
                    }
                    if (self.state == .dynamic_rle_extra) continue;

                    if (self.code_lengths[256] == 0) return error.MissingEndOfBlock;

                    try self.lit_table.build(self.code_lengths[0..self.hlit], false);
                    try self.dist_table.build(self.code_lengths[self.hlit..total], true);
                    self.state = .decode_symbol;
                },

                .dynamic_rle_extra => {
                    const extra_bits: u5 = switch (self.rle_sym) {
                        16 => 2,
                        17 => 3,
                        18 => 7,
                        else => return error.InvalidDynamicHeader,
                    };
                    const extra = self.br.readBits(src, &in_pos, extra_bits) orelse {
                        return .{ .consumed = in_pos, .written = out_pos, .status = .need_input };
                    };
                    const repeat: u16 = switch (self.rle_sym) {
                        16 => @intCast(3 + extra),
                        17 => @intCast(3 + extra),
                        18 => @intCast(11 + extra),
                        else => unreachable,
                    };
                    const fill_val: u8 = if (self.rle_sym == 16) self.code_lengths[self.dyn_idx - 1] else 0;
                    const total = self.hlit + self.hdist;
                    if (self.dyn_idx + repeat > total) return error.InvalidDynamicHeader;
                    @memset(self.code_lengths[self.dyn_idx .. self.dyn_idx + repeat], fill_val);
                    self.dyn_idx += repeat;
                    self.state = .dynamic_lengths;
                },

                .decode_symbol => {
                    self.br.fill(src, &in_pos);
                    switch (self.lit_table.decodePeek(@truncate(self.br.buf), self.br.count)) {
                        .need_more_bits => {
                            return .{ .consumed = in_pos, .written = out_pos, .status = .need_input };
                        },
                        .invalid => return error.InvalidSymbol,
                        .ok => |dec| {
                            self.br.consumeBits(@as(u6, dec.bits));
                            if (dec.sym < 256) {
                                const b: u8 = @intCast(dec.sym);
                                if (out_pos < dst.len) {
                                    dst[out_pos] = b;
                                    out_pos += 1;
                                    self.pushWindowByte(b);
                                } else {
                                    self.pending_literal = b;
                                    self.state = .emit_literal;
                                    {
                                        self.br.returnWholeBytes(&in_pos);
                                        return .{ .consumed = in_pos, .written = out_pos, .status = .need_output };
                                    }
                                }
                            } else if (dec.sym == 256) {
                                self.state = if (self.bfinal) .done else .block_header;
                            } else if (dec.sym <= 285) {
                                self.len_code_idx = @intCast(dec.sym - 257);
                                self.state = .decode_len_extra;
                            } else {
                                return error.InvalidSymbol;
                            }
                        },
                    }
                },

                .emit_literal => {
                    if (out_pos == dst.len) {
                        {
                            self.br.returnWholeBytes(&in_pos);
                            return .{ .consumed = in_pos, .written = out_pos, .status = .need_output };
                        }
                    }
                    dst[out_pos] = self.pending_literal;
                    out_pos += 1;
                    self.pushWindowByte(self.pending_literal);
                    self.state = .decode_symbol;
                },

                .decode_len_extra => {
                    const extra_bits = huffman.len_extra[self.len_code_idx];
                    const extra = self.br.readBits(src, &in_pos, extra_bits) orelse {
                        return .{ .consumed = in_pos, .written = out_pos, .status = .need_input };
                    };
                    self.match_len = huffman.len_base[self.len_code_idx] + @as(u16, @intCast(extra));
                    self.state = .decode_dist;
                },

                .decode_dist => {
                    self.br.fill(src, &in_pos);
                    switch (self.dist_table.decodePeek(@truncate(self.br.buf), self.br.count)) {
                        .need_more_bits => {
                            return .{ .consumed = in_pos, .written = out_pos, .status = .need_input };
                        },
                        .invalid => return error.InvalidDistance,
                        .ok => |dec| {
                            self.br.consumeBits(@as(u6, dec.bits));
                            if (dec.sym >= huffman.max_active_dist_syms) {
                                return error.InvalidDistance;
                            }
                            self.dist_code_idx = @intCast(dec.sym);
                            self.state = .decode_dist_extra;
                        },
                    }
                },

                .decode_dist_extra => {
                    const extra_bits = huffman.dist_extra[self.dist_code_idx];
                    const extra = self.br.readBits(src, &in_pos, extra_bits) orelse {
                        return .{ .consumed = in_pos, .written = out_pos, .status = .need_input };
                    };
                    const dist: u16 = huffman.dist_base[self.dist_code_idx] + @as(u16, @intCast(extra));
                    if (dist == 0 or dist > self.window_filled) {
                        return error.InvalidDistance;
                    }
                    self.match_dist = dist;
                    self.state = .copy_match;
                },

                .copy_match => {
                    if (self.match_len == 0) {
                        self.state = .decode_symbol;
                        continue;
                    }
                    if (out_pos == dst.len) {
                        {
                            self.br.returnWholeBytes(&in_pos);
                            return .{ .consumed = in_pos, .written = out_pos, .status = .need_output };
                        }
                    }
                    const todo = @min(@as(usize, self.match_len), dst.len - out_pos);
                    const dist: usize = self.match_dist;
                    if (dist == 1) {
                        const b = self.window[(self.window_pos -% 1) & window_mask];
                        @memset(dst[out_pos .. out_pos + todo], b);
                        self.fillWindowByte(b, todo);
                    } else if (dist >= todo) {
                        const src_start = (self.window_pos -% dist) & window_mask;
                        const first = @min(todo, window_size - src_start);
                        @memcpy(dst[out_pos .. out_pos + first], self.window[src_start .. src_start + first]);
                        const rest = todo - first;
                        if (rest > 0) {
                            @memcpy(dst[out_pos + first .. out_pos + todo], self.window[0..rest]);
                        }
                        self.pushWindowSlice(dst[out_pos .. out_pos + todo]);
                    } else {
                        const src_start = (self.window_pos -% dist) & window_mask;
                        const first = @min(dist, window_size - src_start);
                        @memcpy(dst[out_pos .. out_pos + first], self.window[src_start .. src_start + first]);
                        const rest = dist - first;
                        if (rest > 0) {
                            @memcpy(dst[out_pos + first .. out_pos + dist], self.window[0..rest]);
                        }
                        var copied: usize = dist;
                        while (copied < todo) {
                            const chunk = @min(copied, todo - copied);
                            @memcpy(
                                dst[out_pos + copied .. out_pos + copied + chunk],
                                dst[out_pos .. out_pos + chunk],
                            );
                            copied += chunk;
                        }
                        self.pushWindowSlice(dst[out_pos .. out_pos + todo]);
                    }
                    out_pos += todo;
                    self.match_len -= @intCast(todo);
                    if (self.match_len == 0) {
                        self.state = .decode_symbol;
                    }
                },

                .done => {
                    self.br.returnUnusedBytes(&in_pos);
                    return .{ .consumed = in_pos, .written = out_pos, .status = .done };
                },
            }
        }
    }
};

/// One-shot raw DEFLATE decompression using a caller-owned `Inflater` (zero heap).
pub fn inflateSliceWith(inflater: *Inflater, src: []const u8, dst: []u8) InflateError!SliceResult {
    inflater.initInPlace();
    const res = try inflater.step(src, dst);
    return switch (res.status) {
        .done => .{ .consumed = res.consumed, .written = res.written },
        .need_input => error.UnexpectedEof,
        .need_output => error.OutputTooSmall,
    };
}

/// One-shot raw DEFLATE decompression (allocates ~35 KiB `Inflater` on the stack).
/// Embedded callers on small stacks should prefer `inflateSliceWith`.
pub fn inflateSlice(src: []const u8, dst: []u8) InflateError!SliceResult {
    var inflater: Inflater = undefined;
    return inflateSliceWith(&inflater, src, dst);
}
