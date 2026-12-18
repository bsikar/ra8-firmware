//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Host tests for the import-time transcode producer: JPEG/PNG -> JOF,
//! byte parity, and the bounded-RAM high-water proof.

const std = @import("std");
const testing = std.testing;
const jof = @import("fw_jof");
const jt = jof.types;
const ja = jof.c_abi;
const fw_imgdec = @import("fw_imgdec");
const fw_jpeg = @import("fw_jpeg");
const k_ra8_jpeg_sw_quality_high: u8 = 90;
extern fn stbi_load_from_memory(buffer: [*]const u8, len: c_int, x: *c_int, y: *c_int, channels_in_file: *c_int, desired_channels: c_int) callconv(.c) ?[*]u8;
extern fn stbi_image_free(retval_from_stbi_load: ?*anyopaque) callconv(.c) void;

const k_mz_ok: c_int = 0;
const k_mz_crc32_init: c_ulong = 0;

extern fn mz_crc32(crc: c_ulong, ptr: [*]const u8, buf_len: usize) callconv(.c) c_ulong;
extern fn mz_compress(pDest: [*]u8, pDest_len: *c_ulong, pSource: [*]const u8, source_len: c_ulong) callconv(.c) c_int;

const k_t_be32_hi_shift: u5 = 24;
const k_t_byte_mask: u32 = 0xFF;
const k_t_png_ihdr_len: usize = 13;
const k_t_chunk_crc_b1: usize = 9;
const k_t_chunk_crc_b2: usize = 10;
const k_t_chunk_crc_b3: usize = 11;
const k_t_chunk_overhead: usize = 12;
const k_t_ihdr_off_h_b1: usize = 5;
const k_t_ihdr_off_h_b3: usize = 7;
const k_t_ihdr_off_ct: usize = 9;

const k_t_pix_ch_stride: u32 = 29;
const k_t_plte_entries: u8 = 5;
const k_t_plte_bytes: usize = 15;
const k_t_plte_r_base: u8 = 10;
const k_t_plte_r_step: u8 = 40;
const k_t_plte_g_base: u8 = 20;
const k_t_plte_g_step: u8 = 30;
const k_t_plte_b_base: u8 = 30;
const k_t_plte_b_step: u8 = 20;
const k_t_alpha_opaque: u8 = 255;

const k_t_probe_row_step: u32 = 37;
const k_t_probe_col_step: u32 = 41;
const k_t_ct_jpeg_ref: u8 = 0xFF;
const k_t_kib: usize = 1024;

const k_t_png_w: u32 = 90;
const k_t_png_h: u32 = 70;
const k_t_jpg_w: u32 = 96;
const k_t_jpg_h: u32 = 64;
const k_t_tile: u16 = 32;
const k_t_big_w: u32 = 2048;
const k_t_big_h: u32 = 8192;
const k_t_big_tile: u16 = 128;
const k_t_src_cap: usize = 12 * 1024 * 1024;
const k_t_store_cap: usize = 12 * 1024 * 1024;
const k_t_work_small: usize = 900 * 1024;
const k_t_cell_cap: usize = 256 * 1024;
const k_t_scratch_cap: usize = 300 * 1024;
const k_t_stb_px_cap: usize = 512 * 1024;
const k_t_ram_budget: u64 = 10 * 1024 * 1024;

const TPull = struct {
    d: [*]const u8,
    n: usize,
    pos: usize,
    chunk: usize,
};

var s_src: [k_t_src_cap]u8 = @splat(0);
var s_src_len: usize = 0;
var s_raw: [(k_t_big_w * k_t_big_h) + k_t_big_h]u8 = @splat(0);
var s_zbuf: [k_t_src_cap / 2]u8 = @splat(0);
var s_work: [8 * k_t_kib * k_t_kib]u8 align(16) = @splat(0);
var s_store_buf: [k_t_store_cap]u8 = @splat(0);
var s_store: jt.jof_memstore_t = std.mem.zeroes(jt.jof_memstore_t);
var s_cell: [k_t_cell_cap]u8 = @splat(0);
var s_scratch: [k_t_scratch_cap]u8 = @splat(0);
var s_ref: [k_t_jpg_w * k_t_jpg_h * 3]u8 = @splat(0);
var s_stb_arena: [k_t_stb_px_cap]u8 = @splat(0);
var s_rgb: [k_t_jpg_w * k_t_jpg_h * 3]u8 = @splat(0);
var s_pull: TPull = .{ .d = &s_src, .n = 0, .pos = 0, .chunk = 0 };

