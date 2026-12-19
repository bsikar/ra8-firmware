//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig stream declarations for `fw_fmt`, `fw_jof` audit, and `fw_core` log
//! hook consumed by `tools/rabook_imagepack`.

const fw_core = @import("fw_core");
pub const fw_mem = @import("fw_mem");
pub const err = fw_core.err;
pub const ra8_err_t = err.ra8_err_t;

pub const k_jof_magic_len: usize = 4;
pub const k_jof_index_entry: usize = 8;
pub const k_jof_ofs_magic: usize = 0;
pub const k_jof_ofs_width: usize = 4;
pub const k_jof_ofs_height: usize = 6;
pub const k_jof_ofs_tile_w: usize = 8;
pub const k_jof_ofs_tile_h: usize = 10;
pub const k_jof_ofs_bpp: usize = 12;
pub const k_jof_ofs_codec: usize = 13;
pub const k_jof_ofs_tile_count: usize = 16;
pub const k_jof_codec_raw: u8 = 0;
pub const k_jof_idx_ofs_length: usize = 4;
pub const k_jof_ftr_index_off: usize = 0;
pub const k_jof_ftr_tile_count: usize = 4;
pub const k_jof_ftr_total_size: usize = 8;
pub const k_jof_ftr_magic: usize = 12;

pub const PreadFn = *const fn (ctx: ?*anyopaque, offset: u64, bytes: ?[*]u8, len: usize, got: ?*usize) callconv(.c) ra8_err_t;
pub const SourceValidateFn = *const fn (ctx: ?*anyopaque, expected_size: u64) callconv(.c) ra8_err_t;
pub const SinkWriteFn = *const fn (ctx: ?*anyopaque, bytes: ?[*]const u8, len: usize) callconv(.c) ra8_err_t;
pub const SpoolSealFn = *const fn (ctx: ?*anyopaque, expected_size: u64) callconv(.c) ra8_err_t;
pub const TransactionCommitFn = *const fn (ctx: ?*anyopaque) callconv(.c) ra8_err_t;
pub const TransactionAbortFn = *const fn (ctx: ?*anyopaque) callconv(.c) void;
pub const LogByteSinkFn = *const fn (ctx: ?*anyopaque, byte: u8) callconv(.c) void;

pub const fw_fmt_source_t = extern struct {
    read_at: ?PreadFn = null,
    validate: ?SourceValidateFn = null,
    ctx: ?*anyopaque = null,
    size: u64 = 0,
};

pub const fw_fmt_sink_t = extern struct {
    write: ?SinkWriteFn = null,
    ctx: ?*anyopaque = null,
};

pub const fw_fmt_spool_t = extern struct {
    read_at: ?PreadFn = null,
    append: ?SinkWriteFn = null,
    seal: ?SpoolSealFn = null,
    ctx: ?*anyopaque = null,
};

pub const fw_fmt_transaction_ops_t = extern struct {
    append: ?SinkWriteFn = null,
    commit: ?TransactionCommitFn = null,
    abort: ?TransactionAbortFn = null,
};

pub const fw_fmt_transaction_t = extern struct {
    ops: ?*const fw_fmt_transaction_ops_t = null,
    ctx: ?*anyopaque = null,
};

pub const jof_audit_record_t = extern struct {
    offset: u32 = 0,
    length: u32 = 0,
    payload: u32 = 0,
    content_hash: u32 = 0,
    width: u16 = 0,
    height: u16 = 0,
    uniform: bool = false,
};

pub const jof_audit_requirements_t = extern struct {
    record_count: u32 = 0,
    tile_bytes: u32 = 0,
    scratch_bytes: u32 = 0,
};

pub const fw_fmt_jof_inspect_workspace_t = extern struct {
    records: ?[*]jof_audit_record_t = null,
    record_cap: u32 = 0,
    tile: ?[*]u8 = null,
    tile_cap: u32 = 0,
    scratch: ?[*]u8 = null,
    scratch_cap: u32 = 0,
};

