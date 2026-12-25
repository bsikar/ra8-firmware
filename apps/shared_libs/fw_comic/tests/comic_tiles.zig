//! Tests for JOF tile path on oversized CBZ pages, ported from
//! `apps/shared_libs/fw_comic/tests/src/test_comic_tiles.c`.

const std = @import("std");
const c = @import("fw_comic");
const fw_jof = @import("fw_jof");
const fw_mem = @import("fw_mem");
const fw_gfx = @import("fw_gfx");
const fw_imgdec = @import("fw_imgdec");

extern fn fw_gfx_init(fb: ?*anyopaque, width: u16, height: u16, fmt: u8) callconv(.c) u16;
extern fn ra8_img_decode_blit(
    arena: ?*fw_imgdec.Scratch,
    bytes: ?[*]const u8,
    len: usize,
    dst_x: i32,
    dst_y: i32,
    box_w: i32,
    box_h: i32,
    out_w: ?*i32,
    out_h: ?*i32,
) callconv(.c) c_int;

const MzZipArchive = extern struct {
    raw: [112]u8 align(8) = @splat(0),
};

extern fn fw_deflate_crc32(crc: c_ulong, ptr: [*c]const u8, buf_len: usize) callconv(.c) c_ulong;
extern fn fw_deflate_compress(pDest: [*c]u8, pDest_len: [*c]c_ulong, pSource: [*c]const u8, source_len: c_ulong) callconv(.c) c_int;
extern fn fw_zip_writer_init_heap(pZip: *MzZipArchive, size_to_reserve_at_beginning: usize, initial_allocation_size: usize) callconv(.c) c_int;
extern fn fw_zip_writer_add_mem(pZip: *MzZipArchive, pArchive_name: [*c]const u8, pBuf: ?*const anyopaque, buf_size: usize, level_and_flags: c_uint) callconv(.c) c_int;
extern fn fw_zip_writer_finalize_heap_archive(pZip: *MzZipArchive, ppBuf: *?*anyopaque, pSize: *usize) callconv(.c) c_int;
extern fn fw_zip_writer_end(pZip: *MzZipArchive) callconv(.c) c_int;
extern fn fw_deflate_free(p: ?*anyopaque) callconv(.c) void;

const MZ_CRC32_INIT: c_ulong = 0;
const MZ_OK: c_int = 0;
const MZ_TRUE: c_int = 1;
const MZ_NO_COMPRESSION: c_uint = 0;
const MZ_DEFAULT_COMPRESSION: c_uint = @bitCast(@as(c_int, -1));

const big_w: u32 = 700;
const big_h: u32 = 480;
const small_w: u32 = 96;
const small_h: u32 = 64;
const tile_edge: u32 = 128;
const rgb_bpp: u32 = 3;
const cell_bytes: u32 = tile_edge * tile_edge * rgb_bpp;
const cells_cnt: u32 = 8;
const buckets_cnt: u32 = 16;
const budget_bytes: u64 = 256 * 1024;
const small_arena: usize = 256 * 1024;
const probe_w: u16 = 64;
const probe_h: u16 = 64;
const tiny_cell: u32 = 64;

const arc_cap: usize = 4 * 1024 * 1024;
const png_cap: usize = 2 * 1024 * 1024;
const raw_cap: usize = (big_w * rgb_bpp + 1) * big_h;
const work_cap: usize = 8 * 1024 * 1024;
const atlas_cap: usize = 4 * 1024 * 1024;
const scratch_cap: u32 = cell_bytes + (cell_bytes / 8) + 256;

const pat_r_x: u32 = 7;
const pat_r_y: u32 = 3;
const pat_g_x: u32 = 5;
const pat_g_y: u32 = 11;
const pat_b_x: u32 = 2;
const pat_b_y: u32 = 13;
const chan_r: u32 = 0;
const chan_g: u32 = 1;
const chan_b: u32 = 2;

