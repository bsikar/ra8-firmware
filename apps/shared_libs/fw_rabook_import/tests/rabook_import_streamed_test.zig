//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Streamed-open gate tests for rabook_import_compile_adapter.

const std = @import("std");
const testing = std.testing;
const fw_core = @import("fw_core");
const fw_fs = @import("fw_fs");
const fw_book = @import("fw_book");
const fw_mem = @import("fw_mem");
const fw_imgdec = @import("fw_imgdec");
const fx = @import("rabook_parity_fixtures");

const FsFormatOpts = extern struct {
    type: u8 = 0,
    label: ?[*:0]const u8 = null,
    sectors_per_cluster: u8 = 0,
};

extern fn ra8_fs_format(backend: ?*const fw_fs.Backend, opts: ?*const FsFormatOpts) callconv(.c) fw_core.err.ra8_err_t;
const rabook_compile = @import("fw_rabook_compile");
const rabook_import = @import("fw_rabook_import");

const k_mz_true: c_int = 1;
const k_mz_no_compression: c_uint = 0;
const k_mz_default_compression: c_uint = @bitCast(@as(c_int, -1));

const MzZipArchive = extern struct {
    m_archive_size: u64,
    m_central_directory_file_ofs: u64,
    m_total_files: c_uint,
    m_zip_mode: c_int,
    m_zip_type: c_int,
    m_last_error: c_int,
    m_file_offset_alignment: u64,
    m_pAlloc: ?*const anyopaque,
    m_pFree: ?*const anyopaque,
    m_pRealloc: ?*const anyopaque,
    m_pAlloc_opaque: ?*anyopaque,
    m_pRead: ?*const anyopaque,
    m_pWrite: ?*const anyopaque,
    m_pNeeds_keepalive: ?*const anyopaque,
    m_pIO_opaque: ?*anyopaque,
    m_pState: ?*anyopaque,
};

extern fn fw_zip_writer_init_heap(pZip: *MzZipArchive, size_to_reserve_at_beginning: usize, initial_allocation_size: usize) callconv(.c) c_int;
extern fn fw_zip_writer_add_mem(pZip: *MzZipArchive, pArchive_name: [*:0]const u8, pBuf: *const anyopaque, buf_size: usize, level_and_flags: c_uint) callconv(.c) c_int;
extern fn fw_zip_writer_finalize_heap_archive(pZip: *MzZipArchive, ppBuf: *?*anyopaque, pSize: *usize) callconv(.c) c_int;
extern fn fw_zip_writer_end(pZip: *MzZipArchive) callconv(.c) c_int;
extern fn fw_deflate_free(p: ?*anyopaque) callconv(.c) void;

const k_t_filler_stride: u8 = 31;

const k_st_disk_block_size: u32 = 512;
const k_st_disk_blocks: u32 = 8192;
const k_st_filler_bytes: usize = 384 * 1024;
const k_st_arc_cap: usize = 512 * 1024;
const k_st_legacy_load_cap: usize = 128 * 1024;
const k_st_budget_ratio: usize = 64;
const k_st_readback_cap: usize = 16 * 1024;

const k_st_cache_frame_bytes: usize = 1024;
const k_st_cache_frames: usize = 4;
const k_st_cache_buckets: usize = 16;

const k_st_chapter_cap: usize = 8;
const k_st_node_cap: usize = 256;
const k_st_attr_cap: usize = 64;
const k_st_style_cap: usize = 4;
const k_st_image_cap: usize = 8;
const k_st_string_cap: usize = 8 * 1024;
const k_st_imgpool_cap: usize = 8 * 1024;
const k_st_out_cap: usize = 16 * 1024;
const k_st_xhtml_cap: usize = 16 * 1024;
const k_st_imgraw_cap: usize = 8 * 1024;
const k_st_arena_cap: usize = 8 * 1024;
const k_st_gray_cap: usize = 8 * 1024;
const k_st_css_cap: usize = 16 * 1024;

