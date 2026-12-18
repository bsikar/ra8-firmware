//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Demand-paged "RBKC" chunk reader (RA8FW-1244). Ported 1:1 from
//! apps/shared_libs/fw_book/src/book_chunked.c, deleted in the same commit: the
//! caller-driven open (fixed header + chunk table through the file reader),
//! the table-shape validation against the payload extent, and the per-chunk
//! stage-and-inflate read. Geometry parsing stays shared with the resident
//! open through priv_book_container_header_fields (book.c), which remains the
//! single in-firmware definition of the container format.
//!
//! Exports the `book_chunked_open` / `book_chunked_read` ABI entry points in
//! `libfw_book.a` with deterministic error codes and no hidden log side effects.

const std = @import("std");
const book = @import("book.zig");

// ---- ra8_err_t (libs/fw_core/inc/ra8_err.h, enum : uint16_t) --------------
const ra8_err_t = u16;
const k_ra8_ok: ra8_err_t = 0;
const k_ra8_err_invalid_arg: ra8_err_t = 0x103;
const k_ra8_err_invalid_state: ra8_err_t = 0x104;
const k_ra8_err_invalid_size: ra8_err_t = 0x105;
const k_ra8_err_out_of_range: ra8_err_t = 0x208;
const k_ra8_err_null_ptr: ra8_err_t = 0x504;

/// Fixed header bytes ahead of the chunk table (inc/book.h).
const k_book_container_header_len: u64 = 24;
/// One chunk-table entry: uint64 LE offset (inc/book.h).
const k_book_container_entry_len: u64 = 8;

/// `ra8_vsource_read_fn` (libs/fw_mem/inc/ra8_vsource.h): the container
/// byte-reader seam. Addresses the compressed on-disk file bytes.
const VsourceReadFn = *const fn (?*anyopaque, u64, [*]u8, u32) callconv(.c) ra8_err_t;

/// `book_inflate_fn` (inc/book.h): the caller-supplied DEFLATE inflater.
const InflateFn = *const fn (?*const anyopaque, usize, ?*anyopaque, usize, *usize) callconv(.c) ra8_err_t;

/// Host-order mirror of `book_chunked_t` (inc/book_chunked.h): parsed
/// geometry plus the caller's file-reader, table and staging storage.
pub const BookChunked = extern struct {
    file_read: ?VsourceReadFn = null,
    file_ctx: ?*anyopaque = null,
    inflate_cb: ?InflateFn = null,
    table: ?[*]const u64 = null,
    table_cap_entries: u32 = 0,
    staging: ?[*]u8 = null,
    staging_cap: u32 = 0,
    payload_off: u64 = 0,
    inflated_total: u64 = 0,
    chunk_bytes: u32 = 0,
    chunk_count: u32 = 0,
};

/// Require the loaded chunk table's shape against the payload extent:
/// `table[0] == 0`, strictly increasing entries, an end offset equal to
/// `payload_len` (the streams exactly tile the rest of the file), and every
/// chunk's compressed length within the staging budget.
fn tableCheck(rd: *const BookChunked, table_buf: [*]const u64, payload_len: u64) ra8_err_t {
    if (table_buf[0] != 0) {
        return k_ra8_err_invalid_arg;
    }
    var max_clen: u64 = 0;
    var i: u32 = 0;
    while (i < rd.chunk_count) : (i += 1) {
        if (table_buf[i + 1] <= table_buf[i]) {
            return k_ra8_err_invalid_arg;
        }
        const clen = table_buf[i + 1] - table_buf[i];
        if (clen > max_clen) {
            max_clen = clen;
        }
    }
    if (table_buf[rd.chunk_count] != payload_len) {
        return k_ra8_err_invalid_arg;
    }
    if (max_clen > @as(u64, rd.staging_cap)) {
        return k_ra8_err_invalid_size;
    }
    return k_ra8_ok;
}

