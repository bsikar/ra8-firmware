//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Freestanding exported symbol API for `ra8_wear_level`.
//! Zero dynamic heap allocation: callers provide the handle storage and bounded
//! scratch/cache arena slice.

const std = @import("std");
const lx = @import("ra8_wear_level");

const Error = lx.Error;
const NorStore = lx.NorStore;
const NorDriver = lx.NorDriver;
const NorConfig = lx.NorConfig;
const NorBuffers = lx.NorBuffers;
const NorBlockMeta = lx.NorBlockMeta;
const SectorCacheEntry = lx.SectorCacheEntry;
const NandStore = lx.NandStore;
const NandDriver = lx.NandDriver;
const NandConfig = lx.NandConfig;
const NandBuffers = lx.NandBuffers;
const BadBlockTable = lx.BadBlockTable;
const BlockUsage = lx.BlockUsage;

pub const Status = enum(i32) {
    ok = 0,
    invalid_arg = -1,
    invalid_geometry = -2,
    not_formatted = -3,
    not_open = -4,
    out_of_range = -5,
    sector_not_found = -6,
    no_free_space = -7,
    bad_block = -8,
    ecc_uncorrectable = -9,
    erase_verify_failed = -10,
    driver_error = -11,
    corrupt_metadata = -12,
    buffer_too_small = -13,
    power_loss = -14,
};

fn mapError(err: Error) Status {
    return switch (err) {
        Error.InvalidConfig => .invalid_arg,
        Error.InvalidGeometry => .invalid_geometry,
        Error.NotFormatted => .not_formatted,
        Error.NotOpen => .not_open,
        Error.OutOfRange => .out_of_range,
        Error.SectorNotFound => .sector_not_found,
        Error.NoFreeSpace => .no_free_space,
        Error.BadBlock => .bad_block,
        Error.EccUncorrectable => .ecc_uncorrectable,
        Error.EraseVerifyFailed => .erase_verify_failed,
        Error.DriverError => .driver_error,
        Error.CorruptMetadata => .corrupt_metadata,
        Error.BufferTooSmall => .buffer_too_small,
        Error.PowerLoss => .power_loss,
    };
}

fn unmapDriverStatus(rc: i32) Error!void {
    if (rc == 0) return;
    if (rc == @backingInt(Status.power_loss)) return Error.PowerLoss;
    return Error.DriverError;
}

pub const CNorDriver = struct {
    ctx: ?*anyopaque = null,
    read_fn: ?*const fn (?*anyopaque, u64, [*]u8, u32) i32 = null,
    program_fn: ?*const fn (?*anyopaque, u64, [*]const u8, u32) i32 = null,
    erase_block_fn: ?*const fn (?*anyopaque, u32) i32 = null,
};

pub const CNorConfig = extern struct {
    total_blocks: u32 = 0,
    block_size: u32 = 0,
    sector_size: u16 = 512,
    enable_software_ecc: u8 = 0,
    verify_erased: u8 = 1,
    spare_blocks: u32 = 1,
    logical_sectors: u32 = 0,
    max_wear_delta: u32 = 16,
    cache_entries: u32 = 64,
};

pub const CNandDriver = struct {
    ctx: ?*anyopaque = null,
    read_page_fn: ?*const fn (?*anyopaque, u32, u32, [*]u8, u32, [*]u8, u32) i32 = null,
    program_page_fn: ?*const fn (?*anyopaque, u32, u32, [*]const u8, u32, [*]const u8, u32) i32 = null,
    erase_block_fn: ?*const fn (?*anyopaque, u32) i32 = null,
    mark_bad_block_fn: ?*const fn (?*anyopaque, u32) i32 = null,
};

pub const CNandConfig = extern struct {
    total_blocks: u32 = 0,
    pages_per_block: u32 = 0,
    page_size: u16 = 512,
    spare_size: u16 = 28,
    bbt_blocks: u32 = 2,
    spare_blocks: u32 = 2,
    logical_blocks: u32 = 0,
    max_wear_delta: u32 = 16,
    scrub_threshold: u32 = 1,
    enable_software_ecc: u8 = 0,
    reserved: [3]u8 = .{ 0, 0, 0 },
};

