//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Streamed pseudo-memory and RBKC-z9 block-sweep backends.

const std = @import("std");
const fw_core = @import("fw_core");
const fw_mem = @import("fw_mem");
const err = fw_core.err;
const k_book_container_header_len: u32 = 24;
const k_book_container_entry_len: u32 = 8;
const internal = @import("internal_types.zig");

const k_cbs_codec_input_bytes: u32 = 4096;
const k_cbs_codec_window_bits: i32 = 15;

// Deflate constants matching the retired miniz API surface (now pure-Zig fw_deflate).
const MZ_FALSE: i32 = 0;
const MZ_TRUE: i32 = 1;
const MZ_DEFAULT_STRATEGY: i32 = 0;
const MZ_BEST_COMPRESSION: i32 = 9;

const TDEFL_NO_FLUSH: i32 = 0;
const TDEFL_FINISH: i32 = 4;
const TDEFL_STATUS_OKAY: i32 = 0;
const TDEFL_STATUS_DONE: i32 = 1;
const TDEFL_MAX_HUFF_TABLES = 3;
const TDEFL_MAX_HUFF_SYMBOLS = 288;
const TDEFL_LZ_DICT_SIZE = 32768;
const TDEFL_MAX_MATCH_LEN = 258;
const TDEFL_LZ_CODE_BUF_SIZE = 64 * 1024;
const TDEFL_OUT_BUF_SIZE = (TDEFL_LZ_CODE_BUF_SIZE * 13) / 10;
const TDEFL_LZ_HASH_BITS = 15;
const TDEFL_LZ_HASH_SIZE = 1 << TDEFL_LZ_HASH_BITS;

const tdefl_put_buf_func_ptr =
    *const fn (buf: ?*const anyopaque, len: i32, user: ?*anyopaque) callconv(.c) i32;

const TdeflCompressor = extern struct { m_opaque: [28672]u64 };

const TINFL_FLAG_PARSE_ZLIB_HEADER: u32 = 1;
const TINFL_FLAG_HAS_MORE_INPUT: u32 = 2;
const TINFL_FLAG_USING_NON_WRAPPING_OUTPUT_BUF: u32 = 4;
const TINFL_STATUS_DONE: i32 = 0;
const TINFL_STATUS_NEEDS_MORE_INPUT: i32 = 1;
const TINFL_MAX_HUFF_TABLES = 3;
const TINFL_MAX_HUFF_SYMBOLS_0 = 288;
const TINFL_MAX_HUFF_SYMBOLS_1 = 32;
const TINFL_MAX_HUFF_SYMBOLS_2 = 19;
const TINFL_FAST_LOOKUP_BITS = 10;
const TINFL_FAST_LOOKUP_SIZE = 1 << TINFL_FAST_LOOKUP_BITS;

const TinflDecompressor = extern struct { m_state: u32, m_reserved: u32, m_opaque: [5119]u64 };

extern fn fw_deflate_init(
    d: *TdeflCompressor,
    pPut_buf_func: ?tdefl_put_buf_func_ptr,
    pPut_buf_user: ?*anyopaque,
    flags: i32,
) callconv(.c) i32;
extern fn fw_deflate_buffer(
    d: *TdeflCompressor,
    pIn_buf: ?*const anyopaque,
    in_buf_size: usize,
    flush: i32,
) callconv(.c) i32;
extern fn fw_deflate_zip_flags(
    level: i32,
    window_bits: i32,
    strategy: i32,
) callconv(.c) u32;
extern fn fw_inflate_step(
    r: *TinflDecompressor,
    pIn_buf_next: [*]const u8,
    pIn_buf_size: *usize,
    pOut_buf_start: [*]u8,
    pOut_buf_next: [*]u8,
    pOut_buf_size: *usize,
    decomp_flags: u32,
) callconv(.c) i32;

