const std = @import("std");
const fw_core = @import("fw_core");
const fw_book = @import("fw_book");
const fw_fs = @import("fw_fs");
const fw_imgdec = @import("fw_imgdec");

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
const k_pl_clamp_edge: u16 = 1600;
const k_pl_big_edge: u16 = 1601;
const k_pl_narrow_edge: u16 = 1;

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
var s_bmp: [8 * 1024]u8 = @splat(0);

const PipeZipEntry = struct {
    name: [*:0]const u8,
    data: []const u8,
    store: bool = false,
};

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
const s_chapter_xhtml = "<html><body><p>Hello pipeline.</p></body></html>";

const s_opf_raster =
    "<?xml version=\"1.0\"?><package xmlns=\"http://www.idpf.org/2007/opf\" version=\"3.0\" " ++
    "unique-identifier=\"id\"><metadata xmlns:dc=\"http://purl.org/dc/elements/1.1/\">" ++
    "<dc:title>Pipeline Title</dc:title><dc:creator>Pipeline Author</dc:creator>" ++
    "<dc:language>en</dc:language><dc:identifier id=\"id\">urn:test:pipe</dc:identifier></metadata>" ++
    "<manifest><item id=\"c1\" href=\"c1.xhtml\" media-type=\"application/xhtml+xml\"/>" ++
    "<item id=\"small\" href=\"small.bmp\" media-type=\"image/bmp\" properties=\"cover-image\"/>" ++
    "<item id=\"big\" href=\"big.bmp\" media-type=\"image/bmp\"/>" ++
    "</manifest><spine><itemref idref=\"c1\"/></spine></package>";
const s_opf_tall =
    "<?xml version=\"1.0\"?><package xmlns=\"http://www.idpf.org/2007/opf\" version=\"3.0\" " ++
    "unique-identifier=\"id\"><metadata xmlns:dc=\"http://purl.org/dc/elements/1.1/\">" ++
    "<dc:title>Pipeline Title</dc:title><dc:creator>Pipeline Author</dc:creator>" ++
    "<dc:language>en</dc:language><dc:identifier id=\"id\">urn:test:pipe</dc:identifier></metadata>" ++
    "<manifest><item id=\"c1\" href=\"c1.xhtml\" media-type=\"application/xhtml+xml\"/>" ++
    "<item id=\"tall\" href=\"tall.bmp\" media-type=\"image/bmp\" properties=\"cover-image\"/>" ++
    "</manifest><spine><itemref idref=\"c1\"/></spine></package>";
const s_opf_css =
    "<?xml version=\"1.0\"?><package xmlns=\"http://www.idpf.org/2007/opf\" version=\"3.0\" " ++
    "unique-identifier=\"id\"><metadata xmlns:dc=\"http://purl.org/dc/elements/1.1/\">" ++
    "<dc:title>Pipeline Title</dc:title><dc:creator>Pipeline Author</dc:creator>" ++
    "<dc:language>en</dc:language><dc:identifier id=\"id\">urn:test:pipe</dc:identifier></metadata>" ++
    "<manifest><item id=\"css\" href=\"style.css\" media-type=\"text/css\"/>" ++
    "<item id=\"c1\" href=\"c1.xhtml\" media-type=\"application/xhtml+xml\"/>" ++
    "</manifest><spine><itemref idref=\"c1\"/></spine></package>";
const s_opf_img_absent =
    "<?xml version=\"1.0\"?><package xmlns=\"http://www.idpf.org/2007/opf\" version=\"3.0\" " ++
    "unique-identifier=\"id\"><metadata xmlns:dc=\"http://purl.org/dc/elements/1.1/\">" ++
    "<dc:title>Pipeline Title</dc:title><dc:creator>Pipeline Author</dc:creator>" ++
    "<dc:language>en</dc:language><dc:identifier id=\"id\">urn:test:pipe</dc:identifier></metadata>" ++
    "<manifest><item id=\"c1\" href=\"c1.xhtml\" media-type=\"application/xhtml+xml\"/>" ++
    "<item id=\"img\" href=\"missing.png\" media-type=\"image/png\"/>" ++
    "</manifest><spine><itemref idref=\"c1\"/></spine></package>";
