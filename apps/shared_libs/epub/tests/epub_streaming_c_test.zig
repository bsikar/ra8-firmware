//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Bounded-RAM streaming invariants for `epub_open_streamed` (`test_epub_streaming.c`).

const std = @import("std");
const testing = std.testing;
const c = @import("c");

const k_epub_filler_stride: usize = 31;
const k_epub_entry_bytes: u64 = 100;

const k_frame_bytes: usize = 4096;
const k_frames: usize = 4;
const k_buckets: usize = 16;
const k_filler_bytes: usize = 512 * 1024;
const k_arc_cap: usize = 640 * 1024;
const k_budget_ratio: usize = 8;
const k_churn: u64 = 96;
const k_churn_stride: u64 = 4099;
const k_chapter_max: usize = 2048;
const k_cover_max: usize = 64;
const k_span_probe: usize = 40;

var s_archive: [k_arc_cap]u8 = undefined;
var s_archive_size: usize = 0;
var s_filler: [k_filler_bytes]u8 = undefined;
var s_frames: [k_frames * k_frame_bytes]u8 = undefined;
var s_meta: [k_frames]c.ra8_vmem_frame_t = undefined;
var s_keys: [k_frames]c.ra8_vmem_key_t = undefined;
var s_buckets: [k_buckets]i32 = undefined;
var s_storage_bytes: u64 = 0;

const s_container =
    "<?xml version=\"1.0\"?>" ++
    "<container version=\"1.0\"" ++
    " xmlns=\"urn:oasis:names:tc:opendocument:xmlns:container\">" ++
    "<rootfiles><rootfile full-path=\"OEBPS/content.opf\"" ++
    " media-type=\"application/oebps-package+xml\"/>" ++
    "</rootfiles></container>";

const s_opf =
    "<?xml version=\"1.0\"?><package xmlns=\"http://www.idpf.org/2007/opf\"" ++
    " version=\"3.0\" unique-identifier=\"id\">" ++
    "<metadata xmlns:dc=\"http://purl.org/dc/elements/1.1/\">" ++
    "<dc:title>Streaming Test Book</dc:title><dc:creator>RA8</dc:creator>" ++
    "<dc:language>en</dc:language><dc:identifier id=\"id\">urn:stream:1</dc:identifier></metadata>" ++
    "<manifest>" ++
    "<item id=\"cover\" href=\"cover.png\" media-type=\"image/png\" properties=\"cover-image\"/>" ++
    "<item id=\"ch1\" href=\"ch1.xhtml\" media-type=\"application/xhtml+xml\"/>" ++
    "<item id=\"ch2\" href=\"ch2.xhtml\" media-type=\"application/xhtml+xml\"/>" ++
    "<item id=\"ch3\" href=\"ch3.xhtml\" media-type=\"application/xhtml+xml\"/>" ++
    "<item id=\"ch4\" href=\"ch4.xhtml\" media-type=\"application/xhtml+xml\"/>" ++
    "</manifest>" ++
    "<spine><itemref idref=\"ch1\"/><itemref idref=\"ch2\"/>" ++
    "<itemref idref=\"ch3\"/><itemref idref=\"ch4\"/></spine></package>";

const s_chapters = [_][]const u8{
    "<?xml version=\"1.0\"?><html><body><p>ALPHA chapter one.</p></body></html>",
    "<?xml version=\"1.0\"?><html><body><p>BRAVO chapter two.</p></body></html>",
    "<?xml version=\"1.0\"?><html><body><p>CHARLIE chapter three.</p></body></html>",
    "<?xml version=\"1.0\"?><html><body><p>DELTA chapter four.</p></body></html>",
};
const s_cover = "COVER-IMAGE-BYTES";

fn defaultCompression() c.mz_uint {
    return @bitCast(@as(c_int, c.MZ_DEFAULT_COMPRESSION));
}