pub const CWearStats = extern struct {
    total_blocks: u32 = 0,
    good_blocks: u32 = 0,
    bad_blocks: u32 = 0,
    free_blocks: u32 = 0,
    usable_sectors: u64 = 0,
    mapped_sectors: u64 = 0,
    min_erase_count: u32 = 0,
    max_erase_count: u32 = 0,
    avg_erase_count: u32 = 0,
    _pad: u32 = 0,
    total_erases: u64 = 0,
    total_writes: u64 = 0,
    total_reads: u64 = 0,
    reclaim_count: u64 = 0,
    static_wear_moves: u64 = 0,
    ecc_corrections: u64 = 0,
    ecc_failures: u64 = 0,
    scrub_count: u64 = 0,
};

const NorHandleBox = struct {
    c_driver: CNorDriver,
    store: NorStore,
};

const NandHandleBox = struct {
    c_driver: CNandDriver,
    store: NandStore,
};

pub const CNorHandle = extern struct {
    _opaque: [512]u8 align(8) = @splat(0),
};

pub const CNandHandle = extern struct {
    _opaque: [512]u8 align(8) = @splat(0),
};

comptime {
    std.debug.assert(@sizeOf(CNorHandle) >= @sizeOf(NorHandleBox));
    std.debug.assert(@alignOf(CNorHandle) >= @alignOf(NorHandleBox));
    std.debug.assert(@sizeOf(CNandHandle) >= @sizeOf(NandHandleBox));
    std.debug.assert(@alignOf(CNandHandle) >= @alignOf(NandHandleBox));
}

fn norTrampolineRead(ctx: ?*anyopaque, off: u64, dst: []u8) Error!void {
    const raw = ctx orelse return Error.InvalidConfig;
    const drv: *const CNorDriver = @ptrCast(@alignCast(raw));
    const read_fn = drv.read_fn orelse return Error.InvalidConfig;
    const rc = read_fn(drv.ctx, off, dst.ptr, @intCast(dst.len));
    try unmapDriverStatus(rc);
}

fn norTrampolineProgram(ctx: ?*anyopaque, off: u64, src: []const u8) Error!void {
    const raw = ctx orelse return Error.InvalidConfig;
    const drv: *const CNorDriver = @ptrCast(@alignCast(raw));
    const program_fn = drv.program_fn orelse return Error.InvalidConfig;
    const rc = program_fn(drv.ctx, off, src.ptr, @intCast(src.len));
    try unmapDriverStatus(rc);
}

fn norTrampolineErase(ctx: ?*anyopaque, block: u32) Error!void {
    const raw = ctx orelse return Error.InvalidConfig;
    const drv: *const CNorDriver = @ptrCast(@alignCast(raw));
    const erase_fn = drv.erase_block_fn orelse return Error.InvalidConfig;
    const rc = erase_fn(drv.ctx, block);
    try unmapDriverStatus(rc);
}

fn nandTrampolineRead(ctx: ?*anyopaque, blk: u32, page: u32, dst: []u8, spare: []u8) Error!void {
    const raw = ctx orelse return Error.InvalidConfig;
    const drv: *const CNandDriver = @ptrCast(@alignCast(raw));
    const read_fn = drv.read_page_fn orelse return Error.InvalidConfig;
    const rc = read_fn(drv.ctx, blk, page, dst.ptr, @intCast(dst.len), spare.ptr, @intCast(spare.len));
    try unmapDriverStatus(rc);
}

fn nandTrampolineProgram(ctx: ?*anyopaque, blk: u32, page: u32, src: []const u8, spare: []const u8) Error!void {
    const raw = ctx orelse return Error.InvalidConfig;
    const drv: *const CNandDriver = @ptrCast(@alignCast(raw));
    const program_fn = drv.program_page_fn orelse return Error.InvalidConfig;
    const rc = program_fn(drv.ctx, blk, page, src.ptr, @intCast(src.len), spare.ptr, @intCast(spare.len));
    try unmapDriverStatus(rc);
}

fn nandTrampolineErase(ctx: ?*anyopaque, blk: u32) Error!void {
    const raw = ctx orelse return Error.InvalidConfig;
    const drv: *const CNandDriver = @ptrCast(@alignCast(raw));
    const erase_fn = drv.erase_block_fn orelse return Error.InvalidConfig;
    const rc = erase_fn(drv.ctx, blk);
    try unmapDriverStatus(rc);
}

