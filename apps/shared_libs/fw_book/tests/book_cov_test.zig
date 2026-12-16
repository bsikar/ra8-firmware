// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `apps/shared_libs/fw_book/tests/src/test_book_cov.c`.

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

const k_book_trailing_bytes: u32 = 64;
const k_crc32_init: u32 = 0xFFFFFFFF;
const k_crc32_poly_reflected: u32 = 0xEDB88320;

const k_bc_str_cap: u32 = 128;
const k_bc_node_cap: u32 = 2;
const k_bc_magic_len: usize = 4;
const k_bc_short_len: usize = 4;
const k_bc_table_cut: usize = 30;
const k_bc_scratch_cap: usize = 4096;
const k_bc_tiny_cap: usize = 16;
const k_bc_wrong_size: usize = 7;
const k_bc_split_bytes: u32 = 64;
const k_bc_multi_cap: usize = 8192;
const k_bc_overflow_node_count: u32 = 0x01000000;

const BcBook = extern struct {
    hdr: book.BookHeader,
    chapters: [1]book.BookChapter,
    nodes: [k_bc_node_cap]book.BookNode,
    strings: [k_bc_str_cap]u8,
};

const BcContainer = extern struct {
    magic: [k_bc_magic_len]u8,
    chunk_bytes: u32,
    inflated_total: u64,
    chunk_count: u32,
    reserved: u32,
    offsets: [2]u64,
    blob: BcBook,
};

comptime {
    if (@offsetOf(BcContainer, "offsets") != book.k_book_container_header_len) {
        @compileError("BcContainer chunk table must sit at the wire offset");
    }
    if (@offsetOf(BcContainer, "blob") != book.k_book_container_header_len + 2 * book.k_book_container_entry_len) {
        @compileError("BcContainer payload must follow the two-entry table");
    }
}

var s_inflate_force_err: ra8_err_t = k_ra8_ok;
var s_inflate_force_produced: usize = 0;

fn bcCrc32(data: []const u8) u32 {
    var crc: u32 = k_crc32_init;
    for (data) |byte| {
        crc ^= byte;
        for (0..8) |_| {
            const mask: u32 = if ((crc & 1) != 0) std.math.maxInt(u32) else 0;
            crc = (crc >> 1) ^ (k_crc32_poly_reflected & mask);
        }
    }
    return crc ^ k_crc32_init;
}

fn bcBuildBlob(b: *BcBook) void {
    b.* = std.mem.zeroes(BcBook);
    @memcpy(&b.hdr.magic, "RABOOK1\x00");
    b.hdr.format_version = book.k_book_format_version;
    b.hdr.total_size = @sizeOf(BcBook);
    b.hdr.chapter_count = 1;
    b.hdr.chapter_off = @offsetOf(BcBook, "chapters");
    b.hdr.node_count = k_bc_node_cap;
    b.hdr.node_off = @offsetOf(BcBook, "nodes");
    b.hdr.string_off = @offsetOf(BcBook, "strings");
    b.hdr.string_size = k_bc_str_cap;
    b.strings[0] = 0;
    b.chapters[0].root_node = 0;
    b.nodes[0].kind = @intCast(book.k_book_node_element);
    b.nodes[0].first_attr = book.k_book_nil;
    b.nodes[0].first_child = book.k_book_nil;
    b.nodes[0].next_sibling = book.k_book_nil;
    b.nodes[1].kind = @intCast(book.k_book_node_text);
    b.nodes[1].first_attr = book.k_book_nil;
    b.nodes[1].first_child = book.k_book_nil;
    b.nodes[1].next_sibling = book.k_book_nil;

    const bytes = std.mem.asBytes(b);
    b.hdr.crc32_val = bcCrc32(bytes[@sizeOf(book.BookHeader)..]);
}

