//! Tests for the demand-paged "RBKC" chunk reader, ported from
//! `apps/shared_libs/fw_book/tests/src/test_book_chunked.c`.

const std = @import("std");
const c = @import("c");

extern fn mz_compress2(
    pDest: [*c]u8,
    pDest_len: [*c]c.mz_ulong,
    pSource: [*c]const u8,
    source_len: c.mz_ulong,
    level: c_int,
) callconv(.c) c_int;

const MZ_OK: c_int = 0;
const MZ_BEST_COMPRESSION: c_int = 9;

const bcx_blob_len: u32 = 600;
const bcx_chunk_bytes: u32 = 256;
const bcx_chunk_count: u32 = 3;
const bcx_last_span: u32 = 88;
const bcx_short_span: u32 = 60;
const bcx_file_cap: usize = 2048;
const bcx_table_cap: u32 = 8;
const bcx_staging_cap: u32 = 512;
const bcx_tiny_table: u32 = 3;
const bcx_tiny_staging: u32 = 8;
const bcx_short_file: u64 = 10;
const bcx_table_cut: u64 = 40;
const bcx_pattern_mul: u32 = 31;
const bcx_pattern_add: u32 = 7;

const bcx_validate_scratch: u32 = 64;
const bcx_short_chunk_cap: u32 = 255;
const bcx_one_chunk_byte: u32 = 1;
const bcx_table_bad_first: u64 = 1;

const bcx_total_over_u32: u64 = @as(u64, std.math.maxInt(u32)) + 2;
const bcx_payload_ceiling: u64 = std.math.maxInt(u64);
const bcx_ceiling_gap: usize = 8;

const bcx_table_first: usize = 0;
const bcx_table_second: usize = 1;

const BcxFile = struct {
    data: [*]const u8 = undefined,
    len: u64 = 0,
    fail_at: u32 = 0,
    calls: u32 = 0,
};

fn bcxFileRead(ctx: ?*anyopaque, offset: u64, buf: [*c]u8, len: u32) callconv(.c) c.ra8_err_t {
    const f: *BcxFile = @ptrCast(@alignCast(ctx.?));
    f.calls += 1;
    if ((f.fail_at != 0) and (f.calls == f.fail_at)) {
        return c.k_ra8_err_hw_timeout;
    }
    if ((offset + @as(u64, len)) > f.len) {
        return c.k_ra8_err_out_of_range;
    }
    const off: usize = @intCast(offset);
    @memcpy(buf[0..len], f.data[off..][0..len]);
    return c.k_ra8_ok;
}

var s_tinfl: c.tinfl_decompressor = .{};

fn bcxInflate(src: ?*const anyopaque, src_len: usize, dst: ?*anyopaque, dst_cap: usize, out_len: [*c]usize) callconv(.c) c.ra8_err_t {
    s_tinfl.m_state = 0;
    var in_n: usize = src_len;
    var out_n: usize = dst_cap;
    const dst_ptr: [*c]u8 = @ptrCast(dst);
    const flags: c.mz_uint32 = @intCast(c.TINFL_FLAG_PARSE_ZLIB_HEADER | c.TINFL_FLAG_USING_NON_WRAPPING_OUTPUT_BUF);
    const st = c.tinfl_decompress(
        &s_tinfl,
        @ptrCast(src),
        &in_n,
        dst_ptr,
        dst_ptr,
        &out_n,
        flags,
    );
    if (st != c.TINFL_STATUS_DONE) {
        return c.k_ra8_err_invalid_size;
    }
    out_len[0] = out_n;
    return c.k_ra8_ok;
}

var s_blob: [bcx_blob_len]u8 = @splat(0);

fn bcxFillBlob() void {
    for (0..bcx_blob_len) |i| {
        s_blob[i] = @truncate((@as(u32, @intCast(i)) * bcx_pattern_mul) + bcx_pattern_add);
    }
}