fn nandTrampolineMarkBad(ctx: ?*anyopaque, blk: u32) Error!void {
    const raw = ctx orelse return Error.InvalidConfig;
    const drv: *const CNandDriver = @ptrCast(@alignCast(raw));
    if (drv.mark_bad_block_fn) |mfn| {
        try unmapDriverStatus(mfn(drv.ctx, blk));
    }
}

fn alignUp(val: usize, alignment: usize) Error!usize {
    const padded = std.math.add(usize, val, alignment - 1) catch return Error.InvalidConfig;
    return padded & ~(alignment - 1);
}

fn carveSlice(comptime T: type, arena: []u8, cursor: *usize, count: usize) Error![]T {
    const base_addr = std.math.add(usize, @intFromPtr(arena.ptr), cursor.*) catch return Error.BufferTooSmall;
    const aligned_addr = try alignUp(base_addr, @alignOf(T));
    const start = aligned_addr - @intFromPtr(arena.ptr);
    const bytes = std.math.mul(usize, count, @sizeOf(T)) catch return Error.BufferTooSmall;
    if (start > arena.len or bytes > arena.len - start) return Error.BufferTooSmall;
    cursor.* = start + bytes;
    const ptr: [*]T = @ptrFromInt(aligned_addr);
    return ptr[0..count];
}

/// Compute the exact worst-case scratch/RAM arena bytes required for `fw_lx_nor_init`.
pub fn fw_lx_nor_required_arena_bytes(cfg_opt: ?*const CNorConfig) usize {
    const cfg = cfg_opt orelse return 0;
    const cache_n: usize = if (cfg.cache_entries == 0) 1 else cfg.cache_entries;
    const tb: usize = cfg.total_blocks;
    var total: usize = 64; // alignment slack
    total = std.math.add(usize, total, std.math.mul(usize, cache_n, @sizeOf(SectorCacheEntry)) catch return 0) catch return 0;
    total = std.math.add(usize, total, std.math.mul(usize, tb, @sizeOf(u32)) catch return 0) catch return 0;
    total = std.math.add(usize, total, std.math.mul(usize, tb, @sizeOf(NorBlockMeta)) catch return 0) catch return 0;
    total = std.math.add(usize, total, std.math.mul(usize, tb, @sizeOf(BlockUsage)) catch return 0) catch return 0;
    total = std.math.add(usize, total, BadBlockTable.requiredBytes(cfg.total_blocks)) catch return 0;
    total = std.math.add(usize, total, cfg.sector_size) catch return 0;
    return total;
}

/// Compute the exact worst-case scratch/RAM arena bytes required for `fw_lx_nand_init`.
pub fn fw_lx_nand_required_arena_bytes(cfg_opt: ?*const CNandConfig) usize {
    const cfg = cfg_opt orelse return 0;
    const tb: usize = cfg.total_blocks;
    var total: usize = 64; // alignment slack
    total = std.math.add(usize, total, std.math.mul(usize, tb, @sizeOf(u32)) catch return 0) catch return 0;
    total = std.math.add(usize, total, std.math.mul(usize, tb, @sizeOf(u32)) catch return 0) catch return 0;
    total = std.math.add(usize, total, std.math.mul(usize, tb, @sizeOf(BlockUsage)) catch return 0) catch return 0;
    total = std.math.add(usize, total, std.math.mul(usize, tb, @sizeOf(u32)) catch return 0) catch return 0;
    total = std.math.add(usize, total, BadBlockTable.requiredBytes(cfg.total_blocks)) catch return 0;
    total = std.math.add(usize, total, cfg.page_size) catch return 0;
    total = std.math.add(usize, total, cfg.spare_size) catch return 0;
    return total;
}

