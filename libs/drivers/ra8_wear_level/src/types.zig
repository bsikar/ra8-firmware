//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Shared types, error set, CRC helpers, and pluggable ECC/spare hooks
//! (including a freestanding 256-byte Hamming SEC-DED `SoftwareEcc` codec).

const std = @import("std");

/// Unified error set for NOR/NAND wear-leveling stores, BBT, and flash drivers.
pub const Error = error{
    InvalidConfig,
    InvalidGeometry,
    NotFormatted,
    NotOpen,
    OutOfRange,
    SectorNotFound,
    NoFreeSpace,
    BadBlock,
    EccUncorrectable,
    EraseVerifyFailed,
    DriverError,
    CorruptMetadata,
    BufferTooSmall,
    PowerLoss,
};

/// Outcome of an ECC verification/correction pass.
pub const EccStatus = enum(u8) {
    ok = 0,
    corrected = 1,
    uncorrectable = 2,
};

/// Result returned by `EccHook.verifyAndCorrect`.
pub const EccResult = struct {
    status: EccStatus = .ok,
    bit_flips: u32 = 0,
};

/// Pluggable ECC / spare-area hook interface.
///
/// Allows hardware ECC (e.g. NAND controller BCH/Hamming) or software ECC
/// (`SoftwareEcc`) to encode parity into the spare/OOB slice on write and
/// verify/correct payload bytes on read.
pub const EccHook = struct {
    ctx: ?*anyopaque = null,
    /// Number of spare bytes required per page/sector payload.
    spare_bytes: u16,
    encodeFn: *const fn (ctx: ?*anyopaque, data: []const u8, spare_out: []u8) Error!void,
    verifyAndCorrectFn: *const fn (ctx: ?*anyopaque, data: []u8, spare_in: []const u8) Error!EccResult,

    pub fn encode(self: EccHook, data: []const u8, spare_out: []u8) Error!void {
        if (spare_out.len < self.spare_bytes) return Error.BufferTooSmall;
        return self.encodeFn(self.ctx, data, spare_out[0..self.spare_bytes]);
    }

    pub fn verifyAndCorrect(self: EccHook, data: []u8, spare_in: []const u8) Error!EccResult {
        if (spare_in.len < self.spare_bytes) return Error.BufferTooSmall;
        return self.verifyAndCorrectFn(self.ctx, data, spare_in[0..self.spare_bytes]);
    }
};

/// Aggregate health and wear-leveling telemetry for a NOR or NAND store.
pub const WearStats = struct {
    total_blocks: u32 = 0,
    good_blocks: u32 = 0,
    bad_blocks: u32 = 0,
    free_blocks: u32 = 0,
    usable_sectors: u64 = 0,
    mapped_sectors: u64 = 0,
    min_erase_count: u32 = 0,
    max_erase_count: u32 = 0,
    avg_erase_count: u32 = 0,
    total_erases: u64 = 0,
    total_writes: u64 = 0,
    total_reads: u64 = 0,
    reclaim_count: u64 = 0,
    static_wear_moves: u64 = 0,
    ecc_corrections: u64 = 0,
    ecc_failures: u64 = 0,
    scrub_count: u64 = 0,

    pub fn wearSpread(self: WearStats) u32 {
        return self.max_erase_count -| self.min_erase_count;
    }
};

/// IEEE 802.3 CRC32 over an arbitrary byte slice.
pub fn crc32(data: []const u8) u32 {
    return std.hash.Crc32.hash(data);
}

/// Streaming IEEE 802.3 CRC32 helper for multi-part headers/payloads.
pub const Crc32Hasher = struct {
    inner: std.hash.Crc32 = std.hash.Crc32.init(),

    pub fn update(self: *Crc32Hasher, bytes: []const u8) void {
        self.inner.update(bytes);
    }

    pub fn final(self: *Crc32Hasher) u32 {
        return self.inner.final();
    }
};

