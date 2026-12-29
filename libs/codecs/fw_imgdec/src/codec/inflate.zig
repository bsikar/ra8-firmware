//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Freestanding RFC 1950 (zlib) + RFC 1951 (DEFLATE) streaming decompressor.
//! Uses a bounded 32 KiB sliding window allocated inside `ScratchArena` and
//! pulls compressed bytes from an abstract `ChunkSource` so PNG `IDAT` chunks
//! stream directly without concatenating compressed data in memory.

const std = @import("std");
const types = @import("types.zig");
const scratch_mod = @import("scratch.zig");

const DecodeError = types.DecodeError;
const ScratchArena = scratch_mod.ScratchArena;

/// Abstract chunk feeder supplying compressed bytes on demand.
pub const ChunkSource = struct {
    ctx: ?*anyopaque,
    next_chunk: *const fn (ctx: ?*anyopaque) DecodeError!?[]const u8,

    pub inline fn next(self: ChunkSource) DecodeError!?[]const u8 {
        return self.next_chunk(self.ctx);
    }
};

/// Simple single-slice `ChunkSource` adapter.
pub const SliceSource = struct {
    data: []const u8,
    done: bool = false,

    pub fn source(self: *SliceSource) ChunkSource {
        return .{
            .ctx = self,
            .next_chunk = nextFn,
        };
    }

    fn nextFn(ctx: ?*anyopaque) DecodeError!?[]const u8 {
        const self: *SliceSource = @ptrCast(@alignCast(ctx.?));
        if (self.done or self.data.len == 0) return null;
        self.done = true;
        return self.data;
    }
};

const fast_bits: u5 = 9;
const fast_size: usize = 1 << fast_bits;
const fast_mask: u32 = fast_size - 1;
const max_bits: usize = 15;
const window_size: usize = 32768;

const codelen_order = [19]u8{
    16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15,
};

const len_base = [29]u16{
    3,  4,  5,  6,  7,  8,  9,  10, 11,  13,  15,  17,  19,  23,  27,
    31, 35, 43, 51, 59, 67, 83, 99, 115, 131, 163, 195, 227, 258,
};

