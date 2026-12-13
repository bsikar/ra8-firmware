//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Streamed pseudo-memory and RBKC-z9 block-sweep backends.

const std = @import("std");
const c = @import("c");

const k_cbs_codec_input_bytes: u32 = 4096;
const k_cbs_codec_window_bits: c_int = 15;

// Vendored miniz surface (apps/shared_libs/third_party/miniz/miniz.h).
const MZ_FALSE: c_int = 0;
const MZ_TRUE: c_int = 1;
const MZ_DEFAULT_STRATEGY: c_int = 0;
const MZ_BEST_COMPRESSION: c_int = 9;

const TDEFL_NO_FLUSH: c_int = 0;
const TDEFL_FINISH: c_int = 4;
const TDEFL_STATUS_OKAY: c_int = 0;
const TDEFL_STATUS_DONE: c_int = 1;
const TDEFL_MAX_HUFF_TABLES = 3;
const TDEFL_MAX_HUFF_SYMBOLS = 288;
const TDEFL_LZ_DICT_SIZE = 32768;
const TDEFL_MAX_MATCH_LEN = 258;
const TDEFL_LZ_CODE_BUF_SIZE = 64 * 1024;
const TDEFL_OUT_BUF_SIZE = (TDEFL_LZ_CODE_BUF_SIZE * 13) / 10;
const TDEFL_LZ_HASH_BITS = 15;
const TDEFL_LZ_HASH_SIZE = 1 << TDEFL_LZ_HASH_BITS;

const tdefl_put_buf_func_ptr =
    *const fn (buf: ?*const anyopaque, len: c_int, user: ?*anyopaque) callconv(.c) c_int;

const TdeflCompressor = extern struct {
    m_pPut_buf_func: ?tdefl_put_buf_func_ptr,
    m_pPut_buf_user: ?*anyopaque,
    m_flags: c_uint,
    m_max_probes: [2]c_uint,
    m_greedy_parsing: c_int,
    m_adler32: c_uint,
    m_lookahead_pos: c_uint,
    m_lookahead_size: c_uint,
    m_dict_size: c_uint,
    m_pLZ_code_buf: ?[*]u8,
    m_pLZ_flags: ?[*]u8,
    m_pOutput_buf: ?[*]u8,
    m_pOutput_buf_end: ?[*]u8,
    m_num_flags_left: c_uint,
    m_total_lz_bytes: c_uint,
    m_lz_code_buf_dict_pos: c_uint,
    m_bits_in: c_uint,
    m_bit_buffer: c_uint,
    m_saved_match_dist: c_uint,
    m_saved_match_len: c_uint,
    m_saved_lit: c_uint,
    m_output_flush_ofs: c_uint,
    m_output_flush_remaining: c_uint,
    m_finished: c_uint,
    m_block_index: c_uint,
    m_wants_to_finish: c_uint,
    m_prev_return_status: c_int,
    m_pIn_buf: ?*const anyopaque,
    m_pOut_buf: ?*anyopaque,
    m_pIn_buf_size: ?*usize,
    m_pOut_buf_size: ?*usize,
    m_flush: c_int,
    m_pSrc: ?[*]const u8,
    m_src_buf_left: usize,
    m_out_buf_ofs: usize,
    m_dict: [TDEFL_LZ_DICT_SIZE + TDEFL_MAX_MATCH_LEN - 1]u8,
    m_huff_count: [TDEFL_MAX_HUFF_TABLES][TDEFL_MAX_HUFF_SYMBOLS]u16,
    m_huff_codes: [TDEFL_MAX_HUFF_TABLES][TDEFL_MAX_HUFF_SYMBOLS]u16,
    m_huff_code_sizes: [TDEFL_MAX_HUFF_TABLES][TDEFL_MAX_HUFF_SYMBOLS]u8,
    m_lz_code_buf: [TDEFL_LZ_CODE_BUF_SIZE]u8,
    m_next: [TDEFL_LZ_DICT_SIZE]u16,
    m_hash: [TDEFL_LZ_HASH_SIZE]u16,
    m_output_buf: [TDEFL_OUT_BUF_SIZE]u8,
};