const crc16_ccitt_table: [256]u16 = blk: {
    @setEvalBranchQuota(4000);
    var table: [256]u16 = undefined;
    for (0..256) |i| {
        var crc: u16 = @as(u16, @intCast(i)) << 8;
        for (0..8) |_| {
            if ((crc & 0x8000) != 0) {
                crc = (crc << 1) ^ 0x1021;
            } else {
                crc <<= 1;
            }
        }
        table[i] = crc;
    }
    break :blk table;
};

/// CRC16-CCITT (poly 0x1021, init 0xFFFF) for compact NAND OOB headers.
pub fn crc16Ccitt(data: []const u8) u16 {
    var crc: u16 = 0xFFFF;
    for (data) |byte| {
        const idx: u8 = @truncate((crc >> 8) ^ byte);
        crc = (crc << 8) ^ crc16_ccitt_table[idx];
    }
    return crc;
}

pub fn readU16Le(buf: []const u8) u16 {
    return std.mem.readInt(u16, buf[0..2], .little);
}

pub fn readU32Le(buf: []const u8) u32 {
    return std.mem.readInt(u32, buf[0..4], .little);
}

pub fn readU64Le(buf: []const u8) u64 {
    return std.mem.readInt(u64, buf[0..8], .little);
}

pub fn writeU16Le(buf: []u8, value: u16) void {
    std.mem.writeInt(u16, buf[0..2], value, .little);
}

pub fn writeU32Le(buf: []u8, value: u32) void {
    std.mem.writeInt(u32, buf[0..4], value, .little);
}

pub fn writeU64Le(buf: []u8, value: u64) void {
    std.mem.writeInt(u64, buf[0..8], value, .little);
}

/// Returns true iff every byte in `buf` equals `0xFF` (erased flash).
pub fn isAllErased(buf: []const u8) bool {
    for (buf) |b| {
        if (b != 0xFF) return false;
    }
    return true;
}

