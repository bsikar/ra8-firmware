//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Host tests for WebP normalize-on-import: WebP -> JOF through the producer,
//! byte-consistent tiles, cross-format convergence, and fail-closed handling.

const std = @import("std");
const testing = std.testing;
const jof = @import("fw_jof");
const jt = jof.types;
const ja = jof.c_abi;

const k_mz_ok: c_int = 0;
const k_mz_crc32_init: c_ulong = 0;

extern fn fw_deflate_crc32(crc: c_ulong, ptr: [*]const u8, buf_len: usize) callconv(.c) c_ulong;
extern fn fw_deflate_compress(pDest: [*]u8, pDest_len: *c_ulong, pSource: [*]const u8, source_len: c_ulong) callconv(.c) c_int;

const k_png_chunk_overhead: usize = 12;
const k_png_shift24: u5 = 24;
const k_png_byte_mask: u32 = 0xFF;
const k_png_ihdr_len: usize = 13;

const k_png_ihdr_off_width_lo: usize = 3;
const k_png_ihdr_off_height_lo: usize = 7;
const k_png_ihdr_off_bitdepth: usize = 8;
const k_png_ihdr_off_colortype: usize = 9;

const s_webp_lossless = [_]u8{
    0x52, 0x49, 0x46, 0x46, 0x2C, 0x00, 0x00, 0x00, 0x57, 0x45, 0x42, 0x50, 0x56,
    0x50, 0x38, 0x4C, 0x1F, 0x00, 0x00, 0x00, 0x2F, 0x07, 0xC0, 0x01, 0x00, 0xCD,
    0x65, 0x44, 0xFF, 0x63, 0x17, 0x85, 0x28, 0x78, 0xFF, 0x03, 0x42, 0x02, 0xC2,
    0x14, 0xFF, 0x77, 0x6A, 0x0E, 0x0C, 0x48, 0xC4, 0x04, 0x80, 0xAD, 0x0D, 0x00,
};

const k_t_dim: u16 = 8;
const k_t_bpp: u8 = 4;
const k_t_tile: u16 = 4;
const k_t_grid: u32 = 4;
const k_t_alpha: u8 = 255;
const k_t_src_cap: usize = 4 * 1024;
const k_t_store_cap: usize = 64 * 1024;
const k_t_work_cap: usize = 1024 * 1024;
const k_t_webp_cap: usize = 4 * 1024 * 1024;
const k_t_cell_cap: usize = 64 * 1024;
const k_t_webp_cap_srcfill: usize = 56;
const k_t_webp_cap_noframe: usize = 64;

var s_work: [k_t_work_cap]u8 align(16) = @splat(0);
var s_webp_work: [k_t_webp_cap]u8 align(16) = @splat(0);
var s_store_a: [k_t_store_cap]u8 = @splat(0);
var s_store_b: [k_t_store_cap]u8 = @splat(0);
var s_cell: [k_t_cell_cap]u8 = @splat(0);
var s_scratch: [k_t_cell_cap]u8 = @splat(0);
var s_png: [k_t_src_cap]u8 = @splat(0);
var s_png_len: usize = 0;
var s_raw: [@as(usize, k_t_dim) * ((@as(usize, k_t_dim) * k_t_bpp) + 1)]u8 = @splat(0);
var s_zbuf: [k_t_src_cap]u8 = @splat(0);

const TMemPull = struct {
    d: [*]const u8,
    n: usize,
    pos: usize,
};

var s_pull: TMemPull = .{ .d = &s_webp_lossless, .n = 0, .pos = 0 };

fn internalTMemPull(ctx: ?*anyopaque, buf: ?[*]u8, cap: usize, got: ?*usize) callconv(.c) jt.ra8_err_t {
    const p: *TMemPull = @ptrCast(@alignCast(ctx.?));
    const left: usize = p.n - p.pos;
    const take: usize = @min(cap, left);
    if (take > 0) {
        @memcpy(buf.?[0..take], p.d[p.pos..][0..take]);
    }
    p.pos += take;
    got.?.* = take;
    return jt.k_ra8_ok;
}

fn internalTPix(x: u32, y: u32, ch: u32) u8 {
    if (ch == 0) return @truncate((x * 32) & k_png_byte_mask);
    if (ch == 1) return @truncate((y * 32) & k_png_byte_mask);
    if (ch == 2) return @truncate(((x + y) * 16) & k_png_byte_mask);
    return k_t_alpha;
}

