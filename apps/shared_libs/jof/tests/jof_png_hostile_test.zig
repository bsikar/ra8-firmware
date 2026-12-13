//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Hostile-stream corpus for the streaming PNG decoder: every fail-closed
//! arm of the chunk and pixel layers.

const std = @import("std");
const testing = std.testing;
const c = @import("c");

const k_mz_ok: c_int = 0;

extern fn mz_adler32(adler: c_ulong, ptr: ?[*]const u8, buf_len: usize) callconv(.c) c_ulong;
extern fn mz_compress(pDest: [*]u8, pDest_len: *c_ulong, pSource: [*]const u8, source_len: c_ulong) callconv(.c) c_int;

var s_pull: c.t_pull_t = std.mem.zeroes(c.t_pull_t);
var s_store: c.jof_memstore_t = std.mem.zeroes(c.jof_memstore_t);
var s_big_trns: [c.k_t_trns_oversize_len]u8 = @splat(0);
var s_big_plte: [c.k_t_plte_oversize_len]u8 = @splat(0);
var s_frame: [@as(usize, c.k_t_frame_dim) * c.k_t_frame_stride]u8 = @splat(0);
var s_zbig: [@as(usize, c.k_t_zbig_kib) * c.k_t_kib]u8 = @splat(0);
var s_zbuf: [c.k_t_zbuf_cap + c.k_png_hostile_trailing_len]u8 = @splat(0);
var s_arena: [@as(usize, c.k_t_arena_kib) * c.k_t_kib]u8 align(16) = @splat(0);
var s_work: [c.k_t_work_cap]u8 align(16) = @splat(0);

fn internalTPull(ctx: ?*anyopaque, buf: [*c]u8, cap: usize, got: [*c]usize) callconv(.c) c.ra8_err_t {
    const p: *c.t_pull_t = @ptrCast(@alignCast(ctx.?));
    if (p.fail_at != 0 and p.pos >= p.fail_at) {
        got.* = 0;
        return c.k_ra8_err_hw_error;
    }
    var take: usize = c.s_src_len - p.pos;
    if (take > cap) take = cap;
    if (p.fail_at != 0 and (p.pos + take) > p.fail_at) {
        take = p.fail_at - p.pos;
    }
    if (take > 0) {
        @memcpy(buf[0..take], c.s_src[p.pos..][0..take]);
    }
    p.pos += take;
    got.* = take;
    return c.k_ra8_ok;
}

fn internalPut(d: []const u8) void {
    @memcpy(c.s_src[c.s_src_len..][0..d.len], d);
    c.s_src_len += d.len;
}

fn internalPutChunk(chunk_type: *const [4]u8, data: ?[*]const u8, len: u32) void {
    var hdr: [8]u8 = undefined;
    hdr[0] = @truncate(len >> c.k_t_be32_hi_shift);
    hdr[1] = @truncate((len >> 16) & c.k_t_byte_mask);
    hdr[2] = @truncate((len >> 8) & c.k_t_byte_mask);
    hdr[3] = @truncate(len & c.k_t_byte_mask);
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
    c.s_src_len = 0;
    internalPut(&sig);
    var ihdr: [c.k_t_png_ihdr_len]u8 = @splat(0);
    ihdr[0] = @truncate(w >> c.k_t_be32_hi_shift);
    ihdr[1] = @truncate((w >> 16) & c.k_t_byte_mask);
    ihdr[2] = @truncate((w >> 8) & c.k_t_byte_mask);
    ihdr[3] = @truncate(w & c.k_t_byte_mask);
    ihdr[4] = @truncate(h >> c.k_t_be32_hi_shift);
    ihdr[c.k_t_ihdr_off_h_b1] = @truncate((h >> 16) & c.k_t_byte_mask);
    ihdr[6] = @truncate((h >> 8) & c.k_t_byte_mask);
    ihdr[c.k_t_ihdr_off_h_b3] = @truncate(h & c.k_t_byte_mask);
    ihdr[8] = 8;
    ihdr[c.k_t_ihdr_off_ct] = color;
    if (extra_field != 0) {
        ihdr[extra_field] = extra_val;
    }
    internalPutChunk("IHDR", &ihdr, ihdr.len);
}

