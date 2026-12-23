//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Host integration tests for EPUB and RABOOK open, metadata, and render.
//! Synthesizes multi-chapter, multi-page `.epub`/`.epb`, compressed RBKC
//! `.rabook`/`.rbk`, and flat uncompressed `RABOOK1` fixtures plus malformed
//! and decompression-bomb inputs, proving exact workspace shortfall reporting,
//! metadata and chapter/page inspection, CRC32 parity against direct `reflow`,
//! forward/reverse page turns, dirty-workspace recovery, and reader reuse.

const std = @import("std");
const abi = @import("viewer_api");
const host_fd = @import("host_fd");

const k_test_reader_bytes: usize = 18 * 1024 * 1024;
const k_test_fb_pixels: usize = @as(usize, abi.k_ra8_viewer_fb_width) * @as(usize, abi.k_ra8_viewer_fb_height);
const k_test_tile_bytes: usize = k_test_fb_pixels * 2;
const k_test_white_rgb565: u16 = 0xFFFF;
const k_test_bg_rgb888: u32 = 0x00FFFFFF;
const k_test_body_color: u32 = 0xFF101010;
const k_test_link_color: u32 = 0xFF2A52BE;
const k_test_font_px: u16 = 24;
const k_test_zip_cap: usize = 32768;
const k_test_book_cap: usize = 16384;
const k_test_rbkc_cap: usize = 16384;
const k_test_xhtml_cap: usize = 16384;
const k_test_chunk_bytes: u32 = 65536;
const k_test_bomb_bytes: u64 = 128 * 1024 * 1024;
const k_test_sentinel: u8 = 0xA5;
const k_test_max_pages: usize = 16;
const k_test_chapters: u32 = 2;
const k_test_min_pages: u32 = 3;
const k_test_long_repeats: usize = 45;
const k_test_long_text_cap: usize = 8192;
const k_flat_node_count: usize = 8;
const k_flat_strings_cap: usize = 8192;

const TdeflCompressor = abi.tdefl_compressor;

extern fn fw_deflate_init(
    d: *anyopaque,
    pPut_buf_func: ?*const anyopaque,
    pPut_buf_user: ?*anyopaque,
    flags: i32,
) callconv(.c) i32;

extern fn fw_deflate_step(
    d: *anyopaque,
    pIn_buf: ?*const anyopaque,
    pIn_buf_size: *usize,
    pOut_buf: ?*anyopaque,
    pOut_buf_size: *usize,
    flush: i32,
) callconv(.c) i32;

const TDEFL_WRITE_ZLIB_HEADER: i32 = 0x01000;
const TDEFL_STATUS_OKAY: i32 = 0;
const TDEFL_FINISH: i32 = 4;
const TDEFL_STATUS_DONE: i32 = 1;

const TestFlatBook = extern struct {
    hdr: abi.book_header_t = std.mem.zeroes(abi.book_header_t),
    chapters: [k_test_chapters]abi.book_chapter_t = std.mem.zeroes([k_test_chapters]abi.book_chapter_t),
    nodes: [k_flat_node_count]abi.book_node_t = std.mem.zeroes([k_flat_node_count]abi.book_node_t),
    strings: [k_flat_strings_cap]u8 = @splat(0),
};

const ExpectedMeta = struct {
    title: []const u8,
    author: []const u8,
    language: []const u8,
    identifier: []const u8,
    chapter_count: u32,
    min_pages: u32,
    is_rtl: bool,
};

const RefCrcs = struct {
    page_count: u32 = 0,
    crc32: [k_test_max_pages]u32 = @splat(0),
};

const ZipEntry = struct {
    name: []const u8,
    payload: []const u8,
};

const FlatStrOffs = struct {
    tit: u32 = 0,
    auth: u32 = 0,
    lang: u32 = 0,
    id: u32 = 0,
    ch1: u32 = 0,
    ch2: u32 = 0,
    body: u32 = 0,
    h1: u32 = 0,
    p: u32 = 0,
    t1: u32 = 0,
    t2: u32 = 0,
};

var s_reader: [k_test_reader_bytes]u8 align(abi.k_c_max_align) = @splat(0);
var s_tile: [k_test_tile_bytes]u8 align(abi.k_c_max_align) = @splat(0);
var s_ref_fb: [k_test_fb_pixels]u16 align(abi.k_c_max_align) = @splat(0);
var s_ref_engine: abi.reflow_t = std.mem.zeroes(abi.reflow_t);
var s_ref_xhtml: [k_test_xhtml_cap]u8 = @splat(0);
var s_long_para: [k_test_long_text_cap]u8 = @splat(0);
var s_long_para_len: usize = 0;
var s_epub_ch2: [k_test_xhtml_cap]u8 = @splat(0);
var s_epub_ch2_len: usize = 0;
var s_flat_book: TestFlatBook = .{};
var s_test_tdefl: TdeflCompressor = std.mem.zeroes(TdeflCompressor);
var s_comp_buf: [k_test_book_cap]u8 = @splat(0);
var s_rbkc_buf: [k_test_rbkc_cap]u8 = @splat(0);
var s_zip_buf: [k_test_zip_cap]u8 = @splat(0);

