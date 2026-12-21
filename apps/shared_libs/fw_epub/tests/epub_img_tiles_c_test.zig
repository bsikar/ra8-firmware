const std = @import("std");
const testing = std.testing;
const c = @import("epub_test_compat");
const epub = @import("fw_epub");

const k_tile_store_cap: u32 = 64;
const k_fig_pattern_stride: u32 = 13;
const k_shift_byte3: u5 = 24;
const k_png_chunk_overhead: usize = 12;
const k_png_off_crc_b2: usize = 10;
const k_png_off_crc_b3: usize = 11;
const k_png_ihdr_data_len: usize = 13;
const k_png_ihdr_off_height_b1: usize = 5;
const k_hostile_entry_bytes: usize = 64;
const k_png_ihdr_off_height_b3: usize = 7;
const k_png_off_crc_b1: usize = 9;
const k_byte_mask: u32 = 0xFF;
const k_fig_pattern_y_mul: u32 = 7;

const k_big_w: u32 = 512;
const k_big_h: u32 = 384;
const k_edge_w: u32 = 100;
const k_edge_h: u32 = 70;
const k_imp_w: u32 = 96;
const k_imp_h: u32 = 80;
const k_tile: u32 = 64;
const k_cell_bytes: u32 = k_tile * k_tile;
const k_cells: u32 = 8;
const k_buckets: u32 = 16;
const k_scratch: u32 = k_cell_bytes + (k_cell_bytes / 8) + 256;
const k_arc_cap: usize = 512 * 1024;
const k_store_cap: usize = 256 * 1024;
const k_work_cap: usize = 640 * 1024;
const k_png_cap: usize = 64 * 1024;
const k_fig_bytes: usize = 900;
const k_ldr_cap: u32 = 2048;
const k_id_big: u32 = 1;
const k_id_edge: u32 = 2;
const k_id_imp: u32 = 3;

const k_container_xml: [*:0]const u8 =
    "<?xml version=\"1.0\"?>" ++
    "<container version=\"1.0\"" ++
    " xmlns=\"urn:oasis:names:tc:opendocument:xmlns:container\">" ++
    "<rootfiles><rootfile full-path=\"OEBPS/content.opf\"" ++
    " media-type=\"application/oebps-package+xml\"/>" ++
    "</rootfiles></container>";

const k_opf_xml: [*:0]const u8 =
    "<?xml version=\"1.0\"?><package xmlns=\"http://www.idpf.org/2007/opf\"" ++
    " version=\"3.0\" unique-identifier=\"id\">" ++
    "<metadata xmlns:dc=\"http://purl.org/dc/elements/1.1/\">" ++
    "<dc:title>Tiles</dc:title><dc:creator>RA8</dc:creator>" ++
    "<dc:language>en</dc:language><dc:identifier id=\"id\">urn:tiles:1</dc:identifier></metadata>" ++
    "<manifest>" ++
    "<item id=\"ch1\" href=\"ch1.xhtml\" media-type=\"application/xhtml+xml\"/>" ++
    "<item id=\"big\" href=\"big.rta\" media-type=\"application/octet-stream\"/>" ++
    "<item id=\"edge\" href=\"edge.rta\" media-type=\"application/octet-stream\"/>" ++
    "<item id=\"page1\" href=\"page1.png\" media-type=\"image/png\"/>" ++
    "<item id=\"fig\" href=\"fig.png\" media-type=\"image/png\"/>" ++
    "</manifest>" ++
    "<spine><itemref idref=\"ch1\"/></spine></package>";

const k_chapter_xml: [*:0]const u8 =
    "<?xml version=\"1.0\"?><html><body><p>Tiles chapter.</p></body></html>";

const Fixture = struct {
    archive: [k_arc_cap]u8 = @splat(0),
    archive_size: usize = 0,
    big: [k_store_cap]u8 = @splat(0),
    edge: [k_store_cap]u8 = @splat(0),
    imported: [k_store_cap]u8 = @splat(0),
    import_store: c.jof_memstore_t = std.mem.zeroes(c.jof_memstore_t),
    work: [k_work_cap]u8 = @splat(0),
    png: [k_png_cap]u8 = @splat(0),
    png_len: usize = 0,
    figure: [k_fig_bytes]u8 = @splat(0),
    cells: [@as(usize, k_cells) * @as(usize, k_cell_bytes)]u8 = @splat(0),
    keys: [k_cells]c.ra8_tile_key_t = std.mem.zeroes([k_cells]c.ra8_tile_key_t),
    dims: [k_cells]c.ra8_tile_dims_t = std.mem.zeroes([k_cells]c.ra8_tile_dims_t),
    meta: [k_cells]c.fw_keycache_cell_t = std.mem.zeroes([k_cells]c.fw_keycache_cell_t),
    buckets: [k_buckets]i32 = @splat(0),
    binder_scratch: [k_scratch]u8 = @splat(0),
    loader_scratch: [k_ldr_cap]u8 = @splat(0),
};

