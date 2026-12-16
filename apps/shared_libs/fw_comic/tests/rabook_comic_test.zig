//! End-to-end tests for streamed comic-page RABOOK production, ported from
//! `apps/shared_libs/fw_comic/tests/src/test_rabook_comic.c`.

const std = @import("std");
const fw_core = @import("fw_core");
const fw_book = @import("fw_book");
const fw_imgdec = @import("fw_imgdec");
const rc = @import("fw_rabook_compile");
const k_ra8_compress_scratch_bytes: usize = 229_376;
const TINFL_FLAG_PARSE_ZLIB_HEADER: c_int = 1;
const TINFL_FLAG_USING_NON_WRAPPING_OUTPUT_BUF: c_int = 4;

extern fn tinfl_decompress_mem_to_mem(
    pOut_buf: ?*anyopaque,
    out_buf_len: usize,
    pSrc_buf: ?*const anyopaque,
    src_buf_len: usize,
    flags: c_int,
) callconv(.c) usize;

const TINFL_DECOMPRESS_MEM_TO_MEM_FAILED: usize = std.math.maxInt(usize);

const comic_pages: u32 = 2;
const comic_chapters: u32 = 3;
const comic_nodes: u32 = 6;
const comic_attrs: u32 = 3;
const comic_images: u32 = 3;
const comic_strings: u32 = 2048;
const comic_codec_bytes: usize = 1024 * 1024;
const comic_pixel_bytes: usize = 256;
const comic_gray_bytes: usize = 64;
const comic_normalized_bytes: usize = 64;
const comic_image_spool: usize = 256;
const comic_flat_bytes: usize = 4096;
const comic_packed_bytes: usize = 8192;
const comic_chunk_bytes: u32 = 256;
const comic_deflate_bytes: usize = 512;
const comic_offsets: u32 = 32;
const comic_validate_bytes: usize = 512;

const comic_cap_none: u32 = 0;
const comic_strings_min: u32 = 1;
const comic_strings_tight: u32 = 32;

const comic_edge_unclamped: u16 = 0;
const comic_no_pages: u32 = 0;
const comic_no_bytes: u32 = 0;
const comic_one_page: u32 = 1;

const ComicMemory = struct {
    bytes: [*]u8 = undefined,
    capacity: u32 = 0,
    length: u32 = 0,
    short_write: bool = false,
};

const ComicCaps = struct {
    chapter_cap: u32,
    image_cap: u32,
    string_cap: u32,
};

const ComicFaultFixture = struct {
    comic: rc.fw_rabook_comic_t = .{},
    workspace: rc.fw_rabook_comic_workspace_t = .{},
    stb: fw_imgdec.Scratch = .{},
    webp: fw_imgdec.Scratch = .{},
    image: ComicMemory = .{},
    flat: ComicMemory = .{},
};

const s_bmp = [_]u8{
    0x42, 0x4D, 0x46, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x36, 0x00, 0x00, 0x00,
    0x28, 0x00, 0x00, 0x00, 0x02, 0x00, 0x00, 0x00, 0x02, 0x00, 0x00, 0x00, 0x01, 0x00,
    0x18, 0x00, 0x00, 0x00, 0x00, 0x00, 0x10, 0x00, 0x00, 0x00, 0x13, 0x0B, 0x00, 0x00,
    0x13, 0x0B, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0xFF, 0x00,
    0x00, 0xFF, 0xFF, 0xFF, 0x00, 0x00, 0x00, 0x00, 0xFF, 0x00, 0xFF, 0x00, 0x00, 0x00,
};

var s_image_bytes: [comic_image_spool]u8 = @splat(0);
var s_flat_bytes: [comic_flat_bytes]u8 = @splat(0);
var s_packed_bytes: [comic_packed_bytes]u8 = @splat(0);

