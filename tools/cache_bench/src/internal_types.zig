//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zig-native internal types and C-ABI prototypes replacing `inc/*.h`.

const std = @import("std");
const fw_core = @import("fw_core");
const fw_mem = @import("fw_mem");

// ---- cache_bench_io.h -------------------------------------------------------
pub const k_cb_io_ok: u8 = 0;
pub const k_cb_io_fault: u8 = 1;
pub const k_cb_io_capacity: u8 = 2;
pub const k_cb_io_mutated: u8 = 3;
pub const cb_io_status_t = u8;

pub const cb_source_read_fn = ?*const fn (?*anyopaque, u64, [*c]u8, usize, [*c]usize) callconv(.c) cb_io_status_t;
pub const cb_source_t = extern struct {
    read: cb_source_read_fn,
    ctx: ?*anyopaque,
    size: u64,
};

pub const cb_sink_write_fn = ?*const fn (?*anyopaque, [*c]const u8, usize, [*c]usize) callconv(.c) cb_io_status_t;
pub const cb_sink_t = extern struct {
    write: cb_sink_write_fn,
    ctx: ?*anyopaque,
};

pub const cb_scratch_io_fn = ?*const fn (?*anyopaque, u64, ?*anyopaque, usize) callconv(.c) cb_io_status_t;
pub const cb_scratch_t = extern struct {
    read: cb_scratch_io_fn,
    write: cb_scratch_io_fn,
    ctx: ?*anyopaque,
    size: u64,
};

pub extern fn cb_sink_write_all(sink: [*c]cb_sink_t, data: ?*const anyopaque, length: usize) callconv(.c) cb_io_status_t;
pub fn sinkFormat(sink: [*c]cb_sink_t, comptime fmt: []const u8, args: anytype) cb_io_status_t {
    if (sink == null) return k_cb_io_fault;
    var buffer: [512]u8 = undefined;
    const written = std.fmt.bufPrint(&buffer, fmt, args) catch return k_cb_io_capacity;
    return cb_sink_write_all(sink, written.ptr, written.len);
}

// ---- cache_bench.h ----------------------------------------------------------
pub const cb_key_t = extern struct {
    object_id: u32,
    page: u32,
};

pub const cb_frame_t = extern struct {
    key: cb_key_t,
    live: bool,
    meta: [16]u8,
};

pub const cb_cache_t = extern struct {
    frames: [*c]cb_frame_t,
    capacity: u32,
    policy_data: ?*anyopaque,
    policy_workspace: ?*anyopaque,
    policy_workspace_bytes: usize,
};

pub const cb_workspace_t = extern struct {
    data: [*c]u8,
    capacity: usize,
    required: usize,
    high_water: usize,
};

pub const cache_policy_t = extern struct {
    name: [*c]const u8,
    meta_bytes: usize,
    state_base_bytes: usize,
    state_frame_bytes: usize,
    init: ?*const fn ([*c]cb_cache_t) callconv(.c) c_int,
    deinit: ?*const fn ([*c]cb_cache_t) callconv(.c) void,
    on_access: ?*const fn ([*c]cb_cache_t, u32) callconv(.c) void,
    on_insert: ?*const fn ([*c]cb_cache_t, u32) callconv(.c) void,
    pick_victim: ?*const fn ([*c]cb_cache_t, [*c]u32) callconv(.c) u32,
};

pub const cb_result_t = extern struct {
    accesses: u64,
    hits: u64,
    evictions: u64,
    worst_scan: u32,
    total_scan: u64,
};

pub extern fn cb_replay(
    pol: [*c]const cache_policy_t,
    trace: [*c]const cb_trace_t,
    capacity: u32,
    workspace: [*c]cb_workspace_t,
    out: [*c]cb_result_t,
) callconv(.c) c_int;
pub extern fn cb_replay_workspace_required(pol: [*c]const cache_policy_t, capacity: u32) callconv(.c) usize;

pub extern const g_cb_policy_slru: cache_policy_t;
pub extern const g_cb_policy_srrip: cache_policy_t;
pub extern const g_cb_policies: [6][*c]const cache_policy_t;
pub extern const g_cb_policy_count: u32;

// ---- cache_bench_host.h -----------------------------------------------------
pub const k_cb_host_path_capacity: u16 = 4096;