const png_ihdr_len: u32 = 13;
const png_overhead: usize = 12;
const png_bitdepth8: u8 = 8;
const png_color_rgb: u8 = 2;
const name_cap: usize = 512;

var s_arc: [arc_cap]u8 = @splat(0);
var s_arc_size: usize = 0;
var s_png: [png_cap]u8 = @splat(0);
var s_png_len: usize = 0;
var s_raw: [raw_cap]u8 = @splat(0);
var s_zbuf: [png_cap]u8 = @splat(0);

var s_pages: [8]c.comic_page_t = @splat(.{});
var s_names: [name_cap]u8 = @splat(0);
var s_pagebuf: [png_cap]u8 = @splat(0);
var s_decode_arena: [small_arena]u8 = @splat(0);
var s_fb: [probe_h * probe_w]u16 = @splat(0);
var s_scratch: [scratch_cap]u8 = @splat(0);

var s_work: [work_cap]u8 = @splat(0);
var s_atlas: [atlas_cap]u8 = @splat(0);

var s_cell_mem: [cells_cnt * cell_bytes]u8 = @splat(0);
var s_keys: [cells_cnt]fw_mem.tile_cache.Key = @splat(.{});
var s_dims: [cells_cnt]fw_mem.tile_cache.Dims = @splat(std.mem.zeroes(fw_mem.tile_cache.Dims));
var s_meta: [cells_cnt]fw_mem.keycache.Cell = @splat(.{});
var s_buckets: [buckets_cnt]i32 = @splat(0);

fn internalPixRgb(x: u32, y: u32, ch: u32) u8 {
    if (ch == chan_r) return @truncate((x * pat_r_x) + (y * pat_r_y));
    if (ch == chan_g) return @truncate((x * pat_g_x) + (y * pat_g_y));
    return @truncate((x * pat_b_x) + (y * pat_b_y));
}

fn internalPngChunk(tag: *const [4]u8, data: ?[]const u8) void {
    const p = s_png[s_png_len..];
    const len: u32 = if (data) |d| @intCast(d.len) else 0;
    std.mem.writeInt(u32, p[0..4], len, .big);
    @memcpy(p[4..8], tag);
    if (data) |d| {
        if (d.len > 0) @memcpy(p[8..][0..d.len], d);
    }
    const crc: u32 = @truncate(fw_deflate_crc32(MZ_CRC32_INIT, &p[4], @as(usize, len) + 4));
    std.mem.writeInt(u32, p[8 + @as(usize, len) ..][0..4], crc, .big);
    s_png_len += png_overhead + @as(usize, len);
}

fn internalPngBuildRgb(w: u32, h: u32) !void {
    const sig = [8]u8{ 0x89, 'P', 'N', 'G', 0x0D, 0x0A, 0x1A, 0x0A };
    @memcpy(s_png[0..sig.len], &sig);
    s_png_len = sig.len;

    var ihdr: [png_ihdr_len]u8 = @splat(0);
    std.mem.writeInt(u32, ihdr[0..4], w, .big);
    std.mem.writeInt(u32, ihdr[4..8], h, .big);
    ihdr[8] = png_bitdepth8;
    ihdr[9] = png_color_rgb;
    internalPngChunk("IHDR", &ihdr);

    var o: usize = 0;
    for (0..h) |y| {
        s_raw[o] = 0;
        o += 1;
        for (0..w) |x| {
            s_raw[o] = internalPixRgb(@intCast(x), @intCast(y), chan_r);
            s_raw[o + 1] = internalPixRgb(@intCast(x), @intCast(y), chan_g);
            s_raw[o + 2] = internalPixRgb(@intCast(x), @intCast(y), chan_b);
            o += rgb_bpp;
        }
    }
    var zlen: c_ulong = s_zbuf.len;
    try std.testing.expectEqual(MZ_OK, fw_deflate_compress(&s_zbuf[0], &zlen, &s_raw[0], @intCast(o)));
    internalPngChunk("IDAT", s_zbuf[0..@intCast(zlen)]);
    internalPngChunk("IEND", null);
}