var s_fixture: Fixture = .{};
var s_raw: [(@as(usize, k_big_w) + 1) * @as(usize, k_big_h)]u8 = @splat(0);
var s_zbuf: [k_png_cap]u8 = @splat(0);
var s_book: c.epub_book_t = std.mem.zeroes(c.epub_book_t);
var s_binder: epub.EpubTileBinder = std.mem.zeroes(epub.EpubTileBinder);

const MemPull = struct {
    pos: usize = 0,
};
var s_pull: MemPull = .{};

const BufSrc = struct {
    data: [*]const u8,
    size: usize,
};
var s_peak: usize = 0;

fn internalPix(x: u32, y: u32) u8 {
    return @intCast(((x * 3) + (y * k_fig_pattern_y_mul)) & k_byte_mask);
}

fn internalPngChunk(chunk_type: *const [4]u8, data: ?[*]const u8, len: u32) void {
    const p = s_fixture.png[s_fixture.png_len..];
    p[0] = @intCast((len >> k_shift_byte3) & k_byte_mask);
    p[1] = @intCast((len >> 16) & k_byte_mask);
    p[2] = @intCast((len >> 8) & k_byte_mask);
    p[3] = @intCast(len & k_byte_mask);
    @memcpy(p[4..8], chunk_type);
    if (len > 0) {
        @memcpy(p[8 .. 8 + len], data.?[0..len]);
    }
    const crc: u32 = @truncate(c.fw_deflate_crc32(c.MZ_CRC32_INIT, p[4..].ptr, @as(usize, len) + 4));
    p[8 + len] = @intCast((crc >> k_shift_byte3) & k_byte_mask);
    p[k_png_off_crc_b1 + len] = @intCast((crc >> 16) & k_byte_mask);
    p[k_png_off_crc_b2 + len] = @intCast((crc >> 8) & k_byte_mask);
    p[k_png_off_crc_b3 + len] = @intCast(crc & k_byte_mask);
    s_fixture.png_len += k_png_chunk_overhead + @as(usize, len);
}

fn internalPngBuild(w: u32, h: u32) !void {
    const sig = [_]u8{ 0x89, 'P', 'N', 'G', 0x0D, 0x0A, 0x1A, 0x0A };
    s_fixture.png_len = 0;
    @memcpy(s_fixture.png[0..sig.len], &sig);
    s_fixture.png_len = sig.len;

    var ihdr: [k_png_ihdr_data_len]u8 = @splat(0);
    ihdr[0] = @intCast((w >> k_shift_byte3) & k_byte_mask);
    ihdr[1] = @intCast((w >> 16) & k_byte_mask);
    ihdr[2] = @intCast((w >> 8) & k_byte_mask);
    ihdr[3] = @intCast(w & k_byte_mask);
    ihdr[4] = @intCast((h >> k_shift_byte3) & k_byte_mask);
    ihdr[k_png_ihdr_off_height_b1] = @intCast((h >> 16) & k_byte_mask);
    ihdr[6] = @intCast((h >> 8) & k_byte_mask);
    ihdr[k_png_ihdr_off_height_b3] = @intCast(h & k_byte_mask);
    ihdr[8] = 8;
    internalPngChunk("IHDR", &ihdr, ihdr.len);

    var o: usize = 0;
    for (0..h) |y| {
        s_raw[o] = 0;
        o += 1;
        for (0..w) |x| {
            s_raw[o] = internalPix(@intCast(x), @intCast(y));
            o += 1;
        }
    }
    var zlen: c.mz_ulong = s_zbuf.len;
    try testing.expectEqual(@as(c_int, c.MZ_OK), c.fw_deflate_compress(&s_zbuf, &zlen, &s_raw, @intCast(o)));
    internalPngChunk("IDAT", &s_zbuf, @intCast(zlen));
    internalPngChunk("IEND", null, 0);
}