pub fn fw_lx_nor_init(
    handle_opt: ?*CNorHandle,
    driver_opt: ?*const CNorDriver,
    cfg_opt: ?*const CNorConfig,
    arena_opt: ?[*]u8,
    arena_bytes: usize,
) i32 {
    const handle = handle_opt orelse return @backingInt(Status.invalid_arg);
    const c_drv = driver_opt orelse return @backingInt(Status.invalid_arg);
    const c_cfg = cfg_opt orelse return @backingInt(Status.invalid_arg);
    const arena_ptr = arena_opt orelse return @backingInt(Status.invalid_arg);
    if (c_drv.read_fn == null or c_drv.program_fn == null or c_drv.erase_block_fn == null) {
        return @backingInt(Status.invalid_arg);
    }

    const box: *NorHandleBox = @ptrCast(@alignCast(&handle._opaque));
    box.c_driver = c_drv.*;

    const arena = arena_ptr[0..arena_bytes];
    var cursor: usize = 0;
    const cache_n: usize = if (c_cfg.cache_entries == 0) 1 else c_cfg.cache_entries;

    const bufs: NorBuffers = .{
        .sector_cache = carveSlice(SectorCacheEntry, arena, &cursor, cache_n) catch |e| return @backingInt(mapError(e)),
        .erase_counts = carveSlice(u32, arena, &cursor, c_cfg.total_blocks) catch |e| return @backingInt(mapError(e)),
        .block_meta = carveSlice(NorBlockMeta, arena, &cursor, c_cfg.total_blocks) catch |e| return @backingInt(mapError(e)),
        .block_usages = carveSlice(BlockUsage, arena, &cursor, c_cfg.total_blocks) catch |e| return @backingInt(mapError(e)),
        .bbt_storage = carveSlice(u8, arena, &cursor, BadBlockTable.requiredBytes(c_cfg.total_blocks)) catch |e| return @backingInt(mapError(e)),
        .sector_scratch = carveSlice(u8, arena, &cursor, c_cfg.sector_size) catch |e| return @backingInt(mapError(e)),
    };

    const drv: NorDriver = .{
        .ctx = &box.c_driver,
        .readFn = norTrampolineRead,
        .programFn = norTrampolineProgram,
        .eraseBlockFn = norTrampolineErase,
    };

    const zcfg: NorConfig = .{
        .total_blocks = c_cfg.total_blocks,
        .block_size = c_cfg.block_size,
        .sector_size = c_cfg.sector_size,
        .spare_blocks = c_cfg.spare_blocks,
        .logical_sectors = c_cfg.logical_sectors,
        .max_wear_delta = c_cfg.max_wear_delta,
        .verify_erased = c_cfg.verify_erased != 0,
        .ecc = if (c_cfg.enable_software_ecc != 0) lx.SoftwareEcc.hook(c_cfg.sector_size) else null,
    };

    box.store = NorStore.init(drv, zcfg, bufs) catch |e| return @backingInt(mapError(e));
    return @backingInt(Status.ok);
}

pub fn fw_lx_nor_format(handle_opt: ?*CNorHandle) i32 {
    const handle = handle_opt orelse return @backingInt(Status.invalid_arg);
    const box: *NorHandleBox = @ptrCast(@alignCast(&handle._opaque));
    box.store.format() catch |e| return @backingInt(mapError(e));
    return @backingInt(Status.ok);
}

pub fn fw_lx_nor_open(handle_opt: ?*CNorHandle) i32 {
    const handle = handle_opt orelse return @backingInt(Status.invalid_arg);
    const box: *NorHandleBox = @ptrCast(@alignCast(&handle._opaque));
    box.store.open() catch |e| return @backingInt(mapError(e));
    return @backingInt(Status.ok);
}

pub fn fw_lx_nor_close(handle_opt: ?*CNorHandle) void {
    const handle = handle_opt orelse return;
    const box: *NorHandleBox = @ptrCast(@alignCast(&handle._opaque));
    box.store.close();
}

pub fn fw_lx_nor_read_sector(
    handle_opt: ?*CNorHandle,
    lba: u32,
    dst_opt: ?[*]u8,
    dst_len: u32,
) i32 {
    const handle = handle_opt orelse return @backingInt(Status.invalid_arg);
    const dst = dst_opt orelse return @backingInt(Status.invalid_arg);
    const box: *NorHandleBox = @ptrCast(@alignCast(&handle._opaque));
    box.store.readSector(lba, dst[0..dst_len]) catch |e| return @backingInt(mapError(e));
    return @backingInt(Status.ok);
}

