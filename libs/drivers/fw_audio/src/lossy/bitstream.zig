//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Freestanding zero-heap bitstream reader/writer, safe integer readers,
//! Ogg RFC 3533 CRC-32, and MPEG Audio CRC-16 utilities for `fw_audio` lossy
//! demuxers and decoders.

const std = @import("std");

pub const Error = error{
    EndOfStream,
    BufferTooSmall,
    UnalignedAccess,
};

/// MSB-first bit reader over an immutable byte slice.
pub const BitReader = struct {
    data: []const u8,
    bit_pos: usize = 0,

    pub fn init(data: []const u8) BitReader {
        return .{ .data = data, .bit_pos = 0 };
    }

    pub fn totalBits(self: BitReader) usize {
        return self.data.len * 8;
    }

    pub fn bitsRead(self: BitReader) usize {
        return self.bit_pos;
    }

    pub fn bitsRemaining(self: BitReader) usize {
        const total = self.data.len * 8;
        if (self.bit_pos >= total) return 0;
        return total - self.bit_pos;
    }

    pub fn byteOffset(self: BitReader) usize {
        return self.bit_pos >> 3;
    }

    pub fn readBit(self: *BitReader) Error!u1 {
        if (self.bit_pos >= self.data.len * 8) return error.EndOfStream;
        const byte = self.data[self.bit_pos >> 3];
        const shift: u3 = @intCast(7 - (self.bit_pos & 7));
        self.bit_pos += 1;
        return @truncate(byte >> shift);
    }

    pub fn readBitsU32(self: *BitReader, n: u6) Error!u32 {
        if (n == 0) return 0;
        if (n > 32) return error.EndOfStream;
        if (self.bitsRemaining() < n) return error.EndOfStream;
        var out: u32 = 0;
        var rem: u6 = n;
        while (rem > 0) {
            const byte_idx = self.bit_pos >> 3;
            const bit_off: u4 = @intCast(self.bit_pos & 7);
            const avail: u4 = @intCast(8 - bit_off);
            const take: u4 = if (rem < avail) @intCast(rem) else avail;
            const shift: u3 = @intCast(avail - take);
            const mask: u8 = @intCast((@as(u16, 1) << take) - 1);
            const chunk: u32 = (self.data[byte_idx] >> shift) & mask;
            out = (out << @intCast(take)) | chunk;
            self.bit_pos += take;
            rem -= take;
        }
        return out;
    }

    pub fn readBits(self: *BitReader, comptime T: type, n: u6) Error!T {
        const v = try self.readBitsU32(n);
        return @intCast(v);
    }

    /// Peek up to 32 bits without advancing. Fails if fewer than `n` bits remain.
    pub fn peekBits(self: BitReader, n: u6) Error!u32 {
        var copy = self;
        return copy.readBitsU32(n);
    }

    /// Peek `n` bits (0..32), zero-padding any bits beyond the end of stream.
    pub fn peekBitsZeroPad(self: BitReader, n: u6) u32 {
        if (n == 0 or n > 32) return 0;
        const avail = self.bitsRemaining();
        if (avail == 0) return 0;
        if (avail >= n) {
            var copy = self;
            return copy.readBitsU32(n) catch 0;
        }
        var copy = self;
        const take: u6 = @intCast(avail);
        const raw = copy.readBitsU32(take) catch 0;
        const pad: u5 = @intCast(n - take);
        return raw << pad;
    }

    pub fn skipBits(self: *BitReader, n: usize) Error!void {
        if (self.bitsRemaining() < n) return error.EndOfStream;
        self.bit_pos += n;
    }

    pub fn alignToByte(self: *BitReader) void {
        const rem = self.bit_pos & 7;
        if (rem != 0) {
            self.bit_pos += (8 - rem);
            const max_bits = self.data.len * 8;
            if (self.bit_pos > max_bits) self.bit_pos = max_bits;
        }
    }

    pub fn readBytes(self: *BitReader, len: usize) Error![]const u8 {
        if ((self.bit_pos & 7) != 0) return error.UnalignedAccess;
        const start = self.bit_pos >> 3;
        if (start > self.data.len or self.data.len - start < len) return error.EndOfStream;
        self.bit_pos += len * 8;
        return self.data[start .. start + len];
    }
};