fn internalPngPull(ctx: ?*anyopaque, buf: [*c]u8, cap: usize, got: [*c]usize) callconv(.c) c.ra8_err_t {
    const p: *MemPull = @ptrCast(@alignCast(ctx.?));
    const left = s_fixture.png_len - p.pos;
    const take = @min(cap, left);
    @memcpy(buf[0..take], s_fixture.png[p.pos .. p.pos + take]);
    p.pos += take;
    got.* = take;
    return c.k_ra8_ok;
}

fn internalBakeAtlas(w: u32, h: u32, codec: u8, store: *c.jof_memstore_t) !void {
    try internalPngBuild(w, h);
    s_pull = .{ .pos = 0 };
    const cfg: c.jof_produce_cfg_t = .{
        .pull = internalPngPull,
        .pull_ctx = &s_pull,
        .sink = c.jof_memstore_sink,
        .sink_ctx = store,
        .tile_w = @intCast(k_tile),
        .tile_h = @intCast(k_tile),
        .codec = codec,
        .max_width = @intCast(k_big_w),
        .max_height = @intCast(k_big_h),
        .work = &s_fixture.work,
        .work_cap = s_fixture.work.len,
        .webp_work = null,
        .webp_work_cap = 0,
    };
    var info: c.jof_info_t = std.mem.zeroes(c.jof_info_t);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.jof_produce(&cfg, &info));
    try testing.expectEqual(store.len, info.total_size);
}

fn internalZipAddHostile(zip: *c.mz_zip_archive) !void {
    var bad: [k_hostile_entry_bytes]u8 = @splat(0);
    bad[0] = 'J';
    bad[1] = 'O';
    bad[2] = 'F';
    bad[3] = '1';
    try testing.expectEqual(@as(c.mz_bool, c.MZ_TRUE), c.fw_zip_writer_add_mem(
        zip,
        "OEBPS/bad.rta",
        &bad,
        bad.len,
        c.MZ_NO_COMPRESSION,
    ));
    const tiny_entry = [_]u8{ 0x42, 0x43 };
    try testing.expectEqual(@as(c.mz_bool, c.MZ_TRUE), c.fw_zip_writer_add_mem(
        zip,
        "OEBPS/tiny.bin",
        &tiny_entry,
        tiny_entry.len,
        c.MZ_NO_COMPRESSION,
    ));
}

fn internalZipAddDocuments(zip: *c.mz_zip_archive) !void {
    const def_comp: c.mz_uint = @bitCast(@as(c_int, c.MZ_DEFAULT_COMPRESSION));
    const mime = "application/epub+zip";
    try testing.expectEqual(@as(c.mz_bool, c.MZ_TRUE), c.fw_zip_writer_add_mem(
        zip,
        "mimetype",
        mime.ptr,
        mime.len,
        c.MZ_NO_COMPRESSION,
    ));
    const container_s = std.mem.span(k_container_xml);
    try testing.expectEqual(@as(c.mz_bool, c.MZ_TRUE), c.fw_zip_writer_add_mem(
        zip,
        "META-INF/container.xml",
        container_s.ptr,
        container_s.len,
        def_comp,
    ));
    const opf_s = std.mem.span(k_opf_xml);
    try testing.expectEqual(@as(c.mz_bool, c.MZ_TRUE), c.fw_zip_writer_add_mem(
        zip,
        "OEBPS/content.opf",
        opf_s.ptr,
        opf_s.len,
        def_comp,
    ));
    const ch_s = std.mem.span(k_chapter_xml);
    try testing.expectEqual(@as(c.mz_bool, c.MZ_TRUE), c.fw_zip_writer_add_mem(
        zip,
        "OEBPS/ch1.xhtml",
        ch_s.ptr,
        ch_s.len,
        def_comp,
    ));
}

