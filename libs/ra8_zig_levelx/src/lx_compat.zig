//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! LevelX NOR C-ABI compatibility layer (`_lx_nor_flash_*`) backed directly by
//! first-party `ra8_zig_levelx.NorStore`. Zero heap allocation.

const std = @import("std");
const builtin = @import("builtin");
const lx = @import("ra8_zig_levelx");

const ULONG = c_ulong;
const UINT = c_uint;

const k_lx_success: UINT = 0;
const k_lx_error: UINT = 1;
const k_lx_no_memory: UINT = 2;
const k_lx_sector_not_found: UINT = 3;

const k_lx_state_opened: ULONG = 0x4C58_4E4F;
const k_sector_bytes: u16 = 512;
const k_max_blocks: usize = 128;
const k_cache_entries: usize = 128;
const k_max_slots: usize = if (builtin.target.os.tag == .freestanding) 2 else 64;

pub const ReadFn = *const fn (?*ULONG, ?*ULONG, ULONG) callconv(.c) UINT;
pub const WriteFn = *const fn (?*ULONG, ?*ULONG, ULONG) callconv(.c) UINT;
pub const EraseFn = *const fn (ULONG, ULONG) callconv(.c) UINT;
pub const VerifyFn = *const fn (ULONG) callconv(.c) UINT;
pub const SysErrFn = *const fn (UINT) callconv(.c) UINT;
pub const InitFn = *const fn (*LX_NOR_FLASH) callconv(.c) UINT;

pub const LX_NOR_FLASH = extern struct {
    lx_nor_flash_state: ULONG = 0,
    lx_nor_flash_total_blocks: ULONG = 0,
    lx_nor_flash_words_per_block: ULONG = 0,
    lx_nor_flash_total_physical_sectors: ULONG = 0,
    lx_nor_flash_physical_sectors_per_block: ULONG = 0,
    lx_nor_flash_base_address: ?[*]ULONG = null,

    lx_nor_flash_words_per_sector: ULONG = 0,
    lx_nor_flash_mapped_block_sectors: ULONG = 0,
    lx_nor_flash_obsolete_block_sectors: ULONG = 0,
    lx_nor_flash_free_block_sectors: ULONG = 0,
    lx_nor_flash_sector_mapping_cache_enabled: ULONG = 0,
    lx_nor_flash_free_physical_sectors: ULONG = 0,
    lx_nor_flash_mapped_physical_sectors: ULONG = 0,
    lx_nor_flash_obsolete_physical_sectors: ULONG = 0,
    lx_nor_flash_minimum_erase_count: ULONG = 0,
    lx_nor_flash_minimum_erased_blocks: ULONG = 0,
    lx_nor_flash_maximum_erase_count: ULONG = 0,
    lx_nor_flash_maximum_erased_blocks: ULONG = 0,
    _lx_reserved_counter_12: ULONG = 0,
    _lx_reserved_counter_13: ULONG = 0,
    lx_nor_flash_diagnostic_sector_writes: ULONG = 0,
    lx_nor_flash_diagnostic_sector_reads: ULONG = 0,
    lx_nor_flash_diagnostic_sector_cache_hits: ULONG = 0,
    lx_nor_flash_diagnostic_sector_cache_misses: ULONG = 0,
    lx_nor_flash_diagnostic_physical_block_allocates: ULONG = 0,
    _lx_reserved_counters: [12]ULONG = @splat(0),

    lx_nor_flash_driver_read: ?ReadFn = null,
    lx_nor_flash_driver_write: ?WriteFn = null,
    lx_nor_flash_driver_block_erase: ?EraseFn = null,
    lx_nor_flash_driver_block_erased_verify: ?VerifyFn = null,
    lx_nor_flash_driver_system_error: ?SysErrFn = null,
    lx_nor_flash_sector_buffer: ?[*]ULONG = null,

    _tail: if (@sizeOf(ULONG) == 8) [64]u64 else [79]u32 = @splat(0),
};