pub const fw_fmt_rabook_inspect_workspace_t = extern struct {
    table: ?[*]u64 = null,
    table_cap: u32 = 0,
    compressed: ?[*]u8 = null,
    compressed_cap: u32 = 0,
    chunk: ?[*]u8 = null,
    chunk_cap: u32 = 0,
    scratch: ?[*]u8 = null,
    scratch_cap: u32 = 0,
};

pub const fw_fmt_jof_convert_requirements_t = extern struct {
    width: u16 = 0,
    height: u16 = 0,
    tile_width: u16 = 0,
    tile_height: u16 = 0,
    work_bytes: u32 = 0,
    webp_work_bytes: u32 = 0,
};

pub const fw_fmt_jof_convert_workspace_t = extern struct {
    work: ?[*]u8 = null,
    work_cap: u32 = 0,
    webp_work: ?[*]u8 = null,
    webp_work_cap: u32 = 0,
};

pub const fw_fmt_jof_verify_requirements_t = extern struct {
    width: u16 = 0,
    height: u16 = 0,
    bpp: u8 = 0,
    band_height: u16 = 0,
    reference_work_bytes: u32 = 0,
    banded_work_bytes: u32 = 0,
    webp_work_bytes: u32 = 0,
    band_tile_bytes: u32 = 0,
    scratch_bytes: u32 = 0,
    row_bytes: u32 = 0,
};

pub const fw_fmt_jof_verify_workspace_t = extern struct {
    work: ?[*]u8 = null,
    work_cap: u32 = 0,
    webp_work: ?[*]u8 = null,
    webp_work_cap: u32 = 0,
    band_tile: ?[*]u8 = null,
    band_tile_cap: u32 = 0,
    scratch: ?[*]u8 = null,
    scratch_cap: u32 = 0,
    row: ?[*]u8 = null,
    row_cap: u32 = 0,
};

pub extern fn ra8_log_set_byte_sink(fn_ptr: ?LogByteSinkFn, ctx: ?*anyopaque) callconv(.c) void;

pub extern fn jof_audit_requirements(
    pread: ?PreadFn,
    pread_ctx: ?*anyopaque,
    total_size: u64,
    out: ?*jof_audit_requirements_t,
) callconv(.c) ra8_err_t;

pub extern fn fw_fmt_jof_inspect_stream(
    source: ?*const fw_fmt_source_t,
    verbose: bool,
    workspace: ?*const fw_fmt_jof_inspect_workspace_t,
    report: ?*const fw_fmt_sink_t,
) callconv(.c) ra8_err_t;

pub extern fn fw_fmt_rabook_inspect_stream(
    source: ?*const fw_fmt_source_t,
    verbose: bool,
    workspace: ?*fw_fmt_rabook_inspect_workspace_t,
    report: ?*const fw_fmt_sink_t,
) callconv(.c) ra8_err_t;

pub extern fn fw_fmt_jof_convert_requirements(
    source: ?*const fw_fmt_source_t,
    out: ?*fw_fmt_jof_convert_requirements_t,
) callconv(.c) ra8_err_t;

pub extern fn fw_fmt_jof_convert_stream(
    source: ?*const fw_fmt_source_t,
    requirements: ?*const fw_fmt_jof_convert_requirements_t,
    workspace: ?*fw_fmt_jof_convert_workspace_t,
    transaction: ?*const fw_fmt_transaction_t,
    report: ?*const fw_fmt_sink_t,
    out_label: ?[*:0]const u8,
) callconv(.c) ra8_err_t;

pub extern fn fw_fmt_jof_verify_requirements(
    source: ?*const fw_fmt_source_t,
    out: ?*fw_fmt_jof_verify_requirements_t,
) callconv(.c) ra8_err_t;

pub extern fn fw_fmt_jof_verify_stream(
    ref_source: ?*const fw_fmt_source_t,
    got_source: ?*const fw_fmt_source_t,
    requirements: ?*const fw_fmt_jof_verify_requirements_t,
    workspace: ?*fw_fmt_jof_verify_workspace_t,
    ref_spool: ?*fw_fmt_spool_t,
    got_spool: ?*fw_fmt_spool_t,
    dump: ?*const fw_fmt_transaction_t,
    dump_label: ?[*:0]const u8,
    report: ?*const fw_fmt_sink_t,
) callconv(.c) ra8_err_t;
