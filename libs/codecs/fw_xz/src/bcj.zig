//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Streaming ARM (0x07) and ARM-Thumb (0x08) BCJ inverse filters for XZ
//! blocks (XZ File Format 1.2.1 section 5.3.1). Zero dynamic allocation;
//! supports arbitrary input/output chunk boundaries down to 1 byte, including
//! multi-filter chains up to 3 BCJ stages.

const std = @import("std");

pub const filter_id_arm: u64 = 0x07;
pub const filter_id_arm_thumb: u64 = 0x08;
pub const max_chain_filters: usize = 3;

pub const Kind = enum {
    arm,
    arm_thumb,
};

pub const Error = error{
    UnsupportedFilter,
    InvalidFilterProps,
};

/// Parse one BCJ filter's ID and property bytes (0 or 4 bytes).
pub fn parseFilter(id: u64, props: []const u8) Error!Stage {
    const kind: Kind = switch (id) {
        filter_id_arm => .arm,
        filter_id_arm_thumb => .arm_thumb,
        else => return error.UnsupportedFilter,
    };

    var start_offset: u32 = 0;
    if (props.len == 0) {
        start_offset = 0;
    } else if (props.len == 4) {
        start_offset = std.mem.readInt(u32, props[0..4], .little);
        const align_mask: u32 = switch (kind) {
            .arm => 3,
            .arm_thumb => 1,
        };
        if ((start_offset & align_mask) != 0) {
            return error.InvalidFilterProps;
        }
    } else {
        return error.InvalidFilterProps;
    }

    return .{
        .kind = kind,
        .pos = start_offset,
    };
}

/// Apply inverse BCJ transform in-place over `buf`, updating `pos`.
/// Returns the number of finalized bytes (`buf.len - returned <= 3`).
pub fn decodeInPlace(kind: Kind, pos: *u32, buf: []u8) usize {
    const now_pos = pos.*;
    switch (kind) {
        .arm => {
            var i: usize = 0;
            while (i + 4 <= buf.len) : (i += 4) {
                if (buf[i + 3] == 0xEB) {
                    var src: u32 = (@as(u32, buf[i + 2]) << 16) |
                        (@as(u32, buf[i + 1]) << 8) |
                        @as(u32, buf[i + 0]);
                    src <<= 2;
                    var dest: u32 = src -% (now_pos +% @as(u32, @truncate(i)) +% 8);
                    dest >>= 2;
                    buf[i + 2] = @truncate(dest >> 16);
                    buf[i + 1] = @truncate(dest >> 8);
                    buf[i + 0] = @truncate(dest);
                }
            }
            pos.* = now_pos +% @as(u32, @truncate(i));
            return i;
        },
        .arm_thumb => {
            var i: usize = 0;
            while (i + 4 <= buf.len) : (i += 2) {
                if ((buf[i + 1] & 0xF8) == 0xF0 and (buf[i + 3] & 0xF8) == 0xF8) {
                    const src: u32 = ((@as(u32, buf[i + 1] & 0x07) << 19) |
                        (@as(u32, buf[i + 0]) << 11) |
                        (@as(u32, buf[i + 3] & 0x07) << 8) |
                        @as(u32, buf[i + 2])) << 1;
                    const dest: u32 = (src -% (now_pos +% @as(u32, @truncate(i)) +% 4)) >> 1;
                    buf[i + 1] = 0xF0 | @as(u8, @truncate((dest >> 19) & 0x07));
                    buf[i + 0] = @truncate(dest >> 11);
                    buf[i + 3] = 0xF8 | @as(u8, @truncate((dest >> 8) & 0x07));
                    buf[i + 2] = @truncate(dest);
                    i += 2;
                }
            }
            pos.* = now_pos +% @as(u32, @truncate(i));
            return i;
        },
    }
}

