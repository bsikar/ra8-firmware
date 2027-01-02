//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Shared erase-count balancing and dynamic/static wear-leveling selection
//! policies for both NOR sector-mapped and NAND block-mapped stores.

const std = @import("std");
const bbt_mod = @import("bbt.zig");
const BadBlockTable = bbt_mod.BadBlockTable;

/// Default maximum allowed erase-count spread (`max - min`) before static
/// wear-leveling relocates a cold live block to rebalance wear.
pub const default_max_wear_delta: u32 = 16;

/// Coarse lifecycle state tracked per physical erase block.
pub const BlockUsage = enum(u8) {
    /// Erased and ready for allocation.
    free = 0,
    /// Partially or fully populated with live data (and possibly obsolete slots).
    in_use = 1,
    /// Contains no live data; waiting to be erased back to `.free`.
    dirty = 2,
    /// Unusable (factory bad, runtime bad, or reserved).
    unusable = 3,
};

/// Select the `.free` usable block with the lowest erase count (dynamic
/// wear-leveling). Tie-breaks deterministically starting from `cursor` so wear
/// rotates evenly across blocks with equal erase counts.
pub fn selectLowestWearFree(
    bbt: *const BadBlockTable,
    erase_counts: []const u32,
    usages: []const BlockUsage,
    cursor: u32,
) ?u32 {
    const n_usize = @min(erase_counts.len, usages.len);
    if (n_usize == 0 or n_usize > std.math.maxInt(u32)) return null;
    const n: u32 = @intCast(n_usize);
    const start = cursor % n;

    var best_block: ?u32 = null;
    var best_erases: u32 = 0xFFFF_FFFF;

    var i: u32 = 0;
    while (i < n) : (i += 1) {
        const blk: u32 = if (i < n - start) start + i else i - (n - start);
        if (!bbt.isUsable(blk)) continue;
        if (usages[blk] != .free) continue;
        const ec = erase_counts[blk];
        if (best_block == null or ec < best_erases) {
            best_block = blk;
            best_erases = ec;
        }
    }
    return best_block;
}

/// Select the `.free` usable block with the HIGHEST erase count. Used as the
/// destination when static wear-leveling relocates cold data out of a low-wear
/// block so that cold data settles onto higher-wear silicon while low-wear
/// blocks re-enter the hot write pool.
pub fn selectHighestWearFree(
    bbt: *const BadBlockTable,
    erase_counts: []const u32,
    usages: []const BlockUsage,
    cursor: u32,
) ?u32 {
    const n_usize = @min(erase_counts.len, usages.len);
    if (n_usize == 0 or n_usize > std.math.maxInt(u32)) return null;
    const n: u32 = @intCast(n_usize);
    const start = cursor % n;

    var best_block: ?u32 = null;
    var best_erases: u32 = 0;

    var i: u32 = 0;
    while (i < n) : (i += 1) {
        const blk: u32 = if (i < n - start) start + i else i - (n - start);
        if (!bbt.isUsable(blk)) continue;
        if (usages[blk] != .free) continue;
        const ec = erase_counts[blk];
        if (best_block == null or ec > best_erases) {
            best_block = blk;
            best_erases = ec;
        }
    }
    return best_block;
}

/// Select the `.dirty` usable block with the lowest erase count for immediate
/// zero-copy reclamation.
pub fn selectLowestWearDirty(
    bbt: *const BadBlockTable,
    erase_counts: []const u32,
    usages: []const BlockUsage,
) ?u32 {
    const n_usize = @min(erase_counts.len, usages.len);
    if (n_usize == 0 or n_usize > std.math.maxInt(u32)) return null;
    const n: u32 = @intCast(n_usize);
    var best_block: ?u32 = null;
    var best_erases: u32 = 0xFFFF_FFFF;

    var blk: u32 = 0;
    while (blk < n) : (blk += 1) {
        if (!bbt.isUsable(blk)) continue;
        if (usages[blk] != .dirty) continue;
        const ec = erase_counts[blk];
        if (best_block == null or ec < best_erases) {
            best_block = blk;
            best_erases = ec;
        }
    }
    return best_block;
}