fn bcxCompressChunks(
    streams: *[bcx_chunk_count][bcx_staging_cap]u8,
    stream_len: *[bcx_chunk_count]c.mz_ulong,
    offs: *[bcx_chunk_count + 1]u64,
    short_last: bool,
) !void {
    for (0..bcx_chunk_count) |i| {
        const at: u32 = @as(u32, @intCast(i)) * bcx_chunk_bytes;
        var span: u32 = bcx_blob_len - at;
        if (span > bcx_chunk_bytes) {
            span = bcx_chunk_bytes;
        }
        if (short_last and (i == (bcx_chunk_count - 1))) {
            span = bcx_short_span;
        }
        stream_len[i] = bcx_staging_cap;
        const rc = mz_compress2(
            &streams[i][0],
            &stream_len[i],
            &s_blob[at],
            @intCast(span),
            MZ_BEST_COMPRESSION,
        );
        try std.testing.expectEqual(MZ_OK, rc);
        offs[i + 1] = offs[i] + @as(u64, @intCast(stream_len[i]));
    }
}

fn bcxWriteHeader(out: []u8, count: u32) usize {
    var pos: usize = 0;
    @memcpy(out[pos..][0..4], "RBKC");
    pos += 4;
    const chunk_bytes: u32 = bcx_chunk_bytes;
    @memcpy(out[pos..][0..@sizeOf(u32)], std.mem.asBytes(&chunk_bytes));
    pos += @sizeOf(u32);
    const total: u64 = bcx_blob_len;
    @memcpy(out[pos..][0..@sizeOf(u64)], std.mem.asBytes(&total));
    pos += @sizeOf(u64);
    @memcpy(out[pos..][0..@sizeOf(u32)], std.mem.asBytes(&count));
    pos += @sizeOf(u32);
    const reserved: u32 = 0;
    @memcpy(out[pos..][0..@sizeOf(u32)], std.mem.asBytes(&reserved));
    pos += @sizeOf(u32);
    return pos;
}

fn bcxPack(out: []u8, short_last: bool) !u64 {
    const count: u32 = bcx_chunk_count;
    var offs: [bcx_chunk_count + 1]u64 = @splat(0);
    var streams: [bcx_chunk_count][bcx_staging_cap]u8 = @splat(@splat(0));
    var stream_len: [bcx_chunk_count]c.mz_ulong = @splat(0);

    try bcxCompressChunks(&streams, &stream_len, &offs, short_last);

    var pos = bcxWriteHeader(out, count);
    const offs_bytes = std.mem.sliceAsBytes(&offs);
    @memcpy(out[pos..][0..offs_bytes.len], offs_bytes);
    pos += offs_bytes.len;
    for (0..count) |i| {
        const slen: usize = @intCast(stream_len[i]);
        @memcpy(out[pos..][0..slen], streams[i][0..slen]);
        pos += slen;
    }
    return @intCast(pos);
}

fn bcxOpen(
    rd: *c.book_chunked_t,
    file: *BcxFile,
    container: []const u8,
    file_len: u64,
    table_buf: []u64,
    staging: []u8,
) c.ra8_err_t {
    file.* = .{ .data = container.ptr, .len = file_len, .fail_at = 0, .calls = 0 };
    return c.book_chunked_open(
        rd,
        bcxFileRead,
        file,
        file_len,
        bcxInflate,
        table_buf.ptr,
        bcx_table_cap,
        staging.ptr,
        bcx_staging_cap,
    );
}

