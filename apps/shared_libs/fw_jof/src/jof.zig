//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Typed Zig package root for `apps/shared_libs/fw_jof` (no `export fn`, pure Zig).

const fw_core = @import("fw_core");
pub const types = @import("jof_types.zig");

pub const ra8_err_t = fw_core.err.ra8_err_t;

pub const k_jof_max_dim: u32 = 32768;
pub const k_jof_max_tiles: u32 = 65536;
pub const k_jof_bpp_max: u32 = 4;
pub const k_jof_codec_raw: u8 = 0;
pub const k_jof_codec_deflate: u8 = 1;

pub const Info = extern struct {
    width: u16 = 0,
    height: u16 = 0,
    tile_w: u16 = 0,
    tile_h: u16 = 0,
    tile_cols: u16 = 0,
    tile_rows: u16 = 0,
    bpp: u8 = 0,
    codec: u8 = 0,
    tile_count: u32 = 0,
    index_off: u32 = 0,
    total_size: u32 = 0,
};

pub const PreadFn = *const fn (ctx: ?*anyopaque, offset: u64, buf: ?[*]u8, len: usize, got: ?*usize) callconv(.c) ra8_err_t;
pub const PullFn = *const fn (ctx: ?*anyopaque, buf: ?[*]u8, cap: usize, got: ?*usize) callconv(.c) ra8_err_t;
pub const SinkFn = *const fn (ctx: ?*anyopaque, buf: ?[*]const u8, len: usize) callconv(.c) ra8_err_t;

pub const Memstore = extern struct {
    buf: ?[*]u8 = null,
    cap: usize = 0,
    len: usize = 0,
};

pub const ProduceCfg = extern struct {
    pull: ?PullFn = null,
    pull_ctx: ?*anyopaque = null,
    sink: ?SinkFn = null,
    sink_ctx: ?*anyopaque = null,
    tile_w: u16 = 0,
    tile_h: u16 = 0,
    codec: u8 = 0,
    max_width: u16 = 0,
    max_height: u16 = 0,
    work: ?[*]u8 = null,
    work_cap: usize = 0,
    webp_work: ?[*]u8 = null,
    webp_work_cap: usize = 0,
};

pub const AuditRecord = extern struct {
    offset: u32 = 0,
    length: u32 = 0,
    payload: u32 = 0,
    content_hash: u32 = 0,
    width: u16 = 0,
    height: u16 = 0,
    uniform: bool = false,
};

pub const AuditRequirements = extern struct {
    record_count: u32 = 0,
    tile_bytes: u32 = 0,
    scratch_bytes: u32 = 0,
};

pub const AuditWorkspace = extern struct {
    records: ?[*]AuditRecord = null,
    record_cap: u32 = 0,
    tile: ?[*]u8 = null,
    tile_cap: u32 = 0,
    scratch: ?[*]u8 = null,
    scratch_cap: u32 = 0,
};

pub const AuditResult = extern struct {
    info: Info = .{},
    decoded_tiles: u32 = 0,
    coverage_errors: u32 = 0,
    geometry_errors: u32 = 0,
    duplicate_candidates: u32 = 0,
};

extern fn jof_memstore_sink(ctx: ?*anyopaque, buf: ?[*]const u8, len: usize) callconv(.c) ra8_err_t;
extern fn jof_memstore_pread(ctx: ?*anyopaque, offset: u64, buf: ?[*]u8, len: usize, got: ?*usize) callconv(.c) ra8_err_t;
extern fn jof_parse(pread: ?PreadFn, pread_ctx: ?*anyopaque, total_size: u64, out_info: ?*Info) callconv(.c) ra8_err_t;
extern fn jof_tile_dims(info: ?*const Info, tile_x: u16, tile_y: u16, out_w: ?*u16, out_h: ?*u16) callconv(.c) ra8_err_t;
extern fn jof_stored_bound(raw_bytes: u32) callconv(.c) u32;
extern fn jof_read_tile(
    pread: ?PreadFn,
    pread_ctx: ?*anyopaque,
    info: ?*const Info,
    tile_x: u16,
    tile_y: u16,
    scratch: ?[*]u8,
    scratch_cap: u32,
    out_px: ?[*]u8,
    out_cap: u32,
    out_w: ?*u16,
    out_h: ?*u16,
) callconv(.c) ra8_err_t;
extern fn jof_work_bytes(max_width: u16, max_height: u16, tile_w: u16, tile_h: u16) callconv(.c) u32;
extern fn jof_webp_work_bytes(max_width: u16, max_height: u16, max_src_bytes: u32) callconv(.c) u32;
extern fn jof_probe_dims(data: ?[*]const u8, len: usize, out_w: ?*u16, out_h: ?*u16) callconv(.c) ra8_err_t;
extern fn jof_produce(cfg: ?*const ProduceCfg, out_info: ?*Info) callconv(.c) ra8_err_t;
extern fn jof_audit_requirements(pread: ?PreadFn, pread_ctx: ?*anyopaque, total_size: u64, out: ?*AuditRequirements) callconv(.c) ra8_err_t;
extern fn jof_audit(pread: ?PreadFn, pread_ctx: ?*anyopaque, total_size: u64, workspace: ?*AuditWorkspace, out: ?*AuditResult) callconv(.c) ra8_err_t;

