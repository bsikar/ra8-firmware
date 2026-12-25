//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Producer entry-point rejection vectors: format sniff, pull failure,
//! config guards, PNG IHDR malformations, and starved budgets.

const std = @import("std");
const testing = std.testing;
const jof = @import("fw_jof");
const jt = jof.types;
const ja = jof.c_abi;

const k_mz_ok: c_int = 0;
const k_mz_crc32_init: c_ulong = 0;

extern fn fw_deflate_crc32(crc: c_ulong, ptr: [*]const u8, buf_len: usize) callconv(.c) c_ulong;
extern fn fw_deflate_compress(pDest: [*]u8, pDest_len: *c_ulong, pSource: [*]const u8, source_len: c_ulong) callconv(.c) c_int;

const k_tap_fill_jpeg_body: u8 = 0xAA;
const k_tap_jpeg_body_len: usize = 32;

const k_t_be32_hi_shift: u5 = 24;
const k_t_byte_mask: u32 = 0xFF;
const k_t_png_ihdr_len: usize = 13;
const k_t_chunk_crc_b1: usize = 9;
const k_t_chunk_crc_b2: usize = 10;
const k_t_chunk_crc_b3: usize = 11;
const k_t_chunk_overhead: usize = 12;
const k_t_ihdr_off_h_b1: usize = 5;
const k_t_ihdr_off_h_b3: usize = 7;
const k_t_ihdr_off_depth: usize = 8;
const k_t_ihdr_off_ct: usize = 9;
const k_t_src_off_w_b0: usize = 16;
const k_t_src_off_w_b1: usize = 17;
const k_t_src_off_w_b2: usize = 18;
const k_t_src_off_w_b3: usize = 19;
const k_t_src_off_h_b0: usize = 20;
const k_t_src_off_h_b1: usize = 21;
const k_t_src_off_h_b2: usize = 22;
const k_t_src_off_h_b3: usize = 23;
const k_t_src_off_depth: usize = 24;
const k_t_src_off_ct: usize = 25;
const k_t_src_off_interlace: usize = 28;

const k_t_plte_entries: u8 = 5;
const k_t_plte_bytes: usize = 15;
const k_t_plte_r_base: u8 = 10;
const k_t_plte_r_step: u8 = 40;
const k_t_plte_g_base: u8 = 20;
const k_t_plte_g_step: u8 = 30;
const k_t_plte_b_base: u8 = 30;
const k_t_plte_b_step: u8 = 20;

const k_t_starved_store_cap: usize = 64;
const k_t_codec_invalid: u8 = 9;
const k_t_hostile_sniff_len: usize = 34;
const k_t_hostile_lead_byte: u8 = 0xFF;
const k_t_plte_bad_len: u8 = 14;

const k_t_png_w: u32 = 90;
const k_t_png_h: u32 = 70;
const k_t_tile: u16 = 32;
const k_t_cap_w: u16 = 2048;
const k_t_cap_h: u16 = 8192;
const k_t_src_cap: usize = 256 * 1024;
const k_t_store_cap: usize = 256 * 1024;
const k_t_raw_cap: usize = 64 * 1024;
const k_t_work_small: usize = 900 * 1024;
const k_t_work_starved: usize = 64 * 1024;
const k_t_work_cap: usize = 1024 * 1024;

const TPull = struct {
    d: [*]const u8,
    n: usize,
    pos: usize,
    chunk: usize,
};

var s_src: [k_t_src_cap]u8 = @splat(0);
var s_src_len: usize = 0;
var s_raw: [k_t_raw_cap]u8 = @splat(0);
var s_zbuf: [k_t_src_cap]u8 = @splat(0);
var s_work: [k_t_work_cap]u8 align(16) = @splat(0);
var s_store_buf: [k_t_store_cap]u8 = @splat(0);
var s_store: jt.jof_memstore_t = std.mem.zeroes(jt.jof_memstore_t);
var s_pull: TPull = .{ .d = &s_src, .n = 0, .pos = 0, .chunk = 0 };

fn internalTPull(ctx: ?*anyopaque, buf: ?[*]u8, cap: usize, got: ?*usize) callconv(.c) jt.ra8_err_t {
    const p: *TPull = @ptrCast(@alignCast(ctx.?));
    const left: usize = p.n - p.pos;
    var take: usize = @min(cap, left);
    if (p.chunk != 0 and take > p.chunk) {
        take = p.chunk;
    }
    if (take > 0) {
        @memcpy(buf.?[0..take], p.d[p.pos..][0..take]);
    }
    p.pos += take;
    got.?.* = take;
    return jt.k_ra8_ok;
}