comptime {
    if (builtin.target.ptrBitWidth() == 32) {
        if (@sizeOf(LX_NOR_FLASH) != 488) {
            @compileError("32-bit LX_NOR_FLASH size mismatch");
        }
        if (@offsetOf(LX_NOR_FLASH, "lx_nor_flash_free_physical_sectors") != 44) @compileError("offset 44 mismatch");
        if (@offsetOf(LX_NOR_FLASH, "lx_nor_flash_driver_read") != 148) @compileError("offset 148 mismatch");
        if (@offsetOf(LX_NOR_FLASH, "lx_nor_flash_sector_buffer") != 168) @compileError("offset 168 mismatch");
    }
}

const Slot = struct {
    in_use: bool = false,
    owner: ?*LX_NOR_FLASH = null,
    store: lx.NorStore = undefined,
    sector_cache: [k_cache_entries]lx.SectorCacheEntry = undefined,
    erase_counts: [k_max_blocks]u32 = undefined,
    block_meta: [k_max_blocks]lx.NorBlockMeta = undefined,
    block_usages: [k_max_blocks]lx.BlockUsage = undefined,
    bbt_storage: [lx.BadBlockTable.requiredBytes(k_max_blocks)]u8 = undefined,
    sector_scratch: [k_sector_bytes]u8 = undefined,
};

var s_slots: [k_max_slots]Slot = @splat(.{});

fn findSlot(nf: *LX_NOR_FLASH) ?*Slot {
    for (&s_slots) |*slot| {
        if (slot.in_use and slot.owner == nf) return slot;
    }
    return null;
}

fn allocSlot(nf: *LX_NOR_FLASH) ?*Slot {
    if (findSlot(nf)) |existing| return existing;
    for (&s_slots) |*slot| {
        if (!slot.in_use) {
            slot.in_use = true;
            slot.owner = nf;
            return slot;
        }
    }
    return null;
}

fn wordAddr(nf: *const LX_NOR_FLASH, word_off: usize) ?*ULONG {
    const base = nf.lx_nor_flash_base_address orelse return null;
    const base_int = @intFromPtr(base);
    return @ptrFromInt(base_int + word_off * @sizeOf(ULONG));
}

fn drvRead(ctx: ?*anyopaque, byte_offset: u64, dst: []u8) lx.Error!void {
    const nf: *LX_NOR_FLASH = @ptrCast(@alignCast(ctx orelse return lx.Error.DriverError));
    const read_fn = nf.lx_nor_flash_driver_read orelse return lx.Error.DriverError;
    const wsz = @sizeOf(ULONG);
    var pos: usize = 0;
    var word_buf: [128]ULONG = undefined;
    while (pos < dst.len) {
        const cur_off: usize = @intCast(byte_offset + pos);
        const w_idx = cur_off / wsz;
        const in_w = cur_off % wsz;
        const rem_words = (dst.len - pos + in_w + wsz - 1) / wsz;
        const chunk_words: usize = @min(rem_words, word_buf.len);
        const faddr = wordAddr(nf, w_idx) orelse return lx.Error.DriverError;
        if (read_fn(faddr, &word_buf[0], @intCast(chunk_words)) != k_lx_success) {
            return lx.Error.DriverError;
        }
        const raw: [*]const u8 = @ptrCast(&word_buf[0]);
        const take = @min(dst.len - pos, chunk_words * wsz - in_w);
        @memcpy(dst[pos .. pos + take], raw[in_w .. in_w + take]);
        pos += take;
    }
}

fn drvProgram(ctx: ?*anyopaque, byte_offset: u64, src: []const u8) lx.Error!void {
    const nf: *LX_NOR_FLASH = @ptrCast(@alignCast(ctx orelse return lx.Error.DriverError));
    const read_fn = nf.lx_nor_flash_driver_read orelse return lx.Error.DriverError;
    const write_fn = nf.lx_nor_flash_driver_write orelse return lx.Error.DriverError;
    const wsz = @sizeOf(ULONG);
    var pos: usize = 0;
    var word_buf: [128]ULONG = undefined;
    while (pos < src.len) {
        const cur_off: usize = @intCast(byte_offset + pos);
        const w_idx = cur_off / wsz;
        const in_w = cur_off % wsz;
        const rem_words = (src.len - pos + in_w + wsz - 1) / wsz;
        const chunk_words: usize = @min(rem_words, word_buf.len);
        const take = @min(src.len - pos, chunk_words * wsz - in_w);
        const faddr = wordAddr(nf, w_idx) orelse return lx.Error.DriverError;
        if (in_w != 0 or take != chunk_words * wsz) {
            if (read_fn(faddr, &word_buf[0], @intCast(chunk_words)) != k_lx_success) {
                return lx.Error.DriverError;
            }
        }
        const raw: [*]u8 = @ptrCast(&word_buf[0]);
        @memcpy(raw[in_w .. in_w + take], src[pos .. pos + take]);
        if (write_fn(faddr, &word_buf[0], @intCast(chunk_words)) != k_lx_success) {
            return lx.Error.DriverError;
        }
        pos += take;
    }
}

