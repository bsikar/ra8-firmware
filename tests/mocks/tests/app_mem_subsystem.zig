// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Integration test: mirrors the mem_subsystem example.
//! Exercises ra8_slab, fw_arena, fw_tile_cache, and fw_vmem_stream.

const std = @import("std");
const fw_err = @import("fw_core").err;
const fw_mem = @import("fw_mem");

fn tileCacheStats(tc: *const fw_mem.Tiles, hits: ?*u32, misses: ?*u32, evictions: ?*u32) fw_err.Err {
    return tc.stats(hits, misses, evictions).code();
}

fn vmemStats(vm: *const fw_mem.vmem.State, hits: ?*u32, misses: ?*u32, evictions: ?*u32) fw_err.Err {
    return fw_mem.Pages.stats(vm, hits, misses, evictions).code();
}

fn vmemStreamReadChecked(
    st: ?*fw_mem.vmem_stream.Stream,
    offset: u64,
    buf: ?*anyopaque,
    len: u32,
    out_read: ?*u32,
) fw_err.Err {
    const copied = out_read orelse return fw_err.null_ptr;
    copied.* = 0;
    const self = st orelse return fw_err.null_ptr;
    const dst = buf orelse return fw_err.null_ptr;
    const bytes = @as([*]u8, @ptrCast(dst))[0..len];
    const result = fw_mem.vmem_stream.readChecked(fw_mem.StreamCache, self, offset, bytes);
    copied.* = result.copied;
    return result.err.code();
}

const slab_pool_bytes: u32 = 512;
const slab_cell_bytes: u32 = 64;
const slab_cells: u32 = 8;
const slab_freed: u32 = 3;

const arena_pool_bytes: u32 = 4096;
const arena_carve0: u32 = 1000;
const arena_carve1: u32 = 2000;
const arena_big: u32 = 2000;
const arena_align0: u32 = 8;
const arena_align1: u32 = 16;

const tile_cell_bytes: u32 = 64;
const tile_cells: u32 = 4;
const tile_buckets: u32 = 8;
const tile_distinct: u32 = 8;
const tile_exp_hits: u32 = 4;
const tile_exp_miss: u32 = 9;
const tile_exp_evict: u32 = 5;
const tile_dim: u16 = 16;

const vmem_frame_bytes: u32 = 512;
const vmem_frames: u32 = 4;
const vmem_buckets: u32 = 8;
const vmem_objs: u32 = 1;
const vmem_obj_bytes: u32 = 1_048_576;
const win_buf_bytes: u32 = 1024;
const fail_obj_bytes: u32 = 2048;
const fail_read_bytes: u32 = 1024;
const probe_obj_id: u32 = 7;
const probe_obj_bytes: u32 = 1;
const win0_off: u32 = 0;
const win0_len: u32 = 100;
const win1_off: u32 = 500;
const win1_len: u32 = 100;
const win2_off: u32 = 1000;
const win2_len: u32 = 1000;
const win_eof_back: u32 = 50;
const win_eof_len: u32 = 100;
const win_past_len: u32 = 10;
const vmem_exp_crc: u32 = 0xD1E6_7963;

const gen_mul: u32 = 0x9E37_79B1;
const gen_add: u32 = 0x00A5_A5A5;
const gen_shift_a: u5 = 5;
const gen_shift_b: u5 = 13;
const gen_shift_out: u5 = 24;
const crc_init: u32 = 0xFFFF_FFFF;
const crc_xorout: u32 = 0xFFFF_FFFF;
const crc_poly: u32 = 0xEDB8_8320;
const crc_bits: u32 = 8;

fn genByte(off: u64) u8 {
    const x: u32 = @truncate(off);
    var h: u32 = x ^ (x >> gen_shift_a) ^ (x >> gen_shift_b);
    h = (h *% gen_mul) +% gen_add;
    return @truncate(h >> gen_shift_out);
}

fn crc32Byte(crc_in: u32, b: u8) u32 {
    var crc: u32 = crc_in ^ @as(u32, b);
    var bit: u32 = 0;
    while (bit < crc_bits) : (bit += 1) {
        const mask: u32 = if ((crc & 1) != 0) 0xFFFF_FFFF else 0;
        crc = (crc >> 1) ^ (crc_poly & mask);
    }
    return crc;
}

