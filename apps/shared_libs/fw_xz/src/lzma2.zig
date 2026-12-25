//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Streaming LZMA2 chunk decoder over a caller-supplied sliding-window
//! dictionary buffer. Supports uncompressed chunks (with and without dict
//! reset), LZMA compressed chunks (all 4 reset modes: none, state, props,
//! dict+props), and strict end-of-chunk range-coder and size verification.

const std = @import("std");
const lzma = @import("lzma.zig");

pub const filter_id_lzma2: u64 = 0x21;

pub const Error = error{
    InvalidDictProp,
    DictLimitExceeded,
    DataError,
};

/// Decode XZ LZMA2 1-byte dictionary size property (0..40).
/// XZ File Format 1.2.1 section 5.3.1:
///   prop > 40  => invalid
///   prop == 40 => 0xFFFFFFFF (4 GiB - 1)
///   else       => (2 | (prop & 1)) << (prop / 2 + 11)
pub fn decodeDictSize(prop: u8) Error!u32 {
    if (prop > 40) return error.InvalidDictProp;
    if (prop == 40) return 0xFFFFFFFF;
    const base: u32 = 2 | @as(u32, prop & 1);
    const shift: u5 = @intCast((prop >> 1) + 11);
    return base << shift;
}

const State = enum {
    control,
    uncomp_size_hi,
    uncomp_size_lo,
    comp_size_hi,
    comp_size_lo,
    props,
    rc_init,
    lzma_data,
    uncomp_data,
    finished,
};

pub const StepStatus = enum {
    ok,
    finished,
};

pub const StepResult = struct {
    in_used: usize,
    out_used: usize,
    status: StepStatus,
};