fn esbVmemCfg(loader_ctx: ?*anyopaque) c.ra8_vmem_cfg_t {
    var cfg: c.ra8_vmem_cfg_t = std.mem.zeroes(c.ra8_vmem_cfg_t);
    cfg.frame_mem = &s_frames;
    cfg.frame_bytes = k_frame_bytes;
    cfg.frame_count = k_frames;
    cfg.meta = &s_meta;
    cfg.keys = &s_keys;
    cfg.buckets = &s_buckets;
    cfg.bucket_count = k_buckets;
    cfg.loader = c.ra8_vsource_loader;
    cfg.loader_ctx = loader_ctx;
    return cfg;
}

fn ensureBigEpub() !void {
    if (s_archive_size != 0) return;
    for (0..k_filler_bytes) |i| {
        s_filler[i] = @truncate((i * k_epub_filler_stride) + (i >> 3));
    }
    var zip: c.mz_zip_archive = std.mem.zeroes(c.mz_zip_archive);
    try testing.expectEqual(@as(c.mz_bool, c.MZ_TRUE), c.mz_zip_writer_init_heap(&zip, 0, k_arc_cap));

    const mimetype = "application/epub+zip";
    try testing.expectEqual(
        @as(c.mz_bool, c.MZ_TRUE),
        c.mz_zip_writer_add_mem(&zip, "mimetype", mimetype.ptr, mimetype.len, @intCast(c.MZ_NO_COMPRESSION)),
    );
    try testing.expectEqual(
        @as(c.mz_bool, c.MZ_TRUE),
        c.mz_zip_writer_add_mem(&zip, "META-INF/container.xml", s_container.ptr, s_container.len, defaultCompression()),
    );
    try testing.expectEqual(
        @as(c.mz_bool, c.MZ_TRUE),
        c.mz_zip_writer_add_mem(&zip, "OEBPS/content.opf", s_opf.ptr, s_opf.len, defaultCompression()),
    );
    try testing.expectEqual(
        @as(c.mz_bool, c.MZ_TRUE),
        c.mz_zip_writer_add_mem(&zip, "OEBPS/cover.png", s_cover.ptr, s_cover.len, defaultCompression()),
    );
    const ch_paths = [_][:0]const u8{
        "OEBPS/ch1.xhtml",
        "OEBPS/ch2.xhtml",
        "OEBPS/ch3.xhtml",
        "OEBPS/ch4.xhtml",
    };
    for (ch_paths, 0..) |path, index| {
        try testing.expectEqual(
            @as(c.mz_bool, c.MZ_TRUE),
            c.mz_zip_writer_add_mem(&zip, path.ptr, s_chapters[index].ptr, s_chapters[index].len, defaultCompression()),
        );
    }
    try testing.expectEqual(
        @as(c.mz_bool, c.MZ_TRUE),
        c.mz_zip_writer_add_mem(&zip, "OEBPS/filler.bin", &s_filler, k_filler_bytes, @intCast(c.MZ_NO_COMPRESSION)),
    );

    var heap: ?*anyopaque = null;
    var hsz: usize = 0;
    try testing.expectEqual(@as(c.mz_bool, c.MZ_TRUE), c.mz_zip_writer_finalize_heap_archive(&zip, &heap, &hsz));
    try testing.expect(heap != null and hsz > k_filler_bytes and hsz <= s_archive.len);
    const heap_bytes: [*]const u8 = @ptrCast(heap.?);
    @memcpy(s_archive[0..hsz], heap_bytes[0..hsz]);
    s_archive_size = hsz;
    c.mz_free(heap);
    _ = c.mz_zip_writer_end(&zip);
}

fn countValidFrames() u32 {
    var live: u32 = 0;
    for (0..k_frames) |i| {
        if (s_meta[i].valid != 0) live += 1;
    }
    return live;
}

