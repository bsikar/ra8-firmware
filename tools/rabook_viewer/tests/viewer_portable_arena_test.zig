//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Device-portable static-arena regression tests for `rabook_viewer`.
//! Exercises `ra8_viewer_reader_requirements_source` and `ra8_viewer_open_source`
//! over caller-owned static buffers without POSIX descriptors, hosted streams,
//! or libc heap calls, covering JOF, comic CBZ, EPUB reflow, compressed RBKC
//! `.rabook`, exact 1-byte workspace shortfall atomicity, faulted positioned
//! reads, and `ra8_stbtt_alloc_high_water`.

const std = @import("std");

pub const panic = std.debug.no_panic;
const abi = @import("viewer_api");

fn expectBool(ok: bool) !void {
    if (!ok) return error.TestExpectationFailed;
}

fn expectStr(expected: []const u8, actual: []const u8) !void {
    if (!std.mem.eql(u8, expected, actual)) return error.TestExpectationFailed;
}

fn expectEq(expected: anytype, actual: anytype) !void {
    if (expected != actual) return error.TestExpectationFailed;
}

const k_pt_reader_bytes: usize = 18 * 1024 * 1024;
const k_pt_tile_bytes: usize = @as(usize, abi.k_ra8_viewer_fb_width) * @as(usize, abi.k_ra8_viewer_fb_height) * 2;
const k_pt_jof_cap: usize = 1024;
const k_pt_zip_cap: usize = 8192;
const k_pt_book_cap: usize = 4096;
const k_pt_rbkc_cap: usize = 4096;
const k_pt_report_cap: usize = 256;
const k_pt_jof_w: u16 = 16;
const k_pt_jof_h: u16 = 16;
const k_pt_jof_bpp: u8 = 3;
const k_pt_jof_hdr_bytes: usize = 32;
const k_pt_jof_idx_bytes: usize = 8;
const k_pt_jof_ftr_bytes: usize = 16;
const k_pt_bmp_w: u32 = 4;
const k_pt_bmp_h: u32 = 4;
const k_pt_bmp_bpp_bits: u16 = 24;
const k_pt_bmp_file_hdr: usize = 14;
const k_pt_bmp_info_hdr: usize = 40;
const k_pt_bmp_hdr_bytes: usize = k_pt_bmp_file_hdr + k_pt_bmp_info_hdr;
const k_pt_bmp_px_bytes: usize = k_pt_bmp_w * k_pt_bmp_h * 3;
const k_pt_bmp_bytes: usize = k_pt_bmp_hdr_bytes + k_pt_bmp_px_bytes;
const k_pt_short_step: usize = 7;
const k_pt_chunk_bytes: u32 = 65536;
const k_pt_sentinel: u8 = 0xA5;
const k_pt_white_565: u16 = 0xFFFF;

const TdeflCompressor = abi.tdefl_compressor;

extern fn fw_deflate_init(
    d: *anyopaque,
    pPut_buf_func: ?*const anyopaque,
    pPut_buf_user: ?*anyopaque,
    flags: c_int,
) callconv(.c) c_int;

extern fn fw_deflate_step(
    d: *anyopaque,
    pIn_buf: ?*const anyopaque,
    pIn_buf_size: *usize,
    pOut_buf: ?*anyopaque,
    pOut_buf_size: *usize,
    flush: c_int,
) callconv(.c) c_int;

const TDEFL_WRITE_ZLIB_HEADER: c_int = 0x01000;
const TDEFL_STATUS_OKAY: c_int = 0;
const TDEFL_FINISH: c_int = 4;
const TDEFL_STATUS_DONE: c_int = 1;

const TestMemSource = struct {
    data: []const u8,
    max_step: usize = k_pt_short_step,
    calls: u32 = 0,
    fail_on_call: u32 = 0,
};

const TestZipEntry = struct {
    name: []const u8,
    payload: []const u8,
};

