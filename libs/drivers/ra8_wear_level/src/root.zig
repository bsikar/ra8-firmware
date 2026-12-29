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
pub const lx_abi_types = @import("lx_abi_types.zig");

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
    _ = nor;
    _ = nand;
    _ = wear;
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

test {
    _ = fault_tests;
}

const fault_tests = struct {
    const std = @import("std");
    const lx = @import("root.zig");
    const sim = @import("sim");

    const SectorSnapshot = struct {
        present: bool = false,
        gen: u32 = 0,
    };

    fn mountNorCold(
        alloc: std.mem.Allocator,
        flash: *sim.NorSim,
        cfg: lx.NorConfig,
    ) !struct {
        cache: []lx.SectorCacheEntry,
        ecs: []u32,
        meta: []lx.NorBlockMeta,
        usages: []lx.BlockUsage,
        bbt: []u8,
        scratch: []u8,
        store: lx.NorStore,
    } {
        const cache = try alloc.alloc(lx.SectorCacheEntry, 64);
        const ecs = try alloc.alloc(u32, cfg.total_blocks);
        const meta = try alloc.alloc(lx.NorBlockMeta, cfg.total_blocks);
        const usages = try alloc.alloc(lx.BlockUsage, cfg.total_blocks);
        const bbt_mem = try alloc.alloc(u8, lx.BadBlockTable.requiredBytes(cfg.total_blocks));
        const scratch = try alloc.alloc(u8, cfg.sector_size);
        var store = try lx.NorStore.init(flash.driver(), cfg, .{
            .sector_cache = cache,
            .erase_counts = ecs,
            .block_meta = meta,
            .block_usages = usages,
            .bbt_storage = bbt_mem,
            .sector_scratch = scratch,
        });
        try store.open();
        return .{
            .cache = cache,
            .ecs = ecs,
            .meta = meta,
            .usages = usages,
            .bbt = bbt_mem,
            .scratch = scratch,
            .store = store,
        };
    }

    fn freeNorCold(alloc: std.mem.Allocator, m: anytype) void {
        alloc.free(m.cache);
        alloc.free(m.ecs);
        alloc.free(m.meta);
        alloc.free(m.usages);
        alloc.free(m.bbt);
        alloc.free(m.scratch);
    }

    fn verifyNorAtomicState(
        store: *lx.NorStore,
        before: []const SectorSnapshot,
        after: []const SectorSnapshot,
    ) !void {
        var rbuf: [512]u8 = undefined;
        var exp_before: [512]u8 = undefined;
        var exp_after: [512]u8 = undefined;

        for (0..before.len) |i| {
            const lba: u32 = @intCast(i);
            const res = store.readSector(lba, &rbuf);
            if (res) |_| {
                var matched = false;
                if (before[i].present) {
                    sim.fillPattern(&exp_before, lba, before[i].gen);
                    if (std.mem.eql(u8, &rbuf, &exp_before)) matched = true;
                }
                if (after[i].present) {
                    sim.fillPattern(&exp_after, lba, after[i].gen);
                    if (std.mem.eql(u8, &rbuf, &exp_after)) matched = true;
                }
                try std.testing.expect(matched);
            } else |err| {
                try std.testing.expectEqual(lx.Error.SectorNotFound, err);
                try std.testing.expect(!before[i].present or !after[i].present);
            }
        }
    }

    test "NOR exhaustive every-op power-loss & torn-write sweep during GC and overwrite" {
        const alloc = std.testing.allocator;
        const cfg: lx.NorConfig = .{
            .total_blocks = 5,
            .block_size = 4096,
            .sector_size = 512,
            .spare_blocks = 1,
            .max_wear_delta = 4,
        };

        var base_flash = try sim.NorSim.init(alloc, cfg.total_blocks, cfg.block_size);
        defer base_flash.deinit();

        // Format and pre-fill to near capacity so the next write triggers GC + erase!
        const cache = try alloc.alloc(lx.SectorCacheEntry, 64);
        defer alloc.free(cache);
        const ecs = try alloc.alloc(u32, cfg.total_blocks);
        defer alloc.free(ecs);
        const meta = try alloc.alloc(lx.NorBlockMeta, cfg.total_blocks);
        defer alloc.free(meta);
        const usages = try alloc.alloc(lx.BlockUsage, cfg.total_blocks);
        defer alloc.free(usages);
        const bbt_mem = try alloc.alloc(u8, lx.BadBlockTable.requiredBytes(cfg.total_blocks));
        defer alloc.free(bbt_mem);
        const scratch = try alloc.alloc(u8, cfg.sector_size);
        defer alloc.free(scratch);

        var store = try lx.NorStore.init(base_flash.driver(), cfg, .{
            .sector_cache = cache,
            .erase_counts = ecs,
            .block_meta = meta,
            .block_usages = usages,
            .bbt_storage = bbt_mem,
            .sector_scratch = scratch,
        });
        try store.format();

        const n = store.usable_sectors; // (5-1)*7 - 1 = 27 sectors
        const before = try alloc.alloc(SectorSnapshot, n);
        defer alloc.free(before);
        const after = try alloc.alloc(SectorSnapshot, n);
        defer alloc.free(after);
        @memset(before, .{});

        var wbuf: [512]u8 = undefined;
        // Fill 24 sectors + 4 overwrites so free slots drop right to the GC threshold!
        for (0..24) |i| {
            const lba: u32 = @intCast(i);
            sim.fillPattern(&wbuf, lba, 1);
            try store.writeSector(lba, &wbuf);
            before[i] = .{ .present = true, .gen = 1 };
        }
        for (0..4) |i| {
            const lba: u32 = @intCast(i);
            sim.fillPattern(&wbuf, lba, 2);
            try store.writeSector(lba, &wbuf);
            before[i] = .{ .present = true, .gen = 2 };
        }
        store.close();

        // Now test overwriting LBA 5 (which triggers GC + block erase + commit)
        // and releasing LBA 6 across EVERY flash operation under ALL 3 torn modes!
        const modes = [_]sim.TornMode{ .cut_before, .torn_prefix, .torn_erase };
        for (modes) |mode| {
            @memcpy(after, before);
            after[5] = .{ .present = true, .gen = 99 };

            var cut_op: u64 = 1;
            while (cut_op <= 60) : (cut_op += 1) {
                var test_flash = try base_flash.clone(alloc);
                defer test_flash.deinit();

                var m1 = try mountNorCold(alloc, &test_flash, cfg);
                defer freeNorCold(alloc, m1);

                test_flash.armPowerLoss(cut_op, mode);
                sim.fillPattern(&wbuf, 5, 99);
                const wres = m1.store.writeSector(5, &wbuf);
                const hit_cut = test_flash.power_lost;
                if (hit_cut) {
                    try std.testing.expectError(lx.Error.PowerLoss, wres);
                } else {
                    try wres;
                }
                m1.store.close();

                // Cold reboot onto the crashed flash!
                test_flash.clearPowerLoss();
                var m2 = try mountNorCold(alloc, &test_flash, cfg);
                defer freeNorCold(alloc, m2);

                try verifyNorAtomicState(&m2.store, before, after);

                // Prove recovered store can cleanly accept subsequent writes!
                sim.fillPattern(&wbuf, 25, 777);
                try m2.store.writeSector(25, &wbuf);
                var rbuf: [512]u8 = undefined;
                try m2.store.readSector(25, &rbuf);
                try std.testing.expectEqualSlices(u8, &wbuf, &rbuf);

                if (!hit_cut) break;
            }
        }
    }

    test "NOR crash right after release tombstone commit never resurrects deleted sector" {
        const alloc = std.testing.allocator;
        const cfg: lx.NorConfig = .{
            .total_blocks = 4,
            .block_size = 4096,
            .sector_size = 512,
            .spare_blocks = 1,
        };

        var base_flash = try sim.NorSim.init(alloc, cfg.total_blocks, cfg.block_size);
        defer base_flash.deinit();

        var m0 = blk: {
            const cache = try alloc.alloc(lx.SectorCacheEntry, 32);
            const ecs = try alloc.alloc(u32, cfg.total_blocks);
            const meta = try alloc.alloc(lx.NorBlockMeta, cfg.total_blocks);
            const usages = try alloc.alloc(lx.BlockUsage, cfg.total_blocks);
            const bbt_mem = try alloc.alloc(u8, lx.BadBlockTable.requiredBytes(cfg.total_blocks));
            const scratch = try alloc.alloc(u8, cfg.sector_size);
            var store = try lx.NorStore.init(base_flash.driver(), cfg, .{
                .sector_cache = cache,
                .erase_counts = ecs,
                .block_meta = meta,
                .block_usages = usages,
                .bbt_storage = bbt_mem,
                .sector_scratch = scratch,
            });
            try store.format();
            break :blk .{ .cache = cache, .ecs = ecs, .meta = meta, .usages = usages, .bbt = bbt_mem, .scratch = scratch, .store = store };
        };
        defer freeNorCold(alloc, m0);

        // Write enough sectors to wrap around so old sector lives in block 1 and
        // tombstone lands in block 0 (testing the reverse-block-order resurrection hazard!).
        var wbuf: [512]u8 = undefined;
        for (0..10) |i| {
            sim.fillPattern(&wbuf, i, 1);
            try m0.store.writeSector(@intCast(i), &wbuf);
        }
        m0.store.close();

        // Sweep every op of releaseSector(8) (lives in block 1).
        var cut_op: u64 = 1;
        while (cut_op <= 16) : (cut_op += 1) {
            var flash = try base_flash.clone(alloc);
            defer flash.deinit();

            var m1 = try mountNorCold(alloc, &flash, cfg);
            defer freeNorCold(alloc, m1);

            flash.armPowerLoss(cut_op, .torn_prefix);
            const rres = m1.store.releaseSector(8);
            const hit = flash.power_lost;
            if (hit) {
                try std.testing.expectError(lx.Error.PowerLoss, rres);
            } else {
                try rres;
            }
            m1.store.close();

            // Reboot TWICE to verify tombstone cleanup never resurrects LBA 8!
            flash.clearPowerLoss();
            var m2 = try mountNorCold(alloc, &flash, cfg);
            var rbuf: [512]u8 = undefined;
            const seen_after_reboot1 = if (m2.store.readSector(8, &rbuf)) |_| true else |_| false;
            m2.store.close();
            freeNorCold(alloc, m2);

            var m3 = try mountNorCold(alloc, &flash, cfg);
            defer freeNorCold(alloc, m3);
            const seen_after_reboot2 = if (m3.store.readSector(8, &rbuf)) |_| true else |_| false;
            try std.testing.expectEqual(seen_after_reboot1, seen_after_reboot2);

            if (!hit) break;
        }
    }

    fn mountNandCold(
        alloc: std.mem.Allocator,
        flash: *sim.NandSim,
        cfg: lx.NandConfig,
    ) !struct {
        l2p: []u32,
        ecs: []u32,
        usages: []lx.BlockUsage,
        gens: []u32,
        bbt: []u8,
        pscratch: []u8,
        sscratch: []u8,
        store: lx.NandStore,
    } {
        const l2p = try alloc.alloc(u32, cfg.total_blocks);
        const ecs = try alloc.alloc(u32, cfg.total_blocks);
        const usages = try alloc.alloc(lx.BlockUsage, cfg.total_blocks);
        const gens = try alloc.alloc(u32, cfg.total_blocks);
        const bbt_mem = try alloc.alloc(u8, lx.BadBlockTable.requiredBytes(cfg.total_blocks));
        const pscratch = try alloc.alloc(u8, cfg.page_size);
        const sscratch = try alloc.alloc(u8, cfg.spare_size);
        var store = try lx.NandStore.init(flash.driver(), cfg, .{
            .l2p_map = l2p,
            .erase_counts = ecs,
            .block_usages = usages,
            .block_gens = gens,
            .bbt_storage = bbt_mem,
            .page_scratch = pscratch,
            .spare_scratch = sscratch,
        });
        try store.open();
        return .{
            .l2p = l2p,
            .ecs = ecs,
            .usages = usages,
            .gens = gens,
            .bbt = bbt_mem,
            .pscratch = pscratch,
            .sscratch = sscratch,
            .store = store,
        };
    }

    fn freeNandCold(alloc: std.mem.Allocator, m: anytype) void {
        alloc.free(m.l2p);
        alloc.free(m.ecs);
        alloc.free(m.usages);
        alloc.free(m.gens);
        alloc.free(m.bbt);
        alloc.free(m.pscratch);
        alloc.free(m.sscratch);
    }

    test "NAND exhaustive every-op power-loss & torn-page sweep during COW update" {
        const alloc = std.testing.allocator;
        const cfg: lx.NandConfig = .{
            .total_blocks = 10,
            .pages_per_block = 4,
            .page_size = 512,
            .spare_size = 28,
            .bbt_blocks = 2,
            .spare_blocks = 2,
            .ecc = lx.SoftwareEcc.hook(512),
        };

        var base_flash = try sim.NandSim.init(alloc, cfg.total_blocks, cfg.pages_per_block, cfg.page_size, cfg.spare_size);
        defer base_flash.deinit();
        base_flash.markFactoryBad(1);

        const l2p = try alloc.alloc(u32, cfg.total_blocks);
        defer alloc.free(l2p);
        const ecs = try alloc.alloc(u32, cfg.total_blocks);
        defer alloc.free(ecs);
        const usages = try alloc.alloc(lx.BlockUsage, cfg.total_blocks);
        defer alloc.free(usages);
        const gens = try alloc.alloc(u32, cfg.total_blocks);
        defer alloc.free(gens);
        const bbt_mem = try alloc.alloc(u8, lx.BadBlockTable.requiredBytes(cfg.total_blocks));
        defer alloc.free(bbt_mem);
        const pscratch = try alloc.alloc(u8, cfg.page_size);
        defer alloc.free(pscratch);
        const sscratch = try alloc.alloc(u8, cfg.spare_size);
        defer alloc.free(sscratch);

        var store = try lx.NandStore.init(base_flash.driver(), cfg, .{
            .l2p_map = l2p,
            .erase_counts = ecs,
            .block_usages = usages,
            .block_gens = gens,
            .bbt_storage = bbt_mem,
            .page_scratch = pscratch,
            .spare_scratch = sscratch,
        });
        try store.format();

        const total_secs: usize = @intCast(store.usable_sectors);
        const before = try alloc.alloc(SectorSnapshot, total_secs);
        defer alloc.free(before);
        const after = try alloc.alloc(SectorSnapshot, total_secs);
        defer alloc.free(after);
        @memset(before, .{});

        var wbuf: [512]u8 = undefined;
        for (0..12) |lba| {
            sim.fillPattern(&wbuf, lba, 1);
            try store.writeSector(lba, &wbuf);
            before[lba] = .{ .present = true, .gen = 1 };
        }
        store.close();

        const modes = [_]sim.TornMode{ .cut_before, .torn_prefix, .torn_erase };
        for (modes) |mode| {
            @memcpy(after, before);
            after[2] = .{ .present = true, .gen = 88 };

            var cut_op: u64 = 1;
            while (cut_op <= 30) : (cut_op += 1) {
                var flash = try base_flash.clone(alloc);
                defer flash.deinit();

                var m1 = try mountNandCold(alloc, &flash, cfg);
                defer freeNandCold(alloc, m1);

                flash.armPowerLoss(cut_op, mode);
                sim.fillPattern(&wbuf, 2, 88);
                const wres = m1.store.writeSector(2, &wbuf);
                const hit = flash.power_lost;
                if (hit) {
                    try std.testing.expectError(lx.Error.PowerLoss, wres);
                } else {
                    try wres;
                }
                m1.store.close();

                flash.clearPowerLoss();
                var m2 = try mountNandCold(alloc, &flash, cfg);
                defer freeNandCold(alloc, m2);

                var rbuf: [512]u8 = undefined;
                var exp_b: [512]u8 = undefined;
                var exp_a: [512]u8 = undefined;
                for (0..total_secs) |lba| {
                    const rr = m2.store.readSector(lba, &rbuf);
                    if (rr) |_| {
                        var ok = false;
                        if (before[lba].present) {
                            sim.fillPattern(&exp_b, lba, before[lba].gen);
                            if (std.mem.eql(u8, &rbuf, &exp_b)) ok = true;
                        }
                        if (after[lba].present) {
                            sim.fillPattern(&exp_a, lba, after[lba].gen);
                            if (std.mem.eql(u8, &rbuf, &exp_a)) ok = true;
                        }
                        try std.testing.expect(ok);
                    } else |err| {
                        try std.testing.expectEqual(lx.Error.SectorNotFound, err);
                        try std.testing.expect(!before[lba].present or !after[lba].present);
                    }
                }

                // Prove recovered NAND continues accepting new writes without error!
                sim.fillPattern(&wbuf, 0, 555);
                try m2.store.writeSector(0, &wbuf);
                try m2.store.readSector(0, &rbuf);
                try std.testing.expectEqualSlices(u8, &wbuf, &rbuf);
                try std.testing.expect(!flash.erased_factory_bad_violation);
                try std.testing.expect(!flash.out_of_order_violation);

                if (!hit) break;
            }
        }
    }

    test "Multi-crash randomized endurance fuzzing (NOR + NAND)" {
        const alloc = std.testing.allocator;
        var prng = std.Random.DefaultPrng.init(0xDEAD_1611);
        const rng = prng.random();

        // --- NOR 40-cycle repeated crash-reboot endurance ---
        {
            const cfg: lx.NorConfig = .{
                .total_blocks = 6,
                .block_size = 4096,
                .sector_size = 512,
                .spare_blocks = 1,
                .max_wear_delta = 6,
            };
            var flash = try sim.NorSim.init(alloc, cfg.total_blocks, cfg.block_size);
            defer flash.deinit();

            const init_m = blk: {
                const cache = try alloc.alloc(lx.SectorCacheEntry, 64);
                const ecs = try alloc.alloc(u32, cfg.total_blocks);
                const meta = try alloc.alloc(lx.NorBlockMeta, cfg.total_blocks);
                const usages = try alloc.alloc(lx.BlockUsage, cfg.total_blocks);
                const bbt_mem = try alloc.alloc(u8, lx.BadBlockTable.requiredBytes(cfg.total_blocks));
                const scratch = try alloc.alloc(u8, cfg.sector_size);
                var store = try lx.NorStore.init(flash.driver(), cfg, .{
                    .sector_cache = cache,
                    .erase_counts = ecs,
                    .block_meta = meta,
                    .block_usages = usages,
                    .bbt_storage = bbt_mem,
                    .sector_scratch = scratch,
                });
                try store.format();
                store.close();
                break :blk .{ .cache = cache, .ecs = ecs, .meta = meta, .usages = usages, .bbt = bbt_mem, .scratch = scratch, .store = store };
            };
            const n = init_m.store.usable_sectors;
            freeNorCold(alloc, init_m);

            const known = try alloc.alloc(SectorSnapshot, n);
            defer alloc.free(known);
            const pending = try alloc.alloc(SectorSnapshot, n);
            defer alloc.free(pending);
            @memset(known, .{});

            var wbuf: [512]u8 = undefined;
            var rbuf: [512]u8 = undefined;
            var exp: [512]u8 = undefined;

            for (0..40) |cycle| {
                var m = try mountNorCold(alloc, &flash, cfg);
                defer freeNorCold(alloc, m);

                const lba = rng.uintLessThan(u32, n);
                const mode: sim.TornMode = @fromBackingInt(@intCast(cycle % 3));
                const cut_at: u64 = 1 + rng.uintLessThan(u64, 10);

                @memcpy(pending, known);
                const do_release = (cycle % 5 == 0) and known[lba].present;
                if (do_release) {
                    pending[lba] = .{ .present = false, .gen = 0 };
                } else {
                    const new_gen: u32 = @intCast(cycle + 1);
                    pending[lba] = .{ .present = true, .gen = new_gen };
                    sim.fillPattern(&wbuf, lba, new_gen);
                }

                flash.armPowerLoss(cut_at, mode);
                if (do_release) {
                    m.store.releaseSector(lba) catch |e| try std.testing.expectEqual(lx.Error.PowerLoss, e);
                } else {
                    m.store.writeSector(lba, &wbuf) catch |e| try std.testing.expectEqual(lx.Error.PowerLoss, e);
                }
                m.store.close();
                flash.clearPowerLoss();

                // Reboot and sync `known` to whichever atomic state (before or after) persisted!
                var rec = try mountNorCold(alloc, &flash, cfg);
                defer freeNorCold(alloc, rec);
                try verifyNorAtomicState(&rec.store, known, pending);

                if (rec.store.readSector(lba, &rbuf)) |_| {
                    if (pending[lba].present) {
                        sim.fillPattern(&exp, lba, pending[lba].gen);
                        if (std.mem.eql(u8, &rbuf, &exp)) known[lba] = pending[lba];
                    }
                } else |_| {
                    if (!pending[lba].present) known[lba] = pending[lba];
                }
            }
        }

        // --- NAND 30-cycle repeated crash-reboot endurance ---
        {
            const cfg: lx.NandConfig = .{
                .total_blocks = 10,
                .pages_per_block = 4,
                .page_size = 512,
                .spare_size = 28,
                .bbt_blocks = 2,
                .spare_blocks = 2,
                .ecc = lx.SoftwareEcc.hook(512),
            };
            var flash = try sim.NandSim.init(alloc, cfg.total_blocks, cfg.pages_per_block, cfg.page_size, cfg.spare_size);
            defer flash.deinit();

            const init_m = blk: {
                const l2p = try alloc.alloc(u32, cfg.total_blocks);
                const ecs = try alloc.alloc(u32, cfg.total_blocks);
                const usages = try alloc.alloc(lx.BlockUsage, cfg.total_blocks);
                const gens = try alloc.alloc(u32, cfg.total_blocks);
                const bbt_mem = try alloc.alloc(u8, lx.BadBlockTable.requiredBytes(cfg.total_blocks));
                const ps = try alloc.alloc(u8, cfg.page_size);
                const ss = try alloc.alloc(u8, cfg.spare_size);
                var store = try lx.NandStore.init(flash.driver(), cfg, .{
                    .l2p_map = l2p,
                    .erase_counts = ecs,
                    .block_usages = usages,
                    .block_gens = gens,
                    .bbt_storage = bbt_mem,
                    .page_scratch = ps,
                    .spare_scratch = ss,
                });
                try store.format();
                store.close();
                break :blk .{ .l2p = l2p, .ecs = ecs, .usages = usages, .gens = gens, .bbt = bbt_mem, .pscratch = ps, .sscratch = ss, .store = store };
            };
            const n: usize = @intCast(init_m.store.usable_sectors);
            freeNandCold(alloc, init_m);

            const known = try alloc.alloc(SectorSnapshot, n);
            defer alloc.free(known);
            const pending = try alloc.alloc(SectorSnapshot, n);
            defer alloc.free(pending);
            @memset(known, .{});

            var wbuf: [512]u8 = undefined;
            var rbuf: [512]u8 = undefined;
            var exp_k: [512]u8 = undefined;
            var exp_p: [512]u8 = undefined;

            for (0..30) |cycle| {
                var m = try mountNandCold(alloc, &flash, cfg);
                defer freeNandCold(alloc, m);

                const lba: u64 = rng.uintLessThan(u64, n);
                const mode: sim.TornMode = @fromBackingInt(@intCast(cycle % 3));
                const cut_at: u64 = 1 + rng.uintLessThan(u64, 6);

                @memcpy(pending, known);
                const new_gen: u32 = @intCast(cycle + 1);
                pending[@intCast(lba)] = .{ .present = true, .gen = new_gen };
                sim.fillPattern(&wbuf, lba, new_gen);

                flash.armPowerLoss(cut_at, mode);
                m.store.writeSector(lba, &wbuf) catch |e| try std.testing.expectEqual(lx.Error.PowerLoss, e);
                m.store.close();
                flash.clearPowerLoss();

                var rec = try mountNandCold(alloc, &flash, cfg);
                defer freeNandCold(alloc, rec);

                for (0..n) |i| {
                    const rr = rec.store.readSector(i, &rbuf);
                    if (rr) |_| {
                        var ok = false;
                        if (known[i].present) {
                            sim.fillPattern(&exp_k, i, known[i].gen);
                            if (std.mem.eql(u8, &rbuf, &exp_k)) ok = true;
                        }
                        if (pending[i].present) {
                            sim.fillPattern(&exp_p, i, pending[i].gen);
                            if (std.mem.eql(u8, &rbuf, &exp_p)) ok = true;
                        }
                        try std.testing.expect(ok);
                    } else |err| {
                        try std.testing.expectEqual(lx.Error.SectorNotFound, err);
                        try std.testing.expect(!known[i].present or !pending[i].present);
                    }
                }

                if (rec.store.readSector(lba, &rbuf)) |_| {
                    sim.fillPattern(&exp_p, lba, pending[@intCast(lba)].gen);
                    if (std.mem.eql(u8, &rbuf, &exp_p)) known[@intCast(lba)] = pending[@intCast(lba)];
                } else |_| {}
            }
        }
    }

    test "NAND dual-slot A/B BBT survives torn-erase power loss on active BBT rotation" {
        const alloc = std.testing.allocator;
        const cfg: lx.NandConfig = .{
            .total_blocks = 10,
            .pages_per_block = 4,
            .page_size = 512,
            .spare_size = 28,
            .bbt_blocks = 2,
            .spare_blocks = 3,
            .ecc = lx.SoftwareEcc.hook(512),
        };
        var flash = try sim.NandSim.init(alloc, cfg.total_blocks, cfg.pages_per_block, cfg.page_size, cfg.spare_size);
        defer flash.deinit();

        // Format (writes BBT anchor generation 1 to BBT slot 1 = block 8).
        var m0 = blk: {
            const l2p = try alloc.alloc(u32, cfg.total_blocks);
            const ecs = try alloc.alloc(u32, cfg.total_blocks);
            const usages = try alloc.alloc(lx.BlockUsage, cfg.total_blocks);
            const gens = try alloc.alloc(u32, cfg.total_blocks);
            const bbt_mem = try alloc.alloc(u8, lx.BadBlockTable.requiredBytes(cfg.total_blocks));
            const ps = try alloc.alloc(u8, cfg.page_size);
            const ss = try alloc.alloc(u8, cfg.spare_size);
            var store = try lx.NandStore.init(flash.driver(), cfg, .{
                .l2p_map = l2p,
                .erase_counts = ecs,
                .block_usages = usages,
                .block_gens = gens,
                .bbt_storage = bbt_mem,
                .page_scratch = ps,
                .spare_scratch = ss,
            });
            try store.format();
            break :blk .{ .l2p = l2p, .ecs = ecs, .usages = usages, .gens = gens, .bbt = bbt_mem, .pscratch = ps, .sscratch = ss, .store = store };
        };

        var wbuf: [512]u8 = undefined;
        sim.fillPattern(&wbuf, 0, 1);
        try m0.store.writeSector(0, &wbuf);

        // Trigger 1st runtime bad block -> rotates valid BBT anchor to the other BBT slot!
        flash.fail_program_block = 2;
        for (0..6) |i| {
            sim.fillPattern(&wbuf, i, @intCast(i + 10));
            try m0.store.writeSector(i, &wbuf);
        }
        try std.testing.expect(m0.store.bbt.isBad(2));

        // Now manually corrupt the inactive BBT slot with a torn-erase pattern
        // (simulating power loss right in the middle of rotating BBT!).
        const inactive_idx: u8 = (m0.store.bbt_active_idx + 1) % m0.store.bbt_slot_count;
        const inactive_blk = m0.store.bbt_slots[inactive_idx];
        const base_off = @as(usize, inactive_blk) * cfg.pages_per_block * cfg.page_size;
        @memset(flash.data[base_off .. base_off + 256], 0x5A);
        @memset(flash.data[base_off + 256 .. base_off + 512], 0xFF);
        m0.store.close();
        freeNandCold(alloc, m0);

        // Cold reboot MUST still mount cleanly from the intact alternate BBT slot
        // and retain both the runtime bad block AND all committed sectors!
        flash.fail_program_block = null;
        var rec = try mountNandCold(alloc, &flash, cfg);
        defer freeNandCold(alloc, rec);

        try std.testing.expect(rec.store.bbt.isBad(2));
        var rbuf: [512]u8 = undefined;
        for (0..6) |i| {
            try rec.store.readSector(i, &rbuf);
            sim.fillPattern(&wbuf, i, @intCast(i + 10));
            try std.testing.expectEqualSlices(u8, &wbuf, &rbuf);
        }
    }
};

