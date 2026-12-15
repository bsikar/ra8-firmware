//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Typed Zig module facade for `rabook_import` (no `export fn` emissions).

pub const t = @import("rabook_import_types");

pub extern fn priv_rabook_import_crc_stream(
    read_fn: ?t.RabookImportReadFn,
    read_ctx: ?*anyopaque,
    expected_size: u64,
    buf: ?[*]u8,
    cap: u32,
    max_reads: u32,
    out_size: ?*u32,
    out_crc: ?*u32,
) callconv(.c) t.ra8_err_t;

pub extern fn rabook_import_crc_stream_test(
    read_fn: ?t.RabookImportReadFn,
    read_ctx: ?*anyopaque,
    expected_size: u64,
    buf: ?[*]u8,
    cap: u32,
    max_reads: u32,
    out_size: ?*u32,
    out_crc: ?*u32,
) callconv(.c) t.ra8_err_t;

pub extern fn rabook_import_open(
    cfg: ?*const t.RabookImportCfg,
    epub_path: ?[*:0]const u8,
    out_cache_path: ?[*]u8,
    cache_path_cap: u32,
    out_outcome: ?*u8,
) callconv(.c) t.ra8_err_t;

pub extern fn rabook_import_compile_adapter(
    compile_ctx: ?*anyopaque,
    mount: ?*anyopaque,
    epub_path: ?[*:0]const u8,
    out_path: ?[*:0]const u8,
) callconv(.c) t.ra8_err_t;

pub extern fn rabook_import_compile_adapter_m33(
    compile_ctx: ?*anyopaque,
    mount: ?*anyopaque,
    epub_path: ?[*:0]const u8,
    out_path: ?[*:0]const u8,
) callconv(.c) t.ra8_err_t;