fn internalMemoryWrite(
    memory: *ComicMemory,
    offset: u64,
    source: [*c]const u8,
    requested: u32,
    out_written: [*c]u32,
) fw_core.err.ra8_err_t {
    out_written[0] = 0;
    if ((offset > memory.capacity) or (@as(u64, requested) > (@as(u64, memory.capacity) - offset))) {
        return fw_core.err.k_ra8_err_invalid_size;
    }
    var accepted = requested;
    if (memory.short_write and (accepted != 0)) {
        accepted -= 1;
    }
    const off: usize = @intCast(offset);
    @memcpy(memory.bytes[off..][0..accepted], source[0..accepted]);
    const end: u32 = @as(u32, @intCast(offset)) + accepted;
    if (end > memory.length) {
        memory.length = end;
    }
    out_written[0] = accepted;
    return fw_core.err.k_ra8_ok;
}

fn internalImageWrite(
    ctx: ?*anyopaque,
    offset: u32,
    source: [*c]const u8,
    requested: u32,
    out_written: [*c]u32,
) callconv(.c) fw_core.err.ra8_err_t {
    const mem: *ComicMemory = @ptrCast(@alignCast(ctx.?));
    return internalMemoryWrite(mem, offset, source, requested, out_written);
}

fn internalImageWriteFault(
    ctx: ?*anyopaque,
    offset: u32,
    source: [*c]const u8,
    requested: u32,
    out_written: [*c]u32,
) callconv(.c) fw_core.err.ra8_err_t {
    _ = ctx;
    _ = offset;
    _ = source;
    _ = requested;
    out_written[0] = 0;
    return fw_core.err.k_ra8_err_hw_error;
}

fn internalMemoryReadProgress(
    ctx: ?*anyopaque,
    offset: u32,
    destination: [*c]u8,
    requested: u32,
    out_read: [*c]u32,
) callconv(.c) fw_core.err.ra8_err_t {
    const memory: *const ComicMemory = @ptrCast(@alignCast(ctx.?));
    out_read[0] = 0;
    if ((offset > memory.length) or (requested > (memory.length - offset))) {
        return fw_core.err.k_ra8_err_invalid_size;
    }
    @memcpy(destination[0..requested], memory.bytes[offset..][0..requested]);
    out_read[0] = requested;
    return fw_core.err.k_ra8_ok;
}

fn internalFlatAppend(
    ctx: ?*anyopaque,
    source: [*c]const u8,
    requested: u32,
    out_written: [*c]u32,
) callconv(.c) fw_core.err.ra8_err_t {
    const memory: *ComicMemory = @ptrCast(@alignCast(ctx.?));
    return internalMemoryWrite(memory, memory.length, source, requested, out_written);
}

fn internalFlatRead(
    ctx: ?*anyopaque,
    offset: u32,
    destination: [*c]u8,
    requested: u32,
    out_read: [*c]u32,
) callconv(.c) fw_core.err.ra8_err_t {
    return internalMemoryReadProgress(ctx, offset, destination, requested, out_read);
}

fn internalPackedWrite(
    ctx: ?*anyopaque,
    offset: u64,
    source: [*c]const u8,
    requested: u32,
    out_written: [*c]u32,
) callconv(.c) fw_core.err.ra8_err_t {
    const mem: *ComicMemory = @ptrCast(@alignCast(ctx.?));
    return internalMemoryWrite(mem, offset, source, requested, out_written);
}

fn internalPackedRead(
    ctx: ?*anyopaque,
    offset: u64,
    destination: [*c]u8,
    length: u32,
) callconv(.c) fw_core.err.ra8_err_t {
    const memory: *const ComicMemory = @ptrCast(@alignCast(ctx.?));
    if ((offset > memory.length) or (@as(u64, length) > (@as(u64, memory.length) - offset))) {
        return fw_core.err.k_ra8_err_invalid_size;
    }
    const off: usize = @intCast(offset);
    @memcpy(destination[0..length], memory.bytes[off..][0..length]);
    return fw_core.err.k_ra8_ok;
}

