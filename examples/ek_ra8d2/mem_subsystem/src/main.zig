//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Drives each fw_mem memory-hierarchy layer in isolation.

const board = @import("ra8_board");
const hal = @import("ra8_hal");
const mem = @import("fw_mem");

const Ra8Err = u16;
const ok: Ra8Err = 0;
const no_mem: Ra8Err = 0x102;
const null_ptr: Ra8Err = 0x504;

const mem_uart_baud: u32 = 115200;
const mem_crc_init: u32 = 0xFFFFFFFF;
const mem_crc_xorout: u32 = 0xFFFFFFFF;
const mem_crc_poly: u32 = 0xEDB88320;
const mem_crc_bits: u32 = 8;
const mem_hex_nibbles: u32 = 8;
const mem_nibble_bits: u5 = 4;
const mem_nibble_mask: u32 = 0x0F;
const mem_dec_base: u32 = 10;

const mem_slab_pool_bytes: u32 = 512;
const mem_slab_cell_bytes: u32 = 64;
const mem_slab_cells: u32 = 8;
const mem_slab_freed: u32 = 3;

const mem_arena_pool_bytes: u32 = 4096;
const mem_arena_carve0: u32 = 1000;
const mem_arena_carve1: u32 = 2000;
const mem_arena_big: u32 = 2000;
const mem_arena_align0: u32 = 8;
const mem_arena_align1: u32 = 16;

const mem_tile_cell_bytes: u32 = 64;
const mem_tile_cells: u32 = 4;
const mem_tile_buckets: u32 = 8;
const mem_tile_distinct: u32 = 8;
const mem_tile_exp_hits: u32 = 4;
const mem_tile_exp_miss: u32 = 9;
const mem_tile_exp_evict: u32 = 5;
const mem_tile_dim: u16 = 16;

const mem_vmem_frame_bytes: u32 = 512;
const mem_vmem_frames: u32 = 4;
const mem_vmem_buckets: u32 = 8;
const mem_vmem_objs: u32 = 1;
const mem_vmem_obj_bytes: u64 = 1048576;
const mem_win_buf_bytes: usize = 1024;
const mem_win0_off: u64 = 0;
const mem_win0_len: u32 = 100;
const mem_win1_off: u64 = 500;
const mem_win1_len: u32 = 100;
const mem_win2_off: u64 = 1000;
const mem_win2_len: u32 = 1000;
const mem_win_eof_back: u64 = 50;
const mem_win_eof_len: u32 = 100;
const mem_win_past_len: u32 = 10;

const mem_gen_mul: u32 = 0x9E3779B1;
const mem_gen_add: u32 = 0x00A5A5A5;
const mem_gen_shift_a: u5 = 5;
const mem_gen_shift_b: u5 = 13;
const mem_gen_shift_out: u5 = 24;

const Ra8BoardBringupCfg = board.bringup.Cfg;
const Ra8BoardBringupOut = board.bringup.Rates;
const Ra8Slab = mem.Slab;
const FwArena = mem.Arena;
const Ra8TileKey = mem.tile_cache.Key;
const Ra8TileDims = mem.tile_cache.Dims;
const FwKeycacheCell = mem.keycache.Cell;
const Ra8Tile = mem.tile_cache.Tile;
const FwTileCacheCfg = mem.tile_cache.Cfg;
const FwTileCache = mem.Tiles;
const FwVmemFrame = mem.keycache.Cell;
const FwVmemKey = mem.vmem.Key;
const FwVmemCfg = mem.vmem.Cfg;
const FwVmem = mem.vmem.State;
const FwVmemStream = mem.vmem_stream.Stream;
const Ra8VsourceObj = mem.vsource.Obj;
const Ra8Vsource = mem.vsource.Registry;

fn fwArenaInit(a: *FwArena, base: [*]u8, size: u32) Ra8Err {
    return a.init(base, size).code();
}

fn fwTileCacheStats(tc: *const FwTileCache, hits: ?*u32, misses: ?*u32, evicts: ?*u32) Ra8Err {
    return tc.stats(hits, misses, evicts).code();
}

fn fwVmemStats(vm: *const FwVmem, hits: ?*u32, misses: ?*u32, evicts: ?*u32) Ra8Err {
    return mem.Pages.stats(vm, hits, misses, evicts).code();
}

