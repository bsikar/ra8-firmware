//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Producer guard-arm MC/DC vectors: work-arena calculator overflow,
//! bump-carve guards, config/cap clamps, decoder-driven geometry rejections,
//! and the carve-boundary sweep.

const std = @import("std");
const testing = std.testing;
const jof = @import("fw_jof");
const jt = jof.types;
const ja = jof.c_abi;

const k_mz_ok: c_int = 0;

extern fn fw_deflate_compress(pDest: [*]u8, pDest_len: *c_ulong, pSource: [*]const u8, source_len: c_ulong) callconv(.c) c_int;

const k_t_png_ihdr_len: usize = 13;
const k_t_ihdr_off_h_b1: usize = 5;
const k_t_ihdr_off_h_b3: usize = 7;
const k_t_ihdr_off_ct: usize = 9;
const k_t_be32_hi_shift: u5 = 24;
const k_t_byte_mask: u32 = 0xFF;

const k_t_arena_cap: usize = 64;
const k_t_arena_cap_low: usize = 7;
const k_t_arena_off: usize = 5;
const k_t_jpeg_big_edge: u32 = 64;

const k_g_dim: u32 = 512;
const k_g_tile: u16 = 32;
const k_g_step: u32 = 256;
const k_g_src_cap: usize = 320 * 1024;
const k_g_store_cap: usize = 320 * 1024;
const k_g_work_cap: usize = 1024 * 1024;
const k_g_raw_cap: usize = 300 * 1024;
const k_g_max_dim: u16 = 32768;
const k_g_over_dim: u16 = 40000;
const k_g_band_tile: u16 = 65535;

const k_t_rows_width: u16 = 4;
const k_t_rows_height: u16 = 4;
const k_t_rows_bpp: u8 = 1;
const k_t_rows_tile_h: u16 = 4;
const k_t_rows_tile_w: u16 = 4;
const k_t_rows_band_bytes: usize = 16;
const k_t_rows_one: u16 = 1;
const k_t_rows_none: u16 = 0;
const k_t_rows_fill: u8 = 0xA5;

const GPull = struct {
    pos: usize = 0,
};

var s_src: [k_g_src_cap]u8 = @splat(0);
var s_src_len: usize = 0;
var s_work: [k_g_work_cap]u8 align(16) = @splat(0);
var s_raw: [k_g_raw_cap]u8 = @splat(0);
var s_zbuf: [k_g_src_cap]u8 = @splat(0);
var s_store_buf: [k_g_store_cap]u8 = @splat(0);
var s_pull: GPull = .{};
var s_store: jt.jof_memstore_t = std.mem.zeroes(jt.jof_memstore_t);
var s_rows_band: [k_t_rows_band_bytes]u8 = @splat(0);
var s_rows_px: [k_t_rows_band_bytes]u8 = @splat(0);

fn internalGPull(ctx: ?*anyopaque, buf: ?[*]u8, cap: usize, got: ?*usize) callconv(.c) jt.ra8_err_t {
    const p: *GPull = @ptrCast(@alignCast(ctx.?));
    const left: usize = s_src_len - p.pos;
    const take: usize = @min(cap, left);
    if (take > 0) {
        @memcpy(buf.?[0..take], s_src[p.pos..][0..take]);
    }
    p.pos += take;
    got.?.* = take;
    return jt.k_ra8_ok;
}

fn internalPut(d: []const u8) void {
    @memcpy(s_src[s_src_len..][0..d.len], d);
    s_src_len += d.len;
}

fn internalPutBe32(v: u32) void {
    const b = [_]u8{
        @truncate(v >> 24),
        @truncate((v >> 16) & 0xFF),
        @truncate((v >> 8) & 0xFF),
        @truncate(v & 0xFF),
    };
    internalPut(&b);
}

fn internalPutChunk(chunk_type: *const [4]u8, data: ?[*]const u8, len: u32) void {
    internalPutBe32(len);
    internalPut(chunk_type);
    if (len > 0) {
        internalPut(data.?[0..len]);
    }
    const crc = [_]u8{ 0, 0, 0, 0 };
    internalPut(&crc);
}

fn internalBeginPng(w: u32, h: u32, color: u8) void {
    const sig = [_]u8{ 0x89, 'P', 'N', 'G', 0x0D, 0x0A, 0x1A, 0x0A };
    s_src_len = 0;
    internalPut(&sig);
    var ihdr: [k_t_png_ihdr_len]u8 = @splat(0);
    ihdr[0] = @truncate(w >> k_t_be32_hi_shift);
    ihdr[1] = @truncate((w >> 16) & k_t_byte_mask);
    ihdr[2] = @truncate((w >> 8) & k_t_byte_mask);
    ihdr[3] = @truncate(w & k_t_byte_mask);
    ihdr[4] = @truncate(h >> k_t_be32_hi_shift);
    ihdr[k_t_ihdr_off_h_b1] = @truncate((h >> 16) & k_t_byte_mask);
    ihdr[6] = @truncate((h >> 8) & k_t_byte_mask);
    ihdr[k_t_ihdr_off_h_b3] = @truncate(h & k_t_byte_mask);
    ihdr[8] = 8;
    ihdr[k_t_ihdr_off_ct] = color;
    internalPutChunk("IHDR", &ihdr, ihdr.len);
}

