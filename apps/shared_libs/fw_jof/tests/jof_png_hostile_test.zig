//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Hostile-stream corpus for the streaming PNG decoder: every fail-closed
//! arm of the chunk and pixel layers.

const std = @import("std");
const testing = std.testing;
const jof = @import("fw_jof");
const jt = jof.types;
const ja = jof.c_abi;

const k_png_hostile_fill_trailing: u16 = 0xEE;
const k_png_hostile_trailing_len: u16 = 64;
const k_t_be32_hi_shift: u5 = 24;
const k_t_byte_mask: u32 = 0xFF;
const k_t_png_ihdr_len: u8 = 13;
const k_t_ihdr_short_len: u8 = 12;
const k_t_ihdr_off_h_b1: u8 = 5;
const k_t_ihdr_off_h_b3: u8 = 7;
const k_t_ihdr_off_ct: u8 = 9;
const k_t_ihdr_off_compression: u8 = 10;
const k_t_ihdr_off_filter: u8 = 11;
const k_t_zlib_cmf: u8 = 0x78;
const k_t_filter_invalid: u8 = 9;
const k_t_trunc_plte_bytes: u8 = 7;
const k_t_trunc_trns_bytes: u8 = 5;
const k_t_trailer_junk_b0: u8 = 0xAA;
const k_t_trailer_junk_b1: u8 = 0xBB;
const k_t_trailer_junk_b2: u8 = 0xCC;
const k_t_kib: u16 = 1024;
const k_t_arena_kib: u16 = 512;
const k_t_raw_cap: u16 = 4096;
const k_t_zbuf_cap: u16 = 4200;
const k_t_zbig_kib: u16 = 64;
const k_t_frame_dim: u16 = 300;
const k_t_frame_stride: u16 = 301;
const k_t_window_frame_w: u16 = 15;
const k_t_window_frame_h: u16 = 255;
const k_t_plte_oversize_len: u16 = 771;
const k_t_trns_oversize_len: u16 = 300;
const k_t_w: u32 = 8;
const k_t_h: u32 = 8;
const k_t_tile: u32 = 8;
const k_t_src_cap: u32 = 256 * 1024;
const k_t_store_cap: u32 = 128 * 1024;
const k_t_work_cap: u32 = 1024 * 1024;
const k_t_many: u32 = 4100;
const k_t_zout_cap: u32 = 512;

const t_pull_t = extern struct {
    pos: usize = 0,
    fail_at: usize = 0,
};

var s_src: [k_t_src_cap]u8 = @splat(0);
var s_src_len: usize = 0;
var s_store_buf: [k_t_store_cap]u8 = @splat(0);
var s_raw: [k_t_raw_cap]u8 = @splat(0);

const k_mz_ok: i32 = 0;

extern fn fw_deflate_adler32(adler: c_ulong, ptr: ?[*]const u8, buf_len: usize) callconv(.c) c_ulong;
extern fn fw_deflate_compress(pDest: [*]u8, pDest_len: *c_ulong, pSource: [*]const u8, source_len: c_ulong) callconv(.c) c_int;

var s_pull: t_pull_t = std.mem.zeroes(t_pull_t);
var s_store: jt.jof_memstore_t = std.mem.zeroes(jt.jof_memstore_t);
var s_big_trns: [k_t_trns_oversize_len]u8 = @splat(0);
var s_big_plte: [k_t_plte_oversize_len]u8 = @splat(0);
var s_frame: [@as(usize, k_t_frame_dim) * k_t_frame_stride]u8 = @splat(0);
var s_zbig: [@as(usize, k_t_zbig_kib) * k_t_kib]u8 = @splat(0);
var s_zbuf: [k_t_zbuf_cap + k_png_hostile_trailing_len]u8 = @splat(0);
var s_arena: [@as(usize, k_t_arena_kib) * k_t_kib]u8 align(16) = @splat(0);
var s_work: [k_t_work_cap]u8 align(16) = @splat(0);