fn internalBuildCbz() !void {
    var zip: MzZipArchive = .{};
    try std.testing.expectEqual(MZ_TRUE, fw_zip_writer_init_heap(&zip, 0, arc_cap));
    try internalPngBuildRgb(big_w, big_h);
    try std.testing.expectEqual(
        MZ_TRUE,
        fw_zip_writer_add_mem(&zip, "01_big.png", &s_png[0], s_png_len, MZ_NO_COMPRESSION),
    );
    try internalPngBuildRgb(small_w, small_h);
    try std.testing.expectEqual(
        MZ_TRUE,
        fw_zip_writer_add_mem(&zip, "02_small.png", &s_png[0], s_png_len, MZ_DEFAULT_COMPRESSION),
    );
    var heap: ?*anyopaque = null;
    var hsz: usize = 0;
    try std.testing.expectEqual(MZ_TRUE, fw_zip_writer_finalize_heap_archive(&zip, &heap, &hsz));
    try std.testing.expect(hsz <= arc_cap);
    const src_bytes: [*]const u8 = @ptrCast(heap.?);
    @memcpy(s_arc[0..hsz], src_bytes[0..hsz]);
    s_arc_size = hsz;
    fw_deflate_free(heap);
    _ = fw_zip_writer_end(&zip);
}

fn internalArcRead(ctx: ?*anyopaque, off: u64, buf: ?*anyopaque, len: usize) callconv(.c) usize {
    _ = ctx;
    if (off >= @as(u64, s_arc_size)) return 0;
    const avail: u64 = @as(u64, s_arc_size) - off;
    const k: usize = if (len > avail) @intCast(avail) else len;
    const dst: [*]u8 = @ptrCast(buf.?);
    const start: usize = @intCast(off);
    @memcpy(dst[0..k], s_arc[start..][0..k]);
    return k;
}

fn internalImportCfg(codec: u8) c.comic_tiles_import_cfg_t {
    return .{
        .tile_w = tile_edge,
        .tile_h = tile_edge,
        .codec = codec,
        .max_width = big_w,
        .max_height = big_h,
        .work = &s_work,
        .work_cap = s_work.len,
        .webp_work = null,
        .webp_work_cap = 0,
        .atlas = &s_atlas,
        .atlas_cap = s_atlas.len,
    };
}

fn internalCacheCfg() fw_mem.tile_cache.Cfg {
    return .{
        .cell_mem = &s_cell_mem,
        .cell_bytes = cell_bytes,
        .cell_count = cells_cnt,
        .meta = &s_meta,
        .keys = &s_keys,
        .dims = &s_dims,
        .buckets = &s_buckets,
        .bucket_count = buckets_cnt,
        .decode = null,
        .decode_ctx = null,
    };
}

fn internalOpenBigPageBytes(comic: *c.comic_t) !usize {
    const oerr = c.comic_open(comic, internalArcRead, null, s_arc_size, &s_pages, s_pages.len, &s_names, s_names.len);
    try std.testing.expectEqual(c.k_ra8_ok, oerr);
    try std.testing.expectEqual(@as(u32, 2), c.comic_page_count(comic));
    var got: usize = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.comic_page_read(comic, 0, &s_pagebuf, s_pagebuf.len, &got));
    try std.testing.expect(got > 0);
    return got;
}

