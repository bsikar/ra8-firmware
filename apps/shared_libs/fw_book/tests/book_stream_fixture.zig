// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `apps/shared_libs/fw_book/tests/src/book_stream_fixture.c`
//! and `apps/shared_libs/fw_book/tests/inc/book_stream_fixture_internal.h`.

const std = @import("std");
const fw_core = @import("fw_core");
const book = @import("fw_book");

const ra8_err_t = fw_core.err.ra8_err_t;
const k_ra8_ok = fw_core.err.k_ra8_ok;
const k_ra8_err_invalid_arg = fw_core.err.k_ra8_err_invalid_arg;
const k_ra8_err_invalid_state = fw_core.err.k_ra8_err_invalid_state;
const k_ra8_err_invalid_size = fw_core.err.k_ra8_err_invalid_size;
const k_ra8_err_out_of_range = fw_core.err.k_ra8_err_out_of_range;
const k_ra8_err_range_check_failed = fw_core.err.k_ra8_err_range_check_failed;
const k_ra8_err_null_ptr = fw_core.err.k_ra8_err_null_ptr;
const k_ra8_err_hw_timeout = fw_core.err.k_ra8_err_hw_timeout;
const k_ra8_err_validation_failed = fw_core.err.k_ra8_err_validation_failed;
const fw_deflate = @import("fw_deflate");

pub const k_stream_strings: u32 = 64;
pub const k_stream_pool: u32 = 6;
pub const k_stream_chunk: u32 = 64;
pub const k_stream_compressed: u32 = 256;
pub const k_stream_packed: u32 = 2048;
pub const k_stream_offsets: u32 = 8;
pub const k_stream_validate_work: u32 = 17;

pub const StreamBook = extern struct {
    hdr: book.BookHeader,
    chapters: [1]book.BookChapter,
    nodes: [2]book.BookNode,
    attrs: [1]book.BookAttr,
    styles: [1]book.BookStylesheet,
    images: [2]book.BookImage,
    strings: [k_stream_strings]u8,
    pool: [k_stream_pool]u8,
};

pub const StreamMem = struct {
    data: [*]u8,
    len: u64,
    calls: u32 = 0,
    fail_call: u32 = 0,
};

pub const StreamGuardFixture = struct {
    file: StreamMem = undefined,
    table: [k_stream_offsets]u64 = @splat(0),
    reader: book.BookChunked = std.mem.zeroes(book.BookChunked),
};

pub var g_book: StreamBook = std.mem.zeroes(StreamBook);
pub var g_validate_work: [k_stream_validate_work]u8 = @splat(0);
pub var g_reader_staging: [k_stream_compressed]u8 = @splat(0);
pub var g_reader_chunk: [k_stream_chunk]u8 = @splat(0);

var s_packed: [k_stream_packed]u8 = @splat(0);

pub fn flatLen() u32 {
    return @offsetOf(StreamBook, "pool") + g_book.pool.len;
}

fn fixtureCrc32(data: []const u8) u32 {
    var crc: u32 = 0xFFFFFFFF;
    for (data) |byte| {
        crc ^= byte;
        for (0..8) |_| {
            const mask: u32 = if ((crc & 1) != 0) std.math.maxInt(u32) else 0;
            crc = (crc >> 1) ^ (0xEDB88320 & mask);
        }
    }
    return crc ^ 0xFFFFFFFF;
}

pub fn refreshCrc() void {
    const bytes = std.mem.asBytes(&g_book);
    const body = bytes[book.k_book_sizeof_header..flatLen()];
    g_book.hdr.crc32_val = fixtureCrc32(body);
}

fn intern(cursor: *u32, text: []const u8) u32 {
    const at = cursor.*;
    const len: u32 = @intCast(text.len + 1);
    std.debug.assert(len <= g_book.strings.len - at);
    @memcpy(g_book.strings[at..][0..text.len], text);
    g_book.strings[at + text.len] = 0;
    cursor.* += len;
    return at;
}

