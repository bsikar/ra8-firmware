//! MC/DC vectors for the streaming comic-to-RABOOK facade, ported from
//! `apps/shared_libs/fw_comic/tests/src/test_rabook_comic_mcdc.c`.

const std = @import("std");
const fw_core = @import("fw_core");
const fw_book = @import("fw_book");
const fw_imgdec = @import("fw_imgdec");
const rc = @import("fw_rabook_compile");

const mcdc_chapters: u32 = 2;
const mcdc_nodes: u32 = 4;
const mcdc_attrs: u32 = 2;
const mcdc_images: u32 = 2;
const mcdc_strings: u32 = 2048;
const mcdc_codec_bytes: usize = 1024 * 1024;
const mcdc_pixel_bytes: usize = 256;
const mcdc_gray_bytes: usize = 64;
const mcdc_normalized_bytes: usize = 64;
const mcdc_spool_bytes: usize = 256;
const mcdc_flat_bytes: usize = 4096;

const ComicMcdcMemory = struct {
    bytes: [*]u8 = undefined,
    capacity: u32 = 0,
    length: u32 = 0,
};

const ComicMcdcFixture = struct {
    comic: rc.fw_rabook_comic_t = .{},
    workspace: rc.fw_rabook_comic_workspace_t = .{},
    stb: fw_imgdec.Scratch = .{},
    webp: fw_imgdec.Scratch = .{},
    image: ComicMcdcMemory = .{},
    flat: ComicMcdcMemory = .{},
};

const s_bmp = [_]u8{
    0x42, 0x4D, 0x46, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x36, 0x00, 0x00, 0x00,
    0x28, 0x00, 0x00, 0x00, 0x02, 0x00, 0x00, 0x00, 0x02, 0x00, 0x00, 0x00, 0x01, 0x00,
    0x18, 0x00, 0x00, 0x00, 0x00, 0x00, 0x10, 0x00, 0x00, 0x00, 0x13, 0x0B, 0x00, 0x00,
    0x13, 0x0B, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0xFF, 0x00,
    0x00, 0xFF, 0xFF, 0xFF, 0x00, 0x00, 0x00, 0x00, 0xFF, 0x00, 0xFF, 0x00, 0x00, 0x00,
};

fn internalMemoryWrite(
    memory: *ComicMcdcMemory,
    offset: u32,
    source: [*c]const u8,
    requested: u32,
    out_written: [*c]u32,
) fw_core.err.ra8_err_t {
    out_written[0] = 0;
    if ((offset > memory.capacity) or (requested > (memory.capacity - offset))) {
        return fw_core.err.k_ra8_err_invalid_size;
    }
    @memcpy(memory.bytes[offset..][0..requested], source[0..requested]);
    const end = offset + requested;
    if (end > memory.length) {
        memory.length = end;
    }
    out_written[0] = requested;
    return fw_core.err.k_ra8_ok;
}

fn internalImageWrite(
    ctx: ?*anyopaque,
    offset: u32,
    source: [*c]const u8,
    requested: u32,
    out_written: [*c]u32,
) callconv(.c) fw_core.err.ra8_err_t {
    const mem: *ComicMcdcMemory = @ptrCast(@alignCast(ctx.?));
    return internalMemoryWrite(mem, offset, source, requested, out_written);
}

fn internalImageRead(
    ctx: ?*anyopaque,
    offset: u32,
    destination: [*c]u8,
    requested: u32,
    out_read: [*c]u32,
) callconv(.c) fw_core.err.ra8_err_t {
    const memory: *const ComicMcdcMemory = @ptrCast(@alignCast(ctx.?));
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
    const memory: *ComicMcdcMemory = @ptrCast(@alignCast(ctx.?));
    return internalMemoryWrite(memory, memory.length, source, requested, out_written);
}