const k_epub_ch1_xhtml =
    "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n" ++
    "<html xmlns=\"http://www.w3.org/1999/xhtml\"><body>" ++
    "<h1>Chapter 1</h1><p>EPUB integration fixture opening chapter.</p></body></html>\n";

fn hasContent(pixels: [*]const u16, count: usize) bool {
    for (pixels[0..count]) |px| {
        if (px != k_test_white_rgb565) return true;
    }
    return false;
}

fn crcPixels(pixels: [*]const u16, pixel_count: usize) u32 {
    const byte_len = pixel_count * @sizeOf(u16);
    return std.hash.Crc32.hash(@as([*]const u8, @ptrCast(pixels))[0..byte_len]);
}

fn writeFile(dir: std.Io.Dir, name: []const u8, data: []const u8) !void {
    var file = try dir.createFile(std.testing.io, name, .{});
    defer file.close(std.testing.io);
    try file.writeStreamingAll(std.testing.io, data);
}

fn putU16(dst: []u8, pos: *usize, v: u16) void {
    std.mem.writeInt(u16, dst[pos.*..][0..2], v, .little);
    pos.* += 2;
}

fn putU32(dst: []u8, pos: *usize, v: u32) void {
    std.mem.writeInt(u32, dst[pos.*..][0..4], v, .little);
    pos.* += 4;
}

fn putU64(dst: []u8, pos: *usize, v: u64) void {
    std.mem.writeInt(u64, dst[pos.*..][0..8], v, .little);
    pos.* += 8;
}

fn appendZipLocal(buf: []u8, pos: *usize, ent: ZipEntry, out_off: *u32, out_crc: *u32) bool {
    if (pos.* + 30 + ent.name.len + ent.payload.len > buf.len) return false;
    const crc = std.hash.Crc32.hash(ent.payload);
    out_off.* = @intCast(pos.*);
    out_crc.* = crc;
    putU32(buf, pos, 0x04034B50);
    putU16(buf, pos, 20);
    putU16(buf, pos, 0);
    putU16(buf, pos, 0);
    putU16(buf, pos, 0);
    putU16(buf, pos, 0);
    putU32(buf, pos, crc);
    putU32(buf, pos, @intCast(ent.payload.len));
    putU32(buf, pos, @intCast(ent.payload.len));
    putU16(buf, pos, @intCast(ent.name.len));
    putU16(buf, pos, 0);
    @memcpy(buf[pos.*..][0..ent.name.len], ent.name);
    pos.* += ent.name.len;
    @memcpy(buf[pos.*..][0..ent.payload.len], ent.payload);
    pos.* += ent.payload.len;
    return true;
}

fn appendZipCd(buf: []u8, pos: *usize, ent: ZipEntry, crc: u32, off: u32) bool {
    if (pos.* + 46 + ent.name.len > buf.len) return false;
    putU32(buf, pos, 0x02014B50);
    putU16(buf, pos, 20);
    putU16(buf, pos, 20);
    putU16(buf, pos, 0);
    putU16(buf, pos, 0);
    putU16(buf, pos, 0);
    putU16(buf, pos, 0);
    putU32(buf, pos, crc);
    putU32(buf, pos, @intCast(ent.payload.len));
    putU32(buf, pos, @intCast(ent.payload.len));
    putU16(buf, pos, @intCast(ent.name.len));
    putU16(buf, pos, 0);
    putU16(buf, pos, 0);
    putU16(buf, pos, 0);
    putU16(buf, pos, 0);
    putU32(buf, pos, 0);
    putU32(buf, pos, off);
    @memcpy(buf[pos.*..][0..ent.name.len], ent.name);
    pos.* += ent.name.len;
    return true;
}

fn packZip(entries: []const ZipEntry) usize {
    if (entries.len == 0 or entries.len > 6) return 0;
    var offs: [6]u32 = @splat(0);
    var crcs: [6]u32 = @splat(0);
    var pos: usize = 0;
    for (entries, 0..) |ent, i| {
        if (!appendZipLocal(&s_zip_buf, &pos, ent, &offs[i], &crcs[i])) return 0;
    }
    const cd_off: u32 = @intCast(pos);
    for (entries, 0..) |ent, i| {
        if (!appendZipCd(&s_zip_buf, &pos, ent, crcs[i], offs[i])) return 0;
    }
    const cd_len: u32 = @as(u32, @intCast(pos)) - cd_off;
    if (pos + 22 > s_zip_buf.len) return 0;
    putU32(&s_zip_buf, &pos, 0x06054B50);
    putU16(&s_zip_buf, &pos, 0);
    putU16(&s_zip_buf, &pos, 0);
    putU16(&s_zip_buf, &pos, @intCast(entries.len));
    putU16(&s_zip_buf, &pos, @intCast(entries.len));
    putU32(&s_zip_buf, &pos, cd_len);
    putU32(&s_zip_buf, &pos, cd_off);
    putU16(&s_zip_buf, &pos, 0);
    return pos;
}

