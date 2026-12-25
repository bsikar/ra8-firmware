//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Strict streaming-validation adapter for an open RBKC chunk reader
//! (RA8FW-1247). Ported 1:1 from
//! apps/shared_libs/fw_book/src/book_chunked_validate.c, deleted in the same
//! commit: it rechecks the reader geometry, rejects overlapping caller
//! workspaces, inflates one chunk at a time through a one-chunk cache, and
//! serves the exact flat reads the strict RABOOK1 validator requires. It
//! retains no storage beyond the caller-owned reader, chunk, and scratch
//! buffers.
//!
//! The strict validator itself (book_validate_stream_strict, book_stream.c)
//! Exports `book_chunked_validate_strict` in `libfw_book.a`. Span overlap is
//! checked via `@intFromPtr` integer address comparison.

const std = @import("std");
pub const wire = @import("book_stream_wire.zig");
pub const chunked = @import("book_chunked.zig");
pub const stream = @import("book_stream.zig");

const BookChunked = chunked.BookChunked;
const BookHeader = wire.BookHeader;

// ---- ra8_err_t (`fw_core` error codes) --------------
const ra8_err_t = u16;
const k_ra8_ok: ra8_err_t = 0;
const k_ra8_err_invalid_arg: ra8_err_t = 0x103;
const k_ra8_err_invalid_state: ra8_err_t = 0x104;
const k_ra8_err_invalid_size: ra8_err_t = 0x105;
const k_ra8_err_out_of_range: ra8_err_t = 0x208;
const k_ra8_err_null_ptr: ra8_err_t = 0x504;

/// `ra8_vsource_read_fn`: the flat-source
/// read seam book_validate_stream_strict streams through.
const FlatReadFn = *const fn (?*anyopaque, u64, [*]u8, u32) callconv(.c) ra8_err_t;

/// Strict RABOOK1 validator over a flat blob (`book_stream.zig`).
pub const RealSeams = struct {
    pub const book_validate_stream_strict = stream.book_validate_stream_strict;
};

/// Fixed span count used by strict alias validation: reader, chunk, scratch,
/// staging, and table.
const k_span_count = 5;

/// Cached inflated-chunk view used by arbitrary flat-source reads.
const ChunkValidate = struct {
    rd: *BookChunked,
    chunk: [*]u8,
    loaded_idx: u32,
    loaded_len: u32,
    loaded: bool,
};

/// Address of an optional many-item pointer, 0 when null (the C code passes
/// the raw pointer and compares against NULL).
fn addrOf(p: ?[*]u8) usize {
    return if (p) |q| @intFromPtr(q) else 0;
}

fn addrOfConst(p: ?[*]const u64) usize {
    return if (p) |q| @intFromPtr(q) else 0;
}

/// Decide whether two non-empty caller-memory spans overlap. Converts bases
/// to integer addresses, proves each exclusive end is representable, then
/// applies the standard half-open overlap test. `invalid` receives true when
/// either end address would overflow, independently of the overlap result.
/// Pure and thread-safe.
fn spansOverlap(a: usize, a_len: u64, b: usize, b_len: u64, invalid: *bool) bool {
    invalid.* = true;
    if (a_len > @as(u64, std.math.maxInt(usize))) {
        return false;
    }
    if (b_len > @as(u64, std.math.maxInt(usize))) {
        return false;
    }
    const a_len_usize: usize = @intCast(a_len);
    const b_len_usize: usize = @intCast(b_len);
    if (a > std.math.maxInt(usize) - a_len_usize) {
        return false;
    }
    if (b > std.math.maxInt(usize) - b_len_usize) {
        return false;
    }
    invalid.* = false;
    const a_end = a + a_len_usize;
    const b_end = b + b_len_usize;
    if (a >= b_end) {
        return false;
    }
    return b < a_end;
}