test "book_chunked_open happy path" {
    bcxFillBlob();
    var container: [bcx_file_cap]u8 = @splat(0);
    const file_len = try bcxPack(&container, false);

    var rd: c.book_chunked_t = .{};
    var file: BcxFile = .{};
    var table_buf: [bcx_table_cap]u64 = @splat(0);
    var staging: [bcx_staging_cap]u8 = @splat(0);
    try std.testing.expectEqual(c.k_ra8_ok, bcxOpen(&rd, &file, &container, file_len, &table_buf, &staging));

    try std.testing.expectEqual(bcx_chunk_bytes, rd.chunk_bytes);
    try std.testing.expectEqual(bcx_chunk_count, rd.chunk_count);
    try std.testing.expectEqual(@as(u64, bcx_blob_len), rd.inflated_total);
    try std.testing.expect(rd.table == &table_buf[0]);
    const expected_payload: u64 = @as(u64, c.k_book_container_header_len) +
        ((@as(u64, bcx_chunk_count) + 1) * @as(u64, c.k_book_container_entry_len));
    try std.testing.expectEqual(expected_payload, rd.payload_off);
    try std.testing.expectEqual(@as(u64, 0), rd.table[0]);
}

const BcxGuardCtx = struct {
    container: []u8,
    file_len: u64,
    table: []u64,
    staging: []u8,
};

fn bcxExpectNullOpen(
    rd: ?*c.book_chunked_t,
    read_fn: c.ra8_vsource_read_fn,
    file: ?*anyopaque,
    inflate_fn: c.book_inflate_fn,
    table: ?[*]u64,
    staging: ?[*]u8,
    file_len: u64,
) !void {
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.book_chunked_open(rd, read_fn, file, file_len, inflate_fn, table, bcx_table_cap, staging, bcx_staging_cap),
    );
}

fn bcxExpectOpenErr(
    want: c.ra8_err_t,
    rd: *c.book_chunked_t,
    file: *BcxFile,
    g: *const BcxGuardCtx,
    table_cap: u32,
    stage_cap: u32,
) !void {
    file.* = .{ .data = g.container.ptr, .len = g.file_len, .fail_at = 0, .calls = 0 };
    try std.testing.expectEqual(
        want,
        c.book_chunked_open(rd, bcxFileRead, file, g.file_len, bcxInflate, g.table.ptr, table_cap, g.staging.ptr, stage_cap),
    );
}

fn bcxOpenGuardsNull(rd: *c.book_chunked_t, file: *BcxFile, g: *const BcxGuardCtx) !void {
    try bcxExpectNullOpen(null, bcxFileRead, file, bcxInflate, g.table.ptr, g.staging.ptr, g.file_len);
    try bcxExpectNullOpen(rd, null, file, bcxInflate, g.table.ptr, g.staging.ptr, g.file_len);
    try bcxExpectNullOpen(rd, bcxFileRead, file, null, g.table.ptr, g.staging.ptr, g.file_len);
    try bcxExpectNullOpen(rd, bcxFileRead, file, bcxInflate, null, g.staging.ptr, g.file_len);
    try bcxExpectNullOpen(rd, bcxFileRead, file, bcxInflate, g.table.ptr, null, g.file_len);
}

fn bcxOpenGuardsCapacity(rd: *c.book_chunked_t, file: *BcxFile, g: *const BcxGuardCtx) !void {
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_size,
        bcxOpen(rd, file, g.container, bcx_short_file, g.table, g.staging),
    );
    try std.testing.expect(rd.table == null);

    var bad_magic: [bcx_file_cap]u8 = @splat(0);
    const flen: usize = @intCast(g.file_len);
    @memcpy(bad_magic[0..flen], g.container[0..flen]);
    bad_magic[0] = 'X';
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        bcxOpen(rd, file, &bad_magic, g.file_len, g.table, g.staging),
    );

    try bcxExpectOpenErr(c.k_ra8_err_invalid_size, rd, file, g, bcx_tiny_table, bcx_staging_cap);
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_size,
        bcxOpen(rd, file, g.container, bcx_table_cut, g.table, g.staging),
    );
    try bcxExpectOpenErr(c.k_ra8_err_invalid_size, rd, file, g, bcx_table_cap, bcx_tiny_staging);
}