fn backingRead(ctx: ?*anyopaque, offset: u64, buf: ?[*]u8, len: u32) callconv(.c) fw_err.Err {
    _ = ctx;
    if (buf == null) {
        return fw_err.null_ptr;
    }
    var i: u32 = 0;
    while (i < len) : (i += 1) {
        buf.?[i] = genByte(offset + i);
    }
    return fw_err.ok;
}

fn failingBackingRead(ctx: ?*anyopaque, offset: u64, buf: ?[*]u8, len: u32) callconv(.c) fw_err.Err {
    _ = ctx;
    if (buf == null) {
        return fw_err.null_ptr;
    }
    if (offset >= vmem_frame_bytes) {
        return fw_err.hw_error;
    }
    var i: u32 = 0;
    while (i < len) : (i += 1) {
        buf.?[i] = genByte(offset + i);
    }
    return fw_err.ok;
}

fn tileDecode(
    ctx: ?*anyopaque,
    key: ?*const fw_mem.tile_cache.Key,
    cell: ?[*]u8,
    cell_bytes: u32,
    out_w: ?*u16,
    out_h: ?*u16,
) callconv(.c) fw_err.Err {
    _ = ctx;
    @memset(cell.?[0..cell_bytes], 0);
    cell.?[0] = @truncate(key.?.*.tile_x);
    out_w.?.* = tile_dim;
    out_h.?.* = tile_dim;
    return fw_err.ok;
}

fn tileTouch(tc: *fw_mem.Tiles, tx: u16) fw_err.Err {
    var k: fw_mem.tile_cache.Key = .{};
    k.tile_x = tx;
    var t: fw_mem.tile_cache.Tile = .{};
    const err = fw_mem.abi.fw_tile_cache_get(tc, &k, &t);
    if (err != fw_err.ok) {
        return err;
    }
    return fw_mem.abi.fw_tile_cache_put(tc, t.pixels);
}

fn memVerdict(slab_ok: bool, arena_ok: bool, tile_ok: bool, vmem_ok: bool) bool {
    return slab_ok and arena_ok and tile_ok and vmem_ok;
}

fn windowOk(got: usize, want: usize, bytes_match: bool) bool {
    return (got == want) and bytes_match;
}

test "mem_subsystem: slab alloc/free/reset" {
    const State = struct {
        var pool: [slab_pool_bytes]u8 align(8) = @splat(0);
    };
    var slab: fw_mem.Slab = .{};
    try std.testing.expectEqual(
        fw_err.ok,
        fw_mem.abi.ra8_slab_init(&slab, &State.pool[0], State.pool.len, slab_cell_bytes),
    );

    var cells: [slab_cells]?*anyopaque = @splat(null);
    for (&cells) |*cell| {
        try std.testing.expectEqual(fw_err.ok, fw_mem.abi.ra8_slab_alloc(&slab, cell));
    }
    var extra: ?*anyopaque = null;
    try std.testing.expectEqual(fw_err.no_mem, fw_mem.abi.ra8_slab_alloc(&slab, &extra));

    for (cells[0..slab_freed]) |cell| {
        try std.testing.expectEqual(fw_err.ok, fw_mem.abi.ra8_slab_free(&slab, cell));
    }
    var freev: u32 = 0;
    var total: u32 = 0;
    try std.testing.expectEqual(fw_err.ok, fw_mem.abi.ra8_slab_stats(&slab, &freev, &total));
    try std.testing.expectEqual(slab_freed, freev);
    try std.testing.expectEqual(slab_cells, total);

    try std.testing.expectEqual(
        fw_err.ok,
        fw_mem.abi.ra8_slab_init(&slab, &State.pool[0], State.pool.len, slab_cell_bytes),
    );
    try std.testing.expectEqual(fw_err.ok, fw_mem.abi.ra8_slab_stats(&slab, &freev, &total));
    try std.testing.expectEqual(slab_cells, freev);
}