/// Require every reader callback and geometry field to be present: a null
/// file-read or inflate callback, a null table or staging buffer, or a zero
/// chunk size, chunk count, inflated total, or staging capacity is rejected
/// before any arithmetic on those fields is attempted. Pure and thread-safe
/// for an immutable reader.
fn validateReaderFields(rd: *const BookChunked) ra8_err_t {
    // The struct mirror stores the callbacks as raw function pointers; a
    // zeroed (never-opened) reader reads as the null pointer the C checks
    // for, compared by address.
    if (@intFromPtr(rd.file_read) == 0) {
        return k_ra8_err_invalid_state;
    }
    if (@intFromPtr(rd.inflate_cb) == 0) {
        return k_ra8_err_invalid_state;
    }
    if (rd.table == null) {
        return k_ra8_err_invalid_state;
    }
    if (rd.staging == null) {
        return k_ra8_err_invalid_state;
    }
    if (rd.chunk_bytes == 0) {
        return k_ra8_err_invalid_state;
    }
    if (rd.chunk_count == 0) {
        return k_ra8_err_invalid_state;
    }
    if (rd.inflated_total == 0) {
        return k_ra8_err_invalid_state;
    }
    if (rd.staging_cap == 0) {
        return k_ra8_err_invalid_state;
    }
    return k_ra8_ok;
}

/// Revalidate the derived chunk count and the offset table's shape: the
/// chunk count implied by `inflated_total` and `chunk_bytes` must match
/// `chunk_count` exactly, the table must fit its declared capacity and start
/// at zero, every entry must strictly increase bounded by the staging
/// capacity, and the final payload offset addition must not overflow. Pure
/// and thread-safe for an immutable reader.
fn validateReaderTable(rd: *const BookChunked) ra8_err_t {
    const table = rd.table orelse return k_ra8_err_invalid_state;
    const expected_count: u64 = (@as(u64, rd.inflated_total) / @as(u64, rd.chunk_bytes)) +
        @intFromBool((rd.inflated_total % @as(u64, rd.chunk_bytes)) != 0);
    const table_entries: u64 = @as(u64, rd.chunk_count) + 1;
    if (expected_count > @as(u64, std.math.maxInt(u32))) {
        return k_ra8_err_invalid_state;
    }
    if (@as(u64, rd.chunk_count) != expected_count) {
        return k_ra8_err_invalid_state;
    }
    if (table_entries > @as(u64, rd.table_cap_entries)) {
        return k_ra8_err_invalid_state;
    }
    if (table[0] != 0) {
        return k_ra8_err_invalid_state;
    }
    var i: u32 = 0;
    while (i < rd.chunk_count) : (i += 1) {
        if (table[i + 1] <= table[i]) {
            return k_ra8_err_invalid_state;
        }
        if ((table[i + 1] - table[i]) > @as(u64, rd.staging_cap)) {
            return k_ra8_err_invalid_state;
        }
    }
    if (table[rd.chunk_count] > (std.math.maxInt(u64) - rd.payload_off)) {
        return k_ra8_err_invalid_state;
    }
    return k_ra8_ok;
}

/// Revalidate the open-reader invariants needed by strict validation:
/// field presence, then chunk geometry, table bounds, monotonic compressed
/// extents, and payload addition before any cache read is attempted. Pure
/// and thread-safe for an immutable reader.
fn validateReader(rd: *const BookChunked) ra8_err_t {
    const fields = validateReaderFields(rd);
    if (fields != k_ra8_ok) {
        return fields;
    }
    return validateReaderTable(rd);
}

/// Reject output aliases before the output is zeroed or published: compare
/// the result object with the reader, inflated chunk, strict scratch,
/// compressed staging, and offset-table spans fail-closed. The opaque file
/// callback context cannot be sized here and remains a documented caller
/// no-alias precondition.
fn outputIsAliased(
    rd: *const BookChunked,
    chunk: ?[*]u8,
    chunk_cap: u32,
    scratch: ?[*]u8,
    scratch_cap: u32,
    out_header: *const BookHeader,
) bool {
    const table_len: u64 = @as(u64, rd.table_cap_entries) * @sizeOf(u64);
    const bases = [k_span_count]usize{
        @intFromPtr(rd),
        addrOf(chunk),
        addrOf(scratch),
        addrOf(rd.staging),
        addrOfConst(rd.table),
    };
    const lens = [k_span_count]u64{
        @sizeOf(BookChunked),
        chunk_cap,
        scratch_cap,
        rd.staging_cap,
        table_len,
    };
    var i: usize = 0;
    while (i < k_span_count) : (i += 1) {
        if (bases[i] != 0) {
            if (lens[i] == 0) {
                continue;
            }
            var invalid = false;
            if (spansOverlap(@intFromPtr(out_header), @sizeOf(BookHeader), bases[i], lens[i], &invalid)) {
                return true;
            }
            if (invalid) {
                return true;
            }
        }
    }
    return false;
}