pub const cb_host_source_t = extern struct {
    fd: c_int,
    size: u64,
};

pub const cb_host_output_t = extern struct {
    fd: c_int,
    dir_fd: c_int,
    transactional: bool,
    destination: [k_cb_host_path_capacity]u8,
    temporary: [k_cb_host_path_capacity]u8,
};

pub const cb_host_scratch_t = extern struct {
    fd: c_int,
};

pub extern fn cb_host_standard_sinks(output: [*c]cb_sink_t, err_sink: [*c]cb_sink_t) callconv(.c) void;
pub extern fn cb_host_source_open(path: [*c]const u8, binding: [*c]cb_host_source_t, source: [*c]cb_source_t) callconv(.c) cb_io_status_t;
pub extern fn cb_host_source_close(binding: [*c]cb_host_source_t) callconv(.c) cb_io_status_t;
pub extern fn cb_host_output_open(path: [*c]const u8, binding: [*c]cb_host_output_t, sink: [*c]cb_sink_t) callconv(.c) cb_io_status_t;
pub extern fn cb_host_output_commit(binding: [*c]cb_host_output_t) callconv(.c) cb_io_status_t;
pub extern fn cb_host_output_abort(binding: [*c]cb_host_output_t) callconv(.c) void;
pub extern fn cb_host_scratch_open(binding: [*c]cb_host_scratch_t, scratch: [*c]cb_scratch_t) callconv(.c) cb_io_status_t;
pub extern fn cb_host_scratch_close(binding: [*c]cb_host_scratch_t) callconv(.c) cb_io_status_t;

// ---- trace.h ----------------------------------------------------------------
pub const k_cb_synthetic_trace_count: u16 = 8;
pub const k_cb_trace_name_capacity: u16 = 64;
pub const k_cb_trace_line_capacity: u16 = 128;
pub const k_cb_trace_read_capacity: u16 = 256;

pub const cb_trace_kind_t = u8;
pub const k_cb_trace_seq: u8 = 0;
pub const k_cb_trace_random: u8 = 1;
pub const k_cb_trace_reread: u8 = 2;
pub const k_cb_trace_jumps: u8 = 3;
pub const k_cb_trace_scroll: u8 = 4;
pub const k_cb_trace_scan: u8 = 5;
pub const k_cb_trace_huge: u8 = 6;
pub const k_cb_trace_mixed: u8 = 7;
pub const k_cb_trace_captured: u8 = 8;

pub const cb_trace_t = extern struct {
    name: [*c]const u8,
    n: u64,
    footprint: u32,
    kind: cb_trace_kind_t,
    source: cb_source_t,
    fingerprint: u64,
    name_storage: [k_cb_trace_name_capacity]u8,
};

pub const cb_trace_cursor_t = extern struct {
    trace: [*c]const cb_trace_t,
    index: u64,
    rng: u64,
    fingerprint: u64,
    source_offset: u64,
    page: u32,
    hot: u32,
    read_at: usize,
    read_count: usize,
    read_buffer: [k_cb_trace_read_capacity]u8,
    line: [k_cb_trace_line_capacity]u8,
};

pub extern fn cb_traces_synthetic(out: [*c]cb_trace_t) callconv(.c) void;
pub extern fn cb_trace_bind(source: [*c]const cb_source_t, name: [*c]const u8, name_length: usize, out: [*c]cb_trace_t) callconv(.c) cb_io_status_t;
pub extern fn cb_trace_cursor_open(trace: [*c]const cb_trace_t, cursor: [*c]cb_trace_cursor_t) callconv(.c) cb_io_status_t;
pub extern fn cb_trace_cursor_next(cursor: [*c]cb_trace_cursor_t, key: [*c]cb_key_t, done: [*c]bool) callconv(.c) cb_io_status_t;
pub extern fn cb_trace_cursor_finish(cursor: [*c]const cb_trace_cursor_t) callconv(.c) cb_io_status_t;

// ---- sweep_block.h & sweep_block_internal.h ---------------------------------
pub const cb_sweep_config_t = extern struct {
    cache_backing: [*c]u8,
    cache_capacity: usize,
    cache_required: usize,
    workspace: [*c]u8,
    workspace_capacity: usize,
    workspace_required: usize,
    workspace_floor: usize,
    workspace_used: usize,
    scratch: [*c]cb_scratch_t,
    output: [*c]cb_sink_t,
    @"error": [*c]cb_sink_t,
};