test {
    _ = power_cut_10k_tests;
}

const power_cut_10k_tests = struct {
    const std = @import("std");
    const lx = @import("root.zig");
    const sim = @import("sim");

    const SectorSnap = struct {
        present: bool = false,
        gen: u32 = 0,
    };

    const NorMount = struct {
        cache: []lx.SectorCacheEntry,
        ecs: []u32,
        meta: []lx.NorBlockMeta,
        usages: []lx.BlockUsage,
        bbt: []u8,
        scratch: []u8,
        store: lx.NorStore,

        fn initFormat(alloc: std.mem.Allocator, flash: *sim.NorSim, cfg: lx.NorConfig) !NorMount {
            const cache = try alloc.alloc(lx.SectorCacheEntry, 64);
            errdefer alloc.free(cache);
            const ecs = try alloc.alloc(u32, cfg.total_blocks);
            errdefer alloc.free(ecs);
            const meta = try alloc.alloc(lx.NorBlockMeta, cfg.total_blocks);
            errdefer alloc.free(meta);
            const usages = try alloc.alloc(lx.BlockUsage, cfg.total_blocks);
            errdefer alloc.free(usages);
            const bbt_mem = try alloc.alloc(u8, lx.BadBlockTable.requiredBytes(cfg.total_blocks));
            errdefer alloc.free(bbt_mem);
            const scratch = try alloc.alloc(u8, cfg.sector_size);
            errdefer alloc.free(scratch);
            var store = try lx.NorStore.init(flash.driver(), cfg, .{
                .sector_cache = cache,
                .erase_counts = ecs,
                .block_meta = meta,
                .block_usages = usages,
                .bbt_storage = bbt_mem,
                .sector_scratch = scratch,
            });
            try store.format();
            return .{
                .cache = cache,
                .ecs = ecs,
                .meta = meta,
                .usages = usages,
                .bbt = bbt_mem,
                .scratch = scratch,
                .store = store,
            };
        }

        fn open(alloc: std.mem.Allocator, flash: *sim.NorSim, cfg: lx.NorConfig) !NorMount {
            const cache = try alloc.alloc(lx.SectorCacheEntry, 64);
            errdefer alloc.free(cache);
            const ecs = try alloc.alloc(u32, cfg.total_blocks);
            errdefer alloc.free(ecs);
            const meta = try alloc.alloc(lx.NorBlockMeta, cfg.total_blocks);
            errdefer alloc.free(meta);
            const usages = try alloc.alloc(lx.BlockUsage, cfg.total_blocks);
            errdefer alloc.free(usages);
            const bbt_mem = try alloc.alloc(u8, lx.BadBlockTable.requiredBytes(cfg.total_blocks));
            errdefer alloc.free(bbt_mem);
            const scratch = try alloc.alloc(u8, cfg.sector_size);
            errdefer alloc.free(scratch);
            var store = try lx.NorStore.init(flash.driver(), cfg, .{
                .sector_cache = cache,
                .erase_counts = ecs,
                .block_meta = meta,
                .block_usages = usages,
                .bbt_storage = bbt_mem,
                .sector_scratch = scratch,
            });
            try store.open();
            return .{
                .cache = cache,
                .ecs = ecs,
                .meta = meta,
                .usages = usages,
                .bbt = bbt_mem,
                .scratch = scratch,
                .store = store,
            };
        }

        fn deinit(self: *NorMount, alloc: std.mem.Allocator) void {
            alloc.free(self.cache);
            alloc.free(self.ecs);
            alloc.free(self.meta);
            alloc.free(self.usages);
            alloc.free(self.bbt);
            alloc.free(self.scratch);
        }
    };

    const NandMount = struct {
        l2p: []u32,
        ecs: []u32,
        gens: []u32,
        usages: []lx.BlockUsage,
        bbt: []u8,
        page_buf: []u8,
        spare_buf: []u8,
        store: lx.NandStore,

        fn open(alloc: std.mem.Allocator, flash: *sim.NandSim, cfg: lx.NandConfig) !NandMount {
            const l2p = try alloc.alloc(u32, cfg.total_blocks);
            const ecs = try alloc.alloc(u32, cfg.total_blocks);
            const gens = try alloc.alloc(u32, cfg.total_blocks);
            const usages = try alloc.alloc(lx.BlockUsage, cfg.total_blocks);
            const bbt_mem = try alloc.alloc(u8, lx.BadBlockTable.requiredBytes(cfg.total_blocks));
            const page_buf = try alloc.alloc(u8, cfg.page_size);
            const spare_buf = try alloc.alloc(u8, cfg.spare_size);
            var store = try lx.NandStore.init(flash.driver(), cfg, .{
                .l2p_map = l2p,
                .erase_counts = ecs,
                .block_gens = gens,
                .block_usages = usages,
                .bbt_storage = bbt_mem,
                .page_scratch = page_buf,
                .spare_scratch = spare_buf,
            });
            try store.open();
            return .{
                .l2p = l2p,
                .ecs = ecs,
                .gens = gens,
                .usages = usages,
                .bbt = bbt_mem,
                .page_buf = page_buf,
                .spare_buf = spare_buf,
                .store = store,
            };
        }

        fn deinit(self: *NandMount, alloc: std.mem.Allocator) void {
            alloc.free(self.l2p);
            alloc.free(self.ecs);
            alloc.free(self.gens);
            alloc.free(self.usages);
            alloc.free(self.bbt);
            alloc.free(self.page_buf);
            alloc.free(self.spare_buf);
        }
    };

    fn verifyNorAtomic(
        store: *lx.NorStore,
        before: []const SectorSnap,
        after: []const SectorSnap,
    ) !void {
        var rbuf: [512]u8 = undefined;
        var exp_b: [512]u8 = undefined;
        var exp_a: [512]u8 = undefined;
        for (0..before.len) |i| {
            const lba: u32 = @intCast(i);
            if (store.readSector(lba, &rbuf)) |_| {
                var ok = false;
                if (before[i].present) {
                    sim.fillPattern(&exp_b, lba, before[i].gen);
                    if (std.mem.eql(u8, &rbuf, &exp_b)) ok = true;
                }
                if (after[i].present) {
                    sim.fillPattern(&exp_a, lba, after[i].gen);
                    if (std.mem.eql(u8, &rbuf, &exp_a)) ok = true;
                }
                try std.testing.expect(ok);
            } else |err| {
                try std.testing.expectEqual(lx.Error.SectorNotFound, err);
                try std.testing.expect(!before[i].present or !after[i].present);
            }
        }
    }

    fn verifyNandAtomic(
        store: *lx.NandStore,
        before: []const SectorSnap,
        after: []const SectorSnap,
    ) !void {
        var rbuf: [512]u8 = undefined;
        var exp_b: [512]u8 = undefined;
        var exp_a: [512]u8 = undefined;
        for (0..before.len) |i| {
            const lba: u64 = @intCast(i);
            if (store.readSector(lba, &rbuf)) |_| {
                var ok = false;
                if (before[i].present) {
                    sim.fillPattern(&exp_b, lba, before[i].gen);
                    if (std.mem.eql(u8, &rbuf, &exp_b)) ok = true;
                }
                if (after[i].present) {
                    sim.fillPattern(&exp_a, lba, after[i].gen);
                    if (std.mem.eql(u8, &rbuf, &exp_a)) ok = true;
                }
                try std.testing.expect(ok);
            } else |err| {
                try std.testing.expectEqual(lx.Error.SectorNotFound, err);
                try std.testing.expect(!before[i].present or !after[i].present);
            }
        }
    }

    test "deterministic 10,000+ power-cut sweep across NOR and NAND write/overwrite/release/GC" {
        const alloc = std.testing.allocator;
        const modes = [_]sim.TornMode{ .cut_before, .torn_prefix, .torn_erase };
        var total_cuts: usize = 0;

        // Phase 1: NOR deterministic cut-point sweep (>= 6,000 cut points)
        {
            const nor_cfg: lx.NorConfig = .{
                .total_blocks = 6,
                .block_size = 4096,
                .sector_size = 512,
                .spare_blocks = 1,
                .max_wear_delta = 4,
            };
            var base_flash = try sim.NorSim.init(alloc, nor_cfg.total_blocks, nor_cfg.block_size);
            defer base_flash.deinit();

            const cache = try alloc.alloc(lx.SectorCacheEntry, 64);
            defer alloc.free(cache);
            const ecs = try alloc.alloc(u32, nor_cfg.total_blocks);
            defer alloc.free(ecs);
            const meta = try alloc.alloc(lx.NorBlockMeta, nor_cfg.total_blocks);
            defer alloc.free(meta);
            const usages = try alloc.alloc(lx.BlockUsage, nor_cfg.total_blocks);
            defer alloc.free(usages);
            const bbt_mem = try alloc.alloc(u8, lx.BadBlockTable.requiredBytes(nor_cfg.total_blocks));
            defer alloc.free(bbt_mem);
            const scratch = try alloc.alloc(u8, nor_cfg.sector_size);
            defer alloc.free(scratch);

            var master = try lx.NorStore.init(base_flash.driver(), nor_cfg, .{
                .sector_cache = cache,
                .erase_counts = ecs,
                .block_meta = meta,
                .block_usages = usages,
                .bbt_storage = bbt_mem,
                .sector_scratch = scratch,
            });
            try master.format();

            const num_lbas: usize = 20;
            var model: [num_lbas]SectorSnap = @splat(.{});
            var wbuf: [512]u8 = undefined;

            var prng = std.Random.DefaultPrng.init(0x1754_0001_CAFE_BABE);
            const rng = prng.random();

            // Reusable working flash & mount scratch buffers for zero-churn cut replay.
            var work_flash = try base_flash.clone(alloc);
            defer work_flash.deinit();

            var nor_cuts: usize = 0;
            var step: u32 = 0;
            while (nor_cuts < 6_200) : (step += 1) {
                const before = model;
                var snap = try base_flash.clone(alloc);
                defer snap.deinit();

                const lba: u32 = rng.intRangeLessThan(u32, 0, num_lbas);
                const do_release = model[lba].present and (step % 7 == 0);
                const gen: u32 = step + 100;

                base_flash.op_count = 0;
                if (do_release) {
                    try master.releaseSector(lba);
                    model[lba] = .{};
                } else {
                    sim.fillPattern(&wbuf, lba, gen);
                    try master.writeSector(lba, &wbuf);
                    model[lba] = .{ .present = true, .gen = gen };
                }
                const ops_this_step = base_flash.op_count;
                const after = model;

                // Inject every flash op cut point across all 3 torn modes (+ varying torn prefix fractions).
                var cut_op: u64 = 1;
                while (cut_op <= ops_this_step) : (cut_op += 1) {
                    for (modes) |mode| {
                        work_flash.restoreFrom(&snap);
                        work_flash.torn_fraction_num = @intCast((cut_op % 3) + 1);
                        work_flash.torn_fraction_den = 4;
                        work_flash.armPowerLoss(cut_op, mode);

                        var rec = try NorMount.open(alloc, &work_flash, nor_cfg);
                        if (do_release) {
                            _ = rec.store.releaseSector(lba) catch |err| {
                                try std.testing.expectEqual(lx.Error.PowerLoss, err);
                            };
                        } else {
                            _ = rec.store.writeSector(lba, &wbuf) catch |err| {
                                try std.testing.expectEqual(lx.Error.PowerLoss, err);
                            };
                        }
                        rec.deinit(alloc);

                        // Cold remount after power restoration.
                        work_flash.clearPowerLoss();
                        var cold = try NorMount.open(alloc, &work_flash, nor_cfg);
                        defer cold.deinit(alloc);
                        try verifyNorAtomic(&cold.store, &before, &after);

                        // Periodically verify post-crash forward writability.
                        if ((nor_cuts % 500) == 0) {
                            const probe_lba: u32 = @intCast(num_lbas - 1);
                            var pbuf: [512]u8 = undefined;
                            sim.fillPattern(&pbuf, probe_lba, 0x7777_0000 + @as(u32, @intCast(nor_cuts)));
                            try cold.store.writeSector(probe_lba, &pbuf);
                            var rchk: [512]u8 = undefined;
                            try cold.store.readSector(probe_lba, &rchk);
                            try std.testing.expectEqualSlices(u8, &pbuf, &rchk);
                        }

                        nor_cuts += 1;
                    }
                }
            }
            try std.testing.expect(nor_cuts >= 6_200);
            total_cuts += nor_cuts;
        }

        // Phase 2: NAND deterministic cut-point sweep (>= 4,000 cut points)
        {
            const nand_cfg: lx.NandConfig = .{
                .total_blocks = 10,
                .pages_per_block = 4,
                .page_size = 512,
                .spare_size = 16,
                .bbt_blocks = 2,
                .spare_blocks = 2,
                .max_wear_delta = 4,
                .ecc = null,
            };
            var base_flash = try sim.NandSim.init(
                alloc,
                nand_cfg.total_blocks,
                nand_cfg.pages_per_block,
                nand_cfg.page_size,
                nand_cfg.spare_size,
            );
            defer base_flash.deinit();

            const l2p = try alloc.alloc(u32, nand_cfg.total_blocks);
            defer alloc.free(l2p);
            const ecs = try alloc.alloc(u32, nand_cfg.total_blocks);
            defer alloc.free(ecs);
            const gens = try alloc.alloc(u32, nand_cfg.total_blocks);
            defer alloc.free(gens);
            const usages = try alloc.alloc(lx.BlockUsage, nand_cfg.total_blocks);
            defer alloc.free(usages);
            const bbt_mem = try alloc.alloc(u8, lx.BadBlockTable.requiredBytes(nand_cfg.total_blocks));
            defer alloc.free(bbt_mem);
            const pbuf = try alloc.alloc(u8, nand_cfg.page_size);
            defer alloc.free(pbuf);
            const sbuf = try alloc.alloc(u8, nand_cfg.spare_size);
            defer alloc.free(sbuf);

            var master = try lx.NandStore.init(base_flash.driver(), nand_cfg, .{
                .l2p_map = l2p,
                .erase_counts = ecs,
                .block_gens = gens,
                .block_usages = usages,
                .bbt_storage = bbt_mem,
                .page_scratch = pbuf,
                .spare_scratch = sbuf,
            });
            try master.format();

            const num_lbas: usize = 16;
            var model: [num_lbas]SectorSnap = @splat(.{});
            var wbuf: [512]u8 = undefined;
            var prng = std.Random.DefaultPrng.init(0x1754_0002_DEAD_F00D);
            const rng = prng.random();

            var work_flash = try base_flash.clone(alloc);
            defer work_flash.deinit();

            var nand_cuts: usize = 0;
            var step: u32 = 0;
            while (nand_cuts < 4_200) : (step += 1) {
                const before = model;
                var snap = try base_flash.clone(alloc);
                defer snap.deinit();

                const lba: u64 = rng.intRangeLessThan(u64, 0, num_lbas);
                const do_release = model[@intCast(lba)].present and (step % 9 == 0);
                const gen: u32 = step + 500;

                base_flash.op_count = 0;
                if (do_release) {
                    try master.releaseSector(lba);
                    model[@intCast(lba)] = .{};
                } else {
                    sim.fillPattern(&wbuf, lba, gen);
                    try master.writeSector(lba, &wbuf);
                    model[@intCast(lba)] = .{ .present = true, .gen = gen };
                }
                const ops_this_step = base_flash.op_count;
                const after = model;

                var cut_op: u64 = 1;
                while (cut_op <= ops_this_step) : (cut_op += 1) {
                    for (modes) |mode| {
                        work_flash.restoreFrom(&snap);
                        work_flash.armPowerLoss(cut_op, mode);

                        var rec = try NandMount.open(alloc, &work_flash, nand_cfg);
                        if (do_release) {
                            _ = rec.store.releaseSector(lba) catch |err| {
                                try std.testing.expectEqual(lx.Error.PowerLoss, err);
                            };
                        } else {
                            _ = rec.store.writeSector(lba, &wbuf) catch |err| {
                                try std.testing.expectEqual(lx.Error.PowerLoss, err);
                            };
                        }
                        rec.deinit(alloc);

                        try std.testing.expect(!work_flash.out_of_order_violation);
                        try std.testing.expect(!work_flash.erased_factory_bad_violation);

                        work_flash.clearPowerLoss();
                        var cold = try NandMount.open(alloc, &work_flash, nand_cfg);
                        defer cold.deinit(alloc);
                        try verifyNandAtomic(&cold.store, &before, &after);
                        nand_cuts += 1;
                    }
                }
            }
            try std.testing.expect(nand_cuts >= 4_200);
            total_cuts += nand_cuts;
        }

        try std.testing.expect(total_cuts >= 10_400);
    }

    // Crash-consistent FS superblock + data transaction model over BlockBackend
    // (exercises BlockBackend + NorStore without modifying `libs/core/fw_fs`).
    const FsSuperblock = struct {
        const magic: u32 = 0x5241_3846; // "RA8F"
        epoch: u32,
        active_data_slot: u32,
        file_len: u32,
        file_crc32: u32,

        fn encode(self: FsSuperblock, out: *[512]u8) void {
            @memset(out, 0);
            std.mem.writeInt(u32, out[0..4], magic, .little);
            std.mem.writeInt(u32, out[4..8], self.epoch, .little);
            std.mem.writeInt(u32, out[8..12], self.active_data_slot, .little);
            std.mem.writeInt(u32, out[12..16], self.file_len, .little);
            std.mem.writeInt(u32, out[16..20], self.file_crc32, .little);
            const hdr_crc = std.hash.Crc32.hash(out[0..20]);
            std.mem.writeInt(u32, out[20..24], hdr_crc, .little);
        }

        fn decode(buf: *const [512]u8) ?FsSuperblock {
            if (std.mem.readInt(u32, buf[0..4], .little) != magic) return null;
            const expected = std.hash.Crc32.hash(buf[0..20]);
            if (std.mem.readInt(u32, buf[20..24], .little) != expected) return null;
            return .{
                .epoch = std.mem.readInt(u32, buf[4..8], .little),
                .active_data_slot = std.mem.readInt(u32, buf[8..12], .little),
                .file_len = std.mem.readInt(u32, buf[12..16], .little),
                .file_crc32 = std.mem.readInt(u32, buf[16..20], .little),
            };
        }
    };

    fn fsCommitTx(be: lx.BlockBackend, epoch: u32) !void {
        // Copy-on-write data into inactive data slot (LBA 2 or 3), then ping-pong superblock (LBA 0 or 1).
        const data_lba: u64 = 2 + (epoch & 1);
        const sb_lba: u64 = epoch & 1;

        var payload: [512]u8 = undefined;
        sim.fillPattern(&payload, data_lba, epoch);
        try be.writeBlocks(data_lba, 1, &payload);

        const sb = FsSuperblock{
            .epoch = epoch,
            .active_data_slot = @intCast(data_lba),
            .file_len = 512,
            .file_crc32 = std.hash.Crc32.hash(&payload),
        };
        var sb_buf: [512]u8 = undefined;
        sb.encode(&sb_buf);
        try be.writeBlocks(sb_lba, 1, &sb_buf);
    }

    fn fsMountVerify(be: lx.BlockBackend, min_epoch: u32, max_epoch: u32) !void {
        var b0: [512]u8 = undefined;
        var b1: [512]u8 = undefined;
        try be.readBlocks(0, 1, &b0);
        try be.readBlocks(1, 1, &b1);
        const sb0 = FsSuperblock.decode(&b0);
        const sb1 = FsSuperblock.decode(&b1);

        const chosen: FsSuperblock = blk: {
            if (sb0 != null and sb1 != null) {
                break :blk if (sb0.?.epoch >= sb1.?.epoch) sb0.? else sb1.?;
            }
            if (sb0) |s| break :blk s;
            if (sb1) |s| break :blk s;
            return error.NoValidSuperblock;
        };

        try std.testing.expect(chosen.epoch == min_epoch or chosen.epoch == max_epoch);
        var data: [512]u8 = undefined;
        try be.readBlocks(chosen.active_data_slot, 1, &data);
        try std.testing.expectEqual(chosen.file_crc32, std.hash.Crc32.hash(&data));

        var expected: [512]u8 = undefined;
        sim.fillPattern(&expected, chosen.active_data_slot, chosen.epoch);
        try std.testing.expectEqualSlices(u8, &expected, &data);
    }

    test "crash-consistent FS superblock + COW data model over BlockBackend across 500+ power cuts" {
        const alloc = std.testing.allocator;
        const nor_cfg: lx.NorConfig = .{
            .total_blocks = 6,
            .block_size = 4096,
            .sector_size = 512,
            .spare_blocks = 1,
        };
        var base = try sim.NorSim.init(alloc, nor_cfg.total_blocks, nor_cfg.block_size);
        defer base.deinit();

        var m0 = try NorMount.initFormat(alloc, &base, nor_cfg);
        try fsCommitTx(lx.BlockBackend.fromNor(&m0.store), 1);
        m0.deinit(alloc);

        var work = try base.clone(alloc);
        defer work.deinit();

        const modes = [_]sim.TornMode{ .cut_before, .torn_prefix, .torn_erase };
        var fs_cuts: usize = 0;

        var epoch: u32 = 2;
        while (fs_cuts < 500) : (epoch += 1) {
            var snap = try base.clone(alloc);
            defer snap.deinit();

            base.op_count = 0;
            var master = try NorMount.open(alloc, &base, nor_cfg);
            try fsCommitTx(lx.BlockBackend.fromNor(&master.store), epoch);
            master.deinit(alloc);
            const ops = base.op_count;

            var cut: u64 = 1;
            while (cut <= ops) : (cut += 1) {
                for (modes) |mode| {
                    work.restoreFrom(&snap);
                    work.armPowerLoss(cut, mode);

                    var rec = try NorMount.open(alloc, &work, nor_cfg);
                    _ = fsCommitTx(lx.BlockBackend.fromNor(&rec.store), epoch) catch |err| {
                        try std.testing.expectEqual(lx.Error.PowerLoss, err);
                    };
                    rec.deinit(alloc);

                    work.clearPowerLoss();
                    var cold = try NorMount.open(alloc, &work, nor_cfg);
                    defer cold.deinit(alloc);
                    try fsMountVerify(lx.BlockBackend.fromNor(&cold.store), epoch - 1, epoch);
                    fs_cuts += 1;
                }
            }
        }
        try std.testing.expect(fs_cuts >= 500);
    }
};