fn bcxOpenGuardsReadfail(rd: *c.book_chunked_t, file: *BcxFile, g: *const BcxGuardCtx) !void {
    file.* = .{ .data = g.container.ptr, .len = g.file_len, .fail_at = 1, .calls = 0 };
    try std.testing.expectEqual(
        c.k_ra8_err_hw_timeout,
        c.book_chunked_open(rd, bcxFileRead, file, g.file_len, bcxInflate, g.table.ptr, bcx_table_cap, g.staging.ptr, bcx_staging_cap),
    );
}

test "book_chunked_open guards" {
    bcxFillBlob();
    var container: [bcx_file_cap]u8 = @splat(0);
    const file_len = try bcxPack(&container, false);

    var rd: c.book_chunked_t = .{};
    var file: BcxFile = .{ .data = &container, .len = file_len };
    var table_buf: [bcx_table_cap]u64 = @splat(0);
    var staging: [bcx_staging_cap]u8 = @splat(0);
    const g: BcxGuardCtx = .{
        .container = &container,
        .file_len = file_len,
        .table = &table_buf,
        .staging = &staging,
    };

    try bcxOpenGuardsNull(&rd, &file, &g);
    try bcxOpenGuardsCapacity(&rd, &file, &g);
    try bcxOpenGuardsReadfail(&rd, &file, &g);
}

test "book_chunked_read sequential reassembly" {
    bcxFillBlob();
    var container: [bcx_file_cap]u8 = @splat(0);
    const file_len = try bcxPack(&container, false);

    var rd: c.book_chunked_t = .{};
    var file: BcxFile = .{};
    var table_buf: [bcx_table_cap]u64 = @splat(0);
    var staging: [bcx_staging_cap]u8 = @splat(0);
    try std.testing.expectEqual(c.k_ra8_ok, bcxOpen(&rd, &file, &container, file_len, &table_buf, &staging));

    var out: [bcx_blob_len]u8 = @splat(0);
    var at: u32 = 0;
    while (at < bcx_blob_len) : (at += bcx_chunk_bytes) {
        var span: u32 = bcx_blob_len - at;
        if (span > bcx_chunk_bytes) {
            span = bcx_chunk_bytes;
        }
        try std.testing.expectEqual(c.k_ra8_ok, c.book_chunked_read(&rd, at, &out[at], span));
    }
    try std.testing.expectEqualSlices(u8, &s_blob, &out);
}

fn bcxReadGuardsUnbound(rd: *c.book_chunked_t, out: [*]u8) !void {
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.book_chunked_read(null, 0, out, bcx_chunk_bytes));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.book_chunked_read(rd, 0, null, bcx_chunk_bytes));
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.book_chunked_read(rd, 0, out, bcx_chunk_bytes));
}

fn bcxReadGuardsShortspan(out: [*]u8, staging: []u8) !void {
    var short_container: [bcx_file_cap]u8 = @splat(0);
    const short_len = try bcxPack(&short_container, true);
    var srd: c.book_chunked_t = .{};
    var sfile: BcxFile = .{};
    var stable: [bcx_table_cap]u64 = @splat(0);
    try std.testing.expectEqual(c.k_ra8_ok, bcxOpen(&srd, &sfile, &short_container, short_len, &stable, staging));
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_size,
        c.book_chunked_read(&srd, 2 * @as(u64, bcx_chunk_bytes), out, bcx_last_span),
    );
}