const len_extra = [29]u5{
    0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 2,
    2, 3, 3, 3, 3, 4, 4, 4, 4, 5, 5, 5, 5, 0,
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

/// Canonical Huffman table with 9-bit LSB-first fast lookup.
const HuffTable = struct {
    counts: [max_bits + 1]u16 = @splat(0),
    symbols: [288]u16 = @splat(0),
    /// Entry layout: bits 0..8 = symbol (9 bits), bits 9..13 = code length (1..9). 0 = slow/invalid.
    fast: [fast_size]u16 = @splat(0),
    num_symbols: u16 = 0,

    fn build(self: *HuffTable, lengths: []const u8, allow_empty: bool) DecodeError!void {
        if (lengths.len > self.symbols.len) return error.CorruptData;
        @memset(&self.counts, 0);
        @memset(&self.fast, 0);

        var total: u16 = 0;
        for (lengths) |len| {
            if (len > max_bits) return error.CorruptData;
            if (len > 0) {
                self.counts[len] += 1;
                total += 1;
            }
        }
        self.num_symbols = total;

        if (total == 0) {
            if (allow_empty) return;
            return error.CorruptData;
        }

        // Check for over-subscribed tree.
        var left: i32 = 1;
        for (1..max_bits + 1) |bits| {
            left <<= 1;
            left -= @as(i32, self.counts[bits]);
            if (left < 0) return error.CorruptData;
        }
        // RFC 1951 permits an incomplete code only for single-symbol trees (left == 1 after 1-bit code)
        // or empty distance trees; reject general incomplete trees for lit/len tables.
        if (!allow_empty and left > 0 and !(total == 1 and self.counts[1] == 1)) {
            return error.CorruptData;
        }

        var offsets: [max_bits + 1]u16 = @splat(0);
        var next_code: [max_bits + 1]u32 = @splat(0);
        var code: u32 = 0;
        for (1..max_bits + 1) |bits| {
            offsets[bits] = if (bits == 1) 0 else offsets[bits - 1] + self.counts[bits - 1];
            code = (code + self.counts[bits - 1]) << 1;
            next_code[bits] = code;
        }

        for (lengths, 0..) |len, sym| {
            if (len == 0) continue;
            const idx = offsets[len];
            offsets[len] = idx + 1;
            self.symbols[idx] = @intCast(sym);

            const c = next_code[len];
            next_code[len] = c + 1;

            if (len <= fast_bits) {
                const rev = reverseBits(c, @intCast(len));
                const entry: u16 = (@as(u16, len) << 9) | @as(u16, @intCast(sym));
                const step: usize = @as(usize, 1) << @intCast(len);
                var slot: usize = rev;
                while (slot < fast_size) : (slot += step) {
                    self.fast[slot] = entry;
                }
            }
        }
    }
};

fn reverseBits(val: u32, len: u5) usize {
    var v = val;
    var out: u32 = 0;
    var i: u5 = 0;
    while (i < len) : (i += 1) {
        out = (out << 1) | (v & 1);
        v >>= 1;
    }
    return @intCast(out);
}

const fixed_litlen_table: HuffTable = blk: {
    @setEvalBranchQuota(50000);
    var lit_lens: [288]u8 = undefined;
    for (0..144) |i| lit_lens[i] = 8;
    for (144..256) |i| lit_lens[i] = 9;
    for (256..280) |i| lit_lens[i] = 7;
    for (280..288) |i| lit_lens[i] = 8;
    var tbl: HuffTable = .{};
    tbl.build(&lit_lens, false) catch unreachable;
    break :blk tbl;
};

const fixed_dist_table: HuffTable = blk: {
    @setEvalBranchQuota(10000);
    const dist_lens: [32]u8 = @splat(5);
    var tbl: HuffTable = .{};
    tbl.build(&dist_lens, false) catch unreachable;
    break :blk tbl;
};

const BlockMode = enum(u8) {
    block_header,
    stored,
    huffman,
    copy_match,
    zlib_footer,
    done,
};

/// Streaming zlib/DEFLATE inflater state (heap-free; place in `ScratchArena`).
pub const Inflater = struct {
    src: ChunkSource,
    cur_chunk: []const u8 = &.{},
    cur_pos: usize = 0,
    src_eof: bool = false,

    bit_buf: u64 = 0,
    bit_count: u6 = 0,

    window: []u8 = &.{},
    win_mask: usize = 0,
    win_pos: usize = 0,
    total_out: u64 = 0,

    is_zlib: bool = true,
    verify_adler32: bool = true,
    adler_s1: u32 = 1,
    adler_s2: u32 = 0,

    mode: BlockMode = .block_header,
    final_block: bool = false,
    stored_rem: u16 = 0,
    match_rem: u16 = 0,
    match_dist: u16 = 0,

    use_fixed: bool = false,
    litlen: HuffTable = .{},
    dist: HuffTable = .{},
    codelen: HuffTable = .{},

    fn allocWindow(self: *Inflater, scratch: *ScratchArena, max_win: usize) DecodeError!void {
        const cap_limit = @min(@max(max_win, 256), window_size);
        const avail = scratch.remaining();
        var win_cap: usize = cap_limit;
        while (win_cap > avail and win_cap > 256) : (win_cap >>= 1) {}
        if (win_cap > avail) return error.OutOfScratch;
        self.window = try scratch.alloc(u8, win_cap);
        self.win_mask = win_cap - 1;
    }

    /// Allocate and initialize an `Inflater` inside `scratch` for a zlib stream.
    pub fn initZlib(
        scratch: *ScratchArena,
        src: ChunkSource,
        verify_adler32: bool,
    ) DecodeError!*Inflater {
        const self = try scratch.create(Inflater);
        self.* = .{
            .src = src,
            .is_zlib = true,
            .verify_adler32 = verify_adler32,
        };
        const hdr_win = try self.readZlibHeader();
        try self.allocWindow(scratch, hdr_win);
        return self;
    }

    /// Allocate and initialize an `Inflater` inside `scratch` for a raw DEFLATE stream.
    pub fn initRaw(scratch: *ScratchArena, src: ChunkSource) DecodeError!*Inflater {
        const self = try scratch.create(Inflater);
        self.* = .{
            .src = src,
            .is_zlib = false,
            .verify_adler32 = false,
        };
        try self.allocWindow(scratch, window_size);
        return self;
    }

    fn readZlibHeader(self: *Inflater) DecodeError!usize {
        const cmf = try self.readRawByte();
        const flg = try self.readRawByte();
        const cm = cmf & 0x0F;
        const cinfo = cmf >> 4;
        if (cm != 8 or cinfo > 7) return error.CorruptData;
        const check: u16 = (@as(u16, cmf) << 8) | flg;
        if (check % 31 != 0) return error.CorruptData;
        // Preset dictionary (FDICT) is forbidden in PNG and unsupported here.
        if ((flg & 0x20) != 0) return error.UnsupportedFormat;
        return @as(usize, 1) << (@as(u5, @intCast(cinfo)) + 8);
    }

    fn nextByteFromSource(self: *Inflater) DecodeError!?u8 {
        while (self.cur_pos >= self.cur_chunk.len) {
            if (self.src_eof) return null;
            const maybe = try self.src.next();
            if (maybe) |chunk| {
                self.cur_chunk = chunk;
                self.cur_pos = 0;
            } else {
                self.src_eof = true;
                return null;
            }
        }
        const b = self.cur_chunk[self.cur_pos];
        self.cur_pos += 1;
        return b;
    }

    fn readRawByte(self: *Inflater) DecodeError!u8 {
        if (self.bit_count >= 8) {
            const b: u8 = @truncate(self.bit_buf);
            self.bit_buf >>= 8;
            self.bit_count -= 8;
            return b;
        }
        return (try self.nextByteFromSource()) orelse error.TruncatedData;
    }

    fn alignToByte(self: *Inflater) void {
        const drop: u6 = self.bit_count & 7;
        if (drop != 0) {
            self.bit_buf >>= drop;
            self.bit_count -= drop;
        }
    }

    fn fillBits(self: *Inflater, need: u6) DecodeError!void {
        while (self.bit_count < need) {
            const maybe = try self.nextByteFromSource();
            const b = maybe orelse break;
            self.bit_buf |= @as(u64, b) << self.bit_count;
            self.bit_count += 8;
        }
    }

    fn readBits(self: *Inflater, count: u5) DecodeError!u32 {
        if (count == 0) return 0;
        const need: u6 = count;
        try self.fillBits(need);
        if (self.bit_count < need) return error.TruncatedData;
        const mask: u64 = (@as(u64, 1) << need) - 1;
        const val: u32 = @intCast(self.bit_buf & mask);
        self.bit_buf >>= need;
        self.bit_count -= need;
        return val;
    }

    fn decodeSymbol(self: *Inflater, table: *const HuffTable) DecodeError!u16 {
        if (table.num_symbols == 0) return error.CorruptData;
        try self.fillBits(15);
        if (self.bit_count == 0) return error.TruncatedData;

        // Fast 9-bit lookup path.
        const fast_entry = table.fast[@intCast(self.bit_buf & fast_mask)];
        if (fast_entry != 0) {
            const len: u6 = @intCast(fast_entry >> 9);
            if (len <= self.bit_count) {
                self.bit_buf >>= len;
                self.bit_count -= len;
                return fast_entry & 0x1FF;
            }
        }

        // Canonical bit-by-bit path for codes > 9 bits or tight EOF.
        var code: u32 = 0;
        var first: u32 = 0;
        var index: u32 = 0;
        var len: usize = 1;
        while (len <= max_bits) : (len += 1) {
            const bit = try self.readBits(1);
            code = (code << 1) | bit;
            const count: u32 = table.counts[len];
            if (code >= first and (code - first) < count) {
                return table.symbols[index + (code - first)];
            }
            index += count;
            first = (first + count) << 1;
        }
        return error.CorruptData;
    }

    fn loadDynamicTables(self: *Inflater) DecodeError!void {
        const hlit: usize = (try self.readBits(5)) + 257;
        const hdist: usize = (try self.readBits(5)) + 1;
        const hclen: usize = (try self.readBits(4)) + 4;
        if (hlit > 286 or hdist > 30) return error.CorruptData;

        var cl_lens: [19]u8 = @splat(0);
        for (0..hclen) |i| {
            cl_lens[codelen_order[i]] = @intCast(try self.readBits(3));
        }
        try self.codelen.build(&cl_lens, false);

        var lens: [286 + 30]u8 = @splat(0);
        const total = hlit + hdist;
        var idx: usize = 0;
        while (idx < total) {
            const sym = try self.decodeSymbol(&self.codelen);
            if (sym < 16) {
                lens[idx] = @intCast(sym);
                idx += 1;
            } else if (sym == 16) {
                if (idx == 0) return error.CorruptData;
                const repeat: usize = (try self.readBits(2)) + 3;
                if (repeat > total - idx) return error.CorruptData;
                const prev = lens[idx - 1];
                @memset(lens[idx .. idx + repeat], prev);
                idx += repeat;
            } else if (sym == 17) {
                const repeat: usize = (try self.readBits(3)) + 3;
                if (repeat > total - idx) return error.CorruptData;
                @memset(lens[idx .. idx + repeat], 0);
                idx += repeat;
            } else if (sym == 18) {
                const repeat: usize = (try self.readBits(7)) + 11;
                if (repeat > total - idx) return error.CorruptData;
                @memset(lens[idx .. idx + repeat], 0);
                idx += repeat;
            } else {
                return error.CorruptData;
            }
        }

        // End-of-block symbol (256) must exist in the literal/length alphabet.
        if (lens[256] == 0) return error.CorruptData;

        try self.litlen.build(lens[0..hlit], false);
        try self.dist.build(lens[hlit .. hlit + hdist], true);
    }

    inline fn emitByte(self: *Inflater, out: []u8, out_pos: *usize, b: u8) void {
        out[out_pos.*] = b;
        out_pos.* += 1;
        self.window[self.win_pos] = b;
        self.win_pos = (self.win_pos + 1) & self.win_mask;
        self.total_out += 1;
    }

    fn pushWindowSlice(self: *Inflater, src: []const u8) void {
        const win_len = self.window.len;
        if (src.len >= win_len) {
            @memcpy(self.window, src[src.len - win_len ..]);
            self.win_pos = 0;
        } else {
            const first = @min(src.len, win_len - self.win_pos);
            @memcpy(self.window[self.win_pos .. self.win_pos + first], src[0..first]);
            const rest = src.len - first;
            if (rest > 0) {
                @memcpy(self.window[0..rest], src[first..]);
            }
            self.win_pos = (self.win_pos + src.len) & self.win_mask;
        }
        self.total_out += src.len;
    }

    fn fillWindowByte(self: *Inflater, b: u8, count: usize) void {
        const win_len = self.window.len;
        if (count >= win_len) {
            @memset(self.window, b);
            self.win_pos = 0;
        } else {
            const first = @min(count, win_len - self.win_pos);
            @memset(self.window[self.win_pos .. self.win_pos + first], b);
            const rest = count - first;
            if (rest > 0) {
                @memset(self.window[0..rest], b);
            }
            self.win_pos = (self.win_pos + count) & self.win_mask;
        }
        self.total_out += count;
    }

    fn updateAdler(self: *Inflater, bytes: []const u8) void {
        if (!self.is_zlib or !self.verify_adler32 or bytes.len == 0) return;
        const mod: u32 = 65521;
        var s1 = self.adler_s1;
        var s2 = self.adler_s2;
        var i: usize = 0;
        while (i < bytes.len) {
            // 5552 iterations guarantee no u32 overflow before modulo.
            const chunk_end = @min(i + 5552, bytes.len);
            while (i < chunk_end) : (i += 1) {
                s1 += bytes[i];
                s2 += s1;
            }
            s1 %= mod;
            s2 %= mod;
        }
        self.adler_s1 = s1;
        self.adler_s2 = s2;
    }

    /// Pull up to `out.len` decompressed bytes. Returns `0` only at clean stream EOF.
    pub fn read(self: *Inflater, out: []u8) DecodeError!usize {
        if (out.len == 0) return 0;
        var written: usize = 0;

        while (written < out.len) {
            switch (self.mode) {
                .block_header => {
                    const bfinal = try self.readBits(1);
                    const btype = try self.readBits(2);
                    self.final_block = (bfinal != 0);
                    switch (btype) {
                        0 => {
                            self.alignToByte();
                            const len_lo: u16 = try self.readRawByte();
                            const len_hi: u16 = try self.readRawByte();
                            const nlen_lo: u16 = try self.readRawByte();
                            const nlen_hi: u16 = try self.readRawByte();
                            const len: u16 = len_lo | (len_hi << 8);
                            const nlen: u16 = nlen_lo | (nlen_hi << 8);
                            if (len != ~nlen) return error.CorruptData;
                            self.stored_rem = len;
                            self.mode = .stored;
                        },
                        1 => {
                            self.use_fixed = true;
                            self.mode = .huffman;
                        },
                        2 => {
                            try self.loadDynamicTables();
                            self.use_fixed = false;
                            self.mode = .huffman;
                        },
                        else => return error.CorruptData,
                    }
                },
                .stored => {
                    while (self.stored_rem > 0 and written < out.len) {
                        const b = try self.readRawByte();
                        self.emitByte(out, &written, b);
                        self.stored_rem -= 1;
                    }
                    if (self.stored_rem == 0) {
                        self.mode = if (self.final_block)
                            (if (self.is_zlib) .zlib_footer else .done)
                        else
                            .block_header;
                    }
                },
                .huffman => {
                    const lit_tbl: *const HuffTable = if (self.use_fixed) &fixed_litlen_table else &self.litlen;
                    const dist_tbl: *const HuffTable = if (self.use_fixed) &fixed_dist_table else &self.dist;
                    while (written < out.len) {
                        const sym = try self.decodeSymbol(lit_tbl);
                        if (sym < 256) {
                            self.emitByte(out, &written, @intCast(sym));
                        } else if (sym == 256) {
                            self.mode = if (self.final_block)
                                (if (self.is_zlib) .zlib_footer else .done)
                            else
                                .block_header;
                            break;
                        } else if (sym <= 285) {
                            const lidx = sym - 257;
                            const lextra = try self.readBits(len_extra[lidx]);
                            const length: u16 = len_base[lidx] + @as(u16, @intCast(lextra));

                            const dsym = try self.decodeSymbol(dist_tbl);
                            if (dsym >= 30) return error.CorruptData;
                            const dextra = try self.readBits(dist_extra[dsym]);
                            const distance: u16 = dist_base[dsym] + @as(u16, @intCast(dextra));
                            if (@as(u64, distance) > self.total_out) return error.CorruptData;
                            if (distance > self.window.len) return error.OutOfScratch;

                            self.match_rem = length;
                            self.match_dist = distance;
                            self.mode = .copy_match;
                            break;
                        } else {
                            return error.CorruptData;
                        }
                    }
                },
                .copy_match => {
                    const todo = @min(@as(usize, self.match_rem), out.len - written);
                    if (todo > 0) {
                        const dist: usize = self.match_dist;
                        const win_len = self.window.len;
                        if (dist == 1) {
                            const b = self.window[(self.win_pos +% win_len -% 1) & self.win_mask];
                            @memset(out[written .. written + todo], b);
                            self.fillWindowByte(b, todo);
                        } else if (dist >= todo) {
                            const src_start = (self.win_pos +% win_len -% dist) & self.win_mask;
                            const first = @min(todo, win_len - src_start);
                            @memcpy(out[written .. written + first], self.window[src_start .. src_start + first]);
                            const rest = todo - first;
                            if (rest > 0) {
                                @memcpy(out[written + first .. written + todo], self.window[0..rest]);
                            }
                            self.pushWindowSlice(out[written .. written + todo]);
                        } else {
                            const src_start = (self.win_pos +% win_len -% dist) & self.win_mask;
                            const first = @min(dist, win_len - src_start);
                            @memcpy(out[written .. written + first], self.window[src_start .. src_start + first]);
                            const rest = dist - first;
                            if (rest > 0) {
                                @memcpy(out[written + first .. written + dist], self.window[0..rest]);
                            }
                            var copied: usize = dist;
                            while (copied < todo) {
                                const chunk = @min(copied, todo - copied);
                                @memcpy(
                                    out[written + copied .. written + copied + chunk],
                                    out[written .. written + chunk],
                                );
                                copied += chunk;
                            }
                            self.pushWindowSlice(out[written .. written + todo]);
                        }
                        written += todo;
                        self.match_rem -= @intCast(todo);
                    }
                    if (self.match_rem == 0) {
                        self.mode = .huffman;
                    }
                },
                .zlib_footer => {
                    self.updateAdler(out[0..written]);
                    self.alignToByte();
                    const b0: u32 = try self.readRawByte();
                    const b1: u32 = try self.readRawByte();
                    const b2: u32 = try self.readRawByte();
                    const b3: u32 = try self.readRawByte();
                    const expected: u32 = (b0 << 24) | (b1 << 16) | (b2 << 8) | b3;
                    const actual: u32 = (self.adler_s2 << 16) | self.adler_s1;
                    if (self.verify_adler32 and expected != actual) {
                        return error.CorruptData;
                    }
                    self.mode = .done;
                    return written;
                },
                .done => break,
            }
        }

        self.updateAdler(out[0..written]);
        return written;
    }

    /// Fill `out` completely, returning `error.TruncatedData` on early EOF.
    pub fn readExact(self: *Inflater, out: []u8) DecodeError!void {
        var off: usize = 0;
        while (off < out.len) {
            const n = try self.read(out[off..]);
            if (n == 0) return error.TruncatedData;
            off += n;
        }
    }

    /// Finish consuming the stream and verify trailing zlib footer (if any).
    pub fn finish(self: *Inflater) DecodeError!void {
        var dummy: [1]u8 = undefined;
        while (self.mode != .done) {
            const n = try self.read(&dummy);
            if (n != 0) return error.CorruptData;
        }
    }
};

/// One-shot zlib decompression helper into caller-provided `dst`.
pub fn decompressZlib(
    src_bytes: []const u8,
    scratch: *ScratchArena,
    dst: []u8,
    verify_adler32: bool,
) DecodeError!usize {
    const m = scratch.mark();
    defer scratch.rewind(m);

    var slice_src = SliceSource{ .data = src_bytes };
    const inf = try Inflater.initZlib(scratch, slice_src.source(), verify_adler32);

    var total: usize = 0;
    while (true) {
        if (total == dst.len) {
            var extra: [1]u8 = undefined;
            const n = try inf.read(&extra);
            if (n == 0) break;
            return error.DestinationTooSmall;
        }
        const n = try inf.read(dst[total..]);
        if (n == 0) break;
        total += n;
    }
    return total;
}

test "inflate copy_match fast paths handle dist=1, overlapping dist<len, and 256-byte window with len=258" {
    // Emit a valid raw fixed-Huffman DEFLATE stream:
    // literals 'A','B','C', match(len=258, dist=3) [overlapping > 256],
    // literal 'Z', match(len=258, dist=1) [RLE > 256],
    // match(len=25, dist=200) [non-overlapping across wrap], EOB.
    var bitbuf: u64 = 0;
    var bitcnt: u6 = 0;
    var stream: [64]u8 = undefined;
    var slen: usize = 0;

    const pushBits = struct {
        fn call(buf: *[64]u8, pos: *usize, bb: *u64, bc: *u6, val: u32, n: u6) void {
            bb.* |= @as(u64, val) << bc.*;
            bc.* += n;
            while (bc.* >= 8) {
                buf[pos.*] = @truncate(bb.*);
                pos.* += 1;
                bb.* >>= 8;
                bc.* -= 8;
            }
        }
        fn pushFixedLit(buf: *[64]u8, pos: *usize, bb: *u64, bc: *u6, sym: u16) void {
            var code: u32 = 0;
            var width: u6 = 0;
            if (sym <= 143) {
                code = 0x30 + sym;
                width = 8;
            } else if (sym <= 255) {
                code = 0x190 + (sym - 144);
                width = 9;
            } else if (sym <= 279) {
                code = sym - 256;
                width = 7;
            } else {
                code = 0xC0 + (sym - 280);
                width = 8;
            }
            const rev: u32 = @intCast(reverseBits(code, @intCast(width)));
            call(buf, pos, bb, bc, rev, width);
        }
        fn pushFixedDist(buf: *[64]u8, pos: *usize, bb: *u64, bc: *u6, dsym: u5) void {
            const rev: u32 = @intCast(reverseBits(dsym, 5));
            call(buf, pos, bb, bc, rev, 5);
        }
    };

    // BFINAL=1, BTYPE=01 (fixed Huffman)
    pushBits.call(&stream, &slen, &bitbuf, &bitcnt, 0b011, 3);
    pushBits.pushFixedLit(&stream, &slen, &bitbuf, &bitcnt, 'A');
    pushBits.pushFixedLit(&stream, &slen, &bitbuf, &bitcnt, 'B');
    pushBits.pushFixedLit(&stream, &slen, &bitbuf, &bitcnt, 'C');
    // Match len=258 (sym 285, 0 extra), dist=3 (dsym 2, 0 extra)
    pushBits.pushFixedLit(&stream, &slen, &bitbuf, &bitcnt, 285);
    pushBits.pushFixedDist(&stream, &slen, &bitbuf, &bitcnt, 2);
    // Literal 'Z'
    pushBits.pushFixedLit(&stream, &slen, &bitbuf, &bitcnt, 'Z');
    // Match len=258 (sym 285), dist=1 (dsym 0)
    pushBits.pushFixedLit(&stream, &slen, &bitbuf, &bitcnt, 285);
    pushBits.pushFixedDist(&stream, &slen, &bitbuf, &bitcnt, 0);
    // Match len=25 (sym 270 -> base 23 + extra 2 in 2 bits), dist=200 (dsym 15 -> base 193 + extra 7 in 6 bits)
    pushBits.pushFixedLit(&stream, &slen, &bitbuf, &bitcnt, 270);
    pushBits.call(&stream, &slen, &bitbuf, &bitcnt, 2, 2);
    pushBits.pushFixedDist(&stream, &slen, &bitbuf, &bitcnt, 15);
    pushBits.call(&stream, &slen, &bitbuf, &bitcnt, 7, 6);
    // EOB (sym 256)
    pushBits.pushFixedLit(&stream, &slen, &bitbuf, &bitcnt, 256);
    if (bitcnt > 0) {
        stream[slen] = @truncate(bitbuf);
        slen += 1;
    }

    var expected: [3 + 258 + 1 + 258 + 25]u8 = undefined;
    expected[0] = 'A';
    expected[1] = 'B';
    expected[2] = 'C';
    for (0..258) |i| expected[3 + i] = expected[i];
    expected[261] = 'Z';
    @memset(expected[262 .. 262 + 258], 'Z');
    @memcpy(expected[520..545], expected[320..345]);

    // Test with both a tight scratch (forces 256-byte window < 258 match!) and a full 64 KiB scratch.
    for ([_]usize{ @sizeOf(Inflater) + 320, 48 * 1024 }) |cap| {
        var backing: [48 * 1024]u8 align(16) = undefined;
        var scratch = ScratchArena.init(backing[0..cap]);
        var src = SliceSource{ .data = stream[0..slen] };
        const inf = try Inflater.initRaw(&scratch, src.source());
        var out: [expected.len]u8 = undefined;
        try inf.readExact(&out);
        try inf.finish();
        try std.testing.expectEqualSlices(u8, &expected, &out);
    }
}
