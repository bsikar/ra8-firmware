//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Compact 2-bit-per-block Bad-Block Table (BBT) with factory bad-block
//! tracking, runtime bad-block retirement, and atomic persistent serialization.

const types = @import("types.zig");
const Error = types.Error;

/// Per-physical-block health status encoded in 2 bits.
pub const BlockHealth = enum(u2) {
    good = 0,
    factory_bad = 1,
    runtime_bad = 2,
    reserved = 3,
};

/// Persistent BBT image header magic ("LXBT").
pub const bbt_magic: u32 = 0x4C58_4254;
pub const bbt_version: u16 = 1;
pub const bbt_header_bytes: usize = 20;

/// Caller-backed 2-bit packed Bad-Block Table.
///
/// Memory footprint is `ceil(total_blocks / 4)` bytes (e.g. 256 bytes for
/// 1024 blocks, 4 KiB for 16384 blocks) with zero dynamic allocation.
pub const BadBlockTable = struct {
    storage: []u8,
    total_blocks: u32,
    generation: u32 = 0,

    pub fn requiredBytes(total_blocks: u32) usize {
        return (@as(usize, total_blocks) + 3) / 4;
    }

    pub fn serializedBytes(total_blocks: u32) usize {
        return bbt_header_bytes + requiredBytes(total_blocks);
    }

    /// Initialize a clean BBT (all blocks `.good`) over caller-provided storage.
    pub fn init(storage: []u8, total_blocks: u32) Error!BadBlockTable {
        if (total_blocks == 0) return Error.InvalidGeometry;
        const needed = requiredBytes(total_blocks);
        if (storage.len < needed) return Error.BufferTooSmall;
        @memset(storage[0..needed], 0);
        return .{
            .storage = storage[0..needed],
            .total_blocks = total_blocks,
            .generation = 0,
        };
    }

    pub fn reset(self: *BadBlockTable) void {
        @memset(self.storage, 0);
        self.generation = 0;
    }

    pub fn get(self: *const BadBlockTable, block: u32) BlockHealth {
        if (block >= self.total_blocks) return .factory_bad;
        const byte_idx: usize = block >> 2;
        const shift: u3 = @intCast((block & 3) * 2);
        const raw: u2 = @truncate(self.storage[byte_idx] >> shift);
        return @fromBackingInt(@intCast(raw));
    }

    pub fn set(self: *BadBlockTable, block: u32, health: BlockHealth) Error!void {
        if (block >= self.total_blocks) return Error.OutOfRange;
        const byte_idx: usize = block >> 2;
        const shift: u3 = @intCast((block & 3) * 2);
        const mask: u8 = @as(u8, 0x03) << shift;
        self.storage[byte_idx] = (self.storage[byte_idx] & ~mask) | (@as(u8, @backingInt(health)) << shift);
    }

    pub fn isUsable(self: *const BadBlockTable, block: u32) bool {
        return self.get(block) == .good;
    }

    pub fn isBad(self: *const BadBlockTable, block: u32) bool {
        const h = self.get(block);
        return h == .factory_bad or h == .runtime_bad;
    }

    pub fn isFactoryBad(self: *const BadBlockTable, block: u32) bool {
        return self.get(block) == .factory_bad;
    }

    pub fn markFactoryBad(self: *BadBlockTable, block: u32) Error!void {
        try self.set(block, .factory_bad);
    }

    pub fn markRuntimeBad(self: *BadBlockTable, block: u32) Error!void {
        if (block >= self.total_blocks) return Error.OutOfRange;
        // Never downgrade a factory-bad block.
        if (self.get(block) == .factory_bad) return;
        try self.set(block, .runtime_bad);
        self.generation +%= 1;
    }

    pub fn markReserved(self: *BadBlockTable, block: u32) Error!void {
        if (block >= self.total_blocks) return Error.OutOfRange;
        if (self.isBad(block)) return Error.BadBlock;
        try self.set(block, .reserved);
    }

    pub fn countGood(self: *const BadBlockTable) u32 {
        var count: u32 = 0;
        var b: u32 = 0;
        while (b < self.total_blocks) : (b += 1) {
            if (self.get(b) == .good) count += 1;
        }
        return count;
    }

    pub fn countBad(self: *const BadBlockTable) u32 {
        var count: u32 = 0;
        var b: u32 = 0;
        while (b < self.total_blocks) : (b += 1) {
            if (self.isBad(b)) count += 1;
        }
        return count;
    }

    /// Serialize BBT with magic, version, generation, total_blocks, and CRC32.
    ///
    /// Layout (little-endian):
    /// [0..4] magic ("LXBT")
    /// [4..6] version (1)
    /// [6..8] reserved (0)
    /// [8..12] total_blocks
    /// [12..16] generation
    /// [16..20] crc32 over [0..16] || payload
    /// [20..] 2-bit packed block status array
    pub fn serialize(self: *const BadBlockTable, out: []u8) Error!usize {
        const total_len = serializedBytes(self.total_blocks);
        if (out.len < total_len) return Error.BufferTooSmall;

        types.writeU32Le(out[0..4], bbt_magic);
        types.writeU16Le(out[4..6], bbt_version);
        types.writeU16Le(out[6..8], 0);
        types.writeU32Le(out[8..12], self.total_blocks);
        types.writeU32Le(out[12..16], self.generation);
        @memcpy(out[bbt_header_bytes..total_len], self.storage);

        var hasher = types.Crc32Hasher{};
        hasher.update(out[0..16]);
        hasher.update(out[bbt_header_bytes..total_len]);
        types.writeU32Le(out[16..20], hasher.final());
        return total_len;
    }

    /// Validate and load a serialized BBT image into `self`.
    /// Preserves any existing `factory_bad` markers already observed on flash.
    pub fn deserialize(self: *BadBlockTable, image: []const u8) Error!u32 {
        const total_len = serializedBytes(self.total_blocks);
        if (image.len < total_len) return Error.CorruptMetadata;
        if (types.readU32Le(image[0..4]) != bbt_magic) return Error.CorruptMetadata;
        if (types.readU16Le(image[4..6]) != bbt_version) return Error.CorruptMetadata;
        if (types.readU32Le(image[8..12]) != self.total_blocks) return Error.CorruptMetadata;

        var hasher = types.Crc32Hasher{};
        hasher.update(image[0..16]);
        hasher.update(image[bbt_header_bytes..total_len]);
        const expected_crc = types.readU32Le(image[16..20]);
        if (hasher.final() != expected_crc) return Error.CorruptMetadata;

        const gen = types.readU32Le(image[12..16]);
        const payload = image[bbt_header_bytes..total_len];
        var b: u32 = 0;
        while (b < self.total_blocks) : (b += 1) {
            const byte_idx: usize = b >> 2;
            const shift: u3 = @intCast((b & 3) * 2);
            const loaded: BlockHealth = @fromBackingInt(@intCast(@as(u2, @truncate(payload[byte_idx] >> shift))));
            if (self.get(b) == .factory_bad) continue;
            try self.set(b, loaded);
        }
        self.generation = gen;
        return gen;
    }
};