fn internalTPull(ctx: ?*anyopaque, buf: [*c]u8, cap: usize, got: [*c]usize) callconv(.c) jt.ra8_err_t {
    const p: *TPull = @ptrCast(@alignCast(ctx.?));
    const left: usize = p.n - p.pos;
    var take: usize = @min(cap, left);
    if (p.chunk != 0 and take > p.chunk) {
        take = p.chunk;
    }
    if (take > 0) {
        @memcpy(buf[0..take], p.d[p.pos..][0..take]);
    }
    p.pos += take;
    got.* = take;
    return jt.k_ra8_ok;
}

fn internalPix(x: u32, y: u32, ch: u32) u8 {
    return @truncate((x ^ y) + (ch * k_t_pix_ch_stride) + ((x + y) >> 2));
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
    const crc: u32 = @truncate(mz_crc32(k_mz_crc32_init, @ptrCast(&p[4]), @as(usize, len) + 4));
    p[8 + len] = @truncate(crc >> k_t_be32_hi_shift);
    p[k_t_chunk_crc_b1 + len] = @truncate((crc >> 16) & k_t_byte_mask);
    p[k_t_chunk_crc_b2 + len] = @truncate((crc >> 8) & k_t_byte_mask);
    p[k_t_chunk_crc_b3 + len] = @truncate(crc & k_t_byte_mask);
    s_src_len += k_t_chunk_overhead + len;
}

fn internalTPaeth(a: u8, b: u8, cc: u8) u8 {
    const p: i32 = @as(i32, a) + @as(i32, b) - @as(i32, cc);
    const pa: i32 = if (p > a) p - a else a - p;
    const pb: i32 = if (p > b) p - b else b - p;
    const pc: i32 = if (p > cc) p - cc else cc - p;
    if (pa <= pb and pa <= pc) return a;
    if (pb <= pc) return b;
    return cc;
}

fn internalPngSample(x: u32, y: u32, ch: u32, palette: bool) u8 {
    return if (palette) @truncate((x + y) % k_t_plte_entries) else internalPix(x, y, ch);
}

fn internalPngPredictor(row: []const u8, k: u32, y: u32, ch: u32, f: u8, palette: bool) u8 {
    const px_x: u32 = k / ch;
    const px_c: u32 = k % ch;
    const left: u8 = if (k >= ch) row[k - ch] else 0;
    const up: u8 = if (y > 0) internalPngSample(px_x, y - 1, px_c, palette) else 0;
    const ul: u8 = if (y > 0 and k >= ch) internalPngSample(px_x - 1, y - 1, px_c, palette) else 0;
    if (f == 1) return left;
    if (f == 2) return up;
    if (f == 3) return @intCast((@as(u32, left) + @as(u32, up)) / 2);
    return internalTPaeth(left, up, ul);
}

fn internalPngFilterRow(row: []u8, rowb: u32, y: u32, ch: u32, f: u8, palette: bool) void {
    if (f == 0) return;
    var i: u32 = rowb;
    while (i > 0) : (i -= 1) {
        const k = i - 1;
        const cur = row[k];
        const pred = internalPngPredictor(row, k, y, ch, f, palette);
        row[k] = cur -% pred;
    }
}

fn internalPngFillRaw(w: u32, h: u32, ch: u32, palette: bool, use_filters: bool) usize {
    const rowb: u32 = w * ch;
    var o: usize = 0;
    var y: u32 = 0;
    while (y < h) : (y += 1) {
        const f: u8 = if (use_filters) @intCast(y % 5) else 0;
        s_raw[o] = f;
        const row = s_raw[o + 1 ..][0..rowb];
        var x: u32 = 0;
        while (x < w) : (x += 1) {
            var cc: u32 = 0;
            while (cc < ch) : (cc += 1) {
                row[(x * ch) + cc] = internalPngSample(x, y, cc, palette);
            }
        }
        internalPngFilterRow(row, rowb, y, ch, f, palette);
        o += 1 + rowb;
    }
    return o;
}