fn fwVmemStreamReadChecked(st: *FwVmemStream, off: u64, buf: [*]u8, len: u32, out_got: *u32) Ra8Err {
    const res = mem.readStream(st, off, buf[0..len]);
    out_got.* = res.copied;
    return res.err.code();
}

const ra8_vsource_loader = mem.vsourceLoader;

const MemReport = struct {
    slab_free: u32 = 0,
    arena_free: u32 = 0,
    tile_hits: u32 = 0,
    tile_misses: u32 = 0,
    tile_evictions: u32 = 0,
    vmem_crc: u32 = 0,
    vmem_evictions: u32 = 0,
};

var slab_pool: [mem_slab_pool_bytes]u8 align(8) = @splat(0);
var arena_pool: [mem_arena_pool_bytes]u8 align(8) = @splat(0);
var tile_cells: [mem_tile_cells * mem_tile_cell_bytes]u8 align(8) = @splat(0);
var tile_keys: [mem_tile_cells]Ra8TileKey = @splat(.{});
var tile_dims: [mem_tile_cells]Ra8TileDims = @splat(.{});
var tile_meta: [mem_tile_cells]FwKeycacheCell = @splat(.{});
var tile_buckets: [mem_tile_buckets]i32 = @splat(0);
var vmem_frames: [mem_vmem_frames * mem_vmem_frame_bytes]u8 align(8) = @splat(0);
var vmem_fmeta: [mem_vmem_frames]FwVmemFrame = @splat(.{});
var vmem_fkeys: [mem_vmem_frames]FwVmemKey = @splat(.{});
var vmem_fbuckets: [mem_vmem_buckets]i32 = @splat(0);
var vmem_objs: [mem_vmem_objs]Ra8VsourceObj = @splat(.{});
var win_buf: [mem_win_buf_bytes]u8 = @splat(0);

const msg_boot = "mem-subsystem: boot 2KiB-resident-1MiB-paged\r\n";
const msg_fail_init = "mem: FAIL init\r\n";
const msg_fail_slab = "mem: FAIL slab\r\n";
const msg_fail_arena = "mem: FAIL arena\r\n";
const msg_fail_tile = "mem: FAIL tile\r\n";
const msg_fail_vmem = "mem: FAIL vmem\r\n";
const msg_slab = "mem: slab_free=";
const msg_arena = " arena_free=";
const msg_tile = " tile_evict=";
const msg_vmem = " vmem_crc=";
const msg_ok = " PASS\r\n";

fn memPrint(msg: []const u8) void {
    _ = board.console.write(msg);
}

fn memPanicHalt(msg: []const u8) noreturn {
    memPrint(msg);
    asm volatile ("bkpt #0");
    while (true) {
        asm volatile ("wfi");
    }
}

fn memCrc32Byte(crc_in: u32, b: u8) u32 {
    var crc = crc_in ^ @as(u32, b);
    var bit: u32 = 0;
    while (bit < mem_crc_bits) : (bit += 1) {
        const mask: u32 = if ((crc & 1) != 0) 0xFFFFFFFF else 0;
        crc = (crc >> 1) ^ (mem_crc_poly & mask);
    }
    return crc;
}

fn memGenByte(off: u64) u8 {
    const x: u32 = @truncate(off);
    var h: u32 = x ^ (x >> mem_gen_shift_a) ^ (x >> mem_gen_shift_b);
    h = (h *% mem_gen_mul) +% mem_gen_add;
    return @truncate(h >> mem_gen_shift_out);
}

fn memPrintHex(value: u32) void {
    var buf: [mem_hex_nibbles]u8 = undefined;
    var i: u32 = 0;
    while (i < mem_hex_nibbles) : (i += 1) {
        const shift: u5 = @intCast((mem_hex_nibbles - 1 - i) * mem_nibble_bits);
        const nib: u8 = @intCast((value >> shift) & mem_nibble_mask);
        buf[i] = if (nib < mem_dec_base) ('0' + nib) else ('A' + (nib - @as(u8, mem_dec_base)));
    }
    memPrint(&buf);
}

fn memPrintUint(value_in: u32) void {
    var value = value_in;
    var buf: [mem_dec_base]u8 = undefined;
    var n: usize = 0;
    if (value == 0) {
        buf[0] = '0';
        n = 1;
    }
    while (value > 0 and n < mem_dec_base) {
        buf[n] = @intCast('0' + (value % mem_dec_base));
        n += 1;
        value /= mem_dec_base;
    }
    var i: usize = 0;
    while (i < n) : (i += 1) {
        memPrint(buf[n - 1 - i ..][0..1]);
    }
}

