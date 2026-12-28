//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Host simulation tests for `NorStore`: geometry, format/reopen, 100% capacity
//! GC saturation, bounded RAM cache mode, dynamic + static wear-leveling,
//! runtime bad blocks, and ECC bit-flip correction/detection.

const std = @import("std");
const lx = @import("ra8_wear_level");
const sim = @import("sim.zig");

const NorHarness = struct {
    allocator: std.mem.Allocator,
    sim_flash: sim.NorSim,
    cache: []lx.SectorCacheEntry,
    erase_counts: []u32,
    block_meta: []lx.NorBlockMeta,
    block_usages: []lx.BlockUsage,
    bbt_storage: []u8,
    scratch: []u8,
    store: lx.NorStore,

    fn init(
        allocator: std.mem.Allocator,
        cfg: lx.NorConfig,
        cache_entries: usize,
    ) !*NorHarness {
        const h = try allocator.create(NorHarness);
        h.allocator = allocator;
        h.sim_flash = try sim.NorSim.init(allocator, cfg.total_blocks, cfg.block_size);
        h.cache = try allocator.alloc(lx.SectorCacheEntry, cache_entries);
        h.erase_counts = try allocator.alloc(u32, cfg.total_blocks);
        h.block_meta = try allocator.alloc(lx.NorBlockMeta, cfg.total_blocks);
        h.block_usages = try allocator.alloc(lx.BlockUsage, cfg.total_blocks);
        h.bbt_storage = try allocator.alloc(u8, lx.BadBlockTable.requiredBytes(cfg.total_blocks));
        h.scratch = try allocator.alloc(u8, cfg.sector_size);

        h.store = try lx.NorStore.init(h.sim_flash.driver(), cfg, .{
            .sector_cache = h.cache,
            .erase_counts = h.erase_counts,
            .block_meta = h.block_meta,
            .block_usages = h.block_usages,
            .bbt_storage = h.bbt_storage,
            .sector_scratch = h.scratch,
        });
        return h;
    }

    fn deinit(self: *NorHarness) void {
        self.sim_flash.deinit();
        self.allocator.free(self.cache);
        self.allocator.free(self.erase_counts);
        self.allocator.free(self.block_meta);
        self.allocator.free(self.block_usages);
        self.allocator.free(self.bbt_storage);
        self.allocator.free(self.scratch);
        self.allocator.destroy(self);
    }
};

test "NOR unformatted open fails, format/write/read/release/reopen persists" {
    const alloc = std.testing.allocator;
    const cfg: lx.NorConfig = .{
        .total_blocks = 8,
        .block_size = 4096,
        .sector_size = 512,
        .spare_blocks = 1,
    };
    const h = try NorHarness.init(alloc, cfg, 64);
    defer h.deinit();

    // Exact LevelX density on 4KB blocks: 7 slots/block -> (8-1)*7 - 1 = 48 usable sectors.
    try std.testing.expectEqual(@as(u16, 7), h.store.slots_per_block);
    try std.testing.expectEqual(@as(u32, 48), h.store.usable_sectors);

    // Unformatted flash must return NotFormatted.
    try std.testing.expectError(lx.Error.NotFormatted, h.store.open());

    try h.store.format();

    var wbuf: [512]u8 = undefined;
    var rbuf: [512]u8 = undefined;

    // Unmapped sector returns SectorNotFound.
    try std.testing.expectError(lx.Error.SectorNotFound, h.store.readSector(0, &rbuf));

    // Write, overwrite, and release.
    sim.fillPattern(&wbuf, 3, 1);
    try h.store.writeSector(3, &wbuf);
    try h.store.readSector(3, &rbuf);
    try std.testing.expectEqualSlices(u8, &wbuf, &rbuf);

    sim.fillPattern(&wbuf, 3, 2);
    try h.store.writeSector(3, &wbuf);
    try h.store.readSector(3, &rbuf);
    try std.testing.expectEqualSlices(u8, &wbuf, &rbuf);

    sim.fillPattern(&wbuf, 10, 7);
    try h.store.writeSector(10, &wbuf);
    try h.store.releaseSector(3);
    try std.testing.expectError(lx.Error.SectorNotFound, h.store.readSector(3, &rbuf));

    // Close and remount cleanly.
    h.store.close();
    try h.store.open();
    try std.testing.expectError(lx.Error.SectorNotFound, h.store.readSector(3, &rbuf));
    try h.store.readSector(10, &rbuf);
    try std.testing.expectEqualSlices(u8, &wbuf, &rbuf);

    // Re-formatting preserves cumulative erase counts rather than resetting to 1.
    const before_min = h.store.stats().min_erase_count;
    try h.store.format();
    try std.testing.expect(h.store.stats().min_erase_count >= before_min + 1);
}