const TestFlatBook = extern struct {
    hdr: abi.book_header_t = std.mem.zeroes(abi.book_header_t),
    chapters: [1]abi.book_chapter_t = std.mem.zeroes([1]abi.book_chapter_t),
    nodes: [3]abi.book_node_t = std.mem.zeroes([3]abi.book_node_t),
    strings: [64]u8 = @splat(0),
};

var s_reader_ws: [k_pt_reader_bytes]u8 align(abi.k_c_max_align) = @splat(0);
var s_tile_ws: [k_pt_tile_bytes]u8 align(abi.k_c_max_align) = @splat(0);
var s_jof_buf: [k_pt_jof_cap]u8 = @splat(0);
var s_bmp_buf: [k_pt_bmp_bytes]u8 = @splat(0);
var s_cbz_buf: [k_pt_zip_cap]u8 = @splat(0);
var s_epub_buf: [k_pt_zip_cap]u8 = @splat(0);
var s_comp_buf: [k_pt_book_cap]u8 = @splat(0);
var s_rbkc_buf: [k_pt_rbkc_cap]u8 = @splat(0);
var s_tdefl: TdeflCompressor = std.mem.zeroes(TdeflCompressor);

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

fn hasInk(pixels: [*]const u16, count: usize) bool {
    for (pixels[0..count]) |px| {
        if (px != k_pt_white_565) return true;
    }
    return false;
}

fn memRead(
    ctx: ?*anyopaque,
    offset: u64,
    buffer: [*c]u8,
    length: usize,
    out_read: [*c]usize,
) callconv(.c) abi.ra8_err_t {
    if (out_read == null) return abi.k_ra8_err_null_ptr;
    out_read.* = 0;
    if (ctx == null or (buffer == null and length != 0)) return abi.k_ra8_err_null_ptr;
    const src: *TestMemSource = @ptrCast(@alignCast(ctx.?));
    src.calls += 1;
    if (src.fail_on_call != 0 and src.calls >= src.fail_on_call) return abi.k_ra8_fail;
    if (offset >= src.data.len or length == 0) return abi.k_ra8_ok;
    const off: usize = @intCast(offset);
    var step = @min(length, src.data.len - off);
    if (src.max_step != 0 and step > src.max_step) step = src.max_step;
    @memcpy(buffer[0..step], src.data[off .. off + step]);
    out_read.* = step;
    return abi.k_ra8_ok;
}

fn bindMemSource(state: *TestMemSource, data: []const u8) abi.fw_fmt_source_t {
    state.* = .{
        .data = data,
        .max_step = k_pt_short_step,
    };
    return .{
        .read_at = memRead,
        .validate = null,
        .ctx = state,
        .size = data.len,
    };
}

fn buildJof() usize {
    const payload_bytes: usize = @as(usize, k_pt_jof_w) * @as(usize, k_pt_jof_h) * @as(usize, k_pt_jof_bpp);
    const idx_off: usize = k_pt_jof_hdr_bytes + payload_bytes;
    const total_bytes: usize = idx_off + k_pt_jof_idx_bytes + k_pt_jof_ftr_bytes;
    if (total_bytes > s_jof_buf.len) return 0;

    @memset(s_jof_buf[0..total_bytes], 0);
    var pos: usize = 0;
    @memcpy(s_jof_buf[pos..][0..4], "JOF1");
    pos += 4;
    putU16(&s_jof_buf, &pos, k_pt_jof_w);
    putU16(&s_jof_buf, &pos, k_pt_jof_h);
    putU16(&s_jof_buf, &pos, k_pt_jof_w);
    putU16(&s_jof_buf, &pos, k_pt_jof_h);
    s_jof_buf[pos] = k_pt_jof_bpp;
    pos += 1;
    s_jof_buf[pos] = 0;
    pos += 1;
    putU16(&s_jof_buf, &pos, 0);
    putU32(&s_jof_buf, &pos, 1);
    pos = k_pt_jof_hdr_bytes;
    @memset(s_jof_buf[pos..][0..payload_bytes], 0x24);
    pos += payload_bytes;
    putU32(&s_jof_buf, &pos, @intCast(k_pt_jof_hdr_bytes));
    putU32(&s_jof_buf, &pos, @intCast(payload_bytes));
    putU32(&s_jof_buf, &pos, @intCast(idx_off));
    putU32(&s_jof_buf, &pos, 1);
    putU32(&s_jof_buf, &pos, @intCast(total_bytes));
    @memcpy(s_jof_buf[pos..][0..4], "JOFE");
    return total_bytes;
}

