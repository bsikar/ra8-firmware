//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! C ABI exports for `rabook_import` core cache manager.

const t = @import("rabook_import_types");
const impl = @import("rabook_import.zig");

pub export fn priv_rabook_import_crc_stream(
    read_fn: ?t.RabookImportReadFn,
    read_ctx: ?*anyopaque,
    expected_size: u64,
    buf: ?[*]u8,
    cap: u32,
    max_reads: u32,
    out_size: ?*u32,
    out_crc: ?*u32,
) callconv(.c) t.ra8_err_t {
    return impl.priv_rabook_import_crc_stream(read_fn, read_ctx, expected_size, buf, cap, max_reads, out_size, out_crc);
}

pub export fn rabook_import_crc_stream_test(
    read_fn: ?t.RabookImportReadFn,
    read_ctx: ?*anyopaque,
    expected_size: u64,
    buf: ?[*]u8,
    cap: u32,
    max_reads: u32,
    out_size: ?*u32,
    out_crc: ?*u32,
) callconv(.c) t.ra8_err_t {
    return impl.rabook_import_crc_stream_test(read_fn, read_ctx, expected_size, buf, cap, max_reads, out_size, out_crc);
}

pub export fn rabook_import_open(
    cfg_opt: ?*const t.RabookImportCfg,
    epub_path_opt: ?[*:0]const u8,
    out_cache_path_opt: ?[*]u8,
    cache_path_cap: u32,
    out_outcome_opt: ?*u8,
) callconv(.c) t.ra8_err_t {
    return impl.rabook_import_open(cfg_opt, epub_path_opt, out_cache_path_opt, cache_path_cap, out_outcome_opt);
}