fn internalBuildArchive() !void {
    var big: c.jof_memstore_t = .{ .buf = &s_fixture.big, .cap = s_fixture.big.len, .len = 0 };
    var edge: c.jof_memstore_t = .{ .buf = &s_fixture.edge, .cap = s_fixture.edge.len, .len = 0 };
    try internalBakeAtlas(k_big_w, k_big_h, @intCast(c.k_jof_codec_deflate), &big);
    try internalBakeAtlas(k_edge_w, k_edge_h, @intCast(c.k_jof_codec_raw), &edge);
    for (0..k_fig_bytes) |i| {
        s_fixture.figure[i] = @truncate((i * k_fig_pattern_stride) + k_fig_pattern_y_mul);
    }
    try internalPngBuild(k_imp_w, k_imp_h);

    var zip: c.mz_zip_archive = std.mem.zeroes(c.mz_zip_archive);
    try testing.expectEqual(@as(c.mz_bool, c.MZ_TRUE), c.fw_zip_writer_init_heap(&zip, 0, k_arc_cap));
    try internalZipAddDocuments(&zip);

    const def_comp: c.mz_uint = @bitCast(@as(c_int, c.MZ_DEFAULT_COMPRESSION));
    try testing.expectEqual(@as(c.mz_bool, c.MZ_TRUE), c.fw_zip_writer_add_mem(
        &zip,
        "OEBPS/big.rta",
        &s_fixture.big,
        big.len,
        c.MZ_NO_COMPRESSION,
    ));
    try testing.expectEqual(@as(c.mz_bool, c.MZ_TRUE), c.fw_zip_writer_add_mem(
        &zip,
        "OEBPS/edge.rta",
        &s_fixture.edge,
        edge.len,
        c.MZ_NO_COMPRESSION,
    ));
    try testing.expectEqual(@as(c.mz_bool, c.MZ_TRUE), c.fw_zip_writer_add_mem(
        &zip,
        "OEBPS/page1.png",
        &s_fixture.png,
        s_fixture.png_len,
        def_comp,
    ));
    try testing.expectEqual(@as(c.mz_bool, c.MZ_TRUE), c.fw_zip_writer_add_mem(
        &zip,
        "OEBPS/fig.png",
        &s_fixture.figure,
        s_fixture.figure.len,
        def_comp,
    ));
    try internalZipAddHostile(&zip);

    var heap: ?*anyopaque = null;
    var hsz: usize = 0;
    try testing.expectEqual(@as(c.mz_bool, c.MZ_TRUE), c.fw_zip_writer_finalize_heap_archive(&zip, &heap, &hsz));
    try testing.expect(heap != null and hsz <= k_arc_cap);
    const heap_bytes: [*]const u8 = @ptrCast(heap.?);
    @memcpy(s_fixture.archive[0..hsz], heap_bytes[0..hsz]);
    s_fixture.archive_size = hsz;
    c.fw_deflate_free(heap);
    _ = c.fw_zip_writer_end(&zip);
}

fn internalDirectRead(ctx: ?*anyopaque, offset: u64, buf: ?*anyopaque, len: u32, out_read: [*c]u32) callconv(.c) c.ra8_err_t {
    const s: *const BufSrc = @ptrCast(@alignCast(ctx.?));
    out_read.* = 0;
    if (offset >= @as(u64, s.size)) {
        return c.k_ra8_ok;
    }
    const avail: u64 = @as(u64, s.size) - offset;
    const n: usize = if (@as(u64, len) > avail) @intCast(avail) else @intCast(len);
    const dst: [*]u8 = @ptrCast(buf.?);
    const off: usize = @intCast(offset);
    @memcpy(dst[0..n], s.data[off .. off + n]);
    if (n > s_peak) {
        s_peak = n;
    }
    out_read.* = @intCast(n);
    return c.k_ra8_ok;
}

fn internalMakeStorage() c.fw_tile_cache_cfg_t {
    return .{
        .cell_mem = &s_fixture.cells,
        .cell_bytes = k_cell_bytes,
        .cell_count = k_cells,
        .meta = &s_fixture.meta,
        .keys = &s_fixture.keys,
        .dims = &s_fixture.dims,
        .buckets = &s_fixture.buckets,
        .bucket_count = k_buckets,
        .decode = null,
        .decode_ctx = null,
    };
}

fn internalInitBinder(binder: *epub.EpubTileBinder) !void {
    const storage = internalMakeStorage();
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), epub.epub_tile_binder_init(
        binder,
        &storage,
        &s_fixture.binder_scratch,
        s_fixture.binder_scratch.len,
    ));
}

fn internalVerifyTile(b: *epub.EpubTileBinder, image_id: u32, tx: u32, ty: u32, exp_w: u32, exp_h: u32) !void {
    var t: c.ra8_tile_t = std.mem.zeroes(c.ra8_tile_t);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), epub.epub_tile_binder_get(b, image_id, @intCast(tx), @intCast(ty), &t));
    try testing.expectEqual(@as(u16, @intCast(exp_w)), t.width);
    try testing.expectEqual(@as(u16, @intCast(exp_h)), t.height);
    for (0..exp_h) |r| {
        for (0..exp_w) |col| {
            const sx: u32 = (tx * k_tile) + @as(u32, @intCast(col));
            const sy: u32 = (ty * k_tile) + @as(u32, @intCast(r));
            try testing.expectEqual(internalPix(sx, sy), t.pixels.?[(r * exp_w) + col]);
        }
    }
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), epub.epub_tile_binder_put(b, t.pixels));
}