test "book_chunked_read guards" {
    bcxFillBlob();
    var container: [bcx_file_cap]u8 = @splat(0);
    const file_len = try bcxPack(&container, false);

    var rd: c.book_chunked_t = .{};
    var file: BcxFile = .{};
    var table_buf: [bcx_table_cap]u64 = @splat(0);
    var staging: [bcx_staging_cap]u8 = @splat(0);
    var out: [bcx_chunk_bytes]u8 = @splat(0);

    try bcxReadGuardsUnbound(&rd, &out);

    try std.testing.expectEqual(c.k_ra8_ok, bcxOpen(&rd, &file, &container, file_len, &table_buf, &staging));

    try std.testing.expectEqual(
        c.k_ra8_err_out_of_range,
        c.book_chunked_read(&rd, @as(u64, bcx_chunk_count) * @as(u64, bcx_chunk_bytes), &out[0], bcx_chunk_bytes),
    );

    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.book_chunked_read(&rd, bcx_chunk_bytes / 2, &out[0], bcx_chunk_bytes),
    );

    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.book_chunked_read(&rd, 0, &out[0], bcx_chunk_bytes - 1),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.book_chunked_read(&rd, 2 * @as(u64, bcx_chunk_bytes), &out[0], bcx_chunk_bytes),
    );

    file.fail_at = file.calls + 1;
    try std.testing.expectEqual(
        c.k_ra8_err_hw_timeout,
        c.book_chunked_read(&rd, 0, &out[0], bcx_chunk_bytes),
    );
    file.fail_at = 0;

    const c0_at: usize = @intCast(rd.payload_off + rd.table[0] + 4);
    const saved = container[c0_at];
    container[c0_at] = ~saved;
    const corrupt_err = c.book_chunked_read(&rd, 0, &out[0], bcx_chunk_bytes);
    container[c0_at] = saved;
    try std.testing.expect(corrupt_err != c.k_ra8_ok);

    try bcxReadGuardsShortspan(&out, &staging);
}

const BcxValidateCtx = struct {
    rd: *c.book_chunked_t,
    chunk: [*]u8,
    scratch: [*]u8,
    table: []u64,
};

fn bcxExpectStateReject(v: *const BcxValidateCtx, broken_in: c.book_chunked_t) !void {
    var broken = broken_in;
    var hdr: c.book_header_t = .{ .total_size = std.math.maxInt(u32) };
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_state,
        c.book_chunked_validate_strict(&broken, v.chunk, bcx_chunk_bytes, v.scratch, bcx_validate_scratch, &hdr),
    );
    try std.testing.expectEqual(@as(u32, 0), hdr.total_size);
}

fn bcxValidateArgGuards(v: *const BcxValidateCtx) !void {
    var hdr: c.book_header_t = .{ .total_size = std.math.maxInt(u32) };
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.book_chunked_validate_strict(v.rd, v.chunk, bcx_chunk_bytes, v.scratch, bcx_validate_scratch, null),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.book_chunked_validate_strict(null, v.chunk, bcx_chunk_bytes, v.scratch, bcx_validate_scratch, &hdr),
    );
    try std.testing.expectEqual(@as(u32, 0), hdr.total_size);
    hdr.total_size = std.math.maxInt(u32);
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.book_chunked_validate_strict(v.rd, null, bcx_chunk_bytes, v.scratch, bcx_validate_scratch, &hdr),
    );
    try std.testing.expectEqual(@as(u32, 0), hdr.total_size);
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.book_chunked_validate_strict(v.rd, v.chunk, bcx_chunk_bytes, null, bcx_validate_scratch, &hdr),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_size,
        c.book_chunked_validate_strict(v.rd, v.chunk, 0, v.scratch, bcx_validate_scratch, &hdr),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_size,
        c.book_chunked_validate_strict(v.rd, v.chunk, bcx_chunk_bytes, v.scratch, 0, &hdr),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_size,
        c.book_chunked_validate_strict(v.rd, v.chunk, bcx_short_chunk_cap, v.scratch, bcx_validate_scratch, &hdr),
    );
}

