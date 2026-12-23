//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Drives each fw_mem memory-hierarchy layer in isolation.

const board = @import("ra8_board");
const hal = @import("ra8_hal");
const mem = @import("fw_mem");

const ra8_err_t = u16;
const k_ra8_ok: ra8_err_t = 0;
const k_ra8_err_no_mem: ra8_err_t = 0x102;
const k_ra8_err_null_ptr: ra8_err_t = 0x504;

const k_mem_uart_baud: u32 = 115200;
const k_mem_crc_init: u32 = 0xFFFFFFFF;
const k_mem_crc_xorout: u32 = 0xFFFFFFFF;
const k_mem_crc_poly: u32 = 0xEDB88320;
const k_mem_crc_bits: u32 = 8;
const k_mem_hex_nibbles: u32 = 8;
const k_mem_nibble_bits: u5 = 4;
const k_mem_nibble_mask: u32 = 0x0F;
const k_mem_dec_base: u32 = 10;

const k_mem_slab_pool_bytes: u32 = 512;
const k_mem_slab_cell_bytes: u32 = 64;
const k_mem_slab_cells: u32 = 8;
const k_mem_slab_freed: u32 = 3;

const k_mem_arena_pool_bytes: u32 = 4096;
const k_mem_arena_carve0: u32 = 1000;
const k_mem_arena_carve1: u32 = 2000;
const k_mem_arena_big: u32 = 2000;
const k_mem_arena_align0: u32 = 8;
const k_mem_arena_align1: u32 = 16;

const k_mem_tile_cell_bytes: u32 = 64;
const k_mem_tile_cells: u32 = 4;
const k_mem_tile_buckets: u32 = 8;
const k_mem_tile_distinct: u32 = 8;
const k_mem_tile_exp_hits: u32 = 4;
const k_mem_tile_exp_miss: u32 = 9;
const k_mem_tile_exp_evict: u32 = 5;
const k_mem_tile_dim: u16 = 16;

const k_mem_vmem_frame_bytes: u32 = 512;
const k_mem_vmem_frames: u32 = 4;
const k_mem_vmem_buckets: u32 = 8;
const k_mem_vmem_objs: u32 = 1;
const k_mem_vmem_obj_bytes: u64 = 1048576;
const k_mem_win_buf_bytes: usize = 1024;
const k_mem_win0_off: u64 = 0;
const k_mem_win0_len: u32 = 100;
const k_mem_win1_off: u64 = 500;
const k_mem_win1_len: u32 = 100;
const k_mem_win2_off: u64 = 1000;
const k_mem_win2_len: u32 = 1000;
const k_mem_win_eof_back: u64 = 50;
const k_mem_win_eof_len: u32 = 100;
const k_mem_win_past_len: u32 = 10;

const k_mem_gen_mul: u32 = 0x9E3779B1;
const k_mem_gen_add: u32 = 0x00A5A5A5;
const k_mem_gen_shift_a: u5 = 5;
const k_mem_gen_shift_b: u5 = 13;
const k_mem_gen_shift_out: u5 = 24;

