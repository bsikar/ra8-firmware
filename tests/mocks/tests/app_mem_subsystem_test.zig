// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Integration test: mirrors the mem_subsystem example.
//! Exercises ra8_slab, ra8_arena, ra8_tile_cache, and ra8_vmem_stream.

const std = @import("std");
const c = @import("c");

const k_slab_pool_bytes: u32 = 512;
const k_slab_cell_bytes: u32 = 64;
const k_slab_cells: u32 = 8;
const k_slab_freed: u32 = 3;

const k_arena_pool_bytes: u32 = 4096;
const k_arena_carve0: u32 = 1000;
const k_arena_carve1: u32 = 2000;
const k_arena_big: u32 = 2000;
const k_arena_align0: u32 = 8;
const k_arena_align1: u32 = 16;

const k_tile_cell_bytes: u32 = 64;
const k_tile_cells: u32 = 4;
const k_tile_buckets: u32 = 8;
const k_tile_distinct: u32 = 8;
const k_tile_exp_hits: u32 = 4;
const k_tile_exp_miss: u32 = 9;
const k_tile_exp_evict: u32 = 5;
const k_tile_dim: u16 = 16;

const k_vmem_frame_bytes: u32 = 512;
const k_vmem_frames: u32 = 4;
const k_vmem_buckets: u32 = 8;
const k_vmem_objs: u32 = 1;
const k_vmem_obj_bytes: u32 = 1_048_576;
const k_win_buf_bytes: u32 = 1024;
const k_fail_obj_bytes: u32 = 2048;
const k_fail_read_bytes: u32 = 1024;
const k_probe_obj_id: u32 = 7;
const k_probe_obj_bytes: u32 = 1;
const k_win0_off: u32 = 0;
const k_win0_len: u32 = 100;
const k_win1_off: u32 = 500;
const k_win1_len: u32 = 100;
const k_win2_off: u32 = 1000;
const k_win2_len: u32 = 1000;
const k_win_eof_back: u32 = 50;
const k_win_eof_len: u32 = 100;
const k_win_past_len: u32 = 10;
const k_vmem_exp_crc: u32 = 0xD1E6_7963;

const k_gen_mul: u32 = 0x9E37_79B1;
const k_gen_add: u32 = 0x00A5_A5A5;
const k_gen_shift_a: u5 = 5;
const k_gen_shift_b: u5 = 13;
const k_gen_shift_out: u5 = 24;
const k_crc_init: u32 = 0xFFFF_FFFF;
const k_crc_xorout: u32 = 0xFFFF_FFFF;
const k_crc_poly: u32 = 0xEDB8_8320;
const k_crc_bits: u32 = 8;

fn genByte(off: u64) u8 {
    const x: u32 = @truncate(off);
    var h: u32 = x ^ (x >> k_gen_shift_a) ^ (x >> k_gen_shift_b);
    h = (h *% k_gen_mul) +% k_gen_add;
    return @truncate(h >> k_gen_shift_out);
}

fn crc32Byte(crc_in: u32, b: u8) u32 {
    var crc: u32 = crc_in ^ @as(u32, b);
    var bit: u32 = 0;
    while (bit < k_crc_bits) : (bit += 1) {
        const mask: u32 = if ((crc & 1) != 0) 0xFFFF_FFFF else 0;
        crc = (crc >> 1) ^ (k_crc_poly & mask);
    }
    return crc;
}

fn backingRead(ctx: ?*anyopaque, offset: u64, buf: [*c]u8, len: u32) callconv(.c) c.ra8_err_t {
    _ = ctx;
    if (buf == null) {
        return c.k_ra8_err_null_ptr;
    }
    var i: u32 = 0;
    while (i < len) : (i += 1) {
        buf[i] = genByte(offset + i);
    }
    return c.k_ra8_ok;
}