/// Stateful LZMA2 chunk decoder. Zero dynamic allocation.
pub const Decoder = struct {
    state: State = .control,
    dict: lzma.Dict = .{},
    lzma_dec: lzma.Decoder = .{},

    need_dict_reset: bool = true,
    need_props: bool = true,
    is_compressed: bool = false,
    reset_props: bool = false,

    uncomp_rem: u32 = 0,
    comp_rem: u32 = 0,

    /// Small staging buffer for 5-byte range-coder init and tail-of-chunk symbols.
    temp: [64]u8 = undefined,
    temp_len: usize = 0,

    /// Bind the decoder to a caller-supplied dictionary buffer for one XZ block.
    /// Rejects `dict_size > dict_buf.len` fail-closed.
    pub fn resetForBlock(self: *Decoder, dict_buf: []u8, dict_prop: u8) Error!void {
        const declared = try decodeDictSize(dict_prop);
        if (@as(u64, declared) > @as(u64, dict_buf.len)) {
            return error.DictLimitExceeded;
        }
        self.state = .control;
        self.dict = lzma.Dict.bind(dict_buf, @intCast(declared));
        self.need_dict_reset = true;
        self.need_props = true;
        self.is_compressed = false;
        self.reset_props = false;
        self.uncomp_rem = 0;
        self.comp_rem = 0;
        self.temp_len = 0;
        self.lzma_dec.pending_len = 0;
    }

    /// Execute one bounded streaming pass, reading from `in` and writing decoded
    /// (pre-BCJ) bytes into `out`.
    pub fn step(self: *Decoder, in: []const u8, out: []u8) Error!StepResult {
        var in_pos: usize = 0;
        var out_pos: usize = 0;

        while (true) {
            if (self.dict.hasPending()) {
                const avail_out = out.len - out_pos;
                if (avail_out == 0) break;
                const pending = self.dict.pendingSlice();
                const n = @min(pending.len, avail_out);
                @memcpy(out[out_pos .. out_pos + n], pending[0..n]);
                self.dict.advanceFlush(n);
                out_pos += n;
                continue;
            }

            switch (self.state) {
                .finished => {
                    return .{ .in_used = in_pos, .out_used = out_pos, .status = .finished };
                },
                .control => {
                    if (in_pos >= in.len) break;
                    const ctrl = in[in_pos];
                    in_pos += 1;

                    if (ctrl == 0x00) {
                        self.state = .finished;
                        continue;
                    }
                    if (ctrl == 0x01 or ctrl == 0x02) {
                        if (ctrl == 0x01) {
                            self.dict.reset();
                            self.need_dict_reset = false;
                            self.need_props = true;
                        } else if (self.need_dict_reset) {
                            return error.DataError;
                        }
                        self.is_compressed = false;
                        self.uncomp_rem = 0;
                        self.state = .uncomp_size_hi;
                        continue;
                    }
                    if (ctrl < 0x80) {
                        return error.DataError;
                    }

                    const mode: u2 = @truncate((ctrl >> 5) & 0x03);
                    self.is_compressed = true;
                    self.uncomp_rem = @as(u32, ctrl & 0x1F) << 16;

                    switch (mode) {
                        0 => {
                            if (self.need_dict_reset or self.need_props) return error.DataError;
                            self.reset_props = false;
                        },
                        1 => {
                            if (self.need_dict_reset or self.need_props) return error.DataError;
                            self.lzma_dec.resetState();
                            self.reset_props = false;
                        },
                        2 => {
                            if (self.need_dict_reset) return error.DataError;
                            self.reset_props = true;
                        },
                        3 => {
                            self.dict.reset();
                            self.need_dict_reset = false;
                            self.reset_props = true;
                        },
                    }
                    self.state = .uncomp_size_hi;
                },
                .uncomp_size_hi => {
                    if (in_pos >= in.len) break;
                    self.uncomp_rem |= @as(u32, in[in_pos]) << 8;
                    in_pos += 1;
                    self.state = .uncomp_size_lo;
                },
                .uncomp_size_lo => {
                    if (in_pos >= in.len) break;
                    self.uncomp_rem |= @as(u32, in[in_pos]);
                    self.uncomp_rem += 1;
                    in_pos += 1;
                    self.state = if (self.is_compressed) .comp_size_hi else .uncomp_data;
                },
                .comp_size_hi => {
                    if (in_pos >= in.len) break;
                    self.comp_rem = @as(u32, in[in_pos]) << 8;
                    in_pos += 1;
                    self.state = .comp_size_lo;
                },
                .comp_size_lo => {
                    if (in_pos >= in.len) break;
                    self.comp_rem |= @as(u32, in[in_pos]);
                    self.comp_rem += 1;
                    in_pos += 1;
                    if (self.comp_rem < 5) return error.DataError;
                    self.state = if (self.reset_props) .props else .rc_init;
                    self.temp_len = 0;
                },
                .props => {
                    if (in_pos >= in.len) break;
                    const prop_byte = in[in_pos];
                    in_pos += 1;
                    try self.lzma_dec.setProps(prop_byte);
                    self.lzma_dec.resetState();
                    self.need_props = false;
                    self.temp_len = 0;
                    self.state = .rc_init;
                },
                .rc_init => {
                    const need = 5 - self.temp_len;
                    const take = @min(need, in.len - in_pos);
                    if (take == 0) break;
                    @memcpy(self.temp[self.temp_len .. self.temp_len + take], in[in_pos .. in_pos + take]);
                    self.temp_len += take;
                    in_pos += take;
                    if (self.temp_len < 5) break;

                    self.lzma_dec.rc = try lzma.RangeDecoder.initFromFive(self.temp[0..5]);
                    self.comp_rem -= 5;
                    self.temp_len = 0;
                    self.state = .lzma_data;
                },
                .uncomp_data => {
                    const out_avail = out.len - out_pos;
                    if (out_avail == 0) break;
                    const in_avail = in.len - in_pos;
                    if (in_avail == 0) break;
                    const dict_space = self.dict.contiguousSpace();
                    const n = @min(@min(in_avail, out_avail), @min(@as(usize, self.uncomp_rem), dict_space));
                    const src_slice = in[in_pos .. in_pos + n];
                    @memcpy(self.dict.buf[self.dict.pos .. self.dict.pos + n], src_slice);
                    self.dict.pos += n;
                    if (self.dict.full < self.dict.pos) self.dict.full = self.dict.pos;
                    self.dict.total_pos += n;
                    in_pos += n;
                    self.uncomp_rem -= @intCast(n);
                    if (self.uncomp_rem == 0) {
                        self.state = .control;
                    }
                },
                .lzma_data => {
                    const out_avail = out.len - out_pos;
                    if (out_avail == 0) break;

                    const dict_space = self.dict.contiguousSpace();
                    const step_out = @min(out_avail, @min(@as(usize, self.uncomp_rem), dict_space));
                    const limit_pos = self.dict.pos + step_out;

                    if (self.lzma_dec.pending_len > 0) {
                        const w = try self.lzma_dec.flushPendingMatch(&self.dict, limit_pos);
                        self.uncomp_rem -= @intCast(w);
                        if (self.uncomp_rem == 0) {
                            try self.finishLzmaChunk();
                        }
                        continue;
                    }

                    const in_avail = in.len - in_pos;
                    if (self.temp_len == 0 and (in_avail >= lzma.k_in_required or in_avail >= self.comp_rem)) {
                        const chunk_in = @min(in_avail, @as(usize, self.comp_rem));
                        const safe_limit: usize = if (chunk_in == self.comp_rem)
                            chunk_in
                        else
                            chunk_in - lzma.k_in_required;
                        var consumed: usize = 0;
                        try self.lzma_dec.decodeLoop(
                            &self.dict,
                            limit_pos,
                            &self.uncomp_rem,
                            in[in_pos .. in_pos + chunk_in],
                            &consumed,
                            safe_limit,
                        );
                        in_pos += consumed;
                        self.comp_rem -= @intCast(consumed);
                        if (self.uncomp_rem == 0) {
                            try self.finishLzmaChunk();
                            continue;
                        }
                        if (self.dict.hasPending()) continue;
                    }

                    const rem_unbuffered: usize = @as(usize, self.comp_rem) - self.temp_len;
                    const temp_space = self.temp.len - self.temp_len;
                    const take = @min(@min(in.len - in_pos, rem_unbuffered), temp_space);
                    if (take > 0) {
                        @memcpy(self.temp[self.temp_len .. self.temp_len + take], in[in_pos .. in_pos + take]);
                        self.temp_len += take;
                        in_pos += take;
                    }

                    const at_chunk_end = self.temp_len == self.comp_rem;
                    if (!at_chunk_end and self.temp_len < lzma.k_in_required) {
                        break;
                    }

                    const safe_limit: usize = if (at_chunk_end)
                        self.temp_len
                    else
                        self.temp_len - lzma.k_in_required;
                    var consumed: usize = 0;
                    try self.lzma_dec.decodeLoop(
                        &self.dict,
                        limit_pos,
                        &self.uncomp_rem,
                        self.temp[0..self.temp_len],
                        &consumed,
                        safe_limit,
                    );
                    const leftover = self.temp_len - consumed;
                    if (leftover > 0 and consumed > 0) {
                        std.mem.copyForwards(u8, self.temp[0..leftover], self.temp[consumed..self.temp_len]);
                    }
                    self.temp_len = leftover;
                    self.comp_rem -= @intCast(consumed);

                    if (self.uncomp_rem == 0) {
                        try self.finishLzmaChunk();
                        continue;
                    }
                    if (!self.dict.hasPending() and consumed == 0) {
                        return error.DataError;
                    }
                },
            }
        }

        return .{
            .in_used = in_pos,
            .out_used = out_pos,
            .status = if (self.state == .finished and !self.dict.hasPending()) .finished else .ok,
        };
    }

    fn finishLzmaChunk(self: *Decoder) Error!void {
        if (self.lzma_dec.pending_len != 0) return error.DataError;
        if (self.comp_rem != 0 or self.temp_len != 0) return error.DataError;
        if (!self.lzma_dec.rc.isFinished()) return error.DataError;
        self.state = .control;
    }
};