fn internalMakeZlib(w: u32, h: u32, filter: u8, out: []u8) !u32 {
    var o: usize = 0;
    var y: u32 = 0;
    while (y < h) : (y += 1) {
        c.s_raw[o] = filter;
        o += 1;
        var x: u32 = 0;
        while (x < w) : (x += 1) {
            c.s_raw[o] = @truncate(x + y);
            o += 1;
        }
    }
    var zlen: c_ulong = c.k_t_zout_cap;
    try testing.expectEqual(k_mz_ok, mz_compress(out.ptr, &zlen, &c.s_raw, @intCast(o)));
    return @intCast(zlen);
}

fn internalCraftProduce(fail_at: usize) c.ra8_err_t {
    s_pull = .{ .pos = 0, .fail_at = fail_at };
    s_store = .{ .buf = &c.s_store_buf, .cap = c.s_store_buf.len, .len = 0 };
    const cfg = c.jof_produce_cfg_t{
        .pull = internalTPull,
        .pull_ctx = &s_pull,
        .sink = c.jof_memstore_sink,
        .sink_ctx = &s_store,
        .tile_w = c.k_t_tile,
        .tile_h = c.k_t_tile,
        .codec = c.k_jof_codec_raw,
        .max_width = 512,
        .max_height = 512,
        .work = &s_work,
        .work_cap = s_work.len,
    };
    var info = std.mem.zeroes(c.jof_info_t);
    return c.jof_produce(&cfg, &info);
}

fn internalCraftProduceWith(tile_w: u16, tile_h: u16, codec: u8, work_cap: usize) c.ra8_err_t {
    s_pull = .{ .pos = 0, .fail_at = 0 };
    s_store = .{ .buf = &c.s_store_buf, .cap = c.s_store_buf.len, .len = 0 };
    const cfg = c.jof_produce_cfg_t{
        .pull = internalTPull,
        .pull_ctx = &s_pull,
        .sink = c.jof_memstore_sink,
        .sink_ctx = &s_store,
        .tile_w = tile_w,
        .tile_h = tile_h,
        .codec = codec,
        .max_width = 512,
        .max_height = 512,
        .work = &s_work,
        .work_cap = work_cap,
    };
    var info = std.mem.zeroes(c.jof_info_t);
    return c.jof_produce(&cfg, &info);
}

test "png hostile: filters / palette / row-count lies" {
    internalBeginPng(c.k_t_w, c.k_t_h, 0, 0, 0);
    var z: [c.k_t_zout_cap]u8 = undefined;
    var zlen = try internalMakeZlib(c.k_t_w, c.k_t_h, c.k_t_filter_invalid, &z);
    internalPutChunk("IDAT", &z, zlen);
    internalPutChunk("IEND", null, 0);
    try testing.expectEqual(c.k_ra8_err_validation_failed, internalCraftProduce(0));

    internalBeginPng(c.k_t_w, c.k_t_h, 3, 0, 0);
    const plte = [_]u8{ 1, 2, 3, 4, 5, 6 };
    internalPutChunk("PLTE", &plte, plte.len);
    zlen = try internalMakeZlib(c.k_t_w, c.k_t_h, 0, &z);
    internalPutChunk("IDAT", &z, zlen);
    internalPutChunk("IEND", null, 0);
    try testing.expectEqual(c.k_ra8_err_validation_failed, internalCraftProduce(0));

    internalBeginPng(c.k_t_w, c.k_t_h, 0, 0, 0);
    zlen = try internalMakeZlib(c.k_t_w, c.k_t_h + 1, 0, &z);
    internalPutChunk("IDAT", &z, zlen);
    internalPutChunk("IEND", null, 0);
    try testing.expectEqual(c.k_ra8_err_validation_failed, internalCraftProduce(0));

    internalBeginPng(c.k_t_w, c.k_t_h, 0, 0, 0);
    zlen = try internalMakeZlib(c.k_t_w, c.k_t_h - 2, 0, &z);
    internalPutChunk("IDAT", &z, zlen);
    internalPutChunk("IEND", null, 0);
    try testing.expectEqual(c.k_ra8_err_validation_failed, internalCraftProduce(0));

    internalBeginPng(c.k_t_w, c.k_t_h, 0, 0, 0);
    zlen = try internalMakeZlib(c.k_t_w, c.k_t_h, 0, &z);
    z[zlen] = c.k_t_trailer_junk_b0;
    z[zlen + 1] = c.k_t_trailer_junk_b1;
    z[zlen + 2] = c.k_t_trailer_junk_b2;
    internalPutChunk("IDAT", &z, zlen + 3);
    internalPutChunk("IEND", null, 0);
    try testing.expectEqual(c.k_ra8_err_validation_failed, internalCraftProduce(0));
}

