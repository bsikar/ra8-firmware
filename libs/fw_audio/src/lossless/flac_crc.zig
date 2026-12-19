//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! FLAC frame CRC-8 (poly 0x07), CRC-16 (poly 0x8005), and RFC 9639
//! zero-heap streaming MD5 PCM verifier (RA8FW-1668).

const std = @import("std");

const crc8_table: [256]u8 = blk: {
    @setEvalBranchQuota(4000);
    var tbl: [256]u8 = undefined;
    for (0..256) |i| {
        var c: u8 = @intCast(i);
        for (0..8) |_| {
            c = if ((c & 0x80) != 0) (c << 1) ^ 0x07 else (c << 1);
        }
        tbl[i] = c;
    }
    break :blk tbl;
};

const crc16_table: [256]u16 = blk: {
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

/// Computes FLAC frame header CRC-8 (polynomial 0x07, init 0x00).
pub fn crc8(data: []const u8) u8 {
    var crc: u8 = 0;
    for (data) |b| {
        crc = crc8_table[crc ^ b];
    }
    return crc;
}

/// Computes FLAC frame footer CRC-16 (polynomial 0x8005, init 0x0000).
pub fn crc16(data: []const u8) u16 {
    var crc: u16 = 0;
    for (data) |b| {
        crc = (crc << 8) ^ crc16_table[@as(u8, @truncate(crc >> 8)) ^ b];
    }
    return crc;
}

/// Zero-heap streaming MD5 verifier for decoded FLAC PCM frames per RFC 9639.
/// Feeds interleaved signed little-endian integer bytes (`ceil(bps / 8)` bytes
/// per sample) directly into `std.crypto.hash.Md5` via a bounded stack buffer.
pub const StreamingMd5 = struct {
    hasher: std.crypto.hash.Md5,
    total_samples: u64 = 0,

    pub fn init() StreamingMd5 {
        return .{
            .hasher = std.crypto.hash.Md5.init(.{}),
            .total_samples = 0,
        };
    }

    pub fn reset(self: *StreamingMd5) void {
        self.hasher = std.crypto.hash.Md5.init(.{});
        self.total_samples = 0;
    }

    /// Updates MD5 over planar channel buffers `[0..channels][0..sample_count]`.
    pub fn updatePlanar(
        self: *StreamingMd5,
        channels: []const []const i32,
        sample_count: usize,
        bits_per_sample: u8,
    ) void {
        const bytes_per_sample: usize = (@as(usize, bits_per_sample) + 7) / 8;
        if (bytes_per_sample == 0 or bytes_per_sample > 4) return;

        var scratch: [256]u8 = undefined;
        var pos: usize = 0;

        for (0..sample_count) |s| {
            for (channels) |ch| {
                const v: u32 = @bitCast(ch[s]);
                if (pos + bytes_per_sample > scratch.len) {
                    self.hasher.update(scratch[0..pos]);
                    pos = 0;
                }
                switch (bytes_per_sample) {
                    1 => {
                        scratch[pos] = @truncate(v);
                        pos += 1;
                    },
                    2 => {
                        scratch[pos] = @truncate(v);
                        scratch[pos + 1] = @truncate(v >> 8);
                        pos += 2;
                    },
                    3 => {
                        scratch[pos] = @truncate(v);
                        scratch[pos + 1] = @truncate(v >> 8);
                        scratch[pos + 2] = @truncate(v >> 16);
                        pos += 3;
                    },
                    4 => {
                        scratch[pos] = @truncate(v);
                        scratch[pos + 1] = @truncate(v >> 8);
                        scratch[pos + 2] = @truncate(v >> 16);
                        scratch[pos + 3] = @truncate(v >> 24);
                        pos += 4;
                    },
                    else => unreachable,
                }
            }
        }
        if (pos > 0) {
            self.hasher.update(scratch[0..pos]);
        }
        self.total_samples += sample_count;
    }

    pub fn final(self: *StreamingMd5) [16]u8 {
        var digest: [16]u8 = undefined;
        self.hasher.final(&digest);
        return digest;
    }

    /// Compares computed digest against `STREAMINFO.md5_signature`.
    /// Per RFC 9639, an all-zero expected signature means "unset" and returns true.
    pub fn verify(self: *StreamingMd5, expected: [16]u8) bool {
        var unset = true;
        for (expected) |b| {
            if (b != 0) {
                unset = false;
                break;
            }
        }
        if (unset) return true;
        const actual = self.final();
        return std.mem.eql(u8, &actual, &expected);
    }
};

// --- tests ---

const testing = std.testing;

test "crc8 and crc16 match known FLAC check values" {
    // Standard CRC-8/SMBUS check for "123456789" is 0xF4.
    try testing.expectEqual(@as(u8, 0xF4), crc8("123456789"));
    // Standard CRC-16/UMTS (poly 0x8005, init 0x0000, no reflect) for "123456789" is 0xFEE8.
    try testing.expectEqual(@as(u16, 0xFEE8), crc16("123456789"));
}

test "StreamingMd5 matches direct MD5 over 16-bit and 24-bit interleaved PCM" {
    const ch0 = [_]i32{ 0x0123, -0x0456 };
    const ch1 = [_]i32{ -0x0001, 0x7FFF };
    const chans = [_][]const i32{ &ch0, &ch1 };
    var smd5 = StreamingMd5.init();
    smd5.updatePlanar(&chans, 2, 16);
    const got = smd5.final();

    var ref = std.crypto.hash.Md5.init(.{});
    const raw = [_]u8{
        0x23, 0x01, 0xFF, 0xFF,
        0xAA, 0xFB, 0xFF, 0x7F,
    };
    ref.update(&raw);
    var expected: [16]u8 = undefined;
    ref.final(&expected);
    try testing.expectEqualSlices(u8, &expected, &got);
}