test "lzma2: decodeDictSize matches XZ spec 0..40 and rejects prop > 40" {
    const testing = std.testing;
    try testing.expectEqual(@as(u32, 4096), try decodeDictSize(0));
    try testing.expectEqual(@as(u32, 6144), try decodeDictSize(1));
    try testing.expectEqual(@as(u32, 8192), try decodeDictSize(2));
    try testing.expectEqual(@as(u32, 0xFFFFFFFF), try decodeDictSize(40));
    try testing.expectError(error.InvalidDictProp, decodeDictSize(41));
    try testing.expectError(error.InvalidDictProp, decodeDictSize(255));
}

test "lzma2: Decoder rejects oversized dict prop and decodes uncompressed chunk" {
    const testing = std.testing;
    var dec: Decoder = .{};
    var small_dict: [4096]u8 = undefined;
    try testing.expectError(error.DictLimitExceeded, dec.resetForBlock(&small_dict, 2));

    try dec.resetForBlock(&small_dict, 0);
    // Uncompressed chunk with dict reset (0x01), size_minus_1 = 4 (5 bytes), payload "hello", end marker 0x00.
    const stream = [_]u8{ 0x01, 0x00, 0x04, 'h', 'e', 'l', 'l', 'o', 0x00 };
    var out: [16]u8 = undefined;
    const res = try dec.step(&stream, &out);
    try testing.expectEqual(StepStatus.finished, res.status);
    try testing.expectEqual(stream.len, res.in_used);
    try testing.expectEqualStrings("hello", out[0..res.out_used]);
}