const TINFL_FLAG_PARSE_ZLIB_HEADER: u32 = 1;
const TINFL_FLAG_HAS_MORE_INPUT: u32 = 2;
const TINFL_FLAG_USING_NON_WRAPPING_OUTPUT_BUF: u32 = 4;
const TINFL_STATUS_DONE: c_int = 0;
const TINFL_STATUS_NEEDS_MORE_INPUT: c_int = 1;
const TINFL_MAX_HUFF_TABLES = 3;
const TINFL_MAX_HUFF_SYMBOLS_0 = 288;
const TINFL_MAX_HUFF_SYMBOLS_1 = 32;
const TINFL_MAX_HUFF_SYMBOLS_2 = 19;
const TINFL_FAST_LOOKUP_BITS = 10;
const TINFL_FAST_LOOKUP_SIZE = 1 << TINFL_FAST_LOOKUP_BITS;

const tinfl_bit_buf_t = if (@sizeOf(usize) == 8) u64 else u32;

const TinflDecompressor = extern struct {
    m_state: u32,
    m_num_bits: u32,
    m_zhdr0: u32,
    m_zhdr1: u32,
    m_z_adler32: u32,
    m_final: u32,
    m_type: u32,
    m_check_adler32: u32,
    m_dist: u32,
    m_counter: u32,
    m_num_extra: u32,
    m_table_sizes: [TINFL_MAX_HUFF_TABLES]u32,
    m_bit_buf: tinfl_bit_buf_t,
    m_dist_from_out_buf_start: usize,
    m_look_up: [TINFL_MAX_HUFF_TABLES][TINFL_FAST_LOOKUP_SIZE]i16,
    m_tree_0: [TINFL_MAX_HUFF_SYMBOLS_0 * 2]i16,
    m_tree_1: [TINFL_MAX_HUFF_SYMBOLS_1 * 2]i16,
    m_tree_2: [TINFL_MAX_HUFF_SYMBOLS_2 * 2]i16,
    m_code_size_0: [TINFL_MAX_HUFF_SYMBOLS_0]u8,
    m_code_size_1: [TINFL_MAX_HUFF_SYMBOLS_1]u8,
    m_code_size_2: [TINFL_MAX_HUFF_SYMBOLS_2]u8,
    m_raw_header: [4]u8,
    m_len_codes: [TINFL_MAX_HUFF_SYMBOLS_0 + TINFL_MAX_HUFF_SYMBOLS_1 + 137]u8,
};

extern fn tdefl_init(
    d: *TdeflCompressor,
    pPut_buf_func: ?tdefl_put_buf_func_ptr,
    pPut_buf_user: ?*anyopaque,
    flags: c_int,
) c_int;
extern fn tdefl_compress_buffer(
    d: *TdeflCompressor,
    pIn_buf: ?*const anyopaque,
    in_buf_size: usize,
    flush: c_int,
) c_int;
extern fn tdefl_create_comp_flags_from_zip_params(
    level: c_int,
    window_bits: c_int,
    strategy: c_int,
) c_uint;
extern fn tinfl_decompress(
    r: *TinflDecompressor,
    pIn_buf_next: [*]const u8,
    pIn_buf_size: *usize,
    pOut_buf_start: [*]u8,
    pOut_buf_next: [*]u8,
    pOut_buf_size: *usize,
    decomp_flags: u32,
) c_int;

comptime {
    if (@sizeOf(TdeflCompressor) > c.k_cbs_cache_bytes) {
        @compileError("tdefl overlay must fit the semantic cache backing");
    }
    if (@alignOf(c.max_align_t) < @alignOf(TdeflCompressor)) {
        @compileError("composition cache alignment must satisfy tdefl");
    }
}

const CbsPackSink = struct {
    scratch: *c.cb_scratch_t,
    offset: u64 = 0,
    failed: bool = false,
};