const k_st_bpb_rsvd_off: usize = 14;
const k_st_bpb_nfats_off: usize = 16;
const k_st_bpb_spf_off: usize = 22;
const k_st_clus2_ent: usize = 4;
const k_st_offdisk_clus: u32 = 0xF000;
const k_st_byte_shift: u5 = 8;
const k_st_byte_mask: u32 = 0xFF;

const MemDisk = struct {
    bytes: ?[*]u8 = null,
    block_count: u32 = 0,
};

var s_disk: MemDisk = .{};
var s_disk_bytes: [k_st_disk_blocks * k_st_disk_block_size]u8 = @splat(0);
var s_arc: [k_st_arc_cap]u8 = @splat(0);
var s_arc_size: usize = 0;
var s_readback: [k_st_readback_cap]u8 = @splat(0);
var s_filler: [k_st_filler_bytes]u8 = @splat(0);

fn internalLogSink(ctx: ?*anyopaque, byte: u8) callconv(.c) void {
    _ = ctx;
    _ = byte;
}

fn internalMemRead(ctx: ?*anyopaque, lba: u64, count: u32, buf: [*]u8) callconv(.c) fw_core.err.ra8_err_t {
    const disk: *MemDisk = @ptrCast(@alignCast(ctx.?));
    if (lba + count > disk.block_count) return fw_core.err.k_ra8_err_out_of_range;
    const off: usize = @as(usize, @intCast(lba)) * k_st_disk_block_size;
    const len: usize = @as(usize, count) * k_st_disk_block_size;
    @memcpy(buf[0..len], disk.bytes.?[off..][0..len]);
    return fw_core.err.k_ra8_ok;
}

fn internalMemWrite(ctx: ?*anyopaque, lba: u64, count: u32, buf: [*]const u8) callconv(.c) fw_core.err.ra8_err_t {
    const disk: *MemDisk = @ptrCast(@alignCast(ctx.?));
    if (lba + count > disk.block_count) return fw_core.err.k_ra8_err_out_of_range;
    const off: usize = @as(usize, @intCast(lba)) * k_st_disk_block_size;
    const len: usize = @as(usize, count) * k_st_disk_block_size;
    @memcpy(disk.bytes.?[off..][0..len], buf[0..len]);
    return fw_core.err.k_ra8_ok;
}

fn internalMemCapacity(ctx: ?*anyopaque, block_count: [*c]u64, block_size: [*c]u32) callconv(.c) fw_core.err.ra8_err_t {
    const disk: *MemDisk = @ptrCast(@alignCast(ctx.?));
    block_count.* = disk.block_count;
    block_size.* = k_st_disk_block_size;
    return fw_core.err.k_ra8_ok;
}

const s_backend = fw_fs.Backend{
    .read_block = internalMemRead,
    .write_block = internalMemWrite,
    .get_capacity = internalMemCapacity,
    .ctx = &s_disk,
};

fn internalFreshVolumeSeeded(src_path: [*:0]const u8, bytes: [*]const u8, len: u32) !*fw_fs.Mount {
    @memset(&s_disk_bytes, 0);
    s_disk.block_count = k_st_disk_blocks;
    s_disk.bytes = &s_disk_bytes;

    var opts = std.mem.zeroes(FsFormatOpts);
    opts.type = fw_fs.fs_type_fat16;
    opts.label = "STREAM";
    try testing.expectEqual(fw_core.err.k_ra8_ok, ra8_fs_format(&s_backend, &opts));

    var mount: ?*fw_fs.Mount = null;
    try testing.expectEqual(fw_core.err.k_ra8_ok, fw_fs.abi.ra8_fs_mount(&s_backend, &mount));
    try testing.expectEqual(fw_core.err.k_ra8_ok, fw_fs.abi.ra8_fs_write_file(mount, src_path, bytes, len));
    return mount.?;
}

fn internalTeardown(mount: *fw_fs.Mount) !void {
    try testing.expectEqual(fw_core.err.k_ra8_ok, fw_fs.abi.ra8_fs_unmount(mount));
    s_disk.bytes = null;
}