const ra8_board_bringup_cfg_t = board.bringup.Cfg;
const ra8_board_bringup_out_t = board.bringup.Rates;
const ra8_slab_t = extern struct { raw: [20]u8 align(4) = @splat(0) };
const fw_arena_t = extern struct { raw: [16]u8 align(4) = @splat(0) };
const ra8_tile_key_t = extern struct {
    image_id: u32 = 0,
    tile_x: u16 = 0,
    tile_y: u16 = 0,
    zoom: u16 = 0,
    pad: u16 = 0,
};
const ra8_tile_dims_t = extern struct { w: u16 = 0, h: u16 = 0 };
const fw_keycache_cell_t = extern struct { raw: [16]u8 align(4) = @splat(0) };
const ra8_tile_t = extern struct { pixels: ?[*]const u8 = null, width: u16 = 0, height: u16 = 0 };
const ra8_tile_decode_fn = *const fn (?*anyopaque, *const ra8_tile_key_t, [*]u8, u32, *u16, *u16) callconv(.c) ra8_err_t;
const fw_tile_cache_cfg_t = extern struct {
    cell_mem: [*]u8,
    cell_bytes: u32,
    cell_count: u32,
    meta: [*]fw_keycache_cell_t,
    keys: [*]ra8_tile_key_t,
    dims: [*]ra8_tile_dims_t,
    buckets: [*]i32,
    bucket_count: u32,
    decode: ra8_tile_decode_fn,
    decode_ctx: ?*anyopaque,
};
const fw_tile_cache_t = extern struct { raw: [104]u8 align(4) = @splat(0) };
const fw_vmem_frame_t = extern struct { raw: [16]u8 align(4) = @splat(0) };
const fw_vmem_key_t = extern struct { raw: [16]u8 align(8) = @splat(0) };
const fw_vmem_loader_fn = *const fn (?*anyopaque, u32, u64, [*]u8, u32) callconv(.c) ra8_err_t;
const fw_vmem_cfg_t = extern struct {
    frame_mem: [*]u8,
    frame_bytes: u32,
    frame_count: u32,
    meta: [*]fw_vmem_frame_t,
    keys: [*]fw_vmem_key_t,
    buckets: [*]i32,
    bucket_count: u32,
    loader: fw_vmem_loader_fn,
    loader_ctx: ?*anyopaque,
    protected_pct: u8 = 0,
};
const fw_vmem_t = extern struct { raw: [140]u8 align(4) = @splat(0) };
const fw_vmem_stream_t = extern struct { raw: [24]u8 align(8) = @splat(0) };
const ra8_vsource_obj_t = extern struct { raw: [32]u8 align(8) = @splat(0) };
const ra8_vsource_t = extern struct { raw: [12]u8 align(4) = @splat(0) };
const ra8_vsource_read_fn = *const fn (?*anyopaque, u64, ?[*]u8, u32) callconv(.c) ra8_err_t;

comptime {
    if (@sizeOf(ra8_slab_t) != 20) @compileError("slab");
    if (@sizeOf(fw_arena_t) != 16) @compileError("arena");
    if (@sizeOf(ra8_tile_key_t) != 12) @compileError("tile_key");
    if (@sizeOf(ra8_tile_dims_t) != 4) @compileError("tile_dims");
    if (@sizeOf(fw_keycache_cell_t) != 16) @compileError("kc_cell");
    if (@sizeOf(fw_tile_cache_t) != 104) @compileError("tile_cache");
    if (@sizeOf(fw_vmem_t) != 140) @compileError("vmem");
    if (@sizeOf(fw_vmem_stream_t) != 24) @compileError("vmem_stream");
    if (@sizeOf(ra8_vsource_obj_t) != 32) @compileError("vsource_obj");
    if (@sizeOf(ra8_vsource_t) != 12) @compileError("vsource");
}

extern fn fw_arena_init(a: *fw_arena_t, base: *anyopaque, size: u32) callconv(.c) ra8_err_t;
extern fn fw_tile_cache_stats(tc: *const fw_tile_cache_t, hits: ?*u32, misses: ?*u32, evicts: ?*u32) callconv(.c) ra8_err_t;
extern fn ra8_vsource_loader(ctx: ?*anyopaque, object_id: u32, offset: u64, dst: [*]u8, len: u32) callconv(.c) ra8_err_t;
extern fn fw_vmem_stats(vm: *const fw_vmem_t, hits: ?*u32, misses: ?*u32, evicts: ?*u32) callconv(.c) ra8_err_t;
extern fn fw_vmem_stream_read_checked(st: *fw_vmem_stream_t, off: u64, buf: [*]u8, len: u32, out_got: *u32) callconv(.c) ra8_err_t;

const mem_report_t = struct {
    slab_free: u32 = 0,
    arena_free: u32 = 0,
    tile_hits: u32 = 0,
    tile_misses: u32 = 0,
    tile_evictions: u32 = 0,
    vmem_crc: u32 = 0,
    vmem_evictions: u32 = 0,
};

var s_slab_pool: [k_mem_slab_pool_bytes]u8 align(8) = @splat(0);
var s_arena_pool: [k_mem_arena_pool_bytes]u8 align(8) = @splat(0);
var s_tile_cells: [k_mem_tile_cells * k_mem_tile_cell_bytes]u8 align(8) = @splat(0);
var s_tile_keys: [k_mem_tile_cells]ra8_tile_key_t = @splat(.{});
var s_tile_dims: [k_mem_tile_cells]ra8_tile_dims_t = @splat(.{});
var s_tile_meta: [k_mem_tile_cells]fw_keycache_cell_t = @splat(.{});
var s_tile_buckets: [k_mem_tile_buckets]i32 = @splat(0);
var s_vmem_frames: [k_mem_vmem_frames * k_mem_vmem_frame_bytes]u8 align(8) = @splat(0);
var s_vmem_fmeta: [k_mem_vmem_frames]fw_vmem_frame_t = @splat(.{});
var s_vmem_fkeys: [k_mem_vmem_frames]fw_vmem_key_t = @splat(.{});
var s_vmem_fbuckets: [k_mem_vmem_buckets]i32 = @splat(0);
var s_vmem_objs: [k_mem_vmem_objs]ra8_vsource_obj_t = @splat(.{});
var s_win_buf: [k_mem_win_buf_bytes]u8 = @splat(0);