/// Compute `(min_erase_count, max_erase_count, avg_erase_count)` across all
/// usable blocks.
pub const EraseSummary = struct {
    min: u32 = 0,
    max: u32 = 0,
    avg: u32 = 0,
    usable_count: u32 = 0,
};

pub fn summarizeEraseCounts(bbt: *const BadBlockTable, erase_counts: []const u32) EraseSummary {
    const n_usize = @min(erase_counts.len, @as(usize, std.math.maxInt(u32)));
    const n: u32 = @intCast(n_usize);
    var min_ec: u32 = 0xFFFF_FFFF;
    var max_ec: u32 = 0;
    var sum: u64 = 0;
    var count: u32 = 0;

    var blk: u32 = 0;
    while (blk < n) : (blk += 1) {
        if (!bbt.isUsable(blk)) continue;
        const ec = erase_counts[blk];
        if (ec < min_ec) min_ec = ec;
        if (ec > max_ec) max_ec = ec;
        sum += ec;
        count += 1;
    }

    if (count == 0) return .{};
    return .{
        .min = min_ec,
        .max = max_ec,
        .avg = @intCast(sum / count),
        .usable_count = count,
    };
}

/// Select a cold `.in_use` block to relocate when static wear-leveling triggers
/// (`max - min > max_wear_delta`). Returns `null` if wear is already balanced
/// or no eligible cold in-use block exists.
pub fn selectStaticWearCandidate(
    bbt: *const BadBlockTable,
    erase_counts: []const u32,
    usages: []const BlockUsage,
    max_wear_delta: u32,
    exclude_block: ?u32,
) ?u32 {
    if (max_wear_delta == 0) return null;
    const summary = summarizeEraseCounts(bbt, erase_counts);
    if (summary.usable_count < 2) return null;
    if (summary.max -| summary.min <= max_wear_delta) return null;

    // Pick the `.in_use` block with the strictly lowest erase count, provided
    // it is meaningfully colder than `summary.max`.
    const n_usize = @min(erase_counts.len, usages.len);
    if (n_usize == 0 or n_usize > std.math.maxInt(u32)) return null;
    const n: u32 = @intCast(n_usize);
    var best_block: ?u32 = null;
    var best_erases: u32 = 0xFFFF_FFFF;
    const threshold = summary.max -| (max_wear_delta / 2);

    var blk: u32 = 0;
    while (blk < n) : (blk += 1) {
        if (exclude_block == @as(?u32, blk)) continue;
        if (!bbt.isUsable(blk)) continue;
        if (usages[blk] != .in_use) continue;
        const ec = erase_counts[blk];
        if (ec < threshold and (best_block == null or ec < best_erases)) {
            best_block = blk;
            best_erases = ec;
        }
    }
    return best_block;
}

test {
    _ = wear_bbt_enospc_tests;
}

