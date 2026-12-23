//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zig-native internal types and module bindings for `tools/cache_bench`.

const std = @import("std");
const fw_core = @import("fw_core");
const fw_mem = @import("fw_mem");

const io_mod = @import("cache_bench_io.zig");
const replay_mod = @import("cache_bench.zig");
const host_mod = @import("cache_bench_host.zig");
const policies_mod = @import("policies.zig");
const scanresist_mod = @import("policy_scanresist.zig");
const trace_mod = @import("trace.zig");
const sweep_mod = @import("sweep_block.zig");
const backends_mod = @import("sweep_block_backends.zig");
const payload_mod = @import("sweep_block_payload.zig");
const report_mod = @import("sweep_block_report.zig");

comptime {
    _ = &sweep_mod.ra8_log_emit_error;
    _ = &sweep_mod.ra8_log_emit_error_val;
}

// I/O status, source, sink, and scratch abstractions.
pub const k_cb_io_ok: u8 = 0;
pub const k_cb_io_fault: u8 = 1;
pub const k_cb_io_capacity: u8 = 2;
pub const k_cb_io_mutated: u8 = 3;
pub const cb_io_status_t = u8;

pub const cb_source_read_fn = ?*const fn (?*anyopaque, u64, [*]u8, usize, *usize) cb_io_status_t;
pub const cb_source_t = struct {
    read: cb_source_read_fn,
    ctx: ?*anyopaque,
    size: u64,
};

pub const cb_sink_write_fn = ?*const fn (?*anyopaque, [*]const u8, usize, *usize) cb_io_status_t;
pub const cb_sink_t = struct {
    write: cb_sink_write_fn,
    ctx: ?*anyopaque,
};

pub const cb_scratch_io_fn = ?*const fn (?*anyopaque, u64, ?*anyopaque, usize) cb_io_status_t;
pub const cb_scratch_t = struct {
    read: cb_scratch_io_fn,
    write: cb_scratch_io_fn,
    ctx: ?*anyopaque,
    size: u64,
};

pub const cb_sink_write_all = io_mod.cb_sink_write_all;
pub fn sinkFormat(sink: ?*cb_sink_t, comptime fmt: []const u8, args: anytype) cb_io_status_t {
    if (sink == null) return k_cb_io_fault;
    var buffer: [512]u8 = undefined;
    const written = std.fmt.bufPrint(&buffer, fmt, args) catch return k_cb_io_capacity;
    return cb_sink_write_all(sink, written.ptr, written.len);
}

// Replay engine and eviction policy types.
pub const cb_key_t = struct {
    object_id: u32,
    page: u32,
};

pub const cb_frame_t = struct {
    key: cb_key_t,
    live: bool,
    meta: [16]u8,
};

pub const cb_cache_t = struct {
    frames: ?[*]cb_frame_t,
    capacity: u32,
    policy_data: ?*anyopaque,
    policy_workspace: ?*anyopaque,
    policy_workspace_bytes: usize,
};

pub const cb_workspace_t = struct {
    data: ?[*]u8,
    capacity: usize,
    required: usize,
    high_water: usize,
};

pub const cache_policy_t = struct {
    name: [*:0]const u8,
    meta_bytes: usize,
    state_base_bytes: usize,
    state_frame_bytes: usize,
    init: ?*const fn (*cb_cache_t) i32,
    deinit: ?*const fn (*cb_cache_t) void,
    on_access: ?*const fn (*cb_cache_t, u32) void,
    on_insert: ?*const fn (*cb_cache_t, u32) void,
    pick_victim: ?*const fn (*cb_cache_t, *u32) u32,
};

pub const cb_result_t = struct {
    accesses: u64,
    hits: u64,
    evictions: u64,
    worst_scan: u32,
    total_scan: u64,
};

pub const cb_replay = replay_mod.cb_replay;
pub const cb_replay_workspace_required = replay_mod.cb_replay_workspace_required;

pub const g_cb_policy_slru = scanresist_mod.g_cb_policy_slru;
pub const g_cb_policy_srrip = scanresist_mod.g_cb_policy_srrip;
pub const g_cb_policies = policies_mod.g_cb_policies;
pub const g_cb_policy_count = policies_mod.g_cb_policy_count;