fn failingBackingRead(ctx: ?*anyopaque, offset: u64, buf: [*c]u8, len: u32) callconv(.c) c.ra8_err_t {
    _ = ctx;
    if (buf == null) {
        return c.k_ra8_err_null_ptr;
    }
    if (offset >= k_vmem_frame_bytes) {
        return c.k_ra8_err_hw_error;
    }
    var i: u32 = 0;
    while (i < len) : (i += 1) {
        buf[i] = genByte(offset + i);
    }
    return c.k_ra8_ok;
}

fn tileDecode(
    ctx: ?*anyopaque,
    key: [*c]const c.ra8_tile_key_t,
    cell: [*c]u8,
    cell_bytes: u32,
    out_w: [*c]u16,
    out_h: [*c]u16,
) callconv(.c) c.ra8_err_t {
    _ = ctx;
    @memset(cell[0..cell_bytes], 0);
    cell[0] = @truncate(key.*.tile_x);
    out_w.* = k_tile_dim;
    out_h.* = k_tile_dim;
    return c.k_ra8_ok;
}

fn tileTouch(tc: *c.ra8_tile_cache_t, tx: u16) c.ra8_err_t {
    var k = std.mem.zeroes(c.ra8_tile_key_t);
    k.tile_x = tx;
    var t = std.mem.zeroes(c.ra8_tile_t);
    const err = c.ra8_tile_cache_get(tc, &k, &t);
    if (err != c.k_ra8_ok) {
        return err;
    }
    return c.ra8_tile_cache_put(tc, t.pixels);
}

fn memVerdict(slab_ok: bool, arena_ok: bool, tile_ok: bool, vmem_ok: bool) bool {
    return slab_ok and arena_ok and tile_ok and vmem_ok;
}

fn windowOk(got: usize, want: usize, bytes_match: bool) bool {
    return (got == want) and bytes_match;
}

test "mem_subsystem: slab alloc/free/reset" {
    const State = struct {
        var s_pool: [k_slab_pool_bytes]u8 align(8) = @splat(0);
    };
    var slab = std.mem.zeroes(c.ra8_slab_t);
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_slab_init(&slab, &State.s_pool[0], State.s_pool.len, k_slab_cell_bytes),
    );

    var cells: [k_slab_cells]?*anyopaque = @splat(null);
    for (&cells) |*cell| {
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_slab_alloc(&slab, cell));
    }
    var extra: ?*anyopaque = null;
    try std.testing.expectEqual(c.k_ra8_err_no_mem, c.ra8_slab_alloc(&slab, &extra));

    for (cells[0..k_slab_freed]) |cell| {
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_slab_free(&slab, cell));
    }
    var freev: u32 = 0;
    var total: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_slab_stats(&slab, &freev, &total));
    try std.testing.expectEqual(k_slab_freed, freev);
    try std.testing.expectEqual(k_slab_cells, total);

    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_slab_init(&slab, &State.s_pool[0], State.s_pool.len, k_slab_cell_bytes),
    );
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_slab_stats(&slab, &freev, &total));
    try std.testing.expectEqual(k_slab_cells, freev);
}

test "mem_subsystem: arena carve/oversub/reset" {
    const State = struct {
        var s_pool: [k_arena_pool_bytes]u8 align(8) = @splat(0);
    };
    var arena = std.mem.zeroes(c.ra8_arena_t);
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_arena_init(&arena, &State.s_pool[0], State.s_pool.len),
    );

    var b0: ?*anyopaque = null;
    var b1: ?*anyopaque = null;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_arena_carve(&arena, k_arena_carve0, k_arena_align0, &b0),
    );
    try std.testing.expect(b0 != null);
    try std.testing.expectEqual(@as(usize, 0), @intFromPtr(b0.?) % k_arena_align0);
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_arena_carve(&arena, k_arena_carve1, k_arena_align1, &b1),
    );
    try std.testing.expectEqual(@as(usize, 0), @intFromPtr(b1.?) % k_arena_align1);

    var big: ?*anyopaque = null;
    try std.testing.expectEqual(
        c.k_ra8_err_no_mem,
        c.ra8_arena_carve(&arena, k_arena_big, k_arena_align0, &big),
    );

    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_arena_init(&arena, &State.s_pool[0], State.s_pool.len),
    );
    var rem: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_arena_remaining(&arena, &rem));
    try std.testing.expectEqual(k_arena_pool_bytes, rem);
}