fn internalVerifyTile(t: *const fw_mem.tile_cache.Tile, tx: u16, ty: u16) !void {
    const base_x: u32 = @as(u32, tx) * tile_edge;
    const base_y: u32 = @as(u32, ty) * tile_edge;
    const exp_w: u32 = if ((base_x + tile_edge) <= big_w) tile_edge else (big_w - base_x);
    const exp_h: u32 = if ((base_y + tile_edge) <= big_h) tile_edge else (big_h - base_y);
    try std.testing.expectEqual(@as(u16, @intCast(exp_w)), t.width);
    try std.testing.expectEqual(@as(u16, @intCast(exp_h)), t.height);
    for (0..exp_h) |j| {
        for (0..exp_w) |i| {
            const o = (j * exp_w + i) * rgb_bpp;
            try std.testing.expectEqual(internalPixRgb(base_x + @as(u32, @intCast(i)), base_y + @as(u32, @intCast(j)), chan_r), t.pixels.?[o]);
            try std.testing.expectEqual(internalPixRgb(base_x + @as(u32, @intCast(i)), base_y + @as(u32, @intCast(j)), chan_g), t.pixels.?[o + 1]);
            try std.testing.expectEqual(internalPixRgb(base_x + @as(u32, @intCast(i)), base_y + @as(u32, @intCast(j)), chan_b), t.pixels.?[o + 2]);
        }
    }
}

fn internalAssertWholeDecodeCaps(enc: []const u8) !void {
    try std.testing.expectEqual(
        c.k_ra8_ok,
        fw_gfx_init(&s_fb, probe_w, probe_h, @backingInt(fw_gfx.Format.rgb565)),
    );
    var arena: fw_imgdec.Scratch = .{ .base = &s_decode_arena, .cap = s_decode_arena.len };
    try std.testing.expectEqual(
        c.k_ra8_err_no_mem,
        @as(u16, @intCast(ra8_img_decode_blit(&arena, enc.ptr, enc.len, 0, 0, probe_w, probe_h, null, null))),
    );
}

fn internalWalkAndVerifyTiles(r: *c.comic_tile_reader_t, info: *const fw_jof.Info) !void {
    for (0..info.tile_rows) |ty| {
        for (0..info.tile_cols) |tx| {
            var t: fw_mem.tile_cache.Tile = std.mem.zeroes(fw_mem.tile_cache.Tile);
            try std.testing.expectEqual(c.k_ra8_ok, c.comic_tiles_tile(r, @intCast(tx), @intCast(ty), &t));
            try internalVerifyTile(&t, @intCast(tx), @intCast(ty));
            try std.testing.expectEqual(c.k_ra8_ok, c.comic_tiles_release(r, t.pixels));
        }
    }
    var a: fw_mem.tile_cache.Tile = std.mem.zeroes(fw_mem.tile_cache.Tile);
    var b: fw_mem.tile_cache.Tile = std.mem.zeroes(fw_mem.tile_cache.Tile);
    try std.testing.expectEqual(c.k_ra8_ok, c.comic_tiles_tile(r, 0, 0, &a));
    try std.testing.expectEqual(c.k_ra8_ok, c.comic_tiles_release(r, a.pixels));
    try std.testing.expectEqual(c.k_ra8_ok, c.comic_tiles_tile(r, 0, 0, &b));
    try std.testing.expect(a.pixels == b.pixels);
    try std.testing.expectEqual(c.k_ra8_ok, c.comic_tiles_release(r, b.pixels));
}

fn internalAssertImportCfgGuards(r: *c.comic_tile_reader_t) !void {
    var no_work = internalImportCfg(fw_jof.k_jof_codec_deflate);
    no_work.work = null;
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.comic_tiles_import(r, &s_png, 4, &no_work));
    var no_atlas = internalImportCfg(fw_jof.k_jof_codec_deflate);
    no_atlas.atlas = null;
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.comic_tiles_import(r, &s_png, 4, &no_atlas));
}