fn internalAssertBigAtlasGeometry(info: *const c.jof_info_t) !void {
    try testing.expectEqual(@as(u16, @intCast(k_big_w)), info.width);
    try testing.expectEqual(@as(u16, @intCast(k_big_h)), info.height);
    try testing.expectEqual(@as(u16, @intCast(k_big_w / k_tile)), info.tile_cols);
    try testing.expectEqual(@as(u16, @intCast(k_big_h / k_tile)), info.tile_rows);
    try testing.expectEqual(@as(u8, @intCast(c.k_jof_codec_deflate)), info.codec);
}

fn internalVerifyAllTiles(binder: *epub.EpubTileBinder, info: *const c.jof_info_t) !void {
    for (0..info.tile_rows) |ty| {
        for (0..info.tile_cols) |tx| {
            try internalVerifyTile(binder, k_id_big, @intCast(tx), @intCast(ty), k_tile, k_tile);
        }
    }
}

fn internalAssertCachePagedAndRehit(binder: *epub.EpubTileBinder, info: *const c.jof_info_t) !void {
    var hits: u32 = 0;
    var miss: u32 = 0;
    var evic: u32 = 0;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.fw_tile_cache_stats(@ptrCast(&binder.cache), &hits, &miss, &evic));
    try testing.expect(miss >= (@as(u32, info.tile_cols) * @as(u32, info.tile_rows)));
    try testing.expect(evic > 0);
    const hits_before = hits;
    try internalVerifyTile(binder, k_id_big, 0, 0, k_tile, k_tile);
    try internalVerifyTile(binder, k_id_big, 0, 0, k_tile, k_tile);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.fw_tile_cache_stats(@ptrCast(&binder.cache), &hits, null, null));
    try testing.expect(hits > hits_before);
}

test "epub tiles: page a deflate atlas through a tiny cache, bounded" {
    try internalBuildArchive();
    s_peak = 0;

    var src: BufSrc = .{ .data = &s_fixture.archive, .size = s_fixture.archive_size };
    const media: c.epub_stream_media_t = .{
        .read = internalDirectRead,
        .ctx = &src,
        .size = @intCast(s_fixture.archive_size),
    };
    s_book = std.mem.zeroes(c.epub_book_t);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_open_streamed(&media, "tiles.epub", &s_book));

    s_binder = std.mem.zeroes(epub.EpubTileBinder);
    try internalInitBinder(&s_binder);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), epub.epub_tile_binder_add(&s_binder, &s_book, "big.rta", k_id_big));

    var info: c.jof_info_t = std.mem.zeroes(c.jof_info_t);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), epub.epub_tile_binder_info(&s_binder, k_id_big, &info));
    try internalAssertBigAtlasGeometry(&info);

    s_peak = 0;
    try internalVerifyAllTiles(&s_binder, &info);

    const budget: usize = @as(usize, k_cells) * @as(usize, k_cell_bytes);
    try testing.expect((budget * 6) == (@as(usize, k_big_w) * @as(usize, k_big_h)));
    try testing.expect(s_peak <= @as(usize, k_scratch));

    try internalAssertCachePagedAndRehit(&s_binder, &info);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_close(&s_book));
}

test "epub tiles: clamped edge tiles (raw atlas)" {
    try internalBuildArchive();
    s_book = std.mem.zeroes(c.epub_book_t);
    const mem: c.epub_mem_media_t = .{ .data = &s_fixture.archive, .size = s_fixture.archive_size };
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_open(&mem, "tiles.epub", &s_book));

    s_binder = std.mem.zeroes(epub.EpubTileBinder);
    const storage = internalMakeStorage();
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), epub.epub_tile_binder_init(&s_binder, &storage, null, 0));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), epub.epub_tile_binder_add(&s_binder, &s_book, "edge.rta", k_id_edge));

    var info: c.jof_info_t = std.mem.zeroes(c.jof_info_t);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), epub.epub_tile_binder_info(&s_binder, k_id_edge, &info));
    try testing.expectEqual(@as(u16, 2), info.tile_cols);
    try testing.expectEqual(@as(u16, 2), info.tile_rows);
    try testing.expectEqual(@as(u8, @intCast(c.k_jof_codec_raw)), info.codec);

    const rem_w = k_edge_w - k_tile;
    const rem_h = k_edge_h - k_tile;
    try internalVerifyTile(&s_binder, k_id_edge, 0, 0, k_tile, k_tile);
    try internalVerifyTile(&s_binder, k_id_edge, 1, 0, rem_w, k_tile);
    try internalVerifyTile(&s_binder, k_id_edge, 0, 1, k_tile, rem_h);
    try internalVerifyTile(&s_binder, k_id_edge, 1, 1, rem_w, rem_h);

    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_close(&s_book));
}