fn internalPngAppendPalette(with_trns: bool) void {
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

fn internalPngBuild(w: u32, h: u32, color_type: u8, with_trns: bool, use_filters: bool) !void {
    const sig = [_]u8{ 0x89, 'P', 'N', 'G', 0x0D, 0x0A, 0x1A, 0x0A };
    const ch_map = [_]u32{ 1, 0, 3, 1, 2, 0, 4 };
    const ch = ch_map[color_type];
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
    ihdr[8] = 8;
    ihdr[k_t_ihdr_off_ct] = color_type;
    internalPngChunk("IHDR", &ihdr, ihdr.len);
    if (color_type == 3) {
        internalPngAppendPalette(with_trns);
    }
    const rawn = internalPngFillRaw(w, h, ch, color_type == 3, use_filters);
    var zlen: c_ulong = s_zbuf.len;
    try testing.expectEqual(k_mz_ok, mz_compress(&s_zbuf, &zlen, &s_raw, @intCast(rawn)));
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
        .max_width = @intCast(k_t_big_w),
        .max_height = @intCast(k_t_big_h),
        .work = &s_work,
        .work_cap = k_t_work_small,
    };
    return ja.jof_produce(&cfg, info);
}

fn internalExpectedSample(ctx_ct: u8, x: u32, y: u32, ch: u32) u8 {
    if (ctx_ct == k_t_ct_jpeg_ref) {
        return s_ref[(((y * k_t_jpg_w) + x) * 3) + ch];
    }
    if (ctx_ct == 0) {
        return internalPix(x, y, 0);
    }
    if (ctx_ct == 2 or ctx_ct == 6 or ctx_ct > 6) {
        return internalPix(x, y, ch);
    }
    if (ctx_ct == 3) {
        const idx: u8 = @intCast((x + y) % k_t_plte_entries);
        const rgb = [_]u8{
            k_t_plte_r_base + (idx * k_t_plte_r_step),
            k_t_plte_g_base + (idx * k_t_plte_g_step),
            k_t_plte_b_base + (idx * k_t_plte_b_step),
        };
        const trns = [_]u8{ 255, 128, 64 };
        if (ch < 3) return rgb[ch];
        return if (idx < 3) trns[idx] else k_t_alpha_opaque;
    }
    if (ctx_ct == 4) {
        return if (ch < 3) internalPix(x, y, 0) else internalPix(x, y, 1);
    }
    return 0;
}

fn internalCheckTilePixels(info: *const jt.jof_info_t, ctx_ct: u8, x0: u32, y0: u32, w: u32, h: u32) !void {
    var r: u32 = 0;
    while (r < h) : (r += 1) {
        var col: u32 = 0;
        while (col < w) : (col += 1) {
            var ch: u32 = 0;
            while (ch < info.bpp) : (ch += 1) {
                const got = s_cell[(((r * w) + col) * info.bpp) + ch];
                const exp = internalExpectedSample(ctx_ct, x0 + col, y0 + r, ch);
                try testing.expectEqual(exp, got);
            }
        }
    }
}