fn internalBuildBigEpub() !void {
    const container =
        "<?xml version=\"1.0\"?>" ++
        "<container version=\"1.0\"" ++
        " xmlns=\"urn:oasis:names:tc:opendocument:xmlns:container\">" ++
        "<rootfiles><rootfile full-path=\"OEBPS/content.opf\"" ++
        " media-type=\"application/oebps-package+xml\"/>" ++
        "</rootfiles></container>";
    const opf =
        "<?xml version=\"1.0\"?><package xmlns=\"http://www.idpf.org/2007/opf\"" ++
        " version=\"3.0\" unique-identifier=\"id\">" ++
        "<metadata xmlns:dc=\"http://purl.org/dc/elements/1.1/\">" ++
        "<dc:title>Streaming Import Book</dc:title><dc:creator>RA8</dc:creator>" ++
        "<dc:language>en</dc:language><dc:identifier id=\"id\">urn:stream:230</dc:identifier>" ++
        "</metadata><manifest>" ++
        "<item id=\"ch1\" href=\"ch1.xhtml\" media-type=\"application/xhtml+xml\"/>" ++
        "<item id=\"ch2\" href=\"ch2.xhtml\" media-type=\"application/xhtml+xml\"/>" ++
        "<item id=\"ch3\" href=\"ch3.xhtml\" media-type=\"application/xhtml+xml\"/>" ++
        "<item id=\"ch4\" href=\"ch4.xhtml\" media-type=\"application/xhtml+xml\"/>" ++
        "</manifest><spine><itemref idref=\"ch1\"/><itemref idref=\"ch2\"/>" ++
        "<itemref idref=\"ch3\"/><itemref idref=\"ch4\"/></spine></package>";
    const chapters = [_][]const u8{
        "<?xml version=\"1.0\"?><html><body><p>ALPHA chapter one.</p></body></html>",
        "<?xml version=\"1.0\"?><html><body><p>BRAVO chapter two.</p></body></html>",
        "<?xml version=\"1.0\"?><html><body><p>CHARLIE chapter three.</p></body></html>",
        "<?xml version=\"1.0\"?><html><body><p>DELTA chapter four.</p></body></html>",
    };
    const chapter_names = [_][*:0]const u8{
        "OEBPS/ch1.xhtml",
        "OEBPS/ch2.xhtml",
        "OEBPS/ch3.xhtml",
        "OEBPS/ch4.xhtml",
    };
    for (&s_filler, 0..) |*b, i| {
        b.* = @truncate((i *% k_t_filler_stride) +% (i >> 3));
    }

    var zip = std.mem.zeroes(MzZipArchive);
    try testing.expectEqual(k_mz_true, fw_zip_writer_init_heap(&zip, 0, k_st_arc_cap));
    const mime = "application/epub+zip";
    try testing.expectEqual(k_mz_true, fw_zip_writer_add_mem(&zip, "mimetype", mime.ptr, mime.len, k_mz_no_compression));
    try testing.expectEqual(k_mz_true, fw_zip_writer_add_mem(&zip, "META-INF/container.xml", container.ptr, container.len, k_mz_default_compression));
    try testing.expectEqual(k_mz_true, fw_zip_writer_add_mem(&zip, "OEBPS/content.opf", opf.ptr, opf.len, k_mz_default_compression));
    const filler_chunk = k_st_filler_bytes / 3;
    const filler_names = [_][*:0]const u8{
        "OEBPS/filler_a.bin",
        "OEBPS/filler_b.bin",
        "OEBPS/filler_c.bin",
    };
    for (chapter_names, chapters, 0..) |cname, cbody, idx| {
        if (idx > 0 and idx - 1 < filler_names.len) {
            const off = (idx - 1) * filler_chunk;
            try testing.expectEqual(k_mz_true, fw_zip_writer_add_mem(&zip, filler_names[idx - 1], @ptrCast(&s_filler[off]), filler_chunk, k_mz_no_compression));
        }
        try testing.expectEqual(k_mz_true, fw_zip_writer_add_mem(&zip, cname, cbody.ptr, cbody.len, k_mz_default_compression));
    }

    var heap: ?*anyopaque = null;
    var hsz: usize = 0;
    try testing.expectEqual(k_mz_true, fw_zip_writer_finalize_heap_archive(&zip, &heap, &hsz));
    try testing.expect(heap != null and hsz > k_st_filler_bytes and hsz <= s_arc.len);
    const src: [*]const u8 = @ptrCast(heap.?);
    @memcpy(s_arc[0..hsz], src[0..hsz]);
    s_arc_size = hsz;
    fw_deflate_free(heap);
    _ = fw_zip_writer_end(&zip);
}