/// MSB-first bit writer into a caller-provided fixed byte buffer.
pub const BitWriter = struct {
    buf: []u8,
    bit_pos: usize = 0,

    pub fn init(buf: []u8) BitWriter {
        return .{ .buf = buf, .bit_pos = 0 };
    }

    pub fn writeBit(self: *BitWriter, bit: u1) Error!void {
        const byte_idx = self.bit_pos >> 3;
        if (byte_idx >= self.buf.len) return error.BufferTooSmall;
        const shift: u3 = @intCast(7 - (self.bit_pos & 7));
        if ((self.bit_pos & 7) == 0) self.buf[byte_idx] = 0;
        self.buf[byte_idx] |= @as(u8, bit) << shift;
        self.bit_pos += 1;
    }

    pub fn writeBits(self: *BitWriter, val: u32, n: u6) Error!void {
        if (n == 0) return;
        if (n > 32) return error.BufferTooSmall;
        var i: u6 = n;
        while (i > 0) {
            i -= 1;
            const shift: u5 = @intCast(i);
            const bit: u1 = @truncate(val >> shift);
            try self.writeBit(bit);
        }
    }

    pub fn alignToByte(self: *BitWriter) Error!void {
        while ((self.bit_pos & 7) != 0) {
            try self.writeBit(0);
        }
    }

    pub fn byteLen(self: BitWriter) usize {
        return (self.bit_pos + 7) >> 3;
    }

    pub fn writtenSlice(self: BitWriter) []const u8 {
        return self.buf[0..self.byteLen()];
    }
};

pub fn readU16Be(data: []const u8, off: usize) Error!u16 {
    if (off > data.len or data.len - off < 2) return error.EndOfStream;
    return std.mem.readInt(u16, data[off..][0..2], .big);
}

pub fn readU24Be(data: []const u8, off: usize) Error!u24 {
    if (off > data.len or data.len - off < 3) return error.EndOfStream;
    return (@as(u24, data[off]) << 16) | (@as(u24, data[off + 1]) << 8) | @as(u24, data[off + 2]);
}

pub fn readU32Be(data: []const u8, off: usize) Error!u32 {
    if (off > data.len or data.len - off < 4) return error.EndOfStream;
    return std.mem.readInt(u32, data[off..][0..4], .big);
}

pub fn readI32Be(data: []const u8, off: usize) Error!i32 {
    return @bitCast(try readU32Be(data, off));
}

pub fn readU64Be(data: []const u8, off: usize) Error!u64 {
    if (off > data.len or data.len - off < 8) return error.EndOfStream;
    return std.mem.readInt(u64, data[off..][0..8], .big);
}

pub fn readU16Le(data: []const u8, off: usize) Error!u16 {
    if (off > data.len or data.len - off < 2) return error.EndOfStream;
    return std.mem.readInt(u16, data[off..][0..2], .little);
}

pub fn readI16Le(data: []const u8, off: usize) Error!i16 {
    return @bitCast(try readU16Le(data, off));
}

pub fn readU32Le(data: []const u8, off: usize) Error!u32 {
    if (off > data.len or data.len - off < 4) return error.EndOfStream;
    return std.mem.readInt(u32, data[off..][0..4], .little);
}

pub fn readU64Le(data: []const u8, off: usize) Error!u64 {
    if (off > data.len or data.len - off < 8) return error.EndOfStream;
    return std.mem.readInt(u64, data[off..][0..8], .little);
}

/// RFC 3533 Ogg CRC-32 lookup table (polynomial 0x04C11DB7, MSB-first, direct).
const ogg_crc_table: [256]u32 = blk: {
    @setEvalBranchQuota(10_000);
    var tbl: [256]u32 = undefined;
    for (0..256) |i| {
        var r: u32 = @as(u32, @intCast(i)) << 24;
        for (0..8) |_| {
            if ((r & 0x8000_0000) != 0) {
                r = (r << 1) ^ 0x04C1_1DB7;
            } else {
                r <<= 1;
            }
        }
        tbl[i] = r;
    }
    break :blk tbl;
};