/// One streaming BCJ stage with 4-byte lookahead & 4-byte ready queue.
pub const Stage = struct {
    kind: Kind = .arm,
    pos: u32 = 0,
    pending: [4]u8 = .{ 0, 0, 0, 0 },
    pending_len: u8 = 0,
    ready: [4]u8 = .{ 0, 0, 0, 0 },
    ready_pos: u8 = 0,
    ready_len: u8 = 0,

    pub fn hasBuffered(self: *const Stage) bool {
        return self.ready_pos < self.ready_len or self.pending_len > 0;
    }

    pub const StepResult = struct {
        in_used: usize,
        out_used: usize,
    };

    fn drainReady(self: *Stage, out: []u8) usize {
        const avail = self.ready_len - self.ready_pos;
        if (avail == 0 or out.len == 0) return 0;
        const n = @min(@as(usize, avail), out.len);
        @memcpy(out[0..n], self.ready[self.ready_pos .. self.ready_pos + n]);
        self.ready_pos += @intCast(n);
        if (self.ready_pos == self.ready_len) {
            self.ready_pos = 0;
            self.ready_len = 0;
        }
        return n;
    }

    /// Process bytes from `in` into `out`. When `eof` is true and `in` is
    /// fully consumed, any trailing `< 4` lookahead bytes are flushed verbatim.
    pub fn step(self: *Stage, in: []const u8, out: []u8, eof: bool) StepResult {
        var in_pos: usize = 0;
        var out_pos: usize = 0;

        while (out_pos < out.len) {
            if (self.ready_pos < self.ready_len) {
                out_pos += self.drainReady(out[out_pos..]);
                continue;
            }

            if (self.pending_len == 0 and (in.len - in_pos) >= 4 and (out.len - out_pos) >= 4) {
                const n = @min(in.len - in_pos, out.len - out_pos);
                @memcpy(out[out_pos .. out_pos + n], in[in_pos .. in_pos + n]);
                const converted = decodeInPlace(self.kind, &self.pos, out[out_pos .. out_pos + n]);
                const tail = n - converted;
                if (tail > 0) {
                    @memcpy(self.pending[0..tail], out[out_pos + converted .. out_pos + n]);
                    self.pending_len = @intCast(tail);
                }
                in_pos += n;
                out_pos += converted;
                continue;
            }

            if (self.pending_len < 4 and in_pos < in.len) {
                const need: usize = 4 - self.pending_len;
                const take = @min(need, in.len - in_pos);
                @memcpy(self.pending[self.pending_len .. self.pending_len + take], in[in_pos .. in_pos + take]);
                self.pending_len += @intCast(take);
                in_pos += take;
            }

            if (self.pending_len == 4) {
                const converted = decodeInPlace(self.kind, &self.pos, self.pending[0..4]);
                @memcpy(self.ready[0..converted], self.pending[0..converted]);
                self.ready_pos = 0;
                self.ready_len = @intCast(converted);
                const tail = 4 - converted;
                if (tail > 0) {
                    std.mem.copyForwards(u8, self.pending[0..tail], self.pending[converted..4]);
                }
                self.pending_len = @intCast(tail);
                continue;
            }

            if (eof and self.pending_len > 0) {
                const n = self.pending_len;
                @memcpy(self.ready[0..n], self.pending[0..n]);
                self.ready_pos = 0;
                self.ready_len = n;
                self.pos +%= n;
                self.pending_len = 0;
                continue;
            }

            break;
        }

        return .{ .in_used = in_pos, .out_used = out_pos };
    }
};

const InterBuf = struct {
    data: [64]u8 = undefined,
    pos: u8 = 0,
    len: u8 = 0,

    fn readable(self: *const InterBuf) []const u8 {
        return self.data[self.pos..self.len];
    }

    fn consume(self: *InterBuf, n: usize) void {
        self.pos += @intCast(n);
        if (self.pos == self.len) {
            self.pos = 0;
            self.len = 0;
        }
    }

    fn writable(self: *InterBuf) []u8 {
        if (self.pos > 0 and self.pos < self.len) {
            const rem = self.len - self.pos;
            std.mem.copyForwards(u8, self.data[0..rem], self.data[self.pos..self.len]);
            self.pos = 0;
            self.len = rem;
        } else if (self.pos == self.len) {
            self.pos = 0;
            self.len = 0;
        }
        return self.data[self.len..];
    }

    fn produce(self: *InterBuf, n: usize) void {
        self.len += @intCast(n);
    }

    fn isEmpty(self: *const InterBuf) bool {
        return self.pos == self.len;
    }
};

