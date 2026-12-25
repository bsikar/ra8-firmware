//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Full freestanding XZ (.xz File Format 1.2.1) streaming decoder state machine.
//! Supports Stream Header/Footer, multi-block streams, CRC32 & CRC64-ECMA
//! verification, LZMA2 + ARM/Thumb BCJ filter chains, O(1)-memory cryptographic
//! Index verification (SHA-256 over block records), and strict dictionary and
//! decompression-bomb budget enforcement with zero dynamic allocation.

const std = @import("std");
const crc = @import("crc.zig");
const vli = @import("vli.zig");
const bcj = @import("bcj.zig");
const lzma2 = @import("lzma2.zig");
const budget_mod = @import("budget.zig");

const Sha256 = std.crypto.hash.sha2.Sha256;

pub const stream_magic = [6]u8{ 0xFD, 0x37, 0x7A, 0x58, 0x5A, 0x00 };
pub const footer_magic = [2]u8{ 0x59, 0x5A };
pub const stream_header_len: usize = 12;
pub const stream_footer_len: usize = 12;
pub const min_dict_len: usize = 4096;

/// Check type encoded in Stream Flags byte 1 (low nibble).
pub const CheckType = enum(u4) {
    none = 0x00,
    crc32 = 0x01,
    crc64 = 0x04,

    pub fn byteLen(self: CheckType) usize {
        return switch (self) {
            .none => 0,
            .crc32 => 4,
            .crc64 => 8,
        };
    }

    pub fn fromNibble(nibble: u4) Error!CheckType {
        return switch (nibble) {
            0x00 => .none,
            0x01 => .crc32,
            0x04 => .crc64,
            else => error.UnsupportedCheck,
        };
    }
};

pub const Error = error{
    InvalidMagic,
    UnsupportedCheck,
    UnsupportedOptions,
    DictLimitExceeded,
    DataError,
    CheckFailed,
    InvalidDictBuffer,
    InvalidLimits,
    OutputCapExceeded,
    RatioExceeded,
    IterationBudgetExceeded,
    OutputBufferTooSmall,
    TruncatedInput,
    TrailingData,
};

pub const Config = struct {
    limits: budget_mod.Limits = .{},
    hook: budget_mod.ChargeHook = .{},
    allow_concatenated: bool = false,
    allow_check_none: bool = true,
    allow_bcj: bool = true,
};

pub const StepStatus = enum {
    ok,
    stream_end,
};

pub const StepResult = struct {
    in_used: usize,
    out_used: usize,
    status: StepStatus,
};

const State = enum {
    stream_header,
    block_header_size,
    block_header,
    block_data,
    block_padding,
    block_check,
    index_count,
    index_rec_unpadded,
    index_rec_uncomp,
    index_padding,
    index_crc32,
    stream_footer,
    stream_padding,
    stream_end,
    failed,
};

/// Pure 6-byte XZ stream magic probe.
pub fn magic(sig: []const u8) bool {
    if (sig.len < stream_magic.len) return false;
    return std.mem.eql(u8, sig[0..stream_magic.len], &stream_magic);
}

