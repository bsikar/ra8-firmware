const std = @import("std");
const fw_core = @import("fw_core");
const fw_book = @import("fw_book");
const rc = @import("fw_rabook_compile");

const k_ra8_compress_scratch_bytes: usize = 229_376;
const testing = std.testing;

const k_tinfl_flag_parse_zlib_header: c_int = 1;

extern fn tinfl_decompress_mem_to_mem(
    pOut_buf: ?*anyopaque,
    out_buf_len: usize,
    pSrc_buf: ?*const anyopaque,
    src_buf_len: usize,
    flags: c_int,
) callconv(.c) usize;

const k_t_flat_bytes: u32 = 5000;
const k_t_chunk_bytes: u32 = 1024;
const k_t_chunk_count: u32 = 5;
const k_t_offset_count: u32 = k_t_chunk_count + 1;
const k_t_packed_bytes: u32 = 16384;
const k_t_compressed_bytes: u32 = 2048;
const k_t_no_fault: u32 = std.math.maxInt(u32);
const k_t_pattern_mul: u32 = 37;
const k_t_pattern_add: u32 = 11;

const k_t_zero_chunk: u32 = 0;
const k_t_min_chunk: u32 = 1;
const k_t_flat_max: u32 = std.math.maxInt(u32);
const k_t_no_bytes: u64 = 0;
const k_t_no_calls: u32 = 0;

const k_t_fail_table_reserve_call: u32 = 3;
const k_t_fail_payload_call: u32 = 8;
const k_t_fail_backfill_call: u32 = 13;

const TWsMember = enum(u8) {
    null_input = 0,
    null_compressed = 1,
    null_compressor = 2,
    null_offsets = 3,
};

const TIo = struct {
    src: [*]const u8,
    dst: [*]u8,
    src_len: u32,
    dst_cap: u32,
    read_calls: u32 = 0,
    write_calls: u32 = 0,
    short_read_call: u32 = k_t_no_fault,
    short_write_call: u32 = k_t_no_fault,
    fail_read_call: u32 = k_t_no_fault,
    fail_write_call: u32 = k_t_no_fault,
};

const TStorage = struct {
    flat: [k_t_flat_bytes]u8 = @splat(0),
    packed_buf: [k_t_packed_bytes]u8 = @splat(0),
    input: [k_t_chunk_bytes]u8 = @splat(0),
    compressed: [k_t_compressed_bytes]u8 = @splat(0),
    restored: [k_t_flat_bytes]u8 = @splat(0),
    offsets: [k_t_offset_count]u64 = @splat(0),
    compressor_bytes: [k_ra8_compress_scratch_bytes]u8 align(16) = @splat(0),
};

var s_storage: TStorage = .{};

fn internalRdU32(p: [*]const u8) u32 {
    var value: u32 = 0;
    for (0..4) |i| {
        const shift: u5 = @intCast(i * 8);
        value |= @as(u32, p[i]) << shift;
    }
    return value;
}

fn internalRdU64(p: [*]const u8) u64 {
    var value: u64 = 0;
    for (0..8) |i| {
        const shift: u6 = @intCast(i * 8);
        value |= @as(u64, p[i]) << shift;
    }
    return value;
}

fn internalFillFlat() void {
    for (0..s_storage.flat.len) |i| {
        const v: u32 = (@as(u32, @intCast(i)) * k_t_pattern_mul) + k_t_pattern_add;
        s_storage.flat[i] = @truncate(v);
    }
}

fn internalFullWorkspace() rc.fw_rabook_container_workspace_t {
    return .{
        .input = &s_storage.input,
        .compressed = &s_storage.compressed,
        .compressor = &s_storage.compressor_bytes,
        .offsets = &s_storage.offsets,
        .input_cap = @intCast(s_storage.input.len),
        .compressed_cap = @intCast(s_storage.compressed.len),
        .compressor_cap = @intCast(s_storage.compressor_bytes.len),
        .offset_cap = k_t_offset_count,
    };
}

fn internalWsMissing(member: TWsMember) rc.fw_rabook_container_workspace_t {
    var ws = internalFullWorkspace();
    switch (member) {
        .null_input => ws.input = null,
        .null_compressed => ws.compressed = null,
        .null_compressor => ws.compressor = null,
        .null_offsets => ws.offsets = null,
    }
    return ws;
}