var s_chapters: [mcdc_chapters]rc.t.BookChapter = @splat(.{});
var s_nodes: [mcdc_nodes]rc.t.BookNode = @splat(.{});
var s_attrs: [mcdc_attrs]rc.t.BookAttr = @splat(.{});
var s_styles: [1]rc.t.BookStylesheet = @splat(.{});
var s_images: [mcdc_images]rc.t.BookImage = @splat(.{});
var s_strings: [mcdc_strings]u8 = @splat(0);
var s_dummy_image_pool: [1]u8 = @splat(0);
var s_dummy_output: [1]u8 = @splat(0);
var s_stb_arena: [mcdc_codec_bytes]u8 align(16) = @splat(0);
var s_webp_arena: [mcdc_codec_bytes]u8 align(16) = @splat(0);
var s_rgba: [mcdc_pixel_bytes]u8 = @splat(0);
var s_gray: [mcdc_gray_bytes]u8 = @splat(0);
var s_normalized: [mcdc_normalized_bytes]u8 = @splat(0);
var s_stream_scratch: [mcdc_normalized_bytes]u8 = @splat(0);
var s_image_bytes: [mcdc_spool_bytes]u8 = @splat(0);
var s_flat_bytes: [mcdc_flat_bytes]u8 = @splat(0);

fn internalBindFixture(fixture: *ComicMcdcFixture, node_cap: u32) void {
    fixture.* = .{};
    fixture.image = .{ .bytes = &s_image_bytes, .capacity = s_image_bytes.len };
    fixture.flat = .{ .bytes = &s_flat_bytes, .capacity = s_flat_bytes.len };
    fixture.stb = .{ .base = &s_stb_arena, .cap = s_stb_arena.len };
    fixture.webp = .{ .base = &s_webp_arena, .cap = s_webp_arena.len };
    fixture.workspace.builder = .{
        .chapters = &s_chapters,
        .nodes = &s_nodes,
        .attrs = &s_attrs,
        .stylesheets = &s_styles,
        .images = &s_images,
        .string_pool = &s_strings,
        .image_pool = &s_dummy_image_pool,
        .out = &s_dummy_output,
        .chapter_cap = mcdc_chapters,
        .node_cap = node_cap,
        .attr_cap = mcdc_attrs,
        .stylesheet_cap = 1,
        .image_cap = mcdc_images,
        .string_cap = mcdc_strings,
        .image_pool_cap = s_dummy_image_pool.len,
        .out_cap = s_dummy_output.len,
    };
    fixture.workspace.raster = .{
        .stb_arena = &fixture.stb,
        .webp_arena = &fixture.webp,
        .rgba = &s_rgba,
        .rgba_cap = s_rgba.len,
        .gray = &s_gray,
        .gray_cap = s_gray.len,
    };
    fixture.workspace.normalized = &s_normalized;
    fixture.workspace.normalized_cap = s_normalized.len;
    fixture.workspace.stream_scratch = &s_stream_scratch;
    fixture.workspace.stream_scratch_cap = s_stream_scratch.len;
}

fn internalBeginFixture(fixture: *ComicMcdcFixture, node_cap: u32) fw_core.err.ra8_err_t {
    internalBindFixture(fixture, node_cap);
    return rc.fw_rabook_comic_init(
        &fixture.comic,
        &fixture.workspace,
        internalImageRead,
        internalImageWrite,
        &fixture.image,
        0,
        fw_book.k_book_pixfmt_gray4,
    );
}

fn internalExpectAdd(
    node_cap: u32,
    page_id: [*c]const u8,
    source: [*c]const u8,
    source_size: usize,
    expected: fw_core.err.ra8_err_t,
) !void {
    var fixture: ComicMcdcFixture = .{};
    try std.testing.expectEqual(fw_core.err.k_ra8_ok, internalBeginFixture(&fixture, node_cap));
    try std.testing.expectEqual(expected, rc.fw_rabook_comic_add_page(&fixture.comic, page_id, source, source_size));
}