fn storageRead(ctx: ?*anyopaque, offset: u64, buf: [*c]u8, len: u32) callconv(.c) c.ra8_err_t {
    _ = ctx;
    const off: usize = @intCast(offset);
    @memcpy(buf[0..len], s_archive[off..][0..len]);
    s_storage_bytes += len;
    return c.k_ra8_ok;
}

const BufSrc = struct {
    data: [*]const u8,
    size: usize,
};

var s_direct_bytes: u64 = 0;
var s_direct_peak: usize = 0;

fn directRead(
    ctx: ?*anyopaque,
    offset: u64,
    buf: ?*anyopaque,
    len: u32,
    out_read: [*c]u32,
) callconv(.c) c.ra8_err_t {
    const s: *const BufSrc = @ptrCast(@alignCast(ctx.?));
    out_read.* = 0;
    if (offset >= s.size) {
        return c.k_ra8_ok;
    }
    const avail: u64 = @as(u64, s.size) - offset;
    const n: usize = if (@as(u64, len) > avail) @intCast(avail) else len;
    const dst: [*]u8 = @ptrCast(buf.?);
    const off: usize = @intCast(offset);
    @memcpy(dst[0..n], s.data[off..][0..n]);
    s_direct_bytes += n;
    if (n > s_direct_peak) s_direct_peak = n;
    out_read.* = @intCast(n);
    return c.k_ra8_ok;
}

fn assertChapters(book: *c.epub_book_t) !void {
    const markers = [_][]const u8{ "ALPHA", "BRAVO", "CHARLIE", "DELTA" };
    for (0..4) |i| {
        var chbuf: [k_chapter_max]u8 = @splat(0);
        var got: usize = 0;
        try testing.expectEqual(
            @as(c.ra8_err_t, c.k_ra8_ok),
            c.epub_load_chapter(book, @intCast(i), &chbuf, chbuf.len - 1, &got),
        );
        try testing.expect(got > 0);
        try testing.expect(std.mem.indexOf(u8, chbuf[0..got], markers[i]) != null);
    }
}

fn streamCheckSameSpine(book: *c.epub_book_t, resident: *c.epub_book_t, count: *u16) !void {
    var cs: u16 = 0;
    var cr: u16 = 0;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_get_chapter_count(book, &cs));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_get_chapter_count(resident, &cr));
    try testing.expectEqual(@as(u16, 4), cs);
    try testing.expectEqual(cr, cs);

    var ms: c.epub_metadata_t = std.mem.zeroes(c.epub_metadata_t);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_get_metadata(book, &ms));
    try testing.expectEqualStrings("Streaming Test Book", std.mem.sliceTo(ms.title, 0));
    count.* = cs;
}

fn streamCheckChaptersIdentical(book: *c.epub_book_t, resident: *c.epub_book_t, count: u16) !void {
    for (0..count) |i| {
        var a: [k_chapter_max]u8 = @splat(0);
        var b: [k_chapter_max]u8 = @splat(0);
        var ga: usize = 0;
        var gb: usize = 0;
        try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_load_chapter(book, @intCast(i), &a, a.len, &ga));
        try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_load_chapter(resident, @intCast(i), &b, b.len, &gb));
        try testing.expectEqual(gb, ga);
        try testing.expectEqualSlices(u8, a[0..ga], b[0..ga]);
    }
}

fn streamCheckDirectIoBounded() !void {
    try testing.expect(s_direct_bytes < k_filler_bytes);
    try testing.expect(s_direct_peak <= k_frame_bytes * 16);
    try testing.expect((k_frame_bytes * 16) < s_archive_size);
}