fn internalInflate(
    source: ?*const anyopaque,
    source_size: usize,
    destination: ?*anyopaque,
    destination_cap: usize,
    out_size: [*c]usize,
) callconv(.c) fw_core.err.ra8_err_t {
    const flags: c_int = @intCast(TINFL_FLAG_PARSE_ZLIB_HEADER | TINFL_FLAG_USING_NON_WRAPPING_OUTPUT_BUF);
    const result = tinfl_decompress_mem_to_mem(destination, destination_cap, source, source_size, flags);
    if (result == TINFL_DECOMPRESS_MEM_TO_MEM_FAILED) {
        return fw_core.err.k_ra8_err_validation_failed;
    }
    out_size[0] = result;
    return fw_core.err.k_ra8_ok;
}

var s_chapters: [comic_chapters]rc.t.BookChapter = @splat(.{});
var s_nodes: [comic_nodes]rc.t.BookNode = @splat(.{});
var s_attrs: [comic_attrs]rc.t.BookAttr = @splat(.{});
var s_styles: [1]rc.t.BookStylesheet = @splat(.{});
var s_images: [comic_images]rc.t.BookImage = @splat(.{});
var s_strings: [comic_strings]u8 = @splat(0);
var s_dummy_image_pool: [1]u8 = @splat(0);
var s_dummy_output: [1]u8 = @splat(0);
var s_stb_arena: [comic_codec_bytes]u8 align(16) = @splat(0);
var s_webp_arena: [comic_codec_bytes]u8 align(16) = @splat(0);
var s_rgba: [comic_pixel_bytes]u8 = @splat(0);
var s_gray: [comic_gray_bytes]u8 = @splat(0);
var s_normalized: [comic_normalized_bytes]u8 = @splat(0);
var s_stream_scratch: [comic_normalized_bytes]u8 = @splat(0);

fn internalWorkspace(stb: *fw_imgdec.Scratch, webp: *fw_imgdec.Scratch) rc.fw_rabook_comic_workspace_t {
    stb.* = .{ .base = &s_stb_arena, .cap = s_stb_arena.len };
    webp.* = .{ .base = &s_webp_arena, .cap = s_webp_arena.len };
    return .{
        .builder = .{
            .chapters = &s_chapters,
            .nodes = &s_nodes,
            .attrs = &s_attrs,
            .stylesheets = &s_styles,
            .images = &s_images,
            .string_pool = &s_strings,
            .image_pool = &s_dummy_image_pool,
            .out = &s_dummy_output,
            .chapter_cap = comic_chapters,
            .node_cap = comic_nodes,
            .attr_cap = comic_attrs,
            .stylesheet_cap = 1,
            .image_cap = comic_images,
            .string_cap = comic_strings,
            .image_pool_cap = s_dummy_image_pool.len,
            .out_cap = s_dummy_output.len,
        },
        .raster = .{
            .stb_arena = stb,
            .webp_arena = webp,
            .rgba = &s_rgba,
            .rgba_cap = s_rgba.len,
            .gray = &s_gray,
            .gray_cap = s_gray.len,
        },
        .normalized = &s_normalized,
        .normalized_cap = s_normalized.len,
        .stream_scratch = &s_stream_scratch,
        .stream_scratch_cap = s_stream_scratch.len,
    };
}

fn internalBuildFlat(image: *ComicMemory, flat: *ComicMemory) fw_core.err.ra8_err_t {
    var stb: fw_imgdec.Scratch = .{};
    var webp: fw_imgdec.Scratch = .{};
    const workspace = internalWorkspace(&stb, &webp);
    var comic: rc.fw_rabook_comic_t = .{};
    var result = rc.fw_rabook_comic_init(
        &comic,
        &workspace,
        internalMemoryReadProgress,
        internalImageWrite,
        image,
        0,
        fw_book.k_book_pixfmt_gray4,
    );
    if (result == fw_core.err.k_ra8_ok) {
        result = rc.fw_rabook_comic_add_page(&comic, "page-001.bmp", &s_bmp, s_bmp.len);
    }
    if (result == fw_core.err.k_ra8_ok) {
        result = rc.fw_rabook_comic_add_page(&comic, "page-002.bmp", &s_bmp, s_bmp.len);
    }
    const metadata: rc.fw_rabook_comic_metadata_t = .{
        .title = "Fetched Comic",
        .author = "C6 source",
        .language = "en",
        .identifier = "urn:ra8:test:comic",
    };
    if (result == fw_core.err.k_ra8_ok) {
        var flat_length: u32 = 0;
        result = rc.fw_rabook_comic_finish(&comic, &metadata, internalFlatAppend, flat, &flat_length);
        if ((result == fw_core.err.k_ra8_ok) and (flat_length != flat.length)) {
            result = fw_core.err.k_ra8_err_validation_failed;
        }
    }
    return result;
}