const CbsRbkc = struct {
    scratch: *c.cb_scratch_t,
    inflater: *TinflDecompressor,
    input: [*]u8,
    input_capacity: u32,
    chunk_bytes: u32,
    chunk_count: u32,
    total_bytes: u64,
    payload_offset: u64,
    source_bytes: u64 = 0,
};

export fn priv_now_ns() callconv(.c) u64 {
    var ts: c.struct_timespec = std.mem.zeroes(c.struct_timespec);
    _ = c.clock_gettime(c.CLOCK_MONOTONIC, &ts);
    return (@as(u64, @intCast(ts.tv_sec)) * @as(u64, c.k_cbs_ns_per_s)) +
        @as(u64, @intCast(ts.tv_nsec));
}

export fn priv_meter_read(
    ctx: ?*anyopaque,
    offset: u64,
    buffer: [*c]u8,
    length: u32,
) callconv(.c) c.ra8_err_t {
    const meter: ?*c.cbs_meter_t = @ptrCast(@alignCast(ctx));
    if (meter == null or meter.?.inner == null) {
        return c.k_ra8_err_null_ptr;
    }
    meter.?.calls += 1;
    meter.?.bytes += length;
    return meter.?.inner.?(meter.?.inner_ctx, offset, buffer, length);
}

fn internalMemSetup(
    be: [*c]c.cbs_backend_t,
    payload_read: c.ra8_vsource_read_fn,
    payload_ctx: ?*anyopaque,
    blob_bytes: u32,
    block_bytes: u32,
    config: [*c]c.cb_sweep_config_t,
) callconv(.c) c_int {
    _ = block_bytes;
    _ = config;
    if (be == null or payload_read == null or payload_ctx == null or blob_bytes == 0) {
        return 1;
    }
    be.*.read = payload_read;
    be.*.read_ctx = payload_ctx;
    be.*.backing_bytes = blob_bytes;
    be.*.src_bytes = null;
    return 0;
}