test "epub stream: direct callback == resident parse, no whole-file read" {
    try ensureBigEpub();
    s_direct_bytes = 0;
    s_direct_peak = 0;

    var resident: c.epub_book_t = std.mem.zeroes(c.epub_book_t);
    const mem: c.epub_mem_media_t = .{ .data = &s_archive, .size = s_archive_size };
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_open(&mem, "big.epub", &resident));

    var src: BufSrc = .{ .data = &s_archive, .size = s_archive_size };
    var media: c.epub_stream_media_t = .{
        .read = directRead,
        .ctx = &src,
        .size = @intCast(s_archive_size),
    };
    var book: c.epub_book_t = std.mem.zeroes(c.epub_book_t);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_open_streamed(&media, "big.epub", &book));
    try testing.expectEqual(@as(u8, 1), book.in_use);
    try testing.expect(book.zip_bytes == null);

    var cs: u16 = 0;
    try streamCheckSameSpine(&book, &resident, &cs);
    try streamCheckChaptersIdentical(&book, &resident, cs);
    try assertChapters(&book);
    try streamCheckDirectIoBounded();

    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_close(&book));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_close(&resident));
}

fn streamCheckBoundedInvariant(vm: *c.ra8_vmem_t) !void {
    try testing.expect(countValidFrames() <= k_frames);
    const budget: usize = k_frames * k_frame_bytes;
    try testing.expect((budget * k_budget_ratio) <= s_archive_size);
    try testing.expect(s_storage_bytes < k_filler_bytes);
    var hits: u32 = 0;
    var miss: u32 = 0;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_vmem_stats(vm, &hits, &miss, null));
    try testing.expect(hits > 0);
    try testing.expect(miss > 0);
}

fn streamCheckChurn(vm: *c.ra8_vmem_t, st: *c.ra8_vmem_stream_t) !void {
    var evic_before: u32 = 0;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_vmem_stats(vm, null, null, &evic_before));
    for (0..k_churn) |i| {
        const off: u64 = (@as(u64, i) * k_churn_stride) % @as(u64, s_archive_size);
        var one: u8 = 0;
        var got: u32 = 0;
        try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_vmem_stream_read_checked(st, off, &one, 1, &got));
        try testing.expectEqual(@as(u32, 1), got);
        try testing.expectEqual(s_archive[@intCast(off)], one);
        try testing.expect(countValidFrames() <= k_frames);
    }
    var evic_after: u32 = 0;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_vmem_stats(vm, null, null, &evic_after));
    try testing.expect(evic_after > evic_before);
}

fn streamCheckSpan(st: *c.ra8_vmem_stream_t) !void {
    const span_off: u64 = k_frame_bytes - 10;
    var span: [k_span_probe]u8 = @splat(0);
    var span_got: u32 = 0;
    try testing.expectEqual(
        @as(c.ra8_err_t, c.k_ra8_ok),
        c.ra8_vmem_stream_read_checked(st, span_off, &span, k_span_probe, &span_got),
    );
    try testing.expectEqual(@as(u32, k_span_probe), span_got);
    try testing.expectEqualSlices(u8, s_archive[@intCast(span_off)..][0..k_span_probe], &span);
}

test "epub stream: bounded residency through ra8_vmem page cache" {
    try ensureBigEpub();
    s_storage_bytes = 0;
    @memset(std.mem.sliceAsBytes(&s_meta), 0);

    var vs: c.ra8_vsource_t = std.mem.zeroes(c.ra8_vsource_t);
    var objs: [1]c.ra8_vsource_obj_t = std.mem.zeroes([1]c.ra8_vsource_obj_t);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_vsource_init(&vs, &objs, 1));
    var obj: u32 = 0;
    try testing.expectEqual(
        @as(c.ra8_err_t, c.k_ra8_ok),
        c.ra8_vsource_add_paged(&vs, storageRead, null, 0, @intCast(s_archive_size), &obj),
    );
    var vm: c.ra8_vmem_t = std.mem.zeroes(c.ra8_vmem_t);
    const cfg = esbVmemCfg(&vs);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_vmem_init(&vm, &cfg));
    var st: c.ra8_vmem_stream_t = std.mem.zeroes(c.ra8_vmem_stream_t);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_vmem_stream_init(&st, &vm, obj, @intCast(s_archive_size)));

    var media: c.epub_stream_media_t = .{
        .read = c.ra8_vmem_stream_read,
        .ctx = &st,
        .size = @intCast(s_archive_size),
    };
    var book: c.epub_book_t = std.mem.zeroes(c.epub_book_t);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_open_streamed(&media, "big.epub", &book));
    try testing.expectEqual(@as(u8, 1), book.in_use);

    var chapters: u16 = 0;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_get_chapter_count(&book, &chapters));
    try testing.expectEqual(@as(u16, 4), chapters);
    try assertChapters(&book);

    var cover: [k_cover_max]u8 = @splat(0);
    var cover_got: usize = 0;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_get_resource(&book, "cover.png", &cover, cover.len, &cover_got));
    try testing.expectEqual(s_cover.len, cover_got);
    try testing.expectEqualSlices(u8, s_cover, cover[0..cover_got]);

    try streamCheckBoundedInvariant(&vm);
    try streamCheckChurn(&vm, &st);
    try streamCheckSpan(&st);

    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_close(&book));
}