var s_chunk_input: [comic_chunk_bytes]u8 = @splat(0);
var s_deflate: [comic_deflate_bytes]u8 = @splat(0);
var s_reader_staging: [comic_deflate_bytes]u8 = @splat(0);
var s_reader_chunk: [comic_chunk_bytes]u8 = @splat(0);
var s_validate: [comic_validate_bytes]u8 = @splat(0);
var s_offsets: [comic_offsets]u64 = @splat(0);
var s_reader_offsets: [comic_offsets]u64 = @splat(0);
var s_compressor: [k_ra8_compress_scratch_bytes]u8 align(16) = @splat(0);

fn internalWrapAndValidate(flat: *const ComicMemory, packed_out: *ComicMemory, out_header: *fw_book.BookHeader) fw_core.err.ra8_err_t {
    var flat_reader = flat.*;
    var writer: rc.fw_rabook_container_workspace_t = .{
        .input = &s_chunk_input,
        .compressed = &s_deflate,
        .compressor = &s_compressor,
        .offsets = &s_offsets,
        .input_cap = s_chunk_input.len,
        .compressed_cap = s_deflate.len,
        .compressor_cap = s_compressor.len,
        .offset_cap = comic_offsets,
    };
    var packed_length: u64 = 0;
    var result = rc.fw_rabook_container_write(
        internalFlatRead,
        &flat_reader,
        flat_reader.length,
        comic_chunk_bytes,
        internalPackedWrite,
        packed_out,
        &writer,
        &packed_length,
    );
    if ((result == fw_core.err.k_ra8_ok) and (packed_length != packed_out.length)) {
        result = fw_core.err.k_ra8_err_validation_failed;
    }
    var reader: fw_book.BookChunked = .{};
    if (result == fw_core.err.k_ra8_ok) {
        result = fw_book.book_chunked_open(
            &reader,
            internalPackedRead,
            packed_out,
            packed_length,
            internalInflate,
            &s_reader_offsets,
            comic_offsets,
            &s_reader_staging,
            s_reader_staging.len,
        );
    }
    if (result == fw_core.err.k_ra8_ok) {
        result = fw_book.book_chunked_validate_strict(
            &reader,
            &s_reader_chunk,
            s_reader_chunk.len,
            &s_validate,
            s_validate.len,
            out_header,
        );
    }
    return result;
}

fn internalBeginCapped(fixture: *ComicFaultFixture, caps: *const ComicCaps) fw_core.err.ra8_err_t {
    fixture.* = .{};
    fixture.image = .{ .bytes = &s_image_bytes, .capacity = s_image_bytes.len };
    fixture.flat = .{ .bytes = &s_flat_bytes, .capacity = s_flat_bytes.len };
    fixture.workspace = internalWorkspace(&fixture.stb, &fixture.webp);
    fixture.workspace.builder.chapter_cap = caps.chapter_cap;
    fixture.workspace.builder.image_cap = caps.image_cap;
    fixture.workspace.builder.string_cap = caps.string_cap;
    return rc.fw_rabook_comic_init(
        &fixture.comic,
        &fixture.workspace,
        internalMemoryReadProgress,
        internalImageWrite,
        &fixture.image,
        comic_edge_unclamped,
        fw_book.k_book_pixfmt_gray4,
    );
}