fn bcBuildContainer(cont: *BcContainer, b: *const BcBook) void {
    @memcpy(&cont.magic, "RBKC");
    cont.chunk_bytes = @sizeOf(BcBook);
    cont.inflated_total = @sizeOf(BcBook);
    cont.chunk_count = 1;
    cont.reserved = 0;
    cont.offsets[0] = 0;
    cont.offsets[1] = @sizeOf(BcBook);
    cont.blob = b.*;
}

fn bcInflate(
    src: ?*const anyopaque,
    src_len: usize,
    dst: ?*anyopaque,
    dst_cap: usize,
    out_len: *usize,
) callconv(.c) ra8_err_t {
    if (s_inflate_force_err != k_ra8_ok) {
        return s_inflate_force_err;
    }
    if (src_len > dst_cap) {
        return k_ra8_err_invalid_size;
    }
    const src_bytes: [*]const u8 = @ptrCast(src);
    const dst_bytes: [*]u8 = @ptrCast(dst);
    @memcpy(dst_bytes[0..src_len], src_bytes[0..src_len]);
    if (s_inflate_force_produced != 0) {
        out_len.* = s_inflate_force_produced;
    } else {
        out_len.* = src_len;
    }
    return k_ra8_ok;
}

test "book_validate total_size out-of-range guard" {
    var b: BcBook = undefined;
    bcBuildBlob(&b);
    b.hdr.total_size = @sizeOf(book.BookHeader) - 1;
    try std.testing.expectEqual(k_ra8_err_invalid_size, book.book_validate(&b, @sizeOf(BcBook)));

    bcBuildBlob(&b);
    b.hdr.total_size = @sizeOf(BcBook) + k_book_trailing_bytes;
    try std.testing.expectEqual(k_ra8_err_invalid_size, book.book_validate(&b, @sizeOf(BcBook)));
}

test "book_validate table extent overflow guard" {
    var b: BcBook = undefined;
    bcBuildBlob(&b);
    b.hdr.node_count = k_bc_overflow_node_count;
    try std.testing.expectEqual(k_ra8_err_invalid_size, book.book_validate(&b, @sizeOf(BcBook)));
}

test "book_open null-argument guards" {
    var b: BcBook = undefined;
    var cont: BcContainer = undefined;
    bcBuildBlob(&b);
    bcBuildContainer(&cont, &b);

    var scratch: [k_bc_scratch_cap]u8 align(@alignOf(book.BookHeader)) = @splat(0);
    var out_base: ?*const anyopaque = null;
    var out_size: usize = 0;

    try std.testing.expectEqual(
        k_ra8_err_null_ptr,
        book.book_open(null, @sizeOf(BcContainer), bcInflate, &scratch, scratch.len, &out_base, &out_size),
    );
    try std.testing.expectEqual(
        k_ra8_err_null_ptr,
        book.book_open(&cont, @sizeOf(BcContainer), null, &scratch, scratch.len, &out_base, &out_size),
    );
    try std.testing.expectEqual(
        k_ra8_err_null_ptr,
        book.book_open(&cont, @sizeOf(BcContainer), bcInflate, null, scratch.len, &out_base, &out_size),
    );
    try std.testing.expectEqual(
        k_ra8_err_null_ptr,
        book.book_open(&cont, @sizeOf(BcContainer), bcInflate, &scratch, scratch.len, null, &out_size),
    );
    try std.testing.expectEqual(
        k_ra8_err_null_ptr,
        book.book_open(&cont, @sizeOf(BcContainer), bcInflate, &scratch, scratch.len, &out_base, null),
    );
}

