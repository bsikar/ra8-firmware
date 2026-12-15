// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `apps/shared_libs/fw_book/tests/src/book_stream_fixture.c`
//! and `apps/shared_libs/fw_book/tests/inc/book_stream_fixture_internal.h`.

const std = @import("std");
const c = @import("c");

pub const k_stream_strings: u32 = 64;
pub const k_stream_pool: u32 = 6;
pub const k_stream_chunk: u32 = 64;
pub const k_stream_compressed: u32 = 256;
pub const k_stream_packed: u32 = 2048;
pub const k_stream_offsets: u32 = 8;
pub const k_stream_validate_work: u32 = 17;

pub const StreamBook = extern struct {
    hdr: c.book_header_t,
    chapters: [1]c.book_chapter_t,
    nodes: [2]c.book_node_t,
    attrs: [1]c.book_attr_t,
    styles: [1]c.book_stylesheet_t,
    images: [2]c.book_image_t,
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
    reader: c.book_chunked_t = std.mem.zeroes(c.book_chunked_t),
};

pub var g_book: StreamBook = std.mem.zeroes(StreamBook);
pub var g_validate_work: [k_stream_validate_work]u8 = @splat(0);
pub var g_reader_staging: [k_stream_compressed]u8 = @splat(0);
pub var g_reader_chunk: [k_stream_chunk]u8 = @splat(0);

var s_packed: [k_stream_packed]u8 = @splat(0);
var s_chunk_in: [k_stream_chunk]u8 = @splat(0);
var s_compressed: [k_stream_compressed]u8 = @splat(0);
var s_offsets: [k_stream_offsets]u64 = @splat(0);
var s_compressor: [c.k_ra8_compress_scratch_bytes]u8 align(@alignOf(usize)) = @splat(0);
var s_tinfl: c.tinfl_decompressor = std.mem.zeroes(c.tinfl_decompressor);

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
    const body = bytes[c.k_book_sizeof_header..flatLen()];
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
    g_book.hdr.format_version = c.k_book_format_version;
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
        .kind = @intCast(c.k_book_node_element),
        .reserved = 0,
        .attr_count = 1,
        .name_off = body,
        .text_off = 0,
        .first_attr = 0,
        .first_child = 1,
        .next_sibling = c.k_book_nil,
    };
    g_book.nodes[1] = .{
        .kind = @intCast(c.k_book_node_text),
        .reserved = 0,
        .attr_count = 0,
        .name_off = 0,
        .text_off = text,
        .first_attr = c.k_book_nil,
        .first_child = c.k_book_nil,
        .next_sibling = c.k_book_nil,
    };
    g_book.attrs[0] = .{
        .name_off = klass,
        .value_off = page,
    };
    g_book.styles[0] = .{
        .source_off = css,
        .scope_chapter = c.k_book_nil,
    };
    g_book.images[0] = .{
        .id_off = raster,
        .width = 2,
        .height = 2,
        .format = @intCast(c.k_book_image_gray4),
        .pixel_format = @intCast(c.k_book_pixfmt_gray4),
        .reserved2 = 0,
        .data_off = 0,
        .data_size = 2,
        .raw_size = 2,
    };
    g_book.images[1] = .{
        .id_off = svg,
        .width = 0,
        .height = 0,
        .format = @intCast(c.k_book_image_svg),
        .pixel_format = @intCast(c.k_book_pixfmt_gray4),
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

pub fn read(ctx: ?*anyopaque, offset: u64, dst: [*c]u8, len: u32) callconv(.c) c.ra8_err_t {
    const mem: *StreamMem = @ptrCast(@alignCast(ctx));
    mem.calls += 1;
    if (mem.fail_call != 0 and mem.calls == mem.fail_call) {
        return c.k_ra8_err_hw_timeout;
    }
    if (offset > mem.len or @as(u64, len) > (mem.len - offset)) {
        return c.k_ra8_err_out_of_range;
    }
    const off: usize = @intCast(offset);
    @memcpy(dst[0..len], mem.data[off..][0..len]);
    return c.k_ra8_ok;
}

pub fn validate() c.ra8_err_t {
    var mem: StreamMem = .{
        .data = @ptrCast(&g_book),
        .len = flatLen(),
    };
    var hdr = std.mem.zeroes(c.book_header_t);
    return c.book_validate_stream_strict(read, &mem, mem.len, &g_validate_work, g_validate_work.len, &hdr);
}

pub fn context(mem: *StreamMem) c.stream_validate_t {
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

fn writerRead(
    ctx: ?*anyopaque,
    offset: u32,
    dst: [*c]u8,
    requested: u32,
    out_read: [*c]u32,
) callconv(.c) c.ra8_err_t {
    const mem: *StreamMem = @ptrCast(@alignCast(ctx));
    const err = read(mem, offset, dst, requested);
    if (err == c.k_ra8_ok) {
        out_read.* = requested;
    }
    return err;
}

fn writerWrite(
    ctx: ?*anyopaque,
    offset: u64,
    src: [*c]const u8,
    requested: u32,
    out_written: [*c]u32,
) callconv(.c) c.ra8_err_t {
    const mem: *StreamMem = @ptrCast(@alignCast(ctx));
    if (offset > mem.len or @as(u64, requested) > (mem.len - offset)) {
        return c.k_ra8_err_invalid_size;
    }
    const off: usize = @intCast(offset);
    @memcpy(mem.data[off..][0..requested], src[0..requested]);
    out_written.* = requested;
    return c.k_ra8_ok;
}

fn fixtureInflate(
    src: ?*const anyopaque,
    src_len: usize,
    dst: ?*anyopaque,
    dst_cap: usize,
    out_len: [*c]usize,
) callconv(.c) c.ra8_err_t {
    s_tinfl.m_state = 0;
    var in_n = src_len;
    var out_n = dst_cap;
    const status = c.tinfl_decompress(
        &s_tinfl,
        @ptrCast(src),
        &in_n,
        @ptrCast(dst),
        @ptrCast(dst),
        &out_n,
        c.TINFL_FLAG_PARSE_ZLIB_HEADER | c.TINFL_FLAG_USING_NON_WRAPPING_OUTPUT_BUF,
    );
    if (status != c.TINFL_STATUS_DONE) {
        return c.k_ra8_err_invalid_size;
    }
    out_len.* = out_n;
    return c.k_ra8_ok;
}

pub fn openPacked(fixture: *StreamGuardFixture) !void {
    setup();
    @memset(&s_packed, 0);
    var source: StreamMem = .{ .data = @ptrCast(&g_book), .len = flatLen() };
    var dest: StreamMem = .{ .data = &s_packed, .len = s_packed.len };
    var ws: c.fw_rabook_container_workspace_t = .{
        .input = &s_chunk_in,
        .compressed = &s_compressed,
        .compressor = &s_compressor,
        .offsets = &s_offsets,
        .input_cap = s_chunk_in.len,
        .compressed_cap = s_compressed.len,
        .compressor_cap = s_compressor.len,
        .offset_cap = s_offsets.len,
    };
    var packed_len: u64 = 0;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.fw_rabook_container_write(
            writerRead,
            &source,
            flatLen(),
            k_stream_chunk,
            writerWrite,
            &dest,
            &ws,
            &packed_len,
        ),
    );
    fixture.file = .{ .data = &s_packed, .len = packed_len };
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.book_chunked_open(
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