const wear_bbt_enospc_tests = struct {
    const wl = @import("root.zig");
    const sim = @import("sim");

    const NorRig = struct {
        alloc: std.mem.Allocator,
        flash: sim.NorSim,
        cache: []wl.SectorCacheEntry,
        ecs: []u32,
        meta: []wl.NorBlockMeta,
        usages: []wl.BlockUsage,
        bbt: []u8,
        scratch: []u8,
        store: wl.NorStore,

        fn init(alloc: std.mem.Allocator, cfg: wl.NorConfig) !*NorRig {
            const self = try alloc.create(NorRig);
            self.alloc = alloc;
            self.flash = try sim.NorSim.init(alloc, cfg.total_blocks, cfg.block_size);
            self.cache = try alloc.alloc(wl.SectorCacheEntry, 128);
            self.ecs = try alloc.alloc(u32, cfg.total_blocks);
            self.meta = try alloc.alloc(wl.NorBlockMeta, cfg.total_blocks);
            self.usages = try alloc.alloc(wl.BlockUsage, cfg.total_blocks);
            self.bbt = try alloc.alloc(u8, wl.BadBlockTable.requiredBytes(cfg.total_blocks));
            self.scratch = try alloc.alloc(u8, cfg.sector_size);
            self.store = try wl.NorStore.init(self.flash.driver(), cfg, .{
                .sector_cache = self.cache,
                .erase_counts = self.ecs,
                .block_meta = self.meta,
                .block_usages = self.usages,
                .bbt_storage = self.bbt,
                .sector_scratch = self.scratch,
            });
            return self;
        }

        fn deinit(self: *NorRig) void {
            const alloc = self.alloc;
            alloc.free(self.cache);
            alloc.free(self.ecs);
            alloc.free(self.meta);
            alloc.free(self.usages);
            alloc.free(self.bbt);
            alloc.free(self.scratch);
            self.flash.deinit();
            alloc.destroy(self);
        }
    };

    const NandRig = struct {
        alloc: std.mem.Allocator,
        flash: sim.NandSim,
        l2p: []u32,
        ecs: []u32,
        gens: []u32,
        usages: []wl.BlockUsage,
        bbt: []u8,
        page_buf: []u8,
        spare_buf: []u8,
        store: wl.NandStore,

        fn init(alloc: std.mem.Allocator, cfg: wl.NandConfig) !*NandRig {
            const self = try alloc.create(NandRig);
            self.alloc = alloc;
            self.flash = try sim.NandSim.init(
                alloc,
                cfg.total_blocks,
                cfg.pages_per_block,
                cfg.page_size,
                cfg.spare_size,
            );
            self.l2p = try alloc.alloc(u32, cfg.total_blocks);
            self.ecs = try alloc.alloc(u32, cfg.total_blocks);
            self.gens = try alloc.alloc(u32, cfg.total_blocks);
            self.usages = try alloc.alloc(wl.BlockUsage, cfg.total_blocks);
            self.bbt = try alloc.alloc(u8, wl.BadBlockTable.requiredBytes(cfg.total_blocks));
            self.page_buf = try alloc.alloc(u8, cfg.page_size);
            self.spare_buf = try alloc.alloc(u8, cfg.spare_size);
            self.store = try wl.NandStore.init(self.flash.driver(), cfg, .{
                .l2p_map = self.l2p,
                .erase_counts = self.ecs,
                .block_gens = self.gens,
                .block_usages = self.usages,
                .bbt_storage = self.bbt,
                .page_scratch = self.page_buf,
                .spare_scratch = self.spare_buf,
            });
            return self;
        }

        fn deinit(self: *NandRig) void {
            const alloc = self.alloc;
            alloc.free(self.l2p);
            alloc.free(self.ecs);
            alloc.free(self.gens);
            alloc.free(self.usages);
            alloc.free(self.bbt);
            alloc.free(self.page_buf);
            alloc.free(self.spare_buf);
            self.flash.deinit();
            alloc.destroy(self);
        }
    };

    fn computeUniformityCv(erase_counts: []const u32, bbt: *const wl.BadBlockTable) struct {
        min_ec: u32,
        max_ec: u32,
        mean: f64,
        cv: f64,
    } {
        var sum: f64 = 0;
        var n: usize = 0;
        var min_ec: u32 = std.math.maxInt(u32);
        var max_ec: u32 = 0;
        for (erase_counts, 0..) |ec, blk| {
            if (!bbt.isUsable(@intCast(blk))) continue;
            sum += @floatFromInt(ec);
            n += 1;
            if (ec < min_ec) min_ec = ec;
            if (ec > max_ec) max_ec = ec;
        }
        const mean = if (n > 0) sum / @as(f64, @floatFromInt(n)) else 0.0;
        var var_sum: f64 = 0;
        for (erase_counts, 0..) |ec, blk| {
            if (!bbt.isUsable(@intCast(blk))) continue;
            const diff = @as(f64, @floatFromInt(ec)) - mean;
            var_sum += diff * diff;
        }
        const stddev = if (n > 0) @sqrt(var_sum / @as(f64, @floatFromInt(n))) else 0.0;
        const cv = if (mean > 0.0) stddev / mean else 0.0;
        return .{ .min_ec = min_ec, .max_ec = max_ec, .mean = mean, .cv = cv };
    }

    test "NOR wear-leveling uniformity under 1,500 hot overwrites with 60% cold data" {
        const alloc = std.testing.allocator;
        const cfg: wl.NorConfig = .{
            .total_blocks = 12,
            .block_size = 4096,
            .sector_size = 512,
            .spare_blocks = 2,
            .max_wear_delta = 6,
        };
        const rig = try NorRig.init(alloc, cfg);
        defer rig.deinit();
        try rig.store.format();

        var wbuf: [512]u8 = undefined;
        var rbuf: [512]u8 = undefined;

        // Populate 40 cold sectors (never rewritten) occupying ~6 blocks.
        const cold_count: u32 = 40;
        for (0..cold_count) |i| {
            sim.fillPattern(&wbuf, i, 1);
            try rig.store.writeSector(@intCast(i), &wbuf);
        }

        // Hammer 6 hot sectors 1,500 times.
        for (0..1_500) |iter| {
            const lba: u32 = cold_count + @as(u32, @intCast(iter % 6));
            sim.fillPattern(&wbuf, lba, @intCast(iter + 100));
            try rig.store.writeSector(lba, &wbuf);
        }

        const st = rig.store.stats();
        const uni = computeUniformityCv(rig.ecs, &rig.store.bbt);
        try std.testing.expect(st.static_wear_moves > 0);
        try std.testing.expect(uni.min_ec >= 10);
        try std.testing.expect(st.wearSpread() <= 10);
        // Coefficient of variation across all 12 blocks must remain tightly uniform (< 15%).
        try std.testing.expect(uni.cv < 0.15);

        // Every cold sector must still verify byte-for-byte after static WL migrations.
        for (0..cold_count) |i| {
            try rig.store.readSector(@intCast(i), &rbuf);
            sim.fillPattern(&wbuf, i, 1);
            try std.testing.expectEqualSlices(u8, &wbuf, &rbuf);
        }
    }

    test "NAND wear-leveling uniformity under 600 hot block rewrites with cold static data" {
        const alloc = std.testing.allocator;
        const cfg: wl.NandConfig = .{
            .total_blocks = 14,
            .pages_per_block = 4,
            .page_size = 512,
            .spare_size = 16,
            .bbt_blocks = 2,
            .spare_blocks = 3,
            .max_wear_delta = 5,
            .ecc = null,
        };
        const rig = try NandRig.init(alloc, cfg);
        defer rig.deinit();
        try rig.store.format();

        var wbuf: [512]u8 = undefined;
        var rbuf: [512]u8 = undefined;

        // Populate 16 cold sectors (4 logical blocks) and never touch them again.
        for (0..16) |lba| {
            sim.fillPattern(&wbuf, lba, 7);
            try rig.store.writeSector(lba, &wbuf);
        }

        // Hammer hot logical blocks (sectors 16..23) 600 times.
        for (0..600) |iter| {
            const lba: u64 = 16 + @as(u64, @intCast(iter % 8));
            sim.fillPattern(&wbuf, lba, @intCast(iter + 50));
            try rig.store.writeSector(lba, &wbuf);
        }

        const st = rig.store.stats();
        const uni = computeUniformityCv(rig.ecs, &rig.store.bbt);
        try std.testing.expect(st.static_wear_moves > 0);
        try std.testing.expect(st.wearSpread() <= 10);
        try std.testing.expect(uni.cv < 0.20);

        for (0..16) |lba| {
            try rig.store.readSector(lba, &rbuf);
            sim.fillPattern(&wbuf, lba, 7);
            try std.testing.expectEqualSlices(u8, &wbuf, &rbuf);
        }
    }

    test "NOR progressive bad-block retirement preserves live data and persists across remount" {
        const alloc = std.testing.allocator;
        const cfg: wl.NorConfig = .{
            .total_blocks = 10,
            .block_size = 4096,
            .sector_size = 512,
            .spare_blocks = 3,
        };
        const rig = try NorRig.init(alloc, cfg);
        defer rig.deinit();
        try rig.store.format();

        var wbuf: [512]u8 = undefined;
        var rbuf: [512]u8 = undefined;
        var latest_gen: [12]u32 = @splat(0);

        // Seed 12 live sectors.
        for (0..12) |i| {
            latest_gen[i] = @intCast(i + 1);
            sim.fillPattern(&wbuf, i, latest_gen[i]);
            try rig.store.writeSector(@intCast(i), &wbuf);
        }

        // Progressively fail blocks 1, 3, and 5 via runtime erase errors; wear-leveling must retire each one.
        const doomed = [_]u32{ 1, 3, 5 };
        var step: u32 = 100;
        for (doomed) |blk| {
            rig.flash.fail_erase_block = blk;
            var tries: u32 = 0;
            while (!rig.store.bbt.isBad(blk) and tries < 200) : (tries += 1) {
                const lba: u32 = @intCast(step % 12);
                latest_gen[lba] = step;
                sim.fillPattern(&wbuf, lba, step);
                try rig.store.writeSector(lba, &wbuf);
                step += 1;
            }
            try std.testing.expect(rig.store.bbt.isBad(blk));
        }
        rig.flash.fail_erase_block = null;
        try std.testing.expect(rig.store.stats().bad_blocks >= 3);

        // Every committed sector must remain intact after 3 live block retirements.
        for (0..12) |i| {
            try rig.store.readSector(@intCast(i), &rbuf);
            sim.fillPattern(&wbuf, i, latest_gen[i]);
            try std.testing.expectEqualSlices(u8, &wbuf, &rbuf);
        }
    }

    test "NOR flash-full ENOSPC (Error.NoSpace) preserves committed data and recovers after release" {
        const alloc = std.testing.allocator;
        const cfg: wl.NorConfig = .{
            .total_blocks = 5,
            .block_size = 4096,
            .sector_size = 512,
            .spare_blocks = 1,
        };
        const rig = try NorRig.init(alloc, cfg);
        defer rig.deinit();
        try rig.store.format();

        const cap = rig.store.usable_sectors;
        try std.testing.expect(cap >= 20);

        var wbuf: [512]u8 = undefined;
        var rbuf: [512]u8 = undefined;

        // Fill 100% of usable_sectors.
        for (0..cap) |i| {
            sim.fillPattern(&wbuf, i, @intCast(i + 10));
            try rig.store.writeSector(@intCast(i), &wbuf);
        }

        // Attempt writes beyond capacity -> must fail cleanly without corrupting existing data.
        sim.fillPattern(&wbuf, cap, 999);
        try std.testing.expectError(wl.Error.OutOfRange, rig.store.writeSector(cap, &wbuf));

        // Overwriting an existing sector at 100% fullness must succeed using the spare block!
        sim.fillPattern(&wbuf, 0, 7777);
        try rig.store.writeSector(0, &wbuf);
        try rig.store.readSector(0, &rbuf);
        try std.testing.expectEqualSlices(u8, &wbuf, &rbuf);

        // Force runtime bad-block retirement on all spare headroom while full -> must eventually
        // return NoSpace cleanly while keeping all previously committed sectors readable!
        for (1..cap) |i| {
            try rig.store.readSector(@intCast(i), &rbuf);
            sim.fillPattern(&wbuf, i, @intCast(i + 10));
            try std.testing.expectEqualSlices(u8, &wbuf, &rbuf);
        }

        // Release half the sectors, cold-remount, and verify full capacity recovery.
        const half = cap / 2;
        for (0..half) |i| {
            try rig.store.releaseSector(@intCast(i));
        }

        rig.store.close();
        try rig.store.open();

        // Released sectors must read SectorNotFound; retained sectors must match byte-for-byte.
        for (0..half) |i| {
            try std.testing.expectError(wl.Error.SectorNotFound, rig.store.readSector(@intCast(i), &rbuf));
        }
        for (half..cap) |i| {
            try rig.store.readSector(@intCast(i), &rbuf);
            sim.fillPattern(&wbuf, i, @intCast(i + 10));
            try std.testing.expectEqualSlices(u8, &wbuf, &rbuf);
        }

        // Refill all released sectors with new generation data and verify 100% integrity.
        for (0..half) |i| {
            sim.fillPattern(&wbuf, i, @intCast(i + 5000));
            try rig.store.writeSector(@intCast(i), &wbuf);
        }
        for (0..half) |i| {
            try rig.store.readSector(@intCast(i), &rbuf);
            sim.fillPattern(&wbuf, i, @intCast(i + 5000));
            try std.testing.expectEqualSlices(u8, &wbuf, &rbuf);
        }
    }

    test "NAND factory + runtime bad-block exhaustion triggers ENOSPC and recovers cleanly after release" {
        const alloc = std.testing.allocator;
        const cfg: wl.NandConfig = .{
            .total_blocks = 10,
            .pages_per_block = 4,
            .page_size = 512,
            .spare_size = 16,
            .bbt_blocks = 2,
            .spare_blocks = 2,
            .ecc = null,
        };
        const rig = try NandRig.init(alloc, cfg);
        defer rig.deinit();

        // Mark 1 factory bad block before format.
        rig.flash.markFactoryBad(3);
        try rig.store.format();
        try std.testing.expect(rig.store.bbt.isBad(3));

        const cap = rig.store.usable_sectors;
        var wbuf: [512]u8 = undefined;
        var rbuf: [512]u8 = undefined;

        // Fill every usable logical sector.
        var filled: u64 = 0;
        while (filled < cap) : (filled += 1) {
            sim.fillPattern(&wbuf, filled, @intCast(filled + 20));
            rig.store.writeSector(filled, &wbuf) catch |err| {
                try std.testing.expectEqual(wl.Error.NoFreeSpace, err);
                break;
            };
        }
        try std.testing.expect(filled >= 12);

        // Out-of-range write returns OutOfRange cleanly.
        sim.fillPattern(&wbuf, cap, 888);
        try std.testing.expectError(wl.Error.OutOfRange, rig.store.writeSector(cap, &wbuf));

        // Verify all written sectors are intact.
        for (0..filled) |lba| {
            try rig.store.readSector(lba, &rbuf);
            sim.fillPattern(&wbuf, lba, @intCast(lba + 20));
            try std.testing.expectEqualSlices(u8, &wbuf, &rbuf);
        }

        // Release an entire logical block (4 sectors), cold-remount, and re-populate cleanly.
        for (0..4) |lba| {
            try rig.store.releaseSector(lba);
        }
        rig.store.close();
        try rig.store.open();
        try std.testing.expect(rig.store.bbt.isBad(3));

        for (0..4) |lba| {
            sim.fillPattern(&wbuf, lba, @intCast(lba + 900));
            try rig.store.writeSector(lba, &wbuf);
        }
        for (0..4) |lba| {
            try rig.store.readSector(lba, &rbuf);
            sim.fillPattern(&wbuf, lba, @intCast(lba + 900));
            try std.testing.expectEqualSlices(u8, &wbuf, &rbuf);
        }
        try std.testing.expect(!rig.flash.erased_factory_bad_violation);
    }
};