const k_msg_boot = "mem-subsystem: boot 2KiB-resident-1MiB-paged\r\n";
const k_msg_fail_init = "mem: FAIL init\r\n";
const k_msg_fail_slab = "mem: FAIL slab\r\n";
const k_msg_fail_arena = "mem: FAIL arena\r\n";
const k_msg_fail_tile = "mem: FAIL tile\r\n";
const k_msg_fail_vmem = "mem: FAIL vmem\r\n";
const k_msg_slab = "mem: slab_free=";
const k_msg_arena = " arena_free=";
const k_msg_tile = " tile_evict=";
const k_msg_vmem = " vmem_crc=";
const k_msg_ok = " PASS\r\n";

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
    while (bit < k_mem_crc_bits) : (bit += 1) {
        const mask: u32 = if ((crc & 1) != 0) 0xFFFFFFFF else 0;
        crc = (crc >> 1) ^ (k_mem_crc_poly & mask);
    }
    return crc;
}

fn memGenByte(off: u64) u8 {
    const x: u32 = @truncate(off);
    var h: u32 = x ^ (x >> k_mem_gen_shift_a) ^ (x >> k_mem_gen_shift_b);
    h = (h *% k_mem_gen_mul) +% k_mem_gen_add;
    return @truncate(h >> k_mem_gen_shift_out);
}

fn memPrintHex(value: u32) void {
    var buf: [k_mem_hex_nibbles]u8 = undefined;
    var i: u32 = 0;
    while (i < k_mem_hex_nibbles) : (i += 1) {
        const shift: u5 = @intCast((k_mem_hex_nibbles - 1 - i) * k_mem_nibble_bits);
        const nib: u8 = @intCast((value >> shift) & k_mem_nibble_mask);
        buf[i] = if (nib < k_mem_dec_base) ('0' + nib) else ('A' + (nib - @as(u8, k_mem_dec_base)));
    }
    memPrint(&buf);
}

fn memPrintUint(value_in: u32) void {
    var value = value_in;
    var buf: [k_mem_dec_base]u8 = undefined;
    var n: usize = 0;
    if (value == 0) {
        buf[0] = '0';
        n = 1;
    }
    while (value > 0 and n < k_mem_dec_base) {
        buf[n] = @intCast('0' + (value % k_mem_dec_base));
        n += 1;
        value /= k_mem_dec_base;
    }
    var i: usize = 0;
    while (i < n) : (i += 1) {
        memPrint(buf[n - 1 - i ..][0..1]);
    }
}

fn memRunSlab(r: *mem_report_t) bool {
    var slab: ra8_slab_t = .{};
    if (mem.abi.ra8_slab_init(@ptrCast(&slab), &s_slab_pool, s_slab_pool.len, k_mem_slab_cell_bytes) != k_ra8_ok) return false;
    var cells: [k_mem_slab_cells]?*anyopaque = @splat(null);
    for (&cells) |*c| {
        if (mem.abi.ra8_slab_alloc(@ptrCast(&slab), c) != k_ra8_ok) return false;
    }
    var extra: ?*anyopaque = null;
    if (mem.abi.ra8_slab_alloc(@ptrCast(&slab), &extra) != k_ra8_err_no_mem) return false;
    var i: usize = 0;
    while (i < k_mem_slab_freed) : (i += 1) {
        if (mem.abi.ra8_slab_free(@ptrCast(&slab), cells[i].?) != k_ra8_ok) return false;
    }
    var free_before: u32 = 0;
    if (mem.abi.ra8_slab_stats(@ptrCast(&slab), &free_before, null) != k_ra8_ok or free_before != k_mem_slab_freed) return false;
    if (mem.abi.ra8_slab_init(@ptrCast(&slab), &s_slab_pool, s_slab_pool.len, k_mem_slab_cell_bytes) != k_ra8_ok) return false;
    var total: u32 = 0;
    if (mem.abi.ra8_slab_stats(@ptrCast(&slab), &r.slab_free, &total) != k_ra8_ok) return false;
    return total == k_mem_slab_cells and r.slab_free == k_mem_slab_cells;
}