fn internalBackendTeardown(be: [*c]c.cbs_backend_t) callconv(.c) void {
    if (be != null) {
        be.*.read = null;
        be.*.read_ctx = null;
        be.*.src_bytes = null;
    }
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

fn internalPackWrite(data: ?*const anyopaque, length: c_int, user: ?*anyopaque) callconv(.c) c_int {
    const sink: ?*CbsPackSink = @ptrCast(@alignCast(user));
    if (sink == null or data == null or length < 0 or sink.?.failed) {
        return MZ_FALSE;
    }
    const write_fn = sink.?.scratch.write.?;
    const status = write_fn(sink.?.scratch.ctx, sink.?.offset, @constCast(data), @intCast(length));
    if (status != c.k_cb_io_ok) {
        sink.?.failed = true;
        return MZ_FALSE;
    }
    sink.?.offset += @intCast(length);
    return MZ_TRUE;
}

fn internalRbkcPackChunk(
    compressor: *TdeflCompressor,
    sink: *CbsPackSink,
    payload_read: c.ra8_vsource_read_fn,
    payload_ctx: ?*anyopaque,
    input: [*]u8,
    input_capacity: u32,
    offset: u32,
    length: u32,
) c_int {
    const flags = tdefl_create_comp_flags_from_zip_params(
        MZ_BEST_COMPRESSION,
        k_cbs_codec_window_bits,
        MZ_DEFAULT_STRATEGY,
    );
    if (tdefl_init(compressor, internalPackWrite, sink, @intCast(flags)) != TDEFL_STATUS_OKAY) {
        return 1;
    }
    var complete: u32 = 0;
    const read_fn = payload_read.?;
    while (complete < length) {
        var span = length - complete;
        if (span > input_capacity) {
            span = input_capacity;
        }
        if (read_fn(payload_ctx, @as(u64, offset) + complete, input, span) != c.k_ra8_ok or
            tdefl_compress_buffer(compressor, input, span, TDEFL_NO_FLUSH) < TDEFL_STATUS_OKAY)
        {
            return 1;
        }
        complete += span;
    }
    const status = tdefl_compress_buffer(compressor, null, 0, TDEFL_FINISH);
    return if (status == TDEFL_STATUS_DONE and !sink.failed) 0 else 1;
}

fn internalRbkcPack(
    payload_read: c.ra8_vsource_read_fn,
    payload_ctx: ?*anyopaque,
    blob_bytes: u32,
    block_bytes: u32,
    config: *c.cb_sweep_config_t,
    input: [*]u8,
    input_capacity: u32,
    output_length: *u64,
) c_int {
    if (@sizeOf(TdeflCompressor) > config.cache_capacity or
        (@intFromPtr(config.cache_backing) % @alignOf(TdeflCompressor)) != 0)
    {
        config.workspace_required = @sizeOf(TdeflCompressor);
        return 1;
    }
    const count = (blob_bytes + block_bytes - 1) / block_bytes;
    const table_bytes = (@as(u64, count) + 1) * c.k_book_container_entry_len;
    const payload_offset = @as(u64, c.k_book_container_header_len) + table_bytes;
    var header: [c.k_book_container_header_len]u8 = @splat(0);
    internalRbkcHeader(&header, block_bytes, blob_bytes, count);
    const scratch_write = config.scratch.*.write.?;
    if (scratch_write(config.scratch.*.ctx, 0, &header, header.len) != c.k_cb_io_ok) {
        return 1;
    }
    var relative: u64 = 0;
    if (scratch_write(
        config.scratch.*.ctx,
        c.k_book_container_header_len,
        &relative,
        @sizeOf(u64),
    ) != c.k_cb_io_ok) {
        return 1;
    }
    const compressor: *TdeflCompressor = @ptrCast(@alignCast(config.cache_backing));
    var sink: CbsPackSink = .{ .scratch = @ptrCast(config.scratch), .offset = payload_offset };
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
        const table_offset = @as(u64, c.k_book_container_header_len) +
            ((@as(u64, chunk) + 1) * c.k_book_container_entry_len);
        if (scratch_write(config.scratch.*.ctx, table_offset, &relative, @sizeOf(u64)) != c.k_cb_io_ok) {
            return 1;
        }
    }
    output_length.* = sink.offset;
    config.scratch.*.size = sink.offset;
    @memset(config.cache_backing[0..config.cache_capacity], 0);
    return 0;
}

fn internalRbkcOffsets(rb: *CbsRbkc, chunk: u32, begin: *u64, end: *u64) c.ra8_err_t {
    const table_offset = @as(u64, c.k_book_container_header_len) +
        (@as(u64, chunk) * c.k_book_container_entry_len);
    const scratch_read = rb.scratch.read.?;
    if (scratch_read(rb.scratch.ctx, table_offset, begin, @sizeOf(u64)) != c.k_cb_io_ok or
        scratch_read(
            rb.scratch.ctx,
            table_offset + c.k_book_container_entry_len,
            end,
            @sizeOf(u64),
        ) != c.k_cb_io_ok or
        end.* < begin.* or
        (rb.payload_offset + end.*) > rb.scratch.size)
    {
        return c.k_ra8_err_invalid_size;
    }
    return c.k_ra8_ok;
}

fn internalRbkcInflate(
    rb: *CbsRbkc,
    begin: u64,
    end: u64,
    output: [*]u8,
    output_length: u32,
) c.ra8_err_t {
    rb.inflater.m_state = 0;
    var source = begin;
    var produced: u32 = 0;
    var status: c_int = TINFL_STATUS_NEEDS_MORE_INPUT;
    const scratch_read = rb.scratch.read.?;
    while (status != TINFL_STATUS_DONE) {
        var input_length: u32 = @intCast(end - source);
        if (input_length > rb.input_capacity) {
            input_length = rb.input_capacity;
        }
        if (input_length == 0 or
            scratch_read(rb.scratch.ctx, rb.payload_offset + source, rb.input, input_length) != c.k_cb_io_ok)
        {
            return c.k_ra8_err_invalid_size;
        }
        rb.source_bytes += input_length;
        var consumed: usize = input_length;
        var available: usize = output_length - produced;
        const more_flag: u32 = if ((source + input_length) < end) TINFL_FLAG_HAS_MORE_INPUT else 0;
        const flags: u32 = TINFL_FLAG_PARSE_ZLIB_HEADER |
            TINFL_FLAG_USING_NON_WRAPPING_OUTPUT_BUF |
            more_flag;
        status = tinfl_decompress(
            rb.inflater,
            rb.input,
            &consumed,
            output,
            output + produced,
            &available,
            flags,
        );
        source += consumed;
        produced += @intCast(available);
        if (status < TINFL_STATUS_DONE or consumed == 0) {
            return c.k_ra8_err_invalid_size;
        }
    }
    return if (source == end and produced == output_length) c.k_ra8_ok else c.k_ra8_err_invalid_size;
}