fn internalExpectFinish(
    omit_write: bool,
    omit_ctx: bool,
    omit_length: bool,
    metadata: *const rc.fw_rabook_comic_metadata_t,
    expected: fw_core.err.ra8_err_t,
) !void {
    var fixture: ComicMcdcFixture = .{};
    try std.testing.expectEqual(fw_core.err.k_ra8_ok, internalBeginFixture(&fixture, mcdc_nodes));
    try std.testing.expectEqual(
        fw_core.err.k_ra8_ok,
        rc.fw_rabook_comic_add_page(&fixture.comic, "page.bmp", &s_bmp, s_bmp.len),
    );
    var flat_length: u32 = 0;
    const write: ?rc.fw_rabook_write_fn = if (omit_write) null else internalFlatAppend;
    const write_ctx: ?*anyopaque = if (omit_ctx) null else &fixture.flat;
    const length: [*c]u32 = if (omit_length) null else &flat_length;
    try std.testing.expectEqual(
        expected,
        rc.fw_rabook_comic_finish(&fixture.comic, metadata, write, write_ctx, length),
    );
}

test "rabook comic: init input MC/DC" {
    var fixture: ComicMcdcFixture = .{};
    internalBindFixture(&fixture, mcdc_nodes);
    try std.testing.expectEqual(
        fw_core.err.k_ra8_ok,
        rc.fw_rabook_comic_init(&fixture.comic, &fixture.workspace, internalImageRead, internalImageWrite, &fixture.image, 0, fw_book.k_book_pixfmt_gray4),
    );
    try std.testing.expectEqual(
        fw_core.err.k_ra8_err_null_ptr,
        rc.fw_rabook_comic_init(&fixture.comic, null, internalImageRead, internalImageWrite, &fixture.image, 0, fw_book.k_book_pixfmt_gray4),
    );
    try std.testing.expectEqual(
        fw_core.err.k_ra8_err_null_ptr,
        rc.fw_rabook_comic_init(&fixture.comic, &fixture.workspace, null, internalImageWrite, &fixture.image, 0, fw_book.k_book_pixfmt_gray4),
    );
    try std.testing.expectEqual(
        fw_core.err.k_ra8_err_null_ptr,
        rc.fw_rabook_comic_init(&fixture.comic, &fixture.workspace, internalImageRead, null, &fixture.image, 0, fw_book.k_book_pixfmt_gray4),
    );
    try std.testing.expectEqual(
        fw_core.err.k_ra8_err_null_ptr,
        rc.fw_rabook_comic_init(&fixture.comic, &fixture.workspace, internalImageRead, internalImageWrite, null, 0, fw_book.k_book_pixfmt_gray4),
    );
}

test "rabook comic: init workspace MC/DC" {
    var fixture: ComicMcdcFixture = .{};
    internalBindFixture(&fixture, mcdc_nodes);
    fixture.workspace.normalized = null;
    try std.testing.expectEqual(
        fw_core.err.k_ra8_err_null_ptr,
        rc.fw_rabook_comic_init(&fixture.comic, &fixture.workspace, internalImageRead, internalImageWrite, &fixture.image, 0, fw_book.k_book_pixfmt_gray4),
    );
    internalBindFixture(&fixture, mcdc_nodes);
    fixture.workspace.stream_scratch = null;
    try std.testing.expectEqual(
        fw_core.err.k_ra8_err_null_ptr,
        rc.fw_rabook_comic_init(&fixture.comic, &fixture.workspace, internalImageRead, internalImageWrite, &fixture.image, 0, fw_book.k_book_pixfmt_gray4),
    );
    internalBindFixture(&fixture, mcdc_nodes);
    fixture.workspace.normalized_cap = 0;
    try std.testing.expectEqual(
        fw_core.err.k_ra8_err_invalid_size,
        rc.fw_rabook_comic_init(&fixture.comic, &fixture.workspace, internalImageRead, internalImageWrite, &fixture.image, 0, fw_book.k_book_pixfmt_gray4),
    );
    internalBindFixture(&fixture, mcdc_nodes);
    fixture.workspace.stream_scratch_cap = 0;
    try std.testing.expectEqual(
        fw_core.err.k_ra8_err_invalid_size,
        rc.fw_rabook_comic_init(&fixture.comic, &fixture.workspace, internalImageRead, internalImageWrite, &fixture.image, 0, fw_book.k_book_pixfmt_gray4),
    );
}

