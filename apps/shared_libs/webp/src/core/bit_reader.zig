//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Bitstream readers for WebP:
//! - LsbBitReader: LSB-first bit reader for VP8L lossless bitstreams.
//! - BoolDecoder:  RFC 6386 boolean arithmetic entropy decoder for VP8 lossy.

const std = @import("std");

pub const BitError = error{
    UnexpectedEof,
};

/// LSB-first bit reader for VP8L.
/// Peeking past the end of `data` zero-pads safely so fixed-width Huffman
/// table lookups at the final bits of a stream never spuriously fail; actually
/// consuming bits past the end of `data` returns `error.UnexpectedEof`.
pub const LsbBitReader = struct {
    data: []const u8,
    pos: usize = 0,
    val: u64 = 0,
    bit_count: u8 = 0,
    total_bits: u64,
    bits_read: u64 = 0,

    pub fn init(data: []const u8) LsbBitReader {
        var r = LsbBitReader{
            .data = data,
            .total_bits = @as(u64, data.len) * 8,
        };
        r.fill();
        return r;
    }

    pub inline fn fill(self: *LsbBitReader) void {
        while (self.bit_count <= 56 and self.pos < self.data.len) {
            self.val |= @as(u64, self.data[self.pos]) << @intCast(self.bit_count);
            self.pos += 1;
            self.bit_count += 8;
        }
    }

    pub inline fn peekBits(self: *LsbBitReader, n: u6) u32 {
        if (n == 0) return 0;
        if (self.bit_count < n) self.fill();
        const mask: u64 = (@as(u64, 1) << n) - 1;
        return @intCast(self.val & mask);
    }

    pub inline fn consumeBits(self: *LsbBitReader, n: u6) BitError!void {
        if (n == 0) return;
        const next_read = self.bits_read + @as(u64, n);
        if (next_read > self.total_bits) return error.UnexpectedEof;
        if (self.bit_count < n) self.fill();
        self.val >>= n;
        if (self.bit_count >= n) {
            self.bit_count -= n;
        } else {
            self.bit_count = 0;
        }
        self.bits_read = next_read;
    }

    pub inline fn readBits(self: *LsbBitReader, n: u6) BitError!u32 {
        if (n == 0) return 0;
        const v = self.peekBits(n);
        try self.consumeBits(n);
        return v;
    }

    pub inline fn readBit(self: *LsbBitReader) BitError!u1 {
        return @intCast(try self.readBits(1));
    }

    pub fn isEof(self: *const LsbBitReader) bool {
        return self.bits_read >= self.total_bits;
    }
};

/// RFC 6386 Section 7.3 boolean arithmetic entropy decoder for VP8.
pub const BoolDecoder = struct {
    data: []const u8,
    pos: usize = 0,
    value: u32 = 0,
    range: u32 = 255,
    bit_count: u8 = 8,
    overread_bytes: usize = 0,

    pub fn init(data: []const u8) BitError!BoolDecoder {
        if (data.len == 0) return error.UnexpectedEof;
        var bd = BoolDecoder{
            .data = data,
            .pos = 0,
            .range = 255,
            .bit_count = 8,
            .overread_bytes = 0,
        };
        const b0: u32 = bd.nextByte();
        const b1: u32 = bd.nextByte();
        bd.value = (b0 << 8) | b1;
        return bd;
    }

    inline fn nextByte(self: *BoolDecoder) u8 {
        if (self.pos < self.data.len) {
            const b = self.data[self.pos];
            self.pos += 1;
            return b;
        }
        self.overread_bytes += 1;
        return 0;
    }

    pub inline fn checkOverflow(self: *const BoolDecoder) BitError!void {
        // Initial 2-byte preload can be drained at exact partition end;
        // consuming further zero-padded bytes signals a truncated partition.
        if (self.overread_bytes > 4) return error.UnexpectedEof;
    }

    pub inline fn readBool(self: *BoolDecoder, prob: u8) u1 {
        const split: u32 = 1 + (((self.range - 1) * @as(u32, prob)) >> 8);
        const big_split: u32 = split << 8;
        var bit: u1 = 0;
        if (self.value >= big_split) {
            self.range -= split;
            self.value -= big_split;
            bit = 1;
        } else {
            self.range = split;
            bit = 0;
        }
        while (self.range < 128) {
            self.value <<= 1;
            self.range <<= 1;
            self.bit_count -= 1;
            if (self.bit_count == 0) {
                self.bit_count = 8;
                self.value |= self.nextByte();
            }
        }
        return bit;
    }

    pub inline fn readFlag(self: *BoolDecoder) bool {
        return self.readBool(128) != 0;
    }

    pub fn readLit(self: *BoolDecoder, comptime n: u5) u32 {
        var v: u32 = 0;
        var i: u5 = n;
        while (i > 0) {
            i -= 1;
            v = (v << 1) | @as(u32, self.readBool(128));
        }
        return v;
    }

    pub fn readSigned(self: *BoolDecoder, comptime n: u5) i32 {
        const v: i32 = @intCast(self.readLit(n));
        return if (self.readFlag()) -v else v;
    }

    pub fn readTree(self: *BoolDecoder, tree: []const i8, probs: []const u8) u8 {
        var idx: i8 = 0;
        while (true) {
            const p = probs[@intCast(@as(u8, @intCast(idx)) >> 1)];
            const b = self.readBool(p);
            idx = tree[@intCast(@as(usize, @intCast(idx)) + @as(usize, b))];
            if (idx <= 0) return @intCast(-idx);
        }
    }
};