fn memRunSlab(r: *MemReport) bool {
    var slab: Ra8Slab = .{};
    if (slab.init(&slab_pool, slab_pool.len, mem_slab_cell_bytes).code() != ok) return false;
    var cells: [mem_slab_cells]?*anyopaque = @splat(null);
    for (&cells) |*c| {
        if (slab.alloc(c).code() != ok) return false;
    }
    var extra: ?*anyopaque = null;
    if (slab.alloc(&extra).code() != no_mem) return false;
    var i: usize = 0;
    while (i < mem_slab_freed) : (i += 1) {
        if (slab.free(cells[i].?).code() != ok) return false;
    }
    var free_before: u32 = 0;
    if (slab.stats(&free_before, null).code() != ok or free_before != mem_slab_freed) return false;
    if (slab.init(&slab_pool, slab_pool.len, mem_slab_cell_bytes).code() != ok) return false;
    var total: u32 = 0;
    if (slab.stats(&r.slab_free, &total).code() != ok) return false;
    return total == mem_slab_cells and r.slab_free == mem_slab_cells;
}

fn memRunArena(r: *MemReport) bool {
    var arena: FwArena = .{};
    if (fwArenaInit(&arena, &arena_pool, arena_pool.len) != ok) return false;
    var b0: ?*anyopaque = null;
    var b1: ?*anyopaque = null;
    if (arena.carve(mem_arena_carve0, mem_arena_align0, &b0).code() != ok) return false;
    if (arena.carve(mem_arena_carve1, mem_arena_align1, &b1).code() != ok) return false;
    var big: ?*anyopaque = null;
    if (arena.carve(mem_arena_big, mem_arena_align0, &big).code() != no_mem) return false;
    if (fwArenaInit(&arena, &arena_pool, arena_pool.len) != ok) return false;
    r.arena_free = arena.remaining();
    return r.arena_free == mem_arena_pool_bytes;
}

fn memTileDecode(_: ?*anyopaque, key: ?*const Ra8TileKey, cell: ?[*]u8, cell_bytes: u32, out_w: ?*u16, out_h: ?*u16) Ra8Err {
    const dst = cell orelse return null_ptr;
    const k = key orelse return null_ptr;
    @memset(dst[0..cell_bytes], 0);
    dst[0] = @truncate(k.tile_x);
    if (out_w) |w| w.* = mem_tile_dim;
    if (out_h) |h| h.* = mem_tile_dim;
    return ok;
}

fn memTileTouch(tc: *FwTileCache, tx: u16) Ra8Err {
    const k: Ra8TileKey = .{ .tile_x = tx };
    return switch (tc.get(&k)) {
        .tile => |t| tc.put(t.pixels orelse return null_ptr).code(),
        .failed => |e| e.code(),
    };
}

fn memRunTiles(r: *MemReport) bool {
    var tc: FwTileCache = .{};
    const cfg: FwTileCacheCfg = .{
        .cell_mem = &tile_cells,
        .cell_bytes = mem_tile_cell_bytes,
        .cell_count = mem_tile_cells,
        .meta = &tile_meta,
        .keys = &tile_keys,
        .dims = &tile_dims,
        .buckets = &tile_buckets,
        .bucket_count = mem_tile_buckets,
        .decode = memTileDecode,
        .decode_ctx = null,
    };
    if (tc.init(&cfg).code() != ok) return false;
    var i: u32 = 0;
    while (i < mem_tile_distinct) : (i += 1) {
        if (memTileTouch(&tc, @intCast(i)) != ok) return false;
    }
    i = 0;
    while (i < mem_tile_cells) : (i += 1) {
        const tx: u16 = @intCast(mem_tile_distinct - 1 - i);
        if (memTileTouch(&tc, tx) != ok) return false;
    }
    if (memTileTouch(&tc, 0) != ok) return false;
    if (fwTileCacheStats(&tc, &r.tile_hits, &r.tile_misses, &r.tile_evictions) != ok) return false;
    return r.tile_hits == mem_tile_exp_hits and
        r.tile_misses == mem_tile_exp_miss and
        r.tile_evictions == mem_tile_exp_evict;
}