fn memRunArena(r: *mem_report_t) bool {
    var arena: fw_arena_t = .{};
    if (fw_arena_init(&arena, &s_arena_pool, s_arena_pool.len) != k_ra8_ok) return false;
    var b0: ?*anyopaque = null;
    var b1: ?*anyopaque = null;
    if (mem.abi.fw_arena_carve(&arena, k_mem_arena_carve0, k_mem_arena_align0, &b0) != k_ra8_ok) return false;
    if (mem.abi.fw_arena_carve(&arena, k_mem_arena_carve1, k_mem_arena_align1, &b1) != k_ra8_ok) return false;
    var big: ?*anyopaque = null;
    if (mem.abi.fw_arena_carve(&arena, k_mem_arena_big, k_mem_arena_align0, &big) != k_ra8_err_no_mem) return false;
    if (fw_arena_init(&arena, &s_arena_pool, s_arena_pool.len) != k_ra8_ok) return false;
    if (mem.abi.fw_arena_remaining(&arena, &r.arena_free) != k_ra8_ok) return false;
    return r.arena_free == k_mem_arena_pool_bytes;
}

fn memTileDecode(_: ?*anyopaque, key: *const ra8_tile_key_t, cell: [*]u8, cell_bytes: u32, out_w: *u16, out_h: *u16) callconv(.c) ra8_err_t {
    @memset(cell[0..cell_bytes], 0);
    cell[0] = @truncate(key.tile_x);
    out_w.* = k_mem_tile_dim;
    out_h.* = k_mem_tile_dim;
    return k_ra8_ok;
}

fn memTileTouch(tc: *fw_tile_cache_t, tx: u16) ra8_err_t {
    const k: ra8_tile_key_t = .{ .tile_x = tx };
    var t: ra8_tile_t = .{};
    const err = mem.abi.fw_tile_cache_get(tc, @ptrCast(&k), @ptrCast(&t));
    if (err != k_ra8_ok) return err;
    return mem.abi.fw_tile_cache_put(tc, t.pixels);
}

fn memRunTiles(r: *mem_report_t) bool {
    var tc: fw_tile_cache_t = .{};
    const cfg: fw_tile_cache_cfg_t = .{
        .cell_mem = &s_tile_cells,
        .cell_bytes = k_mem_tile_cell_bytes,
        .cell_count = k_mem_tile_cells,
        .meta = &s_tile_meta,
        .keys = &s_tile_keys,
        .dims = &s_tile_dims,
        .buckets = &s_tile_buckets,
        .bucket_count = k_mem_tile_buckets,
        .decode = memTileDecode,
        .decode_ctx = null,
    };
    if (mem.abi.fw_tile_cache_init(&tc, @ptrCast(&cfg)) != k_ra8_ok) return false;
    var i: u32 = 0;
    while (i < k_mem_tile_distinct) : (i += 1) {
        if (memTileTouch(&tc, @intCast(i)) != k_ra8_ok) return false;
    }
    i = 0;
    while (i < k_mem_tile_cells) : (i += 1) {
        const tx: u16 = @intCast(k_mem_tile_distinct - 1 - i);
        if (memTileTouch(&tc, tx) != k_ra8_ok) return false;
    }
    if (memTileTouch(&tc, 0) != k_ra8_ok) return false;
    if (fw_tile_cache_stats(&tc, &r.tile_hits, &r.tile_misses, &r.tile_evictions) != k_ra8_ok) return false;
    return r.tile_hits == k_mem_tile_exp_hits and
        r.tile_misses == k_mem_tile_exp_miss and
        r.tile_evictions == k_mem_tile_exp_evict;
}

fn memBackingRead(_: ?*anyopaque, offset: u64, buf: ?[*]u8, len: u32) callconv(.c) ra8_err_t {
    const out = buf orelse return k_ra8_err_null_ptr;
    var i: u32 = 0;
    while (i < len) : (i += 1) {
        out[i] = memGenByte(offset + i);
    }
    return k_ra8_ok;
}