test "png hostile: chunk-layer structure arms" {
    var z: [c.k_t_zout_cap]u8 = @splat(0);

    internalBeginPng(c.k_t_w, c.k_t_h, 0, c.k_t_ihdr_off_compression, 1);
    try testing.expectEqual(c.k_ra8_err_not_supported, internalCraftProduce(0));

    internalBeginPng(c.k_t_w, c.k_t_h, 0, c.k_t_ihdr_off_filter, 1);
    try testing.expectEqual(c.k_ra8_err_not_supported, internalCraftProduce(0));

    const sig = [_]u8{ 0x89, 'P', 'N', 'G', 0x0D, 0x0A, 0x1A, 0x0A };
    c.s_src_len = 0;
    internalPut(&sig);
    internalPutChunk("JUNK", &z, c.k_t_png_ihdr_len);
    try testing.expectEqual(c.k_ra8_err_protocol_error, internalCraftProduce(0));

    internalBeginPng(c.k_t_w, c.k_t_h, 0, 0, 0);
    const huge = [_]u8{ 0x80, 0, 0, 0, 'j', 'U', 'N', 'K' };
    internalPut(&huge);
    try testing.expectEqual(c.k_ra8_err_protocol_error, internalCraftProduce(0));

    internalBeginPng(c.k_t_w, c.k_t_h, 3, 0, 0);
    const plte = [_]u8{ 1, 2, 3, 4, 5, 6 };
    internalPutChunk("PLTE", &plte, plte.len);
    internalPutChunk("tRNS", &s_big_trns, s_big_trns.len);
    try testing.expectEqual(c.k_ra8_err_validation_failed, internalCraftProduce(0));

    internalBeginPng(c.k_t_w, c.k_t_h, 0, 0, 0);
    internalPutChunk("IEND", null, 0);
    try testing.expectEqual(c.k_ra8_err_protocol_error, internalCraftProduce(0));
}

test "png hostile: IDAT tail arms" {
    var z: [c.k_t_zout_cap]u8 = undefined;

    internalBeginPng(c.k_t_w, c.k_t_h, 0, 0, 0);
    var zlen = try internalMakeZlib(c.k_t_w, c.k_t_h, 0, &z);
    internalPutChunk("IDAT", &z, zlen);
    const text = [_]u8{ 'o', 'k', 'o', 'k' };
    internalPutChunk("tEXt", &text, text.len);
    internalPutChunk("IEND", null, 0);
    try testing.expectEqual(c.k_ra8_ok, internalCraftProduce(0));

    internalBeginPng(c.k_t_w, c.k_t_h, 0, 0, 0);
    zlen = try internalMakeZlib(c.k_t_w, c.k_t_h, 0, &z);
    internalPutChunk("IDAT", &z, zlen);
    internalPutChunk("IDAT", &z, 4);
    internalPutChunk("IEND", null, 0);
    try testing.expectEqual(c.k_ra8_err_protocol_error, internalCraftProduce(0));

    internalBeginPng(c.k_t_w, c.k_t_h, 0, 0, 0);
    zlen = try internalMakeZlib(c.k_t_w, c.k_t_h, 0, &z);
    internalPutChunk("IDAT", &z, zlen / 2);
    internalPutChunk("tEXt", &text, text.len);
    internalPutChunk("IEND", null, 0);
    try testing.expectEqual(c.k_ra8_err_protocol_error, internalCraftProduce(0));
}