pub fn fw_lx_nor_write_sector(
    handle_opt: ?*CNorHandle,
    lba: u32,
    src_opt: ?[*]const u8,
    src_len: u32,
) i32 {
    const handle = handle_opt orelse return @backingInt(Status.invalid_arg);
    const src = src_opt orelse return @backingInt(Status.invalid_arg);
    const box: *NorHandleBox = @ptrCast(@alignCast(&handle._opaque));
    box.store.writeSector(lba, src[0..src_len]) catch |e| return @backingInt(mapError(e));
    return @backingInt(Status.ok);
}

pub fn fw_lx_nor_release_sector(handle_opt: ?*CNorHandle, lba: u32) i32 {
    const handle = handle_opt orelse return @backingInt(Status.invalid_arg);
    const box: *NorHandleBox = @ptrCast(@alignCast(&handle._opaque));
    box.store.releaseSector(lba) catch |e| return @backingInt(mapError(e));
    return @backingInt(Status.ok);
}

pub fn fw_lx_nor_stats(handle_opt: ?*const CNorHandle, out_opt: ?*CWearStats) i32 {
    const handle = handle_opt orelse return @backingInt(Status.invalid_arg);
    const out = out_opt orelse return @backingInt(Status.invalid_arg);
    const box: *const NorHandleBox = @ptrCast(@alignCast(&handle._opaque));
    const s = box.store.stats();
    out.* = toCStats(s);
    return @backingInt(Status.ok);
}

pub fn fw_lx_nand_init(
    handle_opt: ?*CNandHandle,
    driver_opt: ?*const CNandDriver,
    cfg_opt: ?*const CNandConfig,
    arena_opt: ?[*]u8,
    arena_bytes: usize,
) i32 {
    const handle = handle_opt orelse return @backingInt(Status.invalid_arg);
    const c_drv = driver_opt orelse return @backingInt(Status.invalid_arg);
    const c_cfg = cfg_opt orelse return @backingInt(Status.invalid_arg);
    const arena_ptr = arena_opt orelse return @backingInt(Status.invalid_arg);
    if (c_drv.read_page_fn == null or c_drv.program_page_fn == null or c_drv.erase_block_fn == null) {
        return @backingInt(Status.invalid_arg);
    }

    const box: *NandHandleBox = @ptrCast(@alignCast(&handle._opaque));
    box.c_driver = c_drv.*;

    const arena = arena_ptr[0..arena_bytes];
    var cursor: usize = 0;

    const bufs: NandBuffers = .{
        .l2p_map = carveSlice(u32, arena, &cursor, c_cfg.total_blocks) catch |e| return @backingInt(mapError(e)),
        .erase_counts = carveSlice(u32, arena, &cursor, c_cfg.total_blocks) catch |e| return @backingInt(mapError(e)),
        .block_usages = carveSlice(BlockUsage, arena, &cursor, c_cfg.total_blocks) catch |e| return @backingInt(mapError(e)),
        .block_gens = carveSlice(u32, arena, &cursor, c_cfg.total_blocks) catch |e| return @backingInt(mapError(e)),
        .bbt_storage = carveSlice(u8, arena, &cursor, BadBlockTable.requiredBytes(c_cfg.total_blocks)) catch |e| return @backingInt(mapError(e)),
        .page_scratch = carveSlice(u8, arena, &cursor, c_cfg.page_size) catch |e| return @backingInt(mapError(e)),
        .spare_scratch = carveSlice(u8, arena, &cursor, c_cfg.spare_size) catch |e| return @backingInt(mapError(e)),
    };

    const drv: NandDriver = .{
        .ctx = &box.c_driver,
        .readPageFn = nandTrampolineRead,
        .programPageFn = nandTrampolineProgram,
        .eraseBlockFn = nandTrampolineErase,
        .markBadBlockFn = if (c_drv.mark_bad_block_fn != null) nandTrampolineMarkBad else null,
    };

    const zcfg: NandConfig = .{
        .total_blocks = c_cfg.total_blocks,
        .pages_per_block = c_cfg.pages_per_block,
        .page_size = c_cfg.page_size,
        .spare_size = c_cfg.spare_size,
        .bbt_blocks = c_cfg.bbt_blocks,
        .spare_blocks = c_cfg.spare_blocks,
        .logical_blocks = c_cfg.logical_blocks,
        .max_wear_delta = c_cfg.max_wear_delta,
        .scrub_threshold = c_cfg.scrub_threshold,
        .ecc = if (c_cfg.enable_software_ecc != 0) lx.SoftwareEcc.hook(c_cfg.page_size) else null,
    };

    box.store = NandStore.init(drv, zcfg, bufs) catch |e| return @backingInt(mapError(e));
    return @backingInt(Status.ok);
}

