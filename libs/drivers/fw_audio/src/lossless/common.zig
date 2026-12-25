//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Shared freestanding, zero-heap primitives for `fw_audio` lossless decoders:
//! error taxonomy, MSB-first bit reader, bounds-checked endian readers,
//! zigzag decoding, IEEE 754 80-bit extended float decoding, and stream types.

const std = @import("std");

/// Unified error set across all lossless container parsers and codecs.
pub const LosslessError = error{
    InvalidMagic,
    InvalidHeader,
    InvalidBlockType,
    InvalidFrameSync,
    InvalidSampleRate,
    InvalidChannelCount,
    InvalidBitDepth,
    InvalidBlockSize,
    InvalidSubframe,
    InvalidResidual,
    InvalidRiceParam,
    InvalidSeekTable,
    InvalidChunk,
    InvalidCookie,
    InvalidFormat,
    InvalidMetadata,
    UnsupportedFormat,
    UnsupportedCompression,
    UnexpectedEof,
    BufferTooSmall,
    CrcMismatch,
    Md5Mismatch,
    SeekOutOfRange,
    Overflow,
};

/// Kernel execution path for DSP/synthesis stages that have both scalar
/// reference and Helium MVE-friendly `@Vector` implementations.
pub const KernelMode = enum {
    auto,
    scalar,
    vector,
};

/// Bit ordering within a byte for 1-bit DSD streams.
pub const BitOrder = enum {
    msb_first,
    lsb_first,
};

/// Standard channel role tags normalized across FLAC, WAV/RF64, ALAC, and DSD.
pub const ChannelRole = enum(u8) {
    mono = 0,
    front_left = 1,
    front_right = 2,
    front_center = 3,
    lfe = 4,
    back_left = 5,
    back_right = 6,
    side_left = 7,
    side_right = 8,
    unknown = 255,
};

/// Generic seek point mapping sample index to stream byte offset.
pub const SeekPoint = struct {
    sample_offset: u64,
    byte_offset: u64,
    frame_samples: u16,
};