fn internalFullIo() TIo {
    return .{
        .src = &s_storage.flat,
        .dst = &s_storage.packed_buf,
        .src_len = @intCast(s_storage.flat.len),
        .dst_cap = @intCast(s_storage.packed_buf.len),
    };
}

fn internalMemRead(
    ctx: ?*anyopaque,
    offset: u32,
    dst: [*c]u8,
    requested: u32,
    out_read: [*c]u32,
) callconv(.c) fw_core.err.ra8_err_t {
    const io: *TIo = @ptrCast(@alignCast(ctx.?));
    const call = io.read_calls;
    io.read_calls += 1;
    if (call == io.fail_read_call) {
        return fw_core.err.k_ra8_err_hw_error;
    }
    if (offset > io.src_len or requested > (io.src_len - offset)) {
        return fw_core.err.k_ra8_err_invalid_size;
    }
    var copied = requested;
    if (call == io.short_read_call and copied != 0) {
        copied -= 1;
    }
    if (copied > 0) {
        @memcpy(dst[0..copied], io.src[offset .. offset + copied]);
    }
    out_read.* = copied;
    return fw_core.err.k_ra8_ok;
}

fn internalMemWrite(
    ctx: ?*anyopaque,
    offset: u64,
    src: [*c]const u8,
    requested: u32,
    out_written: [*c]u32,
) callconv(.c) fw_core.err.ra8_err_t {
    const io: *TIo = @ptrCast(@alignCast(ctx.?));
    const call = io.write_calls;
    io.write_calls += 1;
    if (call == io.fail_write_call) {
        return fw_core.err.k_ra8_fail;
    }
    if (offset > io.dst_cap or @as(u64, requested) > (@as(u64, io.dst_cap) - offset)) {
        return fw_core.err.k_ra8_err_invalid_size;
    }
    var copied = requested;
    if (call == io.short_write_call and copied != 0) {
        copied -= 1;
    }
    if (copied > 0) {
        const off: usize = @intCast(offset);
        @memcpy(io.dst[off .. off + copied], src[0..copied]);
    }
    out_written.* = copied;
    return fw_core.err.k_ra8_ok;
}

test "rabook container multi-chunk round-trip" {
    internalFillFlat();
    @memset(&s_storage.packed_buf, 0);
    @memset(&s_storage.restored, 0);
    var io = internalFullIo();
    var ws = internalFullWorkspace();
    var out_len: u64 = 0;
    try testing.expectEqual(fw_core.err.k_ra8_ok, rc.fw_rabook_container_write(
        internalMemRead,
        &io,
        @intCast(s_storage.flat.len),
        k_t_chunk_bytes,
        internalMemWrite,
        &io,
        &ws,
        &out_len,
    ));
    try testing.expect(
        s_storage.packed_buf[0] == 'R' and
            s_storage.packed_buf[1] == 'B' and
            s_storage.packed_buf[2] == 'K' and
            s_storage.packed_buf[3] == 'C',
    );
    try testing.expectEqual(k_t_chunk_bytes, internalRdU32(s_storage.packed_buf[4..].ptr));
    try testing.expectEqual(@as(u64, k_t_flat_bytes), internalRdU64(s_storage.packed_buf[8..].ptr));
    try testing.expectEqual(k_t_chunk_count, internalRdU32(s_storage.packed_buf[16..].ptr));
    try testing.expectEqual(@as(u32, 0), internalRdU32(s_storage.packed_buf[20..].ptr));

    const payload_off: u64 = @as(u64, fw_book.k_book_container_header_len) +
        (@as(u64, k_t_offset_count) * @as(u64, fw_book.k_book_container_entry_len));
    try testing.expectEqual(@as(u64, 0), internalRdU64(s_storage.packed_buf[fw_book.k_book_container_header_len..].ptr));

    for (0..k_t_chunk_count) |idx| {
        const i: u32 = @intCast(idx);
        const begin = internalRdU64(s_storage.packed_buf[fw_book.k_book_container_header_len + (i * fw_book.k_book_container_entry_len) ..].ptr);
        const end = internalRdU64(s_storage.packed_buf[fw_book.k_book_container_header_len + ((i + 1) * fw_book.k_book_container_entry_len) ..].ptr);
        try testing.expect(end > begin);
        const flat_off = i * k_t_chunk_bytes;
        const remaining = k_t_flat_bytes - flat_off;
        const expected: u32 = if (remaining < k_t_chunk_bytes) remaining else k_t_chunk_bytes;
        const got = tinfl_decompress_mem_to_mem(
            &s_storage.restored[flat_off],
            expected,
            &s_storage.packed_buf[@intCast(payload_off + begin)],
            @intCast(end - begin),
            k_tinfl_flag_parse_zlib_header,
        );
        try testing.expectEqual(@as(usize, expected), got);
    }
    try testing.expectEqualSlices(u8, &s_storage.flat, &s_storage.restored);
    const end_off = internalRdU64(s_storage.packed_buf[fw_book.k_book_container_header_len + (k_t_chunk_count * fw_book.k_book_container_entry_len) ..].ptr);
    try testing.expectEqual(payload_off + end_off, out_len);
}