const s_opf_toc =
    "<?xml version=\"1.0\"?><package xmlns=\"http://www.idpf.org/2007/opf\" version=\"3.0\" " ++
    "unique-identifier=\"id\"><metadata xmlns:dc=\"http://purl.org/dc/elements/1.1/\">" ++
    "<dc:title>Pipeline Title</dc:title><dc:creator>Pipeline Author</dc:creator>" ++
    "<dc:language>en</dc:language><dc:identifier id=\"id\">urn:test:pipe</dc:identifier></metadata>" ++
    "<manifest><item id=\"nav\" href=\"nav.xhtml\" media-type=\"application/xhtml+xml\" " ++
    "properties=\"nav\"/>" ++
    "<item id=\"c1\" href=\"c1.xhtml\" media-type=\"application/xhtml+xml\"/>" ++
    "<item id=\"c2\" href=\"c2.xhtml\" media-type=\"application/xhtml+xml\"/>" ++
    "</manifest><spine><itemref idref=\"c1\"/><itemref idref=\"c2\"/></spine></package>";
const s_nav_xhtml =
    "<?xml version=\"1.0\" encoding=\"UTF-8\"?>" ++
    "<html xmlns=\"http://www.w3.org/1999/xhtml\" xmlns:epub=\"http://www.idpf.org/2007/ops\">" ++
    "<head><title>Contents</title></head><body>" ++
    "<nav epub:type=\"toc\"><ol>" ++
    "<li><a href=\"orphan.xhtml\">Orphan Entry</a></li>" ++
    "<li><a href=\"c1.xhtml#start\">Chapter One</a></li>" ++
    "<li><a href=\"c2.xhtml\">Chapter Two</a></li>" ++
    "</ol></nav></body></html>";
const s_chapter2_xhtml = "<html><body><p>Second chapter.</p></body></html>";
const s_style_css = ".lead { color: #C00000; } p { margin: 0; }";
const s_chapter_plain = "just plain text with no markup elements at all";

fn putU32Le(p: [*]u8, v: u32) void {
    p[0] = @truncate(v);
    p[1] = @truncate(v >> 8);
    p[2] = @truncate(v >> 16);
    p[3] = @truncate(v >> 24);
}

fn internalMakeBmp(out: []u8, w: u16, h: u16, gray: u8) usize {
    const hdr: u32 = 54;
    const row: u32 = ((@as(u32, w) * 3) + 3) & ~@as(u32, 3);
    const data: u32 = row * @as(u32, h);
    const total: u32 = hdr + data;
    @memset(out[0..total], 0);
    out[0] = 'B';
    out[1] = 'M';
    putU32Le(out[2..].ptr, total);
    putU32Le(out[10..].ptr, hdr);
    putU32Le(out[14..].ptr, 40);
    putU32Le(out[18..].ptr, w);
    putU32Le(out[22..].ptr, h);
    out[26] = 1;
    out[28] = 24;
    putU32Le(out[34..].ptr, data);
    for (0..h) |y| {
        const px = out[hdr + (y * row) ..];
        for (0..w) |x| {
            px[(x * 3) + 0] = gray;
            px[(x * 3) + 1] = gray;
            px[(x * 3) + 2] = gray;
        }
    }
    return total;
}