fn internalBuildGrayPng(w: u32, h: u32) !void {
    internalBeginPng(w, h, 0);
    var o: usize = 0;
    var y: u32 = 0;
    while (y < h) : (y += 1) {
        s_raw[o] = 0;
        o += 1;
        var x: u32 = 0;
        while (x < w) : (x += 1) {
            s_raw[o] = @truncate((x * 3) ^ y);
            o += 1;
        }
    }
    var zlen: c_ulong = s_zbuf.len;
    try testing.expectEqual(k_mz_ok, fw_deflate_compress(&s_zbuf, &zlen, &s_raw, @intCast(o)));
    internalPutChunk("IDAT", &s_zbuf, @intCast(zlen));
    internalPutChunk("IEND", null, 0);
}

fn internalBuildJpegSof(w: u32, h: u32) void {
    s_src_len = 0;
    const head = [_]u8{
        0xFF,                0xD8,
        0xFF,                0xC0,
        0x00,                0x0B,
        0x08,                @truncate(h >> 8),
        @truncate(h & 0xFF), @truncate(w >> 8),
        @truncate(w & 0xFF), 0x01,
        0x01,                0x11,
        0x00,
    };
    internalPut(&head);
}

fn internalProduceWith(
    tile_w: u16,
    tile_h: u16,
    max_w: u16,
    max_h: u16,
    work_cap: usize,
    out_info: *jt.jof_info_t,
) jt.ra8_err_t {
    s_pull = .{ .pos = 0 };
    s_store = .{ .buf = &s_store_buf, .cap = s_store_buf.len, .len = 0 };
    const cfg = jt.jof_produce_cfg_t{
        .pull = internalGPull,
        .pull_ctx = &s_pull,
        .sink = ja.jof_memstore_sink,
        .sink_ctx = &s_store,
        .tile_w = tile_w,
        .tile_h = tile_h,
        .codec = jt.k_jof_codec_raw,
        .max_width = max_w,
        .max_height = max_h,
        .work = &s_work,
        .work_cap = work_cap,
    };
    return ja.jof_produce(&cfg, out_info);
}

fn internalRowsGuardBind(st: *jt.jof_prod_state_t, cfg: *jt.jof_produce_cfg_t) [*]const u8 {
    @memset(&s_rows_band, 0);
    @memset(&s_rows_px, k_t_rows_fill);

    cfg.tile_w = k_t_rows_tile_w;
    cfg.tile_h = k_t_rows_tile_h;

    st.cfg = cfg;
    st.w = k_t_rows_width;
    st.h = k_t_rows_height;
    st.bpp = k_t_rows_bpp;
    st.band = &s_rows_band;
    st.geom_done = 1;
    st.rows_seen = 0;
    st.band_fill = 0;
    return &s_rows_px;
}

test "produce guards: work-arena calculator overflow arms" {
    try testing.expect(ja.jof_work_bytes(1024, 1024, 128, 128) > 0);
    try testing.expectEqual(@as(u32, 0), ja.jof_work_bytes(k_g_max_dim, k_g_max_dim, k_g_max_dim, k_g_max_dim));
    try testing.expectEqual(@as(u32, 0), ja.jof_work_bytes(k_g_max_dim, k_g_max_dim, k_g_max_dim / 2, k_g_max_dim));
}

test "produce guards: bump-carve argument + exhaustion arms" {
    var backing: [k_t_arena_cap]u8 = @splat(0);
    var bump = jt.jof_bump_t{ .base = &backing, .cap = backing.len, .off = 0 };

    try testing.expect(ja.priv_jof_bump_take(&bump, 8) != null);
    try testing.expect(ja.priv_jof_bump_take(null, 8) == null);
    try testing.expect(ja.priv_jof_bump_take(&bump, 0) == null);
    try testing.expect(ja.priv_jof_bump_take(&bump, backing.len) == null);

    var tight = jt.jof_bump_t{ .base = &backing, .cap = k_t_arena_cap_low, .off = k_t_arena_off };
    try testing.expect(ja.priv_jof_bump_take(&tight, 1) == null);
}

test "produce guards: tile-geometry + format-cap clamp arms" {
    var info = std.mem.zeroes(jt.jof_info_t);
    try internalBuildGrayPng(16, 16);
    try testing.expectEqual(jt.k_ra8_err_invalid_arg, internalProduceWith(8, 0, 512, 512, s_work.len, &info));

    try internalBuildGrayPng(16, 16);
    try testing.expectEqual(jt.k_ra8_ok, internalProduceWith(8, 8, k_g_over_dim, k_g_over_dim, s_work.len, &info));
    try testing.expectEqual(@as(u16, 16), info.width);
    try testing.expectEqual(@as(u16, 16), info.height);
}