const StreamedCompilerStorage = struct {
    chapters: [k_st_chapter_cap]rabook_compile.t.BookChapter = undefined,
    nodes: [k_st_node_cap]rabook_compile.t.BookNode = undefined,
    attrs: [k_st_attr_cap]rabook_compile.t.BookAttr = undefined,
    styles: [k_st_style_cap]rabook_compile.t.BookStylesheet = undefined,
    images: [k_st_image_cap]rabook_compile.t.BookImage = undefined,
    strpool: [k_st_string_cap]u8 = undefined,
    imgpool: [k_st_imgpool_cap]u8 = undefined,
    out: [k_st_out_cap]u8 = undefined,
    xhtml: [k_st_xhtml_cap]u8 = undefined,
    xml_workspace: rabook_compile.t.XmlShimWorkspace = undefined,
    image_raw: [k_st_imgraw_cap]u8 = undefined,
    img_scratch: [k_st_arena_cap]u8 = undefined,
    gray: [k_st_gray_cap]u8 = undefined,
    css: [k_st_css_cap]u8 = undefined,
    cache_frames: [k_st_cache_frames * k_st_cache_frame_bytes]u8 = undefined,
    cache_keys: [k_st_cache_frames]fw_mem.vmem.Key = undefined,
    cache_buckets: [k_st_cache_buckets]i32 = undefined,
    book: rabook_compile.epub_book_t = undefined,
    arena: fw_imgdec.Scratch = undefined,
    scratch: rabook_compile.t.PipelineScratch = undefined,
};

var s_cache_meta: [k_st_cache_frames]fw_mem.keycache.Cell = std.mem.zeroes([k_st_cache_frames]fw_mem.keycache.Cell);
var s_cache: rabook_import.t.Ra8Vmem = std.mem.zeroes(rabook_import.t.Ra8Vmem);
var s_bufs: rabook_compile.t.Buffers = std.mem.zeroes(rabook_compile.t.Buffers);
var s_storage: StreamedCompilerStorage = undefined;

fn internalBindCompilerStorage(storage: *StreamedCompilerStorage) void {
    s_bufs = std.mem.zeroes(rabook_compile.t.Buffers);
    s_bufs.chapters = @ptrCast(&storage.chapters);
    s_bufs.chapter_cap = k_st_chapter_cap;
    s_bufs.nodes = @ptrCast(&storage.nodes);
    s_bufs.node_cap = k_st_node_cap;
    s_bufs.attrs = @ptrCast(&storage.attrs);
    s_bufs.attr_cap = k_st_attr_cap;
    s_bufs.stylesheets = @ptrCast(&storage.styles);
    s_bufs.stylesheet_cap = k_st_style_cap;
    s_bufs.images = @ptrCast(&storage.images);
    s_bufs.image_cap = k_st_image_cap;
    s_bufs.string_pool = &storage.strpool;
    s_bufs.string_cap = k_st_string_cap;
    s_bufs.image_pool = &storage.imgpool;
    s_bufs.image_pool_cap = k_st_imgpool_cap;
    s_bufs.out = &storage.out;
    s_bufs.out_cap = k_st_out_cap;

    storage.arena = std.mem.zeroes(fw_imgdec.Scratch);
    storage.arena.base = &storage.img_scratch;
    storage.arena.cap = storage.img_scratch.len;

    storage.scratch = std.mem.zeroes(rabook_compile.t.PipelineScratch);
    storage.scratch.xhtml = &storage.xhtml;
    storage.scratch.xhtml_cap = storage.xhtml.len;
    storage.scratch.image_raw = &storage.image_raw;
    storage.scratch.image_cap = storage.image_raw.len;
    storage.scratch.img_arena = @ptrCast(&storage.arena);
    storage.scratch.gray = &storage.gray;
    storage.scratch.gray_cap = k_st_gray_cap;
    storage.scratch.css = &storage.css;
    storage.scratch.css_cap = storage.css.len;
    storage.scratch.xml_workspace = @ptrCast(&storage.xml_workspace);

    storage.book = std.mem.zeroes(rabook_compile.epub_book_t);
}