fn internalProduceWebp(
    src: [*]const u8,
    src_len: usize,
    webp_work: ?[*]u8,
    webp_cap: usize,
    store: *jt.jof_memstore_t,
    info: *jt.jof_info_t,
) jt.ra8_err_t {
    s_pull = .{ .d = src, .n = src_len, .pos = 0 };
    store.* = .{ .buf = store.buf, .cap = store.cap, .len = 0 };
    const cfg = jt.jof_produce_cfg_t{
        .pull = internalTMemPull,
        .pull_ctx = &s_pull,
        .sink = ja.jof_memstore_sink,
        .sink_ctx = store,
        .tile_w = k_t_tile,
        .tile_h = k_t_tile,
        .codec = jt.k_jof_codec_deflate,
        .max_width = k_t_dim,
        .max_height = k_t_dim,
        .work = &s_work,
        .work_cap = s_work.len,
        .webp_work = webp_work,
        .webp_work_cap = webp_cap,
    };
    return ja.jof_produce(&cfg, info);
}

fn internalPngPutBe32(p: []u8, v: u32) void {
    p[0] = @truncate((v >> k_png_shift24) & k_png_byte_mask);
    p[1] = @truncate((v >> 16) & k_png_byte_mask);
    p[2] = @truncate((v >> 8) & k_png_byte_mask);
    p[3] = @truncate(v & k_png_byte_mask);
}

fn internalPngAppendChunk(chunk_type: *const [4]u8, data: ?[*]const u8, len: u32) void {
    const p = s_png[s_png_len..];
    internalPngPutBe32(p[0..4], len);
    @memcpy(p[4..8], chunk_type);
    if (len > 0) {
        @memcpy(p[8..][0..len], data.?[0..len]);
    }
    const crc: u32 = @truncate(fw_deflate_crc32(k_mz_crc32_init, @ptrCast(&p[4]), 4 + @as(usize, len)));
    internalPngPutBe32(p[8 + len ..][0..4], crc);
    s_png_len += k_png_chunk_overhead + len;
}

fn internalBuildRawScanlines() usize {
    var o: usize = 0;
    var y: u32 = 0;
    while (y < k_t_dim) : (y += 1) {
        s_raw[o] = 0;
        o += 1;
        var x: u32 = 0;
        while (x < k_t_dim) : (x += 1) {
            var ch: u32 = 0;
            while (ch < k_t_bpp) : (ch += 1) {
                s_raw[o] = internalTPix(x, y, ch);
                o += 1;
            }
        }
    }
    return o;
}

fn internalBuildRgbaPng() !void {
    const sig = [_]u8{ 0x89, 'P', 'N', 'G', 0x0D, 0x0A, 0x1A, 0x0A };
    const raw_len = internalBuildRawScanlines();

    var ihdr: [k_png_ihdr_len]u8 = @splat(0);
    ihdr[k_png_ihdr_off_width_lo] = @intCast(k_t_dim);
    ihdr[k_png_ihdr_off_height_lo] = @intCast(k_t_dim);
    ihdr[k_png_ihdr_off_bitdepth] = 8;
    ihdr[k_png_ihdr_off_colortype] = 6;

    @memcpy(s_png[0..sig.len], &sig);
    s_png_len = sig.len;
    internalPngAppendChunk("IHDR", &ihdr, ihdr.len);

    var zlen: c_ulong = s_zbuf.len;
    try testing.expectEqual(k_mz_ok, fw_deflate_compress(&s_zbuf, &zlen, &s_raw, @intCast(raw_len)));
    internalPngAppendChunk("IDAT", &s_zbuf, @intCast(zlen));
    internalPngAppendChunk("IEND", null, 0);
}

fn internalAssertGoldenTile(info: *const jt.jof_info_t, x0: u32, y0: u32, w: u16, h: u16) !void {
    var r: u32 = 0;
    while (r < h) : (r += 1) {
        var col: u32 = 0;
        while (col < w) : (col += 1) {
            var ch: u32 = 0;
            while (ch < info.bpp) : (ch += 1) {
                const got = s_cell[(((r * w) + col) * info.bpp) + ch];
                try testing.expectEqual(internalTPix(x0 + col, y0 + r, ch), got);
            }
        }
    }
}

fn internalCheckGoldenTiles(store: *jt.jof_memstore_t, info: *const jt.jof_info_t) !void {
    var ty: u16 = 0;
    while (ty < info.tile_rows) : (ty += 1) {
        var tx: u16 = 0;
        while (tx < info.tile_cols) : (tx += 1) {
            var w: u16 = 0;
            var h: u16 = 0;
            try testing.expectEqual(
                jt.k_ra8_ok,
                ja.jof_read_tile(
                    ja.jof_memstore_pread,
                    store,
                    info,
                    tx,
                    ty,
                    &s_scratch,
                    s_scratch.len,
                    &s_cell,
                    s_cell.len,
                    &w,
                    &h,
                ),
            );
            const x0: u32 = @as(u32, tx) * info.tile_w;
            const y0: u32 = @as(u32, ty) * info.tile_h;
            try internalAssertGoldenTile(info, x0, y0, w, h);
        }
    }
}