test "NOR 100% capacity saturation + random overwrite & release stress (full L2P)" {
    const alloc = std.testing.allocator;
    const cfg: lx.NorConfig = .{
        .total_blocks = 6,
        .block_size = 4096,
        .sector_size = 512,
        .spare_blocks = 1,
        .max_wear_delta = 6,
    };
    const h = try NorHarness.init(alloc, cfg, 64);
    defer h.deinit();
    try h.store.format();

    const n = h.store.usable_sectors; // (6-1)*7 - 1 = 34 sectors
    const golden_present = try alloc.alloc(bool, n);
    defer alloc.free(golden_present);
    const golden_gen = try alloc.alloc(u32, n);
    defer alloc.free(golden_gen);
    @memset(golden_present, false);
    @memset(golden_gen, 0);

    var wbuf: [512]u8 = undefined;
    var rbuf: [512]u8 = undefined;
    var expected: [512]u8 = undefined;

    // Fill 100% of usable sectors first.
    for (0..n) |i| {
        const lba: u32 = @intCast(i);
        golden_gen[i] = 1;
        golden_present[i] = true;
        sim.fillPattern(&wbuf, lba, 1);
        try h.store.writeSector(lba, &wbuf);
    }

    // 400 random overwrites / releases / re-writes at full capacity!
    var prng = std.Random.DefaultPrng.init(0xC0FFEE_1611);
    const rng = prng.random();
    for (0..400) |step| {
        const lba = rng.uintLessThan(u32, n);
        if (step % 19 == 0) {
            try h.store.releaseSector(lba);
            golden_present[lba] = false;
        } else {
            golden_gen[lba] += 1;
            golden_present[lba] = true;
            sim.fillPattern(&wbuf, lba, golden_gen[lba]);
            try h.store.writeSector(lba, &wbuf);
        }
    }

    // Remount and verify EVERY logical sector against golden model.
    h.store.close();
    try h.store.open();
    for (0..n) |i| {
        const lba: u32 = @intCast(i);
        if (golden_present[i]) {
            try h.store.readSector(lba, &rbuf);
            sim.fillPattern(&expected, lba, golden_gen[i]);
            try std.testing.expectEqualSlices(u8, &expected, &rbuf);
        } else {
            try std.testing.expectError(lx.Error.SectorNotFound, h.store.readSector(lba, &rbuf));
        }
    }
    try std.testing.expect(h.store.stats().reclaim_count > 10);
}

test "NOR bounded tiny RAM cache mode matches golden model under thrashing" {
    const alloc = std.testing.allocator;
    const cfg: lx.NorConfig = .{
        .total_blocks = 8,
        .block_size = 4096,
        .sector_size = 512,
        .spare_blocks = 1,
    };
    // Only 4 cache entries for 48 logical sectors!
    const h = try NorHarness.init(alloc, cfg, 4);
    defer h.deinit();
    try std.testing.expect(!h.store.full_map_mode);
    try h.store.format();

    const n = h.store.usable_sectors;
    const golden_gen = try alloc.alloc(u32, n);
    defer alloc.free(golden_gen);
    @memset(golden_gen, 0);

    var wbuf: [512]u8 = undefined;
    var rbuf: [512]u8 = undefined;
    var expected: [512]u8 = undefined;

    var prng = std.Random.DefaultPrng.init(0xBEEF_0042);
    const rng = prng.random();
    for (0..250) |_| {
        const lba = rng.uintLessThan(u32, n);
        golden_gen[lba] += 1;
        sim.fillPattern(&wbuf, lba, golden_gen[lba]);
        try h.store.writeSector(lba, &wbuf);
    }

    for (0..n) |i| {
        const lba: u32 = @intCast(i);
        if (golden_gen[i] == 0) {
            try std.testing.expectError(lx.Error.SectorNotFound, h.store.readSector(lba, &rbuf));
        } else {
            try h.store.readSector(lba, &rbuf);
            sim.fillPattern(&expected, lba, golden_gen[i]);
            try std.testing.expectEqualSlices(u8, &expected, &rbuf);
        }
    }
}

test "NOR static wear-leveling balances cold blocks under hot-sector hammering" {
    const alloc = std.testing.allocator;
    const cfg: lx.NorConfig = .{
        .total_blocks = 8,
        .block_size = 4096,
        .sector_size = 512,
        .spare_blocks = 1,
        .max_wear_delta = 4,
    };
    const h = try NorHarness.init(alloc, cfg, 64);
    defer h.deinit();
    try h.store.format();

    var wbuf: [512]u8 = undefined;
    var rbuf: [512]u8 = undefined;

    // Write 14 cold sectors (fills 2 blocks completely) and NEVER overwrite them.
    for (0..14) |i| {
        sim.fillPattern(&wbuf, i, 1);
        try h.store.writeSector(@intCast(i), &wbuf);
    }

    // Hammer hot sectors 14..17 300 times!
    for (0..300) |iter| {
        const lba: u32 = 14 + @as(u32, @intCast(iter % 4));
        sim.fillPattern(&wbuf, lba, @intCast(iter + 10));
        try h.store.writeSector(lba, &wbuf);
    }

    const st = h.store.stats();
    try std.testing.expect(st.static_wear_moves > 0);
    // Erase counts across ALL blocks (including initially cold blocks) must stay tightly balanced!
    try std.testing.expect(st.wearSpread() <= 8);
    try std.testing.expect(st.min_erase_count >= 3);

    // Every cold sector must still read back byte-for-byte intact.
    for (0..14) |i| {
        try h.store.readSector(@intCast(i), &rbuf);
        sim.fillPattern(&wbuf, i, 1);
        try std.testing.expectEqualSlices(u8, &wbuf, &rbuf);
    }
}