fn internalImportErrorArms(binder: *epub.EpubTileBinder, book: *c.epub_book_t, base: *const epub.EpubAtlasImportCfg) !void {
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_not_found), epub.epub_tile_binder_import(binder, book, "missing.png", 40, base));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_not_supported), epub.epub_tile_binder_import(binder, book, "ch1.xhtml", 41, base));

    var small = base.*;
    small.max_width = 16;
    var fresh: c.jof_memstore_t = .{ .buf = &s_fixture.imported, .cap = s_fixture.imported.len, .len = 0 };
    small.store.sink_ctx = &fresh;
    small.store.pread_ctx = &fresh;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_size), epub.epub_tile_binder_import(binder, book, "page1.png", 42, &small));

    var tiny = base.*;
    var tinystore: c.jof_memstore_t = .{ .buf = &s_fixture.imported, .cap = k_tile_store_cap, .len = 0 };
    tiny.store.sink_ctx = &tinystore;
    tiny.store.pread_ctx = &tinystore;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_no_mem), epub.epub_tile_binder_import(binder, book, "page1.png", 43, &tiny));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), epub.epub_tile_binder_import(binder, book, "page1.png", 44, null));
}

test "epub tiles: import-time transcode (PNG entry -> atlas -> tiles)" {
    try internalBuildArchive();
    s_book = std.mem.zeroes(c.epub_book_t);
    const mem: c.epub_mem_media_t = .{ .data = &s_fixture.archive, .size = s_fixture.archive_size };
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_open(&mem, "tiles.epub", &s_book));

    s_binder = std.mem.zeroes(epub.EpubTileBinder);
    try internalInitBinder(&s_binder);

    s_fixture.import_store = .{ .buf = &s_fixture.imported, .cap = s_fixture.imported.len, .len = 0 };
    const cfg: epub.EpubAtlasImportCfg = .{
        .tile_w = @intCast(k_tile),
        .tile_h = @intCast(k_tile),
        .codec = @intCast(c.k_jof_codec_deflate),
        .max_width = @intCast(k_big_w),
        .max_height = @intCast(k_big_h),
        .work = &s_fixture.work,
        .work_cap = s_fixture.work.len,
        .webp_work = null,
        .webp_work_cap = 0,
        .store = .{
            .sink = c.jof_memstore_sink,
            .sink_ctx = &s_fixture.import_store,
            .pread = c.jof_memstore_pread,
            .pread_ctx = &s_fixture.import_store,
        },
    };
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), epub.epub_tile_binder_import(&s_binder, &s_book, "page1.png", k_id_imp, &cfg));
    try testing.expect(s_fixture.import_store.len > 0);

    var info: c.jof_info_t = std.mem.zeroes(c.jof_info_t);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), epub.epub_tile_binder_info(&s_binder, k_id_imp, &info));
    try testing.expectEqual(@as(u16, @intCast(k_imp_w)), info.width);
    try testing.expectEqual(@as(u16, @intCast(k_imp_h)), info.height);
    for (0..info.tile_rows) |ty_u| {
        for (0..info.tile_cols) |tx_u| {
            const tx: u32 = @intCast(tx_u);
            const ty: u32 = @intCast(ty_u);
            const x0 = tx * k_tile;
            const y0 = ty * k_tile;
            const tw = if ((k_imp_w - x0) < k_tile) (k_imp_w - x0) else k_tile;
            const th = if ((k_imp_h - y0) < k_tile) (k_imp_h - y0) else k_tile;
            try internalVerifyTile(&s_binder, k_id_imp, tx, ty, tw, th);
        }
    }

    try internalImportErrorArms(&s_binder, &s_book, &cfg);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_close(&s_book));
}