fn prepareLongText() !void {
    const k_sentence =
        "Deterministic reflow pagination across multiple pages ensures every glyph " ++
        "lands at the exact baseline coordinate on host and target readers alike. ";
    var pos: usize = 0;
    for (0..k_test_long_repeats) |_| {
        try std.testing.expect(pos + k_sentence.len + 1 <= s_long_para.len);
        @memcpy(s_long_para[pos..][0..k_sentence.len], k_sentence);
        pos += k_sentence.len;
    }
    s_long_para[pos] = 0;
    s_long_para_len = pos;
    const ch2 = try std.fmt.bufPrint(
        &s_epub_ch2,
        "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n" ++
            "<html xmlns=\"http://www.w3.org/1999/xhtml\"><body>" ++
            "<h1>Chapter 2</h1><p>{s}</p></body></html>\n",
        .{s_long_para[0..s_long_para_len]},
    );
    s_epub_ch2_len = ch2.len;
}

fn buildEpubBytes() usize {
    const entries = [_]ZipEntry{
        .{ .name = "mimetype", .payload = "application/epub+zip" },
        .{
            .name = "META-INF/container.xml",
            .payload = "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n" ++
                "<container version=\"1.0\" xmlns=\"urn:oasis:names:tc:opendocument:xmlns:container\">\n" ++
                "<rootfiles><rootfile full-path=\"OEBPS/content.opf\" " ++
                "media-type=\"application/oebps-package+xml\"/></rootfiles></container>\n",
        },
        .{
            .name = "OEBPS/content.opf",
            .payload = "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n" ++
                "<package xmlns=\"http://www.idpf.org/2007/opf\" version=\"3.0\" unique-identifier=\"id\">\n" ++
                "<metadata xmlns:dc=\"http://purl.org/dc/elements/1.1/\">" ++
                "<dc:identifier id=\"id\">urn:uuid:viewer-reflow-epub</dc:identifier>" ++
                "<dc:title>Reflow Integration EPUB</dc:title>" ++
                "<dc:creator>Fixture Author</dc:creator>" ++
                "<dc:language>en</dc:language></metadata>\n" ++
                "<manifest>" ++
                "<item id=\"c1\" href=\"ch1.xhtml\" media-type=\"application/xhtml+xml\"/>" ++
                "<item id=\"c2\" href=\"ch2.xhtml\" media-type=\"application/xhtml+xml\"/>" ++
                "</manifest>\n" ++
                "<spine><itemref idref=\"c1\"/><itemref idref=\"c2\"/></spine></package>\n",
        },
        .{ .name = "OEBPS/ch1.xhtml", .payload = k_epub_ch1_xhtml },
        .{ .name = "OEBPS/ch2.xhtml", .payload = s_epub_ch2[0..s_epub_ch2_len] },
    };
    return packZip(&entries);
}

fn buildEmptySpineEpub() usize {
    const entries = [_]ZipEntry{
        .{ .name = "mimetype", .payload = "application/epub+zip" },
        .{
            .name = "META-INF/container.xml",
            .payload = "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n" ++
                "<container version=\"1.0\" xmlns=\"urn:oasis:names:tc:opendocument:xmlns:container\">\n" ++
                "<rootfiles><rootfile full-path=\"OEBPS/content.opf\" " ++
                "media-type=\"application/oebps-package+xml\"/></rootfiles></container>\n",
        },
        .{
            .name = "OEBPS/content.opf",
            .payload = "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n" ++
                "<package xmlns=\"http://www.idpf.org/2007/opf\" version=\"3.0\" unique-identifier=\"id\">\n" ++
                "<metadata xmlns:dc=\"http://purl.org/dc/elements/1.1/\">" ++
                "<dc:identifier id=\"id\">urn:uuid:empty</dc:identifier>" ++
                "<dc:title>Empty</dc:title><dc:language>en</dc:language></metadata>\n" ++
                "<manifest></manifest><spine></spine></package>\n",
        },
    };
    return packZip(&entries);
}

fn poolAdd(pool: []u8, cursor: *usize, text: []const u8, out_off: *u32) bool {
    const need = text.len + 1;
    if (cursor.* + need > pool.len) return false;
    out_off.* = @intCast(cursor.*);
    @memcpy(pool[cursor.*..][0..text.len], text);
    pool[cursor.* + text.len] = 0;
    cursor.* += need;
    return true;
}