test "NOR runtime bad-block retirement and SoftwareEcc correction/detection" {
    const alloc = std.testing.allocator;
    const cfg: lx.NorConfig = .{
        .total_blocks = 8,
        .block_size = 4096,
        .sector_size = 512,
        .spare_blocks = 2,
        .ecc = lx.SoftwareEcc.hook(512),
    };
    const h = try NorHarness.init(alloc, cfg, 64);
    defer h.deinit();
    try h.store.format();

    var wbuf: [512]u8 = undefined;
    var rbuf: [512]u8 = undefined;
    sim.fillPattern(&wbuf, 0, 1);
    try h.store.writeSector(0, &wbuf);

    // Locate physical slot of LBA 0 and flip 1 bit in its flash payload.
    const entry = h.cache[0];
    try std.testing.expect(entry.valid and entry.present);
    const data_region = @as(usize, h.store.slots_per_block) * 512;
    const data_off: usize = @as(usize, entry.block) * 4096 + (4096 - data_region) + @as(usize, entry.slot.?) * 512;
    h.sim_flash.flipBit(data_off + 123, 5);

    // Read must transparently correct the 1-bit flip via SoftwareEcc!
    try h.store.readSector(0, &rbuf);
    try std.testing.expectEqualSlices(u8, &wbuf, &rbuf);
    try std.testing.expectEqual(@as(u64, 1), h.store.stats().ecc_corrections);

    // Flip 2 bits in chunk 1 (bytes 256..511) -> must report EccUncorrectable!
    h.sim_flash.flipBit(data_off + 260, 0);
    h.sim_flash.flipBit(data_off + 270, 7);
    try std.testing.expectError(lx.Error.EccUncorrectable, h.store.readSector(0, &rbuf));
    try std.testing.expectEqual(@as(u64, 1), h.store.stats().ecc_failures);

    // Inject runtime erase failure on block 2 and hammer writes to trigger retirement.
    h.sim_flash.fail_erase_block = 2;
    for (0..80) |step| {
        const lba: u32 = @intCast(step % 10);
        sim.fillPattern(&wbuf, lba, @intCast(step + 20));
        try h.store.writeSector(lba, &wbuf);
    }
    try std.testing.expect(h.store.stats().bad_blocks >= 1);
    try std.testing.expect(h.store.bbt.isBad(2));
}

test "NOR large 64KB block / 1024B sector geometry and BlockBackend unmapped-0xFF semantics" {
    const alloc = std.testing.allocator;
    const cfg: lx.NorConfig = .{
        .total_blocks = 4,
        .block_size = 65536,
        .sector_size = 1024,
        .spare_blocks = 1,
    };
    const h = try NorHarness.init(alloc, cfg, 32);
    defer h.deinit();
    try h.store.format();

    // 65536 - 32 = 65504; 65504 / (1024 + 48) = 61 slots/block -> (4-1)*61 - 1 = 182 usable sectors.
    try std.testing.expectEqual(@as(u16, 61), h.store.slots_per_block);
    try std.testing.expectEqual(@as(u32, 182), h.store.usable_sectors);

    const be = lx.BlockBackend.fromNor(&h.store);
    const cap = try be.getCapacity();
    try std.testing.expectEqual(@as(u64, 182), cap.block_count);
    try std.testing.expectEqual(@as(u32, 1024), cap.block_size);

    var w2: [2048]u8 = undefined;
    sim.fillPattern(w2[0..1024], 4, 11);
    sim.fillPattern(w2[1024..2048], 5, 12);
    try be.writeBlocks(4, 2, &w2);

    // Multi-sector read spanning unmapped (3), mapped (4, 5), unmapped (6).
    var r4: [4096]u8 = undefined;
    try be.readBlocks(3, 4, &r4);
    try std.testing.expect(lx.types.isAllErased(r4[0..1024]));
    try std.testing.expectEqualSlices(u8, w2[0..1024], r4[1024..2048]);
    try std.testing.expectEqualSlices(u8, w2[1024..2048], r4[2048..3072]);
    try std.testing.expect(lx.types.isAllErased(r4[3072..4096]));

    try be.releaseBlocks(4, 1);
    try be.readBlocks(4, 1, r4[0..1024]);
    try std.testing.expect(lx.types.isAllErased(r4[0..1024]));
}