fn internalExpectCappedAdd(caps: *const ComicCaps, expected: fw_core.err.ra8_err_t) !void {
    var fixture: ComicFaultFixture = .{};
    try std.testing.expectEqual(fw_core.err.k_ra8_ok, internalBeginCapped(&fixture, caps));
    try std.testing.expectEqual(expected, rc.fw_rabook_comic_add_page(&fixture.comic, "pg", &s_bmp, s_bmp.len));
    try std.testing.expectEqual(comic_no_pages, fixture.comic.page_count);
    try std.testing.expectEqual(
        fw_core.err.k_ra8_err_invalid_state,
        rc.fw_rabook_comic_add_page(&fixture.comic, "pg2", &s_bmp, s_bmp.len),
    );
}

fn internalExpectCappedFinish(
    caps: *const ComicCaps,
    metadata: ?*const rc.fw_rabook_comic_metadata_t,
    expected: fw_core.err.ra8_err_t,
) !void {
    var fixture: ComicFaultFixture = .{};
    try std.testing.expectEqual(fw_core.err.k_ra8_ok, internalBeginCapped(&fixture, caps));
    try std.testing.expectEqual(fw_core.err.k_ra8_ok, rc.fw_rabook_comic_add_page(&fixture.comic, "pg", &s_bmp, s_bmp.len));
    try std.testing.expectEqual(comic_one_page, fixture.comic.page_count);
    var flat_length: u32 = std.math.maxInt(u32);
    try std.testing.expectEqual(
        expected,
        rc.fw_rabook_comic_finish(&fixture.comic, metadata, internalFlatAppend, &fixture.flat, &flat_length),
    );
}

test "rabook comic: source images to strict RBKC" {
    var image: ComicMemory = .{ .bytes = &s_image_bytes, .capacity = s_image_bytes.len };
    var flat: ComicMemory = .{ .bytes = &s_flat_bytes, .capacity = s_flat_bytes.len };
    var packed_out: ComicMemory = .{ .bytes = &s_packed_bytes, .capacity = s_packed_bytes.len };
    try std.testing.expectEqual(fw_core.err.k_ra8_ok, internalBuildFlat(&image, &flat));
    try std.testing.expectEqual(fw_core.err.k_ra8_ok, fw_book.book_validate(flat.bytes, flat.length));
    var header: fw_book.BookHeader = .{};
    try std.testing.expectEqual(fw_core.err.k_ra8_ok, internalWrapAndValidate(&flat, &packed_out, &header));
    try std.testing.expectEqual(comic_pages, header.chapter_count);
    try std.testing.expectEqual(comic_pages, header.image_count);
    try std.testing.expectEqual(@as(u32, 0), header.cover_image_index);
    try std.testing.expectEqualStrings("Fetched Comic", std.mem.span(fw_book.book_string(flat.bytes, header.title_off)));
    const chapters = fw_book.book_chapters(flat.bytes);
    const nodes = fw_book.book_nodes(flat.bytes);
    try std.testing.expectEqualStrings("page-001.bmp", std.mem.span(fw_book.book_string(flat.bytes, chapters[0].href_off)));
    try std.testing.expectEqualStrings("body", std.mem.span(fw_book.book_node_name(flat.bytes, &nodes[chapters[0].root_node])));
    const image_node = &nodes[nodes[chapters[0].root_node].first_child];
    try std.testing.expectEqualStrings("img", std.mem.span(fw_book.book_node_name(flat.bytes, image_node)));
    const attr = &fw_book.book_attrs(flat.bytes)[image_node.first_attr];
    try std.testing.expectEqualStrings("src", std.mem.span(fw_book.book_string(flat.bytes, attr.name_off)));
    try std.testing.expectEqualStrings("page-001.bmp", std.mem.span(fw_book.book_string(flat.bytes, attr.value_off)));
    const images = fw_book.book_images(flat.bytes);
    try std.testing.expectEqual(@as(u32, 0), images[0].data_off);
    try std.testing.expectEqual(images[0].data_size, images[1].data_off);
    try std.testing.expectEqual(image.length, header.image_pool_size);
}