fn buildBmp() void {
    @memset(&s_bmp_buf, 0);
    s_bmp_buf[0] = 'B';
    s_bmp_buf[1] = 'M';
    var pos: usize = 2;
    putU32(&s_bmp_buf, &pos, @intCast(k_pt_bmp_bytes));
    putU32(&s_bmp_buf, &pos, 0);
    putU32(&s_bmp_buf, &pos, @intCast(k_pt_bmp_hdr_bytes));
    putU32(&s_bmp_buf, &pos, @intCast(k_pt_bmp_info_hdr));
    putU32(&s_bmp_buf, &pos, k_pt_bmp_w);
    putU32(&s_bmp_buf, &pos, k_pt_bmp_h);
    putU16(&s_bmp_buf, &pos, 1);
    putU16(&s_bmp_buf, &pos, k_pt_bmp_bpp_bits);
    @memset(s_bmp_buf[k_pt_bmp_hdr_bytes..][0..k_pt_bmp_px_bytes], 0x20);
}

fn zipLocal(
    buf: []u8,
    pos: *usize,
    ent: TestZipEntry,
    out_off: *u32,
    out_crc: *u32,
) bool {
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

fn zipCd(buf: []u8, pos: *usize, ent: TestZipEntry, crc: u32, off: u32) bool {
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

fn packZip(buf: []u8, entries: []const TestZipEntry) usize {
    var offs: [4]u32 = @splat(0);
    var crcs: [4]u32 = @splat(0);
    var pos: usize = 0;
    for (entries, 0..) |ent, i| {
        if (!zipLocal(buf, &pos, ent, &offs[i], &crcs[i])) return 0;
    }
    const cd_off: u32 = @intCast(pos);
    for (entries, 0..) |ent, i| {
        if (!zipCd(buf, &pos, ent, crcs[i], offs[i])) return 0;
    }
    const cd_len: u32 = @as(u32, @intCast(pos)) - cd_off;
    if (pos + 22 > buf.len) return 0;
    putU32(buf, &pos, 0x06054B50);
    putU16(buf, &pos, 0);
    putU16(buf, &pos, 0);
    putU16(buf, &pos, @intCast(entries.len));
    putU16(buf, &pos, @intCast(entries.len));
    putU32(buf, &pos, cd_len);
    putU32(buf, &pos, cd_off);
    putU16(buf, &pos, 0);
    return pos;
}

fn buildCbz() usize {
    buildBmp();
    const entries = [_]TestZipEntry{
        .{ .name = "01.bmp", .payload = s_bmp_buf[0..k_pt_bmp_bytes] },
    };
    return packZip(&s_cbz_buf, &entries);
}

fn buildEpub() usize {
    const k_mime = "application/epub+zip";
    const k_cnt =
        "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n" ++
        "<container version=\"1.0\" xmlns=\"urn:oasis:names:tc:opendocument:xmlns:container\">\n" ++
        "<rootfiles><rootfile full-path=\"OEBPS/content.opf\" " ++
        "media-type=\"application/oebps-package+xml\"/></rootfiles></container>\n";
    const k_opf =
        "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n" ++
        "<package xmlns=\"http://www.idpf.org/2007/opf\" version=\"3.0\" unique-identifier=\"id\">\n" ++
        "<metadata xmlns:dc=\"http://purl.org/dc/elements/1.1/\">" ++
        "<dc:identifier id=\"id\">urn:uuid:test</dc:identifier>" ++
        "<dc:title>Portable EPUB</dc:title><dc:language>en</dc:language></metadata>\n" ++
        "<manifest><item id=\"c1\" href=\"ch1.xhtml\" media-type=\"application/xhtml+xml\"/>" ++
        "</manifest>\n" ++
        "<spine><itemref idref=\"c1\"/></spine></package>\n";
    const k_xhtml =
        "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n" ++
        "<html xmlns=\"http://www.w3.org/1999/xhtml\"><body>" ++
        "<h1>Portable</h1><p>Static arena EPUB reflow check.</p></body></html>\n";
    const entries = [_]TestZipEntry{
        .{ .name = "mimetype", .payload = k_mime },
        .{ .name = "META-INF/container.xml", .payload = k_cnt },
        .{ .name = "OEBPS/content.opf", .payload = k_opf },
        .{ .name = "OEBPS/ch1.xhtml", .payload = k_xhtml },
    };
    return packZip(&s_epub_buf, &entries);
}

fn buildStaticFlatBook() TestFlatBook {
    const k_strs = "Book\x00Auth\x00en\x00urn:test\x00ch1.xhtml\x00body\x00p\x00Static RBKC page.\x00";
    var blob: TestFlatBook = .{};
    @memcpy(blob.strings[0..k_strs.len], k_strs);
    @memcpy(&blob.hdr.magic, "RABOOK1\x00");
    blob.hdr.format_version = 1;
    blob.hdr.total_size = @sizeOf(TestFlatBook);
    blob.hdr.title_off = 0;
    blob.hdr.author_off = 5;
    blob.hdr.language_off = 10;
    blob.hdr.identifier_off = 13;
    blob.hdr.cover_image_index = abi.k_book_nil;
    blob.hdr.chapter_count = 1;
    blob.hdr.chapter_off = @offsetOf(TestFlatBook, "chapters");
    blob.hdr.node_count = 3;
    blob.hdr.node_off = @offsetOf(TestFlatBook, "nodes");
    blob.hdr.attr_off = @offsetOf(TestFlatBook, "strings");
    blob.hdr.stylesheet_off = @offsetOf(TestFlatBook, "strings");
    blob.hdr.image_off = @offsetOf(TestFlatBook, "strings");
    blob.hdr.string_off = @offsetOf(TestFlatBook, "strings");
    blob.hdr.string_size = blob.strings.len;
    blob.hdr.image_pool_off = @sizeOf(TestFlatBook);
    blob.chapters[0] = .{ .title_off = 0, .href_off = 22, .root_node = 0 };
    blob.nodes[0] = .{ .kind = abi.k_book_node_element, .name_off = 32, .first_attr = abi.k_book_nil, .first_child = 1, .next_sibling = abi.k_book_nil };
    blob.nodes[1] = .{ .kind = abi.k_book_node_element, .name_off = 37, .first_attr = abi.k_book_nil, .first_child = 2, .next_sibling = abi.k_book_nil };
    blob.nodes[2] = .{ .kind = abi.k_book_node_text, .text_off = 39, .first_attr = abi.k_book_nil, .first_child = abi.k_book_nil, .next_sibling = abi.k_book_nil };
    const blob_bytes = std.mem.asBytes(&blob);
    blob.hdr.crc32_val = std.hash.Crc32.hash(blob_bytes[@sizeOf(abi.book_header_t)..]);
    return blob;
}

fn buildRbkc() usize {
    var blob = buildStaticFlatBook();

    if (fw_deflate_init(&s_tdefl, null, null, TDEFL_WRITE_ZLIB_HEADER | 256) != TDEFL_STATUS_OKAY) {
        return 0;
    }
    var in_len: usize = @sizeOf(TestFlatBook);
    var out_len: usize = s_comp_buf.len;
    if (fw_deflate_step(&s_tdefl, &blob, &in_len, &s_comp_buf, &out_len, TDEFL_FINISH) != TDEFL_STATUS_DONE or
        in_len != @sizeOf(TestFlatBook) or
        (40 + out_len) > s_rbkc_buf.len)
    {
        return 0;
    }
    var pos: usize = 0;
    @memcpy(s_rbkc_buf[pos..][0..4], "RBKC");
    pos += 4;
    putU32(&s_rbkc_buf, &pos, k_pt_chunk_bytes);
    putU64(&s_rbkc_buf, &pos, @sizeOf(TestFlatBook));
    putU32(&s_rbkc_buf, &pos, 1);
    putU32(&s_rbkc_buf, &pos, 0);
    putU64(&s_rbkc_buf, &pos, 0);
    putU64(&s_rbkc_buf, &pos, out_len);
    @memcpy(s_rbkc_buf[pos..][0..out_len], s_comp_buf[0..out_len]);
    return pos + out_len;
}

fn checkShortBind(need: *const abi.ra8_viewer_reader_requirements_t) !void {
    try expectBool(need.required_bytes > 0 and need.required_bytes <= s_reader_ws.len);
    @memset(s_reader_ws[0..need.required_bytes], k_pt_sentinel);
    var reader: ?*abi.ra8_viewer_reader_t = @ptrFromInt(64);
    var report: abi.ra8_viewer_workspace_report_t = std.mem.zeroes(abi.ra8_viewer_workspace_report_t);
    try expectEq(
        abi.k_ra8_err_invalid_size,
        abi.ra8_viewer_reader_bind(&reader, &s_reader_ws, need.required_bytes - 1, need, &report),
    );
    try expectEq(@as(?*abi.ra8_viewer_reader_t, null), reader);
    try expectEq(need.required_bytes, report.required_bytes);
    try expectEq(need.required_bytes - 1, report.supplied_bytes);
    try expectEq(k_pt_sentinel, s_reader_ws[0]);
    try expectEq(k_pt_sentinel, s_reader_ws[need.required_bytes - 1]);
}

fn checkMetaAndCrc(
    reader: ?*abi.ra8_viewer_reader_t,
    format: abi.ra8_viewer_format_t,
    width: u32,
    height: u32,
    pixels: [*]const u16,
) !void {
    var meta: abi.ra8_viewer_book_metadata_t = std.mem.zeroes(abi.ra8_viewer_book_metadata_t);
    const merr = abi.ra8_viewer_book_metadata(reader, &meta);
    if (format == abi.k_ra8_viewer_format_epub or format == abi.k_ra8_viewer_format_rabook) {
        const want_title = if (format == abi.k_ra8_viewer_format_epub) "Portable EPUB" else "Book";
        try expectEq(abi.k_ra8_ok, merr);
        try expectStr(want_title, std.mem.span(meta.title));
        try expectEq(@as(u32, 1), meta.chapter_count);
        try expectEq(abi.ra8_viewer_page_count(reader), meta.page_count);
    } else {
        try expectEq(abi.k_ra8_err_not_supported, merr);
    }
    const px_bytes = @as(usize, width) * @as(usize, height) * @sizeOf(u16);
    const crc_a = std.hash.Crc32.hash(@as([*]const u8, @ptrCast(pixels))[0..px_bytes]);
    var w2: u32 = 0;
    var h2: u32 = 0;
    var p2: [*c]u16 = null;
    var rep2: abi.ra8_viewer_workspace_report_t = std.mem.zeroes(abi.ra8_viewer_workspace_report_t);
    try expectEq(
        abi.k_ra8_ok,
        abi.ra8_viewer_render_tile565(reader, 0, &s_tile_ws, s_tile_ws.len, &w2, &h2, &p2, &rep2),
    );
    try expectEq(width, w2);
    try expectEq(height, h2);
    const crc_b = std.hash.Crc32.hash(@as([*]const u8, @ptrCast(p2))[0..px_bytes]);
    try expectEq(crc_a, crc_b);
}

fn verifyFormat(
    format: abi.ra8_viewer_format_t,
    data: []const u8,
    expect_bmp_container: bool,
) !void {
    try expectBool(data.len > 0);
    var src_state: TestMemSource = .{ .data = data };
    const source = bindMemSource(&src_state, data);
    var need: abi.ra8_viewer_reader_requirements_t = std.mem.zeroes(abi.ra8_viewer_reader_requirements_t);
    try expectEq(
        abi.k_ra8_ok,
        abi.ra8_viewer_reader_requirements_source(format, &source, &need),
    );
    try checkShortBind(&need);

    var reader: ?*abi.ra8_viewer_reader_t = null;
    var report: abi.ra8_viewer_workspace_report_t = std.mem.zeroes(abi.ra8_viewer_workspace_report_t);
    try expectEq(
        abi.k_ra8_ok,
        abi.ra8_viewer_reader_bind(&reader, &s_reader_ws, s_reader_ws.len, &need, &report),
    );
    defer abi.ra8_viewer_close(reader);

    try expectEq(abi.k_ra8_ok, abi.ra8_viewer_open_source(reader, format, &source));
    try expectBool(abi.ra8_viewer_page_count(reader) > 0);
    try expectEq(abi.k_ra8_ok, abi.ra8_viewer_render_page(reader, 0));

    if (expect_bmp_container) {
        var name: abi.fw_imgdec_name_t = std.mem.zeroes(abi.fw_imgdec_name_t);
        try expectEq(abi.k_ra8_ok, abi.ra8_viewer_page_container(reader, 0, &name));
        try expectEq(abi.k_ra8_imgdec_format_bmp, name.format);
        try expectStr("bmp", std.mem.span(name.ext orelse ""));
        try expectStr("image/bmp", std.mem.span(name.mime orelse ""));
    }

    var width: u32 = 0;
    var height: u32 = 0;
    var pixels: [*c]u16 = null;
    var trep: abi.ra8_viewer_workspace_report_t = std.mem.zeroes(abi.ra8_viewer_workspace_report_t);
    try expectEq(
        abi.k_ra8_ok,
        abi.ra8_viewer_render_tile565(reader, 0, &s_tile_ws, s_tile_ws.len, &width, &height, &pixels, &trep),
    );
    try expectEq(@intFromPtr(&s_tile_ws), @intFromPtr(pixels));
    try expectBool(width > 0 and height > 0);
    try expectBool(hasInk(pixels, @as(usize, width) * @as(usize, height)));
    try checkMetaAndCrc(reader, format, width, height, pixels);
    abi.ra8_viewer_close(reader);
    try expectEq(@as(u32, 0), abi.ra8_viewer_page_count(reader));
}

fn verifyGuards(jof_len: usize) !void {
    var src_state: TestMemSource = .{ .data = s_jof_buf[0..jof_len] };
    const jof_src = bindMemSource(&src_state, s_jof_buf[0..jof_len]);
    var need: abi.ra8_viewer_reader_requirements_t = std.mem.zeroes(abi.ra8_viewer_reader_requirements_t);
    try expectEq(
        abi.k_ra8_err_not_supported,
        abi.ra8_viewer_reader_requirements_source(abi.k_ra8_viewer_format_comic_wrap, &jof_src, &need),
    );
    try expectEq(abi.k_ra8_viewer_format_comic, abi.ra8_viewer_classify_path("series.cbz"));
    try expectEq(abi.k_ra8_viewer_format_unknown, abi.ra8_viewer_classify_path(null));

    try expectEq(
        abi.k_ra8_ok,
        abi.ra8_viewer_reader_requirements_source(abi.k_ra8_viewer_format_jof, &jof_src, &need),
    );
    var reader: ?*abi.ra8_viewer_reader_t = null;
    var report: abi.ra8_viewer_workspace_report_t = std.mem.zeroes(abi.ra8_viewer_workspace_report_t);
    try expectEq(
        abi.k_ra8_ok,
        abi.ra8_viewer_reader_bind(&reader, &s_reader_ws, s_reader_ws.len, &need, &report),
    );
    defer abi.ra8_viewer_close(reader);

    try expectEq(
        abi.k_ra8_err_invalid_state,
        abi.ra8_viewer_open_source(reader, abi.k_ra8_viewer_format_comic, &jof_src),
    );

    var fault_state: TestMemSource = .{
        .data = s_jof_buf[0..jof_len],
        .max_step = k_pt_short_step,
        .calls = 0,
        .fail_on_call = 1,
    };
    const fault_src: abi.fw_fmt_source_t = .{
        .read_at = memRead,
        .validate = null,
        .ctx = &fault_state,
        .size = jof_len,
    };
    try expectEq(
        abi.k_ra8_fail,
        abi.ra8_viewer_open_source(reader, abi.k_ra8_viewer_format_jof, &fault_src),
    );
    abi.ra8_viewer_close(reader);

    var msg: [k_pt_report_cap]u8 = @splat(0);
    var out: abi.ra8_io_stream_t = std.mem.zeroes(abi.ra8_io_stream_t);
    var state: abi.ra8_io_stream_ram_state_t = std.mem.zeroes(abi.ra8_io_stream_ram_state_t);
    var used: u32 = 0;
    try expectEq(abi.k_ra8_ok, abi.ra8_io_stream_ram_init(&out, &state, &msg, msg.len));
    try expectEq(abi.k_ra8_ok, abi.priv_viewer_output_opened(&out, "mem.jof", 1));
    try expectEq(abi.k_ra8_ok, abi.ra8_io_stream_ram_used(&state, &used));
    try expectBool(used > 0);
}

test "portable arena supports JOF, CBZ, EPUB, RBKC, guards, and stbtt high-water" {
    const jof_len = buildJof();
    const cbz_len = buildCbz();
    const epub_len = buildEpub();
    const rbk_len = buildRbkc();

    try verifyFormat(abi.k_ra8_viewer_format_jof, s_jof_buf[0..jof_len], false);
    try verifyFormat(abi.k_ra8_viewer_format_comic, s_cbz_buf[0..cbz_len], true);
    try verifyFormat(abi.k_ra8_viewer_format_epub, s_epub_buf[0..epub_len], false);
    try verifyFormat(abi.k_ra8_viewer_format_rabook, s_rbkc_buf[0..rbk_len], false);
    try verifyGuards(jof_len);

    const stbtt_hw = abi.ra8_stbtt_alloc_high_water();
    try expectBool(stbtt_hw > 0 and stbtt_hw <= (96 * 1024));
}

pub fn runPortableArenaAll() !void {
    const jof_len = buildJof();
    const cbz_len = buildCbz();
    const epub_len = buildEpub();
    const rbk_len = buildRbkc();

    try verifyFormat(abi.k_ra8_viewer_format_jof, s_jof_buf[0..jof_len], false);
    try verifyFormat(abi.k_ra8_viewer_format_comic, s_cbz_buf[0..cbz_len], true);
    try verifyFormat(abi.k_ra8_viewer_format_epub, s_epub_buf[0..epub_len], false);
    try verifyFormat(abi.k_ra8_viewer_format_rabook, s_rbkc_buf[0..rbk_len], false);
    try verifyGuards(jof_len);

    const stbtt_hw = abi.ra8_stbtt_alloc_high_water();
    if (!(stbtt_hw > 0 and stbtt_hw <= (96 * 1024))) return error.InvalidHighWater;
}

export fn main(_: c_int, _: [*]?[*:0]u8) callconv(.c) c_int {
    runPortableArenaAll() catch return 1;
    return 0;
}