test "rabook comic: init format MC/DC" {
    var fixture: ComicMcdcFixture = .{};
    internalBindFixture(&fixture, mcdc_nodes);
    try std.testing.expectEqual(
        fw_core.err.k_ra8_ok,
        rc.fw_rabook_comic_init(&fixture.comic, &fixture.workspace, internalImageRead, internalImageWrite, &fixture.image, 0, fw_book.k_book_pixfmt_gray8),
    );
    try std.testing.expectEqual(
        fw_core.err.k_ra8_err_invalid_arg,
        rc.fw_rabook_comic_init(&fixture.comic, &fixture.workspace, internalImageRead, internalImageWrite, &fixture.image, 0, std.math.maxInt(u8)),
    );
}

test "rabook comic: add-page MC/DC" {
    try internalExpectAdd(2, "page.bmp", &s_bmp, s_bmp.len, fw_core.err.k_ra8_ok);
    try internalExpectAdd(2, null, &s_bmp, s_bmp.len, fw_core.err.k_ra8_err_invalid_arg);
    try internalExpectAdd(2, "page.bmp", null, s_bmp.len, fw_core.err.k_ra8_err_invalid_arg);
    try internalExpectAdd(2, "page.bmp", &s_bmp, 0, fw_core.err.k_ra8_err_invalid_arg);
    try internalExpectAdd(0, "page.bmp", &s_bmp, s_bmp.len, fw_core.err.k_ra8_err_no_mem);
    try internalExpectAdd(1, "page.bmp", &s_bmp, s_bmp.len, fw_core.err.k_ra8_err_no_mem);
}

test "rabook comic: finish output MC/DC" {
    const metadata: rc.fw_rabook_comic_metadata_t = .{
        .title = "Comic",
        .author = "RA8",
        .language = "en",
        .identifier = "urn:ra8:mcdc",
    };
    try internalExpectFinish(false, false, false, &metadata, fw_core.err.k_ra8_ok);
    try internalExpectFinish(true, false, false, &metadata, fw_core.err.k_ra8_err_null_ptr);
    try internalExpectFinish(false, true, false, &metadata, fw_core.err.k_ra8_err_null_ptr);
    try internalExpectFinish(false, false, true, &metadata, fw_core.err.k_ra8_err_null_ptr);
}

test "rabook comic: metadata MC/DC" {
    const unterminated: [rc.k_ra8_rabook_comic_string_max]u8 = @splat('x');
    const good: rc.fw_rabook_comic_metadata_t = .{
        .title = "Comic",
        .author = "RA8",
        .language = "en",
        .identifier = "urn:ra8:mcdc",
    };
    var candidate = good;
    try internalExpectFinish(false, false, false, &candidate, fw_core.err.k_ra8_ok);
    candidate.title = @ptrCast(&unterminated);
    try internalExpectFinish(false, false, false, &candidate, fw_core.err.k_ra8_err_invalid_size);
    candidate = good;
    candidate.author = @ptrCast(&unterminated);
    try internalExpectFinish(false, false, false, &candidate, fw_core.err.k_ra8_err_invalid_size);
    candidate = good;
    candidate.language = @ptrCast(&unterminated);
    try internalExpectFinish(false, false, false, &candidate, fw_core.err.k_ra8_err_invalid_size);
    candidate = good;
    candidate.identifier = @ptrCast(&unterminated);
    try internalExpectFinish(false, false, false, &candidate, fw_core.err.k_ra8_err_invalid_size);
}