test "rabook comic: short spool write fails closed" {
    var image: ComicMemory = .{ .bytes = &s_image_bytes, .capacity = s_image_bytes.len, .short_write = true };
    var stb: fw_imgdec.Scratch = .{};
    var webp: fw_imgdec.Scratch = .{};
    const workspace = internalWorkspace(&stb, &webp);
    var comic: rc.fw_rabook_comic_t = .{};
    try std.testing.expectEqual(
        fw_core.err.k_ra8_ok,
        rc.fw_rabook_comic_init(&comic, &workspace, internalMemoryReadProgress, internalImageWrite, &image, 0, fw_book.k_book_pixfmt_gray4),
    );
    try std.testing.expectEqual(
        fw_core.err.k_ra8_err_invalid_size,
        rc.fw_rabook_comic_add_page(&comic, "page.bmp", &s_bmp, s_bmp.len),
    );
    const length_after_fault = image.length;
    try std.testing.expectEqual(@as(u32, 0), comic.page_count);
    try std.testing.expectEqual(
        fw_core.err.k_ra8_err_invalid_state,
        rc.fw_rabook_comic_add_page(&comic, "later.bmp", &s_bmp, s_bmp.len),
    );
    try std.testing.expectEqual(length_after_fault, image.length);
}

test "rabook comic: null comic rejected" {
    var image: ComicMemory = .{ .bytes = &s_image_bytes, .capacity = s_image_bytes.len };
    var flat: ComicMemory = .{ .bytes = &s_flat_bytes, .capacity = s_flat_bytes.len };
    var stb: fw_imgdec.Scratch = .{};
    var webp: fw_imgdec.Scratch = .{};
    const workspace = internalWorkspace(&stb, &webp);
    const metadata: rc.fw_rabook_comic_metadata_t = .{
        .title = "Comic",
        .author = "RA8",
        .language = "en",
        .identifier = "urn:ra8:test:null",
    };
    var flat_length: u32 = std.math.maxInt(u32);
    try std.testing.expectEqual(
        fw_core.err.k_ra8_err_null_ptr,
        rc.fw_rabook_comic_init(null, &workspace, internalMemoryReadProgress, internalImageWrite, &image, comic_edge_unclamped, fw_book.k_book_pixfmt_gray4),
    );
    try std.testing.expectEqual(
        fw_core.err.k_ra8_err_null_ptr,
        rc.fw_rabook_comic_add_page(null, "page.bmp", &s_bmp, s_bmp.len),
    );
    try std.testing.expectEqual(
        fw_core.err.k_ra8_err_null_ptr,
        rc.fw_rabook_comic_finish(null, &metadata, internalFlatAppend, &flat, &flat_length),
    );
    try std.testing.expectEqual(comic_no_bytes, image.length);
    try std.testing.expectEqual(comic_no_bytes, flat.length);
}

test "rabook comic: unbounded page id rejected" {
    const roomy: ComicCaps = .{ .chapter_cap = comic_chapters, .image_cap = comic_images, .string_cap = comic_strings };
    var fixture: ComicFaultFixture = .{};
    try std.testing.expectEqual(fw_core.err.k_ra8_ok, internalBeginCapped(&fixture, &roomy));
    const page_id: [rc.k_ra8_rabook_comic_string_max]u8 = @splat('x');
    try std.testing.expectEqual(
        fw_core.err.k_ra8_err_invalid_size,
        rc.fw_rabook_comic_add_page(&fixture.comic, @ptrCast(&page_id), &s_bmp, s_bmp.len),
    );
    try std.testing.expectEqual(comic_no_pages, fixture.comic.page_count);
    try std.testing.expectEqual(comic_no_bytes, fixture.image.length);
    try std.testing.expectEqual(
        fw_core.err.k_ra8_err_invalid_state,
        rc.fw_rabook_comic_add_page(&fixture.comic, "later.bmp", &s_bmp, s_bmp.len),
    );
}