test "BadBlockTable tracks health transitions and roundtrips serialization" {
    const testing = @import("std").testing;
    try testing.expectEqual(@as(usize, 4), BadBlockTable.requiredBytes(16));
    var raw: [4]u8 = @splat(0);
    var bbt = try BadBlockTable.init(&raw, 16);
    try testing.expectEqual(@as(u32, 16), bbt.countGood());
    try testing.expectEqual(@as(u32, 0), bbt.countBad());

    try bbt.markFactoryBad(2);
    try bbt.markRuntimeBad(5);
    try testing.expect(bbt.isFactoryBad(2) and bbt.isBad(2) and !bbt.isUsable(2));
    try testing.expect(bbt.isBad(5) and !bbt.isFactoryBad(5));
    try testing.expectEqual(@as(u32, 14), bbt.countGood());
    try testing.expectEqual(@as(u32, 2), bbt.countBad());

    var img: [32]u8 = @splat(0);
    const n = try bbt.serialize(&img);
    try testing.expectEqual(BadBlockTable.serializedBytes(16), n);

    var raw2: [4]u8 = @splat(0);
    var bbt2 = try BadBlockTable.init(&raw2, 16);
    _ = try bbt2.deserialize(img[0..n]);
    try testing.expectEqual(BlockHealth.factory_bad, bbt2.get(2));
    try testing.expectEqual(BlockHealth.runtime_bad, bbt2.get(5));
}