/// Require strict-validation workspaces to be pairwise disjoint: every pair
/// among the reader, inflated chunk, semantic scratch, compressed staging,
/// and exact validated table spans. Pure and thread-safe for immutable span
/// descriptors.
fn validateWorkspaces(
    rd: *const BookChunked,
    chunk: [*]u8,
    chunk_len: u32,
    scratch: [*]u8,
    scratch_cap: u32,
) ra8_err_t {
    const table_len: u64 = (@as(u64, rd.chunk_count) + 1) * @sizeOf(u64);
    const bases = [k_span_count]usize{
        @intFromPtr(rd),
        @intFromPtr(chunk),
        @intFromPtr(scratch),
        addrOf(rd.staging),
        addrOfConst(rd.table),
    };
    const lens = [k_span_count]u64{
        @sizeOf(BookChunked),
        chunk_len,
        scratch_cap,
        rd.staging_cap,
        table_len,
    };
    var i: usize = 0;
    while (i < k_span_count) : (i += 1) {
        var j: usize = i + 1;
        while (j < k_span_count) : (j += 1) {
            var invalid = false;
            if (spansOverlap(bases[i], lens[i], bases[j], lens[j], &invalid)) {
                return k_ra8_err_invalid_arg;
            }
            if (invalid) {
                return k_ra8_err_invalid_arg;
            }
        }
    }
    return k_ra8_ok;
}

/// Inflate one requested chunk into the caller cache when not resident:
/// reuse an already resident matching chunk; otherwise derive the exact
/// final-chunk length and delegate decompression to the reader. Not
/// thread-safe; reuses both reader staging and caller chunk storage.
fn loadChunk(ctx: *ChunkValidate, idx: u32) ra8_err_t {
    if (ctx.loaded and (ctx.loaded_idx == idx)) {
        return k_ra8_ok;
    }
    const offset: u64 = @as(u64, idx) * @as(u64, ctx.rd.chunk_bytes);
    const remain: u64 = ctx.rd.inflated_total - offset;
    var span: u32 = ctx.rd.chunk_bytes;
    if (remain < @as(u64, span)) {
        span = @intCast(remain);
    }
    const err = chunked.book_chunked_read(ctx.rd, offset, ctx.chunk, span);
    if (err == k_ra8_ok) {
        ctx.loaded = true;
        ctx.loaded_idx = idx;
        ctx.loaded_len = span;
    }
    return err;
}

/// Serve an exact arbitrary flat-blob read through the one-chunk cache:
/// split a flat range at chunk boundaries, inflate each chunk at most once
/// while resident, and copy until the exact request is met. Reads spanning
/// chunk boundaries are copied iteratively without recursion.
fn flatRead(opaque_ctx: ?*anyopaque, offset: u64, dst: ?[*]u8, len: u32) callconv(.c) ra8_err_t {
    const raw_ctx = opaque_ctx orelse return k_ra8_err_null_ptr;
    const out_dst = dst orelse return k_ra8_err_null_ptr;
    if (!std.mem.isAligned(@intFromPtr(raw_ctx), @alignOf(ChunkValidate))) {
        return k_ra8_err_invalid_arg;
    }
    const ctx: *ChunkValidate = @ptrCast(@alignCast(raw_ctx));
    if (ctx.rd.chunk_bytes == 0) {
        return k_ra8_err_invalid_state;
    }
    var cursor = offset;
    // mcdc-deactivated: flatRead range guard; this callback is reachable only
    // from book_validate_stream_strict, whose priv_book_stream_read applies
    // the identical `(off > source_size) || (len > source_size - off)` test
    // against the same rd->inflated_total before invoking it, so neither
    // condition can be true here -- it is a defensive duplicate of an
    // upstream bound.
    if ((cursor > ctx.rd.inflated_total) or (@as(u64, len) > (ctx.rd.inflated_total - cursor))) {
        return k_ra8_err_out_of_range;
    }
    var copied: u32 = 0;
    while (copied < len) {
        const idx = std.math.cast(u32, cursor / @as(u64, ctx.rd.chunk_bytes)) orelse return k_ra8_err_out_of_range;
        const err = loadChunk(ctx, idx);
        if (err != k_ra8_ok) {
            return err;
        }
        const in_chunk: u32 = @intCast(cursor % @as(u64, ctx.rd.chunk_bytes));
        if (in_chunk >= ctx.loaded_len) {
            return k_ra8_err_invalid_state;
        }
        var span: u32 = ctx.loaded_len - in_chunk;
        if (span > (len - copied)) {
            span = len - copied;
        }
        @memcpy(out_dst[copied .. copied + span], ctx.chunk[in_chunk .. in_chunk + span]);
        copied += span;
        cursor += span;
    }
    return k_ra8_ok;
}