/// Load + validate the chunk table through the file reader: size it from the
/// parsed header fields, bound it against the caller buffer, the file length
/// and the one-call uint32 read limit, read it in one burst, then walk it
/// once. On success `rd.table` and `rd.payload_off` are bound.
fn loadTable(rd: *BookChunked, file_len: u64, table_buf: [*]u64, table_cap_entries: u32) ra8_err_t {
    const entries: u64 = @as(u64, rd.chunk_count) + 1;
    const table_bytes = entries * k_book_container_entry_len;
    if (entries > @as(u64, table_cap_entries)) {
        return k_ra8_err_invalid_size;
    }
    if (table_bytes > 0xFFFFFFFF) {
        return k_ra8_err_invalid_size;
    }
    if (file_len < k_book_container_header_len + table_bytes) {
        return k_ra8_err_invalid_size;
    }
    const err = rd.file_read.?(
        rd.file_ctx,
        k_book_container_header_len,
        @ptrCast(table_buf),
        @intCast(table_bytes),
    );
    if (err != k_ra8_ok) {
        return err;
    }
    const payload_off = k_book_container_header_len + table_bytes;
    const shape = tableCheck(rd, table_buf, file_len - payload_off);
    if (shape != k_ra8_ok) {
        return shape;
    }
    rd.table = table_buf;
    rd.table_cap_entries = table_cap_entries;
    rd.payload_off = payload_off;
    return k_ra8_ok;
}

/// The argument-checked body of book_chunked_open: read and parse the fixed
/// header, then load + validate the chunk table.
fn chunkedOpenBody(rd: *BookChunked, file_len: u64, table_buf: [*]u64, table_cap_entries: u32) ra8_err_t {
    if (file_len < k_book_container_header_len) {
        return k_ra8_err_invalid_size;
    }
    var hdr: [k_book_container_header_len]u8 = @splat(0);
    var err = rd.file_read.?(rd.file_ctx, 0, &hdr, @intCast(k_book_container_header_len));
    if (err != k_ra8_ok) {
        return err;
    }
    err = book.priv_book_container_header_fields(&hdr, &rd.chunk_bytes, &rd.inflated_total, &rd.chunk_count);
    if (err != k_ra8_ok) {
        return err;
    }
    return loadTable(rd, file_len, table_buf, table_cap_entries);
}

/// The exported C ABI seam behind book_chunked_open: bind the reader's
/// callbacks and caller storage, then validate the container geometry.
pub fn book_chunked_open(
    rd: ?*BookChunked,
    file_read: ?VsourceReadFn,
    file_ctx: ?*anyopaque,
    file_len: u64,
    inflate: ?InflateFn,
    table_buf: ?[*]u64,
    table_cap_entries: u32,
    staging: ?[*]u8,
    staging_cap: u32,
) callconv(.c) ra8_err_t {
    if (rd == null) {
        return k_ra8_err_null_ptr;
    }
    if (file_read == null) {
        return k_ra8_err_null_ptr;
    }
    if (inflate == null) {
        return k_ra8_err_null_ptr;
    }
    if (table_buf == null) {
        return k_ra8_err_null_ptr;
    }
    if (staging == null) {
        return k_ra8_err_null_ptr;
    }

    rd.?.* = std.mem.zeroes(BookChunked);
    rd.?.file_read = file_read;
    rd.?.file_ctx = file_ctx;
    rd.?.inflate_cb = inflate;
    rd.?.staging = staging;
    rd.?.staging_cap = staging_cap;
    return chunkedOpenBody(rd.?, file_len, table_buf.?, table_cap_entries);
}

/// Stage one chunk's compressed stream and inflate it into `buf`: the I/O
/// tail of book_chunked_read after the geometry checks. Requires the
/// produced length to equal the requested span.
fn stageAndInflate(rd: *const BookChunked, idx: u32, buf: [*]u8, len: u32) ra8_err_t {
    const table = rd.table.?;
    const clen = table[idx + 1] - table[idx];
    var err = rd.file_read.?(rd.file_ctx, rd.payload_off + table[idx], rd.staging.?, @intCast(clen));
    if (err != k_ra8_ok) {
        return err;
    }
    var produced: usize = 0;
    err = rd.inflate_cb.?(rd.staging.?, @as(usize, @intCast(clen)), buf, @as(usize, len), &produced);
    if (err != k_ra8_ok) {
        return err;
    }
    if (produced != @as(usize, len)) {
        return k_ra8_err_invalid_size;
    }
    return k_ra8_ok;
}