test "epub stream: open argument guards" {
    try ensureBigEpub();
    var book: c.epub_book_t = std.mem.zeroes(c.epub_book_t);
    var src: BufSrc = .{ .data = &s_archive, .size = s_archive_size };
    var good: c.epub_stream_media_t = .{
        .read = directRead,
        .ctx = &src,
        .size = @intCast(s_archive_size),
    };

    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.epub_open_streamed(null, "x", &book));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.epub_open_streamed(&good, "x", null));

    var no_read: c.epub_stream_media_t = .{
        .read = null,
        .ctx = &src,
        .size = @intCast(s_archive_size),
    };
    var no_size: c.epub_stream_media_t = .{
        .read = directRead,
        .ctx = &src,
        .size = 0,
    };
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_arg), c.epub_open_streamed(&no_read, "x", &book));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_arg), c.epub_open_streamed(&no_size, "x", &book));

    const k_junk = "this is definitely not a zip archive header at all\x00";
    var jsrc: BufSrc = .{ .data = k_junk, .size = k_junk.len };
    var junk: c.epub_stream_media_t = .{
        .read = directRead,
        .ctx = &jsrc,
        .size = k_junk.len,
    };
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_validation_failed), c.epub_open_streamed(&junk, "x", &book));
    try testing.expectEqual(@as(u8, 0), book.in_use);
}

test "ra8_vmem_stream: init + read guards" {
    var st: c.ra8_vmem_stream_t = std.mem.zeroes(c.ra8_vmem_stream_t);
    var vm: c.ra8_vmem_t = std.mem.zeroes(c.ra8_vmem_t);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.ra8_vmem_stream_init(null, &vm, 0, 1));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.ra8_vmem_stream_init(&st, null, 0, 1));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_size), c.ra8_vmem_stream_init(&st, &vm, 0, 0));

    var buf: [4]u8 = @splat(0);
    var got: u32 = 1;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.ra8_vmem_stream_read(null, 0, &buf, buf.len, &got));
    try testing.expectEqual(@as(u32, 0), got);

    var bound: c.ra8_vmem_stream_t = .{
        .vm = &vm,
        .object_id = 0,
        .frame_bytes = k_frame_bytes,
        .size = k_epub_entry_bytes,
    };
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.ra8_vmem_stream_read(&bound, 0, null, buf.len, &got));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_size), c.ra8_vmem_stream_read(&bound, 0, &buf, 0, &got));
    got = 1;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_vmem_stream_read(&bound, 100, &buf, buf.len, &got));
    try testing.expectEqual(@as(u32, 0), got);

    var unbound: c.ra8_vmem_stream_t = .{
        .vm = &vm,
        .object_id = 0,
        .frame_bytes = 0,
        .size = k_epub_entry_bytes,
    };
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_state), c.ra8_vmem_stream_read(&unbound, 0, &buf, buf.len, &got));
}
