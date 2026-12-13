//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Host simulation tests for `NandStore`: strict sequential programming,
//! factory bad-block handling, multi-sector write coalescing, wear-leveling,
//! runtime bad-block retirement + dual-slot persistent BBT survival across
//! power cycles, ECC single-bit correction + automatic read-disturb scrubbing,
//! and compact 16B OOB + 2048B/64B OOB large-page geometries.

const std = @import("std");
const lx = @import("ra8_zig_levelx");
const sim = @import("sim.zig");

const NandHarness = struct {
    allocator: std.mem.Allocator,
    sim_flash: sim.NandSim,
    l2p_map: []u32,
    erase_counts: []u32,
    block_usages: []lx.BlockUsage,
    block_gens: []u32,
    bbt_storage: []u8,
    page_scratch: []u8,
    spare_scratch: []u8,
    store: lx.NandStore,

    fn init(allocator: std.mem.Allocator, cfg: lx.NandConfig) !*NandHarness {
        const h = try allocator.create(NandHarness);
        h.allocator = allocator;
        h.sim_flash = try sim.NandSim.init(
            allocator,
            cfg.total_blocks,
            cfg.pages_per_block,
            cfg.page_size,
            cfg.spare_size,
        );
        h.l2p_map = try allocator.alloc(u32, cfg.total_blocks);
        h.erase_counts = try allocator.alloc(u32, cfg.total_blocks);
        h.block_usages = try allocator.alloc(lx.BlockUsage, cfg.total_blocks);
        h.block_gens = try allocator.alloc(u32, cfg.total_blocks);
        h.bbt_storage = try allocator.alloc(u8, lx.BadBlockTable.requiredBytes(cfg.total_blocks));
        h.page_scratch = try allocator.alloc(u8, cfg.page_size);
        h.spare_scratch = try allocator.alloc(u8, cfg.spare_size);

        h.store = try lx.NandStore.init(h.sim_flash.driver(), cfg, .{
            .l2p_map = h.l2p_map,
            .erase_counts = h.erase_counts,
            .block_usages = h.block_usages,
            .block_gens = h.block_gens,
            .bbt_storage = h.bbt_storage,
            .page_scratch = h.page_scratch,
            .spare_scratch = h.spare_scratch,
        });
        return h;
    }

    fn deinit(self: *NandHarness) void {
        self.sim_flash.deinit();
        self.allocator.free(self.l2p_map);
        self.allocator.free(self.erase_counts);
        self.allocator.free(self.block_usages);
        self.allocator.free(self.block_gens);
        self.allocator.free(self.bbt_storage);
        self.allocator.free(self.page_scratch);
        self.allocator.free(self.spare_scratch);
        self.allocator.destroy(self);
    }
};

test "NAND factory bad blocks never erased, format/write/read/release/reopen persists" {
    const alloc = std.testing.allocator;
    const cfg: lx.NandConfig = .{
        .total_blocks = 12,
        .pages_per_block = 8,
        .page_size = 512,
        .spare_size = 28,
        .bbt_blocks = 2,
        .spare_blocks = 2,
        .ecc = lx.SoftwareEcc.hook(512),
    };
    const h = try NandHarness.init(alloc, cfg);
    defer h.deinit();

    // Mark blocks 1 and 11 (top block!) as factory bad BEFORE format.
    h.sim_flash.markFactoryBad(1);
    h.sim_flash.markFactoryBad(11);

    // Unformatted chip returns NotFormatted.
    try std.testing.expectError(lx.Error.NotFormatted, h.store.open());

    try h.store.format();
    try std.testing.expect(!h.sim_flash.erased_factory_bad_violation);
    try std.testing.expect(!h.sim_flash.out_of_order_violation);
    try std.testing.expect(h.store.bbt.isFactoryBad(1));
    try std.testing.expect(h.store.bbt.isFactoryBad(11));
    try std.testing.expectEqual(@as(u32, 2), h.store.stats().bad_blocks);

    // Write full logical block via writeSectors (should coalesce into 1 COW commit!).
    var multi_w: [512 * 8]u8 = undefined;
    for (0..8) |p| {
        sim.fillPattern(multi_w[p * 512 .. (p + 1) * 512], p, 1);
    }
    const erases_before = h.store.stats().total_erases;
    try h.store.writeSectors(0, 8, &multi_w);
    try std.testing.expectEqual(erases_before, h.store.stats().total_erases);

    // Overwrite a single sector in the middle, release another sector.
    var wbuf: [512]u8 = undefined;
    var rbuf: [512]u8 = undefined;
    sim.fillPattern(&wbuf, 3, 99);
    try h.store.writeSector(3, &wbuf);
    try h.store.releaseSector(5);

    // Unmount and remount cleanly.
    h.store.close();
    try h.store.open();
    try std.testing.expect(h.store.bbt.isFactoryBad(1));
    try std.testing.expect(h.store.bbt.isFactoryBad(11));

    for (0..8) |p| {
        if (p == 5) {
            try std.testing.expectError(lx.Error.SectorNotFound, h.store.readSector(p, &rbuf));
        } else {
            try h.store.readSector(p, &rbuf);
            var exp: [512]u8 = undefined;
            sim.fillPattern(&exp, p, if (p == 3) 99 else 1);
            try std.testing.expectEqualSlices(u8, &exp, &rbuf);
        }
    }

    // Release entire logical block 0 and verify persistence across reboot.
    try h.store.releaseBlock(0);
    h.store.close();
    try h.store.open();
    try std.testing.expectError(lx.Error.SectorNotFound, h.store.readSector(0, &rbuf));
    try std.testing.expect(!h.sim_flash.erased_factory_bad_violation);
    try std.testing.expect(!h.sim_flash.out_of_order_violation);
}