/// The exported C ABI seam behind book_chunked_read, the
/// ra8_vsource_read_fn implementation: look the chunk covering `offset` up
/// in the resident table, stage its compressed stream and inflate it
/// directly into `buf`. Chunk-aligned by contract.
pub fn book_chunked_read(ctx: ?*anyopaque, offset: u64, buf: ?[*]u8, len: u32) callconv(.c) ra8_err_t {
    if (ctx == null) {
        return k_ra8_err_null_ptr;
    }
    if (buf == null) {
        return k_ra8_err_null_ptr;
    }
    const rd: *const BookChunked = @ptrCast(@alignCast(ctx.?));
    if (rd.table == null) {
        return k_ra8_err_invalid_state;
    }
    if (offset >= rd.inflated_total) {
        return k_ra8_err_out_of_range;
    }
    if ((offset % @as(u64, rd.chunk_bytes)) != 0) {
        return k_ra8_err_invalid_arg;
    }
    var expected = rd.inflated_total - offset;
    if (expected > @as(u64, rd.chunk_bytes)) {
        expected = rd.chunk_bytes;
    }
    if (@as(u64, len) != expected) {
        return k_ra8_err_invalid_arg;
    }
    return stageAndInflate(rd, @intCast(offset / @as(u64, rd.chunk_bytes)), buf.?, len);
}

// --- tests ---

const test_sut = @This();

const k_header_len: u32 = 24;
const k_entry_len: u32 = 8;

// ---- Test fixtures ---------------------------------------------------------

/// The stub of priv_book_container_header_fields with book.c's semantics:
/// "RBKC" magic, non-zero chunk size and inflated total, zero reserved word,
/// and a chunk count that agrees with ceil(total / chunk_bytes).
var backing: []const u8 = &.{};

fn testRead(ctx: ?*anyopaque, offset: u64, buf: [*]u8, len: u32) callconv(.c) u16 {
    _ = ctx;
    if ((offset > backing.len) or (@as(u64, len) > (backing.len - offset))) {
        return k_ra8_err_invalid_size;
    }
    @memcpy(buf[0..len], backing[@intCast(offset)..][0..len]);
    return k_ra8_ok;
}

/// Inflate fixture: fill the destination with a marker byte and report the
/// full capacity as produced (the "compressed" stream is a run-length one).
var marker: u8 = 0x5A;
var short_produced: bool = false;

fn testInflate(src: ?*const anyopaque, src_len: usize, dst: ?*anyopaque, dst_cap: usize, out_len: *usize) callconv(.c) u16 {
    _ = src;
    _ = src_len;
    const out: [*]u8 = @ptrCast(dst.?);
    @memset(out[0..dst_cap], marker);
    out_len.* = if (short_produced) (dst_cap - 1) else dst_cap;
    return k_ra8_ok;
}

/// Build one container file into `buf`: fixed header, the chunk table as
/// uint64 LE entries, then the payload streams. Returns the live slice.
fn buildFile(
    buf: []u8,
    chunk_bytes: u32,
    total: u64,
    count: u32,
    reserved: u32,
    table: []const u64,
    payload: []const u8,
) []u8 {
    std.debug.assert(table.len == count + 1);
    const table_bytes = table.len * k_entry_len;
    const file_len = k_header_len + table_bytes + payload.len;
    std.debug.assert(file_len <= buf.len);
    const f = buf[0..file_len];
    @memset(f, 0);
    @memcpy(f[0..4], "RBKC");
    std.mem.writeInt(u32, f[4..8], chunk_bytes, .little);
    std.mem.writeInt(u64, f[8..16], total, .little);
    std.mem.writeInt(u32, f[16..20], count, .little);
    std.mem.writeInt(u32, f[20..24], reserved, .little);
    for (table, 0..) |entry, i| {
        std.mem.writeInt(u64, f[k_header_len + i * k_entry_len ..][0..8], entry, .little);
    }
    @memcpy(f[k_header_len + table_bytes ..], payload);
    return f;
}

const happy_table = [_]u64{ 0, 3, 6 };
const happy_payload = [_]u8{ 1, 2, 3, 4, 5, 6 };

// ---- Tests -----------------------------------------------------------------