fn internalTaInfoEqual(lhs: *const jt.jof_info_t, rhs: *const jt.jof_info_t) bool {
    return lhs.width == rhs.width and
        lhs.height == rhs.height and
        lhs.tile_w == rhs.tile_w and
        lhs.tile_h == rhs.tile_h and
        lhs.tile_cols == rhs.tile_cols and
        lhs.tile_rows == rhs.tile_rows and
        lhs.bpp == rhs.bpp and
        lhs.codec == rhs.codec and
        lhs.tile_count == rhs.tile_count and
        lhs.index_off == rhs.index_off and
        lhs.total_size == rhs.total_size;
}

test "produce webp: lossless -> JOF golden pixels + sized arena" {
    const need = ja.jof_webp_work_bytes(k_t_dim, k_t_dim, s_webp_lossless.len);
    try testing.expect(need > 0);
    try testing.expect(need <= s_webp_work.len);

    var store = jt.jof_memstore_t{ .buf = &s_store_a, .cap = s_store_a.len, .len = 0 };
    var info = std.mem.zeroes(jt.jof_info_t);
    try testing.expectEqual(
        jt.k_ra8_ok,
        internalProduceWebp(&s_webp_lossless, s_webp_lossless.len, &s_webp_work, need, &store, &info),
    );
    try testing.expectEqual(k_t_bpp, info.bpp);
    try testing.expectEqual(k_t_dim, info.width);
    try testing.expectEqual(k_t_dim, info.height);
    try testing.expectEqual(k_t_grid, info.tile_count);

    var reparsed = std.mem.zeroes(jt.jof_info_t);
    try testing.expectEqual(jt.k_ra8_ok, ja.jof_parse(ja.jof_memstore_pread, &store, @intCast(store.len), &reparsed));
    try testing.expect(internalTaInfoEqual(&info, &reparsed));
    try internalCheckGoldenTiles(&store, &info);
}

test "produce webp: lossless WebP atlas == RGBA PNG atlas (byte-identical)" {
    var sa = jt.jof_memstore_t{ .buf = &s_store_a, .cap = s_store_a.len, .len = 0 };
    var ia = std.mem.zeroes(jt.jof_info_t);
    try testing.expectEqual(
        jt.k_ra8_ok,
        internalProduceWebp(&s_webp_lossless, s_webp_lossless.len, &s_webp_work, s_webp_work.len, &sa, &ia),
    );

    try internalBuildRgbaPng();
    s_pull = .{ .d = &s_png, .n = s_png_len, .pos = 0 };
    var sb = jt.jof_memstore_t{ .buf = &s_store_b, .cap = s_store_b.len, .len = 0 };
    const cfg = jt.jof_produce_cfg_t{
        .pull = internalTMemPull,
        .pull_ctx = &s_pull,
        .sink = ja.jof_memstore_sink,
        .sink_ctx = &sb,
        .tile_w = k_t_tile,
        .tile_h = k_t_tile,
        .codec = jt.k_jof_codec_deflate,
        .max_width = k_t_dim,
        .max_height = k_t_dim,
        .work = &s_work,
        .work_cap = s_work.len,
    };
    var ib = std.mem.zeroes(jt.jof_info_t);
    try testing.expectEqual(jt.k_ra8_ok, ja.jof_produce(&cfg, &ib));

    try testing.expect(internalTaInfoEqual(&ia, &ib));
    try testing.expectEqual(sa.len, sb.len);
    try testing.expect(sa.len > 0);
    try testing.expectEqualSlices(u8, s_store_a[0..sa.len], s_store_b[0..sb.len]);
}

