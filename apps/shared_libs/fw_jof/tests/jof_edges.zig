//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Partial-edge-tile round-trip and tile-distinctness guards for JOF.

const std = @import("std");
const testing = std.testing;
const jof = @import("fw_jof");
const jt = jof.types;
const ja = jof.c_abi;

const k_mz_ok: i32 = 0;
const k_mz_crc32_init: c_ulong = 0;

extern fn fw_deflate_crc32(crc: c_ulong, ptr: [*]const u8, buf_len: usize) callconv(.c) c_ulong;
extern fn fw_deflate_compress(pDest: [*]u8, pDest_len: *c_ulong, pSource: [*]const u8, source_len: c_ulong) callconv(.c) c_int;

const k_te_w: u32 = 90;
const k_te_h: u32 = 70;
const k_te_tile: u16 = 32;
const k_te_cols: u16 = 3;
const k_te_rows: u16 = 3;
const k_te_tiles: u32 = 9;
const k_te_edge_col: u16 = 2;
const k_te_edge_row: u16 = 2;
const k_te_src_cap: usize = 256 * 1024;
const k_te_store_cap: usize = 512 * 1024;
const k_te_work_cap: usize = 900 * 1024;
const k_te_cell_cap: usize = 64 * 1024;
const k_te_scr_cap: usize = 96 * 1024;
const k_te_mul_x: u32 = 7;
const k_te_mul_y: u32 = 29;
const k_te_png_hdr: usize = 13;
const k_te_bitdepth: u8 = 8;
const k_te_ct_gray: u8 = 0;
const k_te_chunk_ovh: usize = 12;
const k_te_byte_mask: u32 = 0xFF;
const k_te_sh8: u5 = 8;
const k_te_sh16: u5 = 16;
const k_te_sh24: u5 = 24;

const k_te_ihdr_off_width: usize = 0;
const k_te_ihdr_off_height: usize = 4;
const k_te_ihdr_off_bitdepth: usize = 8;
const k_te_ihdr_off_colortype: usize = 9;

const TPullCtx = struct {
    d: [*]const u8,
    n: usize,
    pos: usize,
};

var s_src: [k_te_src_cap]u8 = @splat(0);
var s_src_len: usize = 0;
var s_store: jt.jof_memstore_t = std.mem.zeroes(jt.jof_memstore_t);
var s_cell: [k_te_cell_cap]u8 = @splat(0);
var s_raw: [k_te_h * (k_te_w + 1)]u8 = @splat(0);
var s_zbuf: [k_te_src_cap / 2]u8 = @splat(0);
var s_work: [k_te_work_cap]u8 align(16) = @splat(0);
var s_store_buf: [k_te_store_cap]u8 = @splat(0);
var s_scratch: [k_te_scr_cap]u8 = @splat(0);
var s_pull: TPullCtx = .{ .d = &s_src, .n = 0, .pos = 0 };

fn internalTPix(x: u32, y: u32) u8 {
    return @truncate((x * k_te_mul_x) + (y * k_te_mul_y));
}

fn internalTPutBe32(p: []u8, v: u32) void {
    p[0] = @truncate((v >> k_te_sh24) & k_te_byte_mask);
    p[1] = @truncate((v >> k_te_sh16) & k_te_byte_mask);
    p[2] = @truncate((v >> k_te_sh8) & k_te_byte_mask);
    p[3] = @truncate(v & k_te_byte_mask);
}

fn internalTPngChunk(chunk_type: *const [4]u8, data: ?[*]const u8, len: u32) void {
    const p = s_src[s_src_len..];
    internalTPutBe32(p[0..4], len);
    @memcpy(p[4..8], chunk_type);
    if (len > 0) {
        @memcpy(p[8..][0..len], data.?[0..len]);
    }
    const crc: u32 = @truncate(fw_deflate_crc32(k_mz_crc32_init, @ptrCast(&p[4]), @as(usize, len) + 4));
    internalTPutBe32(p[8 + len ..][0..4], crc);
    s_src_len += k_te_chunk_ovh + len;
}

fn internalTBuildPng() !void {
    var o: usize = 0;
    var y: u32 = 0;
    while (y < k_te_h) : (y += 1) {
        s_raw[o] = 0;
        o += 1;
        var x: u32 = 0;
        while (x < k_te_w) : (x += 1) {
            s_raw[o] = internalTPix(x, y);
            o += 1;
        }
    }
    var zlen: c_ulong = s_zbuf.len;
    try testing.expectEqual(k_mz_ok, fw_deflate_compress(&s_zbuf, &zlen, &s_raw, @intCast(o)));

    const sig = [_]u8{ 0x89, 'P', 'N', 'G', 0x0D, 0x0A, 0x1A, 0x0A };
    s_src_len = sig.len;
    @memcpy(s_src[0..sig.len], &sig);

    var ihdr: [k_te_png_hdr]u8 = @splat(0);
    internalTPutBe32(ihdr[k_te_ihdr_off_width..][0..4], k_te_w);
    internalTPutBe32(ihdr[k_te_ihdr_off_height..][0..4], k_te_h);
    ihdr[k_te_ihdr_off_bitdepth] = k_te_bitdepth;
    ihdr[k_te_ihdr_off_colortype] = k_te_ct_gray;
    internalTPngChunk("IHDR", &ihdr, k_te_png_hdr);
    internalTPngChunk("IDAT", &s_zbuf, @intCast(zlen));
    internalTPngChunk("IEND", null, 0);
}