fn buildFlatBook(flags: u32, chapter_count: u32, corrupt_crc: bool) bool {
    s_flat_book = .{};
    var o: FlatStrOffs = .{};
    var cur: usize = 0;
    const pool = &s_flat_book.strings;
    if (!poolAdd(pool, &cur, "Compiled Book", &o.tit) or
        !poolAdd(pool, &cur, "Book Author", &o.auth) or
        !poolAdd(pool, &cur, "en", &o.lang) or
        !poolAdd(pool, &cur, "urn:rabook-multi", &o.id) or
        !poolAdd(pool, &cur, "ch1.xhtml", &o.ch1) or
        !poolAdd(pool, &cur, "ch2.xhtml", &o.ch2) or
        !poolAdd(pool, &cur, "body", &o.body) or
        !poolAdd(pool, &cur, "h1", &o.h1) or
        !poolAdd(pool, &cur, "p", &o.p) or
        !poolAdd(pool, &cur, "Chapter One Opening", &o.t1) or
        !poolAdd(pool, &cur, s_long_para[0..s_long_para_len], &o.t2))
    {
        return false;
    }

    @memcpy(&s_flat_book.hdr.magic, "RABOOK1\x00");
    s_flat_book.hdr.format_version = abi.k_book_format_version;
    s_flat_book.hdr.total_size = @sizeOf(TestFlatBook);
    s_flat_book.hdr.flags = flags;
    s_flat_book.hdr.title_off = o.tit;
    s_flat_book.hdr.author_off = o.auth;
    s_flat_book.hdr.language_off = o.lang;
    s_flat_book.hdr.identifier_off = o.id;
    s_flat_book.hdr.cover_image_index = abi.k_book_nil;
    s_flat_book.hdr.chapter_count = chapter_count;
    s_flat_book.hdr.chapter_off = @offsetOf(TestFlatBook, "chapters");
    s_flat_book.hdr.node_count = k_flat_node_count;
    s_flat_book.hdr.node_off = @offsetOf(TestFlatBook, "nodes");
    s_flat_book.hdr.attr_off = @offsetOf(TestFlatBook, "strings");
    s_flat_book.hdr.stylesheet_off = @offsetOf(TestFlatBook, "strings");
    s_flat_book.hdr.image_off = @offsetOf(TestFlatBook, "strings");
    s_flat_book.hdr.string_off = @offsetOf(TestFlatBook, "strings");
    s_flat_book.hdr.string_size = s_flat_book.strings.len;
    s_flat_book.hdr.image_pool_off = @sizeOf(TestFlatBook);

    s_flat_book.chapters[0] = .{ .title_off = o.t1, .href_off = o.ch1, .root_node = 0 };
    s_flat_book.chapters[1] = .{ .title_off = o.tit, .href_off = o.ch2, .root_node = 3 };
    s_flat_book.nodes = .{
        .{ .kind = abi.k_book_node_element, .name_off = o.body, .first_attr = abi.k_book_nil, .first_child = 1, .next_sibling = abi.k_book_nil },
        .{ .kind = abi.k_book_node_element, .name_off = o.h1, .first_attr = abi.k_book_nil, .first_child = 2, .next_sibling = abi.k_book_nil },
        .{ .kind = abi.k_book_node_text, .text_off = o.t1, .first_attr = abi.k_book_nil, .first_child = abi.k_book_nil, .next_sibling = abi.k_book_nil },
        .{ .kind = abi.k_book_node_element, .name_off = o.body, .first_attr = abi.k_book_nil, .first_child = 4, .next_sibling = abi.k_book_nil },
        .{ .kind = abi.k_book_node_element, .name_off = o.h1, .first_attr = abi.k_book_nil, .first_child = 5, .next_sibling = 6 },
        .{ .kind = abi.k_book_node_text, .text_off = o.tit, .first_attr = abi.k_book_nil, .first_child = abi.k_book_nil, .next_sibling = abi.k_book_nil },
        .{ .kind = abi.k_book_node_element, .name_off = o.p, .first_attr = abi.k_book_nil, .first_child = 7, .next_sibling = abi.k_book_nil },
        .{ .kind = abi.k_book_node_text, .text_off = o.t2, .first_attr = abi.k_book_nil, .first_child = abi.k_book_nil, .next_sibling = abi.k_book_nil },
    };

    const flat_bytes = std.mem.asBytes(&s_flat_book);
    var crc = std.hash.Crc32.hash(flat_bytes[@sizeOf(abi.book_header_t)..]);
    if (corrupt_crc) crc ^= 1;
    s_flat_book.hdr.crc32_val = crc;
    return true;
}

fn packRbkc(declared_override: ?u64, corrupt_stream: bool) usize {
    if (fw_deflate_init(&s_test_tdefl, null, null, TDEFL_WRITE_ZLIB_HEADER | 256) != TDEFL_STATUS_OKAY) {
        return 0;
    }
    var in_len: usize = @sizeOf(TestFlatBook);
    var out_len: usize = s_comp_buf.len;
    if (fw_deflate_step(&s_test_tdefl, &s_flat_book, &in_len, &s_comp_buf, &out_len, TDEFL_FINISH) != TDEFL_STATUS_DONE or
        in_len != @sizeOf(TestFlatBook) or
        (40 + out_len) > s_rbkc_buf.len)
    {
        return 0;
    }
    if (corrupt_stream and out_len > 2) {
        s_comp_buf[out_len / 2] ^= k_test_sentinel;
    }
    var pos: usize = 0;
    @memcpy(s_rbkc_buf[pos..][0..abi.k_book_container_magic_len], "RBKC");
    pos += abi.k_book_container_magic_len;
    putU32(&s_rbkc_buf, &pos, k_test_chunk_bytes);
    putU64(&s_rbkc_buf, &pos, declared_override orelse @sizeOf(TestFlatBook));
    putU32(&s_rbkc_buf, &pos, 1);
    putU32(&s_rbkc_buf, &pos, 0);
    putU64(&s_rbkc_buf, &pos, 0);
    putU64(&s_rbkc_buf, &pos, out_len);
    @memcpy(s_rbkc_buf[pos..][0..out_len], s_comp_buf[0..out_len]);
    return pos + out_len;
}

