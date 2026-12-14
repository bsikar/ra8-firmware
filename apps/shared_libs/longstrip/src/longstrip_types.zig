//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Canonical Zig type definitions for `apps/shared_libs/longstrip`, composed
//! directly from `jof`, `ra8_mem`, and `ra8_core` with zero `translate_c`.

const ra8_core = @import("ra8_core");
const ra8_mem = @import("ra8_mem");
const jof = @import("jof");

pub const ra8_err_t = ra8_core.err.ra8_err_t;
pub const k_ra8_ok = ra8_core.err.k_ra8_ok;
pub const k_ra8_err_invalid_arg = ra8_core.err.k_ra8_err_invalid_arg;
pub const k_ra8_err_not_supported = ra8_core.err.k_ra8_err_not_supported;
pub const k_ra8_err_out_of_range = ra8_core.err.k_ra8_err_out_of_range;
pub const k_ra8_err_null_ptr = ra8_core.err.k_ra8_err_null_ptr;

pub const jof_info_t = jof.Info;
pub const jof_pread_fn = ?jof.PreadFn;

pub const ra8_tile_cache_t = ra8_mem.Tiles;
pub const ra8_tile_key_t = ra8_mem.tile_cache.Key;
pub const ra8_tile_t = ra8_mem.tile_cache.Tile;

pub const longstrip_blit_fn = ?*const fn (
    ctx: ?*anyopaque,
    pixels: ?*const u8,
    src_w: u16,
    src_h: u16,
    bpp: u8,
    dst_x: i32,
    dst_y: i32,
) callconv(.c) ra8_err_t;

pub const longstrip_decode_ctx_t = extern struct {
    pread: jof_pread_fn = null,
    pread_ctx: ?*anyopaque = null,
    info: jof_info_t = .{},
    scratch: ?[*]u8 = null,
    scratch_cap: u32 = 0,
};

pub const longstrip_cfg_t = extern struct {
    pread: jof_pread_fn = null,
    pread_ctx: ?*anyopaque = null,
    atlas_size: u64 = 0,
    cache: ?*ra8_tile_cache_t = null,
    image_id: u32 = 0,
    viewport_w: u16 = 0,
    viewport_h: u16 = 0,
    blit: longstrip_blit_fn = null,
    blit_ctx: ?*anyopaque = null,
};

pub const longstrip_t = extern struct {
    info: jof_info_t = .{},
    canvas_w: u32 = 0,
    canvas_h: u32 = 0,
    band_h: u16 = 0,
    band_count: u16 = 0,
    viewport_w: u16 = 0,
    viewport_h: u16 = 0,
    scroll_y: i32 = 0,
    max_scroll: i32 = 0,
    velocity: i32 = 0,
    cache: ?*ra8_tile_cache_t = null,
    image_id: u32 = 0,
    blit: longstrip_blit_fn = null,
    blit_ctx: ?*anyopaque = null,
};

pub const longstrip_render_stats_t = extern struct {
    bands_drawn: u16 = 0,
    skipped: u16 = 0,
    covered_rows: u32 = 0,
};

pub const longstrip_clip_rect_t = extern struct {
    src_x: u16 = 0,
    src_y: u16 = 0,
    dst_x: i32 = 0,
    dst_y: i32 = 0,
    width: u16 = 0,
    height: u16 = 0,
    visible: bool = false,
};

pub const longstrip_hw_blit_fn = ?*const fn (
    ctx: ?*anyopaque,
    pixels: [*c]const u8,
    src_w: u16,
    src_h: u16,
    bpp: u8,
    dst_x: i32,
    dst_y: i32,
    view_w: u16,
    view_h: u16,
) callconv(.c) ra8_err_t;

pub const longstrip_hw_fill_fn = ?*const fn (
    ctx: ?*anyopaque,
    x: i32,
    y: i32,
    w: u16,
    h: u16,
    argb8888: u32,
) callconv(.c) ra8_err_t;

pub const longstrip_hw_ops_t = extern struct {
    blit_band: longstrip_hw_blit_fn = null,
    fill_rect: longstrip_hw_fill_fn = null,
    ctx: ?*anyopaque = null,
};

pub const longstrip_target_t = extern struct {
    fb565: ?[*]u16 = null,
    fb_pitch_px: u16 = 0,
    view_w: u16 = 0,
    view_h: u16 = 0,
    x_off: i32 = 0,
    prefer_hw: bool = false,
    hw: longstrip_hw_ops_t = .{},
};