fn internalTPull(ctx: ?*anyopaque, buf: ?[*]u8, cap: usize, got: ?*usize) callconv(.c) jt.ra8_err_t {
    const p: *TPullCtx = @ptrCast(@alignCast(ctx.?));
    const left: usize = p.n - p.pos;
    const take: usize = @min(cap, left);
    if (take > 0) {
        @memcpy(buf.?[0..take], p.d[p.pos..][0..take]);
    }
    p.pos += take;
    got.?.* = take;
    return jt.k_ra8_ok;
}

fn internalTProduce(info: *jt.jof_info_t) jt.ra8_err_t {
    s_pull = .{ .d = &s_src, .n = s_src_len, .pos = 0 };
    s_store = .{ .buf = &s_store_buf, .cap = s_store_buf.len, .len = 0 };
    const cfg = jt.jof_produce_cfg_t{
        .pull = internalTPull,
        .pull_ctx = &s_pull,
        .sink = ja.jof_memstore_sink,
        .sink_ctx = &s_store,
        .tile_w = k_te_tile,
        .tile_h = k_te_tile,
        .codec = jt.k_jof_codec_deflate,
        .max_width = @intCast(k_te_w),
        .max_height = @intCast(k_te_h),
        .work = &s_work,
        .work_cap = s_work.len,
    };
    return ja.jof_produce(&cfg, info);
}

fn internalTWantW(tx: u16) u16 {
    return if (tx == k_te_edge_col) @intCast(k_te_w - (@as(u32, k_te_edge_col) * k_te_tile)) else k_te_tile;
}

fn internalTWantH(ty: u16) u16 {
    return if (ty == k_te_edge_row) @intCast(k_te_h - (@as(u32, k_te_edge_row) * k_te_tile)) else k_te_tile;
}

fn internalTRead(info: *const jt.jof_info_t, tx: u16, ty: u16, out_w: *u16, out_h: *u16) !void {
    try testing.expectEqual(
        jt.k_ra8_ok,
        ja.jof_read_tile(
            ja.jof_memstore_pread,
            &s_store,
            info,
            tx,
            ty,
            &s_scratch,
            s_scratch.len,
            &s_cell,
            s_cell.len,
            out_w,
            out_h,
        ),
    );
}

fn internalTAssertTilePixels(tx: u16, ty: u16, tw: u16, th: u16) !void {
    var r: u16 = 0;
    while (r < th) : (r += 1) {
        var col: u16 = 0;
        while (col < tw) : (col += 1) {
            const cx: u32 = (@as(u32, tx) * k_te_tile) + col;
            const cy: u32 = (@as(u32, ty) * k_te_tile) + r;
            try testing.expectEqual(internalTPix(cx, cy), s_cell[(@as(usize, r) * tw) + col]);
        }
    }
}

test "jof_edges: clamped extents in both axes" {
    try internalTBuildPng();
    var info = std.mem.zeroes(jt.jof_info_t);
    try testing.expectEqual(jt.k_ra8_ok, internalTProduce(&info));
    try testing.expectEqual(k_te_cols, info.tile_cols);
    try testing.expectEqual(k_te_rows, info.tile_rows);
    try testing.expectEqual(k_te_tiles, info.tile_count);

    var ty: u16 = 0;
    while (ty < info.tile_rows) : (ty += 1) {
        var tx: u16 = 0;
        while (tx < info.tile_cols) : (tx += 1) {
            var tw: u16 = 0;
            var th: u16 = 0;
            try testing.expectEqual(jt.k_ra8_ok, ja.jof_tile_dims(&info, tx, ty, &tw, &th));
            try testing.expectEqual(internalTWantW(tx), tw);
            try testing.expectEqual(internalTWantH(ty), th);
            var gw: u16 = 0;
            var gh: u16 = 0;
            try internalTRead(&info, tx, ty, &gw, &gh);
            try testing.expectEqual(internalTWantW(tx), gw);
            try testing.expectEqual(internalTWantH(ty), gh);
        }
    }
}

test "jof_edges: round-trip pixels at true canvas positions" {
    try internalTBuildPng();
    var info = std.mem.zeroes(jt.jof_info_t);
    try testing.expectEqual(jt.k_ra8_ok, internalTProduce(&info));

    var ty: u16 = 0;
    while (ty < info.tile_rows) : (ty += 1) {
        var tx: u16 = 0;
        while (tx < info.tile_cols) : (tx += 1) {
            var tw: u16 = 0;
            var th: u16 = 0;
            try internalTRead(&info, tx, ty, &tw, &th);
            try internalTAssertTilePixels(tx, ty, tw, th);
        }
    }
}

test "jof_edges: distinct tiles hold distinct payloads" {
    var tile_px: [k_te_tiles][@as(usize, k_te_tile) * k_te_tile]u8 = @splat(@splat(0));
    var tile_len: [k_te_tiles]u32 = @splat(0);

    try internalTBuildPng();
    var info = std.mem.zeroes(jt.jof_info_t);
    try testing.expectEqual(jt.k_ra8_ok, internalTProduce(&info));

    var n: u32 = 0;
    while (n < info.tile_count) : (n += 1) {
        var tw: u16 = 0;
        var th: u16 = 0;
        try internalTRead(
            &info,
            @intCast(n % info.tile_cols),
            @intCast(n / info.tile_cols),
            &tw,
            &th,
        );
        tile_len[n] = @as(u32, tw) * @as(u32, th) * info.bpp;
        @memcpy(tile_px[n][0..tile_len[n]], s_cell[0..tile_len[n]]);
        var m: u32 = 0;
        while (m < n) : (m += 1) {
            const same_len = tile_len[m] == tile_len[n];
            const same_px = same_len and std.mem.eql(u8, tile_px[m][0..tile_len[m]], tile_px[n][0..tile_len[n]]);
            try testing.expect(!same_px);
        }
    }
}