fn internalMakeCtx(ctx: *rabook_import.t.RabookImportCompilerCtx) void {
    internalBindCompilerStorage(&s_storage);
    ctx.* = std.mem.zeroes(rabook_import.t.RabookImportCompilerCtx);
    ctx.epub = @ptrCast(&s_storage.book);
    ctx.cache = @ptrCast(&s_cache);
    ctx.cache_frames = &s_storage.cache_frames;
    ctx.cache_frame_bytes = k_st_cache_frame_bytes;
    ctx.cache_frame_count = k_st_cache_frames;
    ctx.cache_meta = @ptrCast(&s_cache_meta);
    ctx.cache_keys = @ptrCast(&s_storage.cache_keys);
    ctx.cache_buckets = &s_storage.cache_buckets;
    ctx.cache_bucket_count = k_st_cache_buckets;
    ctx.bufs = @ptrCast(&s_bufs);
    ctx.scr = @ptrCast(&s_storage.scratch);
}

fn internalReadOutput(mount: *fw_fs.Mount, path: [*:0]const u8) !u32 {
    var file: ?*fw_fs.File = null;
    try testing.expectEqual(fw_core.err.k_ra8_ok, fw_fs.abi.ra8_fs_open(mount, path, fw_fs.mode_read, &file));
    var got: u32 = 0;
    try testing.expectEqual(fw_core.err.k_ra8_ok, fw_fs.abi.ra8_fs_read(file, &s_readback, s_readback.len, &got));
    try testing.expectEqual(fw_core.err.k_ra8_ok, fw_fs.abi.ra8_fs_close(file));
    return got;
}

fn internalCountValidFrames() u32 {
    var live: u32 = 0;
    for (&s_cache_meta) |meta| {
        if (meta.valid != 0) live += 1;
    }
    return live;
}

test "rabook_import_streamed: streamed compile == desktop golden" {
    fw_core.log.setByteSink(@ptrCast(&internalLogSink), null);
    const mount = try internalFreshVolumeSeeded("SRC.EPB", fx.parity_epub.ptr, @as(u32, @intCast(fx.parity_epub.len)));

    var ctx = std.mem.zeroes(rabook_import.t.RabookImportCompilerCtx);
    internalMakeCtx(&ctx);
    try testing.expectEqual(fw_core.err.k_ra8_ok, rabook_import.rabook_import_compile_adapter(&ctx, @ptrCast(mount), "SRC.EPB", "OUT.RAB"));

    const got = try internalReadOutput(mount, "OUT.RAB");
    try testing.expectEqual(@as(u32, @as(u32, @intCast(fx.parity_golden.len))), got);
    try testing.expectEqualSlices(u8, fx.parity_golden.ptr[0..@as(u32, @intCast(fx.parity_golden.len))], s_readback[0..got]);
    try testing.expectEqual(fw_core.err.k_ra8_ok, fw_book.book_validate(&s_readback, got));

    try internalTeardown(mount);
}