test "mem_subsystem: tile-cache overfill eviction" {
    const State = struct {
        var s_cells: [k_tile_cells * k_tile_cell_bytes]u8 align(8) = @splat(0);
        var s_keys: [k_tile_cells]c.ra8_tile_key_t = std.mem.zeroes([k_tile_cells]c.ra8_tile_key_t);
        var s_dims: [k_tile_cells]c.ra8_tile_dims_t = std.mem.zeroes([k_tile_cells]c.ra8_tile_dims_t);
        var s_meta: [k_tile_cells]c.ra8_keycache_cell_t = std.mem.zeroes([k_tile_cells]c.ra8_keycache_cell_t);
        var s_buckets: [k_tile_buckets]i32 = @splat(0);
    };

    var tc = std.mem.zeroes(c.ra8_tile_cache_t);
    var cfg = std.mem.zeroes(c.ra8_tile_cache_cfg_t);
    cfg.cell_mem = &State.s_cells[0];
    cfg.cell_bytes = k_tile_cell_bytes;
    cfg.cell_count = k_tile_cells;
    cfg.meta = &State.s_meta[0];
    cfg.keys = &State.s_keys[0];
    cfg.dims = &State.s_dims[0];
    cfg.buckets = &State.s_buckets[0];
    cfg.bucket_count = k_tile_buckets;
    cfg.decode = tileDecode;
    cfg.decode_ctx = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_tile_cache_init(&tc, &cfg));

    var i: u32 = 0;
    while (i < k_tile_distinct) : (i += 1) {
        try std.testing.expectEqual(c.k_ra8_ok, tileTouch(&tc, @intCast(i)));
    }
    i = 0;
    while (i < k_tile_cells) : (i += 1) {
        const tx: u16 = @intCast(k_tile_distinct - 1 - i);
        try std.testing.expectEqual(c.k_ra8_ok, tileTouch(&tc, tx));
    }
    try std.testing.expectEqual(c.k_ra8_ok, tileTouch(&tc, 0));

    var hits: u32 = 0;
    var miss: u32 = 0;
    var ev: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_tile_cache_stats(&tc, &hits, &miss, &ev));
    try std.testing.expectEqual(k_tile_exp_hits, hits);
    try std.testing.expectEqual(k_tile_exp_miss, miss);
    try std.testing.expectEqual(k_tile_exp_evict, ev);
}

fn streamWindow(
    st: *c.ra8_vmem_stream_t,
    off: u64,
    len: u32,
    crc: *u32,
    bytes_ok: *bool,
) usize {
    const State = struct {
        var s_buf: [k_win_buf_bytes]u8 = @splat(0);
    };
    var got: u32 = 0;
    if (c.ra8_vmem_stream_read_checked(st, off, &State.s_buf[0], len, &got) != c.k_ra8_ok) {
        bytes_ok.* = false;
        return 0;
    }
    var ok = true;
    var i: u32 = 0;
    while (i < got) : (i += 1) {
        if (State.s_buf[i] != genByte(off + i)) {
            ok = false;
        }
        crc.* = crc32Byte(crc.*, State.s_buf[i]);
    }
    bytes_ok.* = ok;
    return got;
}