test "png hostile: truncation / transport failures per phase" {
    var z: [c.k_t_zout_cap]u8 = undefined;
    const zlen = try internalMakeZlib(c.k_t_w, c.k_t_h, 0, &z);

    internalBeginPng(c.k_t_w, c.k_t_h, 0, 0, 0);
    const after_ihdr: usize = c.s_src_len;
    internalPutChunk("IDAT", &z, zlen);
    const after_idat_payload: usize = c.s_src_len - 4;
    const after_idat_crc: usize = c.s_src_len;
    internalPutChunk("IEND", null, 0);

    try testing.expectEqual(c.k_ra8_err_hw_error, internalCraftProduce(after_ihdr - 2));
    try testing.expectEqual(c.k_ra8_err_hw_error, internalCraftProduce(after_ihdr + 20));
    try testing.expectEqual(c.k_ra8_err_hw_error, internalCraftProduce(after_idat_payload + 2));
    try testing.expectEqual(c.k_ra8_err_hw_error, internalCraftProduce(after_idat_crc + 2));

    const full: usize = c.s_src_len;
    c.s_src_len = after_ihdr - 2;
    try testing.expectEqual(c.k_ra8_err_protocol_error, internalCraftProduce(0));
    c.s_src_len = after_idat_payload + 2;
    try testing.expectEqual(c.k_ra8_err_protocol_error, internalCraftProduce(0));
    c.s_src_len = after_idat_crc + 3;
    try testing.expectEqual(c.k_ra8_err_protocol_error, internalCraftProduce(0));
    c.s_src_len = full;

    internalBeginPng(c.k_t_w, c.k_t_h, 0, 0, 0);
    c.s_src_len = 8 + 8 + 6;
    try testing.expectEqual(c.k_ra8_err_protocol_error, internalCraftProduce(0));

    internalBeginPng(c.k_t_w, c.k_t_h, 3, 0, 0);
    const plte = [_]u8{ 1, 2, 3, 4, 5, 6 };
    internalPutChunk("PLTE", &plte, plte.len);
    c.s_src_len -= c.k_t_trunc_plte_bytes;
    try testing.expectEqual(c.k_ra8_err_protocol_error, internalCraftProduce(0));

    internalBeginPng(c.k_t_w, c.k_t_h, 3, 0, 0);
    internalPutChunk("PLTE", &plte, plte.len);
    const trns = [_]u8{ 9, 9 };
    internalPutChunk("tRNS", &trns, trns.len);
    c.s_src_len -= c.k_t_trunc_trns_bytes;
    try testing.expectEqual(c.k_ra8_err_protocol_error, internalCraftProduce(0));
}

test "png hostile: chunk-budget floods" {
    var z: [c.k_t_zout_cap]u8 = undefined;
    const text = [_]u8{'x'};

    internalBeginPng(c.k_t_w, c.k_t_h, 0, 0, 0);
    for (0..c.k_t_many) |_| {
        internalPutChunk("tEXt", &text, text.len);
    }
    try testing.expectEqual(c.k_ra8_err_protocol_error, internalCraftProduce(0));

    internalBeginPng(c.k_t_w, c.k_t_h, 0, 0, 0);
    for (0..c.k_t_many) |_| {
        internalPutChunk("IDAT", null, 0);
    }
    internalPutChunk("IEND", null, 0);
    try testing.expectEqual(c.k_ra8_err_protocol_error, internalCraftProduce(0));

    internalBeginPng(c.k_t_w, c.k_t_h, 0, 0, 0);
    const zlen = try internalMakeZlib(c.k_t_w, c.k_t_h, 0, &z);
    internalPutChunk("IDAT", &z, zlen);
    for (0..c.k_t_many) |_| {
        internalPutChunk("tEXt", &text, text.len);
    }
    try testing.expectEqual(c.k_ra8_err_protocol_error, internalCraftProduce(0));
}

test "png hostile: grid cap + pixel-path arena exhaustion" {
    var fo: usize = 0;
    var y: u32 = 0;
    while (y < c.k_t_frame_dim) : (y += 1) {
        s_frame[fo] = 0;
        fo += 1;
        var x: u32 = 0;
        while (x < c.k_t_frame_dim) : (x += 1) {
            s_frame[fo] = @truncate(x ^ y);
            fo += 1;
        }
    }
    var zl: c_ulong = s_zbig.len;
    try testing.expectEqual(k_mz_ok, mz_compress(&s_zbig, &zl, &s_frame, @intCast(fo)));
    internalBeginPng(c.k_t_frame_dim, c.k_t_frame_dim, 0, 0, 0);
    internalPutChunk("IDAT", &s_zbig, @intCast(zl));
    internalPutChunk("IEND", null, 0);
    try testing.expectEqual(c.k_ra8_err_invalid_size, internalCraftProduceWith(1, 1, c.k_jof_codec_raw, s_work.len));

    var zz: [c.k_t_zout_cap]u8 = undefined;
    const zzl = try internalMakeZlib(c.k_t_w, c.k_t_h, 0, &zz);
    internalBeginPng(c.k_t_w, c.k_t_h, 0, 0, 0);
    internalPutChunk("IDAT", &zz, zzl);
    internalPutChunk("IEND", null, 0);
    try testing.expectEqual(
        c.k_ra8_err_invalid_size,
        internalCraftProduceWith(c.k_t_tile, c.k_t_tile, c.k_jof_codec_deflate, 340 * 1024),
    );
}