pub fn fw_lx_nand_format(handle_opt: ?*CNandHandle) i32 {
    const handle = handle_opt orelse return @backingInt(Status.invalid_arg);
    const box: *NandHandleBox = @ptrCast(@alignCast(&handle._opaque));
    box.store.format() catch |e| return @backingInt(mapError(e));
    return @backingInt(Status.ok);
}

pub fn fw_lx_nand_open(handle_opt: ?*CNandHandle) i32 {
    const handle = handle_opt orelse return @backingInt(Status.invalid_arg);
    const box: *NandHandleBox = @ptrCast(@alignCast(&handle._opaque));
    box.store.open() catch |e| return @backingInt(mapError(e));
    return @backingInt(Status.ok);
}

pub fn fw_lx_nand_close(handle_opt: ?*CNandHandle) void {
    const handle = handle_opt orelse return;
    const box: *NandHandleBox = @ptrCast(@alignCast(&handle._opaque));
    box.store.close();
}

pub fn fw_lx_nand_read_sector(
    handle_opt: ?*CNandHandle,
    lba: u64,
    dst_opt: ?[*]u8,
    dst_len: u32,
) i32 {
    const handle = handle_opt orelse return @backingInt(Status.invalid_arg);
    const dst = dst_opt orelse return @backingInt(Status.invalid_arg);
    const box: *NandHandleBox = @ptrCast(@alignCast(&handle._opaque));
    box.store.readSector(lba, dst[0..dst_len]) catch |e| return @backingInt(mapError(e));
    return @backingInt(Status.ok);
}

pub fn fw_lx_nand_write_sector(
    handle_opt: ?*CNandHandle,
    lba: u64,
    src_opt: ?[*]const u8,
    src_len: u32,
) i32 {
    const handle = handle_opt orelse return @backingInt(Status.invalid_arg);
    const src = src_opt orelse return @backingInt(Status.invalid_arg);
    const box: *NandHandleBox = @ptrCast(@alignCast(&handle._opaque));
    box.store.writeSector(lba, src[0..src_len]) catch |e| return @backingInt(mapError(e));
    return @backingInt(Status.ok);
}

pub fn fw_lx_nand_release_block(handle_opt: ?*CNandHandle, logical_block: u32) i32 {
    const handle = handle_opt orelse return @backingInt(Status.invalid_arg);
    const box: *NandHandleBox = @ptrCast(@alignCast(&handle._opaque));
    box.store.releaseBlock(logical_block) catch |e| return @backingInt(mapError(e));
    return @backingInt(Status.ok);
}

pub fn fw_lx_nand_stats(handle_opt: ?*const CNandHandle, out_opt: ?*CWearStats) i32 {
    const handle = handle_opt orelse return @backingInt(Status.invalid_arg);
    const out = out_opt orelse return @backingInt(Status.invalid_arg);
    const box: *const NandHandleBox = @ptrCast(@alignCast(&handle._opaque));
    out.* = toCStats(box.store.stats());
    return @backingInt(Status.ok);
}

fn toCStats(s: lx.WearStats) CWearStats {
    return .{
        .total_blocks = s.total_blocks,
        .good_blocks = s.good_blocks,
        .bad_blocks = s.bad_blocks,
        .free_blocks = s.free_blocks,
        .usable_sectors = s.usable_sectors,
        .mapped_sectors = s.mapped_sectors,
        .min_erase_count = s.min_erase_count,
        .max_erase_count = s.max_erase_count,
        .avg_erase_count = s.avg_erase_count,
        .total_erases = s.total_erases,
        .total_writes = s.total_writes,
        .total_reads = s.total_reads,
        .reclaim_count = s.reclaim_count,
        .static_wear_moves = s.static_wear_moves,
        .ecc_corrections = s.ecc_corrections,
        .ecc_failures = s.ecc_failures,
        .scrub_count = s.scrub_count,
    };
}