test "mem_subsystem: arena carve/oversub/reset" {
    const State = struct {
        var pool: [arena_pool_bytes]u8 align(8) = @splat(0);
    };
    var arena: fw_mem.arena.Arena = .{};
    try std.testing.expectEqual(
        fw_err.ok,
        fw_mem.abi.fw_arena_init(&arena, &State.pool[0], State.pool.len),
    );

    var b0: ?*anyopaque = null;
    var b1: ?*anyopaque = null;
    try std.testing.expectEqual(
        fw_err.ok,
        fw_mem.abi.fw_arena_carve(&arena, arena_carve0, arena_align0, &b0),
    );
    try std.testing.expect(b0 != null);
    try std.testing.expectEqual(@as(usize, 0), @intFromPtr(b0.?) % arena_align0);
    try std.testing.expectEqual(
        fw_err.ok,
        fw_mem.abi.fw_arena_carve(&arena, arena_carve1, arena_align1, &b1),
    );
    try std.testing.expectEqual(@as(usize, 0), @intFromPtr(b1.?) % arena_align1);

    var big: ?*anyopaque = null;
    try std.testing.expectEqual(
        fw_err.no_mem,
        fw_mem.abi.fw_arena_carve(&arena, arena_big, arena_align0, &big),
    );

    try std.testing.expectEqual(
        fw_err.ok,
        fw_mem.abi.fw_arena_init(&arena, &State.pool[0], State.pool.len),
    );
    var rem: u32 = 0;
    try std.testing.expectEqual(fw_err.ok, fw_mem.abi.fw_arena_remaining(&arena, &rem));
    try std.testing.expectEqual(arena_pool_bytes, rem);
}

test "mem_subsystem: tile-cache overfill eviction" {
    const State = struct {
        var state_cells: [tile_cells * tile_cell_bytes]u8 align(8) = @splat(0);
        var state_keys: [tile_cells]fw_mem.tile_cache.Key = @splat(.{});
        var state_dims: [tile_cells]fw_mem.tile_cache.Dims = @splat(.{});
        var state_meta: [tile_cells]fw_mem.keycache.Cell = @splat(.{});
        var state_buckets: [tile_buckets]i32 = @splat(0);
    };

    var tc: fw_mem.Tiles = .{};
    var cfg: fw_mem.tile_cache.Cfg = .{};
    cfg.cell_mem = @ptrCast(&State.state_cells);
    cfg.cell_bytes = tile_cell_bytes;
    cfg.cell_count = tile_cells;
    cfg.meta = &State.state_meta;
    cfg.keys = &State.state_keys;
    cfg.dims = &State.state_dims;
    cfg.buckets = &State.state_buckets;
    cfg.bucket_count = tile_buckets;
    cfg.decode = tileDecode;
    cfg.decode_ctx = null;
    try std.testing.expectEqual(fw_err.ok, fw_mem.abi.fw_tile_cache_init(&tc, &cfg));

    var i: u32 = 0;
    while (i < tile_distinct) : (i += 1) {
        try std.testing.expectEqual(fw_err.ok, tileTouch(&tc, @intCast(i)));
    }
    i = 0;
    while (i < tile_cells) : (i += 1) {
        const tx: u16 = @intCast(tile_distinct - 1 - i);
        try std.testing.expectEqual(fw_err.ok, tileTouch(&tc, tx));
    }
    try std.testing.expectEqual(fw_err.ok, tileTouch(&tc, 0));

    var hits: u32 = 0;
    var miss: u32 = 0;
    var ev: u32 = 0;
    try std.testing.expectEqual(fw_err.ok, tileCacheStats(&tc, &hits, &miss, &ev));
    try std.testing.expectEqual(tile_exp_hits, hits);
    try std.testing.expectEqual(tile_exp_miss, miss);
    try std.testing.expectEqual(tile_exp_evict, ev);
}

fn streamWindow(
    st: *fw_mem.vmem_stream.Stream,
    off: u64,
    len: u32,
    crc: *u32,
    bytes_ok: *bool,
) usize {
    const State = struct {
        var state_buf: [win_buf_bytes]u8 = @splat(0);
    };
    var got: u32 = 0;
    if (vmemStreamReadChecked(st, off, &State.state_buf[0], len, &got) != fw_err.ok) {
        bytes_ok.* = false;
        return 0;
    }
    var ok = true;
    var i: u32 = 0;
    while (i < got) : (i += 1) {
        if (State.state_buf[i] != genByte(off + i)) {
            ok = false;
        }
        crc.* = crc32Byte(crc.*, State.state_buf[i]);
    }
    bytes_ok.* = ok;
    return got;
}