test "NAND dynamic + static wear-leveling balances cold blocks under hot hammering" {
    const alloc = std.testing.allocator;
    const cfg: lx.NandConfig = .{
        .total_blocks = 12,
        .pages_per_block = 4,
        .page_size = 512,
        .spare_size = 28,
        .bbt_blocks = 2,
        .spare_blocks = 3,
        .max_wear_delta = 4,
        .ecc = lx.SoftwareEcc.hook(512),
    };
    const h = try NandHarness.init(alloc, cfg);
    defer h.deinit();
    try h.store.format();

    var wbuf: [512]u8 = undefined;
    var rbuf: [512]u8 = undefined;

    // Populate 3 cold logical blocks (blocks 0, 1, 2).
    for (0..12) |lba| {
        sim.fillPattern(&wbuf, lba, 1);
        try h.store.writeSector(lba, &wbuf);
    }

    // Hammer logical block 3 (sector 12) 120 times!
    for (0..120) |iter| {
        sim.fillPattern(&wbuf, 12, @intCast(iter + 2));
        try h.store.writeSector(12, &wbuf);
    }

    const st = h.store.stats();
    try std.testing.expect(st.static_wear_moves > 0);
    try std.testing.expect(st.wearSpread() <= 6);
    try std.testing.expect(st.min_erase_count >= 5);

    // All cold data must still be byte-for-byte intact.
    for (0..12) |lba| {
        try h.store.readSector(lba, &rbuf);
        sim.fillPattern(&wbuf, lba, 1);
        try std.testing.expectEqualSlices(u8, &wbuf, &rbuf);
    }
}

test "NAND runtime bad-block retirement survives reboot via persistent dual-slot BBT" {
    const alloc = std.testing.allocator;
    const cfg: lx.NandConfig = .{
        .total_blocks = 12,
        .pages_per_block = 4,
        .page_size = 512,
        .spare_size = 28,
        .bbt_blocks = 2,
        .spare_blocks = 4,
        .ecc = lx.SoftwareEcc.hook(512),
    };
    const h = try NandHarness.init(alloc, cfg);
    defer h.deinit();
    try h.store.format();

    var wbuf: [512]u8 = undefined;
    var rbuf: [512]u8 = undefined;
    sim.fillPattern(&wbuf, 0, 1);
    try h.store.writeSector(0, &wbuf);

    // Inject runtime program failure on block 2 (mid-block page 2!) and erase failure on block 3.
    h.sim_flash.fail_program_block = 2;
    h.sim_flash.fail_program_page = 2;
    h.sim_flash.fail_erase_block = 3;

    // Drive writes until both failing blocks are hit, retired, and transparently replaced.
    for (0..40) |iter| {
        const lba: u64 = @intCast(iter % 8);
        sim.fillPattern(&wbuf, lba, @intCast(iter + 10));
        try h.store.writeSector(lba, &wbuf);
    }

    try std.testing.expect(h.store.bbt.isBad(2));
    try std.testing.expect(h.store.bbt.isBad(3));
    try std.testing.expect(h.store.stats().bad_blocks >= 2);

    // Clear driver fault injection and REBOOT -> persistent BBT must remember bad blocks 2 and 3!
    h.sim_flash.fail_program_block = null;
    h.sim_flash.fail_erase_block = null;
    h.store.close();
    try h.store.open();
    try std.testing.expect(h.store.bbt.isBad(2));
    try std.testing.expect(h.store.bbt.isBad(3));

    // Verify all 8 sectors survived runtime failures intact.
    for (0..8) |lba| {
        try h.store.readSector(lba, &rbuf);
        // Latest iteration writing lba was 32 + lba.
        const latest_gen: u32 = @intCast(32 + lba + 10);
        sim.fillPattern(&wbuf, lba, latest_gen);
        try std.testing.expectEqualSlices(u8, &wbuf, &rbuf);
    }
}