/// Pipeline of 0..3 BCJ filters applied in reverse header order on LZMA2 output.
/// `stages[0]` is innermost (closest to LZMA2); `stages[count - 1]` is outermost.
pub const Pipeline = struct {
    stages: [max_chain_filters]Stage = .{ .{}, .{}, .{} },
    inter: [max_chain_filters - 1]InterBuf = .{ .{}, .{} },
    count: u8 = 0,

    pub fn reset(self: *Pipeline) void {
        self.count = 0;
        for (&self.inter) |*b| {
            b.pos = 0;
            b.len = 0;
        }
    }

    pub fn isEmpty(self: *const Pipeline) bool {
        return self.count == 0;
    }

    /// Check whether any stage or inter-stage buffer holds unflushed bytes.
    pub fn hasBuffered(self: *const Pipeline) bool {
        var i: usize = 0;
        while (i < self.count) : (i += 1) {
            if (self.stages[i].hasBuffered()) return true;
            if (i + 1 < self.count and !self.inter[i].isEmpty()) return true;
        }
        return false;
    }

    /// Run `in` through all active BCJ stages into `out`.
    pub fn step(self: *Pipeline, in: []const u8, out: []u8, eof: bool) Stage.StepResult {
        if (self.count == 0) {
            const n = @min(in.len, out.len);
            if (n > 0) @memcpy(out[0..n], in[0..n]);
            return .{ .in_used = n, .out_used = n };
        }
        if (self.count == 1) {
            return self.stages[0].step(in, out, eof);
        }

        var in_pos: usize = 0;
        var out_pos: usize = 0;

        while (out_pos < out.len) {
            var progressed = false;

            var idx: usize = self.count;
            while (idx > 0) {
                idx -= 1;
                const stage_eof = self.upstreamDone(idx, in_pos == in.len and eof);
                if (idx + 1 == self.count) {
                    const src = self.inter[idx - 1].readable();
                    const r = self.stages[idx].step(src, out[out_pos..], stage_eof);
                    self.inter[idx - 1].consume(r.in_used);
                    out_pos += r.out_used;
                    if (r.in_used > 0 or r.out_used > 0) progressed = true;
                } else if (idx == 0) {
                    const dst = self.inter[0].writable();
                    const r = self.stages[0].step(in[in_pos..], dst, stage_eof);
                    in_pos += r.in_used;
                    self.inter[0].produce(r.out_used);
                    if (r.in_used > 0 or r.out_used > 0) progressed = true;
                } else {
                    const src = self.inter[idx - 1].readable();
                    const dst = self.inter[idx].writable();
                    const r = self.stages[idx].step(src, dst, stage_eof);
                    self.inter[idx - 1].consume(r.in_used);
                    self.inter[idx].produce(r.out_used);
                    if (r.in_used > 0 or r.out_used > 0) progressed = true;
                }
            }

            if (!progressed) break;
        }

        return .{ .in_used = in_pos, .out_used = out_pos };
    }

    fn upstreamDone(self: *const Pipeline, idx: usize, input_eof: bool) bool {
        if (!input_eof) return false;
        var k: usize = 0;
        while (k < idx) : (k += 1) {
            if (self.stages[k].hasBuffered()) return false;
            if (!self.inter[k].isEmpty()) return false;
        }
        return true;
    }
};

test "bcj: parseFilter validates filter IDs, prop lengths, and alignment" {
    const testing = std.testing;
    const arm_zero = try parseFilter(filter_id_arm, &.{});
    try testing.expectEqual(Kind.arm, arm_zero.kind);
    try testing.expectEqual(@as(u32, 0), arm_zero.pos);

    const thumb_off = try parseFilter(filter_id_arm_thumb, &.{ 0x06, 0x00, 0x00, 0x00 });
    try testing.expectEqual(Kind.arm_thumb, thumb_off.kind);
    try testing.expectEqual(@as(u32, 6), thumb_off.pos);

    try testing.expectError(error.UnsupportedFilter, parseFilter(0x09, &.{}));
    try testing.expectError(error.InvalidFilterProps, parseFilter(filter_id_arm, &.{ 0x00, 0x00 }));
    try testing.expectError(error.InvalidFilterProps, parseFilter(filter_id_arm, &.{ 0x02, 0x00, 0x00, 0x00 }));
    try testing.expectError(error.InvalidFilterProps, parseFilter(filter_id_arm_thumb, &.{ 0x01, 0x00, 0x00, 0x00 }));
}

test "bcj: ARM and ARM-Thumb decodeInPlace and Stage flush buffered tails" {
    const testing = std.testing;
    // ARM BL (0xEB) at pos 0x100 with absolute target 0x120 -> relative ((0x120 - (0x100 + 8)) >> 2) = 6.
    var arm_pos: u32 = 0x100;
    const abs_imm: u32 = 0x120 >> 2;
    var arm_buf = [_]u8{
        @truncate(abs_imm),
        @truncate(abs_imm >> 8),
        @truncate(abs_imm >> 16),
        0xEB,
        0x99, // trailing 1 byte left unfinalized
    };
    const done = decodeInPlace(.arm, &arm_pos, &arm_buf);
    try testing.expectEqual(@as(usize, 4), done);
    try testing.expectEqual(@as(u32, 0x104), arm_pos);
    try testing.expectEqualSlices(u8, &.{ 0x06, 0x00, 0x00, 0xEB }, arm_buf[0..4]);

    // Streaming Stage fed byte-by-byte produces identical bytes and flushes tail on EOF.
    var st = try parseFilter(filter_id_arm, &.{ 0x00, 0x01, 0x00, 0x00 });
    const raw_in = [_]u8{ @truncate(abs_imm), @truncate(abs_imm >> 8), @truncate(abs_imm >> 16), 0xEB, 0x99 };
    var out: [8]u8 = undefined;
    var out_n: usize = 0;
    for (raw_in) |b| {
        const step_res = st.step(&.{b}, out[out_n..], false);
        out_n += step_res.out_used;
    }
    try testing.expect(st.hasBuffered());
    const eof_res = st.step(&.{}, out[out_n..], true);
    out_n += eof_res.out_used;
    try testing.expect(!st.hasBuffered());
    try testing.expectEqualSlices(u8, &.{ 0x06, 0x00, 0x00, 0xEB, 0x99 }, out[0..out_n]);
}