fn internalCheckTiles(info: *const jt.jof_info_t, ctx_ct: u8) !void {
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
                    &s_store,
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
            try internalCheckTilePixels(info, ctx_ct, @as(u32, tx) * info.tile_w, @as(u32, ty) * info.tile_h, w, h);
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

test "internal_produce: PNG colour types 0/2/3/3+tRNS/4/6, filtered rows, parity" {
    const Case = struct { ct: u8, trns: bool, bpp: u8 };
    const cases = [_]Case{
        .{ .ct = 0, .trns = false, .bpp = 1 },
        .{ .ct = 2, .trns = false, .bpp = 3 },
        .{ .ct = 3, .trns = false, .bpp = 3 },
        .{ .ct = 3, .trns = true, .bpp = 4 },
        .{ .ct = 4, .trns = false, .bpp = 4 },
        .{ .ct = 6, .trns = false, .bpp = 4 },
    };

    for (cases) |tc| {
        try internalPngBuild(k_t_png_w, k_t_png_h, tc.ct, tc.trns, true);
        var arena = fw_imgdec.Scratch{ .base = &s_stb_arena, .cap = s_stb_arena.len };
        fw_imgdec.arena_hooks.bind(&arena);
        var sw: c_int = 0;
        var sh: c_int = 0;
        var sc: c_int = 0;
        const px = stbi_load_from_memory(&s_src, @intCast(s_src_len), &sw, &sh, &sc, 0);
        try testing.expect(px != null);
        try testing.expectEqual(@as(c_int, @intCast(k_t_png_w)), sw);
        try testing.expectEqual(@as(c_int, @intCast(k_t_png_h)), sh);
        stbi_image_free(px);
        fw_imgdec.arena_hooks.unbind();

        var info = std.mem.zeroes(jt.jof_info_t);
        try testing.expectEqual(jt.k_ra8_ok, internalProduce(k_t_tile, k_t_tile, jt.k_jof_codec_deflate, 0, &info));
        try testing.expectEqual(tc.bpp, info.bpp);
        try testing.expectEqual(@as(u16, @intCast(k_t_png_w)), info.width);
        try testing.expectEqual(@as(u16, @intCast(k_t_png_h)), info.height);

        var reparsed = std.mem.zeroes(jt.jof_info_t);
        try testing.expectEqual(jt.k_ra8_ok, ja.jof_parse(ja.jof_memstore_pread, &s_store, @intCast(s_store.len), &reparsed));
        try testing.expect(internalTaInfoEqual(&info, &reparsed));
        try internalCheckTiles(&info, tc.ct);
    }
}

test "internal_produce: JPEG stripes == whole decode, raw + deflate codecs" {
    var y: u32 = 0;
    while (y < k_t_jpg_h) : (y += 1) {
        var x: u32 = 0;
        while (x < k_t_jpg_w) : (x += 1) {
            var ch: u32 = 0;
            while (ch < 3) : (ch += 1) {
                s_rgb[(((y * k_t_jpg_w) + x) * 3) + ch] = internalPix(x, y, ch);
            }
        }
    }
    var jlen: u32 = 0;
    try testing.expectEqual(
        jt.k_ra8_ok,
        fw_jpeg.abi.swEncode(&s_rgb, k_t_jpg_w, k_t_jpg_h, k_ra8_jpeg_sw_quality_high, &s_src, s_src.len, &jlen),
    );
    s_src_len = jlen;

    var rw: u16 = 0;
    var rh: u16 = 0;
    try testing.expectEqual(jt.k_ra8_ok, fw_jpeg.decode(s_src[0..jlen], &s_ref, &rw, &rh));
    try testing.expectEqual(@as(u16, @intCast(k_t_jpg_w)), rw);
    try testing.expectEqual(@as(u16, @intCast(k_t_jpg_h)), rh);

    const codecs = [_]u8{ jt.k_jof_codec_raw, jt.k_jof_codec_deflate };
    const chunks = [_]usize{ 0, 7 };
    for (codecs, chunks) |codec, chunk| {
        var info = std.mem.zeroes(jt.jof_info_t);
        try testing.expectEqual(jt.k_ra8_ok, internalProduce(k_t_tile, k_t_tile, codec, chunk, &info));
        try testing.expectEqual(@as(u8, 3), info.bpp);
        try testing.expectEqual(@as(u16, @intCast(k_t_jpg_w)), info.width);
        try testing.expectEqual(@as(u16, @intCast(k_t_jpg_h)), info.height);
        try internalCheckTiles(&info, k_t_ct_jpeg_ref);
    }
}

fn internalProduceBoundedBudget() !u32 {
    try internalPngBuild(k_t_big_w, k_t_big_h, 0, false, false);
    const decoded: u64 = @as(u64, k_t_big_w) * k_t_big_h;
    const need = ja.jof_work_bytes(@intCast(k_t_big_w), @intCast(k_t_big_h), k_t_big_tile, k_t_big_tile);
    try testing.expect(need > 0);
    try testing.expect(need <= s_work.len);
    try testing.expect(decoded >= 5 * @as(u64, need));
    try testing.expect((@as(u64, need) + s_cell.len + s_scratch.len) <= k_t_ram_budget);
    return need;
}

fn internalProduceBoundedCheckCorners(info: *const jt.jof_info_t) !void {
    const corners = [4][2]u16{
        .{ 0, 0 },
        .{ info.tile_cols - 1, 0 },
        .{ 0, info.tile_rows - 1 },
        .{ info.tile_cols - 1, info.tile_rows - 1 },
    };
    for (corners) |corner| {
        var w: u16 = 0;
        var h: u16 = 0;
        try testing.expectEqual(
            jt.k_ra8_ok,
            ja.jof_read_tile(
                ja.jof_memstore_pread,
                &s_store,
                info,
                corner[0],
                corner[1],
                &s_scratch,
                s_scratch.len,
                &s_cell,
                s_cell.len,
                &w,
                &h,
            ),
        );
        const x0: u32 = @as(u32, corner[0]) * info.tile_w;
        const y0: u32 = @as(u32, corner[1]) * info.tile_h;
        var r: u32 = 0;
        while (r < h) : (r += k_t_probe_row_step) {
            var col: u32 = 0;
            while (col < w) : (col += k_t_probe_col_step) {
                try testing.expectEqual(internalPix(x0 + col, y0 + r, 0), s_cell[(r * w) + col]);
            }
        }
    }
}

test "internal_produce: decoded size >> fixed working set (bounded RAM high-water)" {
    const need = try internalProduceBoundedBudget();
    s_pull = .{ .d = &s_src, .n = s_src_len, .pos = 0, .chunk = 0 };
    s_store = .{ .buf = &s_store_buf, .cap = s_store_buf.len, .len = 0 };
    const cfg = jt.jof_produce_cfg_t{
        .pull = internalTPull,
        .pull_ctx = &s_pull,
        .sink = ja.jof_memstore_sink,
        .sink_ctx = &s_store,
        .tile_w = k_t_big_tile,
        .tile_h = k_t_big_tile,
        .codec = jt.k_jof_codec_deflate,
        .max_width = @intCast(k_t_big_w),
        .max_height = @intCast(k_t_big_h),
        .work = &s_work,
        .work_cap = need,
    };
    var info = std.mem.zeroes(jt.jof_info_t);
    try testing.expectEqual(jt.k_ra8_ok, ja.jof_produce(&cfg, &info));
    try testing.expectEqual(@as(u16, @intCast(k_t_big_w)), info.width);
    try testing.expectEqual(@as(u16, @intCast(k_t_big_h)), info.height);
    try testing.expectEqual((k_t_big_w / k_t_big_tile) * (k_t_big_h / k_t_big_tile), info.tile_count);
    try internalProduceBoundedCheckCorners(&info);
}

test "internal_produce: work-arena calculator bounds" {
    try testing.expect(ja.jof_work_bytes(1024, 1024, 128, 128) > 0);
    try testing.expectEqual(@as(u32, 0), ja.jof_work_bytes(0, 1024, 128, 128));
    try testing.expectEqual(@as(u32, 0), ja.jof_work_bytes(40000, 1024, 128, 128));
    try testing.expectEqual(@as(u32, 0), ja.jof_work_bytes(1024, 0, 128, 128));
    try testing.expectEqual(@as(u32, 0), ja.jof_work_bytes(1024, 40000, 128, 128));
    try testing.expectEqual(@as(u32, 0), ja.jof_work_bytes(1024, 1024, 0, 128));
    try testing.expectEqual(@as(u32, 0), ja.jof_work_bytes(1024, 1024, 128, 0));
    try testing.expectEqual(@as(u32, 0), ja.jof_work_bytes(32768, 32768, 1, 1));
    try testing.expect(ja.jof_work_bytes(1024, 1024, 128, 256) > ja.jof_work_bytes(1024, 1024, 128, 64));
}