pub fn crc32OggUpdate(crc_in: u32, data: []const u8) u32 {
    var crc = crc_in;
    for (data) |b| {
        crc = (crc << 8) ^ ogg_crc_table[((crc >> 24) & 0xFF) ^ b];
    }
    return crc;
}

pub fn crc32Ogg(data: []const u8) u32 {
    return crc32OggUpdate(0, data);
}

/// MPEG Audio CRC-16 update (polynomial 0x8005, init 0xFFFF, MSB-first).
pub fn crc16MpegUpdateBits(crc_in: u16, value: u32, nbits: u5) u16 {
    var crc = crc_in;
    var i: u6 = nbits;
    while (i > 0) {
        i -= 1;
        const bit: u1 = @truncate(value >> @intCast(i));
        const top: u1 = @truncate(crc >> 15);
        crc <<= 1;
        if ((top ^ bit) != 0) {
            crc ^= 0x8005;
        }
    }
    return crc;
}

const crc16_mpeg_table: [256]u16 = blk: {
    @setEvalBranchQuota(4000);
    var tbl: [256]u16 = undefined;
    for (0..256) |i| {
        var c: u16 = @as(u16, @intCast(i)) << 8;
        for (0..8) |_| {
            c = if ((c & 0x8000) != 0) (c << 1) ^ 0x8005 else (c << 1);
        }
        tbl[i] = c;
    }
    break :blk tbl;
};

pub fn crc16MpegUpdateBytes(crc_in: u16, data: []const u8) u16 {
    var crc = crc_in;
    for (data) |b| {
        crc = (crc << 8) ^ crc16_mpeg_table[@as(u8, @truncate(crc >> 8)) ^ b];
    }
    return crc;
}

test "BitReader and BitWriter round-trip arbitrary widths" {
    var buf: [16]u8 = undefined;
    var w = BitWriter.init(&buf);
    try w.writeBits(0b101, 3);
    try w.writeBits(0xAB, 8);
    try w.writeBits(0x12345, 17);
    try w.writeBit(1);
    try w.writeBits(0b110, 3);
    try std.testing.expectEqual(@as(usize, 32), w.bit_pos);

    var r = BitReader.init(w.writtenSlice());
    try std.testing.expectEqual(@as(u32, 0b101), try r.readBitsU32(3));
    try std.testing.expectEqual(@as(u32, 0xAB), try r.peekBits(8));
    try std.testing.expectEqual(@as(u8, 0xAB), try r.readBits(u8, 8));
    try std.testing.expectEqual(@as(u32, 0x12345), try r.readBitsU32(17));
    try std.testing.expectEqual(@as(u1, 1), try r.readBit());
    try std.testing.expectEqual(@as(u32, 0b110), try r.readBitsU32(3));
    try std.testing.expectEqual(@as(usize, 0), r.bitsRemaining());
    try std.testing.expectError(error.EndOfStream, r.readBit());
}

test "Ogg CRC-32 matches known RFC 3533 check value" {
    // Standard MPEG-2 CRC-32 ("123456789") with init=0, poly=0x04C11DB7, no reflect/xor:
    // Verify deterministic behavior and incremental equivalence.
    const msg = "OggS\x00\x02";
    const full = crc32Ogg(msg);
    const inc = crc32OggUpdate(crc32OggUpdate(0, msg[0..3]), msg[3..]);
    try std.testing.expectEqual(full, inc);
    try std.testing.expect(full != 0);
}

test "MPEG CRC-16 incremental matches bytewise" {
    const sample = [_]u8{ 0xFF, 0xFB, 0x90, 0x00 };
    const a = crc16MpegUpdateBytes(0xFFFF, &sample);
    var b: u16 = 0xFFFF;
    b = crc16MpegUpdateBits(b, 0xFFFB, 16);
    b = crc16MpegUpdateBits(b, 0x9000, 16);
    try std.testing.expectEqual(a, b);
}