/// Strictly validate the complete flat blob behind an open RBKC reader:
/// adapt the chunk-aligned book_chunked_read interface to the random-read
/// strict validator. `chunk` receives one complete inflated chunk at a time;
/// `scratch` is the independent bounded CRC workspace. No heap allocation or
/// recursion is used; the reader is not thread-safe.
pub fn For(comptime Seams: type) type {
    return struct {
        pub fn book_chunked_validate_strict(
            rd: ?*BookChunked,
            chunk: ?[*]u8,
            chunk_cap: u32,
            scratch: ?[*]u8,
            scratch_cap: u32,
            out_header: ?*BookHeader,
        ) callconv(.c) ra8_err_t {
            const oh = out_header orelse return k_ra8_err_null_ptr;
            const reader = rd orelse {
                oh.* = std.mem.zeroes(BookHeader);
                return k_ra8_err_null_ptr;
            };
            if (outputIsAliased(reader, chunk, chunk_cap, scratch, scratch_cap, oh)) {
                return k_ra8_err_invalid_arg;
            }
            oh.* = std.mem.zeroes(BookHeader);
            const chunk_ptr = chunk orelse return k_ra8_err_null_ptr;
            const scratch_ptr = scratch orelse return k_ra8_err_null_ptr;
            if (chunk_cap == 0 or scratch_cap == 0) {
                return k_ra8_err_invalid_size;
            }
            var err = validateReader(reader);
            if (err != k_ra8_ok) {
                return err;
            }
            if (chunk_cap < reader.chunk_bytes) {
                return k_ra8_err_invalid_size;
            }
            err = validateWorkspaces(reader, chunk_ptr, reader.chunk_bytes, scratch_ptr, scratch_cap);
            if (err != k_ra8_ok) {
                return err;
            }
            var ctx = ChunkValidate{
                .rd = reader,
                .chunk = chunk_ptr,
                .loaded_idx = 0,
                .loaded_len = 0,
                .loaded = false,
            };
            var validated = std.mem.zeroes(BookHeader);
            err = Seams.book_validate_stream_strict(flatRead, &ctx, reader.inflated_total, scratch_ptr, scratch_cap, &validated);
            if (err == k_ra8_ok) {
                oh.* = validated;
            }
            return err;
        }
    };
}

const prod = For(RealSeams);

pub fn book_chunked_validate_strict(
    rd: ?*BookChunked,
    chunk: ?[*]u8,
    chunk_cap: u32,
    scratch: ?[*]u8,
    scratch_cap: u32,
    out_header: ?*BookHeader,
) callconv(.c) ra8_err_t {
    return prod.book_chunked_validate_strict(rd, chunk, chunk_cap, scratch, scratch_cap, out_header);
}

const test_sut = @This();

// ---- Stub of the strict validator seam (book_stream.c, stays C) -----------

/// When set, the stub asks the adapter's flat read for this out-of-range
/// offset first, to exercise the defensive range guard.
var stub_probe_offset: ?u64 = null;
var stub_calls: u32 = 0;

const FakeSeams = struct {
    pub fn book_validate_stream_strict(
        read: ?*const fn (?*anyopaque, u64, [*]u8, u32) callconv(.c) u16,
        read_ctx: ?*anyopaque,
        source_size: u64,
        scratch: ?[*]u8,
        scratch_cap: u32,
        out_header: ?*BookHeader,
    ) callconv(.c) u16 {
        _ = scratch_cap;
        stub_calls += 1;
        const read_fn = read orelse return k_ra8_err_null_ptr;
        const scratch_ptr = scratch orelse return k_ra8_err_null_ptr;
        const oh = out_header orelse return k_ra8_err_null_ptr;
        if (stub_probe_offset) |off| {
            return read_fn(read_ctx, off, scratch_ptr, 4);
        }
        const err = read_fn(read_ctx, 0, scratch_ptr, @intCast(source_size));
        if (err != k_ra8_ok) {
            return err;
        }
        std.mem.writeInt(u32, std.mem.asBytes(oh)[12..16], 1234, .little);
        return k_ra8_ok;
    }
};