fn vmemStreamOpenBacking(
    vs: *fw_mem.vsource.Registry,
    vm: *fw_mem.vmem.State,
    st: *fw_mem.vmem_stream.Stream,
) !void {
    const State = struct {
        var frames: [vmem_frames * vmem_frame_bytes]u8 align(8) = @splat(0);
        var fmeta: [vmem_frames]fw_mem.keycache.Cell = @splat(.{});
        var fkeys: [vmem_frames]fw_mem.vmem.Key = @splat(.{});
        var fbuckets: [vmem_buckets]i32 = @splat(0);
        var objs: [vmem_objs]fw_mem.vsource.Obj = @splat(.{});
    };

    try std.testing.expectEqual(fw_err.ok, fw_mem.abi.ra8_vsource_init(vs, &State.objs, vmem_objs));
    var obj_id: u32 = 0;
    try std.testing.expectEqual(
        fw_err.ok,
        fw_mem.abi.ra8_vsource_add_paged(vs, backingRead, null, 0, vmem_obj_bytes, &obj_id),
    );

    var vcfg: fw_mem.vmem.Cfg = .{};
    vcfg.frame_mem = @ptrCast(&State.frames);
    vcfg.frame_bytes = vmem_frame_bytes;
    vcfg.frame_count = vmem_frames;
    vcfg.meta = &State.fmeta;
    vcfg.keys = &State.fkeys;
    vcfg.buckets = &State.fbuckets;
    vcfg.bucket_count = vmem_buckets;
    vcfg.loader = fw_mem.vsourceLoader;
    vcfg.loader_ctx = vs;
    try std.testing.expectEqual(fw_err.ok, fw_mem.abi.fw_vmem_init(vm, &vcfg));

    try std.testing.expectEqual(fw_err.ok, fw_mem.abi.fw_vmem_stream_init(st, vm, obj_id, vmem_obj_bytes));
}

test "mem_subsystem: vmem_stream windows over 1 MiB backing" {
    var vs: fw_mem.vsource.Registry = .{};
    var vm: fw_mem.vmem.State = .{};
    var st: fw_mem.vmem_stream.Stream = .{};
    try vmemStreamOpenBacking(&vs, &vm, &st);

    var crc: u32 = crc_init;
    var bok = false;
    var got: usize = 0;

    got = streamWindow(&st, win0_off, win0_len, &crc, &bok);
    try std.testing.expect(windowOk(got, win0_len, bok));
    got = streamWindow(&st, win1_off, win1_len, &crc, &bok);
    try std.testing.expect(windowOk(got, win1_len, bok));
    got = streamWindow(&st, win2_off, win2_len, &crc, &bok);
    try std.testing.expect(windowOk(got, win2_len, bok));

    const eof_off: u64 = vmem_obj_bytes - win_eof_back;
    got = streamWindow(&st, eof_off, win_eof_len, &crc, &bok);
    try std.testing.expect(windowOk(got, win_eof_back, bok));

    got = streamWindow(&st, vmem_obj_bytes, win_past_len, &crc, &bok);
    try std.testing.expect(windowOk(got, 0, bok));

    crc ^= crc_xorout;
    try std.testing.expectEqual(vmem_exp_crc, crc);

    var ev: u32 = 0;
    try std.testing.expectEqual(fw_err.ok, vmemStats(&vm, null, null, &ev));
    try std.testing.expect(ev >= 1);
}

// MC/DC: Decision `slab_ok && arena_ok && tile_ok && vmem_ok` (4 conditions, N+1 = 5 vectors).
test "mem_subsystem: verdict MC/DC" {
    try std.testing.expect(memVerdict(true, true, true, true));
    try std.testing.expect(!memVerdict(false, true, true, true));
    try std.testing.expect(!memVerdict(true, false, true, true));
    try std.testing.expect(!memVerdict(true, true, false, true));
    try std.testing.expect(!memVerdict(true, true, true, false));
}

// MC/DC: Decision `(got == want) && bytes_match` (2 conditions, N+1 = 3 vectors).
test "mem_subsystem: window_ok MC/DC" {
    try std.testing.expect(windowOk(win0_len, win0_len, true));
    try std.testing.expect(!windowOk(win_eof_back, win0_len, true));
    try std.testing.expect(!windowOk(win0_len, win0_len, false));
}

// MC/DC: Decision `if (fb == 0U)` in `fw_vmem_stream_init()`.
test "mem_subsystem: vmem_stream_init rejects a zero frame size" {
    var st: fw_mem.vmem_stream.Stream = .{};
    var vm: fw_mem.vmem.State = .{};

    try std.testing.expectEqual(
        fw_err.invalid_size,
        fw_mem.abi.fw_vmem_stream_init(&st, &vm, probe_obj_id, probe_obj_bytes),
    );
    try std.testing.expect(st.vm == null);
    try std.testing.expectEqual(@as(u32, 0), st.frame_bytes);
}