test "open rejects each null argument" {
    var file_buf: [64]u8 = undefined;
    backing = buildFile(&file_buf, 4, 6, 2, 0, &happy_table, &happy_payload);
    var rd: BookChunked = undefined;
    var table: [8]u64 = undefined;
    var staging: [8]u8 = undefined;

    try std.testing.expectEqual(
        k_ra8_err_null_ptr,
        test_sut.book_chunked_open(null, testRead, null, backing.len, testInflate, &table, table.len, &staging, staging.len),
    );
    try std.testing.expectEqual(
        k_ra8_err_null_ptr,
        test_sut.book_chunked_open(&rd, null, null, backing.len, testInflate, &table, table.len, &staging, staging.len),
    );
    try std.testing.expectEqual(
        k_ra8_err_null_ptr,
        test_sut.book_chunked_open(&rd, testRead, null, backing.len, null, &table, table.len, &staging, staging.len),
    );
    try std.testing.expectEqual(
        k_ra8_err_null_ptr,
        test_sut.book_chunked_open(&rd, testRead, null, backing.len, testInflate, null, table.len, &staging, staging.len),
    );
    try std.testing.expectEqual(
        k_ra8_err_null_ptr,
        test_sut.book_chunked_open(&rd, testRead, null, backing.len, testInflate, &table, table.len, null, staging.len),
    );
}

test "open binds the reader and reads serve both chunks" {
    var file_buf: [64]u8 = undefined;
    backing = buildFile(&file_buf, 4, 6, 2, 0, &happy_table, &happy_payload);
    var rd: BookChunked = undefined;
    var table: [8]u64 = undefined;
    var staging: [8]u8 = undefined;
    const err = test_sut.book_chunked_open(&rd, testRead, null, backing.len, testInflate, &table, table.len, &staging, staging.len);
    try std.testing.expectEqual(k_ra8_ok, err);
    try std.testing.expectEqual(@as(u32, 4), rd.chunk_bytes);
    try std.testing.expectEqual(@as(u64, 6), rd.inflated_total);
    try std.testing.expectEqual(@as(u32, 2), rd.chunk_count);
    try std.testing.expectEqual(@as(u64, 24 + 3 * 8), rd.payload_off);

    var out: [8]u8 = undefined;
    try std.testing.expectEqual(k_ra8_ok, test_sut.book_chunked_read(&rd, 0, &out, 4));
    try std.testing.expectEqualSlices(u8, &[_]u8{ 0x5A, 0x5A, 0x5A, 0x5A }, out[0..4]);
    marker = 0xA5;
    try std.testing.expectEqual(k_ra8_ok, test_sut.book_chunked_read(&rd, 4, &out, 2));
    try std.testing.expectEqualSlices(u8, &[_]u8{ 0xA5, 0xA5 }, out[0..2]);
    marker = 0x5A;
}

test "read rejects unbound, out-of-range, unaligned and wrong-length reads" {
    var file_buf: [64]u8 = undefined;
    backing = buildFile(&file_buf, 4, 6, 2, 0, &happy_table, &happy_payload);
    var rd: BookChunked = undefined;
    var table: [8]u64 = undefined;
    var staging: [8]u8 = undefined;
    var out: [8]u8 = undefined;

    try std.testing.expectEqual(k_ra8_err_null_ptr, test_sut.book_chunked_read(null, 0, &out, 4));
    try std.testing.expectEqual(k_ra8_err_null_ptr, test_sut.book_chunked_read(&rd, 0, null, 4));
    // Unbound reader: the zeroed struct's table is null.
    var fresh: BookChunked = std.mem.zeroes(BookChunked);
    try std.testing.expectEqual(k_ra8_err_invalid_state, test_sut.book_chunked_read(&fresh, 0, &out, 4));

    _ = test_sut.book_chunked_open(&rd, testRead, null, backing.len, testInflate, &table, table.len, &staging, staging.len);
    try std.testing.expectEqual(k_ra8_err_out_of_range, test_sut.book_chunked_read(&rd, 6, &out, 4));
    try std.testing.expectEqual(k_ra8_err_invalid_arg, test_sut.book_chunked_read(&rd, 2, &out, 4));
    try std.testing.expectEqual(k_ra8_err_invalid_arg, test_sut.book_chunked_read(&rd, 0, &out, 3));
}

test "read propagates a short file read and a wrong inflate length" {
    var file_buf: [64]u8 = undefined;
    backing = buildFile(&file_buf, 4, 6, 2, 0, &happy_table, &happy_payload);
    var rd: BookChunked = undefined;
    var table: [8]u64 = undefined;
    var staging: [8]u8 = undefined;
    var out: [8]u8 = undefined;
    _ = test_sut.book_chunked_open(&rd, testRead, null, backing.len, testInflate, &table, table.len, &staging, staging.len);

    // A reader whose payload region is one byte short fails the chunk read.
    backing = backing[0 .. backing.len - 1];
    try std.testing.expectEqual(k_ra8_err_invalid_size, test_sut.book_chunked_read(&rd, 4, &out, 2));

    backing = buildFile(&file_buf, 4, 6, 2, 0, &happy_table, &happy_payload);
    short_produced = true;
    try std.testing.expectEqual(k_ra8_err_invalid_size, test_sut.book_chunked_read(&rd, 0, &out, 4));
    short_produced = false;
}