test "NAND SoftwareEcc single-bit correction triggers read-disturb scrub; 2-bit fails cleanly" {
    const alloc = std.testing.allocator;
    const cfg: lx.NandConfig = .{
        .total_blocks = 10,
        .pages_per_block = 4,
        .page_size = 2048,
        .spare_size = 64,
        .bbt_blocks = 2,
        .spare_blocks = 2,
        .scrub_threshold = 1,
        .ecc = lx.SoftwareEcc.hook(2048),
    };
    const h = try NandHarness.init(alloc, cfg);
    defer h.deinit();
    try h.store.format();

    var wbuf: [2048]u8 = undefined;
    var rbuf: [2048]u8 = undefined;
    sim.fillPattern(&wbuf, 1, 77);
    try h.store.writeSector(1, &wbuf);

    // Flip 1 bit on the physical block holding logical block 0, page 1.
    const pb_before = h.l2p_map[0];
    h.sim_flash.flipDataBit(pb_before, 1, 1029, 3);

    // First read corrects the 1-bit flip AND scrubs the block to a fresh physical block!
    try h.store.readSector(1, &rbuf);
    try std.testing.expectEqualSlices(u8, &wbuf, &rbuf);
    const ecc_after_scrub = h.store.stats().ecc_corrections;
    try std.testing.expect(ecc_after_scrub >= 1);
    try std.testing.expectEqual(@as(u64, 1), h.store.stats().scrub_count);
    const pb_after = h.l2p_map[0];
    try std.testing.expect(pb_after != pb_before);

    // Subsequent read on the scrubbed block has 0 additional ECC corrections!
    try h.store.readSector(1, &rbuf);
    try std.testing.expectEqual(ecc_after_scrub, h.store.stats().ecc_corrections);

    // Flip 2 bits in the same 256-byte chunk -> must return EccUncorrectable!
    h.sim_flash.flipDataBit(pb_after, 1, 5, 1);
    h.sim_flash.flipDataBit(pb_after, 1, 12, 6);
    try std.testing.expectError(lx.Error.EccUncorrectable, h.store.readSector(1, &rbuf));
    try std.testing.expectEqual(@as(u64, 1), h.store.stats().ecc_failures);
}

test "NAND compact 16-byte OOB mode without ECC persists cleanly" {
    const alloc = std.testing.allocator;
    const cfg: lx.NandConfig = .{
        .total_blocks = 8,
        .pages_per_block = 4,
        .page_size = 512,
        .spare_size = 16,
        .bbt_blocks = 2,
        .spare_blocks = 2,
        .ecc = null,
    };
    const h = try NandHarness.init(alloc, cfg);
    defer h.deinit();
    try h.store.format();

    var wbuf: [512]u8 = undefined;
    var rbuf: [512]u8 = undefined;
    for (0..12) |lba| {
        sim.fillPattern(&wbuf, lba, @intCast(lba + 5));
        try h.store.writeSector(lba, &wbuf);
    }

    h.store.close();
    try h.store.open();
    for (0..12) |lba| {
        try h.store.readSector(lba, &rbuf);
        sim.fillPattern(&wbuf, lba, @intCast(lba + 5));
        try std.testing.expectEqualSlices(u8, &wbuf, &rbuf);
    }

    // Exercise BlockBackend adapter over NAND (unmapped sectors read back 0xFF).
    const be = lx.BlockBackend.fromNand(&h.store);
    const cap = try be.getCapacity();
    try std.testing.expectEqual(@as(u64, 16), cap.block_count);
    try std.testing.expectEqual(@as(u32, 512), cap.block_size);

    var r2: [1024]u8 = undefined;
    try be.readBlocks(11, 2, &r2);
    sim.fillPattern(&wbuf, 11, 16);
    try std.testing.expectEqualSlices(u8, &wbuf, r2[0..512]);
    try std.testing.expect(lx.types.isAllErased(r2[512..1024]));

    try be.releaseBlocks(11, 1);
    try be.readBlocks(11, 1, r2[0..512]);
    try std.testing.expect(lx.types.isAllErased(r2[0..512]));
}