fn memStreamWindow(st: *fw_vmem_stream_t, off: u64, len: u32, crc: *u32, out_got: *usize) bool {
    var got: u32 = 0;
    if (fw_vmem_stream_read_checked(st, off, &s_win_buf, len, &got) != k_ra8_ok) return false;
    var i: u32 = 0;
    while (i < got) : (i += 1) {
        if (s_win_buf[i] != memGenByte(off + i)) return false;
        crc.* = memCrc32Byte(crc.*, s_win_buf[i]);
    }
    out_got.* = got;
    return true;
}

fn memVmemReadWindows(st: *fw_vmem_stream_t, crc: *u32) bool {
    var got: usize = 0;
    if (!memStreamWindow(st, k_mem_win0_off, k_mem_win0_len, crc, &got) or got != k_mem_win0_len) return false;
    if (!memStreamWindow(st, k_mem_win1_off, k_mem_win1_len, crc, &got) or got != k_mem_win1_len) return false;
    if (!memStreamWindow(st, k_mem_win2_off, k_mem_win2_len, crc, &got) or got != k_mem_win2_len) return false;
    const eof_off: u64 = k_mem_vmem_obj_bytes - k_mem_win_eof_back;
    if (!memStreamWindow(st, eof_off, k_mem_win_eof_len, crc, &got) or got != k_mem_win_eof_back) return false;
    if (!memStreamWindow(st, k_mem_vmem_obj_bytes, k_mem_win_past_len, crc, &got) or got != 0) return false;
    return true;
}

fn memRunVmem(r: *mem_report_t) bool {
    var vs: ra8_vsource_t = .{};
    if (mem.abi.ra8_vsource_init(&vs, &s_vmem_objs, k_mem_vmem_objs) != k_ra8_ok) return false;
    var obj_id: u32 = 0;
    if (mem.abi.ra8_vsource_add_paged(&vs, memBackingRead, null, 0, k_mem_vmem_obj_bytes, &obj_id) != k_ra8_ok) return false;
    var vm: fw_vmem_t = .{};
    const vcfg: fw_vmem_cfg_t = .{
        .frame_mem = &s_vmem_frames,
        .frame_bytes = k_mem_vmem_frame_bytes,
        .frame_count = k_mem_vmem_frames,
        .meta = &s_vmem_fmeta,
        .keys = &s_vmem_fkeys,
        .buckets = &s_vmem_fbuckets,
        .bucket_count = k_mem_vmem_buckets,
        .loader = ra8_vsource_loader,
        .loader_ctx = &vs,
    };
    if (mem.abi.fw_vmem_init(&vm, &vcfg) != k_ra8_ok) return false;
    var st: fw_vmem_stream_t = .{};
    if (mem.abi.fw_vmem_stream_init(&st, &vm, obj_id, k_mem_vmem_obj_bytes) != k_ra8_ok) return false;
    var crc: u32 = k_mem_crc_init;
    if (!memVmemReadWindows(&st, &crc)) return false;
    r.vmem_crc = crc ^ k_mem_crc_xorout;
    if (fw_vmem_stats(&vm, null, null, &r.vmem_evictions) != k_ra8_ok) return false;
    return r.vmem_evictions >= 1;
}

fn memSetupOrHalt() void {
    const cfg: ra8_board_bringup_cfg_t = .{ .console_baud = k_mem_uart_baud };
    var out: ra8_board_bringup_out_t = .{};
    if (board.bringup.run(&cfg, &out) != k_ra8_ok) memPanicHalt(k_msg_fail_init);
}

pub fn main() void {
    memSetupOrHalt();
    hal.isr.enableGlobals();
    memPrint(k_msg_boot);

    var r: mem_report_t = .{};
    if (!memRunSlab(&r)) memPanicHalt(k_msg_fail_slab);
    if (!memRunArena(&r)) memPanicHalt(k_msg_fail_arena);
    if (!memRunTiles(&r)) memPanicHalt(k_msg_fail_tile);
    if (!memRunVmem(&r)) memPanicHalt(k_msg_fail_vmem);

    memPrint(k_msg_slab);
    memPrintUint(r.slab_free);
    memPrint(k_msg_arena);
    memPrintUint(r.arena_free);
    memPrint(k_msg_tile);
    memPrintUint(r.tile_evictions);
    memPrint(k_msg_vmem);
    memPrintHex(r.vmem_crc);
    memPrint(k_msg_ok);

    while (true) {
        asm volatile ("wfi");
    }
}