test "epub tiles: import classify + href-length arms" {
    try internalBuildArchive();
    s_book = std.mem.zeroes(c.epub_book_t);
    const mem: c.epub_mem_media_t = .{ .data = &s_fixture.archive, .size = s_fixture.archive_size };
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_open(&mem, "tiles.epub", &s_book));
    s_binder = std.mem.zeroes(epub.EpubTileBinder);
    try internalInitBinder(&s_binder);
    s_fixture.import_store = .{ .buf = &s_fixture.imported, .cap = s_fixture.imported.len, .len = 0 };
    const cfg: epub.EpubAtlasImportCfg = .{
        .tile_w = @intCast(k_tile),
        .tile_h = @intCast(k_tile),
        .codec = @intCast(c.k_jof_codec_deflate),
        .max_width = @intCast(k_big_w),
        .max_height = @intCast(k_big_h),
        .work = &s_fixture.work,
        .work_cap = s_fixture.work.len,
        .webp_work = null,
        .webp_work_cap = 0,
        .store = .{
            .sink = c.jof_memstore_sink,
            .sink_ctx = &s_fixture.import_store,
            .pread = c.jof_memstore_pread,
            .pread_ctx = &s_fixture.import_store,
        },
    };

    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_not_supported), epub.epub_tile_binder_import(&s_binder, &s_book, "mimetype", 45, &cfg));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_protocol_error), epub.epub_tile_binder_import(&s_binder, &s_book, "tiny.bin", 46, &cfg));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_arg), epub.epub_tile_binder_import(&s_binder, &s_book, "", 47, &cfg));
    var longp: [c.k_epub_max_path_len + 8]u8 = @splat('b');
    longp[longp.len - 1] = 0;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_arg), epub.epub_tile_binder_import(&s_binder, &s_book, &longp, 48, &cfg));

    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_close(&s_book));
}

test "epub tiles: import passthrough (stored atlas registers in place)" {
    try internalBuildArchive();
    s_book = std.mem.zeroes(c.epub_book_t);
    const mem: c.epub_mem_media_t = .{ .data = &s_fixture.archive, .size = s_fixture.archive_size };
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_open(&mem, "tiles.epub", &s_book));

    s_binder = std.mem.zeroes(epub.EpubTileBinder);
    try internalInitBinder(&s_binder);
    s_fixture.import_store = .{ .buf = &s_fixture.imported, .cap = s_fixture.imported.len, .len = 0 };
    const cfg: epub.EpubAtlasImportCfg = .{
        .tile_w = @intCast(k_tile),
        .tile_h = @intCast(k_tile),
        .codec = @intCast(c.k_jof_codec_deflate),
        .max_width = @intCast(k_big_w),
        .max_height = @intCast(k_big_h),
        .work = &s_fixture.work,
        .work_cap = s_fixture.work.len,
        .webp_work = null,
        .webp_work_cap = 0,
        .store = .{
            .sink = c.jof_memstore_sink,
            .sink_ctx = &s_fixture.import_store,
            .pread = c.jof_memstore_pread,
            .pread_ctx = &s_fixture.import_store,
        },
    };
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), epub.epub_tile_binder_import(&s_binder, &s_book, "big.rta", k_id_big, &cfg));
    try testing.expectEqual(@as(usize, 0), s_fixture.import_store.len);
    try internalVerifyTile(&s_binder, k_id_big, 0, 0, k_tile, k_tile);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_validation_failed), epub.epub_tile_binder_import(&s_binder, &s_book, "bad.rta", 50, &cfg));

    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_close(&s_book));
}

fn internalAddArgGuards(binder: *epub.EpubTileBinder, book: *c.epub_book_t) !void {
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), epub.epub_tile_binder_add(null, book, "big.rta", 1));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), epub.epub_tile_binder_add(binder, null, "big.rta", 1));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), epub.epub_tile_binder_add(binder, book, null, 1));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_arg), epub.epub_tile_binder_add(binder, book, "", 1));
    var longp: [c.k_epub_max_path_len + 8]u8 = @splat('a');
    longp[longp.len - 1] = 0;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_arg), epub.epub_tile_binder_add(binder, book, &longp, 1));
}