fn internalTPullFail(ctx: ?*anyopaque, buf: ?[*]u8, cap: usize, got: ?*usize) callconv(.c) jt.ra8_err_t {
    _ = ctx;
    _ = buf;
    _ = cap;
    _ = got;
    return jt.k_ra8_err_hw_error;
}

fn internalPngChunk(chunk_type: *const [4]u8, data: ?[*]const u8, len: u32) void {
    const p = s_src[s_src_len..];
    p[0] = @truncate(len >> k_t_be32_hi_shift);
    p[1] = @truncate((len >> 16) & k_t_byte_mask);
    p[2] = @truncate((len >> 8) & k_t_byte_mask);
    p[3] = @truncate(len & k_t_byte_mask);
    @memcpy(p[4..8], chunk_type);
    if (len > 0) {
        @memcpy(p[8..][0..len], data.?[0..len]);
    }
    const crc: u32 = @truncate(fw_deflate_crc32(k_mz_crc32_init, @ptrCast(&p[4]), @as(usize, len) + 4));
    p[8 + len] = @truncate(crc >> k_t_be32_hi_shift);
    p[k_t_chunk_crc_b1 + len] = @truncate((crc >> 16) & k_t_byte_mask);
    p[k_t_chunk_crc_b2 + len] = @truncate((crc >> 8) & k_t_byte_mask);
    p[k_t_chunk_crc_b3 + len] = @truncate(crc & k_t_byte_mask);
    s_src_len += k_t_chunk_overhead + len;
}

fn internalPngFillRaw(w: u32, h: u32, ch: u32, palette: bool) usize {
    var o: usize = 0;
    var y: u32 = 0;
    while (y < h) : (y += 1) {
        s_raw[o] = 0;
        o += 1;
        var x: u32 = 0;
        while (x < w) : (x += 1) {
            var cc: u32 = 0;
            while (cc < ch) : (cc += 1) {
                s_raw[o] = if (palette) @truncate((x + y) % k_t_plte_entries) else @truncate((x ^ y) + cc);
                o += 1;
            }
        }
    }
    return o;
}

fn internalPngBuild(w: u32, h: u32, color_type: u8, with_trns: bool) !void {
    const sig = [_]u8{ 0x89, 'P', 'N', 'G', 0x0D, 0x0A, 0x1A, 0x0A };
    const palette = color_type == 3;
    const ch: u32 = 1;
    @memcpy(s_src[0..sig.len], &sig);
    s_src_len = sig.len;

    var ihdr: [k_t_png_ihdr_len]u8 = @splat(0);
    ihdr[0] = @truncate(w >> k_t_be32_hi_shift);
    ihdr[1] = @truncate((w >> 16) & k_t_byte_mask);
    ihdr[2] = @truncate((w >> 8) & k_t_byte_mask);
    ihdr[3] = @truncate(w & k_t_byte_mask);
    ihdr[4] = @truncate(h >> k_t_be32_hi_shift);
    ihdr[k_t_ihdr_off_h_b1] = @truncate((h >> 16) & k_t_byte_mask);
    ihdr[6] = @truncate((h >> 8) & k_t_byte_mask);
    ihdr[k_t_ihdr_off_h_b3] = @truncate(h & k_t_byte_mask);
    ihdr[k_t_ihdr_off_depth] = 8;
    ihdr[k_t_ihdr_off_ct] = color_type;
    internalPngChunk("IHDR", &ihdr, ihdr.len);

    if (palette) {
        var plte: [k_t_plte_bytes]u8 = @splat(0);
        var i: u8 = 0;
        while (i < k_t_plte_entries) : (i += 1) {
            plte[(@as(usize, i) * 3) + 0] = k_t_plte_r_base + (i * k_t_plte_r_step);
            plte[(@as(usize, i) * 3) + 1] = k_t_plte_g_base + (i * k_t_plte_g_step);
            plte[(@as(usize, i) * 3) + 2] = k_t_plte_b_base + (i * k_t_plte_b_step);
        }
        internalPngChunk("PLTE", &plte, plte.len);
        if (with_trns) {
            const trns = [_]u8{ 255, 128, 64 };
            internalPngChunk("tRNS", &trns, trns.len);
        }
    }

    const rawn = internalPngFillRaw(w, h, ch, palette);
    var zlen: c_ulong = s_zbuf.len;
    try testing.expectEqual(k_mz_ok, fw_deflate_compress(&s_zbuf, &zlen, &s_raw, @intCast(rawn)));
    const half: u32 = @intCast(zlen / 2);
    internalPngChunk("IDAT", &s_zbuf, half);
    internalPngChunk("IDAT", @ptrCast(&s_zbuf[half]), @as(u32, @intCast(zlen)) - half);
    internalPngChunk("IEND", null, 0);
}