fn drvErase(ctx: ?*anyopaque, block: u32) lx.Error!void {
    const nf: *LX_NOR_FLASH = @ptrCast(@alignCast(ctx orelse return lx.Error.DriverError));
    const erase_fn = nf.lx_nor_flash_driver_block_erase orelse return lx.Error.DriverError;
    if (erase_fn(@intCast(block), 1) != k_lx_success) return lx.Error.DriverError;
}

fn drvVerifyErased(ctx: ?*anyopaque, block: u32) lx.Error!bool {
    const nf: *LX_NOR_FLASH = @ptrCast(@alignCast(ctx orelse return lx.Error.DriverError));
    const verify_fn = nf.lx_nor_flash_driver_block_erased_verify orelse return true;
    return verify_fn(@intCast(block)) == k_lx_success;
}

fn initStore(nf: *LX_NOR_FLASH, init_fn: InitFn) ?*Slot {
    if (init_fn(nf) != k_lx_success) return null;
    if (nf.lx_nor_flash_total_blocks == 0 or nf.lx_nor_flash_total_blocks > k_max_blocks) return null;
    const total_blocks: u32 = @intCast(nf.lx_nor_flash_total_blocks);
    const block_size_u64 = @as(u64, nf.lx_nor_flash_words_per_block) * @sizeOf(ULONG);
    if (block_size_u64 == 0 or block_size_u64 > std.math.maxInt(u32)) return null;
    const block_size: u32 = @intCast(block_size_u64);

    const slot = allocSlot(nf) orelse return null;
    const bufs: lx.NorBuffers = .{
        .sector_cache = slot.sector_cache[0..k_cache_entries],
        .erase_counts = slot.erase_counts[0..total_blocks],
        .block_meta = slot.block_meta[0..total_blocks],
        .block_usages = slot.block_usages[0..total_blocks],
        .bbt_storage = slot.bbt_storage[0..lx.BadBlockTable.requiredBytes(total_blocks)],
        .sector_scratch = &slot.sector_scratch,
    };
    const drv: lx.NorDriver = .{
        .ctx = nf,
        .readFn = drvRead,
        .programFn = drvProgram,
        .eraseBlockFn = drvErase,
        .verifyErasedFn = if (nf.lx_nor_flash_driver_block_erased_verify != null) drvVerifyErased else null,
    };
    const zcfg: lx.NorConfig = .{
        .total_blocks = total_blocks,
        .block_size = block_size,
        .sector_size = k_sector_bytes,
        .spare_blocks = 1,
        .logical_sectors = 0,
        .max_wear_delta = 16,
        .verify_erased = (nf.lx_nor_flash_driver_block_erased_verify != null),
    };
    slot.store = lx.NorStore.init(drv, zcfg, bufs) catch {
        slot.in_use = false;
        slot.owner = null;
        return null;
    };
    return slot;
}

fn syncStats(nf: *LX_NOR_FLASH, store: *const lx.NorStore) void {
    const st = store.stats();
    const total_blocks: u64 = store.cfg.total_blocks;
    const usable_per_block = @min(@as(u64, store.slots_per_block), st.usable_sectors / @max(total_blocks, 1));
    const ppb: ULONG = @intCast(usable_per_block + 1);
    nf.lx_nor_flash_physical_sectors_per_block = ppb;
    nf.lx_nor_flash_total_physical_sectors = @intCast(total_blocks * ppb);
    nf.lx_nor_flash_words_per_sector = k_sector_bytes / @sizeOf(ULONG);
    nf.lx_nor_flash_mapped_physical_sectors = @intCast(st.mapped_sectors);
    nf.lx_nor_flash_free_physical_sectors = @intCast(st.usable_sectors -| st.mapped_sectors);
    nf.lx_nor_flash_minimum_erase_count = st.min_erase_count;
    nf.lx_nor_flash_maximum_erase_count = st.max_erase_count;
    nf.lx_nor_flash_diagnostic_sector_writes = @truncate(st.total_writes);
    nf.lx_nor_flash_diagnostic_sector_reads = @truncate(st.total_reads);
    nf.lx_nor_flash_diagnostic_physical_block_allocates = @truncate(st.total_erases);
}