fn bcxValidateReaderFields(v: *const BcxValidateCtx) !void {
    var broken = v.rd.*;
    broken.file_read = null;
    try bcxExpectStateReject(v, broken);

    broken = v.rd.*;
    broken.inflate_cb = null;
    try bcxExpectStateReject(v, broken);

    broken = v.rd.*;
    broken.table = null;
    try bcxExpectStateReject(v, broken);

    broken = v.rd.*;
    broken.chunk_bytes = 0;
    try bcxExpectStateReject(v, broken);

    broken = v.rd.*;
    broken.chunk_count = 0;
    try bcxExpectStateReject(v, broken);

    broken = v.rd.*;
    broken.inflated_total = 0;
    try bcxExpectStateReject(v, broken);

    broken = v.rd.*;
    broken.staging_cap = 0;
    try bcxExpectStateReject(v, broken);

    broken = v.rd.*;
    broken.chunk_bytes = bcx_one_chunk_byte;
    broken.inflated_total = bcx_total_over_u32;
    try bcxExpectStateReject(v, broken);

    broken = v.rd.*;
    broken.payload_off = bcx_payload_ceiling;
    try bcxExpectStateReject(v, broken);
}

fn bcxValidateReaderTable(v: *const BcxValidateCtx) !void {
    var broken = v.rd.*;
    broken.table = v.table.ptr;
    const entries: usize = bcx_chunk_count + 1;

    @memcpy(v.table[0..entries], v.rd.table[0..entries]);
    v.table[bcx_table_first] = bcx_table_bad_first;
    try bcxExpectStateReject(v, broken);

    @memcpy(v.table[0..entries], v.rd.table[0..entries]);
    v.table[bcx_table_second] = v.table[bcx_table_first];
    try bcxExpectStateReject(v, broken);

    @memcpy(v.table[0..entries], v.rd.table[0..entries]);
    v.table[bcx_table_second] = @as(u64, bcx_staging_cap) + 1;
    try bcxExpectStateReject(v, broken);
}

noinline fn bogusHeaderPtr(gap: usize) [*c]c.book_header_t {
    @setRuntimeSafety(false);
    const addr: usize = std.math.maxInt(usize) -% gap;
    const p: [*c]align(1) c.book_header_t = @ptrFromInt(addr);
    return @alignCast(p);
}

fn bcxValidateSpanOverflow(v: *const BcxValidateCtx) !void {
    const ceiling = bogusHeaderPtr(bcx_ceiling_gap);
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.book_chunked_validate_strict(v.rd, v.chunk, bcx_chunk_bytes, v.scratch, bcx_validate_scratch, ceiling),
    );

    var hdr: c.book_header_t = .{ .total_size = std.math.maxInt(u32) };
    var broken = v.rd.*;
    broken.staging = @ptrFromInt(std.math.maxInt(usize) - bcx_ceiling_gap);
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.book_chunked_validate_strict(&broken, v.chunk, bcx_chunk_bytes, v.scratch, bcx_validate_scratch, &hdr),
    );
    try std.testing.expectEqual(std.math.maxInt(u32), hdr.total_size);
}

fn internalLogSink(ctx: ?*anyopaque, byte: u8) callconv(.c) void {
    _ = ctx;
    _ = byte;
}

test "book_chunked_validate_strict guards" {
    c.ra8_log_set_byte_sink(internalLogSink, null);
    defer c.ra8_log_set_byte_sink(null, null);

    bcxFillBlob();
    var container: [bcx_file_cap]u8 = @splat(0);
    const file_len = try bcxPack(&container, false);

    var rd: c.book_chunked_t = .{};
    var file: BcxFile = .{};
    var table_buf: [bcx_table_cap]u64 = @splat(0);
    var staging: [bcx_staging_cap]u8 = @splat(0);
    try std.testing.expectEqual(c.k_ra8_ok, bcxOpen(&rd, &file, &container, file_len, &table_buf, &staging));

    var chunk: [bcx_chunk_bytes]u8 = @splat(0);
    var scratch: [bcx_validate_scratch]u8 = @splat(0);
    var bad_table: [bcx_table_cap]u64 = @splat(0);
    const v: BcxValidateCtx = .{
        .rd = &rd,
        .chunk = &chunk,
        .scratch = &scratch,
        .table = &bad_table,
    };

    try bcxValidateArgGuards(&v);
    try bcxValidateReaderFields(&v);
    try bcxValidateReaderTable(&v);
    try bcxValidateSpanOverflow(&v);
}