test "rabook_import_streamed: bounded RAM high-water on an oversize source" {
    fw_core.log.setByteSink(@ptrCast(&internalLogSink), null);
    try internalBuildBigEpub();

    try testing.expect(s_arc_size > k_st_legacy_load_cap);
    const pool_bytes: u32 = @intCast(k_st_cache_frames * k_st_cache_frame_bytes);
    try testing.expect((@as(usize, pool_bytes) * k_st_budget_ratio) <= s_arc_size);

    const mount = try internalFreshVolumeSeeded("BIG.EPB", &s_arc, @intCast(s_arc_size));

    var ctx = std.mem.zeroes(rabook_import.t.RabookImportCompilerCtx);
    internalMakeCtx(&ctx);
    @memset(std.mem.sliceAsBytes(&s_cache_meta), 0);
    try testing.expectEqual(fw_core.err.k_ra8_ok, rabook_import.rabook_import_compile_adapter(&ctx, @ptrCast(mount), "BIG.EPB", "BIG.RAB"));

    const got = try internalReadOutput(mount, "BIG.RAB");
    try testing.expectEqual(fw_core.err.k_ra8_ok, fw_book.book_validate(&s_readback, got));
    const hdr = fw_book.book_header(&s_readback);
    try testing.expectEqual(@as(u32, 4), hdr.*.chapter_count);

    try testing.expect(internalCountValidFrames() <= k_st_cache_frames);
    var hits: u32 = 0;
    var miss: u32 = 0;
    var evic: u32 = 0;
    try testing.expectEqual(fw_core.err.k_ra8_ok, fw_mem.Pages.stats(@ptrCast(&s_cache), &hits, &miss, &evic).code());
    try testing.expect(miss > 0);
    try testing.expect(evic > 0);
    try testing.expect(hits > 0);
    try testing.expect((@as(u64, miss) * k_st_cache_frame_bytes) > pool_bytes);

    try internalTeardown(mount);
}

fn internalStreamedGuardsNull(ctx: *rabook_import.t.RabookImportCompilerCtx, mount: *fw_fs.Mount) !void {
    try testing.expectEqual(fw_core.err.k_ra8_err_null_ptr, rabook_import.rabook_import_compile_adapter(null, @ptrCast(mount), "SRC.EPB", "OUT.RAB"));
    try testing.expectEqual(fw_core.err.k_ra8_err_null_ptr, rabook_import.rabook_import_compile_adapter(ctx, null, "SRC.EPB", "OUT.RAB"));
    try testing.expectEqual(fw_core.err.k_ra8_err_null_ptr, rabook_import.rabook_import_compile_adapter(ctx, @ptrCast(mount), null, "OUT.RAB"));
    try testing.expectEqual(fw_core.err.k_ra8_err_null_ptr, rabook_import.rabook_import_compile_adapter(ctx, @ptrCast(mount), "SRC.EPB", null));

    var bad = std.mem.zeroes(rabook_import.t.RabookImportCompilerCtx);
    internalMakeCtx(&bad);
    bad.epub = null;
    try testing.expectEqual(fw_core.err.k_ra8_err_null_ptr, rabook_import.rabook_import_compile_adapter(&bad, @ptrCast(mount), "SRC.EPB", "OUT.RAB"));
    internalMakeCtx(&bad);
    bad.cache = null;
    try testing.expectEqual(fw_core.err.k_ra8_err_null_ptr, rabook_import.rabook_import_compile_adapter(&bad, @ptrCast(mount), "SRC.EPB", "OUT.RAB"));
}