pub fn memstoreSink(ctx: ?*anyopaque, buf: ?[*]const u8, len: usize) callconv(.c) ra8_err_t {
    return jof_memstore_sink(ctx, buf, len);
}
pub fn memstorePread(ctx: ?*anyopaque, offset: u64, buf: ?[*]u8, len: usize, got: ?*usize) callconv(.c) ra8_err_t {
    return jof_memstore_pread(ctx, offset, buf, len, got);
}
pub fn parse(pread: ?PreadFn, pread_ctx: ?*anyopaque, total_size: u64, out_info: ?*Info) ra8_err_t {
    return jof_parse(pread, pread_ctx, total_size, out_info);
}
pub fn tileDims(info: *const Info, tile_x: u16, tile_y: u16, out_w: *u16, out_h: *u16) ra8_err_t {
    return jof_tile_dims(info, tile_x, tile_y, out_w, out_h);
}
pub fn storedBound(raw_bytes: u32) u32 {
    return jof_stored_bound(raw_bytes);
}
pub fn readTile(
    pread: ?PreadFn,
    pread_ctx: ?*anyopaque,
    info: *const Info,
    tile_x: u16,
    tile_y: u16,
    scratch: ?[*]u8,
    scratch_cap: u32,
    out_px: ?[*]u8,
    out_cap: u32,
    out_w: *u16,
    out_h: *u16,
) ra8_err_t {
    return jof_read_tile(pread, pread_ctx, info, tile_x, tile_y, scratch, scratch_cap, out_px, out_cap, out_w, out_h);
}
pub fn workBytes(max_width: u16, max_height: u16, tile_w: u16, tile_h: u16) u32 {
    return jof_work_bytes(max_width, max_height, tile_w, tile_h);
}
pub fn webpWorkBytes(max_width: u16, max_height: u16, max_src_bytes: u32) u32 {
    return jof_webp_work_bytes(max_width, max_height, max_src_bytes);
}
pub fn probeDims(data: []const u8, out_w: *u16, out_h: *u16) ra8_err_t {
    return jof_probe_dims(data.ptr, data.len, out_w, out_h);
}
pub fn produce(cfg: *const ProduceCfg, out_info: *Info) ra8_err_t {
    return jof_produce(cfg, out_info);
}
pub fn auditRequirements(pread: ?PreadFn, pread_ctx: ?*anyopaque, total_size: u64, out: *AuditRequirements) ra8_err_t {
    return jof_audit_requirements(pread, pread_ctx, total_size, out);
}
pub fn audit(pread: ?PreadFn, pread_ctx: ?*anyopaque, total_size: u64, workspace: *AuditWorkspace, out: *AuditResult) ra8_err_t {
    return jof_audit(pread, pread_ctx, total_size, workspace, out);
}

pub const c_abi = struct {
    pub extern fn jof_work_bytes(max_width: u16, max_height: u16, tile_w: u16, tile_h: u16) callconv(.c) u32;
    pub extern fn jof_webp_work_bytes(max_width: u16, max_height: u16, max_src_bytes: u32) callconv(.c) u32;
    pub extern fn jof_produce(cfg: ?*const anyopaque, out_info: ?*anyopaque) callconv(.c) ra8_err_t;
    pub extern fn jof_stored_bound(raw_bytes: u32) callconv(.c) u32;
    pub extern fn jof_parse(pread: ?*const anyopaque, pread_ctx: ?*anyopaque, total_size: u64, out_info: ?*anyopaque) callconv(.c) ra8_err_t;
    pub extern fn jof_tile_dims(info: ?*const anyopaque, tile_x: u16, tile_y: u16, out_w: ?*u16, out_h: ?*u16) callconv(.c) ra8_err_t;
    pub extern fn jof_read_tile(
        pread: ?*const anyopaque,
        pread_ctx: ?*anyopaque,
        info: ?*const anyopaque,
        tile_x: u16,
        tile_y: u16,
        scratch: ?[*]u8,
        scratch_cap: u32,
        out_px: ?[*]u8,
        out_cap: u32,
        out_w: ?*u16,
        out_h: ?*u16,
    ) callconv(.c) ra8_err_t;
    pub extern fn jof_memstore_sink(ctx: ?*anyopaque, buf: ?[*]const u8, len: usize) callconv(.c) ra8_err_t;
    pub extern fn jof_memstore_pread(ctx: ?*anyopaque, offset: u64, buf: ?[*]u8, len: usize, got: ?*usize) callconv(.c) ra8_err_t;
    pub extern fn jof_probe_dims(data: ?[*]const u8, len: usize, out_w: ?*u16, out_h: ?*u16) callconv(.c) ra8_err_t;
    pub extern fn jof_audit_requirements(pread: ?*const anyopaque, pread_ctx: ?*anyopaque, total_size: u64, out: ?*anyopaque) callconv(.c) ra8_err_t;
    pub extern fn jof_audit(
        pread: ?*const anyopaque,
        pread_ctx: ?*anyopaque,
        total_size: u64,
        workspace: ?*anyopaque,
        out: ?*anyopaque,
    ) callconv(.c) ra8_err_t;
    pub extern fn priv_jof_bump_take(bump: ?*anyopaque, len: usize) callconv(.c) ?*anyopaque;
    pub extern fn priv_jof_on_rows(ctx: ?*anyopaque, px: ?[*]const u8, width: u16, y0: u16, nrows: u16, channels: u8) callconv(.c) ra8_err_t;
    pub extern fn priv_jof_png_rows(
        pull: types.jof_pull_fn,
        pull_ctx: ?*anyopaque,
        bump: ?*anyopaque,
        max_w: u16,
        max_h: u16,
        on_geom: types.jof_geom_fn,
        on_rows: types.jof_rows_fn,
        cb_ctx: ?*anyopaque,
    ) callconv(.c) ra8_err_t;
};