test "comic tiles footprint + budget threshold" {
    try internalBuildCbz();

    try internalPngBuildRgb(big_w, big_h);
    var w: u16 = 0;
    var h: u16 = 0;
    var db: u64 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.comic_tiles_footprint(&s_png, s_png_len, &w, &h, &db));
    try std.testing.expectEqual(@as(u16, big_w), w);
    try std.testing.expectEqual(@as(u16, big_h), h);
    try std.testing.expectEqual(@as(u64, big_w) * @as(u64, big_h) * c.k_comic_tiles_decoded_bpp, db);

    try std.testing.expect(c.comic_tiles_over_budget(1024 * 1024, budget_bytes));
    try std.testing.expect(!c.comic_tiles_over_budget(1024 * 1024, 0));
    try std.testing.expect(!c.comic_tiles_over_budget(512 * 1024, 1024 * 1024));
    try std.testing.expect(c.comic_tiles_over_budget(db, budget_bytes));

    try internalPngBuildRgb(small_w, small_h);
    var small_db: u64 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.comic_tiles_footprint(&s_png, s_png_len, &w, &h, &small_db));
    try std.testing.expect(!c.comic_tiles_over_budget(small_db, budget_bytes));

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.comic_tiles_footprint(null, 4, &w, &h, &db));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.comic_tiles_footprint(&s_png, 4, null, &h, &db));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.comic_tiles_footprint(&s_png, 4, &w, null, &db));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.comic_tiles_footprint(&s_png, 4, &w, &h, null));
    try std.testing.expectEqual(c.k_ra8_err_invalid_size, c.comic_tiles_footprint(&s_png, 0, &w, &h, &db));

    const junk = "notimage";
    try std.testing.expectEqual(c.k_ra8_err_not_supported, c.comic_tiles_footprint(junk.ptr, junk.len, &w, &h, &db));

    const gif = [16]u8{ 'G', 'I', 'F', '8', '9', 'a', 0x40, 0, 0x30, 0, 0, 0, 0, 0, 0, 0 };
    try std.testing.expectEqual(c.k_ra8_err_not_supported, c.comic_tiles_footprint(&gif, gif.len, &w, &h, &db));
    const bmp = [26]u8{ 'B', 'M', 0, 0, 0, 0, 0, 0, 0, 0, 0x36, 0, 0, 0, 0x28, 0, 0, 0, 0x40, 0, 0, 0, 0x30, 0, 0, 0 };
    try std.testing.expectEqual(c.k_ra8_err_not_supported, c.comic_tiles_footprint(&bmp, bmp.len, &w, &h, &db));

    const png_sig = [12]u8{ 0x89, 'P', 'N', 'G', 0x0D, 0x0A, 0x1A, 0x0A, 0, 0, 0, 0x0D };
    try std.testing.expectEqual(c.k_ra8_err_not_supported, c.comic_tiles_footprint(&png_sig, png_sig.len, &w, &h, &db));
}

test "comic tiles: large page opens where whole-decode caps" {
    try internalBuildCbz();
    var comic: c.comic_t = .{};
    const got = try internalOpenBigPageBytes(&comic);
    defer _ = c.comic_close(&comic);

    var w: u16 = 0;
    var h: u16 = 0;
    var db: u64 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.comic_tiles_footprint(&s_pagebuf, got, &w, &h, &db));
    try std.testing.expect(c.comic_tiles_over_budget(db, budget_bytes));

    try internalAssertWholeDecodeCaps(s_pagebuf[0..got]);

    try std.testing.expect(@as(u64, cells_cnt) * @as(u64, cell_bytes) < db);
    var r: c.comic_tile_reader_t = .{};
    const storage = internalCacheCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.comic_tiles_init(&r, &storage, &s_scratch, s_scratch.len));
    const cfg = internalImportCfg(fw_jof.k_jof_codec_deflate);
    try std.testing.expectEqual(c.k_ra8_ok, c.comic_tiles_import(&r, &s_pagebuf, got, &cfg));

    var info: fw_jof.Info = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.comic_tiles_info(&r, &info));
    try std.testing.expectEqual(@as(u16, big_w), info.width);
    try std.testing.expectEqual(@as(u16, big_h), info.height);
    try std.testing.expectEqual(@as(u8, rgb_bpp), info.bpp);
    try std.testing.expect(info.tile_count > cells_cnt);

    try internalWalkAndVerifyTiles(&r, &info);
}