// MC/DC: Decision `if (fw_vmem_get(...) != k_ra8_ok)` inside `fw_vmem_stream_read()`.
test "mem_subsystem: vmem_stream_read stops at the first unloadable frame" {
    const State = struct {
        var ffrm: [vmem_frames * vmem_frame_bytes]u8 align(8) = @splat(0);
        var fmeta2: [vmem_frames]fw_mem.keycache.Cell = @splat(.{});
        var fkeys2: [vmem_frames]fw_mem.vmem.Key = @splat(.{});
        var fbuck2: [vmem_buckets]i32 = @splat(0);
        var objs2: [vmem_objs]fw_mem.vsource.Obj = @splat(.{});
        var out: [win_buf_bytes]u8 = @splat(0);
    };

    var vs: fw_mem.vsource.Registry = .{};
    var vm: fw_mem.vmem.State = .{};
    var obj_id: u32 = 0;
    try std.testing.expectEqual(fw_err.ok, fw_mem.abi.ra8_vsource_init(&vs, &State.objs2, vmem_objs));
    try std.testing.expectEqual(
        fw_err.ok,
        fw_mem.abi.ra8_vsource_add_paged(&vs, failingBackingRead, null, 0, fail_obj_bytes, &obj_id),
    );

    var vcfg: fw_mem.vmem.Cfg = .{};
    vcfg.frame_mem = @ptrCast(&State.ffrm);
    vcfg.frame_bytes = vmem_frame_bytes;
    vcfg.frame_count = vmem_frames;
    vcfg.meta = &State.fmeta2;
    vcfg.keys = &State.fkeys2;
    vcfg.buckets = &State.fbuck2;
    vcfg.bucket_count = vmem_buckets;
    vcfg.loader = fw_mem.vsourceLoader;
    vcfg.loader_ctx = &vs;
    try std.testing.expectEqual(fw_err.ok, fw_mem.abi.fw_vmem_init(&vm, &vcfg));

    var st: fw_mem.vmem_stream.Stream = .{};
    try std.testing.expectEqual(fw_err.ok, fw_mem.abi.fw_vmem_stream_init(&st, &vm, obj_id, fail_obj_bytes));

    var got: u32 = 0;
    const gerr = fw_mem.abi.fw_vmem_stream_read(&st, 0, &State.out[0], fail_read_bytes, &got);
    try std.testing.expect(gerr != fw_err.ok);
    try std.testing.expectEqual(vmem_frame_bytes, got);
    var bytes_ok = true;
    for (0..got) |i| {
        if (State.out[i] != genByte(i)) {
            bytes_ok = false;
        }
    }
    try std.testing.expect(bytes_ok);
}

fn vmemStreamOpenFaulting(
    vs: *fw_mem.vsource.Registry,
    vm: *fw_mem.vmem.State,
    st: *fw_mem.vmem_stream.Stream,
) !void {
    const State = struct {
        var cfrm: [vmem_frames * vmem_frame_bytes]u8 align(8) = @splat(0);
        var cmeta: [vmem_frames]fw_mem.keycache.Cell = @splat(.{});
        var ckeys: [vmem_frames]fw_mem.vmem.Key = @splat(.{});
        var cbuck: [vmem_buckets]i32 = @splat(0);
        var cobjs: [vmem_objs]fw_mem.vsource.Obj = @splat(.{});
    };

    try std.testing.expectEqual(fw_err.ok, fw_mem.abi.ra8_vsource_init(vs, &State.cobjs, vmem_objs));
    var obj_id: u32 = 0;
    try std.testing.expectEqual(
        fw_err.ok,
        fw_mem.abi.ra8_vsource_add_paged(vs, failingBackingRead, null, 0, fail_obj_bytes, &obj_id),
    );

    var vcfg: fw_mem.vmem.Cfg = .{};
    vcfg.frame_mem = @ptrCast(&State.cfrm);
    vcfg.frame_bytes = vmem_frame_bytes;
    vcfg.frame_count = vmem_frames;
    vcfg.meta = &State.cmeta;
    vcfg.keys = &State.ckeys;
    vcfg.buckets = &State.cbuck;
    vcfg.bucket_count = vmem_buckets;
    vcfg.loader = fw_mem.vsourceLoader;
    vcfg.loader_ctx = vs;
    try std.testing.expectEqual(fw_err.ok, fw_mem.abi.fw_vmem_init(vm, &vcfg));

    try std.testing.expectEqual(fw_err.ok, fw_mem.abi.fw_vmem_stream_init(st, vm, obj_id, fail_obj_bytes));
}