comptime {
    if (@sizeOf(TdeflCompressor) > internal.k_cbs_cache_bytes) {
        @compileError("tdefl overlay must fit the semantic cache backing");
    }
    if (@alignOf(std.c.max_align_t) < @alignOf(TdeflCompressor)) {
        @compileError("composition cache alignment must satisfy tdefl");
    }
}

const CbsPackSink = struct {
    scratch: *internal.cb_scratch_t,
    offset: u64 = 0,
    failed: bool = false,
};

const CbsRbkc = struct {
    scratch: *internal.cb_scratch_t,
    inflater: *TinflDecompressor,
    input: [*]u8,
    input_capacity: u32,
    chunk_bytes: u32,
    chunk_count: u32,
    total_bytes: u64,
    payload_offset: u64,
    source_bytes: u64 = 0,
};

pub fn priv_now_ns() u64 {
    var ts: std.c.timespec = std.mem.zeroes(std.c.timespec);
    _ = std.c.clock_gettime(.MONOTONIC, &ts);
    return (@as(u64, @intCast(ts.sec)) * @as(u64, internal.k_cbs_ns_per_s)) +
        @as(u64, @intCast(ts.nsec));
}

pub fn priv_meter_read(
    ctx: ?*anyopaque,
    offset: u64,
    buffer: [*]u8,
    length: u32,
) callconv(.c) err.ra8_err_t {
    const meter: *internal.cbs_meter_t = @ptrCast(@alignCast(ctx orelse return err.k_ra8_err_null_ptr));
    const inner = meter.inner orelse return err.k_ra8_err_null_ptr;
    meter.calls += 1;
    meter.bytes += length;
    return inner(meter.inner_ctx, offset, buffer, length);
}

fn internalMemSetup(
    be: *internal.cbs_backend_t,
    payload_read: ?fw_mem.vsource.ReadFn,
    payload_ctx: ?*anyopaque,
    blob_bytes: u32,
    block_bytes: u32,
    config: *internal.cb_sweep_config_t,
) i32 {
    _ = block_bytes;
    _ = config;
    if (payload_read == null or payload_ctx == null or blob_bytes == 0) {
        return 1;
    }
    be.read = payload_read;
    be.read_ctx = payload_ctx;
    be.backing_bytes = blob_bytes;
    be.src_bytes = null;
    return 0;
}

fn internalBackendTeardown(be: *internal.cbs_backend_t) void {
    be.read = null;
    be.read_ctx = null;
    be.src_bytes = null;
}

fn internalRbkcHeader(output: []u8, block_bytes: u32, total: u64, count: u32) void {
    var position: usize = 0;
    @memcpy(output[position .. position + 4], "RBKC");
    position += 4;
    @memcpy(output[position .. position + @sizeOf(u32)], std.mem.asBytes(&block_bytes));
    position += @sizeOf(u32);
    @memcpy(output[position .. position + @sizeOf(u64)], std.mem.asBytes(&total));
    position += @sizeOf(u64);
    @memcpy(output[position .. position + @sizeOf(u32)], std.mem.asBytes(&count));
    position += @sizeOf(u32);
    const reserved: u32 = 0;
    @memcpy(output[position .. position + @sizeOf(u32)], std.mem.asBytes(&reserved));
}

fn internalPackWrite(data: ?*const anyopaque, length: i32, user: ?*anyopaque) callconv(.c) i32 {
    const sink: *CbsPackSink = @ptrCast(@alignCast(user orelse return MZ_FALSE));
    if (data == null or length < 0 or sink.failed) {
        return MZ_FALSE;
    }
    const write_fn = sink.scratch.write orelse {
        sink.failed = true;
        return MZ_FALSE;
    };
    const status = write_fn(sink.scratch.ctx, sink.offset, @constCast(data), @intCast(length));
    if (status != internal.k_cb_io_ok) {
        sink.failed = true;
        return MZ_FALSE;
    }
    sink.offset += @intCast(length);
    return MZ_TRUE;
}