test "book_open container header guards" {
    var b: BcBook = undefined;
    var cont: BcContainer = undefined;
    bcBuildBlob(&b);
    bcBuildContainer(&cont, &b);

    var scratch: [k_bc_scratch_cap]u8 align(@alignOf(book.BookHeader)) = @splat(0);
    var ob: ?*const anyopaque = null;
    var os: usize = 0;

    try std.testing.expectEqual(
        k_ra8_err_invalid_size,
        book.book_open(&cont, k_bc_short_len, bcInflate, &scratch, scratch.len, &ob, &os),
    );

    var bad_magic = cont;
    @memcpy(&bad_magic.magic, "XXXX");
    try std.testing.expectEqual(
        k_ra8_err_invalid_arg,
        book.book_open(&bad_magic, @sizeOf(BcContainer), bcInflate, &scratch, scratch.len, &ob, &os),
    );

    var zero_chunk = cont;
    zero_chunk.chunk_bytes = 0;
    try std.testing.expectEqual(
        k_ra8_err_invalid_arg,
        book.book_open(&zero_chunk, @sizeOf(BcContainer), bcInflate, &scratch, scratch.len, &ob, &os),
    );

    var zero_total = cont;
    zero_total.inflated_total = 0;
    try std.testing.expectEqual(
        k_ra8_err_invalid_arg,
        book.book_open(&zero_total, @sizeOf(BcContainer), bcInflate, &scratch, scratch.len, &ob, &os),
    );

    var bad_reserved = cont;
    bad_reserved.reserved = 1;
    try std.testing.expectEqual(
        k_ra8_err_invalid_arg,
        book.book_open(&bad_reserved, @sizeOf(BcContainer), bcInflate, &scratch, scratch.len, &ob, &os),
    );

    var bad_count = cont;
    bad_count.chunk_count = 2;
    try std.testing.expectEqual(
        k_ra8_err_invalid_arg,
        book.book_open(&bad_count, @sizeOf(BcContainer), bcInflate, &scratch, scratch.len, &ob, &os),
    );
}

test "book_open container geometry guards" {
    var b: BcBook = undefined;
    var cont: BcContainer = undefined;
    bcBuildBlob(&b);
    bcBuildContainer(&cont, &b);

    var scratch: [k_bc_scratch_cap]u8 align(@alignOf(book.BookHeader)) = @splat(0);
    var out_base: ?*const anyopaque = null;
    var out_size: usize = 0;

    try std.testing.expectEqual(
        k_ra8_err_invalid_size,
        book.book_open(&cont, k_bc_table_cut, bcInflate, &scratch, scratch.len, &out_base, &out_size),
    );
    try std.testing.expectEqual(
        k_ra8_err_invalid_size,
        book.book_open(&cont, @sizeOf(BcContainer), bcInflate, &scratch, k_bc_tiny_cap, &out_base, &out_size),
    );

    var bad_start = cont;
    bad_start.offsets[0] = 1;
    try std.testing.expectEqual(
        k_ra8_err_invalid_arg,
        book.book_open(&bad_start, @sizeOf(BcContainer), bcInflate, &scratch, scratch.len, &out_base, &out_size),
    );

    var flat_table = cont;
    flat_table.offsets[1] = 0;
    try std.testing.expectEqual(
        k_ra8_err_invalid_arg,
        book.book_open(&flat_table, @sizeOf(BcContainer), bcInflate, &scratch, scratch.len, &out_base, &out_size),
    );

    var bad_end = cont;
    bad_end.offsets[1] = @sizeOf(BcBook) - 1;
    try std.testing.expectEqual(
        k_ra8_err_invalid_arg,
        book.book_open(&bad_end, @sizeOf(BcContainer), bcInflate, &scratch, scratch.len, &out_base, &out_size),
    );
}