test "mem_subsystem: read_checked reports a failed frame, not a short EOF" {
    const State = struct {
        var cout: [win_buf_bytes]u8 = @splat(0);
    };

    var vs: fw_mem.vsource.Registry = .{};
    var vm: fw_mem.vmem.State = .{};
    var st: fw_mem.vmem_stream.Stream = .{};
    try vmemStreamOpenFaulting(&vs, &vm, &st);

    var read: u32 = 0xFFFF_FFFF;
    try std.testing.expectEqual(
        fw_err.hw_error,
        vmemStreamReadChecked(&st, 0, &State.cout[0], fail_read_bytes, &read),
    );
    try std.testing.expectEqual(vmem_frame_bytes, read);
    var bytes_ok = true;
    for (0..read) |i| {
        if (State.cout[i] != genByte(i)) {
            bytes_ok = false;
        }
    }
    try std.testing.expect(bytes_ok);

    var cookie_read: u32 = 0;
    const cookie_err = fw_mem.abi.fw_vmem_stream_read(&st, 0, &State.cout[0], fail_read_bytes, &cookie_read);
    try std.testing.expect(cookie_err != fw_err.ok);
    try std.testing.expectEqual(vmem_frame_bytes, cookie_read);

    read = 0;
    try std.testing.expectEqual(
        fw_err.ok,
        vmemStreamReadChecked(&st, 0, &State.cout[0], vmem_frame_bytes, &read),
    );
    try std.testing.expectEqual(vmem_frame_bytes, read);
}

test "mem_subsystem: read_checked argument refusals and clean EOF" {
    const State = struct {
        var state_buf: [win_buf_bytes]u8 = @splat(0);
    };
    var vs: fw_mem.vsource.Registry = .{};
    var vm: fw_mem.vmem.State = .{};
    var st: fw_mem.vmem_stream.Stream = .{};
    try vmemStreamOpenBacking(&vs, &vm, &st);

    var read: u32 = 0xFFFF_FFFF;
    try std.testing.expectEqual(
        fw_err.null_ptr,
        vmemStreamReadChecked(null, 0, &State.state_buf[0], State.state_buf.len, &read),
    );
    try std.testing.expectEqual(@as(u32, 0), read);
    read = 0xFFFF_FFFF;
    try std.testing.expectEqual(
        fw_err.null_ptr,
        vmemStreamReadChecked(&st, 0, null, State.state_buf.len, &read),
    );
    try std.testing.expectEqual(@as(u32, 0), read);
    try std.testing.expectEqual(
        fw_err.null_ptr,
        vmemStreamReadChecked(&st, 0, &State.state_buf[0], State.state_buf.len, null),
    );

    read = 0xFFFF_FFFF;
    try std.testing.expectEqual(
        fw_err.invalid_size,
        vmemStreamReadChecked(&st, 0, &State.state_buf[0], 0, &read),
    );
    try std.testing.expectEqual(@as(u32, 0), read);

    var unbound: fw_mem.vmem_stream.Stream = .{};
    unbound.vm = &vm;
    unbound.object_id = 0;
    unbound.frame_bytes = 0;
    unbound.size = 1;
    read = 0xFFFF_FFFF;
    try std.testing.expectEqual(
        fw_err.invalid_state,
        vmemStreamReadChecked(&unbound, 0, &State.state_buf[0], State.state_buf.len, &read),
    );
    try std.testing.expectEqual(@as(u32, 0), read);

    read = 0xFFFF_FFFF;
    try std.testing.expectEqual(
        fw_err.ok,
        vmemStreamReadChecked(&st, vmem_obj_bytes, &State.state_buf[0], State.state_buf.len, &read),
    );
    try std.testing.expectEqual(@as(u32, 0), read);

    read = 0;
    try std.testing.expectEqual(
        fw_err.ok,
        vmemStreamReadChecked(&st, vmem_obj_bytes - 1, &State.state_buf[0], State.state_buf.len, &read),
    );
    try std.testing.expectEqual(@as(u32, 1), read);
}