/// Zero-copy MSB-first bit reader with strict overflow-free bounds checks.
pub const BitReader = struct {
    data: []const u8,
    bit_pos: usize = 0,

    pub fn init(data: []const u8) BitReader {
        return .{ .data = data, .bit_pos = 0 };
    }

    pub fn totalBits(self: BitReader) usize {
        return self.data.len * 8;
    }

    pub fn bitsRemaining(self: BitReader) usize {
        const total = self.totalBits();
        if (self.bit_pos >= total) return 0;
        return total - self.bit_pos;
    }

    pub fn bytePos(self: BitReader) usize {
        return self.bit_pos / 8;
    }

    pub fn isByteAligned(self: BitReader) bool {
        return (self.bit_pos & 7) == 0;
    }

    pub fn alignToByte(self: *BitReader) void {
        const rem = self.bit_pos & 7;
        if (rem != 0) {
            self.bit_pos += 8 - rem;
        }
    }

    /// Aligns to the next byte boundary while verifying all skipped padding bits are zero.
    pub fn alignToByteZeroChecked(self: *BitReader) LosslessError!void {
        const rem = self.bit_pos & 7;
        if (rem == 0) return;
        const pad_bits: u6 = @intCast(8 - rem);
        const pad = try self.readBits(pad_bits);
        if (pad != 0) return error.InvalidFrameSync;
    }

    pub fn skipBits(self: *BitReader, count: usize) LosslessError!void {
        if (count > self.bitsRemaining()) return error.UnexpectedEof;
        self.bit_pos += count;
    }

    pub fn readBit(self: *BitReader) LosslessError!u1 {
        if (self.bitsRemaining() == 0) return error.UnexpectedEof;
        const byte_idx = self.bit_pos >> 3;
        const bit_in_byte: u3 = @intCast(7 - (self.bit_pos & 7));
        self.bit_pos += 1;
        return @truncate(self.data[byte_idx] >> bit_in_byte);
    }

    /// Reads 0..32 bits MSB-first into a `u32`.
    pub fn readBits(self: *BitReader, count: u6) LosslessError!u32 {
        if (count == 0) return 0;
        if (count > 32) return error.InvalidHeader;
        if (count > self.bitsRemaining()) return error.UnexpectedEof;

        var rem: usize = count;
        var acc: u32 = 0;

        while (rem > 0) {
            const byte_idx = self.bit_pos >> 3;
            const bit_off: usize = self.bit_pos & 7;
            const avail: usize = 8 - bit_off;
            const take: usize = @min(rem, avail);
            const shift: u3 = @intCast(avail - take);
            const mask: u8 = if (take == 8) 0xFF else (@as(u8, 1) << @intCast(take)) - 1;
            const chunk: u32 = (self.data[byte_idx] >> shift) & mask;

            if (take == 32) {
                acc = chunk;
            } else {
                acc = (acc << @intCast(take)) | chunk;
            }
            self.bit_pos += take;
            rem -= take;
        }
        return acc;
    }

    /// Peeks 0..32 bits without advancing the cursor.
    pub fn peekBits(self: BitReader, count: u6) LosslessError!u32 {
        var copy = self;
        return copy.readBits(count);
    }

    /// Reads 0..64 bits MSB-first into a `u64`.
    pub fn readBitsU64(self: *BitReader, count: u7) LosslessError!u64 {
        if (count == 0) return 0;
        if (count > 64) return error.InvalidHeader;
        if (count <= 32) return @as(u64, try self.readBits(@intCast(count)));
        const hi_bits: u6 = @intCast(count - 32);
        const hi: u64 = try self.readBits(hi_bits);
        const lo: u64 = try self.readBits(32);
        return (hi << 32) | lo;
    }

    /// Reads 1..32 signed two's-complement bits MSB-first and sign-extends to `i32`.
    pub fn readSignedBits(self: *BitReader, count: u6) LosslessError!i32 {
        if (count == 0 or count > 32) return error.InvalidBitDepth;
        const raw = try self.readBits(count);
        return signExtend32(raw, count);
    }

    /// Counts leading 0 bits terminated by a single 1 bit (FLAC Rice unary code).
    pub fn readUnaryZeros(self: *BitReader, max_zeros: u32) LosslessError!u32 {
        var zeros: u32 = 0;
        while (true) {
            if (self.bitsRemaining() == 0) return error.UnexpectedEof;
            if ((self.bit_pos & 7) == 0) {
                const b = self.data[self.bit_pos >> 3];
                if (b == 0) {
                    if (zeros + 8 > max_zeros) return error.InvalidResidual;
                    zeros += 8;
                    self.bit_pos += 8;
                    continue;
                }
                const lz: u32 = @clz(b);
                if (zeros + lz > max_zeros) return error.InvalidResidual;
                zeros += lz;
                self.bit_pos += lz + 1;
                return zeros;
            }
            const bit = try self.readBit();
            if (bit == 1) return zeros;
            zeros += 1;
            if (zeros > max_zeros) return error.InvalidResidual;
        }
    }

    /// Counts consecutive 1 bits up to `max_ones`. If fewer than `max_ones`
    /// ones are found, consumes the terminating 0 bit. If `max_ones` ones
    /// are read, stops immediately without consuming another bit (ALAC spec).
    pub fn readUnaryOnesLimited(self: *BitReader, max_ones: u32) LosslessError!u32 {
        var ones: u32 = 0;
        while (ones < max_ones) {
            const bit = try self.readBit();
            if (bit == 0) return ones;
            ones += 1;
        }
        return ones;
    }

    /// Reads an aligned slice of bytes without copying.
    pub fn readAlignedBytes(self: *BitReader, len: usize) LosslessError![]const u8 {
        if (!self.isByteAligned()) return error.InvalidHeader;
        const start = self.bytePos();
        if (len > self.data.len - start) return error.UnexpectedEof;
        self.bit_pos += len * 8;
        return self.data[start .. start + len];
    }
};