test "rabook container validation" {
    var io = internalFullIo();
    var ws = internalFullWorkspace();
    var out_len: u64 = 99;
    try testing.expectEqual(fw_core.err.k_ra8_err_null_ptr, rc.fw_rabook_container_write(
        null,
        &io,
        k_t_flat_bytes,
        k_t_chunk_bytes,
        internalMemWrite,
        &io,
        &ws,
        &out_len,
    ));
    try testing.expectEqual(@as(u64, 0), out_len);
    try testing.expectEqual(fw_core.err.k_ra8_err_invalid_arg, rc.fw_rabook_container_write(
        internalMemRead,
        &io,
        0,
        k_t_chunk_bytes,
        internalMemWrite,
        &io,
        &ws,
        &out_len,
    ));
    ws.input_cap = k_t_chunk_bytes - 1;
    try testing.expectEqual(fw_core.err.k_ra8_err_invalid_size, rc.fw_rabook_container_write(
        internalMemRead,
        &io,
        k_t_flat_bytes,
        k_t_chunk_bytes,
        internalMemWrite,
        &io,
        &ws,
        &out_len,
    ));
    ws = internalFullWorkspace();
    ws.offset_cap = k_t_offset_count - 1;
    try testing.expectEqual(fw_core.err.k_ra8_err_invalid_size, rc.fw_rabook_container_write(
        internalMemRead,
        &io,
        k_t_flat_bytes,
        k_t_chunk_bytes,
        internalMemWrite,
        &io,
        &ws,
        &out_len,
    ));
    ws = internalFullWorkspace();
    ws.compressor_cap = k_ra8_compress_scratch_bytes - 1;
    try testing.expectEqual(fw_core.err.k_ra8_err_invalid_size, rc.fw_rabook_container_write(
        internalMemRead,
        &io,
        k_t_flat_bytes,
        k_t_chunk_bytes,
        internalMemWrite,
        &io,
        &ws,
        &out_len,
    ));
}

test "rabook container write faults" {
    var ws = internalFullWorkspace();
    var out_len: u64 = 0;
    var io = internalFullIo();
    io.short_write_call = 0;
    try testing.expectEqual(fw_core.err.k_ra8_err_invalid_size, rc.fw_rabook_container_write(
        internalMemRead,
        &io,
        k_t_flat_bytes,
        k_t_chunk_bytes,
        internalMemWrite,
        &io,
        &ws,
        &out_len,
    ));
    io = internalFullIo();
    io.fail_write_call = 0;
    try testing.expectEqual(fw_core.err.k_ra8_fail, rc.fw_rabook_container_write(
        internalMemRead,
        &io,
        k_t_flat_bytes,
        k_t_chunk_bytes,
        internalMemWrite,
        &io,
        &ws,
        &out_len,
    ));
}