const impl = test_sut.For(FakeSeams);

// ---- Fixtures --------------------------------------------------------------

/// One-container fixture: 24-byte header (RBKC, chunk 4, total 8, count 2,
/// reserved 0), a 3-entry table {0, 2, 3}, and 3 payload bytes.
var blob: [51]u8 = undefined;

fn testRead(ctx: ?*anyopaque, offset: u64, buf: [*]u8, len: u32) callconv(.c) u16 {
    _ = ctx;
    if (@as(u64, offset) + @as(u64, len) > blob.len) {
        return k_ra8_err_out_of_range;
    }
    @memcpy(buf[0..len], blob[offset..][0..len]);
    return k_ra8_ok;
}

/// The zlib stand-in: copies the compressed bytes and zero-fills the rest,
/// reporting the full requested length as produced.
fn testInflate(src: ?*const anyopaque, src_len: usize, dst: ?*anyopaque, dst_cap: usize, produced: *usize) callconv(.c) u16 {
    _ = src_len;
    const s: [*]const u8 = @ptrCast(src orelse return k_ra8_err_null_ptr);
    const d: [*]u8 = @ptrCast(dst orelse return k_ra8_err_null_ptr);
    @memset(d[0..dst_cap], 0);
    const copy_len = @min(@as(usize, 3), dst_cap);
    @memcpy(d[0..copy_len], s[0..copy_len]);
    produced.* = dst_cap;
    return k_ra8_ok;
}

var table_buf: [3]u64 = .{ 0, 2, 3 };
var staging: [16]u8 = undefined;

fn openReader() !BookChunked {
    @memset(&blob, 0);
    @memcpy(blob[0..4], "RBKC");
    std.mem.writeInt(u32, blob[4..8], 4, .little);
    std.mem.writeInt(u64, blob[8..16], 8, .little);
    std.mem.writeInt(u32, blob[16..20], 2, .little);
    std.mem.writeInt(u32, blob[20..24], 0, .little);
    std.mem.writeInt(u64, blob[24..32], 0, .little);
    std.mem.writeInt(u64, blob[32..40], 2, .little);
    std.mem.writeInt(u64, blob[40..48], 3, .little);
    blob[48] = 0xAA;
    blob[49] = 0xBB;
    blob[50] = 0xCC;
    table_buf = .{ 0, 2, 3 };
    var rd: BookChunked = std.mem.zeroes(BookChunked);
    const err = chunked.book_chunked_open(&rd, testRead, null, blob.len, testInflate, &table_buf, table_buf.len, &staging, staging.len);
    try std.testing.expectEqual(k_ra8_ok, err);
    return rd;
}

// ---- Tests -----------------------------------------------------------------

test "null out_header is rejected without touching the reader" {
    var rd = try openReader();
    var chunk_buf: [8]u8 = undefined;
    var scratch_buf: [64]u8 = undefined;
    const err = impl.book_chunked_validate_strict(&rd, &chunk_buf, chunk_buf.len, &scratch_buf, scratch_buf.len, null);
    try std.testing.expectEqual(k_ra8_err_null_ptr, err);
}

test "null reader zeroes the header and returns null_ptr" {
    _ = try openReader();
    var out: BookHeader = undefined;
    var chunk_buf: [8]u8 = undefined;
    var scratch_buf: [64]u8 = undefined;
    const err = impl.book_chunked_validate_strict(null, &chunk_buf, chunk_buf.len, &scratch_buf, scratch_buf.len, &out);
    try std.testing.expectEqual(k_ra8_err_null_ptr, err);
    try std.testing.expectEqual(@as(u128, 0), @as(u128, @bitCast(std.mem.readInt(u128, std.mem.asBytes(&out)[0..16], .little))));
}

test "output aliasing a workspace is rejected fail-closed" {
    var rd = try openReader();
    // Aligned so the aliased header pointer is well-formed on its own.
    var chunk_buf: [128]u8 align(@alignOf(BookHeader)) = undefined;
    var scratch_buf: [64]u8 = undefined;
    const out: *BookHeader = @ptrCast(&chunk_buf);
    @memset(&chunk_buf, 0);
    const err = impl.book_chunked_validate_strict(&rd, &chunk_buf, chunk_buf.len, &scratch_buf, scratch_buf.len, out);
    try std.testing.expectEqual(k_ra8_err_invalid_arg, err);
    // The aliased storage is untouched (the C contract: rejected without
    // modifying the aliased span).
    try std.testing.expectEqual(@as(u8, 0), chunk_buf[0]);
}