test "rabook_import_streamed: adapter guards" {
    fw_core.log.setByteSink(@ptrCast(&internalLogSink), null);
    const mount = try internalFreshVolumeSeeded("SRC.EPB", fx.parity_epub.ptr, @as(u32, @intCast(fx.parity_epub.len)));

    var ctx = std.mem.zeroes(rabook_import.t.RabookImportCompilerCtx);
    internalMakeCtx(&ctx);

    try internalStreamedGuardsNull(&ctx, mount);

    try testing.expect(rabook_import.rabook_import_compile_adapter(&ctx, @ptrCast(mount), "NOPE.EPB", "OUT.RAB") != fw_core.err.k_ra8_ok);

    {
        var ef: ?*fw_fs.File = null;
        try testing.expectEqual(fw_core.err.k_ra8_ok, fw_fs.abi.ra8_fs_open(mount, "EMPTY.EPB", fw_fs.mode_write, &ef));
        try testing.expectEqual(fw_core.err.k_ra8_ok, fw_fs.abi.ra8_fs_close(ef));
    }
    try testing.expectEqual(fw_core.err.k_ra8_err_invalid_size, rabook_import.rabook_import_compile_adapter(&ctx, @ptrCast(mount), "EMPTY.EPB", "OUT.RAB"));

    var bad = std.mem.zeroes(rabook_import.t.RabookImportCompilerCtx);
    internalMakeCtx(&bad);
    bad.cache_frame_count = 0;
    try testing.expectEqual(fw_core.err.k_ra8_err_invalid_size, rabook_import.rabook_import_compile_adapter(&bad, @ptrCast(mount), "SRC.EPB", "OUT.RAB"));

    const k_junk = "this is not a zip archive at all";
    try testing.expectEqual(fw_core.err.k_ra8_ok, fw_fs.abi.ra8_fs_write_file(mount, "JUNK.EPB", k_junk.ptr, k_junk.len));
    internalMakeCtx(&ctx);
    try testing.expectEqual(fw_core.err.k_ra8_err_validation_failed, rabook_import.rabook_import_compile_adapter(&ctx, @ptrCast(mount), "JUNK.EPB", "OUT.RAB"));

    internalMakeCtx(&ctx);
    s_bufs.out_cap = 4;
    try testing.expect(rabook_import.rabook_import_compile_adapter(&ctx, @ptrCast(mount), "SRC.EPB", "OUT.RAB") != fw_core.err.k_ra8_ok);

    var file: ?*fw_fs.File = null;
    try testing.expect(fw_fs.abi.ra8_fs_open(mount, "OUT.RAB", fw_fs.mode_read, &file) != fw_core.err.k_ra8_ok);

    try internalTeardown(mount);
}

test "rabook_import_streamed: corrupt FAT chain -> open fails, no output" {
    fw_core.log.setByteSink(@ptrCast(&internalLogSink), null);
    var mount: ?*fw_fs.Mount = try internalFreshVolumeSeeded("SRC.EPB", fx.parity_epub.ptr, @as(u32, @intCast(fx.parity_epub.len)));
    try testing.expectEqual(fw_core.err.k_ra8_ok, fw_fs.abi.ra8_fs_unmount(mount));
    mount = null;

    const bytes = s_disk.bytes.?;
    const rsvd: u32 = @as(u32, bytes[k_st_bpb_rsvd_off]) | (@as(u32, bytes[k_st_bpb_rsvd_off + 1]) << k_st_byte_shift);
    const nfats: u32 = bytes[k_st_bpb_nfats_off];
    const spf: u32 = @as(u32, bytes[k_st_bpb_spf_off]) | (@as(u32, bytes[k_st_bpb_spf_off + 1]) << k_st_byte_shift);
    var f: u32 = 0;
    while (f < nfats) : (f += 1) {
        const ent: usize = ((@as(usize, rsvd) + @as(usize, f) * @as(usize, spf)) * k_st_disk_block_size) + k_st_clus2_ent;
        bytes[ent] = @truncate(k_st_offdisk_clus & k_st_byte_mask);
        bytes[ent + 1] = @truncate((k_st_offdisk_clus >> k_st_byte_shift) & k_st_byte_mask);
    }
    try testing.expectEqual(fw_core.err.k_ra8_ok, fw_fs.abi.ra8_fs_mount(&s_backend, &mount));

    var ctx = std.mem.zeroes(rabook_import.t.RabookImportCompilerCtx);
    internalMakeCtx(&ctx);
    try testing.expect(rabook_import.rabook_import_compile_adapter(&ctx, @ptrCast(mount.?), "SRC.EPB", "OUT.RAB") != fw_core.err.k_ra8_ok);

    var file: ?*fw_fs.File = null;
    try testing.expect(fw_fs.abi.ra8_fs_open(mount.?, "OUT.RAB", fw_fs.mode_read, &file) != fw_core.err.k_ra8_ok);

    try internalTeardown(mount.?);
}