test "rabook container read and capacity faults" {
    var ws = internalFullWorkspace();
    var out_len: u64 = 0;
    var io = internalFullIo();
    io.short_read_call = 0;
    try testing.expectEqual(fw_core.err.k_ra8_err_invalid_size, rc.fw_rabook_container_write(
        internalMemRead,
        &io,
        k_t_flat_bytes,
        k_t_chunk_bytes,
        internalMemWrite,
        &io,
        &ws,
        &out_len,
    ));
    io = internalFullIo();
    io.fail_read_call = 0;
    try testing.expectEqual(fw_core.err.k_ra8_err_hw_error, rc.fw_rabook_container_write(
        internalMemRead,
        &io,
        k_t_flat_bytes,
        k_t_chunk_bytes,
        internalMemWrite,
        &io,
        &ws,
        &out_len,
    ));
    io = internalFullIo();
    ws = internalFullWorkspace();
    ws.compressed_cap = 1;
    try testing.expectEqual(fw_core.err.k_ra8_err_no_mem, rc.fw_rabook_container_write(
        internalMemRead,
        &io,
        k_t_flat_bytes,
        k_t_chunk_bytes,
        internalMemWrite,
        &io,
        &ws,
        &out_len,
    ));
}

test "rabook container required pointers" {
    internalFillFlat();
    var io = internalFullIo();
    var ws = internalFullWorkspace();
    var out_len: u64 = 0;
    try testing.expectEqual(fw_core.err.k_ra8_err_null_ptr, rc.fw_rabook_container_write(
        internalMemRead,
        &io,
        k_t_flat_bytes,
        k_t_chunk_bytes,
        null,
        &io,
        &ws,
        &out_len,
    ));
    try testing.expectEqual(fw_core.err.k_ra8_err_null_ptr, rc.fw_rabook_container_write(
        internalMemRead,
        &io,
        k_t_flat_bytes,
        k_t_chunk_bytes,
        internalMemWrite,
        &io,
        null,
        &out_len,
    ));
    try testing.expectEqual(fw_core.err.k_ra8_err_null_ptr, rc.fw_rabook_container_write(
        internalMemRead,
        &io,
        k_t_flat_bytes,
        k_t_chunk_bytes,
        internalMemWrite,
        &io,
        &ws,
        null,
    ));
    inline for (.{ TWsMember.null_input, TWsMember.null_compressed, TWsMember.null_compressor, TWsMember.null_offsets }) |member| {
        var partial = internalWsMissing(member);
        try testing.expectEqual(fw_core.err.k_ra8_err_null_ptr, rc.fw_rabook_container_write(
            internalMemRead,
            &io,
            k_t_flat_bytes,
            k_t_chunk_bytes,
            internalMemWrite,
            &io,
            &partial,
            &out_len,
        ));
        try testing.expectEqual(k_t_no_bytes, out_len);
    }
    try testing.expectEqual(k_t_no_calls, io.write_calls);
    try testing.expectEqual(k_t_no_calls, io.read_calls);
}

test "rabook container size arguments" {
    var io = internalFullIo();
    var ws = internalFullWorkspace();
    var out_len: u64 = std.math.maxInt(u64);
    try testing.expectEqual(fw_core.err.k_ra8_err_invalid_arg, rc.fw_rabook_container_write(
        internalMemRead,
        &io,
        k_t_flat_bytes,
        k_t_zero_chunk,
        internalMemWrite,
        &io,
        &ws,
        &out_len,
    ));
    try testing.expectEqual(k_t_no_bytes, out_len);
    out_len = std.math.maxInt(u64);
    try testing.expectEqual(fw_core.err.k_ra8_err_invalid_size, rc.fw_rabook_container_write(
        internalMemRead,
        &io,
        k_t_flat_max,
        k_t_min_chunk,
        internalMemWrite,
        &io,
        &ws,
        &out_len,
    ));
    try testing.expectEqual(k_t_no_bytes, out_len);
    try testing.expectEqual(k_t_no_calls, io.write_calls);
    try testing.expectEqual(k_t_no_calls, io.read_calls);
}

test "rabook container staged write faults" {
    internalFillFlat();
    var ws = internalFullWorkspace();
    const stages = [_]u32{
        k_t_fail_table_reserve_call,
        k_t_fail_payload_call,
        k_t_fail_backfill_call,
    };
    for (stages) |stage| {
        var io = internalFullIo();
        var out_len: u64 = std.math.maxInt(u64);
        io.fail_write_call = stage;
        try testing.expectEqual(fw_core.err.k_ra8_fail, rc.fw_rabook_container_write(
            internalMemRead,
            &io,
            k_t_flat_bytes,
            k_t_chunk_bytes,
            internalMemWrite,
            &io,
            &ws,
            &out_len,
        ));
        try testing.expectEqual(k_t_no_bytes, out_len);
        try testing.expectEqual(stage + 1, io.write_calls);
    }
}