/// Built-in freestanding Hamming SEC-DED software ECC codec.
///
/// Uses 3 parity bytes per 256-byte chunk (11 odd + 11 even bit-index parities):
/// - Corrects any 1-bit error per 256-byte chunk (in data or parity).
/// - Detects any 2-bit error per 256-byte chunk as `.uncorrectable`.
pub const SoftwareEcc = struct {
    pub const chunk_bytes: usize = 256;
    pub const parity_per_chunk: usize = 3;

    pub fn requiredSpareBytes(data_len: usize) usize {
        const chunks = (data_len + chunk_bytes - 1) / chunk_bytes;
        return chunks * parity_per_chunk;
    }

    pub fn hook(data_len: usize) EccHook {
        return .{
            .ctx = null,
            .spare_bytes = @intCast(requiredSpareBytes(data_len)),
            .encodeFn = encodeHook,
            .verifyAndCorrectFn = verifyHook,
        };
    }

    fn computeChunkParity(chunk: []const u8) [3]u8 {
        var p_odd: u16 = 0;
        var p_even: u16 = 0;

        for (chunk, 0..) |byte, byte_idx| {
            var bit_idx: u3 = 0;
            while (true) {
                const bit: u1 = @truncate(byte >> bit_idx);
                if (bit == 1) {
                    const pos: u11 = @intCast((byte_idx << 3) | bit_idx);
                    p_odd ^= pos;
                    p_even ^= (~pos) & 0x7FF;
                }
                if (bit_idx == 7) break;
                bit_idx += 1;
            }
        }

        // Pack 11-bit p_odd (bits 0..10) and 11-bit p_even (bits 11..21) into 3 bytes.
        // Invert all bits so all-zero data produces 0xFF? No, store raw XOR 0xFFFFFF
        // so erased flash (0xFF) matches 0xFF data naturally!
        const packed24: u24 = (@as(u24, p_odd) & 0x7FF) | ((@as(u24, p_even) & 0x7FF) << 11);
        return .{
            @truncate(packed24),
            @truncate(packed24 >> 8),
            @truncate(packed24 >> 16),
        };
    }

    pub fn encodeSlice(data: []const u8, spare_out: []u8) Error!void {
        const needed = requiredSpareBytes(data.len);
        if (spare_out.len < needed) return Error.BufferTooSmall;
        var off: usize = 0;
        var sp: usize = 0;
        while (off < data.len) : ({
            off += chunk_bytes;
            sp += parity_per_chunk;
        }) {
            const end = @min(off + chunk_bytes, data.len);
            const parity = computeChunkParity(data[off..end]);
            @memcpy(spare_out[sp .. sp + 3], &parity);
        }
    }

    pub fn verifyAndCorrectSlice(data: []u8, spare_in: []const u8) Error!EccResult {
        const needed = requiredSpareBytes(data.len);
        if (spare_in.len < needed) return Error.BufferTooSmall;
        var total_flips: u32 = 0;
        var off: usize = 0;
        var sp: usize = 0;
        while (off < data.len) : ({
            off += chunk_bytes;
            sp += parity_per_chunk;
        }) {
            const end = @min(off + chunk_bytes, data.len);
            const chunk = data[off..end];
            const calc = computeChunkParity(chunk);
            const stored = spare_in[sp .. sp + 3];

            const calc24: u24 = @as(u24, calc[0]) | (@as(u24, calc[1]) << 8) | (@as(u24, calc[2]) << 16);
            const stored24: u24 = @as(u24, stored[0]) | (@as(u24, stored[1]) << 8) | (@as(u24, stored[2]) << 16);
            const diff24: u24 = calc24 ^ stored24;
            if (diff24 == 0) continue;

            // Upper 2 unused bits (22..23) must be zero unless parity itself corrupted.
            const d_odd: u11 = @truncate(diff24 & 0x7FF);
            const d_even: u11 = @truncate((diff24 >> 11) & 0x7FF);
            const d_unused: u2 = @truncate(diff24 >> 22);

            if (d_unused == 0 and (d_odd ^ d_even) == 0x7FF) {
                // Single-bit flip in data at bit position `d_odd`.
                const byte_i: usize = d_odd >> 3;
                const bit_i: u3 = @truncate(d_odd & 7);
                if (byte_i >= chunk.len) {
                    return .{ .status = .uncorrectable, .bit_flips = 2 };
                }
                chunk[byte_i] ^= (@as(u8, 1) << bit_i);
                total_flips += 1;
            } else if (@popCount(diff24) == 1) {
                // Single-bit flip in parity bytes only; data is clean.
                total_flips += 1;
            } else {
                return .{ .status = .uncorrectable, .bit_flips = 2 };
            }
        }
        return .{
            .status = if (total_flips == 0) .ok else .corrected,
            .bit_flips = total_flips,
        };
    }

    fn encodeHook(_: ?*anyopaque, data: []const u8, spare_out: []u8) Error!void {
        return encodeSlice(data, spare_out);
    }

    fn verifyHook(_: ?*anyopaque, data: []u8, spare_in: []const u8) Error!EccResult {
        return verifyAndCorrectSlice(data, spare_in);
    }
};

test "ra8_wear_level types CRC, endian helpers, and erased detection" {
    const testing = std.testing;
    try testing.expectEqual(@as(u32, 0xCBF43926), crc32("123456789"));
    try testing.expectEqual(@as(u16, 0x29B1), crc16Ccitt("123456789"));
    var buf: [8]u8 = @splat(0xFF);
    try testing.expect(isAllErased(&buf));
    writeU16Le(buf[0..2], 0xCAFE);
    try testing.expectEqual(@as(u16, 0xCAFE), readU16Le(buf[0..2]));
    try testing.expect(!isAllErased(&buf));
    writeU32Le(buf[0..4], 0x1234_5678);
    try testing.expectEqual(@as(u32, 0x1234_5678), readU32Le(buf[0..4]));
    writeU64Le(&buf, 0x0102_0304_0506_0708);
    try testing.expectEqual(@as(u64, 0x0102_0304_0506_0708), readU64Le(&buf));
}