fn vmemStreamOpenBacking(
    vs: *c.ra8_vsource_t,
    vm: *c.ra8_vmem_t,
    st: *c.ra8_vmem_stream_t,
) !void {
    const State = struct {
        var s_frames: [k_vmem_frames * k_vmem_frame_bytes]u8 align(8) = @splat(0);
        var s_fmeta: [k_vmem_frames]c.ra8_vmem_frame_t = std.mem.zeroes([k_vmem_frames]c.ra8_vmem_frame_t);
        var s_fkeys: [k_vmem_frames]c.ra8_vmem_key_t = std.mem.zeroes([k_vmem_frames]c.ra8_vmem_key_t);
        var s_fbuckets: [k_vmem_buckets]i32 = @splat(0);
        var s_objs: [k_vmem_objs]c.ra8_vsource_obj_t = std.mem.zeroes([k_vmem_objs]c.ra8_vsource_obj_t);
    };

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_vsource_init(vs, &State.s_objs[0], k_vmem_objs));
    var obj_id: u32 = 0;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_vsource_add_paged(vs, backingRead, null, 0, k_vmem_obj_bytes, &obj_id),
    );

    var vcfg = std.mem.zeroes(c.ra8_vmem_cfg_t);
    vcfg.frame_mem = &State.s_frames[0];
    vcfg.frame_bytes = k_vmem_frame_bytes;
    vcfg.frame_count = k_vmem_frames;
    vcfg.meta = &State.s_fmeta[0];
    vcfg.keys = &State.s_fkeys[0];
    vcfg.buckets = &State.s_fbuckets[0];
    vcfg.bucket_count = k_vmem_buckets;
    vcfg.loader = c.ra8_vsource_loader;
    vcfg.loader_ctx = vs;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_vmem_init(vm, &vcfg));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_vmem_stream_init(st, vm, obj_id, k_vmem_obj_bytes));
}

test "mem_subsystem: vmem_stream windows over 1 MiB backing" {
    var vs = std.mem.zeroes(c.ra8_vsource_t);
    var vm = std.mem.zeroes(c.ra8_vmem_t);
    var st = std.mem.zeroes(c.ra8_vmem_stream_t);
    try vmemStreamOpenBacking(&vs, &vm, &st);

    var crc: u32 = k_crc_init;
    var bok = false;
    var got: usize = 0;

    got = streamWindow(&st, k_win0_off, k_win0_len, &crc, &bok);
    try std.testing.expect(windowOk(got, k_win0_len, bok));
    got = streamWindow(&st, k_win1_off, k_win1_len, &crc, &bok);
    try std.testing.expect(windowOk(got, k_win1_len, bok));
    got = streamWindow(&st, k_win2_off, k_win2_len, &crc, &bok);
    try std.testing.expect(windowOk(got, k_win2_len, bok));

    const eof_off: u64 = k_vmem_obj_bytes - k_win_eof_back;
    got = streamWindow(&st, eof_off, k_win_eof_len, &crc, &bok);
    try std.testing.expect(windowOk(got, k_win_eof_back, bok));

    got = streamWindow(&st, k_vmem_obj_bytes, k_win_past_len, &crc, &bok);
    try std.testing.expect(windowOk(got, 0, bok));

    crc ^= k_crc_xorout;
    try std.testing.expectEqual(k_vmem_exp_crc, crc);

    var ev: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_vmem_stats(&vm, null, null, &ev));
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
    try std.testing.expect(windowOk(k_win0_len, k_win0_len, true));
    try std.testing.expect(!windowOk(k_win_eof_back, k_win0_len, true));
    try std.testing.expect(!windowOk(k_win0_len, k_win0_len, false));
}

// MC/DC: Decision `if (fb == 0U)` in `ra8_vmem_stream_init()`.
test "mem_subsystem: vmem_stream_init rejects a zero frame size" {
    var st = std.mem.zeroes(c.ra8_vmem_stream_t);
    var vm = std.mem.zeroes(c.ra8_vmem_t);

    try std.testing.expectEqual(
        c.k_ra8_err_invalid_size,
        c.ra8_vmem_stream_init(&st, &vm, k_probe_obj_id, k_probe_obj_bytes),
    );
    try std.testing.expect(st.vm == null);
    try std.testing.expectEqual(@as(u32, 0), st.frame_bytes);
}