/// Bounded-memory streaming XZ decoder (~31 KiB struct, zero heap allocation).
pub const Decoder = struct {
    state: State = .stream_header,
    dict_buf: []u8 = &.{},
    config: Config = .{},
    budget: budget_mod.Budget = .{},

    total_in: u64 = 0,
    total_out: u64 = 0,

    // Stream header / flags / integrity check
    stream_flags: [2]u8 = .{ 0, 0 },
    check_type: CheckType = .none,

    // Header / footer / check accumulation buffer (max XZ block header = 1024 B)
    hdr_buf: [1024]u8 = undefined,
    hdr_pos: usize = 0,
    hdr_len: usize = 0,

    // Block state
    block_header_size: u64 = 0,
    has_comp_size: bool = false,
    has_uncomp_size: bool = false,
    expected_comp_size: u64 = 0,
    expected_uncomp_size: u64 = 0,
    block_comp_bytes: u64 = 0,
    block_uncomp_bytes: u64 = 0,
    block_pad_rem: u8 = 0,
    block_crc32: crc.Crc32 = .{},
    block_crc64: crc.Crc64 = .{},

    // Running cryptographic hash of (unpadded_size, uncompressed_size) per block
    block_count: u64 = 0,
    blocks_hash: Sha256 = undefined,

    // Index state
    index_crc32: crc.Crc32 = .{},
    index_size: u64 = 0,
    index_records_expected: u64 = 0,
    index_records_seen: u64 = 0,
    index_vli: vli.Decoder = .{},
    index_rec_unpadded_val: u64 = 0,
    index_hash: Sha256 = undefined,
    index_pad_rem: u8 = 0,

    // Concatenated stream padding counter
    stream_pad_count: u64 = 0,

    // LZMA2 + BCJ pipeline
    lzma2_dec: lzma2.Decoder = .{},
    lzma2_done: bool = false,
    bcj_pipe: bcj.Pipeline = .{},
    bcj_in_buf: [256]u8 = undefined,
    bcj_in_pos: usize = 0,
    bcj_in_len: usize = 0,

    /// Initialize an in-place decoder bound to caller-supplied `dict_buf`.
    /// `dict_buf.len` must be at least 4096 bytes (minimum valid XZ dictionary).
    pub fn initInPlace(self: *Decoder, dict_buf: []u8, config: Config) Error!void {
        if (dict_buf.len < min_dict_len) return error.InvalidDictBuffer;
        const b = budget_mod.Budget.init(config.limits, config.hook) catch return error.InvalidLimits;
        self.dict_buf = dict_buf;
        self.config = config;
        self.budget = b;
        self.total_in = 0;
        self.total_out = 0;
        self.resetStreamState();
    }

    fn resetStreamState(self: *Decoder) void {
        self.state = .stream_header;
        self.stream_flags = .{ 0, 0 };
        self.check_type = .none;
        self.hdr_pos = 0;
        self.hdr_len = stream_header_len;
        self.block_count = 0;
        self.blocks_hash = Sha256.init(.{});
        self.stream_pad_count = 0;
        self.lzma2_done = false;
        self.bcj_pipe.reset();
        self.bcj_in_pos = 0;
        self.bcj_in_len = 0;
    }

    /// Execute one bounded streaming pass, consuming from `in` and writing to `out`.
    pub fn step(self: *Decoder, in: []const u8, out: []u8) Error!StepResult {
        if (self.state == .failed) return error.DataError;
        if (self.state == .stream_end) {
            return .{ .in_used = 0, .out_used = 0, .status = .stream_end };
        }

        self.budget.chargeIter() catch |e| {
            self.state = .failed;
            return mapBudgetErr(e);
        };

        var in_pos: usize = 0;
        var out_pos: usize = 0;

        while (true) {
            switch (self.state) {
                .failed => return error.DataError,
                .stream_end => {
                    return .{ .in_used = in_pos, .out_used = out_pos, .status = .stream_end };
                },
                .stream_header => {
                    if (!self.fillHdr(in, &in_pos, stream_header_len)) break;
                    self.parseStreamHeader() catch |e| {
                        self.state = .failed;
                        return e;
                    };
                    self.state = .block_header_size;
                },
                .block_header_size => {
                    if (in_pos >= in.len) break;
                    const b = in[in_pos];
                    in_pos += 1;
                    self.total_in += 1;

                    if (b == 0x00) {
                        self.startIndex();
                        continue;
                    }
                    self.hdr_buf[0] = b;
                    self.hdr_pos = 1;
                    self.hdr_len = (@as(usize, b) + 1) * 4;
                    self.state = .block_header;
                },
                .block_header => {
                    if (!self.fillHdr(in, &in_pos, self.hdr_len)) break;
                    self.parseBlockHeader() catch |e| {
                        self.state = .failed;
                        return e;
                    };
                    self.state = .block_data;
                },
                .block_data => {
                    const prev_in = in_pos;
                    const prev_out = out_pos;
                    const done = self.stepBlockData(in, &in_pos, out, &out_pos) catch |e| {
                        self.state = .failed;
                        return e;
                    };
                    const produced = out_pos - prev_out;
                    if (produced > 0) {
                        self.total_out += produced;
                        self.budget.chargeOutput(self.total_in, produced) catch |e| {
                            self.state = .failed;
                            return mapBudgetErr(e);
                        };
                    }
                    if (done) {
                        self.finishBlockData() catch |e| {
                            self.state = .failed;
                            return e;
                        };
                        continue;
                    }
                    if (in_pos == prev_in and out_pos == prev_out) break;
                    if (out_pos == out.len) break;
                },
                .block_padding => {
                    while (self.block_pad_rem > 0 and in_pos < in.len) {
                        const b = in[in_pos];
                        in_pos += 1;
                        self.total_in += 1;
                        if (b != 0x00) {
                            self.state = .failed;
                            return error.DataError;
                        }
                        self.block_pad_rem -= 1;
                    }
                    if (self.block_pad_rem > 0) break;
                    self.hdr_pos = 0;
                    self.hdr_len = self.check_type.byteLen();
                    self.state = .block_check;
                },
                .block_check => {
                    if (self.hdr_len > 0) {
                        if (!self.fillHdr(in, &in_pos, self.hdr_len)) break;
                        self.verifyBlockCheck() catch |e| {
                            self.state = .failed;
                            return e;
                        };
                    }
                    self.state = .block_header_size;
                },
                .index_count => {
                    if (in_pos >= in.len) break;
                    const b = in[in_pos];
                    in_pos += 1;
                    self.total_in += 1;
                    self.index_crc32.updateByte(b);
                    self.index_size += 1;
                    const s = self.index_vli.feed(b) catch {
                        self.state = .failed;
                        return error.DataError;
                    };
                    if (s == .done) {
                        self.index_records_expected = self.index_vli.value;
                        if (self.index_records_expected != self.block_count) {
                            self.state = .failed;
                            return error.DataError;
                        }
                        self.index_vli.reset();
                        if (self.index_records_expected == 0) {
                            self.verifyIndexHashAndEnterPadding() catch |e| {
                                self.state = .failed;
                                return e;
                            };
                        } else {
                            self.state = .index_rec_unpadded;
                        }
                    }
                },
                .index_rec_unpadded => {
                    if (in_pos >= in.len) break;
                    const b = in[in_pos];
                    in_pos += 1;
                    self.total_in += 1;
                    self.index_crc32.updateByte(b);
                    self.index_size += 1;
                    const s = self.index_vli.feed(b) catch {
                        self.state = .failed;
                        return error.DataError;
                    };
                    if (s == .done) {
                        if (self.index_vli.value < 5) {
                            self.state = .failed;
                            return error.DataError;
                        }
                        self.index_rec_unpadded_val = self.index_vli.value;
                        self.index_vli.reset();
                        self.state = .index_rec_uncomp;
                    }
                },
                .index_rec_uncomp => {
                    if (in_pos >= in.len) break;
                    const b = in[in_pos];
                    in_pos += 1;
                    self.total_in += 1;
                    self.index_crc32.updateByte(b);
                    self.index_size += 1;
                    const s = self.index_vli.feed(b) catch {
                        self.state = .failed;
                        return error.DataError;
                    };
                    if (s == .done) {
                        hashRecord(&self.index_hash, self.index_rec_unpadded_val, self.index_vli.value);
                        self.index_records_seen += 1;
                        self.index_vli.reset();
                        if (self.index_records_seen == self.index_records_expected) {
                            self.verifyIndexHashAndEnterPadding() catch |e| {
                                self.state = .failed;
                                return e;
                            };
                        } else {
                            self.state = .index_rec_unpadded;
                        }
                    }
                },
                .index_padding => {
                    while (self.index_pad_rem > 0 and in_pos < in.len) {
                        const b = in[in_pos];
                        in_pos += 1;
                        self.total_in += 1;
                        if (b != 0x00) {
                            self.state = .failed;
                            return error.DataError;
                        }
                        self.index_crc32.updateByte(b);
                        self.index_size += 1;
                        self.index_pad_rem -= 1;
                    }
                    if (self.index_pad_rem > 0) break;
                    self.hdr_pos = 0;
                    self.hdr_len = 4;
                    self.state = .index_crc32;
                },
                .index_crc32 => {
                    if (!self.fillHdr(in, &in_pos, 4)) break;
                    const want = std.mem.readInt(u32, self.hdr_buf[0..4], .little);
                    if (want != self.index_crc32.final()) {
                        self.state = .failed;
                        return error.CheckFailed;
                    }
                    self.index_size += 4;
                    self.hdr_pos = 0;
                    self.hdr_len = stream_footer_len;
                    self.state = .stream_footer;
                },
                .stream_footer => {
                    if (!self.fillHdr(in, &in_pos, stream_footer_len)) break;
                    self.verifyStreamFooter() catch |e| {
                        self.state = .failed;
                        return e;
                    };
                    if (self.config.allow_concatenated) {
                        self.stream_pad_count = 0;
                        self.state = .stream_padding;
                    } else {
                        self.state = .stream_end;
                    }
                },
                .stream_padding => {
                    if (in_pos >= in.len) break;
                    const b = in[in_pos];
                    if (b == 0x00) {
                        in_pos += 1;
                        self.total_in += 1;
                        self.stream_pad_count += 1;
                        continue;
                    }
                    if ((self.stream_pad_count & 3) != 0) {
                        self.state = .failed;
                        return error.DataError;
                    }
                    // Start next concatenated stream.
                    self.resetStreamState();
                },
            }
        }

        return .{
            .in_used = in_pos,
            .out_used = out_pos,
            .status = if (self.state == .stream_end) .stream_end else .ok,
        };
    }

    /// Finalize at EOF for concatenated-stream mode (`allow_concatenated = true`).
    /// For single-stream mode, check `status == .stream_end` instead.
    pub fn finishConcatenated(self: *Decoder) Error!void {
        if (self.state == .stream_end) return;
        if (self.state == .stream_padding and (self.stream_pad_count & 3) == 0) {
            self.state = .stream_end;
            return;
        }
        self.state = .failed;
        return error.TruncatedInput;
    }

    fn fillHdr(self: *Decoder, in: []const u8, in_pos: *usize, target: usize) bool {
        if (self.hdr_pos >= target) return true;
        const need = target - self.hdr_pos;
        const take = @min(need, in.len - in_pos.*);
        if (take > 0) {
            @memcpy(self.hdr_buf[self.hdr_pos .. self.hdr_pos + take], in[in_pos.* .. in_pos.* + take]);
            self.hdr_pos += take;
            in_pos.* += take;
            self.total_in += take;
        }
        return self.hdr_pos == target;
    }

    fn parseStreamHeader(self: *Decoder) Error!void {
        if (!std.mem.eql(u8, self.hdr_buf[0..6], &stream_magic)) {
            return error.InvalidMagic;
        }
        const want_crc = std.mem.readInt(u32, self.hdr_buf[8..12], .little);
        const got_crc = crc.Crc32.hash(self.hdr_buf[6..8]);
        if (want_crc != got_crc) return error.DataError;

        if (self.hdr_buf[6] != 0x00 or (self.hdr_buf[7] & 0xF0) != 0) {
            return error.UnsupportedOptions;
        }
        const nibble: u4 = @truncate(self.hdr_buf[7] & 0x0F);
        const ct = try CheckType.fromNibble(nibble);
        if (ct == .none and !self.config.allow_check_none) {
            return error.UnsupportedCheck;
        }
        self.stream_flags = .{ self.hdr_buf[6], self.hdr_buf[7] };
        self.check_type = ct;
    }

    fn parseBlockHeader(self: *Decoder) Error!void {
        const hdr = self.hdr_buf[0..self.hdr_len];
        const body_end = self.hdr_len - 4;
        const want_crc = std.mem.readInt(u32, hdr[body_end..self.hdr_len][0..4], .little);
        if (want_crc != crc.Crc32.hash(hdr[0..body_end])) {
            return error.DataError;
        }

        const flags = hdr[1];
        if ((flags & 0x3C) != 0) return error.UnsupportedOptions;

        const filter_count: usize = @as(usize, flags & 0x03) + 1;
        const has_comp = (flags & 0x40) != 0;
        const has_uncomp = (flags & 0x80) != 0;

        var p: usize = 2;
        var exp_comp: u64 = 0;
        var exp_uncomp: u64 = 0;

        if (has_comp) {
            const r = vli.decodeSlice(hdr[p..body_end]) catch return error.DataError;
            p += r.bytes_read;
            exp_comp = r.value;
            if (exp_comp == 0) return error.DataError;
            const unpadded_check = std.math.add(u64, @as(u64, self.hdr_len), exp_comp) catch return error.DataError;
            const total_unpadded = std.math.add(u64, unpadded_check, @as(u64, self.check_type.byteLen())) catch return error.DataError;
            if (total_unpadded > vli.max_value) return error.DataError;
        }
        if (has_uncomp) {
            const r = vli.decodeSlice(hdr[p..body_end]) catch return error.DataError;
            p += r.bytes_read;
            exp_uncomp = r.value;
            self.budget.checkDeclaredOutput(exp_uncomp) catch |e| return mapBudgetErr(e);
        }

        self.bcj_pipe.reset();
        const bcj_count = filter_count - 1;
        if (bcj_count > 0 and !self.config.allow_bcj) {
            return error.UnsupportedOptions;
        }
        self.bcj_pipe.count = @intCast(bcj_count);

        var fi: usize = 0;
        while (fi < filter_count) : (fi += 1) {
            const id_r = vli.decodeSlice(hdr[p..body_end]) catch return error.DataError;
            p += id_r.bytes_read;
            const plen_r = vli.decodeSlice(hdr[p..body_end]) catch return error.DataError;
            p += plen_r.bytes_read;
            if (plen_r.value > body_end - p) return error.DataError;
            const plen: usize = @intCast(plen_r.value);
            const props = hdr[p .. p + plen];
            p += plen;

            if (fi + 1 < filter_count) {
                const stage = bcj.parseFilter(id_r.value, props) catch return error.UnsupportedOptions;
                // Reverse header order: filter 0 is outermost, filter bcj_count-1 is innermost.
                self.bcj_pipe.stages[(bcj_count - 1) - fi] = stage;
            } else {
                if (id_r.value != lzma2.filter_id_lzma2 or plen != 1) {
                    return error.UnsupportedOptions;
                }
                self.lzma2_dec.resetForBlock(self.dict_buf, props[0]) catch |e| switch (e) {
                    error.InvalidDictProp => return error.UnsupportedOptions,
                    error.DictLimitExceeded => return error.DictLimitExceeded,
                    error.DataError => return error.DataError,
                };
            }
        }

        // Remaining header padding bytes before CRC32 must be zero.
        for (hdr[p..body_end]) |pad_b| {
            if (pad_b != 0x00) return error.DataError;
        }

        self.block_header_size = self.hdr_len;
        self.has_comp_size = has_comp;
        self.has_uncomp_size = has_uncomp;
        self.expected_comp_size = exp_comp;
        self.expected_uncomp_size = exp_uncomp;
        self.block_comp_bytes = 0;
        self.block_uncomp_bytes = 0;
        self.block_crc32 = crc.Crc32.init();
        self.block_crc64 = crc.Crc64.init();
        self.lzma2_done = false;
        self.bcj_in_pos = 0;
        self.bcj_in_len = 0;
    }

    fn stepBlockData(self: *Decoder, in: []const u8, in_pos: *usize, out: []u8, out_pos: *usize) Error!bool {
        if (self.bcj_pipe.isEmpty()) {
            const res = self.lzma2_dec.step(in[in_pos.*..], out[out_pos.*..]) catch return error.DataError;
            in_pos.* += res.in_used;
            self.total_in += res.in_used;
            self.block_comp_bytes = std.math.add(u64, self.block_comp_bytes, res.in_used) catch return error.DataError;
            if (self.has_comp_size and self.block_comp_bytes > self.expected_comp_size) {
                return error.DataError;
            }
            if (res.out_used > 0) {
                const produced_slice = out[out_pos.* .. out_pos.* + res.out_used];
                self.updateBlockCheck(produced_slice);
                out_pos.* += res.out_used;
                self.block_uncomp_bytes = std.math.add(u64, self.block_uncomp_bytes, res.out_used) catch return error.DataError;
                if (self.has_uncomp_size and self.block_uncomp_bytes > self.expected_uncomp_size) {
                    return error.DataError;
                }
            }
            return res.status == .finished;
        }

        // BCJ pipeline active: LZMA2 -> bcj_in_buf -> bcj_pipe -> out.
        while (true) {
            if (self.bcj_in_pos < self.bcj_in_len or self.lzma2_done) {
                if (out_pos.* < out.len) {
                    const bres = self.bcj_pipe.step(
                        self.bcj_in_buf[self.bcj_in_pos..self.bcj_in_len],
                        out[out_pos.*..],
                        self.lzma2_done,
                    );
                    self.bcj_in_pos += bres.in_used;
                    if (self.bcj_in_pos == self.bcj_in_len) {
                        self.bcj_in_pos = 0;
                        self.bcj_in_len = 0;
                    }
                    if (bres.out_used > 0) {
                        const produced_slice = out[out_pos.* .. out_pos.* + bres.out_used];
                        self.updateBlockCheck(produced_slice);
                        out_pos.* += bres.out_used;
                        self.block_uncomp_bytes = std.math.add(u64, self.block_uncomp_bytes, bres.out_used) catch return error.DataError;
                        if (self.has_uncomp_size and self.block_uncomp_bytes > self.expected_uncomp_size) {
                            return error.DataError;
                        }
                    }
                    if (self.lzma2_done and self.bcj_in_pos == self.bcj_in_len and !self.bcj_pipe.hasBuffered()) {
                        return true;
                    }
                    if (out_pos.* == out.len) return false;
                    if (bres.in_used > 0 or bres.out_used > 0) continue;
                } else {
                    return false;
                }
            }

            if (self.lzma2_done) {
                return self.bcj_in_pos == self.bcj_in_len and !self.bcj_pipe.hasBuffered();
            }
            if (out_pos.* == out.len) return false;

            // Pull next chunk from LZMA2 into bcj_in_buf.
            if (self.bcj_in_pos == self.bcj_in_len) {
                self.bcj_in_pos = 0;
                self.bcj_in_len = 0;
                const lres = self.lzma2_dec.step(in[in_pos.*..], &self.bcj_in_buf) catch return error.DataError;
                in_pos.* += lres.in_used;
                self.total_in += lres.in_used;
                self.block_comp_bytes = std.math.add(u64, self.block_comp_bytes, lres.in_used) catch return error.DataError;
                if (self.has_comp_size and self.block_comp_bytes > self.expected_comp_size) {
                    return error.DataError;
                }
                self.bcj_in_len = lres.out_used;
                if (lres.status == .finished) {
                    self.lzma2_done = true;
                }
                if (lres.in_used == 0 and lres.out_used == 0 and !self.lzma2_done) {
                    return false;
                }
                continue;
            }
            return false;
        }
    }

    fn updateBlockCheck(self: *Decoder, data: []const u8) void {
        switch (self.check_type) {
            .none => {},
            .crc32 => self.block_crc32.update(data),
            .crc64 => self.block_crc64.update(data),
        }
    }

    fn finishBlockData(self: *Decoder) Error!void {
        if (self.has_comp_size and self.block_comp_bytes != self.expected_comp_size) {
            return error.DataError;
        }
        if (self.has_uncomp_size and self.block_uncomp_bytes != self.expected_uncomp_size) {
            return error.DataError;
        }

        const unpadded_a = std.math.add(u64, self.block_header_size, self.block_comp_bytes) catch return error.DataError;
        const unpadded = std.math.add(u64, unpadded_a, @as(u64, self.check_type.byteLen())) catch return error.DataError;
        if (unpadded > vli.max_value or self.block_uncomp_bytes > vli.max_value) {
            return error.DataError;
        }
        hashRecord(&self.blocks_hash, unpadded, self.block_uncomp_bytes);
        self.block_count += 1;

        self.block_pad_rem = @intCast((4 - (self.block_comp_bytes & 3)) & 3);
        if (self.block_pad_rem > 0) {
            self.state = .block_padding;
        } else {
            self.hdr_pos = 0;
            self.hdr_len = self.check_type.byteLen();
            self.state = .block_check;
        }
    }

    fn verifyBlockCheck(self: *Decoder) Error!void {
        switch (self.check_type) {
            .none => {},
            .crc32 => {
                const want = std.mem.readInt(u32, self.hdr_buf[0..4], .little);
                if (want != self.block_crc32.final()) return error.CheckFailed;
            },
            .crc64 => {
                const want = std.mem.readInt(u64, self.hdr_buf[0..8], .little);
                if (want != self.block_crc64.final()) return error.CheckFailed;
            },
        }
    }

    fn startIndex(self: *Decoder) void {
        self.index_crc32 = crc.Crc32.init();
        self.index_crc32.updateByte(0x00);
        self.index_size = 1;
        self.index_records_expected = 0;
        self.index_records_seen = 0;
        self.index_vli.reset();
        self.index_hash = Sha256.init(.{});
        self.state = .index_count;
    }

    fn verifyIndexHashAndEnterPadding(self: *Decoder) Error!void {
        const expected_digest = self.blocks_hash.finalResult();
        const actual_digest = self.index_hash.finalResult();
        if (!std.mem.eql(u8, &expected_digest, &actual_digest)) {
            return error.DataError;
        }
        self.index_pad_rem = @intCast((4 - (self.index_size & 3)) & 3);
        if (self.index_pad_rem > 0) {
            self.state = .index_padding;
        } else {
            self.hdr_pos = 0;
            self.hdr_len = 4;
            self.state = .index_crc32;
        }
    }

    fn verifyStreamFooter(self: *Decoder) Error!void {
        const f = self.hdr_buf[0..stream_footer_len];
        const want_crc = std.mem.readInt(u32, f[0..4], .little);
        if (want_crc != crc.Crc32.hash(f[4..10])) return error.CheckFailed;
        if (f[10] != footer_magic[0] or f[11] != footer_magic[1]) return error.DataError;
        if (f[8] != self.stream_flags[0] or f[9] != self.stream_flags[1]) return error.DataError;

        const backward_raw = std.mem.readInt(u32, f[4..8], .little);
        const backward_size = (@as(u64, backward_raw) + 1) * 4;
        if (backward_size != self.index_size) return error.DataError;
    }
};