fn internalProduce(tile_w: u16, tile_h: u16, codec: u8, chunk: usize, info: *jt.jof_info_t) jt.ra8_err_t {
    s_pull = .{ .d = &s_src, .n = s_src_len, .pos = 0, .chunk = chunk };
    s_store = .{ .buf = &s_store_buf, .cap = s_store_buf.len, .len = 0 };
    const cfg = jt.jof_produce_cfg_t{
        .pull = internalTPull,
        .pull_ctx = &s_pull,
        .sink = ja.jof_memstore_sink,
        .sink_ctx = &s_store,
        .tile_w = tile_w,
        .tile_h = tile_h,
        .codec = codec,
        .max_width = k_t_cap_w,
        .max_height = k_t_cap_h,
        .work = &s_work,
        .work_cap = k_t_work_small,
    };
    return ja.jof_produce(&cfg, info);
}

fn internalExpectProduceErr(want: jt.ra8_err_t) !void {
    var info = std.mem.zeroes(jt.jof_info_t);
    try testing.expectEqual(want, internalProduce(k_t_tile, k_t_tile, jt.k_jof_codec_deflate, 0, &info));
}

fn internalProduceRejectSniff() !void {
    s_src[0] = k_t_hostile_lead_byte;
    s_src[1] = 0x00;
    @memset(s_src[2..][0..k_tap_jpeg_body_len], k_tap_fill_jpeg_body);
    s_src_len = k_t_hostile_sniff_len;
    try internalExpectProduceErr(jt.k_ra8_err_not_supported);

    s_src_len = 4;
    try internalExpectProduceErr(jt.k_ra8_err_protocol_error);
}

fn internalProduceRejectPullAndCfg() !void {
    var info = std.mem.zeroes(jt.jof_info_t);
    s_store = .{ .buf = &s_store_buf, .cap = s_store_buf.len, .len = 0 };
    const cfg = jt.jof_produce_cfg_t{
        .pull = internalTPullFail,
        .pull_ctx = null,
        .sink = ja.jof_memstore_sink,
        .sink_ctx = &s_store,
        .tile_w = k_t_tile,
        .tile_h = k_t_tile,
        .codec = jt.k_jof_codec_deflate,
        .max_width = 0,
        .max_height = 0,
        .work = &s_work,
        .work_cap = k_t_work_small,
    };
    try testing.expectEqual(jt.k_ra8_err_hw_error, ja.jof_produce(&cfg, &info));

    var bad = cfg;
    bad.tile_w = 0;
    try testing.expectEqual(jt.k_ra8_err_invalid_arg, ja.jof_produce(&bad, &info));

    bad = cfg;
    bad.codec = k_t_codec_invalid;
    try testing.expectEqual(jt.k_ra8_err_invalid_arg, ja.jof_produce(&bad, &info));

    bad = cfg;
    bad.pull = null;
    try testing.expectEqual(jt.k_ra8_err_null_ptr, ja.jof_produce(&bad, &info));
    try testing.expectEqual(jt.k_ra8_err_null_ptr, ja.jof_produce(&cfg, null));
}