fn internalRbkcPackChunk(
    compressor: *TdeflCompressor,
    sink: *CbsPackSink,
    payload_read: ?fw_mem.vsource.ReadFn,
    payload_ctx: ?*anyopaque,
    input: [*]u8,
    input_capacity: u32,
    offset: u32,
    length: u32,
) i32 {
    const flags = fw_deflate_zip_flags(
        MZ_BEST_COMPRESSION,
        k_cbs_codec_window_bits,
        MZ_DEFAULT_STRATEGY,
    );
    if (fw_deflate_init(compressor, internalPackWrite, sink, @intCast(flags)) != TDEFL_STATUS_OKAY) {
        return 1;
    }
    if (input_capacity == 0) {
        return 1;
    }
    var complete: u32 = 0;
    const read_fn = payload_read orelse return 1;
    while (complete < length) {
        var span = length - complete;
        if (span > input_capacity) {
            span = input_capacity;
        }
        if (read_fn(payload_ctx, @as(u64, offset) + complete, input, span) != err.k_ra8_ok or
            fw_deflate_buffer(compressor, input, span, TDEFL_NO_FLUSH) < TDEFL_STATUS_OKAY)
        {
            return 1;
        }
        complete += span;
    }
    const status = fw_deflate_buffer(compressor, null, 0, TDEFL_FINISH);
    return if (status == TDEFL_STATUS_DONE and !sink.failed) 0 else 1;
}

fn internalRbkcWritePrologue(
    config: *internal.cb_sweep_config_t,
    block_bytes: u32,
    blob_bytes: u32,
    count: u32,
) bool {
    var header: [k_book_container_header_len]u8 = @splat(0);
    internalRbkcHeader(&header, block_bytes, blob_bytes, count);
    const scratch = config.scratch orelse return false;
    const scratch_write = scratch.write orelse return false;
    if (scratch_write(scratch.ctx, 0, &header, header.len) != internal.k_cb_io_ok) return false;
    var relative: u64 = 0;
    return scratch_write(
        scratch.ctx,
        k_book_container_header_len,
        &relative,
        @sizeOf(u64),
    ) == internal.k_cb_io_ok;
}

fn internalRbkcPack(
    payload_read: ?fw_mem.vsource.ReadFn,
    payload_ctx: ?*anyopaque,
    blob_bytes: u32,
    block_bytes: u32,
    config: *internal.cb_sweep_config_t,
    input: [*]u8,
    input_capacity: u32,
    output_length: *u64,
) i32 {
    const backing = config.cache_backing orelse return 1;
    const scratch = config.scratch orelse return 1;
    if (block_bytes == 0 or input_capacity == 0) return 1;
    if (@sizeOf(TdeflCompressor) > config.cache_capacity or
        (@intFromPtr(backing) % @alignOf(TdeflCompressor)) != 0)
    {
        config.workspace_required = @sizeOf(TdeflCompressor);
        return 1;
    }
    const count: u32 = if (blob_bytes == 0) 0 else ((blob_bytes - 1) / block_bytes) + 1;
    const table_bytes = (@as(u64, count) + 1) * k_book_container_entry_len;
    const payload_offset = @as(u64, k_book_container_header_len) + table_bytes;
    if (!internalRbkcWritePrologue(config, block_bytes, blob_bytes, count)) return 1;
    const scratch_write = scratch.write orelse return 1;
    var relative: u64 = 0;
    const compressor: *TdeflCompressor = @ptrCast(@alignCast(backing));
    var sink: CbsPackSink = .{ .scratch = scratch, .offset = payload_offset };
    var chunk: u32 = 0;
    while (chunk < count) : (chunk += 1) {
        const offset = chunk * block_bytes;
        var length = blob_bytes - offset;
        if (length > block_bytes) {
            length = block_bytes;
        }
        if (internalRbkcPackChunk(
            compressor,
            &sink,
            payload_read,
            payload_ctx,
            input,
            input_capacity,
            offset,
            length,
        ) != 0) {
            return 1;
        }
        relative = sink.offset - payload_offset;
        const table_offset = @as(u64, k_book_container_header_len) +
            ((@as(u64, chunk) + 1) * k_book_container_entry_len);
        if (scratch_write(scratch.ctx, table_offset, &relative, @sizeOf(u64)) != internal.k_cb_io_ok) {
            return 1;
        }
    }
    output_length.* = sink.offset;
    scratch.size = sink.offset;
    @memset(backing[0..config.cache_capacity], 0);
    return 0;
}