fn refRenderChapter(xhtml: []const u8, out: *RefCrcs) !void {
    var local_pages: u32 = 0;
    try std.testing.expectEqual(
        abi.k_ra8_ok,
        abi.reflow_layout_chapter(&s_ref_engine, xhtml.ptr, xhtml.len, &local_pages),
    );
    try std.testing.expect(local_pages > 0);
    for (0..local_pages) |lp| {
        try std.testing.expect(out.page_count < k_test_max_pages);
        try std.testing.expectEqual(
            abi.k_ra8_ok,
            abi.fw_gfx_init(&s_ref_fb, abi.k_ra8_viewer_fb_width, abi.k_ra8_viewer_fb_height, abi.k_ra8_gfx_format_rgb565),
        );
        try std.testing.expectEqual(abi.k_ra8_ok, abi.fw_gfx_clear(k_test_bg_rgb888));
        try std.testing.expectEqual(abi.k_ra8_ok, abi.reflow_render_page(&s_ref_engine, @intCast(lp), &s_ref_fb));
        try std.testing.expect(hasContent(&s_ref_fb, k_test_fb_pixels));
        out.crc32[out.page_count] = crcPixels(&s_ref_fb, k_test_fb_pixels);
        out.page_count += 1;
    }
}

fn computeEpubRefCrcs() !RefCrcs {
    var out: RefCrcs = .{};
    try std.testing.expectEqual(
        abi.k_ra8_ok,
        abi.reflow_init(
            abi.k_ra8_viewer_fb_width,
            abi.k_ra8_viewer_fb_height,
            @ptrCast(&abi.g_ra8_font_literata_latin1),
            abi.g_ra8_font_literata_latin1_len,
            k_test_font_px,
            k_test_body_color,
            k_test_link_color,
            &s_ref_engine,
        ),
    );
    defer _ = abi.reflow_close(&s_ref_engine);
    try refRenderChapter(k_epub_ch1_xhtml, &out);
    try refRenderChapter(s_epub_ch2[0..s_epub_ch2_len], &out);
    try std.testing.expect(out.page_count >= k_test_min_pages);
    return out;
}

fn computeRabookRefCrcs() !RefCrcs {
    var out: RefCrcs = .{};
    try std.testing.expectEqual(abi.k_ra8_ok, abi.book_validate(&s_flat_book, @sizeOf(TestFlatBook)));
    try std.testing.expectEqual(
        abi.k_ra8_ok,
        abi.reflow_init(
            abi.k_ra8_viewer_fb_width,
            abi.k_ra8_viewer_fb_height,
            @ptrCast(&abi.g_ra8_font_literata_latin1),
            abi.g_ra8_font_literata_latin1_len,
            k_test_font_px,
            k_test_body_color,
            k_test_link_color,
            &s_ref_engine,
        ),
    );
    defer _ = abi.reflow_close(&s_ref_engine);
    const chapters = abi.book_header(&s_flat_book).chapter_count;
    for (0..chapters) |ch| {
        var xlen: usize = 0;
        try std.testing.expectEqual(
            abi.k_ra8_ok,
            abi.book_chapter_to_xhtml(&s_flat_book, @intCast(ch), &s_ref_xhtml, s_ref_xhtml.len, &xlen),
        );
        try refRenderChapter(s_ref_xhtml[0..xlen], &out);
    }
    try std.testing.expect(out.page_count >= k_test_min_pages);
    return out;
}

fn checkShortBind(need: *const abi.ra8_viewer_reader_requirements_t) !void {
    try std.testing.expect(need.required_bytes > 0 and need.required_bytes <= s_reader.len);
    @memset(s_reader[0..need.required_bytes], k_test_sentinel);
    var reader: ?*abi.ra8_viewer_reader_t = @ptrFromInt(64);
    var report: abi.ra8_viewer_workspace_report_t = std.mem.zeroes(abi.ra8_viewer_workspace_report_t);
    try std.testing.expectEqual(
        abi.k_ra8_err_invalid_size,
        abi.ra8_viewer_reader_bind(&reader, &s_reader, need.required_bytes - 1, need, &report),
    );
    try std.testing.expectEqual(@as(?*abi.ra8_viewer_reader_t, null), reader);
    try std.testing.expectEqual(need.required_bytes, report.required_bytes);
    try std.testing.expectEqual(need.required_bytes - 1, report.supplied_bytes);
    try std.testing.expectEqual(k_test_sentinel, s_reader[0]);
    try std.testing.expectEqual(k_test_sentinel, s_reader[need.required_bytes - 1]);
}