fn setupHeader() void {
    g_book = std.mem.zeroes(StreamBook);
    @memcpy(&g_book.hdr.magic, "RABOOK1\x00");
    g_book.hdr.format_version = book.k_book_format_version;
    g_book.hdr.total_size = flatLen();
    g_book.hdr.chapter_count = 1;
    g_book.hdr.chapter_off = @offsetOf(StreamBook, "chapters");
    g_book.hdr.node_count = 2;
    g_book.hdr.node_off = @offsetOf(StreamBook, "nodes");
    g_book.hdr.attr_count = 1;
    g_book.hdr.attr_off = @offsetOf(StreamBook, "attrs");
    g_book.hdr.stylesheet_count = 1;
    g_book.hdr.stylesheet_off = @offsetOf(StreamBook, "styles");
    g_book.hdr.image_count = 2;
    g_book.hdr.image_off = @offsetOf(StreamBook, "images");
    g_book.hdr.string_off = @offsetOf(StreamBook, "strings");
    g_book.hdr.string_size = g_book.strings.len;
    g_book.hdr.image_pool_off = @offsetOf(StreamBook, "pool");
    g_book.hdr.image_pool_size = g_book.pool.len;
}

pub fn setup() void {
    setupHeader();
    var cursor: u32 = 1;
    const body = intern(&cursor, "body");
    const klass = intern(&cursor, "class");
    const page = intern(&cursor, "page");
    const text = intern(&cursor, "hello");
    const title = intern(&cursor, "one");
    const href = intern(&cursor, "one.xhtml");
    const css = intern(&cursor, "p{}");
    const raster = intern(&cursor, "p.gray");
    const svg = intern(&cursor, "v.svg");
    g_book.hdr.title_off = title;
    g_book.hdr.author_off = 0;
    g_book.hdr.language_off = 0;
    g_book.hdr.identifier_off = 0;
    g_book.hdr.cover_image_index = 0;

    g_book.chapters[0] = .{
        .title_off = title,
        .href_off = href,
        .root_node = 0,
    };
    g_book.nodes[0] = .{
        .kind = @intCast(book.k_book_node_element),
        .reserved = 0,
        .attr_count = 1,
        .name_off = body,
        .text_off = 0,
        .first_attr = 0,
        .first_child = 1,
        .next_sibling = book.k_book_nil,
    };
    g_book.nodes[1] = .{
        .kind = @intCast(book.k_book_node_text),
        .reserved = 0,
        .attr_count = 0,
        .name_off = 0,
        .text_off = text,
        .first_attr = book.k_book_nil,
        .first_child = book.k_book_nil,
        .next_sibling = book.k_book_nil,
    };
    g_book.attrs[0] = .{
        .name_off = klass,
        .value_off = page,
    };
    g_book.styles[0] = .{
        .source_off = css,
        .scope_chapter = book.k_book_nil,
    };
    g_book.images[0] = .{
        .id_off = raster,
        .width = 2,
        .height = 2,
        .format = @intCast(book.k_book_image_gray4),
        .pixel_format = @intCast(book.k_book_pixfmt_gray4),
        .reserved2 = 0,
        .data_off = 0,
        .data_size = 2,
        .raw_size = 2,
    };
    g_book.images[1] = .{
        .id_off = svg,
        .width = 0,
        .height = 0,
        .format = @intCast(book.k_book_image_svg),
        .pixel_format = @intCast(book.k_book_pixfmt_gray4),
        .reserved2 = 0,
        .data_off = 2,
        .data_size = 4,
        .raw_size = 4,
    };
    g_book.pool[0] = 0x1F;
    g_book.pool[1] = 0xA5;
    @memcpy(g_book.pool[2..6], "<s/>");
    refreshCrc();
}