fn internalTPull(ctx: ?*anyopaque, buf: ?[*]u8, cap: usize, got: ?*usize) callconv(.c) jt.ra8_err_t {
    const p: *t_pull_t = @ptrCast(@alignCast(ctx.?));
    if (p.fail_at != 0 and p.pos >= p.fail_at) {
        got.?.* = 0;
        return jt.k_ra8_err_hw_error;
    }
    var take: usize = s_src_len - p.pos;
    if (take > cap) take = cap;
    if (p.fail_at != 0 and (p.pos + take) > p.fail_at) {
        take = p.fail_at - p.pos;
    }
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

fn internalPutChunk(chunk_type: *const [4]u8, data: ?[*]const u8, len: u32) void {
    var hdr: [8]u8 = undefined;
    hdr[0] = @truncate(len >> k_t_be32_hi_shift);
    hdr[1] = @truncate((len >> 16) & k_t_byte_mask);
    hdr[2] = @truncate((len >> 8) & k_t_byte_mask);
    hdr[3] = @truncate(len & k_t_byte_mask);
    @memcpy(hdr[4..8], chunk_type);
    internalPut(&hdr);
    if (len > 0) {
        internalPut(data.?[0..len]);
    }
    const crc = [_]u8{ 0, 0, 0, 0 };
    internalPut(&crc);
}

fn internalBeginPng(w: u32, h: u32, color: u8, extra_field: u8, extra_val: u8) void {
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
    if (extra_field != 0) {
        ihdr[extra_field] = extra_val;
    }
    internalPutChunk("IHDR", &ihdr, ihdr.len);
}

fn internalMakeZlib(w: u32, h: u32, filter: u8, out: []u8) !u32 {
    var o: usize = 0;
    var y: u32 = 0;
    while (y < h) : (y += 1) {
        s_raw[o] = filter;
        o += 1;
        var x: u32 = 0;
        while (x < w) : (x += 1) {
            s_raw[o] = @truncate(x + y);
            o += 1;
        }
    }
    var zlen: c_ulong = k_t_zout_cap;
    try testing.expectEqual(k_mz_ok, fw_deflate_compress(out.ptr, &zlen, &s_raw, @intCast(o)));
    return @intCast(zlen);
}

fn internalCraftProduce(fail_at: usize) jt.ra8_err_t {
    s_pull = .{ .pos = 0, .fail_at = fail_at };
    s_store = .{ .buf = &s_store_buf, .cap = s_store_buf.len, .len = 0 };
    const cfg = jt.jof_produce_cfg_t{
        .pull = internalTPull,
        .pull_ctx = &s_pull,
        .sink = ja.jof_memstore_sink,
        .sink_ctx = &s_store,
        .tile_w = k_t_tile,
        .tile_h = k_t_tile,
        .codec = jt.k_jof_codec_raw,
        .max_width = 512,
        .max_height = 512,
        .work = &s_work,
        .work_cap = s_work.len,
    };
    var info = std.mem.zeroes(jt.jof_info_t);
    return ja.jof_produce(&cfg, &info);
}

fn internalCraftProduceWith(tile_w: u16, tile_h: u16, codec: u8, work_cap: usize) jt.ra8_err_t {
    s_pull = .{ .pos = 0, .fail_at = 0 };
    s_store = .{ .buf = &s_store_buf, .cap = s_store_buf.len, .len = 0 };
    const cfg = jt.jof_produce_cfg_t{
        .pull = internalTPull,
        .pull_ctx = &s_pull,
        .sink = ja.jof_memstore_sink,
        .sink_ctx = &s_store,
        .tile_w = tile_w,
        .tile_h = tile_h,
        .codec = codec,
        .max_width = 512,
        .max_height = 512,
        .work = &s_work,
        .work_cap = work_cap,
    };
    var info = std.mem.zeroes(jt.jof_info_t);
    return ja.jof_produce(&cfg, &info);
}

test "png hostile: filters / palette / row-count lies" {
    internalBeginPng(k_t_w, k_t_h, 0, 0, 0);
    var z: [k_t_zout_cap]u8 = undefined;
    var zlen = try internalMakeZlib(k_t_w, k_t_h, k_t_filter_invalid, &z);
    internalPutChunk("IDAT", &z, zlen);
    internalPutChunk("IEND", null, 0);
    try testing.expectEqual(jt.k_ra8_err_validation_failed, internalCraftProduce(0));

    internalBeginPng(k_t_w, k_t_h, 3, 0, 0);
    const plte = [_]u8{ 1, 2, 3, 4, 5, 6 };
    internalPutChunk("PLTE", &plte, plte.len);
    zlen = try internalMakeZlib(k_t_w, k_t_h, 0, &z);
    internalPutChunk("IDAT", &z, zlen);
    internalPutChunk("IEND", null, 0);
    try testing.expectEqual(jt.k_ra8_err_validation_failed, internalCraftProduce(0));

    internalBeginPng(k_t_w, k_t_h, 0, 0, 0);
    zlen = try internalMakeZlib(k_t_w, k_t_h + 1, 0, &z);
    internalPutChunk("IDAT", &z, zlen);
    internalPutChunk("IEND", null, 0);
    try testing.expectEqual(jt.k_ra8_err_validation_failed, internalCraftProduce(0));

    internalBeginPng(k_t_w, k_t_h, 0, 0, 0);
    zlen = try internalMakeZlib(k_t_w, k_t_h - 2, 0, &z);
    internalPutChunk("IDAT", &z, zlen);
    internalPutChunk("IEND", null, 0);
    try testing.expectEqual(jt.k_ra8_err_validation_failed, internalCraftProduce(0));

    internalBeginPng(k_t_w, k_t_h, 0, 0, 0);
    zlen = try internalMakeZlib(k_t_w, k_t_h, 0, &z);
    z[zlen] = k_t_trailer_junk_b0;
    z[zlen + 1] = k_t_trailer_junk_b1;
    z[zlen + 2] = k_t_trailer_junk_b2;
    internalPutChunk("IDAT", &z, zlen + 3);
    internalPutChunk("IEND", null, 0);
    try testing.expectEqual(jt.k_ra8_err_validation_failed, internalCraftProduce(0));
}

test "png hostile: chunk-layer structure arms" {
    var z: [k_t_zout_cap]u8 = @splat(0);

    internalBeginPng(k_t_w, k_t_h, 0, k_t_ihdr_off_compression, 1);
    try testing.expectEqual(jt.k_ra8_err_not_supported, internalCraftProduce(0));

    internalBeginPng(k_t_w, k_t_h, 0, k_t_ihdr_off_filter, 1);
    try testing.expectEqual(jt.k_ra8_err_not_supported, internalCraftProduce(0));

    const sig = [_]u8{ 0x89, 'P', 'N', 'G', 0x0D, 0x0A, 0x1A, 0x0A };
    s_src_len = 0;
    internalPut(&sig);
    internalPutChunk("JUNK", &z, k_t_png_ihdr_len);
    try testing.expectEqual(jt.k_ra8_err_protocol_error, internalCraftProduce(0));

    internalBeginPng(k_t_w, k_t_h, 0, 0, 0);
    const huge = [_]u8{ 0x80, 0, 0, 0, 'j', 'U', 'N', 'K' };
    internalPut(&huge);
    try testing.expectEqual(jt.k_ra8_err_protocol_error, internalCraftProduce(0));

    internalBeginPng(k_t_w, k_t_h, 3, 0, 0);
    const plte = [_]u8{ 1, 2, 3, 4, 5, 6 };
    internalPutChunk("PLTE", &plte, plte.len);
    internalPutChunk("tRNS", &s_big_trns, s_big_trns.len);
    try testing.expectEqual(jt.k_ra8_err_validation_failed, internalCraftProduce(0));

    internalBeginPng(k_t_w, k_t_h, 0, 0, 0);
    internalPutChunk("IEND", null, 0);
    try testing.expectEqual(jt.k_ra8_err_protocol_error, internalCraftProduce(0));
}

test "png hostile: IDAT tail arms" {
    var z: [k_t_zout_cap]u8 = undefined;

    internalBeginPng(k_t_w, k_t_h, 0, 0, 0);
    var zlen = try internalMakeZlib(k_t_w, k_t_h, 0, &z);
    internalPutChunk("IDAT", &z, zlen);
    const text = [_]u8{ 'o', 'k', 'o', 'k' };
    internalPutChunk("tEXt", &text, text.len);
    internalPutChunk("IEND", null, 0);
    try testing.expectEqual(jt.k_ra8_ok, internalCraftProduce(0));

    internalBeginPng(k_t_w, k_t_h, 0, 0, 0);
    zlen = try internalMakeZlib(k_t_w, k_t_h, 0, &z);
    internalPutChunk("IDAT", &z, zlen);
    internalPutChunk("IDAT", &z, 4);
    internalPutChunk("IEND", null, 0);
    try testing.expectEqual(jt.k_ra8_err_protocol_error, internalCraftProduce(0));

    internalBeginPng(k_t_w, k_t_h, 0, 0, 0);
    zlen = try internalMakeZlib(k_t_w, k_t_h, 0, &z);
    internalPutChunk("IDAT", &z, zlen / 2);
    internalPutChunk("tEXt", &text, text.len);
    internalPutChunk("IEND", null, 0);
    try testing.expectEqual(jt.k_ra8_err_protocol_error, internalCraftProduce(0));
}

test "png hostile: truncation / transport failures per phase" {
    var z: [k_t_zout_cap]u8 = undefined;
    const zlen = try internalMakeZlib(k_t_w, k_t_h, 0, &z);

    internalBeginPng(k_t_w, k_t_h, 0, 0, 0);
    const after_ihdr: usize = s_src_len;
    internalPutChunk("IDAT", &z, zlen);
    const after_idat_payload: usize = s_src_len - 4;
    const after_idat_crc: usize = s_src_len;
    internalPutChunk("IEND", null, 0);

    try testing.expectEqual(jt.k_ra8_err_hw_error, internalCraftProduce(after_ihdr - 2));
    try testing.expectEqual(jt.k_ra8_err_hw_error, internalCraftProduce(after_ihdr + 20));
    try testing.expectEqual(jt.k_ra8_err_hw_error, internalCraftProduce(after_idat_payload + 2));
    try testing.expectEqual(jt.k_ra8_err_hw_error, internalCraftProduce(after_idat_crc + 2));

    const full: usize = s_src_len;
    s_src_len = after_ihdr - 2;
    try testing.expectEqual(jt.k_ra8_err_protocol_error, internalCraftProduce(0));
    s_src_len = after_idat_payload + 2;
    try testing.expectEqual(jt.k_ra8_err_protocol_error, internalCraftProduce(0));
    s_src_len = after_idat_crc + 3;
    try testing.expectEqual(jt.k_ra8_err_protocol_error, internalCraftProduce(0));
    s_src_len = full;

    internalBeginPng(k_t_w, k_t_h, 0, 0, 0);
    s_src_len = 8 + 8 + 6;
    try testing.expectEqual(jt.k_ra8_err_protocol_error, internalCraftProduce(0));

    internalBeginPng(k_t_w, k_t_h, 3, 0, 0);
    const plte = [_]u8{ 1, 2, 3, 4, 5, 6 };
    internalPutChunk("PLTE", &plte, plte.len);
    s_src_len -= k_t_trunc_plte_bytes;
    try testing.expectEqual(jt.k_ra8_err_protocol_error, internalCraftProduce(0));

    internalBeginPng(k_t_w, k_t_h, 3, 0, 0);
    internalPutChunk("PLTE", &plte, plte.len);
    const trns = [_]u8{ 9, 9 };
    internalPutChunk("tRNS", &trns, trns.len);
    s_src_len -= k_t_trunc_trns_bytes;
    try testing.expectEqual(jt.k_ra8_err_protocol_error, internalCraftProduce(0));
}

test "png hostile: chunk-budget floods" {
    var z: [k_t_zout_cap]u8 = undefined;
    const text = [_]u8{'x'};

    internalBeginPng(k_t_w, k_t_h, 0, 0, 0);
    for (0..k_t_many) |_| {
        internalPutChunk("tEXt", &text, text.len);
    }
    try testing.expectEqual(jt.k_ra8_err_protocol_error, internalCraftProduce(0));

    internalBeginPng(k_t_w, k_t_h, 0, 0, 0);
    for (0..k_t_many) |_| {
        internalPutChunk("IDAT", null, 0);
    }
    internalPutChunk("IEND", null, 0);
    try testing.expectEqual(jt.k_ra8_err_protocol_error, internalCraftProduce(0));

    internalBeginPng(k_t_w, k_t_h, 0, 0, 0);
    const zlen = try internalMakeZlib(k_t_w, k_t_h, 0, &z);
    internalPutChunk("IDAT", &z, zlen);
    for (0..k_t_many) |_| {
        internalPutChunk("tEXt", &text, text.len);
    }
    try testing.expectEqual(jt.k_ra8_err_protocol_error, internalCraftProduce(0));
}

test "png hostile: grid cap + pixel-path arena exhaustion" {
    var fo: usize = 0;
    var y: u32 = 0;
    while (y < k_t_frame_dim) : (y += 1) {
        s_frame[fo] = 0;
        fo += 1;
        var x: u32 = 0;
        while (x < k_t_frame_dim) : (x += 1) {
            s_frame[fo] = @truncate(x ^ y);
            fo += 1;
        }
    }
    var zl: c_ulong = s_zbig.len;
    try testing.expectEqual(k_mz_ok, fw_deflate_compress(&s_zbig, &zl, &s_frame, @intCast(fo)));
    internalBeginPng(k_t_frame_dim, k_t_frame_dim, 0, 0, 0);
    internalPutChunk("IDAT", &s_zbig, @intCast(zl));
    internalPutChunk("IEND", null, 0);
    try testing.expectEqual(jt.k_ra8_err_invalid_size, internalCraftProduceWith(1, 1, jt.k_jof_codec_raw, s_work.len));

    var zz: [k_t_zout_cap]u8 = undefined;
    const zzl = try internalMakeZlib(k_t_w, k_t_h, 0, &zz);
    internalBeginPng(k_t_w, k_t_h, 0, 0, 0);
    internalPutChunk("IDAT", &zz, zzl);
    internalPutChunk("IEND", null, 0);
    try testing.expectEqual(
        jt.k_ra8_err_invalid_size,
        internalCraftProduceWith(k_t_tile, k_t_tile, jt.k_jof_codec_deflate, 250 * 1024),
    );
}

test "png hostile: IHDR height-zero + short-payload arms" {
    internalBeginPng(k_t_w, 0, 0, 0, 0);
    try testing.expectEqual(jt.k_ra8_err_invalid_size, internalCraftProduce(0));

    const sig = [_]u8{ 0x89, 'P', 'N', 'G', 0x0D, 0x0A, 0x1A, 0x0A };
    s_src_len = 0;
    internalPut(&sig);
    const short_ihdr: [k_t_ihdr_short_len]u8 = @splat(0);
    internalPutChunk("IHDR", &short_ihdr, short_ihdr.len);
    try testing.expectEqual(jt.k_ra8_err_protocol_error, internalCraftProduce(0));
}

test "png hostile: PLTE/tRNS ordering + shape arms" {
    const plte = [_]u8{ 1, 2, 3, 4, 5, 6 };
    const trns = [_]u8{ 9, 9 };

    internalBeginPng(k_t_w, k_t_h, 3, 0, 0);
    internalPutChunk("PLTE", null, 0);
    try testing.expectEqual(jt.k_ra8_err_validation_failed, internalCraftProduce(0));

    internalBeginPng(k_t_w, k_t_h, 3, 0, 0);
    internalPutChunk("PLTE", &s_big_plte, s_big_plte.len);
    try testing.expectEqual(jt.k_ra8_err_validation_failed, internalCraftProduce(0));

    internalBeginPng(k_t_w, k_t_h, 3, 0, 0);
    internalPutChunk("PLTE", &plte, plte.len);
    internalPutChunk("PLTE", &plte, plte.len);
    try testing.expectEqual(jt.k_ra8_err_validation_failed, internalCraftProduce(0));

    internalBeginPng(k_t_w, k_t_h, 3, 0, 0);
    internalPutChunk("tRNS", &trns, trns.len);
    try testing.expectEqual(jt.k_ra8_err_validation_failed, internalCraftProduce(0));

    internalBeginPng(k_t_w, k_t_h, 3, 0, 0);
    internalPutChunk("PLTE", &plte, plte.len);
    internalPutChunk("tRNS", &trns, trns.len);
    internalPutChunk("tRNS", &trns, trns.len);
    try testing.expectEqual(jt.k_ra8_err_validation_failed, internalCraftProduce(0));
}

fn internalPngRawScanlines(w: u32, h: u32) usize {
    var raw: usize = 0;
    var y: u32 = 0;
    while (y < h) : (y += 1) {
        s_raw[raw] = 0;
        raw += 1;
        var x: u32 = 0;
        while (x < w) : (x += 1) {
            s_raw[raw] = @truncate(x * y);
            raw += 1;
        }
    }
    return raw;
}

fn internalDeflateStoredHeader(out: []u8, len: u16, final: bool) usize {
    var o: usize = 0;
    out[o] = if (final) 1 else 0;
    o += 1;
    out[o] = @truncate(len & k_t_byte_mask);
    o += 1;
    out[o] = @truncate(len >> 8);
    o += 1;
    const nlen: u16 = ~len;
    out[o] = @truncate(nlen & k_t_byte_mask);
    o += 1;
    out[o] = @truncate(nlen >> 8);
    o += 1;
    return o;
}

fn internalZlibAdlerTrailer(out: []u8, raw: usize) usize {
    const adler = fw_deflate_adler32(fw_deflate_adler32(0, null, 0), &s_raw, @intCast(raw));
    out[0] = @truncate((adler >> k_t_be32_hi_shift) & k_t_byte_mask);
    out[1] = @truncate((adler >> 16) & k_t_byte_mask);
    out[2] = @truncate((adler >> 8) & k_t_byte_mask);
    out[3] = @truncate(adler & k_t_byte_mask);
    return 4;
}

fn internalMakeZlibStored(w: u32, h: u32, out: []u8) u32 {
    const raw = internalPngRawScanlines(w, h);
    var o: usize = 0;
    out[o] = k_t_zlib_cmf;
    o += 1;
    out[o] = 0x01;
    o += 1;

    var left: usize = raw;
    var pos: usize = 0;
    while (left > 0) {
        const blk: usize = if (left > (raw / 2)) (raw / 2) else left;
        o += internalDeflateStoredHeader(out[o..], @intCast(blk), blk == left);
        @memcpy(out[o..][0..blk], s_raw[pos..][0..blk]);
        o += blk;
        pos += blk;
        left -= blk;
    }
    o += internalZlibAdlerTrailer(out[o..], raw);
    return @intCast(o);
}

test "png hostile: partial-row + past-window IDAT residue" {
    internalBeginPng(k_t_w, k_t_h, 0, 0, 0);
    var o: usize = 0;
    var y: u32 = 0;
    while (y < k_t_h) : (y += 1) {
        s_raw[o] = 0;
        o += 1;
        var x: u32 = 0;
        while (x < k_t_w) : (x += 1) {
            s_raw[o] = @truncate(x + y);
            o += 1;
        }
    }
    s_raw[o] = 0;
    o += 1;
    s_raw[o] = 1;
    o += 1;
    s_raw[o] = 2;
    o += 1;
    var z: [k_t_zout_cap]u8 = undefined;
    var zlen: c_ulong = k_t_zout_cap;
    try testing.expectEqual(k_mz_ok, fw_deflate_compress(&z, &zlen, &s_raw, @intCast(o)));
    internalPutChunk("IDAT", &z, @intCast(zlen));
    internalPutChunk("IEND", null, 0);
    try testing.expectEqual(jt.k_ra8_err_validation_failed, internalCraftProduce(0));

    const zl = internalMakeZlibStored(15, 255, &s_zbuf);
    try testing.expectEqual(@as(u32, 4096), zl);
    @memset(s_zbuf[zl..][0..k_png_hostile_trailing_len], k_png_hostile_fill_trailing);
    internalBeginPng(k_t_window_frame_w, k_t_window_frame_h, 0, 0, 0);
    internalPutChunk("IDAT", &s_zbuf, zl + k_png_hostile_trailing_len);
    internalPutChunk("IEND", null, 0);
    try testing.expectEqual(jt.k_ra8_err_validation_failed, internalCraftProduce(0));
}

fn internalTGeomOk(ctx: ?*anyopaque, width: u16, height: u16, channels: u8) callconv(.c) jt.ra8_err_t {
    _ = .{ ctx, width, height, channels };
    return jt.k_ra8_ok;
}

fn internalTRowsOk(ctx: ?*anyopaque, px: ?[*]const u8, width: u16, y0: u16, nrows: u16, channels: u8) callconv(.c) jt.ra8_err_t {
    _ = .{ ctx, px, width, y0, nrows, channels };
    return jt.k_ra8_ok;
}

fn internalAssertPngSignatureFailures(bump: *jt.jof_bump_t, pull: *t_pull_t) !void {
    s_src_len = 0;
    const half_sig = [_]u8{ 0x89, 'P', 'N', 'G' };
    internalPut(&half_sig);
    pull.* = .{ .pos = 0, .fail_at = 2 };
    try testing.expectEqual(
        jt.k_ra8_err_hw_error,
        ja.priv_jof_png_rows(internalTPull, pull, bump, 512, 512, internalTGeomOk, internalTRowsOk, null),
    );

    s_src_len = 0;
    const bad_sig = [_]u8{ 'N', 'O', 'T', 'A', 'P', 'N', 'G', '!' };
    internalPut(&bad_sig);
    pull.* = .{ .pos = 0, .fail_at = 0 };
    try testing.expectEqual(
        jt.k_ra8_err_protocol_error,
        ja.priv_jof_png_rows(internalTPull, pull, bump, 512, 512, internalTGeomOk, internalTRowsOk, null),
    );
}

fn internalAssertPngNullGuards(bump: *jt.jof_bump_t, pull: *t_pull_t) !void {
    try testing.expectEqual(
        jt.k_ra8_err_null_ptr,
        ja.priv_jof_png_rows(null, pull, bump, 512, 512, internalTGeomOk, internalTRowsOk, null),
    );
    try testing.expectEqual(
        jt.k_ra8_err_null_ptr,
        ja.priv_jof_png_rows(internalTPull, pull, null, 512, 512, internalTGeomOk, internalTRowsOk, null),
    );
    try testing.expectEqual(
        jt.k_ra8_err_null_ptr,
        ja.priv_jof_png_rows(internalTPull, pull, bump, 512, 512, null, internalTRowsOk, null),
    );
    try testing.expectEqual(
        jt.k_ra8_err_null_ptr,
        ja.priv_jof_png_rows(internalTPull, pull, bump, 512, 512, internalTGeomOk, null, null),
    );
}

test "png hostile: direct seam (signature + null guards)" {
    var bump = jt.jof_bump_t{ .base = &s_arena, .cap = s_arena.len, .off = 0 };
    var pull = std.mem.zeroes(t_pull_t);
    try internalAssertPngSignatureFailures(&bump, &pull);
    try internalAssertPngNullGuards(&bump, &pull);
}