fn checkMetadata(reader: ?*const abi.ra8_viewer_reader_t, want: ExpectedMeta) !void {
    var meta: abi.ra8_viewer_book_metadata_t = std.mem.zeroes(abi.ra8_viewer_book_metadata_t);
    try std.testing.expectEqual(abi.k_ra8_ok, abi.ra8_viewer_book_metadata(reader, &meta));
    try std.testing.expectEqualStrings(want.title, std.mem.span(meta.title));
    try std.testing.expectEqualStrings(want.author, std.mem.span(meta.author));
    try std.testing.expectEqualStrings(want.language, std.mem.span(meta.language));
    try std.testing.expectEqualStrings(want.identifier, std.mem.span(meta.identifier));
    try std.testing.expectEqual(want.chapter_count, meta.chapter_count);
    try std.testing.expectEqual(abi.ra8_viewer_page_count(reader), meta.page_count);
    try std.testing.expect(meta.page_count >= want.min_pages);
    try std.testing.expectEqual(want.is_rtl, meta.is_rtl);
}

fn verifyPageCrc(reader: ?*abi.ra8_viewer_reader_t, page: u32, want_crc: u32) !void {
    var width: u32 = 0;
    var height: u32 = 0;
    var pixels: ?[*]u16 = null;
    var report: abi.ra8_viewer_workspace_report_t = std.mem.zeroes(abi.ra8_viewer_workspace_report_t);
    try std.testing.expectEqual(abi.k_ra8_ok, abi.ra8_viewer_render_page(reader, page));
    try std.testing.expectEqual(
        abi.k_ra8_ok,
        abi.ra8_viewer_render_tile565(reader, page, &s_tile, s_tile.len, &width, &height, &pixels, &report),
    );
    try std.testing.expectEqual(@intFromPtr(&s_tile), @intFromPtr(pixels));
    try std.testing.expectEqual(@as(u32, abi.k_ra8_viewer_fb_width), width);
    try std.testing.expectEqual(@as(u32, abi.k_ra8_viewer_fb_height), height);
    const count = @as(usize, width) * @as(usize, height);
    try std.testing.expect(hasContent(pixels.?, count));
    try std.testing.expectEqual(want_crc, crcPixels(pixels.?, count));
}

fn checkOpenGuards(reader: ?*abi.ra8_viewer_reader_t, pages: u32) !void {
    var required: usize = 0;
    var alignment: usize = 0;
    try std.testing.expectEqual(
        abi.k_ra8_ok,
        abi.ra8_viewer_tile_requirements(reader, 0, &required, &alignment),
    );
    try std.testing.expectEqual(s_tile.len, required);
    try std.testing.expect(alignment <= abi.k_c_max_align);

    var width: u32 = 0;
    var height: u32 = 0;
    var pixels: ?[*]u16 = null;
    var short_report: abi.ra8_viewer_workspace_report_t = std.mem.zeroes(abi.ra8_viewer_workspace_report_t);
    var cname: abi.fw_imgdec_name_t = std.mem.zeroes(abi.fw_imgdec_name_t);
    try std.testing.expectEqual(abi.k_ra8_err_out_of_range, abi.ra8_viewer_render_page(reader, pages));
    try std.testing.expectEqual(
        abi.k_ra8_err_invalid_size,
        abi.ra8_viewer_render_tile565(reader, 0, &s_tile, required - 1, &width, &height, &pixels, &short_report),
    );
    try std.testing.expectEqual(@as(?[*]u16, null), pixels);
    try std.testing.expectEqual(required, short_report.required_bytes);
    try std.testing.expectEqual(abi.k_ra8_err_not_supported, abi.ra8_viewer_page_container(reader, 0, &cname));
}

fn verifyDocument(path: [*:0]const u8, want_meta: ExpectedMeta, ref_crcs: *const RefCrcs) !void {
    var need: abi.ra8_viewer_reader_requirements_t = std.mem.zeroes(abi.ra8_viewer_reader_requirements_t);
    try std.testing.expectEqual(abi.k_ra8_ok, host_fd.ra8_viewer_reader_requirements(path, &need));
    try std.testing.expectEqual(abi.k_ra8_viewer_engine_reflow, need.engine);
    try checkShortBind(&need);

    var reader: ?*abi.ra8_viewer_reader_t = null;
    var report: abi.ra8_viewer_workspace_report_t = std.mem.zeroes(abi.ra8_viewer_workspace_report_t);
    try std.testing.expectEqual(
        abi.k_ra8_ok,
        abi.ra8_viewer_reader_bind(&reader, &s_reader, s_reader.len, &need, &report),
    );
    defer abi.ra8_viewer_close(reader);
    try std.testing.expectEqual(abi.k_ra8_ok, host_fd.ra8_viewer_open(reader, path));

    const pages = abi.ra8_viewer_page_count(reader);
    try std.testing.expectEqual(ref_crcs.page_count, pages);
    try checkMetadata(reader, want_meta);
    try checkOpenGuards(reader, pages);

    // Forward sweep across every chapter and page.
    for (0..pages) |p| {
        try verifyPageCrc(reader, @intCast(p), ref_crcs.crc32[p]);
    }
    // Reverse sweep proves deterministic chapter reload when turning back.
    for (0..pages) |i| {
        const p = pages - 1 - i;
        try verifyPageCrc(reader, @intCast(p), ref_crcs.crc32[p]);
    }
    try std.testing.expect(ref_crcs.crc32[0] != ref_crcs.crc32[1]);
    try std.testing.expect(ref_crcs.crc32[1] != ref_crcs.crc32[pages - 1]);

    abi.ra8_viewer_close(reader);
    var closed_meta: abi.ra8_viewer_book_metadata_t = std.mem.zeroes(abi.ra8_viewer_book_metadata_t);
    try std.testing.expectEqual(@as(u32, 0), abi.ra8_viewer_page_count(reader));
    try std.testing.expectEqual(abi.k_ra8_err_invalid_state, abi.ra8_viewer_book_metadata(reader, &closed_meta));
    try std.testing.expectEqual(abi.k_ra8_err_null_ptr, abi.ra8_viewer_book_metadata(null, &closed_meta));
    try std.testing.expectEqual(abi.k_ra8_err_null_ptr, abi.ra8_viewer_book_metadata(reader, null));
}

