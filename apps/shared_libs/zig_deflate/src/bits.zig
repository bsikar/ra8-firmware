//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! LSB-first bit reader and bounded bit writer for RFC 1951 DEFLATE streams.
//! Zero-heap, freestanding, supports arbitrary byte-chunked streaming resume.

const std = @import("std");

/// Streaming LSB-first bit buffer holding up to 64 buffered bits.
pub const BitReader = struct {
    buf: u64 = 0,
    count: u7 = 0,

    pub fn init() BitReader {
        return .{};
    }

    pub fn reset(self: *BitReader) void {
        self.buf = 0;
        self.count = 0;
    }

    /// Pull bytes from `src[pos.*..]` until at least 56 bits are buffered or input runs out.
    pub inline fn fill(self: *BitReader, src: []const u8, pos: *usize) void {
        while (self.count <= 56 and pos.* < src.len) {
            const b: u64 = src[pos.*];
            self.buf |= b << @as(u6, @intCast(self.count));
            self.count += 8;
            pos.* += 1;
        }
    }

    /// Peek `n` low bits (caller must ensure `self.count >= n`).
    pub inline fn peekBits(self: BitReader, n: u5) u32 {
        if (n == 0) return 0;
        const mask: u64 = (@as(u64, 1) << n) - 1;
        return @intCast(self.buf & mask);
    }

    /// Discard `n` low bits (caller must ensure `self.count >= n`).
    pub inline fn consumeBits(self: *BitReader, n: u6) void {
        if (n == 0) return;
        self.buf >>= n;
        self.count -= @as(u7, n);
    }

    /// Ensure at least `n` bits are buffered from `src`, returning them if available.
    pub fn readBits(self: *BitReader, src: []const u8, pos: *usize, n: u5) ?u32 {
        if (n == 0) return 0;
        if (self.count < n) {
            self.fill(src, pos);
            if (self.count < n) return null;
        }
        const val = self.peekBits(n);
        self.consumeBits(@as(u6, n));
        return val;
    }

    /// Discard 0..7 bits so the remaining buffered bit count is a multiple of 8.
    pub fn alignToByte(self: *BitReader) void {
        const drop: u6 = @intCast(self.count & 7);
        if (drop != 0) {
            self.buf >>= drop;
            self.count -= @as(u7, drop);
        }
    }

    /// Read byte-aligned bytes from any buffered whole bytes first, then `src[pos.*..]`.
    /// Caller must call `alignToByte()` before reading stored block payloads.
    pub fn readAlignedBytes(self: *BitReader, src: []const u8, pos: *usize, dst: []u8) usize {
        var written: usize = 0;
        while (written < dst.len and self.count >= 8) {
            dst[written] = @truncate(self.buf);
            self.buf >>= 8;
            self.count -= 8;
            written += 1;
        }
        if (written < dst.len and pos.* < src.len) {
            const avail = src.len - pos.*;
            const take = @min(dst.len - written, avail);
            @memcpy(dst[written .. written + take], src[pos.* .. pos.* + take]);
            pos.* += take;
            written += take;
        }
        return written;
    }

    /// Return whole over-fetched bytes back to `pos.*` without discarding sub-byte bits
    /// or any extra whole bytes that could not be rewound below zero.
    pub fn returnWholeBytes(self: *BitReader, pos: *usize) void {
        const whole_bytes: usize = @intCast(self.count >> 3);
        const rewind = @min(whole_bytes, pos.*);
        pos.* -= rewind;
        const sub_bits: u7 = @intCast(self.count & 7);
        const keep_bytes = whole_bytes - rewind;
        const new_count: u7 = @intCast(keep_bytes * 8 + sub_bits);
        self.count = new_count;
        if (new_count == 0) {
            self.buf = 0;
        } else if (new_count < 64) {
            const sh: u6 = @intCast(new_count);
            self.buf &= (@as(u64, 1) << sh) - 1;
        }
    }

    /// After a DEFLATE stream terminates, align to the next byte boundary and return
    /// any whole over-fetched bytes back to `pos.*` so container trailers can be read.
    pub fn returnUnusedBytes(self: *BitReader, pos: *usize) void {
        self.alignToByte();
        self.returnWholeBytes(pos);
    }
};

/// Bounded LSB-first bit writer emitting into a caller-provided slice.
pub const BitWriter = struct {
    dst: []u8,
    pos: usize = 0,
    buf: u64 = 0,
    count: u7 = 0,

    pub const Error = error{OutputTooSmall};

    pub fn init(dst: []u8) BitWriter {
        return .{ .dst = dst };
    }

    /// Total number of bits buffered + already flushed (useful for alignment math).
    pub fn bitOffsetInByte(self: BitWriter) u3 {
        return @intCast(self.count & 7);
    }

    /// Append `n` low bits of `val` (0..32 bits) in LSB-first order.
    pub fn writeBits(self: *BitWriter, val: u32, n: u6) Error!void {
        if (n == 0) return;
        const masked: u64 = if (n == 32)
            @as(u64, val)
        else
            @as(u64, val) & ((@as(u64, 1) << n) - 1);

        self.buf |= masked << @as(u6, @intCast(self.count));
        self.count += @as(u7, n);

        while (self.count >= 8) {
            if (self.pos >= self.dst.len) return error.OutputTooSmall;
            self.dst[self.pos] = @truncate(self.buf);
            self.pos += 1;
            self.buf >>= 8;
            self.count -= 8;
        }
    }

    /// Pad with 0 bits to the next byte boundary and flush.
    pub fn alignToByte(self: *BitWriter) Error!void {
        if (self.count > 0) {
            if (self.pos >= self.dst.len) return error.OutputTooSmall;
            self.dst[self.pos] = @truncate(self.buf);
            self.pos += 1;
            self.buf = 0;
            self.count = 0;
        }
    }

    /// Write raw byte-aligned bytes (caller should call `alignToByte()` first).
    pub fn writeBytesAligned(self: *BitWriter, bytes: []const u8) Error!void {
        try self.alignToByte();
        if (bytes.len > self.dst.len - self.pos) return error.OutputTooSmall;
        @memcpy(self.dst[self.pos .. self.pos + bytes.len], bytes);
        self.pos += bytes.len;
    }

    /// Flush any partial final byte (padded with zero bits) and return bytes written.
    pub fn finish(self: *BitWriter) Error!usize {
        try self.alignToByte();
        return self.pos;
    }
};

/// Reverse the lowest `bit_len` bits of `code` (1..15) for LSB-first DEFLATE emission.
pub inline fn reverseBits(code: u16, bit_len: u5) u16 {
    const rev16: u16 = @bitReverse(code);
    const shift: u4 = @intCast(16 - @as(u5, bit_len));
    return rev16 >> shift;
}