test "png hostile: IHDR height-zero + short-payload arms" {
    internalBeginPng(c.k_t_w, 0, 0, 0, 0);
    try testing.expectEqual(c.k_ra8_err_invalid_size, internalCraftProduce(0));

    const sig = [_]u8{ 0x89, 'P', 'N', 'G', 0x0D, 0x0A, 0x1A, 0x0A };
    c.s_src_len = 0;
    internalPut(&sig);
    const short_ihdr: [c.k_t_ihdr_short_len]u8 = @splat(0);
    internalPutChunk("IHDR", &short_ihdr, short_ihdr.len);
    try testing.expectEqual(c.k_ra8_err_protocol_error, internalCraftProduce(0));
}

test "png hostile: PLTE/tRNS ordering + shape arms" {
    const plte = [_]u8{ 1, 2, 3, 4, 5, 6 };
    const trns = [_]u8{ 9, 9 };

    internalBeginPng(c.k_t_w, c.k_t_h, 3, 0, 0);
    internalPutChunk("PLTE", null, 0);
    try testing.expectEqual(c.k_ra8_err_validation_failed, internalCraftProduce(0));

    internalBeginPng(c.k_t_w, c.k_t_h, 3, 0, 0);
    internalPutChunk("PLTE", &s_big_plte, s_big_plte.len);
    try testing.expectEqual(c.k_ra8_err_validation_failed, internalCraftProduce(0));

    internalBeginPng(c.k_t_w, c.k_t_h, 3, 0, 0);
    internalPutChunk("PLTE", &plte, plte.len);
    internalPutChunk("PLTE", &plte, plte.len);
    try testing.expectEqual(c.k_ra8_err_validation_failed, internalCraftProduce(0));

    internalBeginPng(c.k_t_w, c.k_t_h, 3, 0, 0);
    internalPutChunk("tRNS", &trns, trns.len);
    try testing.expectEqual(c.k_ra8_err_validation_failed, internalCraftProduce(0));

    internalBeginPng(c.k_t_w, c.k_t_h, 3, 0, 0);
    internalPutChunk("PLTE", &plte, plte.len);
    internalPutChunk("tRNS", &trns, trns.len);
    internalPutChunk("tRNS", &trns, trns.len);
    try testing.expectEqual(c.k_ra8_err_validation_failed, internalCraftProduce(0));
}

fn internalPngRawScanlines(w: u32, h: u32) usize {
    var raw: usize = 0;
    var y: u32 = 0;
    while (y < h) : (y += 1) {
        c.s_raw[raw] = 0;
        raw += 1;
        var x: u32 = 0;
        while (x < w) : (x += 1) {
            c.s_raw[raw] = @truncate(x * y);
            raw += 1;
        }
    }
    return raw;
}

fn internalDeflateStoredHeader(out: []u8, len: u16, final: bool) usize {
    var o: usize = 0;
    out[o] = if (final) 1 else 0;
    o += 1;
    out[o] = @truncate(len & c.k_t_byte_mask);
    o += 1;
    out[o] = @truncate(len >> 8);
    o += 1;
    const nlen: u16 = ~len;
    out[o] = @truncate(nlen & c.k_t_byte_mask);
    o += 1;
    out[o] = @truncate(nlen >> 8);
    o += 1;
    return o;
}

fn internalZlibAdlerTrailer(out: []u8, raw: usize) usize {
    const adler = mz_adler32(mz_adler32(0, null, 0), &c.s_raw, @intCast(raw));
    out[0] = @truncate((adler >> c.k_t_be32_hi_shift) & c.k_t_byte_mask);
    out[1] = @truncate((adler >> 16) & c.k_t_byte_mask);
    out[2] = @truncate((adler >> 8) & c.k_t_byte_mask);
    out[3] = @truncate(adler & c.k_t_byte_mask);
    return 4;
}

fn internalMakeZlibStored(w: u32, h: u32, out: []u8) u32 {
    const raw = internalPngRawScanlines(w, h);
    var o: usize = 0;
    out[o] = c.k_t_zlib_cmf;
    o += 1;
    out[o] = 0x01;
    o += 1;

    var left: usize = raw;
    var pos: usize = 0;
    while (left > 0) {
        const blk: usize = if (left > (raw / 2)) (raw / 2) else left;
        o += internalDeflateStoredHeader(out[o..], @intCast(blk), blk == left);
        @memcpy(out[o..][0..blk], c.s_raw[pos..][0..blk]);
        o += blk;
        pos += blk;
        left -= blk;
    }
    o += internalZlibAdlerTrailer(out[o..], raw);
    return @intCast(o);
}