test "produce webp: lossy VP8 -> valid JOF1" {
    const s_webp_lossy = [_]u8{
        0x52, 0x49, 0x46, 0x46, 0x4C, 0x00, 0x00, 0x00, 0x57, 0x45, 0x42, 0x50, 0x56, 0x50,
        0x38, 0x20, 0x40, 0x00, 0x00, 0x00, 0xD0, 0x01, 0x00, 0x9D, 0x01, 0x2A, 0x08, 0x00,
        0x08, 0x00, 0x01, 0x40, 0x26, 0x25, 0xA8, 0x02, 0x74, 0x01, 0x0F, 0x0C, 0x06, 0xC5,
        0xE0, 0x00, 0xFE, 0xFC, 0xD2, 0xFE, 0x92, 0x7B, 0xB2, 0xF7, 0x72, 0xC7, 0x79, 0xA0,
        0xF3, 0x66, 0x26, 0x95, 0xF3, 0x4F, 0xFF, 0xF5, 0x1F, 0xCD, 0x05, 0xC9, 0x25, 0xFE,
        0xFF, 0x9F, 0xB4, 0x46, 0x43, 0xFF, 0x80, 0xFF, 0xA2, 0x97, 0x0C, 0x00, 0x00, 0x00,
    };
    var store = jt.jof_memstore_t{ .buf = &s_store_a, .cap = s_store_a.len, .len = 0 };
    var info = std.mem.zeroes(jt.jof_info_t);
    try testing.expectEqual(
        jt.k_ra8_ok,
        internalProduceWebp(&s_webp_lossy, s_webp_lossy.len, &s_webp_work, s_webp_work.len, &store, &info),
    );
    try testing.expectEqual(k_t_bpp, info.bpp);
    try testing.expectEqual(k_t_dim, info.width);
    try testing.expectEqual(k_t_dim, info.height);
    var reparsed = std.mem.zeroes(jt.jof_info_t);
    try testing.expectEqual(jt.k_ra8_ok, ja.jof_parse(ja.jof_memstore_pread, &store, @intCast(store.len), &reparsed));

    var w: u16 = 0;
    var h: u16 = 0;
    try testing.expectEqual(
        jt.k_ra8_ok,
        ja.jof_read_tile(
            ja.jof_memstore_pread,
            &store,
            &info,
            0,
            0,
            &s_scratch,
            s_scratch.len,
            &s_cell,
            s_cell.len,
            &w,
            &h,
        ),
    );
    try testing.expectEqual(k_t_tile, w);
    try testing.expectEqual(k_t_tile, h);
}

test "produce webp: hostile / unsupported WebP fail closed" {
    const s_webp_wide = [_]u8{
        0x52, 0x49, 0x46, 0x46, 0x18, 0x00, 0x00, 0x00, 0x57, 0x45, 0x42, 0x50, 0x56, 0x50, 0x38, 0x4C,
        0x0C, 0x00, 0x00, 0x00, 0x2F, 0x07, 0x60, 0x00, 0x00, 0x28, 0x45, 0x15, 0xEA, 0xD1, 0xFF, 0x00,
    };
    var store = jt.jof_memstore_t{ .buf = &s_store_a, .cap = s_store_a.len, .len = 0 };
    var info = std.mem.zeroes(jt.jof_info_t);

    try testing.expectEqual(
        jt.k_ra8_err_not_supported,
        internalProduceWebp(&s_webp_lossless, s_webp_lossless.len, null, 0, &store, &info),
    );

    const riff_junk = [_]u8{ 'R', 'I', 'F', 'F', 0x08, 0, 0, 0, 'X', 'Y', 'Z', 'W', 0, 0, 0, 0 };
    try testing.expectEqual(
        jt.k_ra8_err_not_supported,
        internalProduceWebp(&riff_junk, riff_junk.len, &s_webp_work, s_webp_work.len, &store, &info),
    );

    try testing.expectEqual(
        jt.k_ra8_err_not_supported,
        internalProduceWebp(&s_webp_wide, s_webp_wide.len, &s_webp_work, s_webp_work.len, &store, &info),
    );

    try testing.expect(
        internalProduceWebp(&s_webp_lossless, s_webp_lossless.len / 2, &s_webp_work, s_webp_work.len, &store, &info) != jt.k_ra8_ok,
    );

    try testing.expectEqual(
        jt.k_ra8_err_invalid_size,
        internalProduceWebp(&s_webp_lossless, s_webp_lossless.len, &s_webp_work, k_t_webp_cap_srcfill, &store, &info),
    );

    try testing.expectEqual(
        jt.k_ra8_err_invalid_size,
        internalProduceWebp(&s_webp_lossless, s_webp_lossless.len, &s_webp_work, k_t_webp_cap_noframe, &store, &info),
    );
}

test "produce webp: work-arena calculator bounds" {
    try testing.expect(ja.jof_webp_work_bytes(512, 512, 4096) > 0);
    try testing.expectEqual(@as(u32, 0), ja.jof_webp_work_bytes(0, 512, 4096));
    try testing.expectEqual(@as(u32, 0), ja.jof_webp_work_bytes(9000, 512, 4096));
    try testing.expectEqual(@as(u32, 0), ja.jof_webp_work_bytes(512, 0, 4096));
    try testing.expectEqual(@as(u32, 0), ja.jof_webp_work_bytes(512, 9000, 4096));
    try testing.expectEqual(@as(u32, 0), ja.jof_webp_work_bytes(512, 512, 0));
    try testing.expect(ja.jof_webp_work_bytes(1024, 512, 4096) > ja.jof_webp_work_bytes(512, 512, 4096));
}