fn internalRbkcOffsets(rb: *CbsRbkc, chunk: u32, begin: *u64, end: *u64) err.ra8_err_t {
    const table_offset = @as(u64, k_book_container_header_len) +
        (@as(u64, chunk) * k_book_container_entry_len);
    const scratch_read = rb.scratch.read orelse return err.k_ra8_err_null_ptr;
    if (scratch_read(rb.scratch.ctx, table_offset, begin, @sizeOf(u64)) != internal.k_cb_io_ok or
        scratch_read(
            rb.scratch.ctx,
            table_offset + k_book_container_entry_len,
            end,
            @sizeOf(u64),
        ) != internal.k_cb_io_ok or
        end.* < begin.* or
        end.* > rb.scratch.size or
        rb.payload_offset > rb.scratch.size - end.*)
    {
        return err.k_ra8_err_invalid_size;
    }
    return err.k_ra8_ok;
}

fn internalRbkcInflate(
    rb: *CbsRbkc,
    begin: u64,
    end: u64,
    output: [*]u8,
    output_length: u32,
) err.ra8_err_t {
    rb.inflater.m_state = 0;
    var source = begin;
    var produced: u32 = 0;
    var status: i32 = TINFL_STATUS_NEEDS_MORE_INPUT;
    if (rb.input_capacity == 0) {
        return err.k_ra8_err_invalid_size;
    }
    const scratch_read = rb.scratch.read orelse return err.k_ra8_err_null_ptr;
    while (status != TINFL_STATUS_DONE) {
        const rem_in = end - source;
        const input_length: u32 = if (rem_in > rb.input_capacity) rb.input_capacity else @intCast(rem_in);
        if (input_length == 0 or
            scratch_read(rb.scratch.ctx, rb.payload_offset + source, rb.input, input_length) != internal.k_cb_io_ok)
        {
            return err.k_ra8_err_invalid_size;
        }
        rb.source_bytes += input_length;
        var consumed: usize = input_length;
        var available: usize = output_length - produced;
        const more_flag: u32 = if ((source + input_length) < end) TINFL_FLAG_HAS_MORE_INPUT else 0;
        const flags: u32 = TINFL_FLAG_PARSE_ZLIB_HEADER |
            TINFL_FLAG_USING_NON_WRAPPING_OUTPUT_BUF |
            more_flag;
        status = fw_inflate_step(
            rb.inflater,
            rb.input,
            &consumed,
            output,
            output + produced,
            &available,
            flags,
        );
        if (consumed > end - source or available > output_length - produced) {
            return err.k_ra8_err_invalid_size;
        }
        source += consumed;
        produced += @intCast(available);
        if (status < TINFL_STATUS_DONE or consumed == 0) {
            return err.k_ra8_err_invalid_size;
        }
    }
    return if (source == end and produced == output_length) err.k_ra8_ok else err.k_ra8_err_invalid_size;
}

fn internalRbkcRead(
    ctx: ?*anyopaque,
    offset: u64,
    buffer: [*]u8,
    length: u32,
) callconv(.c) err.ra8_err_t {
    const reader: *CbsRbkc = @ptrCast(@alignCast(ctx orelse return err.k_ra8_err_null_ptr));
    if (reader.chunk_bytes == 0) {
        return err.k_ra8_err_invalid_size;
    }
    if (offset >= reader.total_bytes or (offset % reader.chunk_bytes) != 0) {
        return err.k_ra8_err_out_of_range;
    }
    const chunk: u32 = @intCast(offset / reader.chunk_bytes);
    var expected: u32 = @intCast(reader.total_bytes - offset);
    if (expected > reader.chunk_bytes) {
        expected = reader.chunk_bytes;
    }
    if (chunk >= reader.chunk_count or length != expected) {
        return err.k_ra8_err_invalid_size;
    }
    var begin: u64 = 0;
    var end: u64 = 0;
    const status = internalRbkcOffsets(reader, chunk, &begin, &end);
    return if (status == err.k_ra8_ok) internalRbkcInflate(reader, begin, end, buffer, length) else status;
}