// MC/DC: Decision `if (ra8_vmem_get(...) != k_ra8_ok)` inside `ra8_vmem_stream_read()`.
test "mem_subsystem: vmem_stream_read stops at the first unloadable frame" {
    const State = struct {
        var s_ffrm: [k_vmem_frames * k_vmem_frame_bytes]u8 align(8) = @splat(0);
        var s_fmeta2: [k_vmem_frames]c.ra8_vmem_frame_t = std.mem.zeroes([k_vmem_frames]c.ra8_vmem_frame_t);
        var s_fkeys2: [k_vmem_frames]c.ra8_vmem_key_t = std.mem.zeroes([k_vmem_frames]c.ra8_vmem_key_t);
        var s_fbuck2: [k_vmem_buckets]i32 = @splat(0);
        var s_objs2: [k_vmem_objs]c.ra8_vsource_obj_t = std.mem.zeroes([k_vmem_objs]c.ra8_vsource_obj_t);
        var s_out: [k_win_buf_bytes]u8 = @splat(0);
    };

    var vs = std.mem.zeroes(c.ra8_vsource_t);
    var vm = std.mem.zeroes(c.ra8_vmem_t);
    var obj_id: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_vsource_init(&vs, &State.s_objs2[0], k_vmem_objs));
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_vsource_add_paged(&vs, failingBackingRead, null, 0, k_fail_obj_bytes, &obj_id),
    );

    var vcfg = std.mem.zeroes(c.ra8_vmem_cfg_t);
    vcfg.frame_mem = &State.s_ffrm[0];
    vcfg.frame_bytes = k_vmem_frame_bytes;
    vcfg.frame_count = k_vmem_frames;
    vcfg.meta = &State.s_fmeta2[0];
    vcfg.keys = &State.s_fkeys2[0];
    vcfg.buckets = &State.s_fbuck2[0];
    vcfg.bucket_count = k_vmem_buckets;
    vcfg.loader = c.ra8_vsource_loader;
    vcfg.loader_ctx = &vs;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_vmem_init(&vm, &vcfg));

    var st = std.mem.zeroes(c.ra8_vmem_stream_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_vmem_stream_init(&st, &vm, obj_id, k_fail_obj_bytes));

    var got: u32 = 0;
    const gerr = c.ra8_vmem_stream_read(&st, 0, &State.s_out[0], k_fail_read_bytes, &got);
    try std.testing.expect(gerr != c.k_ra8_ok);
    try std.testing.expectEqual(k_vmem_frame_bytes, got);
    var bytes_ok = true;
    for (0..got) |i| {
        if (State.s_out[i] != genByte(i)) {
            bytes_ok = false;
        }
    }
    try std.testing.expect(bytes_ok);
}

fn vmemStreamOpenFaulting(
    vs: *c.ra8_vsource_t,
    vm: *c.ra8_vmem_t,
    st: *c.ra8_vmem_stream_t,
) !void {
    const State = struct {
        var s_cfrm: [k_vmem_frames * k_vmem_frame_bytes]u8 align(8) = @splat(0);
        var s_cmeta: [k_vmem_frames]c.ra8_vmem_frame_t = std.mem.zeroes([k_vmem_frames]c.ra8_vmem_frame_t);
        var s_ckeys: [k_vmem_frames]c.ra8_vmem_key_t = std.mem.zeroes([k_vmem_frames]c.ra8_vmem_key_t);
        var s_cbuck: [k_vmem_buckets]i32 = @splat(0);
        var s_cobjs: [k_vmem_objs]c.ra8_vsource_obj_t = std.mem.zeroes([k_vmem_objs]c.ra8_vsource_obj_t);
    };

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_vsource_init(vs, &State.s_cobjs[0], k_vmem_objs));
    var obj_id: u32 = 0;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_vsource_add_paged(vs, failingBackingRead, null, 0, k_fail_obj_bytes, &obj_id),
    );

    var vcfg = std.mem.zeroes(c.ra8_vmem_cfg_t);
    vcfg.frame_mem = &State.s_cfrm[0];
    vcfg.frame_bytes = k_vmem_frame_bytes;
    vcfg.frame_count = k_vmem_frames;
    vcfg.meta = &State.s_cmeta[0];
    vcfg.keys = &State.s_ckeys[0];
    vcfg.buckets = &State.s_cbuck[0];
    vcfg.bucket_count = k_vmem_buckets;
    vcfg.loader = c.ra8_vsource_loader;
    vcfg.loader_ctx = vs;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_vmem_init(vm, &vcfg));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_vmem_stream_init(st, vm, obj_id, k_fail_obj_bytes));
}