test "produce guards: hostile JPEG SOF geometry arms" {
    var info = std.mem.zeroes(jt.jof_info_t);

    internalBuildJpegSof(0, 16);
    try testing.expectEqual(jt.k_ra8_err_invalid_size, internalProduceWith(8, 8, 512, 512, s_work.len, &info));

    internalBuildJpegSof(k_t_jpeg_big_edge, 16);
    try testing.expectEqual(jt.k_ra8_err_invalid_size, internalProduceWith(8, 8, 16, 512, s_work.len, &info));

    internalBuildJpegSof(16, 0);
    try testing.expectEqual(jt.k_ra8_err_invalid_size, internalProduceWith(8, 8, 512, 512, s_work.len, &info));

    internalBuildJpegSof(16, k_t_jpeg_big_edge);
    try testing.expectEqual(jt.k_ra8_err_invalid_size, internalProduceWith(8, 8, 512, 16, s_work.len, &info));
}

test "produce guards: 64-bit band-size overflow arm" {
    internalBeginPng(k_g_max_dim, 1, 6);
    const one = [_]u8{0};
    internalPutChunk("IDAT", &one, 1);
    internalPutChunk("IEND", null, 0);
    var info = std.mem.zeroes(jt.jof_info_t);
    try testing.expectEqual(jt.k_ra8_err_invalid_size, internalProduceWith(k_g_max_dim, k_g_band_tile, 0, 0, s_work.len, &info));
}

test "produce guards: carve-boundary sweep (bind + pixel path)" {
    try internalBuildGrayPng(k_g_dim, k_g_dim);
    const need = ja.jof_work_bytes(@intCast(k_g_dim), @intCast(k_g_dim), k_g_tile, k_g_tile);
    try testing.expect(need > 0);
    try testing.expect(need <= s_work.len);

    var info = std.mem.zeroes(jt.jof_info_t);
    var seen_ok = false;
    var cap: u32 = k_g_step;
    while (cap <= need) : (cap += k_g_step) {
        const err = internalProduceWith(k_g_tile, k_g_tile, @intCast(k_g_dim), @intCast(k_g_dim), cap, &info);
        if (err == jt.k_ra8_ok) {
            seen_ok = true;
            break;
        }
        try testing.expectEqual(jt.k_ra8_err_invalid_size, err);
    }
    try testing.expect(seen_ok);

    try testing.expectEqual(
        jt.k_ra8_ok,
        internalProduceWith(k_g_tile, k_g_tile, @intCast(k_g_dim), @intCast(k_g_dim), need, &info),
    );
    try testing.expectEqual(@as(u16, @intCast(k_g_dim)), info.width);
    try testing.expectEqual(@as(u16, @intCast(k_g_dim)), info.height);
}

test "jof produce MC/DC: on_rows geometry contract guard" {
    var cfg = std.mem.zeroes(jt.jof_produce_cfg_t);
    var st = std.mem.zeroes(jt.jof_prod_state_t);
    const px = internalRowsGuardBind(&st, &cfg);

    try testing.expectEqual(jt.k_ra8_ok, ja.priv_jof_on_rows(&st, px, k_t_rows_width, 0, k_t_rows_one, k_t_rows_bpp));
    try testing.expectEqual(@as(u32, k_t_rows_one), st.rows_seen);
    try testing.expectEqual(@as(u32, k_t_rows_one), st.band_fill);

    st.geom_done = 0;
    st.rows_seen = 0;
    st.band_fill = 0;
    try testing.expectEqual(jt.k_ra8_err_validation_failed, ja.priv_jof_on_rows(&st, px, k_t_rows_width, 0, k_t_rows_one, k_t_rows_bpp));
    try testing.expectEqual(@as(u32, 0), st.rows_seen);

    st.geom_done = 1;
    try testing.expectEqual(jt.k_ra8_err_validation_failed, ja.priv_jof_on_rows(&st, px, k_t_rows_width + 1, 0, k_t_rows_one, k_t_rows_bpp));
    try testing.expectEqual(@as(u32, 0), st.rows_seen);

    try testing.expectEqual(jt.k_ra8_err_validation_failed, ja.priv_jof_on_rows(&st, px, k_t_rows_width, 0, k_t_rows_one, k_t_rows_bpp + 1));
    try testing.expectEqual(@as(u32, 0), st.rows_seen);
}

test "jof produce MC/DC: on_rows row-ordering guard (zero rows)" {
    var cfg = std.mem.zeroes(jt.jof_produce_cfg_t);
    var st = std.mem.zeroes(jt.jof_prod_state_t);
    var px = internalRowsGuardBind(&st, &cfg);

    try testing.expectEqual(jt.k_ra8_ok, ja.priv_jof_on_rows(&st, px, k_t_rows_width, 0, k_t_rows_one, k_t_rows_bpp));
    try testing.expectEqual(@as(u32, k_t_rows_one), st.rows_seen);

    px = internalRowsGuardBind(&st, &cfg);
    try testing.expectEqual(jt.k_ra8_err_validation_failed, ja.priv_jof_on_rows(&st, px, k_t_rows_width, 0, k_t_rows_none, k_t_rows_bpp));
    try testing.expectEqual(@as(u32, 0), st.rows_seen);
}