test {
    _ = c_abi_tests;
}

const c_abi_tests = struct {
    const c_abi = @import("levelx_api.zig");
    const sim = @import("sim");

    const CNorSimCtx = struct {
        flash: *sim.NorSim,
    };

    fn cNorRead(ctx: ?*anyopaque, off: u64, dst: [*]u8, len: u32) i32 {
        const c: *CNorSimCtx = @ptrCast(@alignCast(ctx.?));
        const drv = c.flash.driver();
        drv.read(off, dst[0..len]) catch return @backingInt(c_abi.Status.driver_error);
        return 0;
    }

    fn cNorProg(ctx: ?*anyopaque, off: u64, src: [*]const u8, len: u32) i32 {
        const c: *CNorSimCtx = @ptrCast(@alignCast(ctx.?));
        const drv = c.flash.driver();
        drv.program(off, src[0..len]) catch return @backingInt(c_abi.Status.driver_error);
        return 0;
    }

    fn cNorErase(ctx: ?*anyopaque, blk: u32) i32 {
        const c: *CNorSimCtx = @ptrCast(@alignCast(ctx.?));
        const drv = c.flash.driver();
        drv.eraseBlock(blk) catch return @backingInt(c_abi.Status.driver_error);
        return 0;
    }

    const CNandSimCtx = struct {
        flash: *sim.NandSim,
    };

    fn cNandRead(ctx: ?*anyopaque, blk: u32, pg: u32, dst: [*]u8, dlen: u32, sp: [*]u8, slen: u32) i32 {
        const c: *CNandSimCtx = @ptrCast(@alignCast(ctx.?));
        const drv = c.flash.driver();
        drv.readPage(blk, pg, dst[0..dlen], sp[0..slen]) catch return @backingInt(c_abi.Status.driver_error);
        return 0;
    }

    fn cNandProg(ctx: ?*anyopaque, blk: u32, pg: u32, src: [*]const u8, dlen: u32, sp: [*]const u8, slen: u32) i32 {
        const c: *CNandSimCtx = @ptrCast(@alignCast(ctx.?));
        const drv = c.flash.driver();
        drv.programPage(blk, pg, src[0..dlen], sp[0..slen]) catch return @backingInt(c_abi.Status.driver_error);
        return 0;
    }

    fn cNandErase(ctx: ?*anyopaque, blk: u32) i32 {
        const c: *CNandSimCtx = @ptrCast(@alignCast(ctx.?));
        const drv = c.flash.driver();
        drv.eraseBlock(blk) catch return @backingInt(c_abi.Status.driver_error);
        return 0;
    }

    test "C ABI NOR format, write, read, release, reopen, stats, and guard checks" {
        const alloc = std.testing.allocator;
        var flash = try sim.NorSim.init(alloc, 8, 4096);
        defer flash.deinit();

        var ctx: CNorSimCtx = .{ .flash = &flash };
        const drv: c_abi.CNorDriver = .{
            .ctx = &ctx,
            .read_fn = cNorRead,
            .program_fn = cNorProg,
            .erase_block_fn = cNorErase,
        };
        const cfg: c_abi.CNorConfig = .{
            .total_blocks = 8,
            .block_size = 4096,
            .sector_size = 512,
            .enable_software_ecc = 1,
            .verify_erased = 1,
            .spare_blocks = 1,
            .max_wear_delta = 8,
            .cache_entries = 16,
        };

        var handle: c_abi.CNorHandle = .{};
        // Null guards & undersized arena rejected cleanly.
        try std.testing.expectEqual(@backingInt(c_abi.Status.invalid_arg), c_abi.fw_lx_nor_init(null, &drv, &cfg, null, 0));
        var tiny: [32]u8 = undefined;
        try std.testing.expectEqual(@backingInt(c_abi.Status.buffer_too_small), c_abi.fw_lx_nor_init(&handle, &drv, &cfg, &tiny, tiny.len));

        const arena_len = c_abi.fw_lx_nor_required_arena_bytes(&cfg);
        const arena = try alloc.alloc(u8, arena_len);
        defer alloc.free(arena);

        try std.testing.expectEqual(@as(i32, 0), c_abi.fw_lx_nor_init(&handle, &drv, &cfg, arena.ptr, arena.len));
        try std.testing.expectEqual(@as(i32, 0), c_abi.fw_lx_nor_format(&handle));

        var wbuf: [512]u8 = undefined;
        var rbuf: [512]u8 = undefined;
        sim.fillPattern(&wbuf, 7, 42);
        try std.testing.expectEqual(@as(i32, 0), c_abi.fw_lx_nor_write_sector(&handle, 7, &wbuf, 512));
        try std.testing.expectEqual(@as(i32, 0), c_abi.fw_lx_nor_read_sector(&handle, 7, &rbuf, 512));
        try std.testing.expectEqualSlices(u8, &wbuf, &rbuf);

        c_abi.fw_lx_nor_close(&handle);
        try std.testing.expectEqual(@as(i32, 0), c_abi.fw_lx_nor_open(&handle));
        try std.testing.expectEqual(@as(i32, 0), c_abi.fw_lx_nor_read_sector(&handle, 7, &rbuf, 512));
        try std.testing.expectEqualSlices(u8, &wbuf, &rbuf);

        var st: c_abi.CWearStats = .{};
        try std.testing.expectEqual(@as(i32, 0), c_abi.fw_lx_nor_stats(&handle, &st));
        try std.testing.expectEqual(@as(u32, 8), st.total_blocks);
        try std.testing.expectEqual(@as(u64, 1), st.mapped_sectors);

        try std.testing.expectEqual(@as(i32, 0), c_abi.fw_lx_nor_release_sector(&handle, 7));
        try std.testing.expectEqual(@backingInt(c_abi.Status.sector_not_found), c_abi.fw_lx_nor_read_sector(&handle, 7, &rbuf, 512));
    }

    test "C ABI NAND format, write, read, release, reopen, and stats" {
        const alloc = std.testing.allocator;
        var flash = try sim.NandSim.init(alloc, 10, 4, 512, 28);
        defer flash.deinit();

        var ctx: CNandSimCtx = .{ .flash = &flash };
        const drv: c_abi.CNandDriver = .{
            .ctx = &ctx,
            .read_page_fn = cNandRead,
            .program_page_fn = cNandProg,
            .erase_block_fn = cNandErase,
        };
        const cfg: c_abi.CNandConfig = .{
            .total_blocks = 10,
            .pages_per_block = 4,
            .page_size = 512,
            .spare_size = 28,
            .bbt_blocks = 2,
            .spare_blocks = 2,
            .enable_software_ecc = 1,
        };

        var handle: c_abi.CNandHandle = .{};
        const arena_len = c_abi.fw_lx_nand_required_arena_bytes(&cfg);
        const arena = try alloc.alloc(u8, arena_len);
        defer alloc.free(arena);

        try std.testing.expectEqual(@as(i32, 0), c_abi.fw_lx_nand_init(&handle, &drv, &cfg, arena.ptr, arena.len));
        try std.testing.expectEqual(@as(i32, 0), c_abi.fw_lx_nand_format(&handle));

        var wbuf: [512]u8 = undefined;
        var rbuf: [512]u8 = undefined;
        sim.fillPattern(&wbuf, 5, 19);
        try std.testing.expectEqual(@as(i32, 0), c_abi.fw_lx_nand_write_sector(&handle, 5, &wbuf, 512));

        c_abi.fw_lx_nand_close(&handle);
        try std.testing.expectEqual(@as(i32, 0), c_abi.fw_lx_nand_open(&handle));
        try std.testing.expectEqual(@as(i32, 0), c_abi.fw_lx_nand_read_sector(&handle, 5, &rbuf, 512));
        try std.testing.expectEqualSlices(u8, &wbuf, &rbuf);

        var st: c_abi.CWearStats = .{};
        try std.testing.expectEqual(@as(i32, 0), c_abi.fw_lx_nand_stats(&handle, &st));
        try std.testing.expectEqual(@as(u32, 10), st.total_blocks);
        try std.testing.expectEqual(@as(u64, 24), st.usable_sectors);

        try std.testing.expectEqual(@as(i32, 0), c_abi.fw_lx_nand_release_block(&handle, 1));
        try std.testing.expectEqual(@backingInt(c_abi.Status.sector_not_found), c_abi.fw_lx_nand_read_sector(&handle, 5, &rbuf, 512));
    }
};