test "book_open per-chunk inflate stage" {
    var b: BcBook = undefined;
    var cont: BcContainer = undefined;
    bcBuildBlob(&b);
    bcBuildContainer(&cont, &b);

    var scratch: [k_bc_scratch_cap]u8 align(@alignOf(book.BookHeader)) = @splat(0);
    var out_base: ?*const anyopaque = null;
    var out_size: usize = 0;

    s_inflate_force_err = k_ra8_err_invalid_arg;
    s_inflate_force_produced = 0;
    try std.testing.expectEqual(
        k_ra8_err_invalid_arg,
        book.book_open(&cont, @sizeOf(BcContainer), bcInflate, &scratch, scratch.len, &out_base, &out_size),
    );

    s_inflate_force_err = k_ra8_ok;
    s_inflate_force_produced = k_bc_wrong_size;
    try std.testing.expectEqual(
        k_ra8_err_invalid_size,
        book.book_open(&cont, @sizeOf(BcContainer), bcInflate, &scratch, scratch.len, &out_base, &out_size),
    );

    s_inflate_force_err = k_ra8_ok;
    s_inflate_force_produced = 0;
    var corrupt = cont;
    corrupt.blob.hdr.crc32_val ^= k_crc32_init;
    try std.testing.expectEqual(
        k_ra8_err_range_check_failed,
        book.book_open(&corrupt, @sizeOf(BcContainer), bcInflate, &scratch, scratch.len, &out_base, &out_size),
    );
}

test "book_open full success path" {
    var b: BcBook = undefined;
    var cont: BcContainer = undefined;
    bcBuildBlob(&b);
    bcBuildContainer(&cont, &b);

    var scratch: [k_bc_scratch_cap]u8 align(@alignOf(book.BookHeader)) = @splat(0);
    var out_base: ?*const anyopaque = null;
    var out_size: usize = 0;

    s_inflate_force_err = k_ra8_ok;
    s_inflate_force_produced = 0;
    try std.testing.expectEqual(
        k_ra8_ok,
        book.book_open(&cont, @sizeOf(BcContainer), bcInflate, &scratch, scratch.len, &out_base, &out_size),
    );
    try std.testing.expect(out_base == @as(?*const anyopaque, @ptrCast(&scratch)));
    try std.testing.expectEqual(@as(usize, @sizeOf(BcBook)), out_size);
}

fn bcPackMulti(out: []u8, blob: []const u8, chunk_bytes: u32) usize {
    const blob_len: u32 = @intCast(blob.len);
    const count: u32 = (blob_len + chunk_bytes - 1) / chunk_bytes;
    var pos: usize = 0;
    @memcpy(out[pos..][0..k_bc_magic_len], "RBKC");
    pos += k_bc_magic_len;
    @memcpy(out[pos..][0..4], std.mem.asBytes(&chunk_bytes));
    pos += 4;
    const total64: u64 = blob_len;
    @memcpy(out[pos..][0..8], std.mem.asBytes(&total64));
    pos += 8;
    @memcpy(out[pos..][0..4], std.mem.asBytes(&count));
    pos += 4;
    const reserved: u32 = 0;
    @memcpy(out[pos..][0..4], std.mem.asBytes(&reserved));
    pos += 4;
    for (0..count + 1) |i| {
        const off: u64 = @as(u64, i) * chunk_bytes;
        const ent: u64 = if (off < blob_len) off else blob_len;
        @memcpy(out[pos..][0..8], std.mem.asBytes(&ent));
        pos += 8;
    }
    @memcpy(out[pos..][0..blob.len], blob);
    return pos + blob.len;
}

test "book_open multi-chunk reassembly" {
    var b: BcBook = undefined;
    bcBuildBlob(&b);

    var s_file: [k_bc_multi_cap]u8 = @splat(0);
    const blob_bytes = std.mem.asBytes(&b);
    const file_len = bcPackMulti(&s_file, blob_bytes, k_bc_split_bytes);

    var scratch: [k_bc_scratch_cap]u8 align(@alignOf(book.BookHeader)) = @splat(0);
    var out_base: ?*const anyopaque = null;
    var out_size: usize = 0;

    s_inflate_force_err = k_ra8_ok;
    s_inflate_force_produced = 0;
    try std.testing.expectEqual(
        k_ra8_ok,
        book.book_open(&s_file, file_len, bcInflate, &scratch, scratch.len, &out_base, &out_size),
    );
    try std.testing.expectEqual(@as(usize, @sizeOf(BcBook)), out_size);
    try std.testing.expectEqualSlices(u8, blob_bytes, scratch[0..@sizeOf(BcBook)]);
}