test "rabook comic: empty then inactive finish" {
    const roomy: ComicCaps = .{ .chapter_cap = comic_chapters, .image_cap = comic_images, .string_cap = comic_strings };
    var fixture: ComicFaultFixture = .{};
    try std.testing.expectEqual(fw_core.err.k_ra8_ok, internalBeginCapped(&fixture, &roomy));
    const metadata: rc.fw_rabook_comic_metadata_t = .{
        .title = "Comic",
        .author = "RA8",
        .language = "en",
        .identifier = "urn:ra8:test:empty",
    };
    var flat_length: u32 = std.math.maxInt(u32);
    try std.testing.expectEqual(
        fw_core.err.k_ra8_err_empty,
        rc.fw_rabook_comic_finish(&fixture.comic, &metadata, internalFlatAppend, &fixture.flat, &flat_length),
    );
    try std.testing.expectEqual(comic_no_bytes, fixture.flat.length);
    try std.testing.expectEqual(
        fw_core.err.k_ra8_err_invalid_state,
        rc.fw_rabook_comic_finish(&fixture.comic, &metadata, internalFlatAppend, &fixture.flat, &flat_length),
    );
    try std.testing.expectEqual(comic_no_bytes, fixture.flat.length);
}

test "rabook comic: metadata guards" {
    const roomy: ComicCaps = .{ .chapter_cap = comic_chapters, .image_cap = comic_images, .string_cap = comic_strings };
    const tight: ComicCaps = .{ .chapter_cap = comic_chapters, .image_cap = comic_images, .string_cap = comic_strings_tight };
    const missing_title: rc.fw_rabook_comic_metadata_t = .{
        .title = null,
        .author = "RA8",
        .language = "en",
        .identifier = "urn:ra8:test:meta",
    };
    const long_title: rc.fw_rabook_comic_metadata_t = .{
        .title = "AAAAAAAAAAAAAAAAAAAAAAAA",
        .author = "RA8",
        .language = "en",
        .identifier = "urn:ra8:test:meta",
    };
    try internalExpectCappedFinish(&roomy, null, fw_core.err.k_ra8_err_null_ptr);
    try internalExpectCappedFinish(&roomy, &missing_title, fw_core.err.k_ra8_err_invalid_size);
    try internalExpectCappedFinish(&tight, &long_title, fw_core.err.k_ra8_err_no_mem);
}

test "rabook comic: builder capacity faults" {
    const no_strings: ComicCaps = .{ .chapter_cap = comic_chapters, .image_cap = comic_images, .string_cap = comic_strings_min };
    const no_images: ComicCaps = .{ .chapter_cap = comic_chapters, .image_cap = comic_cap_none, .string_cap = comic_strings };
    const no_chapters: ComicCaps = .{ .chapter_cap = comic_cap_none, .image_cap = comic_images, .string_cap = comic_strings };
    try internalExpectCappedAdd(&no_strings, fw_core.err.k_ra8_err_no_mem);
    try internalExpectCappedAdd(&no_images, fw_core.err.k_ra8_err_no_mem);
    try internalExpectCappedAdd(&no_chapters, fw_core.err.k_ra8_err_no_mem);
}

test "rabook comic: spool write error propagates" {
    var image: ComicMemory = .{ .bytes = &s_image_bytes, .capacity = s_image_bytes.len };
    var stb: fw_imgdec.Scratch = .{};
    var webp: fw_imgdec.Scratch = .{};
    const workspace = internalWorkspace(&stb, &webp);
    var comic: rc.fw_rabook_comic_t = .{};
    try std.testing.expectEqual(
        fw_core.err.k_ra8_ok,
        rc.fw_rabook_comic_init(&comic, &workspace, internalMemoryReadProgress, internalImageWriteFault, &image, comic_edge_unclamped, fw_book.k_book_pixfmt_gray4),
    );
    try std.testing.expectEqual(
        fw_core.err.k_ra8_err_hw_error,
        rc.fw_rabook_comic_add_page(&comic, "pg", &s_bmp, s_bmp.len),
    );
    try std.testing.expectEqual(comic_no_pages, comic.page_count);
    try std.testing.expectEqual(comic_no_bytes, image.length);
    try std.testing.expectEqual(
        fw_core.err.k_ra8_err_invalid_state,
        rc.fw_rabook_comic_add_page(&comic, "pg2", &s_bmp, s_bmp.len),
    );
}
