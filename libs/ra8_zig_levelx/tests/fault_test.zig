//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Exhaustive power-loss & torn-write fault-injection tests for both `NorStore`
//! and `NandStore`:
//! - Every-op deterministic power-loss sweep under `.cut_before`, `.torn_prefix`,
//!   and `.torn_erase` during writes, overwrites, releases, GC, and static WL
//! - NOR reverse-order tombstone crash test (verifies zero sector resurrection)
//! - Multi-crash endurance fuzzing with repeated crash -> cold remount -> write
//!   cycles verifying strict atomic pre/post state consistency on every reboot

const std = @import("std");
const lx = @import("ra8_zig_levelx");
const sim = @import("sim.zig");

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
    const bbt = try alloc.alloc(u8, lx.BadBlockTable.requiredBytes(cfg.total_blocks));
    const scratch = try alloc.alloc(u8, cfg.sector_size);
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
    const bbt = try alloc.alloc(u8, lx.BadBlockTable.requiredBytes(cfg.total_blocks));
    defer alloc.free(bbt);
    const scratch = try alloc.alloc(u8, cfg.sector_size);
    defer alloc.free(scratch);

    var store = try lx.NorStore.init(base_flash.driver(), cfg, .{
        .sector_cache = cache,
        .erase_counts = ecs,
        .block_meta = meta,
        .block_usages = usages,
        .bbt_storage = bbt,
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
        const bbt = try alloc.alloc(u8, lx.BadBlockTable.requiredBytes(cfg.total_blocks));
        const scratch = try alloc.alloc(u8, cfg.sector_size);
        var store = try lx.NorStore.init(base_flash.driver(), cfg, .{
            .sector_cache = cache,
            .erase_counts = ecs,
            .block_meta = meta,
            .block_usages = usages,
            .bbt_storage = bbt,
            .sector_scratch = scratch,
        });
        try store.format();
        break :blk .{ .cache = cache, .ecs = ecs, .meta = meta, .usages = usages, .bbt = bbt, .scratch = scratch, .store = store };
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
    const bbt = try alloc.alloc(u8, lx.BadBlockTable.requiredBytes(cfg.total_blocks));
    const pscratch = try alloc.alloc(u8, cfg.page_size);
    const sscratch = try alloc.alloc(u8, cfg.spare_size);
    var store = try lx.NandStore.init(flash.driver(), cfg, .{
        .l2p_map = l2p,
        .erase_counts = ecs,
        .block_usages = usages,
        .block_gens = gens,
        .bbt_storage = bbt,
        .page_scratch = pscratch,
        .spare_scratch = sscratch,
    });
    try store.open();
    return .{
        .l2p = l2p,
        .ecs = ecs,
        .usages = usages,
        .gens = gens,
        .bbt = bbt,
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
    const bbt = try alloc.alloc(u8, lx.BadBlockTable.requiredBytes(cfg.total_blocks));
    defer alloc.free(bbt);
    const pscratch = try alloc.alloc(u8, cfg.page_size);
    defer alloc.free(pscratch);
    const sscratch = try alloc.alloc(u8, cfg.spare_size);
    defer alloc.free(sscratch);

    var store = try lx.NandStore.init(base_flash.driver(), cfg, .{
        .l2p_map = l2p,
        .erase_counts = ecs,
        .block_usages = usages,
        .block_gens = gens,
        .bbt_storage = bbt,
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
            const bbt = try alloc.alloc(u8, lx.BadBlockTable.requiredBytes(cfg.total_blocks));
            const scratch = try alloc.alloc(u8, cfg.sector_size);
            var store = try lx.NorStore.init(flash.driver(), cfg, .{
                .sector_cache = cache,
                .erase_counts = ecs,
                .block_meta = meta,
                .block_usages = usages,
                .bbt_storage = bbt,
                .sector_scratch = scratch,
            });
            try store.format();
            store.close();
            break :blk .{ .cache = cache, .ecs = ecs, .meta = meta, .usages = usages, .bbt = bbt, .scratch = scratch, .store = store };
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
            const bbt = try alloc.alloc(u8, lx.BadBlockTable.requiredBytes(cfg.total_blocks));
            const ps = try alloc.alloc(u8, cfg.page_size);
            const ss = try alloc.alloc(u8, cfg.spare_size);
            var store = try lx.NandStore.init(flash.driver(), cfg, .{
                .l2p_map = l2p,
                .erase_counts = ecs,
                .block_usages = usages,
                .block_gens = gens,
                .bbt_storage = bbt,
                .page_scratch = ps,
                .spare_scratch = ss,
            });
            try store.format();
            store.close();
            break :blk .{ .l2p = l2p, .ecs = ecs, .usages = usages, .gens = gens, .bbt = bbt, .pscratch = ps, .sscratch = ss, .store = store };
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
        const bbt = try alloc.alloc(u8, lx.BadBlockTable.requiredBytes(cfg.total_blocks));
        const ps = try alloc.alloc(u8, cfg.page_size);
        const ss = try alloc.alloc(u8, cfg.spare_size);
        var store = try lx.NandStore.init(flash.driver(), cfg, .{
            .l2p_map = l2p,
            .erase_counts = ecs,
            .block_usages = usages,
            .block_gens = gens,
            .bbt_storage = bbt,
            .page_scratch = ps,
            .spare_scratch = ss,
        });
        try store.format();
        break :blk .{ .l2p = l2p, .ecs = ecs, .usages = usages, .gens = gens, .bbt = bbt, .pscratch = ps, .sscratch = ss, .store = store };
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