fn verifyRefusal(path: [*:0]const u8) !void {
    var need: abi.ra8_viewer_reader_requirements_t = std.mem.zeroes(abi.ra8_viewer_reader_requirements_t);
    try std.testing.expectEqual(abi.k_ra8_ok, host_fd.ra8_viewer_reader_requirements(path, &need));
    try std.testing.expect(need.required_bytes <= s_reader.len);
    @memset(s_reader[0..need.required_bytes], k_test_sentinel);
    var reader: ?*abi.ra8_viewer_reader_t = null;
    var report: abi.ra8_viewer_workspace_report_t = std.mem.zeroes(abi.ra8_viewer_workspace_report_t);
    try std.testing.expectEqual(
        abi.k_ra8_ok,
        abi.ra8_viewer_reader_bind(&reader, &s_reader, s_reader.len, &need, &report),
    );
    defer abi.ra8_viewer_close(reader);
    try std.testing.expect(host_fd.ra8_viewer_open(reader, path) != abi.k_ra8_ok);
    abi.ra8_viewer_close(reader);
    try std.testing.expectEqual(@as(u32, 0), abi.ra8_viewer_page_count(reader));
}

fn refuseBlob(dir: std.Io.Dir, dir_abs: []const u8, name: []const u8, data: []const u8) !void {
    try std.testing.expect(data.len > 0);
    try writeFile(dir, name, data);
    defer dir.deleteFile(std.testing.io, name) catch {};
    const path = try std.fmt.allocPrintSentinel(std.testing.allocator, "{s}/{s}", .{ dir_abs, name }, 0);
    defer std.testing.allocator.free(path);
    try verifyRefusal(path.ptr);
}

fn verifyDirtyRecovery(
    bad_path: [*:0]const u8,
    rabook_path: [*:0]const u8,
    rbk_crcs: *const RefCrcs,
    epub_path: [*:0]const u8,
    epub_crcs: *const RefCrcs,
) !void {
    var need: abi.ra8_viewer_reader_requirements_t = std.mem.zeroes(abi.ra8_viewer_reader_requirements_t);
    try std.testing.expectEqual(abi.k_ra8_ok, host_fd.ra8_viewer_reader_requirements(rabook_path, &need));
    @memset(s_reader[0..need.required_bytes], k_test_sentinel);
    var reader: ?*abi.ra8_viewer_reader_t = null;
    var report: abi.ra8_viewer_workspace_report_t = std.mem.zeroes(abi.ra8_viewer_workspace_report_t);
    try std.testing.expectEqual(
        abi.k_ra8_ok,
        abi.ra8_viewer_reader_bind(&reader, &s_reader, s_reader.len, &need, &report),
    );
    defer abi.ra8_viewer_close(reader);

    try std.testing.expect(host_fd.ra8_viewer_open(reader, bad_path) != abi.k_ra8_ok);
    try std.testing.expectEqual(@as(u32, 0), abi.ra8_viewer_page_count(reader));

    try std.testing.expectEqual(abi.k_ra8_ok, host_fd.ra8_viewer_open(reader, rabook_path));
    try verifyPageCrc(reader, 0, rbk_crcs.crc32[0]);
    abi.ra8_viewer_close(reader);

    try std.testing.expectEqual(abi.k_ra8_ok, host_fd.ra8_viewer_open(reader, epub_path));
    try verifyPageCrc(reader, 0, epub_crcs.crc32[0]);
    abi.ra8_viewer_close(reader);
    try std.testing.expectEqual(@as(u32, 0), abi.ra8_viewer_page_count(reader));
}