fn internalBuildZip(entries: []const PipeZipEntry) !void {
    const default_lvl: c_uint = @bitCast(k_mz_default_compression);
    var zip: MzZipArchive = std.mem.zeroes(MzZipArchive);
    try testing.expectEqual(k_mz_true, fw_zip_writer_init_heap(&zip, 0, k_epub_cap));
    for (entries) |entry| {
        const level = if (entry.store) k_mz_no_compression else default_lvl;
        try testing.expectEqual(k_mz_true, fw_zip_writer_add_mem(&zip, entry.name, entry.data.ptr, entry.data.len, level));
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

fn internalBuildEpubChapter(chapter: []const u8) !void {
    const entries = [_]PipeZipEntry{
        .{ .name = "mimetype", .data = s_mimetype, .store = true },
        .{ .name = "META-INF/container.xml", .data = s_container },
        .{ .name = "OEBPS/content.opf", .data = s_opf_no_cover },
        .{ .name = "OEBPS/c1.xhtml", .data = chapter },
    };
    try internalBuildZip(&entries);
}

fn internalBuildEpubRaster() !void {
    var small_bmp: [128]u8 = @splat(0);
    const small_len = internalMakeBmp(&small_bmp, 2, 2, 0x80);
    const big_len = internalMakeBmp(&s_bmp, k_pl_big_edge, 1, 0x80);
    const entries = [_]PipeZipEntry{
        .{ .name = "mimetype", .data = s_mimetype, .store = true },
        .{ .name = "META-INF/container.xml", .data = s_container },
        .{ .name = "OEBPS/content.opf", .data = s_opf_raster },
        .{ .name = "OEBPS/c1.xhtml", .data = s_chapter_xhtml },
        .{ .name = "OEBPS/small.bmp", .data = small_bmp[0..small_len] },
        .{ .name = "OEBPS/big.bmp", .data = s_bmp[0..big_len] },
    };
    try internalBuildZip(&entries);
}

fn internalBuildEpubTall() !void {
    const tall_len = internalMakeBmp(&s_bmp, k_pl_narrow_edge, k_pl_big_edge, 0x80);
    const entries = [_]PipeZipEntry{
        .{ .name = "mimetype", .data = s_mimetype, .store = true },
        .{ .name = "META-INF/container.xml", .data = s_container },
        .{ .name = "OEBPS/content.opf", .data = s_opf_tall },
        .{ .name = "OEBPS/c1.xhtml", .data = s_chapter_xhtml },
        .{ .name = "OEBPS/tall.bmp", .data = s_bmp[0..tall_len] },
    };
    try internalBuildZip(&entries);
}

fn internalBuildEpubCss(present: bool) !void {
    const entries = [_]PipeZipEntry{
        .{ .name = "mimetype", .data = s_mimetype, .store = true },
        .{ .name = "META-INF/container.xml", .data = s_container },
        .{ .name = "OEBPS/content.opf", .data = s_opf_css },
        .{ .name = "OEBPS/c1.xhtml", .data = s_chapter_xhtml },
        .{ .name = "OEBPS/style.css", .data = s_style_css },
    };
    try internalBuildZip(if (present) &entries else entries[0..4]);
}

fn internalBuildEpubImageAbsent() !void {
    const entries = [_]PipeZipEntry{
        .{ .name = "mimetype", .data = s_mimetype, .store = true },
        .{ .name = "META-INF/container.xml", .data = s_container },
        .{ .name = "OEBPS/content.opf", .data = s_opf_img_absent },
        .{ .name = "OEBPS/c1.xhtml", .data = s_chapter_xhtml },
    };
    try internalBuildZip(&entries);
}

fn internalBuildEpubToc() !void {
    const entries = [_]PipeZipEntry{
        .{ .name = "mimetype", .data = s_mimetype, .store = true },
        .{ .name = "META-INF/container.xml", .data = s_container },
        .{ .name = "OEBPS/content.opf", .data = s_opf_toc },
        .{ .name = "OEBPS/nav.xhtml", .data = s_nav_xhtml },
        .{ .name = "OEBPS/c1.xhtml", .data = s_chapter_xhtml },
        .{ .name = "OEBPS/c2.xhtml", .data = s_chapter2_xhtml },
    };
    try internalBuildZip(&entries);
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

fn internalOpenSEpub(book: *rabook_compile.epub_book_t) !void {
    const media: rabook_compile.epub_mem_media_t = .{ .data = &s_pipe.epub, .size = s_pipe.epub_len };
    try testing.expectEqual(fw_core.err.k_ra8_ok, epub_open(&media, "pipe.epub", book));
}

fn readOutRab(mount: *fw_fs.Mount) !u32 {
    var file: ?*fw_fs.File = null;
    try testing.expectEqual(fw_core.err.k_ra8_ok, fw_fs.abi.ra8_fs_open(mount, "OUT.RAB", fw_fs.mode_read, &file));
    var got: u32 = 0;
    try testing.expectEqual(fw_core.err.k_ra8_ok, fw_fs.abi.ra8_fs_read(file, &s_pipe.readback, @intCast(s_pipe.readback.len), &got));
    try testing.expectEqual(fw_core.err.k_ra8_ok, fw_fs.abi.ra8_fs_close(file));
    try testing.expectEqual(fw_core.err.k_ra8_ok, fw_book.book_validate(&s_pipe.readback, @intCast(got)));
    return got;
}

test "fw_rabook_pipeline: BMP images transcoded to gray4" {
    _ = fw_core.log.setByteSink(@ptrCast(&internalLogSink), null);
    try internalBuildEpubRaster();
    const mount = try internalFreshVolume();
    var book: rabook_compile.epub_book_t = std.mem.zeroes(rabook_compile.epub_book_t);
    try internalOpenSEpub(&book);

    var bufs: rabook_compile.fw_rabook_buffers_t = undefined;
    var scr: rabook_compile.t.PipelineScratch = undefined;
    var arena: fw_imgdec.Scratch = undefined;
    internalMakeViews(&bufs, &scr, &arena);
    scr.max_image_edge = k_pl_clamp_edge;

    try testing.expectEqual(fw_core.err.k_ra8_ok, rabook_compile.abi.rabook_compile_from_epub(&book, &bufs, &scr, mount, "OUT.RAB"));
    try testing.expectEqual(fw_core.err.k_ra8_ok, epub_close(&book));

    _ = try readOutRab(mount);
    const hdr = fw_book.book_header(&s_pipe.readback);
    try testing.expectEqual(@as(u32, 2), hdr.*.image_count);
    try testing.expectEqual(@as(u32, 0), hdr.*.cover_image_index);

    try internalTeardown(mount);
}

test "fw_rabook_pipeline: default preserves source resolution" {
    _ = fw_core.log.setByteSink(@ptrCast(&internalLogSink), null);
    try internalBuildEpubRaster();
    const mount = try internalFreshVolume();
    var book: rabook_compile.epub_book_t = std.mem.zeroes(rabook_compile.epub_book_t);
    try internalOpenSEpub(&book);

    var bufs: rabook_compile.fw_rabook_buffers_t = undefined;
    var scr: rabook_compile.t.PipelineScratch = undefined;
    var arena: fw_imgdec.Scratch = undefined;
    internalMakeViews(&bufs, &scr, &arena);

    try testing.expectEqual(fw_core.err.k_ra8_ok, rabook_compile.abi.rabook_compile_from_epub(&book, &bufs, &scr, mount, "OUT.RAB"));
    try testing.expectEqual(fw_core.err.k_ra8_ok, epub_close(&book));

    _ = try readOutRab(mount);
    const hdr = fw_book.book_header(&s_pipe.readback);
    try testing.expectEqual(@as(u32, 2), hdr.*.image_count);
    const imgs = fw_book.book_images(&s_pipe.readback);
    var saw_big = false;
    for (0..hdr.*.image_count) |i| {
        if (imgs[i].width == k_pl_big_edge) {
            try testing.expectEqual(@as(u16, 1), imgs[i].height);
            saw_big = true;
        }
    }
    try testing.expect(saw_big);

    try internalTeardown(mount);
}

test "fw_rabook_pipeline: gray scratch too small skips downscale image" {
    _ = fw_core.log.setByteSink(@ptrCast(&internalLogSink), null);
    try internalBuildEpubRaster();
    const mount = try internalFreshVolume();
    var book: rabook_compile.epub_book_t = std.mem.zeroes(rabook_compile.epub_book_t);
    try internalOpenSEpub(&book);

    var bufs: rabook_compile.fw_rabook_buffers_t = undefined;
    var scr: rabook_compile.t.PipelineScratch = undefined;
    var arena: fw_imgdec.Scratch = undefined;
    internalMakeViews(&bufs, &scr, &arena);
    scr.max_image_edge = k_pl_clamp_edge;
    scr.gray_cap = 4;

    try testing.expectEqual(fw_core.err.k_ra8_ok, rabook_compile.abi.rabook_compile_from_epub(&book, &bufs, &scr, mount, "OUT.RAB"));
    try testing.expectEqual(fw_core.err.k_ra8_ok, epub_close(&book));

    _ = try readOutRab(mount);
    const hdr = fw_book.book_header(&s_pipe.readback);
    try testing.expectEqual(@as(u32, 1), hdr.*.image_count);
    try testing.expectEqual(@as(u32, 0), hdr.*.cover_image_index);

    try internalTeardown(mount);
}

test "fw_rabook_pipeline: tall cover downscales height only" {
    _ = fw_core.log.setByteSink(@ptrCast(&internalLogSink), null);
    try internalBuildEpubTall();
    const mount = try internalFreshVolume();
    var book: rabook_compile.epub_book_t = std.mem.zeroes(rabook_compile.epub_book_t);
    try internalOpenSEpub(&book);

    var bufs: rabook_compile.fw_rabook_buffers_t = undefined;
    var scr: rabook_compile.t.PipelineScratch = undefined;
    var arena: fw_imgdec.Scratch = undefined;
    internalMakeViews(&bufs, &scr, &arena);
    scr.max_image_edge = k_pl_clamp_edge;

    try testing.expectEqual(fw_core.err.k_ra8_ok, rabook_compile.abi.rabook_compile_from_epub(&book, &bufs, &scr, mount, "OUT.RAB"));
    try testing.expectEqual(fw_core.err.k_ra8_ok, epub_close(&book));

    _ = try readOutRab(mount);
    const hdr = fw_book.book_header(&s_pipe.readback);
    const imgs = fw_book.book_images(&s_pipe.readback);
    try testing.expectEqual(@as(u32, 1), hdr.*.image_count);
    try testing.expectEqual(k_pl_narrow_edge, imgs[0].width);
    try testing.expectEqual(k_pl_clamp_edge, imgs[0].height);

    try internalTeardown(mount);
}

test "fw_rabook_pipeline: gray8 profile stores 8-bpp rasters" {
    _ = fw_core.log.setByteSink(@ptrCast(&internalLogSink), null);
    try internalBuildEpubRaster();
    const mount = try internalFreshVolume();
    var book: rabook_compile.epub_book_t = std.mem.zeroes(rabook_compile.epub_book_t);
    try internalOpenSEpub(&book);

    var bufs: rabook_compile.fw_rabook_buffers_t = undefined;
    var scr: rabook_compile.t.PipelineScratch = undefined;
    var arena: fw_imgdec.Scratch = undefined;
    internalMakeViews(&bufs, &scr, &arena);
    scr.pixel_format = @intCast(fw_book.k_book_pixfmt_gray8);

    try testing.expectEqual(fw_core.err.k_ra8_ok, rabook_compile.abi.rabook_compile_from_epub(&book, &bufs, &scr, mount, "OUT.RAB"));
    try testing.expectEqual(fw_core.err.k_ra8_ok, epub_close(&book));

    _ = try readOutRab(mount);
    const hdr = fw_book.book_header(&s_pipe.readback);
    const imgs = fw_book.book_images(&s_pipe.readback);
    try testing.expectEqual(@as(u32, 2), hdr.*.image_count);
    for (0..hdr.*.image_count) |i| {
        try testing.expectEqual(@as(@TypeOf(imgs[i].format), @intCast(fw_book.k_book_image_gray4)), imgs[i].format);
        try testing.expectEqual(@as(@TypeOf(fw_book.book_image_pixfmt(&imgs[i])), @intCast(fw_book.k_book_pixfmt_gray8)), fw_book.book_image_pixfmt(&imgs[i]));
        try testing.expectEqual(@as(u32, imgs[i].width) * @as(u32, imgs[i].height), imgs[i].raw_size);
    }

    try internalTeardown(mount);
}

test "fw_rabook_pipeline: TOC titles attach to chapters" {
    _ = fw_core.log.setByteSink(@ptrCast(&internalLogSink), null);
    try internalBuildEpubToc();
    const mount = try internalFreshVolume();
    var book: rabook_compile.epub_book_t = std.mem.zeroes(rabook_compile.epub_book_t);
    try internalOpenSEpub(&book);

    var bufs: rabook_compile.fw_rabook_buffers_t = undefined;
    var scr: rabook_compile.t.PipelineScratch = undefined;
    var arena: fw_imgdec.Scratch = undefined;
    internalMakeViews(&bufs, &scr, &arena);

    try testing.expectEqual(fw_core.err.k_ra8_ok, rabook_compile.abi.rabook_compile_from_epub(&book, &bufs, &scr, mount, "OUT.RAB"));
    try testing.expectEqual(fw_core.err.k_ra8_ok, epub_close(&book));

    _ = try readOutRab(mount);
    const hdr = fw_book.book_header(&s_pipe.readback);
    const chaps = fw_book.book_chapters(&s_pipe.readback);
    try testing.expectEqual(@as(u32, 2), hdr.*.chapter_count);
    try testing.expectEqualStrings("Chapter One", std.mem.span(fw_book.book_string(&s_pipe.readback, chaps[0].title_off)));
    try testing.expectEqualStrings("Chapter Two", std.mem.span(fw_book.book_string(&s_pipe.readback, chaps[1].title_off)));

    try internalTeardown(mount);
}

test "fw_rabook_pipeline: absent CSS item skipped" {
    _ = fw_core.log.setByteSink(@ptrCast(&internalLogSink), null);
    try internalBuildEpubCss(false);
    const mount = try internalFreshVolume();
    var book: rabook_compile.epub_book_t = std.mem.zeroes(rabook_compile.epub_book_t);
    try internalOpenSEpub(&book);

    var bufs: rabook_compile.fw_rabook_buffers_t = undefined;
    var scr: rabook_compile.t.PipelineScratch = undefined;
    var arena: fw_imgdec.Scratch = undefined;
    internalMakeViews(&bufs, &scr, &arena);

    try testing.expectEqual(fw_core.err.k_ra8_ok, rabook_compile.abi.rabook_compile_from_epub(&book, &bufs, &scr, mount, "OUT.RAB"));
    try testing.expectEqual(fw_core.err.k_ra8_ok, epub_close(&book));

    _ = try readOutRab(mount);
    const hdr = fw_book.book_header(&s_pipe.readback);
    try testing.expectEqual(@as(u32, 0), hdr.*.stylesheet_count);
    try testing.expectEqual(@as(u32, 1), hdr.*.chapter_count);

    try internalTeardown(mount);
}

test "fw_rabook_pipeline: CSS load error propagates" {
    _ = fw_core.log.setByteSink(@ptrCast(&internalLogSink), null);
    try internalBuildEpubCss(true);
    const mount = try internalFreshVolume();
    var book: rabook_compile.epub_book_t = std.mem.zeroes(rabook_compile.epub_book_t);
    try internalOpenSEpub(&book);

    var bufs: rabook_compile.fw_rabook_buffers_t = undefined;
    var scr: rabook_compile.t.PipelineScratch = undefined;
    var arena: fw_imgdec.Scratch = undefined;
    internalMakeViews(&bufs, &scr, &arena);
    scr.css_cap = 4;

    try testing.expectEqual(fw_core.err.k_ra8_err_no_mem, rabook_compile.abi.rabook_compile_from_epub(&book, &bufs, &scr, mount, "OUT.RAB"));
    try testing.expectEqual(fw_core.err.k_ra8_ok, epub_close(&book));

    try internalTeardown(mount);
}

test "fw_rabook_pipeline: absent image item skipped" {
    _ = fw_core.log.setByteSink(@ptrCast(&internalLogSink), null);
    try internalBuildEpubImageAbsent();
    const mount = try internalFreshVolume();
    var book: rabook_compile.epub_book_t = std.mem.zeroes(rabook_compile.epub_book_t);
    try internalOpenSEpub(&book);

    var bufs: rabook_compile.fw_rabook_buffers_t = undefined;
    var scr: rabook_compile.t.PipelineScratch = undefined;
    var arena: fw_imgdec.Scratch = undefined;
    internalMakeViews(&bufs, &scr, &arena);

    try testing.expectEqual(fw_core.err.k_ra8_ok, rabook_compile.abi.rabook_compile_from_epub(&book, &bufs, &scr, mount, "OUT.RAB"));
    try testing.expectEqual(fw_core.err.k_ra8_ok, epub_close(&book));

    _ = try readOutRab(mount);
    const hdr = fw_book.book_header(&s_pipe.readback);
    try testing.expectEqual(@as(u32, 0), hdr.*.image_count);
    try testing.expectEqual(fw_book.k_book_nil, hdr.*.cover_image_index);

    try internalTeardown(mount);
}

test "fw_rabook_pipeline: chapter overflow propagates" {
    _ = fw_core.log.setByteSink(@ptrCast(&internalLogSink), null);
    try internalBuildEpubChapter(s_chapter_xhtml);
    const mount = try internalFreshVolume();
    var book: rabook_compile.epub_book_t = std.mem.zeroes(rabook_compile.epub_book_t);
    try internalOpenSEpub(&book);

    var bufs: rabook_compile.fw_rabook_buffers_t = undefined;
    var scr: rabook_compile.t.PipelineScratch = undefined;
    var arena: fw_imgdec.Scratch = undefined;
    internalMakeViews(&bufs, &scr, &arena);
    scr.xhtml_cap = 4;

    try testing.expectEqual(fw_core.err.k_ra8_err_no_mem, rabook_compile.abi.rabook_compile_from_epub(&book, &bufs, &scr, mount, "OUT.RAB"));
    try testing.expectEqual(fw_core.err.k_ra8_ok, epub_close(&book));

    try internalTeardown(mount);
}

test "fw_rabook_pipeline: malformed chapter propagates" {
    _ = fw_core.log.setByteSink(@ptrCast(&internalLogSink), null);
    try internalBuildEpubChapter(s_chapter_plain);
    const mount = try internalFreshVolume();
    var book: rabook_compile.epub_book_t = std.mem.zeroes(rabook_compile.epub_book_t);
    try internalOpenSEpub(&book);

    var bufs: rabook_compile.fw_rabook_buffers_t = undefined;
    var scr: rabook_compile.t.PipelineScratch = undefined;
    var arena: fw_imgdec.Scratch = undefined;
    internalMakeViews(&bufs, &scr, &arena);

    try testing.expectEqual(fw_core.err.k_ra8_err_validation_failed, rabook_compile.abi.rabook_compile_from_epub(&book, &bufs, &scr, mount, "OUT.RAB"));
    try testing.expectEqual(fw_core.err.k_ra8_ok, epub_close(&book));

    try internalTeardown(mount);
}

test "fw_rabook_pipeline: compile-to-buffer + null guards" {
    _ = fw_core.log.setByteSink(@ptrCast(&internalLogSink), null);
    try internalBuildEpubChapter(s_chapter_xhtml);
    var book: rabook_compile.epub_book_t = std.mem.zeroes(rabook_compile.epub_book_t);
    try internalOpenSEpub(&book);

    var bufs: rabook_compile.fw_rabook_buffers_t = undefined;
    var scr: rabook_compile.t.PipelineScratch = undefined;
    var arena: fw_imgdec.Scratch = undefined;
    internalMakeViews(&bufs, &scr, &arena);

    var blob: ?*const anyopaque = null;
    var len: u32 = 0;
    try testing.expectEqual(fw_core.err.k_ra8_ok, rabook_compile.abi.rabook_compile_from_epub_to_buffer(&book, &bufs, &scr, &blob, &len));
    try testing.expect(blob != null and len > 0);
    try testing.expectEqual(fw_core.err.k_ra8_ok, fw_book.book_validate(blob, @intCast(len)));

    try testing.expectEqual(fw_core.err.k_ra8_err_null_ptr, rabook_compile.abi.rabook_compile_from_epub_to_buffer(null, &bufs, &scr, &blob, &len));
    try testing.expectEqual(fw_core.err.k_ra8_err_null_ptr, rabook_compile.abi.rabook_compile_from_epub_to_buffer(&book, &bufs, &scr, null, &len));
    try testing.expectEqual(fw_core.err.k_ra8_err_null_ptr, rabook_compile.abi.rabook_compile_from_epub_to_buffer(&book, &bufs, &scr, &blob, null));
    try testing.expectEqual(fw_core.err.k_ra8_ok, epub_close(&book));
}

test "fw_rabook_pipeline: filesystem entry null guards" {
    _ = fw_core.log.setByteSink(@ptrCast(&internalLogSink), null);
    try internalBuildEpubChapter(s_chapter_xhtml);
    const mount = try internalFreshVolume();
    var book: rabook_compile.epub_book_t = std.mem.zeroes(rabook_compile.epub_book_t);
    try internalOpenSEpub(&book);

    var bufs: rabook_compile.fw_rabook_buffers_t = undefined;
    var scr: rabook_compile.t.PipelineScratch = undefined;
    var arena: fw_imgdec.Scratch = undefined;
    internalMakeViews(&bufs, &scr, &arena);

    try testing.expectEqual(fw_core.err.k_ra8_err_null_ptr, rabook_compile.abi.rabook_compile_from_epub(null, &bufs, &scr, mount, "OUT.RAB"));
    try testing.expectEqual(fw_core.err.k_ra8_err_null_ptr, rabook_compile.abi.rabook_compile_from_epub(&book, &bufs, &scr, null, "OUT.RAB"));
    try testing.expectEqual(fw_core.err.k_ra8_err_null_ptr, rabook_compile.abi.rabook_compile_from_epub(&book, &bufs, &scr, mount, null));
    try testing.expectEqual(fw_core.err.k_ra8_ok, epub_close(&book));

    try internalTeardown(mount);
}

test "fw_rabook_pipeline: compile_init rejects bad arenas" {
    _ = fw_core.log.setByteSink(@ptrCast(&internalLogSink), null);
    try internalBuildEpubChapter(s_chapter_xhtml);
    var book: rabook_compile.epub_book_t = std.mem.zeroes(rabook_compile.epub_book_t);
    try internalOpenSEpub(&book);

    var bufs: rabook_compile.fw_rabook_buffers_t = undefined;
    var scr: rabook_compile.t.PipelineScratch = undefined;
    var arena: fw_imgdec.Scratch = undefined;
    internalMakeViews(&bufs, &scr, &arena);
    bufs.out = null;

    var blob: ?*const anyopaque = null;
    var len: u32 = 0;
    try testing.expectEqual(fw_core.err.k_ra8_err_null_ptr, rabook_compile.abi.rabook_compile_from_epub_to_buffer(&book, &bufs, &scr, &blob, &len));
    try testing.expectEqual(fw_core.err.k_ra8_ok, epub_close(&book));
}

test "fw_rabook_pipeline: closed book fails at chapter count" {
    _ = fw_core.log.setByteSink(@ptrCast(&internalLogSink), null);
    var book: rabook_compile.epub_book_t = std.mem.zeroes(rabook_compile.epub_book_t);

    var bufs: rabook_compile.fw_rabook_buffers_t = undefined;
    var scr: rabook_compile.t.PipelineScratch = undefined;
    var arena: fw_imgdec.Scratch = undefined;
    internalMakeViews(&bufs, &scr, &arena);

    var blob: ?*const anyopaque = null;
    var len: u32 = 0;
    try testing.expectEqual(fw_core.err.k_ra8_err_not_initialized, rabook_compile.abi.rabook_compile_from_epub_to_buffer(&book, &bufs, &scr, &blob, &len));
}