test "comic tiles: sub-rect (loupe) tile is full-resolution" {
    try internalBuildCbz();
    var comic: c.comic_t = .{};
    const got = try internalOpenBigPageBytes(&comic);
    defer _ = c.comic_close(&comic);

    var r: c.comic_tile_reader_t = .{};
    const storage = internalCacheCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.comic_tiles_init(&r, &storage, &s_scratch, s_scratch.len));
    const cfg = internalImportCfg(fw_jof.k_jof_codec_raw);
    try std.testing.expectEqual(c.k_ra8_ok, c.comic_tiles_import(&r, &s_pagebuf, got, &cfg));

    var t: fw_mem.tile_cache.Tile = std.mem.zeroes(fw_mem.tile_cache.Tile);
    try std.testing.expectEqual(c.k_ra8_ok, c.comic_tiles_tile(&r, 2, 1, &t));
    try std.testing.expectEqual(@as(u16, tile_edge), t.width);
    try std.testing.expectEqual(@as(u16, tile_edge), t.height);
    try internalVerifyTile(&t, 2, 1);
    try std.testing.expectEqual(c.k_ra8_ok, c.comic_tiles_release(&r, t.pixels));
}

test "comic tiles: a tile larger than the cache cell fails no_mem" {
    try internalBuildCbz();
    var comic: c.comic_t = .{};
    const got = try internalOpenBigPageBytes(&comic);
    defer _ = c.comic_close(&comic);

    var r: c.comic_tile_reader_t = .{};
    var storage = internalCacheCfg();
    storage.cell_bytes = tiny_cell;
    try std.testing.expectEqual(c.k_ra8_ok, c.comic_tiles_init(&r, &storage, &s_scratch, s_scratch.len));
    const cfg = internalImportCfg(fw_jof.k_jof_codec_raw);
    try std.testing.expectEqual(c.k_ra8_ok, c.comic_tiles_import(&r, &s_pagebuf, got, &cfg));

    var t: fw_mem.tile_cache.Tile = std.mem.zeroes(fw_mem.tile_cache.Tile);
    try std.testing.expectEqual(c.k_ra8_err_no_mem, c.comic_tiles_tile(&r, 0, 0, &t));
}

test "comic tiles: small page keeps the whole-decode fast path" {
    try internalBuildCbz();
    var comic: c.comic_t = .{};
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.comic_open(&comic, internalArcRead, null, s_arc_size, &s_pages, s_pages.len, &s_names, s_names.len),
    );
    defer _ = c.comic_close(&comic);
    var got: usize = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.comic_page_read(&comic, 1, &s_pagebuf, s_pagebuf.len, &got));

    var w: u16 = 0;
    var h: u16 = 0;
    var db: u64 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.comic_tiles_footprint(&s_pagebuf, got, &w, &h, &db));
    try std.testing.expectEqual(@as(u16, small_w), w);
    try std.testing.expect(!c.comic_tiles_over_budget(db, budget_bytes));

    try std.testing.expectEqual(c.k_ra8_ok, fw_gfx_init(&s_fb, probe_w, probe_h, @backingInt(fw_gfx.Format.rgb565)));
    var arena: fw_imgdec.Scratch = .{ .base = &s_decode_arena, .cap = s_decode_arena.len };
    var dw: i32 = 0;
    var dh: i32 = 0;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        @as(u16, @intCast(ra8_img_decode_blit(&arena, &s_pagebuf, got, 0, 0, probe_w, probe_h, &dw, &dh))),
    );
    try std.testing.expect(dw > 0);
    try std.testing.expect(dh > 0);
}