test "reflow workspace positive suite, dirty recovery, and malformed refusal suite" {
    try prepareLongText();
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const dir_abs = try tmp.dir.realPathFileAlloc(std.testing.io, ".", std.testing.allocator);
    defer std.testing.allocator.free(dir_abs);

    const epub_path = try std.fmt.allocPrintSentinel(std.testing.allocator, "{s}/sample.epub", .{dir_abs}, 0);
    defer std.testing.allocator.free(epub_path);
    const epb_path = try std.fmt.allocPrintSentinel(std.testing.allocator, "{s}/alias.epb", .{dir_abs}, 0);
    defer std.testing.allocator.free(epb_path);
    const rbkc_path = try std.fmt.allocPrintSentinel(std.testing.allocator, "{s}/sample.rabook", .{dir_abs}, 0);
    defer std.testing.allocator.free(rbkc_path);
    const rbk_path = try std.fmt.allocPrintSentinel(std.testing.allocator, "{s}/alias.rbk", .{dir_abs}, 0);
    defer std.testing.allocator.free(rbk_path);
    const flat_path = try std.fmt.allocPrintSentinel(std.testing.allocator, "{s}/flat_rtl.rabook", .{dir_abs}, 0);
    defer std.testing.allocator.free(flat_path);
    const bad_path = try std.fmt.allocPrintSentinel(std.testing.allocator, "{s}/bad_recover.rabook", .{dir_abs}, 0);
    defer std.testing.allocator.free(bad_path);

    const epub_len = buildEpubBytes();
    try std.testing.expect(epub_len > 0);
    try writeFile(tmp.dir, "sample.epub", s_zip_buf[0..epub_len]);
    try writeFile(tmp.dir, "alias.epb", s_zip_buf[0..epub_len]);

    const epub_meta: ExpectedMeta = .{
        .title = "Reflow Integration EPUB",
        .author = "Fixture Author",
        .language = "en",
        .identifier = "urn:uuid:viewer-reflow-epub",
        .chapter_count = k_test_chapters,
        .min_pages = k_test_min_pages,
        .is_rtl = false,
    };
    const rbk_meta: ExpectedMeta = .{
        .title = "Compiled Book",
        .author = "Book Author",
        .language = "en",
        .identifier = "urn:rabook-multi",
        .chapter_count = k_test_chapters,
        .min_pages = k_test_min_pages,
        .is_rtl = false,
    };
    var flat_meta = rbk_meta;
    flat_meta.is_rtl = true;

    const epub_crcs = try computeEpubRefCrcs();
    try verifyDocument(epub_path.ptr, epub_meta, &epub_crcs);
    try verifyDocument(epb_path.ptr, epub_meta, &epub_crcs);

    try std.testing.expect(buildFlatBook(0, k_test_chapters, false));
    const rbkc_len = packRbkc(null, false);
    try std.testing.expect(rbkc_len > 0);
    try writeFile(tmp.dir, "sample.rabook", s_rbkc_buf[0..rbkc_len]);
    try writeFile(tmp.dir, "alias.rbk", s_rbkc_buf[0..rbkc_len]);

    const rbk_crcs = try computeRabookRefCrcs();
    try verifyDocument(rbkc_path.ptr, rbk_meta, &rbk_crcs);
    try verifyDocument(rbk_path.ptr, rbk_meta, &rbk_crcs);

    try std.testing.expect(buildFlatBook(abi.k_book_flag_rtl, k_test_chapters, false));
    try writeFile(tmp.dir, "flat_rtl.rabook", std.mem.asBytes(&s_flat_book));
    try verifyDocument(flat_path.ptr, flat_meta, &rbk_crcs);

    const k_bad_rec = "NOPE\x00\x01\x02\x03\x04\x05\x06\x07".*;
    try writeFile(tmp.dir, "bad_recover.rabook", &k_bad_rec);
    try verifyDirtyRecovery(bad_path.ptr, rbkc_path.ptr, &rbk_crcs, epub_path.ptr, &epub_crcs);

    // Refusal suite.
    const k_bad_bytes = "BAD_DATA\x00\x01\x02\x03".*;
    var k_trunc_rbkc: [abi.k_book_container_header_len]u8 = @splat(0);
    @memcpy(k_trunc_rbkc[0..4], "RBKC");

    try refuseBlob(tmp.dir, dir_abs, "bad.epub", &k_bad_bytes);
    try refuseBlob(tmp.dir, dir_abs, "trunc.epub", s_zip_buf[0 .. epub_len / 3]);
    try refuseBlob(tmp.dir, dir_abs, "empty_spine.epub", s_zip_buf[0..buildEmptySpineEpub()]);
    try refuseBlob(tmp.dir, dir_abs, "bad.rabook", &k_bad_bytes);
    try refuseBlob(tmp.dir, dir_abs, "trunc_rbkc.rabook", &k_trunc_rbkc);

    try std.testing.expect(buildFlatBook(0, k_test_chapters, false));
    try refuseBlob(tmp.dir, dir_abs, "zero_rbkc.rabook", s_rbkc_buf[0..packRbkc(0, false)]);
    try refuseBlob(tmp.dir, dir_abs, "bomb_rbkc.rabook", s_rbkc_buf[0..packRbkc(k_test_bomb_bytes, false)]);
    try refuseBlob(tmp.dir, dir_abs, "corrupt_zlib.rabook", s_rbkc_buf[0..packRbkc(null, true)]);

    try std.testing.expect(buildFlatBook(0, k_test_chapters, true));
    try refuseBlob(tmp.dir, dir_abs, "bad_crc_flat.rabook", std.mem.asBytes(&s_flat_book));

    try std.testing.expect(buildFlatBook(0, 0, false));
    try refuseBlob(tmp.dir, dir_abs, "zero_chap_flat.rabook", std.mem.asBytes(&s_flat_book));
}