fn memBackingRead(_: ?*anyopaque, offset: u64, out: [*]u8, len: u32) Ra8Err {
    var i: u32 = 0;
    while (i < len) : (i += 1) {
        out[i] = memGenByte(offset + i);
    }
    return ok;
}

fn memStreamWindow(st: *FwVmemStream, off: u64, len: u32, crc: *u32, out_got: *usize) bool {
    var got: u32 = 0;
    if (fwVmemStreamReadChecked(st, off, &win_buf, len, &got) != ok) return false;
    var i: u32 = 0;
    while (i < got) : (i += 1) {
        if (win_buf[i] != memGenByte(off + i)) return false;
        crc.* = memCrc32Byte(crc.*, win_buf[i]);
    }
    out_got.* = got;
    return true;
}

fn memVmemReadWindows(st: *FwVmemStream, crc: *u32) bool {
    var got: usize = 0;
    if (!memStreamWindow(st, mem_win0_off, mem_win0_len, crc, &got) or got != mem_win0_len) return false;
    if (!memStreamWindow(st, mem_win1_off, mem_win1_len, crc, &got) or got != mem_win1_len) return false;
    if (!memStreamWindow(st, mem_win2_off, mem_win2_len, crc, &got) or got != mem_win2_len) return false;
    const eof_off: u64 = mem_vmem_obj_bytes - mem_win_eof_back;
    if (!memStreamWindow(st, eof_off, mem_win_eof_len, crc, &got) or got != mem_win_eof_back) return false;
    if (!memStreamWindow(st, mem_vmem_obj_bytes, mem_win_past_len, crc, &got) or got != 0) return false;
    return true;
}

fn memRunVmem(r: *MemReport) bool {
    var vs: Ra8Vsource = .{};
    if (mem.vsource.init(&vs, vmem_objs[0..mem_vmem_objs]).code() != ok) return false;
    var obj_id: u32 = 0;
    if (mem.vsource.addPaged(&vs, memBackingRead, null, 0, mem_vmem_obj_bytes, &obj_id).code() != ok) return false;
    var vm: FwVmem = .{};
    const vcfg: FwVmemCfg = .{
        .frame_mem = &vmem_frames,
        .frame_bytes = mem_vmem_frame_bytes,
        .frame_count = mem_vmem_frames,
        .meta = &vmem_fmeta,
        .keys = &vmem_fkeys,
        .buckets = &vmem_fbuckets,
        .bucket_count = mem_vmem_buckets,
        .loader = ra8_vsource_loader,
        .loader_ctx = &vs,
    };
    if (mem.Pages.init(&vm, &vcfg).code() != ok) return false;
    var st: FwVmemStream = .{};
    if (mem.vmem_stream.init(&st, &vm, obj_id, mem_vmem_obj_bytes).code() != ok) return false;
    var crc: u32 = mem_crc_init;
    if (!memVmemReadWindows(&st, &crc)) return false;
    r.vmem_crc = crc ^ mem_crc_xorout;
    if (fwVmemStats(&vm, null, null, &r.vmem_evictions) != ok) return false;
    return r.vmem_evictions >= 1;
}

fn memSetupOrHalt() void {
    const cfg: Ra8BoardBringupCfg = .{ .console_baud = mem_uart_baud };
    var out: Ra8BoardBringupOut = .{};
    if (board.bringup.run(&cfg, &out) != ok) memPanicHalt(msg_fail_init);
}

pub fn main() void {
    memSetupOrHalt();
    hal.isr.enableGlobals();
    memPrint(msg_boot);

    var r: MemReport = .{};
    if (!memRunSlab(&r)) memPanicHalt(msg_fail_slab);
    if (!memRunArena(&r)) memPanicHalt(msg_fail_arena);
    if (!memRunTiles(&r)) memPanicHalt(msg_fail_tile);
    if (!memRunVmem(&r)) memPanicHalt(msg_fail_vmem);

    memPrint(msg_slab);
    memPrintUint(r.slab_free);
    memPrint(msg_arena);
    memPrintUint(r.arena_free);
    memPrint(msg_tile);
    memPrintUint(r.tile_evictions);
    memPrint(msg_vmem);
    memPrintHex(r.vmem_crc);
    memPrint(msg_ok);

    while (true) {
        asm volatile ("wfi");
    }
}
