const std = @import("std");
const fw_core = @import("fw_core");
const fw_book = @import("fw_book");
const fw_fs = @import("fw_fs");
const fw_imgdec = @import("fw_imgdec");
const fx = @import("rabook_parity_fixtures");

const FsFormatOpts = extern struct {
    type: u8 = 0,
    label: ?[*:0]const u8 = null,
    sectors_per_cluster: u8 = 0,
};

extern fn ra8_fs_format(backend: ?*const fw_fs.Backend, opts: ?*const FsFormatOpts) callconv(.c) fw_core.err.ra8_err_t;
extern fn epub_open(media: ?*const anyopaque, path: ?[*:0]const u8, out_book: ?*rabook_compile.epub_book_t) callconv(.c) fw_core.err.ra8_err_t;
extern fn epub_close(book: ?*rabook_compile.epub_book_t) callconv(.c) fw_core.err.ra8_err_t;
const rabook_compile = @import("fw_rabook_compile");
const testing = std.testing;

const k_mz_true: c_int = 1;
const k_mz_no_compression: c_uint = 0;
const k_mz_default_compression: c_int = -1;

const MzZipArchive = extern struct {
    m_archive_size: u64,
    m_central_directory_file_ofs: u64,
    m_total_files: u32,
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

extern fn fw_deflate_free(p: ?*anyopaque) callconv(.c) void;
extern fn fw_zip_writer_init_heap(
    pZip: *MzZipArchive,
    size_to_reserve_at_beginning: usize,
    initial_allocation_size: usize,
) callconv(.c) c_int;
extern fn fw_zip_writer_add_mem(
    pZip: *MzZipArchive,
    pArchive_name: [*:0]const u8,
    pBuf: ?*const anyopaque,
    buf_size: usize,
    level_and_flags: c_uint,
) callconv(.c) c_int;
extern fn fw_zip_writer_finalize_heap_archive(
    pZip: *MzZipArchive,
    ppBuf: *?*anyopaque,
    pSize: *usize,
) callconv(.c) c_int;
extern fn fw_zip_writer_end(pZip: *MzZipArchive) callconv(.c) c_int;

const k_disk_block_size: u32 = 512;
const k_disk_blocks: u32 = 8192;

const k_chapter_cap: u32 = 8;
const k_node_cap: u32 = 512;
const k_attr_cap: u32 = 128;
const k_style_cap: u32 = 4;
const k_image_cap: u32 = 8;
const k_string_cap: u32 = 96 * 1024;
const k_imgpool_cap: u32 = 256 * 1024;
const k_out_cap: u32 = 128 * 1024;

const k_xhtml_cap: u32 = 64 * 1024;
const k_imgraw_cap: u32 = 64 * 1024;
const k_arena_cap: u32 = 256 * 1024;
const k_graypix_cap: u32 = 64 * 1024;
const k_css_cap: u32 = 16 * 1024;
const k_epub_cap: u32 = 16 * 1024;
const k_read_cap: u32 = 128 * 1024;

const MemDisk = struct {
    bytes: ?[*]u8 = null,
    block_count: u32 = 0,
};

const PipeStorage = struct {
    chapters: [k_chapter_cap]rabook_compile.t.BookChapter = undefined,
    nodes: [k_node_cap]rabook_compile.t.BookNode = undefined,
    attrs: [k_attr_cap]rabook_compile.t.BookAttr = undefined,
    styles: [k_style_cap]rabook_compile.t.BookStylesheet = undefined,
    images: [k_image_cap]rabook_compile.t.BookImage = undefined,
    strpool: [k_string_cap]u8 = @splat(0),
    imgpool: [k_imgpool_cap]u8 = @splat(0),
    out: [k_out_cap]u8 = @splat(0),
    xhtml: [k_xhtml_cap]u8 = @splat(0),
    xml_workspace: rabook_compile.t.XmlShimWorkspace = std.mem.zeroes(rabook_compile.t.XmlShimWorkspace),
    image_raw: [k_imgraw_cap]u8 = @splat(0),
    img_scratch: [k_arena_cap]u8 = @splat(0),
    gray: [k_graypix_cap]u8 = @splat(0),
    css: [k_css_cap]u8 = @splat(0),
    epub: [k_epub_cap]u8 = @splat(0),
    epub_len: usize = 0,
    readback: [k_read_cap]u8 = @splat(0),
    disk_bytes: [k_disk_blocks * k_disk_block_size]u8 = @splat(0),
    disk: MemDisk = .{},
    backend: fw_fs.Backend = std.mem.zeroes(fw_fs.Backend),
};

var s_pipe: PipeStorage = .{};

fn internalLogSink(_: ?*anyopaque, _: u8) callconv(.c) void {}

fn internalMemRead(ctx: ?*anyopaque, lba: u64, count: u32, buf: [*]u8) callconv(.c) fw_core.err.ra8_err_t {
    const disk: *MemDisk = @ptrCast(@alignCast(ctx.?));
    if (lba + @as(u64, count) > @as(u64, disk.block_count)) {
        return fw_core.err.k_ra8_err_out_of_range;
    }
    const off: usize = @intCast(lba * k_disk_block_size);
    const len: usize = @intCast(count * k_disk_block_size);
    @memcpy(buf[0..len], disk.bytes.?[off .. off + len]);
    return fw_core.err.k_ra8_ok;
}

fn internalMemWrite(ctx: ?*anyopaque, lba: u64, count: u32, buf: [*]const u8) callconv(.c) fw_core.err.ra8_err_t {
    const disk: *MemDisk = @ptrCast(@alignCast(ctx.?));
    if (lba + @as(u64, count) > @as(u64, disk.block_count)) {
        return fw_core.err.k_ra8_err_out_of_range;
    }
    const off: usize = @intCast(lba * k_disk_block_size);
    const len: usize = @intCast(count * k_disk_block_size);
    @memcpy(disk.bytes.?[off .. off + len], buf[0..len]);
    return fw_core.err.k_ra8_ok;
}

fn internalMemCapacity(
    ctx: ?*anyopaque,
    block_count: [*c]u64,
    block_size: [*c]u32,
) callconv(.c) fw_core.err.ra8_err_t {
    const disk: *MemDisk = @ptrCast(@alignCast(ctx.?));
    block_count.* = disk.block_count;
    block_size.* = k_disk_block_size;
    return fw_core.err.k_ra8_ok;
}

const s_mimetype = "application/epub+zip";
const s_container =
    "<?xml version=\"1.0\"?><container version=\"1.0\" " ++
    "xmlns=\"urn:oasis:names:tc:opendocument:xmlns:container\"><rootfiles>" ++
    "<rootfile full-path=\"OEBPS/content.opf\" " ++
    "media-type=\"application/oebps-package+xml\"/></rootfiles></container>";
const s_opf_no_cover =
    "<?xml version=\"1.0\"?><package xmlns=\"http://www.idpf.org/2007/opf\" version=\"3.0\" " ++
    "unique-identifier=\"id\"><metadata xmlns:dc=\"http://purl.org/dc/elements/1.1/\">" ++
    "<dc:title>Pipeline Title</dc:title><dc:creator>Pipeline Author</dc:creator>" ++
    "<dc:language>en</dc:language><dc:identifier id=\"id\">urn:test:pipe</dc:identifier></metadata>" ++
    "<manifest><item id=\"c1\" href=\"c1.xhtml\" media-type=\"application/xhtml+xml\"/></manifest>" ++
    "<spine><itemref idref=\"c1\"/></spine></package>";
const s_opf_with_cover =
    "<?xml version=\"1.0\"?><package xmlns=\"http://www.idpf.org/2007/opf\" version=\"3.0\" " ++
    "unique-identifier=\"id\"><metadata xmlns:dc=\"http://purl.org/dc/elements/1.1/\">" ++
    "<dc:title>Pipeline Title</dc:title><dc:creator>Pipeline Author</dc:creator>" ++
    "<dc:language>en</dc:language><dc:identifier id=\"id\">urn:test:pipe</dc:identifier></metadata>" ++
    "<manifest><item id=\"c1\" href=\"c1.xhtml\" media-type=\"application/xhtml+xml\"/>" ++
    "<item id=\"cov\" href=\"cover.bin\" media-type=\"image/png\" properties=\"cover-image\"/>" ++
    "</manifest><spine><itemref idref=\"c1\"/></spine></package>";
const s_chapter_xhtml = "<html><body><p>Hello pipeline.</p></body></html>";

fn internalBuildEpub(with_cover: bool) !void {
    const garbage_cover = [16]u8{
        0xDE, 0xAD, 0xBE, 0xEF, 0x00, 0x01, 0x02, 0x03,
        0x04, 0x05, 0x06, 0x07, 0x08, 0x09, 0x0A, 0x0B,
    };
    const opf: []const u8 = if (with_cover) s_opf_with_cover else s_opf_no_cover;
    const default_lvl: c_uint = @bitCast(k_mz_default_compression);

    var zip: MzZipArchive = std.mem.zeroes(MzZipArchive);
    try testing.expectEqual(k_mz_true, fw_zip_writer_init_heap(&zip, 0, k_epub_cap));
    try testing.expectEqual(k_mz_true, fw_zip_writer_add_mem(&zip, "mimetype", s_mimetype.ptr, s_mimetype.len, k_mz_no_compression));
    try testing.expectEqual(k_mz_true, fw_zip_writer_add_mem(&zip, "META-INF/container.xml", s_container.ptr, s_container.len, default_lvl));
    try testing.expectEqual(k_mz_true, fw_zip_writer_add_mem(&zip, "OEBPS/content.opf", opf.ptr, opf.len, default_lvl));
    try testing.expectEqual(k_mz_true, fw_zip_writer_add_mem(&zip, "OEBPS/c1.xhtml", s_chapter_xhtml.ptr, s_chapter_xhtml.len, default_lvl));
    if (with_cover) {
        try testing.expectEqual(k_mz_true, fw_zip_writer_add_mem(&zip, "OEBPS/cover.bin", &garbage_cover, garbage_cover.len, k_mz_no_compression));
    }

    var heap: ?*anyopaque = null;
    var hsz: usize = 0;
    try testing.expectEqual(k_mz_true, fw_zip_writer_finalize_heap_archive(&zip, &heap, &hsz));
    try testing.expect(heap != null and hsz > 0 and hsz <= s_pipe.epub.len);
    const heap_bytes: [*]const u8 = @ptrCast(heap.?);
    @memcpy(s_pipe.epub[0..hsz], heap_bytes[0..hsz]);
    s_pipe.epub_len = hsz;
    fw_deflate_free(heap);
    _ = fw_zip_writer_end(&zip);
}

fn internalFreshVolume() !*fw_fs.Mount {
    @memset(&s_pipe.disk_bytes, 0);
    s_pipe.disk.block_count = k_disk_blocks;
    s_pipe.disk.bytes = &s_pipe.disk_bytes;
    s_pipe.backend = .{
        .read_block = internalMemRead,
        .write_block = internalMemWrite,
        .get_capacity = internalMemCapacity,
        .ctx = &s_pipe.disk,
    };

    var opts: FsFormatOpts = std.mem.zeroes(FsFormatOpts);
    opts.type = fw_fs.fs_type_fat16;
    opts.label = "RABOOK";
    try testing.expectEqual(fw_core.err.k_ra8_ok, ra8_fs_format(&s_pipe.backend, &opts));

    var mount: ?*fw_fs.Mount = null;
    try testing.expectEqual(fw_core.err.k_ra8_ok, fw_fs.abi.ra8_fs_mount(&s_pipe.backend, &mount));
    return mount.?;
}

fn internalTeardown(mount: *fw_fs.Mount) !void {
    try testing.expectEqual(fw_core.err.k_ra8_ok, fw_fs.abi.ra8_fs_unmount(mount));
    s_pipe.disk.bytes = null;
}

fn internalMakeViews(
    bufs: *rabook_compile.fw_rabook_buffers_t,
    scr: *rabook_compile.t.PipelineScratch,
    arena: *fw_imgdec.Scratch,
) void {
    bufs.* = .{
        .chapters = &s_pipe.chapters,
        .chapter_cap = k_chapter_cap,
        .nodes = &s_pipe.nodes,
        .node_cap = k_node_cap,
        .attrs = &s_pipe.attrs,
        .attr_cap = k_attr_cap,
        .stylesheets = &s_pipe.styles,
        .stylesheet_cap = k_style_cap,
        .images = &s_pipe.images,
        .image_cap = k_image_cap,
        .string_pool = @ptrCast(&s_pipe.strpool),
        .string_cap = k_string_cap,
        .image_pool = &s_pipe.imgpool,
        .image_pool_cap = k_imgpool_cap,
        .out = &s_pipe.out,
        .out_cap = k_out_cap,
    };
    arena.* = .{ .base = &s_pipe.img_scratch, .cap = s_pipe.img_scratch.len };
    scr.* = std.mem.zeroes(rabook_compile.t.PipelineScratch);
    scr.xhtml = &s_pipe.xhtml;
    scr.xhtml_cap = s_pipe.xhtml.len;
    scr.image_raw = &s_pipe.image_raw;
    scr.image_cap = s_pipe.image_raw.len;
    scr.img_arena = @ptrCast(arena);
    scr.gray = &s_pipe.gray;
    scr.gray_cap = k_graypix_cap;
    scr.css = @ptrCast(&s_pipe.css);
    scr.css_cap = s_pipe.css.len;
    scr.xml_workspace = @ptrCast(&s_pipe.xml_workspace);
}

test "rabook_pipeline: golden fixture metadata" {
    _ = fw_core.log.setByteSink(@ptrCast(&internalLogSink), null);
    try testing.expect(@as(u32, @intCast(fx.parity_epub.len)) > 0);
    try testing.expect(@as(u32, @intCast(fx.parity_golden.len)) > 0);
    try testing.expect(@as(u32, @intCast(fx.parity_golden_noimg.len)) > 0);
    try testing.expect(@as(u32, @intCast(fx.realbook_epub.len)) > 0);
    try testing.expect(@as(u32, @intCast(fx.realbook_golden_noimg.len)) > 0);
    try testing.expect(fx.parity_epub.ptr[0] == 'P' and fx.parity_epub.ptr[1] == 'K');
    try testing.expect(fx.realbook_epub.ptr[0] == 'P' and fx.realbook_epub.ptr[1] == 'K');
    try testing.expect(fx.parity_golden.ptr[0] == 'R' and fx.parity_golden_noimg.ptr[0] == 'R' and fx.realbook_golden_noimg.ptr[0] == 'R');
}

test "fw_rabook_pipeline: text-only EPUB -> valid .rabook" {
    _ = fw_core.log.setByteSink(@ptrCast(&internalLogSink), null);
    try internalBuildEpub(false);
    const mount = try internalFreshVolume();

    var book: rabook_compile.epub_book_t = std.mem.zeroes(rabook_compile.epub_book_t);
    const media: rabook_compile.epub_mem_media_t = .{ .data = &s_pipe.epub, .size = s_pipe.epub_len };
    try testing.expectEqual(fw_core.err.k_ra8_ok, epub_open(&media, "pipe.epub", &book));

    var bufs: rabook_compile.fw_rabook_buffers_t = undefined;
    var scr: rabook_compile.t.PipelineScratch = undefined;
    var arena: fw_imgdec.Scratch = undefined;
    internalMakeViews(&bufs, &scr, &arena);

    try testing.expectEqual(fw_core.err.k_ra8_ok, rabook_compile.abi.rabook_compile_from_epub(&book, &bufs, &scr, mount, "OUT.RAB"));
    try testing.expectEqual(fw_core.err.k_ra8_ok, epub_close(&book));

    var file: ?*fw_fs.File = null;
    try testing.expectEqual(fw_core.err.k_ra8_ok, fw_fs.abi.ra8_fs_open(mount, "OUT.RAB", fw_fs.mode_read, &file));
    var size: u64 = 0;
    try testing.expectEqual(fw_core.err.k_ra8_ok, fw_fs.abi.ra8_fs_size(file, &size));
    try testing.expect(size > 0 and size <= s_pipe.readback.len);
    var got: u32 = 0;
    try testing.expectEqual(fw_core.err.k_ra8_ok, fw_fs.abi.ra8_fs_read(file, &s_pipe.readback, @intCast(s_pipe.readback.len), &got));
    try testing.expectEqual(size, got);
    try testing.expectEqual(fw_core.err.k_ra8_ok, fw_fs.abi.ra8_fs_close(file));

    try testing.expectEqual(fw_core.err.k_ra8_ok, fw_book.book_validate(&s_pipe.readback, @intCast(got)));

    const hdr = fw_book.book_header(&s_pipe.readback);
    try testing.expectEqual(@as(u32, 1), hdr.*.chapter_count);
    try testing.expectEqual(fw_book.k_book_nil, hdr.*.cover_image_index);
    try testing.expectEqual(@as(u32, 0), hdr.*.image_count);
    try testing.expectEqualStrings("Pipeline Title", std.mem.span(fw_book.book_string(&s_pipe.readback, hdr.*.title_off)));
    try testing.expectEqualStrings("Pipeline Author", std.mem.span(fw_book.book_string(&s_pipe.readback, hdr.*.author_off)));
    try testing.expectEqualStrings("en", std.mem.span(fw_book.book_string(&s_pipe.readback, hdr.*.language_off)));
    try testing.expectEqualStrings("", std.mem.span(fw_book.book_string(&s_pipe.readback, 0)));

    const chaps = fw_book.book_chapters(&s_pipe.readback);
    const nodes = fw_book.book_nodes(&s_pipe.readback);
    const root = &nodes[chaps[0].root_node];
    try testing.expectEqual(@as(u8, @intCast(fw_book.k_book_node_element)), root.*.kind);
    try testing.expectEqualStrings("body", std.mem.span(fw_book.book_node_name(&s_pipe.readback, root)));

    try internalTeardown(mount);
}

test "fw_rabook_pipeline: present-but-undecodable cover -> skipped" {
    _ = fw_core.log.setByteSink(@ptrCast(&internalLogSink), null);
    try internalBuildEpub(true);
    const mount = try internalFreshVolume();

    var book: rabook_compile.epub_book_t = std.mem.zeroes(rabook_compile.epub_book_t);
    const media: rabook_compile.epub_mem_media_t = .{ .data = &s_pipe.epub, .size = s_pipe.epub_len };
    try testing.expectEqual(fw_core.err.k_ra8_ok, epub_open(&media, "pipe.epub", &book));
    try testing.expect(book.cover_path[0] != 0);

    var bufs: rabook_compile.fw_rabook_buffers_t = undefined;
    var scr: rabook_compile.t.PipelineScratch = undefined;
    var arena: fw_imgdec.Scratch = undefined;
    internalMakeViews(&bufs, &scr, &arena);

    try testing.expectEqual(fw_core.err.k_ra8_ok, rabook_compile.abi.rabook_compile_from_epub(&book, &bufs, &scr, mount, "OUT.RAB"));
    try testing.expectEqual(fw_core.err.k_ra8_ok, epub_close(&book));

    var file: ?*fw_fs.File = null;
    try testing.expectEqual(fw_core.err.k_ra8_ok, fw_fs.abi.ra8_fs_open(mount, "OUT.RAB", fw_fs.mode_read, &file));
    var got: u32 = 0;
    try testing.expectEqual(fw_core.err.k_ra8_ok, fw_fs.abi.ra8_fs_read(file, &s_pipe.readback, @intCast(s_pipe.readback.len), &got));
    try testing.expectEqual(fw_core.err.k_ra8_ok, fw_fs.abi.ra8_fs_close(file));
    try testing.expectEqual(fw_core.err.k_ra8_ok, fw_book.book_validate(&s_pipe.readback, @intCast(got)));
    const hdr = fw_book.book_header(&s_pipe.readback);
    try testing.expectEqual(fw_book.k_book_nil, hdr.*.cover_image_index);
    try testing.expectEqual(@as(u32, 0), hdr.*.image_count);

    try internalTeardown(mount);
}

fn runParityCheck(
    epub: [*]const u8,
    epub_len: usize,
    name: [*:0]const u8,
    skip_images: bool,
    golden: []const u8,
    check_noimg_hdr: bool,
) !void {
    const mount = try internalFreshVolume();

    var book: rabook_compile.epub_book_t = std.mem.zeroes(rabook_compile.epub_book_t);
    const media: rabook_compile.epub_mem_media_t = .{ .data = epub, .size = epub_len };
    try testing.expectEqual(fw_core.err.k_ra8_ok, epub_open(&media, name, &book));

    var bufs: rabook_compile.fw_rabook_buffers_t = undefined;
    var scr: rabook_compile.t.PipelineScratch = undefined;
    var arena: fw_imgdec.Scratch = undefined;
    internalMakeViews(&bufs, &scr, &arena);
    scr.skip_images = skip_images;

    try testing.expectEqual(fw_core.err.k_ra8_ok, rabook_compile.abi.rabook_compile_from_epub(&book, &bufs, &scr, mount, "OUT.RAB"));
    try testing.expectEqual(fw_core.err.k_ra8_ok, epub_close(&book));

    var file: ?*fw_fs.File = null;
    try testing.expectEqual(fw_core.err.k_ra8_ok, fw_fs.abi.ra8_fs_open(mount, "OUT.RAB", fw_fs.mode_read, &file));
    var got: u32 = 0;
    try testing.expectEqual(fw_core.err.k_ra8_ok, fw_fs.abi.ra8_fs_read(file, &s_pipe.readback, @intCast(s_pipe.readback.len), &got));
    try testing.expectEqual(fw_core.err.k_ra8_ok, fw_fs.abi.ra8_fs_close(file));

    if (check_noimg_hdr) {
        try testing.expectEqual(fw_core.err.k_ra8_ok, fw_book.book_validate(&s_pipe.readback, @intCast(got)));
        const hdr = fw_book.book_header(&s_pipe.readback);
        try testing.expectEqual(@as(u32, 0), hdr.*.image_count);
        try testing.expectEqual(fw_book.k_book_nil, hdr.*.cover_image_index);
    } else {
        try testing.expectEqual(fw_core.err.k_ra8_ok, fw_book.book_validate(&s_pipe.readback, @intCast(got)));
    }

    try testing.expectEqual(@as(u32, @intCast(golden.len)), got);
    try testing.expectEqualSlices(u8, golden, s_pipe.readback[0..got]);

    try internalTeardown(mount);
}

test "fw_rabook_pipeline: text-only fixture byte-identical to desktop" {
    _ = fw_core.log.setByteSink(@ptrCast(&internalLogSink), null);
    try runParityCheck(
        fx.parity_epub.ptr,
        @as(u32, @intCast(fx.parity_epub.len)),
        "rabook_parity.epub",
        false,
        fx.parity_golden.ptr[0..@as(u32, @intCast(fx.parity_golden.len))],
        false,
    );
}

test "fw_rabook_pipeline: skip-images fixture byte-identical to --no-images" {
    _ = fw_core.log.setByteSink(@ptrCast(&internalLogSink), null);
    try runParityCheck(
        fx.parity_epub.ptr,
        @as(u32, @intCast(fx.parity_epub.len)),
        "rabook_parity.epub",
        true,
        fx.parity_golden_noimg.ptr[0..@as(u32, @intCast(fx.parity_golden_noimg.len))],
        true,
    );
}

test "fw_rabook_pipeline: real Walden chapters byte-identical to --no-images" {
    _ = fw_core.log.setByteSink(@ptrCast(&internalLogSink), null);
    try runParityCheck(
        fx.realbook_epub.ptr,
        @as(u32, @intCast(fx.realbook_epub.len)),
        "walden.epub",
        true,
        fx.realbook_golden_noimg.ptr[0..@as(u32, @intCast(fx.realbook_golden_noimg.len))],
        false,
    );
}