pub fn read(ctx: ?*anyopaque, offset: u64, dst: [*c]u8, len: u32) callconv(.c) ra8_err_t {
    const mem: *StreamMem = @ptrCast(@alignCast(ctx));
    mem.calls += 1;
    if (mem.fail_call != 0 and mem.calls == mem.fail_call) {
        return k_ra8_err_hw_timeout;
    }
    if (offset > mem.len or @as(u64, len) > (mem.len - offset)) {
        return k_ra8_err_out_of_range;
    }
    const off: usize = @intCast(offset);
    @memcpy(dst[0..len], mem.data[off..][0..len]);
    return k_ra8_ok;
}

pub fn validate() ra8_err_t {
    var mem: StreamMem = .{
        .data = @ptrCast(&g_book),
        .len = flatLen(),
    };
    var hdr = std.mem.zeroes(book.BookHeader);
    return book.book_validate_stream_strict(read, &mem, mem.len, &g_validate_work, g_validate_work.len, &hdr);
}

pub fn context(mem: *StreamMem) book.StreamValidate {
    mem.* = .{
        .data = @ptrCast(&g_book),
        .len = flatLen(),
    };
    return .{
        .read = read,
        .read_ctx = mem,
        .source_size = mem.len,
        .scratch = &g_validate_work,
        .scratch_cap = g_validate_work.len,
        .hdr = g_book.hdr,
    };
}

var s_deflater: fw_deflate.Deflater = .{};
var s_inflater: fw_deflate.Inflater = .{};

fn fixtureInflate(
    src: ?*const anyopaque,
    src_len: usize,
    dst: ?*anyopaque,
    dst_cap: usize,
    out_len: *usize,
) callconv(.c) ra8_err_t {
    const s_ptr: [*]const u8 = @ptrCast(src.?);
    const d_ptr: [*]u8 = @ptrCast(dst.?);
    const got = fw_deflate.zlibDecompressWith(&s_inflater, s_ptr[0..src_len], d_ptr[0..dst_cap]) catch {
        return k_ra8_err_invalid_size;
    };
    out_len.* = got.written;
    return k_ra8_ok;
}

fn writeRbkc(flat: []const u8, chunk_bytes: u32, out: []u8) !u64 {
    const count: u32 = @intCast(((flat.len - 1) / chunk_bytes) + 1);
    const hdr_len: usize = book.k_book_container_header_len;
    const tbl_len: usize = (@as(usize, count) + 1) * book.k_book_container_entry_len;
    const payload_off: usize = hdr_len + tbl_len;
    @memcpy(out[0..4], "RBKC");
    std.mem.writeInt(u32, out[4..8], chunk_bytes, .little);
    std.mem.writeInt(u64, out[8..16], flat.len, .little);
    std.mem.writeInt(u32, out[16..20], count, .little);
    std.mem.writeInt(u32, out[20..24], 0, .little);
    var pos: usize = payload_off;
    var flat_off: usize = 0;
    for (0..count) |i| {
        const want = @min(flat.len - flat_off, chunk_bytes);
        std.mem.writeInt(u64, out[hdr_len + i * 8 ..][0..8], pos - payload_off, .little);
        const n = try fw_deflate.zlibCompressWith(&s_deflater, flat[flat_off..][0..want], out[pos..], .{ .level = .best });
        pos += n;
        flat_off += want;
    }
    std.mem.writeInt(u64, out[hdr_len + count * 8 ..][0..8], pos - payload_off, .little);
    return pos;
}

pub fn openPacked(fixture: *StreamGuardFixture) !void {
    setup();
    @memset(&s_packed, 0);
    const flat_bytes = std.mem.asBytes(&g_book)[0..flatLen()];
    const packed_len = try writeRbkc(flat_bytes, k_stream_chunk, &s_packed);
    fixture.file = .{ .data = &s_packed, .len = packed_len };
    try std.testing.expectEqual(
        k_ra8_ok,
        book.book_chunked_open(
            &fixture.reader,
            read,
            &fixture.file,
            fixture.file.len,
            fixtureInflate,
            &fixture.table,
            fixture.table.len,
            &g_reader_staging,
            g_reader_staging.len,
        ),
    );
}
