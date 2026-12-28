//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Public Zig API root for `ra8_wear_level`: first-party freestanding
//! NOR/NAND flash wear-leveling block storage (`RA8FW-1611`).

pub const types = @import("types.zig");
pub const bbt = @import("bbt.zig");
pub const wear = @import("wear.zig");
pub const nor = @import("nor.zig");
pub const nand = @import("nand.zig");
pub const adapter = @import("lx_adapter.zig");

pub const Error = types.Error;
pub const EccHook = types.EccHook;
pub const SoftwareEcc = types.SoftwareEcc;
pub const WearStats = types.WearStats;

pub const BadBlockTable = bbt.BadBlockTable;
pub const BlockUsage = wear.BlockUsage;

pub const NorStore = nor.NorStore;
pub const NorDriver = nor.NorDriver;
pub const NorConfig = nor.NorConfig;
pub const NorBuffers = nor.NorBuffers;
pub const NorBlockMeta = nor.NorBlockMeta;
pub const SectorCacheEntry = nor.SectorCacheEntry;

pub const NandStore = nand.NandStore;
pub const NandDriver = nand.NandDriver;
pub const NandConfig = nand.NandConfig;
pub const NandBuffers = nand.NandBuffers;

pub const BlockBackend = adapter.BlockBackend;
pub const Capacity = adapter.Capacity;

test {
    _ = unit_tests;
}