fn internalProduceRejectPngIhdr() !void {
    try internalPngBuild(k_t_png_w, k_t_png_h, 0, false);
    s_src[k_t_src_off_interlace] = 1;
    try internalExpectProduceErr(jt.k_ra8_err_not_supported);

    try internalPngBuild(k_t_png_w, k_t_png_h, 0, false);
    s_src[k_t_src_off_depth] = 16;
    try internalExpectProduceErr(jt.k_ra8_err_not_supported);

    try internalPngBuild(k_t_png_w, k_t_png_h, 0, false);
    s_src[k_t_src_off_ct] = k_t_plte_entries;
    try internalExpectProduceErr(jt.k_ra8_err_not_supported);

    try internalPngBuild(k_t_png_w, k_t_png_h, 0, false);
    s_src[k_t_src_off_w_b0] = 0x00;
    s_src[k_t_src_off_w_b1] = 0x01;
    s_src[k_t_src_off_w_b2] = 0x00;
    s_src[k_t_src_off_w_b3] = 0x00;
    try internalExpectProduceErr(jt.k_ra8_err_invalid_size);

    try internalPngBuild(k_t_png_w, k_t_png_h, 0, false);
    s_src[k_t_src_off_h_b0] = 0x00;
    s_src[k_t_src_off_h_b1] = 0x01;
    s_src[k_t_src_off_h_b2] = 0x00;
    s_src[k_t_src_off_h_b3] = 0x00;
    try internalExpectProduceErr(jt.k_ra8_err_invalid_size);

    try internalPngBuild(k_t_png_w, k_t_png_h, 0, false);
    s_src[k_t_src_off_w_b0] = 0;
    s_src[k_t_src_off_w_b1] = 0;
    s_src[k_t_src_off_w_b2] = 0;
    s_src[k_t_src_off_w_b3] = 0;
    try internalExpectProduceErr(jt.k_ra8_err_invalid_size);

    try internalPngBuild(k_t_png_w, k_t_png_h, 0, false);
    s_src_len = s_src_len / 2;
    try internalExpectProduceErr(jt.k_ra8_err_protocol_error);

    try internalPngBuild(k_t_png_w, k_t_png_h, 3, false);
    @memcpy(s_src[8 + 8 + k_t_png_ihdr_len + 4 + 4 ..][0..4], "yLTE");
    try internalExpectProduceErr(jt.k_ra8_err_validation_failed);

    try internalPngBuild(k_t_png_w, k_t_png_h, 3, true);
    s_src[k_t_src_off_ct] = 2;
    try internalExpectProduceErr(jt.k_ra8_err_not_supported);
}

fn internalProduceRejectBudget() !void {
    {
        try internalPngBuild(k_t_png_w, k_t_png_h, 0, false);
        s_pull = .{ .d = &s_src, .n = s_src_len, .pos = 0, .chunk = 0 };
        s_store = .{ .buf = &s_store_buf, .cap = s_store_buf.len, .len = 0 };
        var info = std.mem.zeroes(jt.jof_info_t);
        const cfg = jt.jof_produce_cfg_t{
            .pull = internalTPull,
            .pull_ctx = &s_pull,
            .sink = ja.jof_memstore_sink,
            .sink_ctx = &s_store,
            .tile_w = k_t_tile,
            .tile_h = k_t_tile,
            .codec = jt.k_jof_codec_deflate,
            .work = &s_work,
            .work_cap = k_t_work_starved,
        };
        try testing.expectEqual(jt.k_ra8_err_invalid_size, ja.jof_produce(&cfg, &info));
    }
    {
        try internalPngBuild(k_t_png_w, k_t_png_h, 0, false);
        s_pull = .{ .d = &s_src, .n = s_src_len, .pos = 0, .chunk = 0 };
        s_store = .{ .buf = &s_store_buf, .cap = k_t_starved_store_cap, .len = 0 };
        var info = std.mem.zeroes(jt.jof_info_t);
        const cfg = jt.jof_produce_cfg_t{
            .pull = internalTPull,
            .pull_ctx = &s_pull,
            .sink = ja.jof_memstore_sink,
            .sink_ctx = &s_store,
            .tile_w = k_t_tile,
            .tile_h = k_t_tile,
            .codec = jt.k_jof_codec_deflate,
            .work = &s_work,
            .work_cap = k_t_work_small,
        };
        try testing.expectEqual(jt.k_ra8_err_no_mem, ja.jof_produce(&cfg, &info));
    }
}

test "internal_produce: hostile / unsupported sources fail closed" {
    try internalProduceRejectSniff();
    try internalProduceRejectPullAndCfg();
    try internalProduceRejectPngIhdr();
    try internalProduceRejectBudget();

    try internalPngBuild(k_t_png_w, k_t_png_h, 3, false);
    s_src[8 + 8 + k_t_png_ihdr_len + 4 + 3] = k_t_plte_bad_len;
    try internalExpectProduceErr(jt.k_ra8_err_validation_failed);
}