fn internalSetupTake(config: *internal.cb_sweep_config_t, bytes: usize) ?[*]u8 {
    const ws = config.workspace orelse return null;
    const alignment: usize = @alignOf(std.c.max_align_t);
    if (bytes > std.math.maxInt(usize) - (alignment - 1)) {
        return null;
    }
    const span = (bytes + alignment - 1) & ~(alignment - 1);
    if (config.workspace_used > config.workspace_capacity or
        span > (config.workspace_capacity - config.workspace_used))
    {
        config.workspace_required = config.workspace_used +| span;
        return null;
    }
    const result = ws + config.workspace_used;
    config.workspace_used += span;
    config.workspace_required = config.workspace_used;
    return result;
}

fn internalRbkcSetup(
    be: *internal.cbs_backend_t,
    payload_read: ?fw_mem.vsource.ReadFn,
    payload_ctx: ?*anyopaque,
    blob_bytes: u32,
    block_bytes: u32,
    cfg: *internal.cb_sweep_config_t,
) i32 {
    const scratch = cfg.scratch orelse return 1;
    if (payload_read == null or block_bytes == 0) {
        return 1;
    }
    var input = internalSetupTake(cfg, k_cbs_codec_input_bytes) orelse return 1;
    var file_length: u64 = 0;
    if (internalRbkcPack(
        payload_read,
        payload_ctx,
        blob_bytes,
        block_bytes,
        cfg,
        input,
        k_cbs_codec_input_bytes,
        &file_length,
    ) != 0) {
        return 1;
    }
    cfg.workspace_used = cfg.workspace_floor;
    const rb_mem = internalSetupTake(cfg, @sizeOf(CbsRbkc)) orelse return 1;
    const inf_mem = internalSetupTake(cfg, @sizeOf(TinflDecompressor)) orelse return 1;
    input = internalSetupTake(cfg, k_cbs_codec_input_bytes) orelse return 1;

    const rb: *CbsRbkc = @ptrCast(@alignCast(rb_mem));
    const inflater: *TinflDecompressor = @ptrCast(@alignCast(inf_mem));
    const count: u32 = if (blob_bytes == 0) 0 else ((blob_bytes - 1) / block_bytes) + 1;
    rb.* = .{
        .scratch = scratch,
        .inflater = inflater,
        .input = input,
        .input_capacity = k_cbs_codec_input_bytes,
        .chunk_bytes = block_bytes,
        .chunk_count = count,
        .total_bytes = blob_bytes,
        .payload_offset = @as(u64, k_book_container_header_len) +
            ((@as(u64, count) + 1) * k_book_container_entry_len),
        .source_bytes = 0,
    };
    be.read = internalRbkcRead;
    be.read_ctx = rb;
    be.backing_bytes = file_length;
    be.src_bytes = &rb.source_bytes;
    return 0;
}

var s_cbs_backends = [_]internal.cbs_backend_t{
    .{
        .name = "mem",
        .setup = internalMemSetup,
        .teardown = internalBackendTeardown,
        .read = null,
        .read_ctx = null,
        .backing_bytes = 0,
        .src_bytes = null,
    },
    .{
        .name = "rbkc-z9",
        .setup = internalRbkcSetup,
        .teardown = internalBackendTeardown,
        .read = null,
        .read_ctx = null,
        .backing_bytes = 0,
        .src_bytes = null,
    },
};

pub fn priv_backends(out_count: ?*u32) [*]internal.cbs_backend_t {
    if (out_count) |c| {
        c.* = s_cbs_backends.len;
    }
    return &s_cbs_backends;
}