test "comic tiles: page turn never surfaces a stale tile" {
    var r: c.comic_tile_reader_t = .{};
    const storage = internalCacheCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.comic_tiles_init(&r, &storage, &s_scratch, s_scratch.len));

    const cfg = internalImportCfg(fw_jof.k_jof_codec_deflate);

    try internalPngBuildRgb(big_w, big_h);
    try std.testing.expectEqual(c.k_ra8_ok, c.comic_tiles_import(&r, &s_png, s_png_len, &cfg));
    const epoch_a = r.epoch;
    var ta: fw_mem.tile_cache.Tile = std.mem.zeroes(fw_mem.tile_cache.Tile);
    try std.testing.expectEqual(c.k_ra8_ok, c.comic_tiles_tile(&r, 0, 0, &ta));
    const a00 = ta.pixels.?[0];
    try std.testing.expectEqual(c.k_ra8_ok, c.comic_tiles_release(&r, ta.pixels));

    try internalPngBuildRgb(small_w, small_h);
    try std.testing.expectEqual(c.k_ra8_ok, c.comic_tiles_import(&r, &s_png, s_png_len, &cfg));
    try std.testing.expect(r.epoch != epoch_a);
    var info: fw_jof.Info = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.comic_tiles_info(&r, &info));
    try std.testing.expectEqual(@as(u16, small_w), info.width);
    var tb: fw_mem.tile_cache.Tile = std.mem.zeroes(fw_mem.tile_cache.Tile);
    try std.testing.expectEqual(c.k_ra8_ok, c.comic_tiles_tile(&r, 0, 0, &tb));
    try std.testing.expectEqual(@as(u16, small_w), tb.width);
    try std.testing.expectEqual(@as(u16, small_h), tb.height);
    try std.testing.expectEqual(a00, tb.pixels.?[0]);
    try std.testing.expectEqual(c.k_ra8_ok, c.comic_tiles_release(&r, tb.pixels));
}

test "comic tiles: fail-closed guards" {
    var r: c.comic_tile_reader_t = .{};
    const storage = internalCacheCfg();

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.comic_tiles_init(null, &storage, &s_scratch, 4));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.comic_tiles_init(&r, null, &s_scratch, 4));
    try std.testing.expectEqual(c.k_ra8_ok, c.comic_tiles_init(&r, &storage, &s_scratch, s_scratch.len));

    var t: fw_mem.tile_cache.Tile = std.mem.zeroes(fw_mem.tile_cache.Tile);
    var info: fw_jof.Info = .{};
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.comic_tiles_tile(&r, 0, 0, &t));
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.comic_tiles_info(&r, &info));

    const cfg = internalImportCfg(fw_jof.k_jof_codec_deflate);
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.comic_tiles_import(null, &s_png, 4, &cfg));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.comic_tiles_import(&r, null, 4, &cfg));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.comic_tiles_import(&r, &s_png, 4, null));
    try internalAssertImportCfgGuards(&r);
    try internalPngBuildRgb(small_w, small_h);
    try std.testing.expectEqual(c.k_ra8_err_invalid_size, c.comic_tiles_import(&r, &s_png, 0, &cfg));

    const junk = "not an image!!!!";
    try std.testing.expect(c.comic_tiles_import(&r, junk.ptr, junk.len, &cfg) != c.k_ra8_ok);
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.comic_tiles_tile(&r, 0, 0, &t));

    try std.testing.expectEqual(c.k_ra8_ok, c.comic_tiles_import(&r, &s_png, s_png_len, &cfg));
    try std.testing.expectEqual(c.k_ra8_ok, c.comic_tiles_info(&r, &info));
    try std.testing.expectEqual(c.k_ra8_err_out_of_range, c.comic_tiles_tile(&r, @intCast(info.tile_cols), 0, &t));
    try std.testing.expectEqual(c.k_ra8_err_out_of_range, c.comic_tiles_tile(&r, 0, @intCast(info.tile_rows), &t));

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.comic_tiles_tile(null, 0, 0, &t));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.comic_tiles_tile(&r, 0, 0, null));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.comic_tiles_info(&r, null));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.comic_tiles_release(&r, null));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.comic_tiles_release(null, &s_scratch));

    var tiny = internalImportCfg(fw_jof.k_jof_codec_deflate);
    tiny.atlas_cap = 16;
    try internalPngBuildRgb(big_w, big_h);
    try std.testing.expect(c.comic_tiles_import(&r, &s_png, s_png_len, &tiny) != c.k_ra8_ok);
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.comic_tiles_tile(&r, 0, 0, &t));
}