fn hashRecord(hasher: *Sha256, unpadded: u64, uncompressed: u64) void {
    var rec: [16]u8 = undefined;
    std.mem.writeInt(u64, rec[0..8], unpadded, .little);
    std.mem.writeInt(u64, rec[8..16], uncompressed, .little);
    hasher.update(&rec);
}

fn mapBudgetErr(e: budget_mod.Breach) Error {
    return switch (e) {
        error.InvalidLimits => error.InvalidLimits,
        error.OutputCapExceeded => error.OutputCapExceeded,
        error.RatioExceeded => error.RatioExceeded,
        error.IterationBudgetExceeded => error.IterationBudgetExceeded,
    };
}

test "stream: CheckType, magic, and initInPlace enforce fail-closed guards" {
    const testing = std.testing;
    try testing.expectEqual(@as(usize, 0), CheckType.none.byteLen());
    try testing.expectEqual(@as(usize, 4), CheckType.crc32.byteLen());
    try testing.expectEqual(@as(usize, 8), CheckType.crc64.byteLen());
    try testing.expectEqual(CheckType.crc32, try CheckType.fromNibble(0x01));
    try testing.expectEqual(CheckType.crc64, try CheckType.fromNibble(0x04));
    try testing.expectError(error.UnsupportedCheck, CheckType.fromNibble(0x0A));

    try testing.expect(magic(&stream_magic));
    try testing.expect(!magic(&.{ 0xFD, 0x37, 0x7A, 0x58, 0x5A }));
    try testing.expect(!magic(&.{ 0xFD, 0x37, 0x7A, 0x58, 0x5A, 0x01 }));

    var dec: Decoder = undefined;
    var tiny_dict: [64]u8 = undefined;
    try testing.expectError(error.InvalidDictBuffer, dec.initInPlace(&tiny_dict, .{}));

    var dict: [min_dict_len]u8 = undefined;
    try testing.expectError(error.InvalidLimits, dec.initInPlace(&dict, .{ .limits = .{ .max_output_bytes = 0 } }));
}

test "stream: Decoder rejects invalid magic and corrupted header CRC32" {
    const testing = std.testing;
    var dec: Decoder = undefined;
    var dict: [min_dict_len]u8 = undefined;
    var out: [16]u8 = undefined;

    try dec.initInPlace(&dict, .{});
    const bad_magic = [_]u8{ 0x00, 0x37, 0x7A, 0x58, 0x5A, 0x00, 0x00, 0x01, 0x69, 0x22, 0xDE, 0x36 };
    try testing.expectError(error.InvalidMagic, dec.step(&bad_magic, &out));

    try dec.initInPlace(&dict, .{});
    var bad_crc = [_]u8{ 0xFD, 0x37, 0x7A, 0x58, 0x5A, 0x00, 0x00, 0x01, 0x69, 0x22, 0xDE, 0x37 };
    try testing.expectError(error.DataError, dec.step(&bad_crc, &out));
}