// Host raw-descriptor I/O bindings.
pub const k_cb_host_path_capacity: u16 = 4096;

pub const cb_host_source_t = struct {
    fd: c_int,
    size: u64,
};

pub const cb_host_output_t = struct {
    fd: c_int,
    dir_fd: c_int,
    transactional: bool,
    destination: [k_cb_host_path_capacity]u8,
    temporary: [k_cb_host_path_capacity]u8,
};

pub const cb_host_scratch_t = struct {
    fd: c_int,
};

pub const cb_host_standard_sinks = host_mod.cb_host_standard_sinks;
pub const cb_host_source_open = host_mod.cb_host_source_open;
pub const cb_host_source_close = host_mod.cb_host_source_close;
pub const cb_host_output_open = host_mod.cb_host_output_open;
pub const cb_host_output_commit = host_mod.cb_host_output_commit;
pub const cb_host_output_abort = host_mod.cb_host_output_abort;
pub const cb_host_scratch_open = host_mod.cb_host_scratch_open;
pub const cb_host_scratch_close = host_mod.cb_host_scratch_close;

// Synthetic and captured trace definitions.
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

pub const cb_trace_t = struct {
    name: ?[*:0]const u8,
    n: u64,
    footprint: u32,
    kind: cb_trace_kind_t,
    source: cb_source_t,
    fingerprint: u64,
    name_storage: [k_cb_trace_name_capacity]u8,
};

pub const cb_trace_cursor_t = struct {
    trace: ?*const cb_trace_t,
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

pub const cb_traces_synthetic = trace_mod.cb_traces_synthetic;
pub const cb_trace_bind = trace_mod.cb_trace_bind;
pub const cb_trace_cursor_open = trace_mod.cb_trace_cursor_open;
pub const cb_trace_cursor_next = trace_mod.cb_trace_cursor_next;
pub const cb_trace_cursor_finish = trace_mod.cb_trace_cursor_finish;

// Block/frame-size sweep configuration and reporting types.
pub const cb_sweep_config_t = struct {
    cache_backing: ?[*]u8,
    cache_capacity: usize,
    cache_required: usize,
    workspace: ?[*]u8,
    workspace_capacity: usize,
    workspace_required: usize,
    workspace_floor: usize,
    workspace_used: usize,
    scratch: ?*cb_scratch_t,
    output: ?*cb_sink_t,
    @"error": ?*cb_sink_t,
};

pub const cb_sweep_block = sweep_mod.cb_sweep_block;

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

pub const cbs_backend_t = struct {
    name: [*:0]const u8,
    setup: ?*const fn (*cbs_backend_t, ?fw_mem.vsource.ReadFn, ?*anyopaque, u32, u32, *cb_sweep_config_t) i32,
    teardown: ?*const fn (*cbs_backend_t) void,
    read: ?fw_mem.vsource.ReadFn,
    read_ctx: ?*anyopaque,
    backing_bytes: u64,
    src_bytes: ?*const u64,
};

pub const cbs_row_t = struct {
    backend: ?[*:0]const u8,
    leg: ?[*:0]const u8,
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

pub const cbs_meter_t = struct {
    inner: ?fw_mem.vsource.ReadFn,
    inner_ctx: ?*anyopaque,
    calls: u64,
    bytes: u64,
};

pub const cbs_payload_state_t = struct {
    rng: u64,
    word_index: u32,
    word_offset: u32,
    sentence_words: u32,
    phase: u8,
};

pub const cbs_payload_t = struct {
    checkpoints: ?*const anyopaque,
    checkpoint_count: u32,
    cursor_offset: u64,
    cursor_state: cbs_payload_state_t,
};

pub const priv_payload_workspace_required = payload_mod.priv_payload_workspace_required;
pub const priv_payload_init = payload_mod.priv_payload_init;
pub const priv_payload_read = payload_mod.priv_payload_read;
pub const priv_now_ns = backends_mod.priv_now_ns;
pub const priv_meter_read = backends_mod.priv_meter_read;
pub const priv_backends = backends_mod.priv_backends;
pub const priv_print_row = report_mod.priv_print_row;
pub const priv_print_seq_table = report_mod.priv_print_seq_table;
pub const priv_print_hot_table = report_mod.priv_print_hot_table;
pub const priv_print_crossover = report_mod.priv_print_crossover;