const unit_tests = struct {
    const std = @import("std");
    const lx = @import("root.zig");

    test "SoftwareEcc corrects every single-bit flip in 512-byte sector and parity" {
        var orig: [512]u8 = undefined;
        for (&orig, 0..) |*b, i| b.* = @truncate((i * 73) ^ 0x5A);

        const hook = lx.SoftwareEcc.hook(orig.len);
        try std.testing.expectEqual(@as(u16, 6), hook.spare_bytes);

        var spare: [6]u8 = undefined;
        try hook.encode(&orig, &spare);

        // Clean verify: 0 bit flips.
        var work = orig;
        const clean = try hook.verifyAndCorrect(&work, &spare);
        try std.testing.expectEqual(types.EccStatus.ok, clean.status);
        try std.testing.expectEqual(@as(u32, 0), clean.bit_flips);

        // Exhaustively flip every single bit in the 512-byte data payload.
        for (0..orig.len) |byte_i| {
            for (0..8) |bit_i| {
                work = orig;
                work[byte_i] ^= (@as(u8, 1) << @intCast(bit_i));
                const res = try hook.verifyAndCorrect(&work, &spare);
                try std.testing.expectEqual(types.EccStatus.corrected, res.status);
                try std.testing.expectEqual(@as(u32, 1), res.bit_flips);
                try std.testing.expectEqualSlices(u8, &orig, &work);
            }
        }

        // Flip every single bit in the 6-byte ECC parity area (data stays clean).
        for (0..spare.len) |sp_i| {
            for (0..8) |bit_i| {
                var bad_spare = spare;
                bad_spare[sp_i] ^= (@as(u8, 1) << @intCast(bit_i));
                work = orig;
                const res = try hook.verifyAndCorrect(&work, &bad_spare);
                try std.testing.expectEqual(types.EccStatus.corrected, res.status);
                try std.testing.expectEqual(@as(u32, 1), res.bit_flips);
                try std.testing.expectEqualSlices(u8, &orig, &work);
            }
        }
    }

    test "SoftwareEcc detects 2-bit errors within a 256-byte chunk as uncorrectable" {
        var orig: [512]u8 = undefined;
        for (&orig, 0..) |*b, i| b.* = @truncate(i * 17 + 3);

        const hook = lx.SoftwareEcc.hook(orig.len);
        var spare: [6]u8 = undefined;
        try hook.encode(&orig, &spare);

        // Flip 2 bits in chunk 0 across multiple patterns.
        const pairs = [_][2]usize{
            .{ 0, 1 },
            .{ 0, 2047 },
            .{ 17, 18 },
            .{ 512, 1024 },
            .{ 999, 1500 },
        };
        for (pairs) |pair| {
            var work = orig;
            work[pair[0] >> 3] ^= (@as(u8, 1) << @intCast(pair[0] & 7));
            work[pair[1] >> 3] ^= (@as(u8, 1) << @intCast(pair[1] & 7));
            const res = try hook.verifyAndCorrect(&work, &spare);
            try std.testing.expectEqual(types.EccStatus.uncorrectable, res.status);
        }

        // One bit flip in chunk 0 + one bit flip in chunk 1 => BOTH correctable!
        var work = orig;
        work[10] ^= 0x04;
        work[300] ^= 0x80;
        const res = try hook.verifyAndCorrect(&work, &spare);
        try std.testing.expectEqual(types.EccStatus.corrected, res.status);
        try std.testing.expectEqual(@as(u32, 2), res.bit_flips);
        try std.testing.expectEqualSlices(u8, &orig, &work);
    }

    test "BadBlockTable packing, factory-bad preservation, and CRC serialization" {
        var buf: [16]u8 = undefined;
        var table = try lx.BadBlockTable.init(&buf, 37);

        try std.testing.expectEqual(@as(u32, 37), table.countGood());
        try std.testing.expectEqual(@as(u32, 0), table.countBad());

        try table.markFactoryBad(0);
        try table.markFactoryBad(36);
        try table.markRuntimeBad(5);
        try table.markRuntimeBad(19);
        try table.markReserved(35);

        // Runtime bad must NEVER downgrade factory bad.
        try table.markRuntimeBad(0);
        try std.testing.expectEqual(bbt.BlockHealth.factory_bad, table.get(0));
        try std.testing.expectEqual(bbt.BlockHealth.factory_bad, table.get(36));
        try std.testing.expectEqual(bbt.BlockHealth.runtime_bad, table.get(5));
        try std.testing.expectEqual(bbt.BlockHealth.runtime_bad, table.get(19));
        try std.testing.expectEqual(bbt.BlockHealth.reserved, table.get(35));
        try std.testing.expectEqual(@as(u32, 4), table.countBad());
        try std.testing.expectEqual(@as(u32, 32), table.countGood());

        // Serialize and reload into a fresh table.
        var img: [64]u8 = undefined;
        const n = try table.serialize(&img);
        try std.testing.expectEqual(lx.BadBlockTable.serializedBytes(37), n);

        var buf2: [16]u8 = undefined;
        var bbt2 = try lx.BadBlockTable.init(&buf2, 37);
        try bbt2.markFactoryBad(11); // New factory bad observed on flash must survive load!
        const loaded_gen = try bbt2.deserialize(img[0..n]);
        try std.testing.expectEqual(table.generation, loaded_gen);
        try std.testing.expectEqual(bbt.BlockHealth.factory_bad, bbt2.get(0));
        try std.testing.expectEqual(bbt.BlockHealth.factory_bad, bbt2.get(11));
        try std.testing.expectEqual(bbt.BlockHealth.runtime_bad, bbt2.get(5));
        try std.testing.expectEqual(bbt.BlockHealth.reserved, bbt2.get(35));

        // Corrupting a byte must fail CRC validation.
        img[n - 1] ^= 0x01;
        try std.testing.expectError(lx.Error.CorruptMetadata, bbt2.deserialize(img[0..n]));
    }

    test "WearPolicy dynamic selection and static wear-leveling candidate selection" {
        var bbt_mem: [4]u8 = undefined;
        var table = try lx.BadBlockTable.init(&bbt_mem, 8);
        try table.markFactoryBad(0);

        const ecs = [_]u32{ 0, 2, 25, 24, 23, 25, 24, 2 };
        const usages = [_]lx.BlockUsage{ .unusable, .in_use, .free, .free, .dirty, .in_use, .free, .free };

        // Lowest-wear free must skip bad block 0 and in_use block 1 -> picks block 7 (ec=2).
        const low_free = lx.wear.selectLowestWearFree(&table, &ecs, &usages, 0);
        try std.testing.expectEqual(@as(?u32, 7), low_free);

        // Highest-wear free picks block 2 (ec=25).
        const hi_free = lx.wear.selectHighestWearFree(&table, &ecs, &usages, 0);
        try std.testing.expectEqual(@as(?u32, 2), hi_free);

        // Lowest-wear dirty picks block 4.
        const low_dirty = lx.wear.selectLowestWearDirty(&table, &ecs, &usages);
        try std.testing.expectEqual(@as(?u32, 4), low_dirty);

        // Static wear-leveling: max(25) - min(2) = 23 > delta(16) -> picks cold in_use block 1!
        const cold = lx.wear.selectStaticWearCandidate(&table, &ecs, &usages, 16, null);
        try std.testing.expectEqual(@as(?u32, 1), cold);

        // When delta is 30 (> 23), no static wear move needed.
        try std.testing.expectEqual(@as(?u32, null), lx.wear.selectStaticWearCandidate(&table, &ecs, &usages, 30, null));
    }
};
pub const lx_abi_types = @import("lx_abi_types.zig");