test "png hostile: partial-row + past-window IDAT residue" {
    internalBeginPng(c.k_t_w, c.k_t_h, 0, 0, 0);
    var o: usize = 0;
    var y: u32 = 0;
    while (y < c.k_t_h) : (y += 1) {
        c.s_raw[o] = 0;
        o += 1;
        var x: u32 = 0;
        while (x < c.k_t_w) : (x += 1) {
            c.s_raw[o] = @truncate(x + y);
            o += 1;
        }
    }
    c.s_raw[o] = 0;
    o += 1;
    c.s_raw[o] = 1;
    o += 1;
    c.s_raw[o] = 2;
    o += 1;
    var z: [c.k_t_zout_cap]u8 = undefined;
    var zlen: c_ulong = c.k_t_zout_cap;
    try testing.expectEqual(k_mz_ok, mz_compress(&z, &zlen, &c.s_raw, @intCast(o)));
    internalPutChunk("IDAT", &z, @intCast(zlen));
    internalPutChunk("IEND", null, 0);
    try testing.expectEqual(c.k_ra8_err_validation_failed, internalCraftProduce(0));

    const zl = internalMakeZlibStored(15, 255, &s_zbuf);
    try testing.expectEqual(@as(u32, 4096), zl);
    @memset(s_zbuf[zl..][0..c.k_png_hostile_trailing_len], c.k_png_hostile_fill_trailing);
    internalBeginPng(c.k_t_window_frame_w, c.k_t_window_frame_h, 0, 0, 0);
    internalPutChunk("IDAT", &s_zbuf, zl + c.k_png_hostile_trailing_len);
    internalPutChunk("IEND", null, 0);
    try testing.expectEqual(c.k_ra8_err_validation_failed, internalCraftProduce(0));
}

fn internalTGeomOk(ctx: ?*anyopaque, width: u16, height: u16, channels: u8) callconv(.c) c.ra8_err_t {
    _ = .{ ctx, width, height, channels };
    return c.k_ra8_ok;
}

fn internalTRowsOk(ctx: ?*anyopaque, px: [*c]const u8, width: u16, y0: u16, nrows: u16, channels: u8) callconv(.c) c.ra8_err_t {
    _ = .{ ctx, px, width, y0, nrows, channels };
    return c.k_ra8_ok;
}

fn internalAssertPngSignatureFailures(bump: *c.jof_bump_t, pull: *c.t_pull_t) !void {
    c.s_src_len = 0;
    const half_sig = [_]u8{ 0x89, 'P', 'N', 'G' };
    internalPut(&half_sig);
    pull.* = .{ .pos = 0, .fail_at = 2 };
    try testing.expectEqual(
        c.k_ra8_err_hw_error,
        c.priv_jof_png_rows(internalTPull, pull, bump, 512, 512, internalTGeomOk, internalTRowsOk, null),
    );

    c.s_src_len = 0;
    const bad_sig = [_]u8{ 'N', 'O', 'T', 'A', 'P', 'N', 'G', '!' };
    internalPut(&bad_sig);
    pull.* = .{ .pos = 0, .fail_at = 0 };
    try testing.expectEqual(
        c.k_ra8_err_protocol_error,
        c.priv_jof_png_rows(internalTPull, pull, bump, 512, 512, internalTGeomOk, internalTRowsOk, null),
    );
}

fn internalAssertPngNullGuards(bump: *c.jof_bump_t, pull: *c.t_pull_t) !void {
    try testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.priv_jof_png_rows(null, pull, bump, 512, 512, internalTGeomOk, internalTRowsOk, null),
    );
    try testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.priv_jof_png_rows(internalTPull, pull, null, 512, 512, internalTGeomOk, internalTRowsOk, null),
    );
    try testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.priv_jof_png_rows(internalTPull, pull, bump, 512, 512, null, internalTRowsOk, null),
    );
    try testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.priv_jof_png_rows(internalTPull, pull, bump, 512, 512, internalTGeomOk, null, null),
    );
}

test "png hostile: direct seam (signature + null guards)" {
    var bump = c.jof_bump_t{ .base = &s_arena, .cap = s_arena.len, .off = 0 };
    var pull = std.mem.zeroes(c.t_pull_t);
    try internalAssertPngSignatureFailures(&bump, &pull);
    try internalAssertPngNullGuards(&bump, &pull);
}