fn internalRbkcRead(
    ctx: ?*anyopaque,
    offset: u64,
    buffer: [*c]u8,
    length: u32,
) callconv(.c) c.ra8_err_t {
    const rb: ?*CbsRbkc = @ptrCast(@alignCast(ctx));
    if (rb == null or buffer == null) {
        return c.k_ra8_err_null_ptr;
    }
    const reader = rb.?;
    if (offset >= reader.total_bytes or (offset % reader.chunk_bytes) != 0) {
        return c.k_ra8_err_out_of_range;
    }
    const chunk: u32 = @intCast(offset / reader.chunk_bytes);
    var expected: u32 = @intCast(reader.total_bytes - offset);
    if (expected > reader.chunk_bytes) {
        expected = reader.chunk_bytes;
    }
    if (chunk >= reader.chunk_count or length != expected) {
        return c.k_ra8_err_invalid_size;
    }
    var begin: u64 = 0;
    var end: u64 = 0;
    const status = internalRbkcOffsets(reader, chunk, &begin, &end);
    return if (status == c.k_ra8_ok) internalRbkcInflate(reader, begin, end, buffer, length) else status;
}

fn internalSetupTake(config: *c.cb_sweep_config_t, bytes: usize) ?[*]u8 {
    const alignment: usize = @alignOf(c.max_align_t);
    const span = (bytes + alignment - 1) & ~(alignment - 1);
    if (config.workspace_used > config.workspace_capacity or
        span > (config.workspace_capacity - config.workspace_used))
    {
        config.workspace_required = config.workspace_used + span;
        return null;
    }
    const result = config.workspace + config.workspace_used;
    config.workspace_used += span;
    config.workspace_required = config.workspace_used;
    return result;
}

fn internalRbkcSetup(
    be: [*c]c.cbs_backend_t,
    payload_read: c.ra8_vsource_read_fn,
    payload_ctx: ?*anyopaque,
    blob_bytes: u32,
    block_bytes: u32,
    config: [*c]c.cb_sweep_config_t,
) callconv(.c) c_int {
    if (be == null or payload_read == null or config == null or config.*.scratch == null or block_bytes == 0) {
        return 1;
    }
    const cfg: *c.cb_sweep_config_t = @ptrCast(config);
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
    const count = (blob_bytes + block_bytes - 1) / block_bytes;
    rb.* = .{
        .scratch = @ptrCast(cfg.scratch),
        .inflater = inflater,
        .input = input,
        .input_capacity = k_cbs_codec_input_bytes,
        .chunk_bytes = block_bytes,
        .chunk_count = count,
        .total_bytes = blob_bytes,
        .payload_offset = @as(u64, c.k_book_container_header_len) +
            ((@as(u64, count) + 1) * c.k_book_container_entry_len),
        .source_bytes = 0,
    };
    be.*.read = internalRbkcRead;
    be.*.read_ctx = rb;
    be.*.backing_bytes = file_length;
    be.*.src_bytes = &rb.source_bytes;
    return 0;
}

var s_cbs_backends = [_]c.cbs_backend_t{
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

export fn priv_backends(out_count: [*c]u32) callconv(.c) [*c]c.cbs_backend_t {
    if (out_count != null) {
        out_count.* = s_cbs_backends.len;
    }
    return &s_cbs_backends;
}