fn mapErr(err: lx.Error) UINT {
    return switch (err) {
        lx.Error.SectorNotFound => k_lx_sector_not_found,
        lx.Error.NoFreeSpace => k_lx_no_memory,
        else => k_lx_error,
    };
}

export fn _lx_nor_flash_initialize() callconv(.c) UINT {
    return k_lx_success;
}

export fn _lx_nor_flash_format(
    nor_flash_opt: ?*LX_NOR_FLASH,
    name: ?[*:0]u8,
    driver_init_opt: ?InitFn,
    extended_info: ?*anyopaque,
) callconv(.c) UINT {
    _ = name;
    _ = extended_info;
    const nf = nor_flash_opt orelse return k_lx_error;
    const init_fn = driver_init_opt orelse return k_lx_error;
    const slot = initStore(nf, init_fn) orelse return k_lx_error;
    slot.store.format() catch |err| return mapErr(err);
    nf.lx_nor_flash_state = k_lx_state_opened;
    syncStats(nf, &slot.store);
    return k_lx_success;
}

export fn _lx_nor_flash_open(
    nor_flash_opt: ?*LX_NOR_FLASH,
    name: ?[*:0]u8,
    driver_init_opt: ?InitFn,
) callconv(.c) UINT {
    _ = name;
    const nf = nor_flash_opt orelse return k_lx_error;
    const init_fn = driver_init_opt orelse return k_lx_error;
    const slot = initStore(nf, init_fn) orelse return k_lx_error;
    slot.store.open() catch |err| return mapErr(err);
    nf.lx_nor_flash_state = k_lx_state_opened;
    syncStats(nf, &slot.store);
    return k_lx_success;
}

export fn _lx_nor_flash_close(nor_flash_opt: ?*LX_NOR_FLASH) callconv(.c) UINT {
    const nf = nor_flash_opt orelse return k_lx_error;
    const slot = findSlot(nf) orelse return k_lx_error;
    slot.store.close();
    slot.in_use = false;
    slot.owner = null;
    nf.lx_nor_flash_state = 0;
    return k_lx_success;
}

export fn _lx_nor_flash_sector_read(
    nor_flash_opt: ?*LX_NOR_FLASH,
    logical_sector: ULONG,
    buffer_opt: ?*anyopaque,
) callconv(.c) UINT {
    const nf = nor_flash_opt orelse return k_lx_error;
    const buf: [*]u8 = @ptrCast(buffer_opt orelse return k_lx_error);
    const slot = findSlot(nf) orelse return k_lx_error;
    slot.store.readSector(@intCast(logical_sector), buf[0..k_sector_bytes]) catch |err| return mapErr(err);
    syncStats(nf, &slot.store);
    return k_lx_success;
}

export fn _lx_nor_flash_sector_write(
    nor_flash_opt: ?*LX_NOR_FLASH,
    logical_sector: ULONG,
    buffer_opt: ?*anyopaque,
) callconv(.c) UINT {
    const nf = nor_flash_opt orelse return k_lx_error;
    const buf: [*]const u8 = @ptrCast(buffer_opt orelse return k_lx_error);
    const slot = findSlot(nf) orelse return k_lx_error;
    slot.store.writeSector(@intCast(logical_sector), buf[0..k_sector_bytes]) catch |err| return mapErr(err);
    syncStats(nf, &slot.store);
    return k_lx_success;
}

export fn _lx_nor_flash_sector_release(
    nor_flash_opt: ?*LX_NOR_FLASH,
    logical_sector: ULONG,
) callconv(.c) UINT {
    const nf = nor_flash_opt orelse return k_lx_error;
    const slot = findSlot(nf) orelse return k_lx_error;
    slot.store.releaseSector(@intCast(logical_sector)) catch |err| return mapErr(err);
    syncStats(nf, &slot.store);
    return k_lx_success;
}