/// Sign-extends an `N`-bit two's-complement integer (`1 <= bits <= 32`) to `i32`.
pub fn signExtend32(raw: u32, bits: u6) i32 {
    if (bits == 0) return 0;
    if (bits >= 32) return @bitCast(raw);
    const shift: u5 = @intCast(32 - bits);
    const signed: i32 = @bitCast(raw << shift);
    return signed >> shift;
}

/// Decodes FLAC/ALAC zigzag-mapped unsigned residual into signed `i32` without overflow.
pub fn zigzagDecode(u: u32) i32 {
    const half: i32 = @bitCast(u >> 1);
    const sign: i32 = -%@as(i32, @intCast(u & 1));
    return half ^ sign;
}

/// Encodes a signed `i32` into unsigned zigzag form (used by helpers/tests).
pub fn zigzagEncode(s: i32) u32 {
    const ux: u32 = @bitCast(s);
    const sign: u32 = @bitCast(s >> 31);
    return (ux << 1) ^ sign;
}

pub fn readBeU16(data: []const u8, off: usize) LosslessError!u16 {
    if (off > data.len or data.len - off < 2) return error.UnexpectedEof;
    return std.mem.readInt(u16, data[off..][0..2], .big);
}

pub fn readBeU24(data: []const u8, off: usize) LosslessError!u32 {
    if (off > data.len or data.len - off < 3) return error.UnexpectedEof;
    return (@as(u32, data[off]) << 16) | (@as(u32, data[off + 1]) << 8) | @as(u32, data[off + 2]);
}

pub fn readBeU32(data: []const u8, off: usize) LosslessError!u32 {
    if (off > data.len or data.len - off < 4) return error.UnexpectedEof;
    return std.mem.readInt(u32, data[off..][0..4], .big);
}

pub fn readBeU64(data: []const u8, off: usize) LosslessError!u64 {
    if (off > data.len or data.len - off < 8) return error.UnexpectedEof;
    return std.mem.readInt(u64, data[off..][0..8], .big);
}

pub fn readLeU16(data: []const u8, off: usize) LosslessError!u16 {
    if (off > data.len or data.len - off < 2) return error.UnexpectedEof;
    return std.mem.readInt(u16, data[off..][0..2], .little);
}

pub fn readLeU24(data: []const u8, off: usize) LosslessError!u32 {
    if (off > data.len or data.len - off < 3) return error.UnexpectedEof;
    return @as(u32, data[off]) | (@as(u32, data[off + 1]) << 8) | (@as(u32, data[off + 2]) << 16);
}

pub fn readLeU32(data: []const u8, off: usize) LosslessError!u32 {
    if (off > data.len or data.len - off < 4) return error.UnexpectedEof;
    return std.mem.readInt(u32, data[off..][0..4], .little);
}

pub fn readLeU64(data: []const u8, off: usize) LosslessError!u64 {
    if (off > data.len or data.len - off < 8) return error.UnexpectedEof;
    return std.mem.readInt(u64, data[off..][0..8], .little);
}

/// Decodes a big-endian 80-bit IEEE 754 extended-precision float (used in AIFF
/// `COMM` sample rates) into a rounded integer Hz value using pure integer math.
pub fn decodeExtended80(bytes: [10]u8) LosslessError!u32 {
    const sign_exp = std.mem.readInt(u16, bytes[0..2], .big);
    if ((sign_exp & 0x8000) != 0) return error.InvalidSampleRate;
    const exp_raw: i32 = @intCast(sign_exp & 0x7FFF);
    const mantissa = std.mem.readInt(u64, bytes[2..10], .big);
    if (exp_raw == 0 and mantissa == 0) return error.InvalidSampleRate;
    if (exp_raw == 0x7FFF) return error.InvalidSampleRate;

    const exp: i32 = exp_raw - 16383;
    if (exp < 0 or exp > 31) return error.InvalidSampleRate;

    const shift: u6 = @intCast(63 - exp);
    var val: u64 = mantissa >> shift;
    if (shift > 0) {
        const half: u64 = @as(u64, 1) << (shift - 1);
        if ((mantissa & half) != 0) val += 1;
    }
    if (val == 0 or val > std.math.maxInt(u32)) return error.InvalidSampleRate;
    return @intCast(val);
}