test "open rejects a bad magic, a non-zero reserved word and a short file" {
    var file_buf: [64]u8 = undefined;
    var rd: BookChunked = undefined;
    var table: [8]u64 = undefined;
    var staging: [8]u8 = undefined;

    backing = buildFile(&file_buf, 4, 6, 2, 0, &happy_table, &happy_payload);
    file_buf[3] = 'X';
    try std.testing.expectEqual(
        k_ra8_err_invalid_arg,
        test_sut.book_chunked_open(&rd, testRead, null, backing.len, testInflate, &table, table.len, &staging, staging.len),
    );
    try std.testing.expectEqual(@as(?[*]const u64, null), rd.table);

    backing = buildFile(&file_buf, 4, 6, 2, 1, &happy_table, &happy_payload);
    try std.testing.expectEqual(
        k_ra8_err_invalid_arg,
        test_sut.book_chunked_open(&rd, testRead, null, backing.len, testInflate, &table, table.len, &staging, staging.len),
    );

    try std.testing.expectEqual(
        k_ra8_err_invalid_size,
        test_sut.book_chunked_open(&rd, testRead, null, 16, testInflate, &table, table.len, &staging, staging.len),
    );
    // Short files: below the fixed header, then below the header plus table.
    backing = buildFile(&file_buf, 4, 6, 2, 0, &happy_table, &happy_payload);
    try std.testing.expectEqual(
        k_ra8_err_invalid_size,
        test_sut.book_chunked_open(&rd, testRead, null, 16, testInflate, &table, table.len, &staging, staging.len),
    );
    try std.testing.expectEqual(
        k_ra8_err_invalid_size,
        test_sut.book_chunked_open(&rd, testRead, null, 30, testInflate, &table, table.len, &staging, staging.len),
    );
}

test "open rejects an ill-formed table" {
    var file_buf: [64]u8 = undefined;
    var rd: BookChunked = undefined;
    var table: [8]u64 = undefined;
    var staging: [8]u8 = undefined;

    // table[0] != 0.
    const shifted = [_]u64{ 1, 3, 6 };
    backing = buildFile(&file_buf, 4, 6, 2, 0, &shifted, &happy_payload);
    try std.testing.expectEqual(
        k_ra8_err_invalid_arg,
        test_sut.book_chunked_open(&rd, testRead, null, backing.len, testInflate, &table, table.len, &staging, staging.len),
    );

    // Non-monotonic table.
    const flat = [_]u64{ 0, 3, 3 };
    backing = buildFile(&file_buf, 4, 6, 2, 0, &flat, &happy_payload);
    try std.testing.expectEqual(
        k_ra8_err_invalid_arg,
        test_sut.book_chunked_open(&rd, testRead, null, backing.len, testInflate, &table, table.len, &staging, staging.len),
    );

    // The table's end offset disagrees with the payload extent.
    const over = [_]u64{ 0, 3, 5 };
    backing = buildFile(&file_buf, 4, 6, 2, 0, &over, &happy_payload);
    try std.testing.expectEqual(
        k_ra8_err_invalid_arg,
        test_sut.book_chunked_open(&rd, testRead, null, backing.len, testInflate, &table, table.len, &staging, staging.len),
    );

    // A compressed chunk larger than the staging budget: the happy table's
    // 3-byte streams do not fit a 2-byte staging buffer.
    backing = buildFile(&file_buf, 4, 6, 2, 0, &happy_table, &happy_payload);
    try std.testing.expectEqual(
        k_ra8_err_invalid_size,
        test_sut.book_chunked_open(&rd, testRead, null, backing.len, testInflate, &table, table.len, &staging, 2),
    );

    // A caller table buffer too small for the entries.
    backing = buildFile(&file_buf, 4, 6, 2, 0, &happy_table, &happy_payload);
    try std.testing.expectEqual(
        k_ra8_err_invalid_size,
        test_sut.book_chunked_open(&rd, testRead, null, backing.len, testInflate, &table, 2, &staging, staging.len),
    );
}