test "workspaces overlapping each other are rejected" {
    var rd = try openReader();
    var workspace: [256]u8 = undefined;
    var out: BookHeader = undefined;
    // chunk (cached at rd.chunk_bytes = 4) and scratch drawn from the same
    // buffer overlap by construction.
    const err = impl.book_chunked_validate_strict(&rd, workspace[0..8], 8, workspace[2..][0..64], 64, &out);
    try std.testing.expectEqual(k_ra8_err_invalid_arg, err);
}

test "bad table shape is revalidated and rejected" {
    var rd = try openReader();
    table_buf[1] = 3;
    table_buf[2] = 2;
    var chunk_buf: [8]u8 = undefined;
    var scratch_buf: [64]u8 = undefined;
    var out: BookHeader = undefined;
    const err = impl.book_chunked_validate_strict(&rd, &chunk_buf, chunk_buf.len, &scratch_buf, scratch_buf.len, &out);
    try std.testing.expectEqual(k_ra8_err_invalid_state, err);
}

test "zero capacities are rejected" {
    var rd = try openReader();
    var chunk_buf: [8]u8 = undefined;
    var scratch_buf: [64]u8 = undefined;
    var out: BookHeader = undefined;
    const err = impl.book_chunked_validate_strict(&rd, &chunk_buf, chunk_buf.len, &scratch_buf, 0, &out);
    try std.testing.expectEqual(k_ra8_err_invalid_size, err);
}

test "chunk cache smaller than the chunk size is rejected" {
    var rd = try openReader();
    var chunk_buf: [2]u8 = undefined;
    var scratch_buf: [64]u8 = undefined;
    var out: BookHeader = undefined;
    const err = impl.book_chunked_validate_strict(&rd, &chunk_buf, chunk_buf.len, &scratch_buf, scratch_buf.len, &out);
    try std.testing.expectEqual(k_ra8_err_invalid_size, err);
}

test "happy path streams the flat blob and returns the validated header" {
    var rd = try openReader();
    var chunk_buf: [8]u8 = undefined;
    var scratch_buf: [64]u8 = undefined;
    var out: BookHeader = undefined;
    stub_calls = 0;
    stub_probe_offset = null;
    const err = impl.book_chunked_validate_strict(&rd, &chunk_buf, chunk_buf.len, &scratch_buf, scratch_buf.len, &out);
    try std.testing.expectEqual(k_ra8_ok, err);
    try std.testing.expectEqual(@as(u32, 1), stub_calls);
    // The marker the stub stamped after a successful flat read came back out.
    try std.testing.expectEqual(@as(u32, 1234), std.mem.readInt(u32, std.mem.asBytes(&out)[12..16], .little));
}

test "the defensive flat-read range guard still returns out_of_range" {
    var rd = try openReader();
    var chunk_buf: [8]u8 = undefined;
    var scratch_buf: [64]u8 = undefined;
    var out: BookHeader = undefined;
    stub_probe_offset = 100;
    const err = impl.book_chunked_validate_strict(&rd, &chunk_buf, chunk_buf.len, &scratch_buf, scratch_buf.len, &out);
    try std.testing.expectEqual(k_ra8_err_out_of_range, err);
}

test "flatRead rejects null dst, misaligned ctx, and zero chunk_bytes" {
    var rd = try openReader();
    var chunk_buf: [8]u8 = undefined;
    var ctx = ChunkValidate{
        .rd = &rd,
        .chunk = &chunk_buf,
        .loaded_idx = 0,
        .loaded_len = 0,
        .loaded = false,
    };
    var dst_buf: [8]u8 = undefined;
    try std.testing.expectEqual(k_ra8_err_null_ptr, flatRead(&ctx, 0, null, 4));

    var raw: [64]u8 align(16) = @splat(0);
    try std.testing.expectEqual(k_ra8_err_invalid_arg, flatRead(@ptrCast(&raw[1]), 0, &dst_buf, 4));

    rd.chunk_bytes = 0;
    try std.testing.expectEqual(k_ra8_err_invalid_state, flatRead(&ctx, 0, &dst_buf, 4));
}