/// Case-insensitive ASCII slice comparison (used for Vorbis comments / tags).
pub fn eqlAsciiIgnoreCase(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    for (a, b) |ca, cb| {
        const la = if (ca >= 'A' and ca <= 'Z') ca + 32 else ca;
        const lb = if (cb >= 'A' and cb <= 'Z') cb + 32 else cb;
        if (la != lb) return false;
    }
    return true;
}

/// Clamps an `i64` to the signed 32-bit range.
pub inline fn clampI32(v: i64) i32 {
    if (v > std.math.maxInt(i32)) return std.math.maxInt(i32);
    if (v < std.math.minInt(i32)) return std.math.minInt(i32);
    return @intCast(v);
}

const testing = std.testing;

test "BitReader reads mixed widths, signed values, and unary codes" {
    const bytes = [_]u8{ 0b1011_0100, 0b0001_1110, 0b0000_0000, 0b0010_1010 };
    var br = BitReader.init(&bytes);
    try testing.expectEqual(@as(u32, 0b1011), try br.readBits(4));
    try testing.expectEqual(@as(i32, 2), try br.readSignedBits(3));
    try testing.expectEqual(@as(u1, 0), try br.readBit());
    try testing.expect(br.isByteAligned());
    try testing.expectEqual(@as(u32, 3), try br.readUnaryZeros(16));
    try testing.expectEqual(@as(u32, 3), try br.readUnaryOnesLimited(9));
    try testing.expectEqual(@as(u32, 10), try br.readUnaryZeros(16));
    try testing.expectEqual(@as(u32, 0b01010), try br.readBits(5));
    try testing.expectEqual(@as(usize, 0), br.bitsRemaining());
}

test "signExtend32 and zigzag round-trip extremes" {
    try testing.expectEqual(@as(i32, -1), signExtend32(0x1F, 5));
    try testing.expectEqual(@as(i32, 15), signExtend32(0x0F, 5));
    try testing.expectEqual(@as(i32, -128), signExtend32(0x80, 8));
    try testing.expectEqual(@as(i32, 0), zigzagDecode(0));
    try testing.expectEqual(@as(i32, -1), zigzagDecode(1));
    try testing.expectEqual(@as(i32, 1), zigzagDecode(2));
    try testing.expectEqual(@as(i32, -2), zigzagDecode(3));
    try testing.expectEqual(std.math.minInt(i32), zigzagDecode(0xFFFF_FFFF));
    try testing.expectEqual(std.math.maxInt(i32), zigzagDecode(0xFFFF_FFFE));
}

test "decodeExtended80 decodes standard AIFF sample rates" {
    try testing.expectEqual(@as(u32, 44100), try decodeExtended80(.{ 0x40, 0x0E, 0xAC, 0x44, 0, 0, 0, 0, 0, 0 }));
    try testing.expectEqual(@as(u32, 48000), try decodeExtended80(.{ 0x40, 0x0E, 0xBB, 0x80, 0, 0, 0, 0, 0, 0 }));
    try testing.expectEqual(@as(u32, 96000), try decodeExtended80(.{ 0x40, 0x0F, 0xBB, 0x80, 0, 0, 0, 0, 0, 0 }));
    try testing.expectEqual(@as(u32, 192000), try decodeExtended80(.{ 0x40, 0x10, 0xBB, 0x80, 0, 0, 0, 0, 0, 0 }));
}

test "adversarial: signExtend32 handles bits == 0 without u5 cast panic" {
    try std.testing.expectEqual(@as(i32, 0), signExtend32(0x1234, 0));
}