pub extern fn cb_sweep_block(config: [*c]cb_sweep_config_t) callconv(.c) c_int;

pub const k_cbs_blob_bytes: u32 = 8388608;
pub const k_cbs_cache_bytes: u32 = 1048576;
pub const k_cbs_req_bytes: u32 = 256;
pub const k_cbs_seq_passes: u32 = 4;
pub const k_cbs_hot_reads: u32 = 1048576;
pub const k_cbs_bucket_min: u32 = 16;
pub const k_cbs_default_chunk: u32 = 65536;
pub const k_cbs_knee_pct: u32 = 90;
pub const k_cbs_words_per_dot: u32 = 11;
pub const k_cbs_kib: u32 = 1024;
pub const k_cbs_ns_per_us: u32 = 1000;
pub const k_cbs_ns_per_s: u32 = 1000000000;
pub const k_cbs_max_rows: u32 = 24;

pub const cbs_backend_t = extern struct {
    name: [*c]const u8,
    setup: ?*const fn ([*c]cbs_backend_t, ?fw_mem.vsource.ReadFn, ?*anyopaque, u32, u32, [*c]cb_sweep_config_t) callconv(.c) c_int,
    teardown: ?*const fn ([*c]cbs_backend_t) callconv(.c) void,
    read: ?fw_mem.vsource.ReadFn,
    read_ctx: ?*anyopaque,
    backing_bytes: u64,
    src_bytes: [*c]const u64,
};

pub const cbs_row_t = extern struct {
    backend: [*c]const u8,
    leg: [*c]const u8,
    block_bytes: u32,
    frames: u32,
    reads: u64,
    hits: u64,
    misses: u64,
    evictions: u64,
    be_calls: u64,
    be_bytes: u64,
    src_bytes: u64,
    backing_bytes: u64,
    wall_ns: u64,
};

pub const cbs_meter_t = extern struct {
    inner: ?fw_mem.vsource.ReadFn,
    inner_ctx: ?*anyopaque,
    calls: u64,
    bytes: u64,
};

pub const cbs_payload_state_t = extern struct {
    rng: u64,
    word_index: u32,
    word_offset: u32,
    sentence_words: u32,
    phase: u8,
};

pub const cbs_payload_t = extern struct {
    checkpoints: ?*const anyopaque,
    checkpoint_count: u32,
    cursor_offset: u64,
    cursor_state: cbs_payload_state_t,
};

pub extern fn priv_payload_workspace_required() callconv(.c) usize;
pub extern fn priv_payload_init(payload: [*c]cbs_payload_t, workspace: ?*anyopaque, capacity: usize) callconv(.c) c_int;
pub extern fn priv_payload_read(ctx: ?*anyopaque, offset: u64, buffer: [*c]u8, length: u32) callconv(.c) fw_core.err.ra8_err_t;
pub extern fn priv_now_ns() callconv(.c) u64;
pub extern fn priv_meter_read(ctx: ?*anyopaque, offset: u64, buf: [*c]u8, len: u32) callconv(.c) fw_core.err.ra8_err_t;
pub extern fn priv_backends(out_count: [*c]u32) callconv(.c) [*c]cbs_backend_t;
pub extern fn priv_print_row(sink: [*c]cb_sink_t, r: [*c]const cbs_row_t) callconv(.c) c_int;
pub extern fn priv_print_seq_table(sink: [*c]cb_sink_t, rows: [*c]const cbs_row_t, nrows: u32, be: [*c]const u8, blocks: [*c]const u32, nblocks: u32) callconv(.c) c_int;
pub extern fn priv_print_hot_table(sink: [*c]cb_sink_t, rows: [*c]const cbs_row_t, nrows: u32, be: [*c]const u8, blocks: [*c]const u32, nblocks: u32) callconv(.c) c_int;
pub extern fn priv_print_crossover(sink: [*c]cb_sink_t, rows: [*c]const cbs_row_t, nrows: u32, blocks: [*c]const u32, nblocks: u32) callconv(.c) c_int;