test "mem_subsystem: read_checked reports a failed frame, not a short EOF" {
    const State = struct {
        var s_cout: [k_win_buf_bytes]u8 = @splat(0);
    };

    var vs = std.mem.zeroes(c.ra8_vsource_t);
    var vm = std.mem.zeroes(c.ra8_vmem_t);
    var st = std.mem.zeroes(c.ra8_vmem_stream_t);
    try vmemStreamOpenFaulting(&vs, &vm, &st);

    var read: u32 = 0xFFFF_FFFF;
    try std.testing.expectEqual(
        c.k_ra8_err_hw_error,
        c.ra8_vmem_stream_read_checked(&st, 0, &State.s_cout[0], k_fail_read_bytes, &read),
    );
    try std.testing.expectEqual(k_vmem_frame_bytes, read);
    var bytes_ok = true;
    for (0..read) |i| {
        if (State.s_cout[i] != genByte(i)) {
            bytes_ok = false;
        }
    }
    try std.testing.expect(bytes_ok);

    var cookie_read: u32 = 0;
    const cookie_err = c.ra8_vmem_stream_read(&st, 0, &State.s_cout[0], k_fail_read_bytes, &cookie_read);
    try std.testing.expect(cookie_err != c.k_ra8_ok);
    try std.testing.expectEqual(k_vmem_frame_bytes, cookie_read);

    read = 0;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_vmem_stream_read_checked(&st, 0, &State.s_cout[0], k_vmem_frame_bytes, &read),
    );
    try std.testing.expectEqual(k_vmem_frame_bytes, read);
}

test "mem_subsystem: read_checked argument refusals and clean EOF" {
    const State = struct {
        var s_buf: [k_win_buf_bytes]u8 = @splat(0);
    };
    var vs = std.mem.zeroes(c.ra8_vsource_t);
    var vm = std.mem.zeroes(c.ra8_vmem_t);
    var st = std.mem.zeroes(c.ra8_vmem_stream_t);
    try vmemStreamOpenBacking(&vs, &vm, &st);

    var read: u32 = 0xFFFF_FFFF;
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.ra8_vmem_stream_read_checked(null, 0, &State.s_buf[0], State.s_buf.len, &read),
    );
    try std.testing.expectEqual(@as(u32, 0), read);
    read = 0xFFFF_FFFF;
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.ra8_vmem_stream_read_checked(&st, 0, null, State.s_buf.len, &read),
    );
    try std.testing.expectEqual(@as(u32, 0), read);
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.ra8_vmem_stream_read_checked(&st, 0, &State.s_buf[0], State.s_buf.len, null),
    );

    read = 0xFFFF_FFFF;
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_size,
        c.ra8_vmem_stream_read_checked(&st, 0, &State.s_buf[0], 0, &read),
    );
    try std.testing.expectEqual(@as(u32, 0), read);

    var unbound = std.mem.zeroes(c.ra8_vmem_stream_t);
    unbound.vm = &vm;
    unbound.object_id = 0;
    unbound.frame_bytes = 0;
    unbound.size = 1;
    read = 0xFFFF_FFFF;
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_state,
        c.ra8_vmem_stream_read_checked(&unbound, 0, &State.s_buf[0], State.s_buf.len, &read),
    );
    try std.testing.expectEqual(@as(u32, 0), read);

    read = 0xFFFF_FFFF;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_vmem_stream_read_checked(&st, k_vmem_obj_bytes, &State.s_buf[0], State.s_buf.len, &read),
    );
    try std.testing.expectEqual(@as(u32, 0), read);

    read = 0;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_vmem_stream_read_checked(&st, k_vmem_obj_bytes - 1, &State.s_buf[0], State.s_buf.len, &read),
    );
    try std.testing.expectEqual(@as(u32, 1), read);
}
