//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Deterministic `ra8_wear_level` (+ crash-consistent FS transaction model over
//! `BlockBackend`) power-cut fault injector exercising 10,000+ flash
//! write/erase cut points (`RA8FW-1754`).

const std = @import("std");
const lx = @import("ra8_wear_level");
const sim = @import("sim.zig");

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
        const bbt = try alloc.alloc(u8, lx.BadBlockTable.requiredBytes(cfg.total_blocks));
        errdefer alloc.free(bbt);
        const scratch = try alloc.alloc(u8, cfg.sector_size);
        errdefer alloc.free(scratch);
        var store = try lx.NorStore.init(flash.driver(), cfg, .{
            .sector_cache = cache,
            .erase_counts = ecs,
            .block_meta = meta,
            .block_usages = usages,
            .bbt_storage = bbt,
            .sector_scratch = scratch,
        });
        try store.format();
        return .{
            .cache = cache,
            .ecs = ecs,
            .meta = meta,
            .usages = usages,
            .bbt = bbt,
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
        const bbt = try alloc.alloc(u8, lx.BadBlockTable.requiredBytes(cfg.total_blocks));
        errdefer alloc.free(bbt);
        const scratch = try alloc.alloc(u8, cfg.sector_size);
        errdefer alloc.free(scratch);
        var store = try lx.NorStore.init(flash.driver(), cfg, .{
            .sector_cache = cache,
            .erase_counts = ecs,
            .block_meta = meta,
            .block_usages = usages,
            .bbt_storage = bbt,
            .sector_scratch = scratch,
        });
        try store.open();
        return .{
            .cache = cache,
            .ecs = ecs,
            .meta = meta,
            .usages = usages,
            .bbt = bbt,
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
        const bbt = try alloc.alloc(u8, lx.BadBlockTable.requiredBytes(cfg.total_blocks));
        const page_buf = try alloc.alloc(u8, cfg.page_size);
        const spare_buf = try alloc.alloc(u8, cfg.spare_size);
        var store = try lx.NandStore.init(flash.driver(), cfg, .{
            .l2p_map = l2p,
            .erase_counts = ecs,
            .block_gens = gens,
            .block_usages = usages,
            .bbt_storage = bbt,
            .page_scratch = page_buf,
            .spare_scratch = spare_buf,
        });
        try store.open();
        return .{
            .l2p = l2p,
            .ecs = ecs,
            .gens = gens,
            .usages = usages,
            .bbt = bbt,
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

    // -----------------------------------------------------------------------
    // Phase 1: NOR deterministic cut-point sweep (>= 6,000 cut points)
    // -----------------------------------------------------------------------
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
        const bbt = try alloc.alloc(u8, lx.BadBlockTable.requiredBytes(nor_cfg.total_blocks));
        defer alloc.free(bbt);
        const scratch = try alloc.alloc(u8, nor_cfg.sector_size);
        defer alloc.free(scratch);

        var master = try lx.NorStore.init(base_flash.driver(), nor_cfg, .{
            .sector_cache = cache,
            .erase_counts = ecs,
            .block_meta = meta,
            .block_usages = usages,
            .bbt_storage = bbt,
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

    // -----------------------------------------------------------------------
    // Phase 2: NAND deterministic cut-point sweep (>= 4,000 cut points)
    // -----------------------------------------------------------------------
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
        const bbt = try alloc.alloc(u8, lx.BadBlockTable.requiredBytes(nand_cfg.total_blocks));
        defer alloc.free(bbt);
        const pbuf = try alloc.alloc(u8, nand_cfg.page_size);
        defer alloc.free(pbuf);
        const sbuf = try alloc.alloc(u8, nand_cfg.spare_size);
        defer alloc.free(sbuf);

        var master = try lx.NandStore.init(base_flash.driver(), nand_cfg, .{
            .l2p_map = l2p,
            .erase_counts = ecs,
            .block_gens = gens,
            .block_usages = usages,
            .bbt_storage = bbt,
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

// ---------------------------------------------------------------------------
// Crash-consistent FS superblock + data transaction model over BlockBackend
// (exercises BlockBackend + NorStore without modifying `libs/fw_fs`).
// ---------------------------------------------------------------------------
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