test "epub tiles: binder guards + bad entries" {
    try internalBuildArchive();
    s_book = std.mem.zeroes(c.epub_book_t);
    const mem: c.epub_mem_media_t = .{ .data = &s_fixture.archive, .size = s_fixture.archive_size };
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_open(&mem, "tiles.epub", &s_book));

    s_binder = std.mem.zeroes(epub.EpubTileBinder);
    const storage = internalMakeStorage();

    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), epub.epub_tile_binder_init(null, &storage, null, 0));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), epub.epub_tile_binder_init(&s_binder, null, null, 0));
    try internalInitBinder(&s_binder);

    try internalAddArgGuards(&s_binder, &s_book);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_not_supported), epub.epub_tile_binder_add(&s_binder, &s_book, "fig.png", 9));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), epub.epub_tile_binder_add(&s_binder, &s_book, "big.rta", k_id_big));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_size), epub.epub_tile_binder_add(&s_binder, &s_book, "mimetype", 7));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_validation_failed), epub.epub_tile_binder_add(&s_binder, &s_book, "bad.rta", 8));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_arg), epub.epub_tile_binder_add(&s_binder, &s_book, "edge.rta", k_id_big));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), epub.epub_tile_binder_add_ext(&s_binder, null, null, 64, 60));

    for (1..epub.k_epub_tile_max_sources) |i| {
        try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), epub.epub_tile_binder_add(&s_binder, &s_book, "edge.rta", @intCast(100 + i)));
    }
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_no_mem), epub.epub_tile_binder_add(&s_binder, &s_book, "edge.rta", 200));

    var info: c.jof_info_t = std.mem.zeroes(c.jof_info_t);
    var t: c.ra8_tile_t = std.mem.zeroes(c.ra8_tile_t);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), epub.epub_tile_binder_info(null, k_id_big, &info));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), epub.epub_tile_binder_info(&s_binder, k_id_big, null));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_not_found), epub.epub_tile_binder_info(&s_binder, 999, &info));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), epub.epub_tile_binder_get(null, k_id_big, 0, 0, &t));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), epub.epub_tile_binder_get(&s_binder, k_id_big, 0, 0, null));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_not_found), epub.epub_tile_binder_get(&s_binder, 999, 0, 0, &t));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_out_of_range), epub.epub_tile_binder_get(&s_binder, k_id_big, @intCast(k_big_w), 0, &t));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_out_of_range), epub.epub_tile_binder_get(&s_binder, k_id_big, 0, @intCast(k_big_h), &t));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), epub.epub_tile_binder_put(null, &s_fixture.cells));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), epub.epub_tile_binder_put(&s_binder, null));

    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_close(&s_book));
}

test "epub tiles: real reflow <img> loader" {
    try internalBuildArchive();
    s_book = std.mem.zeroes(c.epub_book_t);
    const mem: c.epub_mem_media_t = .{ .data = &s_fixture.archive, .size = s_fixture.archive_size };
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_open(&mem, "tiles.epub", &s_book));

    const as_loader: c.reflow_image_loader_fn = epub.epub_reflow_img_load;
    try testing.expect(as_loader != null);

    var ld: epub.EpubImgLoader = .{
        .book = &s_book,
        .scratch = &s_fixture.loader_scratch,
        .scratch_cap = k_ldr_cap,
    };
    var bytes: [*c]const u8 = null;
    var blen: usize = 0;

    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), epub.epub_reflow_img_load(&ld, "fig.png", "fig.png".len, &bytes, &blen));
    try testing.expectEqual(k_fig_bytes, blen);
    try testing.expectEqualSlices(u8, s_fixture.figure[0..blen], bytes[0..blen]);

    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_no_mem), epub.epub_reflow_img_load(&ld, "big.rta", "big.rta".len, &bytes, &blen));
    try testing.expectEqual(@as(usize, 0), blen);

    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_not_found), epub.epub_reflow_img_load(&ld, "nope.png", "nope.png".len, &bytes, &blen));

    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), epub.epub_reflow_img_load(null, "fig.png", 7, &bytes, &blen));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), epub.epub_reflow_img_load(&ld, null, 7, &bytes, &blen));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), epub.epub_reflow_img_load(&ld, "fig.png", 7, null, &blen));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), epub.epub_reflow_img_load(&ld, "fig.png", 7, &bytes, null));

    var bad = ld;
    bad.book = null;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_arg), epub.epub_reflow_img_load(&bad, "fig.png", 7, &bytes, &blen));
    bad = ld;
    bad.scratch = null;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_arg), epub.epub_reflow_img_load(&bad, "fig.png", 7, &bytes, &blen));
    bad = ld;
    bad.scratch_cap = 0;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_arg), epub.epub_reflow_img_load(&bad, "fig.png", 7, &bytes, &blen));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_arg), epub.epub_reflow_img_load(&ld, "fig.png", 0, &bytes, &blen));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_arg), epub.epub_reflow_img_load(&ld, "fig.png", c.k_epub_max_path_len, &bytes, &blen));

    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_close(&s_book));
}
