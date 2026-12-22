//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Scene graph + four-stage CRC self-test for ereader_zoom.

const std = @import("std");

pub const k_ez_page_w: u32 = 4096;
pub const k_ez_page_h: u32 = 3072;
pub const k_ez_tile_edge: u32 = 256;
pub const k_ez_image_id: u32 = 1;

pub const k_ez_status_h: i32 = 48;
pub const k_ez_lens_edge: i32 = 320;
pub const k_ez_lens_border: i32 = 3;
pub const k_ez_edge_band: i32 = 176;
pub const k_ez_ind_block: i32 = 20;
pub const k_ez_ind_gap: i32 = 8;

pub const k_ez_page_scale_max: u8 = 4;
pub const k_ez_lens_scale_min: u8 = 4;
pub const k_ez_lens_scale_max: u8 = 8;
pub const k_zoom_scale_min: u8 = 1;

pub const k_ez_cell_bytes: u32 = k_ez_tile_edge * k_ez_tile_edge;
pub const k_ez_cells: u32 = (6 + 1) * (4 + 1);
pub const k_ez_buckets: u32 = 64;
pub const k_ez_prefetch_max: u16 = 6;

pub const k_ez_row_bytes: u32 = 1024;
pub const k_ez_strip_bytes: u32 = 1024 * 16;
pub const k_ez_packed_bytes: u32 = (1024 * 16) / 2;

pub const k_ez_zone_none: u8 = 0;
pub const k_ez_zone_pan_left: u8 = 1;
pub const k_ez_zone_pan_right: u8 = 2;
pub const k_ez_zone_pan_up: u8 = 3;
pub const k_ez_zone_pan_down: u8 = 4;
pub const k_ez_zone_zoom: u8 = 5;
pub const k_ez_zone_lens: u8 = 6;
pub const k_ez_zone_toggle: u8 = 7;

pub const k_zoom_refresh_quality: u8 = 1;
pub const k_zoom_policy_responsive: u8 = 0;
pub const k_zoom_pan_none: u8 = 0;
pub const k_zoom_pan_left: u8 = 1;
pub const k_zoom_pan_right: u8 = 2;
pub const k_zoom_pan_up: u8 = 3;
pub const k_zoom_pan_down: u8 = 4;

const k_ez_bg_lo: u32 = 140;
const k_ez_grad_shift: u5 = 4;
const k_ez_grad_mask: u32 = 63;
const k_ez_grad_wrap: u32 = 127;
const k_ez_ink: u8 = 24;
const k_ez_rule_mask: u32 = 31;
const k_ez_rule_thick: u32 = 3;
const k_ez_word_shift: u5 = 5;
const k_ez_word_mask: u32 = 7;
const k_ez_word_blank: u32 = 7;

const k_ez_col_bar: u32 = 0x0022_2222;
const k_ez_col_ind: u32 = 0x00DD_DDDD;
const k_ez_col_dim: u32 = 0x0055_5555;
const k_ez_col_lens: u32 = 0x0000_0000;

const k_ez_fnv_offset: u32 = 2166136261;
const k_ez_fnv_prime: u32 = 16777619;

const k_ez_st_focus_x: i32 = 700;
const k_ez_st_focus_y: i32 = 400;
const k_ez_st_scale: u8 = 2;
const k_ez_st_t0: u32 = 0;

const k_ra8_ok: c_int = 0;
const k_ra8_err_no_mem: c_int = 0x102;
const k_ra8_err_invalid_arg: c_int = 0x103;
const k_ra8_err_out_of_range: c_int = 0x208;
const k_ra8_err_null_ptr: c_int = 0x504;

pub const Ra8UiRect = extern struct {
    x: i32 = 0,
    y: i32 = 0,
    w: i32 = 0,
    h: i32 = 0,
};

pub const Ra8TileKey = extern struct {
    image_id: u32 = 0,
    tile_x: u16 = 0,
    tile_y: u16 = 0,
    zoom: u16 = 0,
    reserved: u16 = 0,
};

pub const Ra8TileDims = extern struct {
    w: u16 = 0,
    h: u16 = 0,
};

pub const Ra8KeycacheCell = extern struct {
    prev: i32 = 0,
    next: i32 = 0,
    hash_next: i32 = 0,
    pin_count: u16 = 0,
    seg: u8 = 0,
    valid: u8 = 0,
};

pub const Ra8KeycacheCfg = extern struct {
    cell_mem: ?[*]u8 = null,
    cell_bytes: u32 = 0,
    cell_count: u32 = 0,
    key_mem: ?[*]u8 = null,
    key_bytes: u32 = 0,
    user_mem: ?[*]u8 = null,
    user_bytes: u32 = 0,
    meta: ?[*]Ra8KeycacheCell = null,
    buckets: ?[*]i32 = null,
    bucket_count: u32 = 0,
    render: ?*const anyopaque = null,
    render_ctx: ?*anyopaque = null,
    evict: u8 = 0,
    protected_pct: u8 = 0,
    hash: ?*const anyopaque = null,
    hash_ctx: ?*anyopaque = null,
};

pub const Ra8Keycache = extern struct {
    cfg: Ra8KeycacheCfg = .{},
    pb_head: i32 = 0,
    pb_tail: i32 = 0,
    pt_head: i32 = 0,
    pt_tail: i32 = 0,
    protected_count: u32 = 0,
    protected_cap: u32 = 0,
    hits: u32 = 0,
    misses: u32 = 0,
    evictions: u32 = 0,
};

pub const Ra8TileCacheCfg = extern struct {
    cell_mem: ?[*]u8 = null,
    cell_bytes: u32 = 0,
    cell_count: u32 = 0,
    meta: ?[*]Ra8KeycacheCell = null,
    keys: ?[*]Ra8TileKey = null,
    dims: ?[*]Ra8TileDims = null,
    buckets: ?[*]i32 = null,
    bucket_count: u32 = 0,
    decode: ?*const anyopaque = null,
    decode_ctx: ?*anyopaque = null,
};

pub const Ra8TileCache = extern struct {
    kc: Ra8Keycache = .{},
    decode: ?*const anyopaque = null,
    decode_ctx: ?*anyopaque = null,
};

pub const ZoomTileSrc = extern struct {
    cache: ?*Ra8TileCache = null,
    image_id: u32 = 0,
    width: u32 = 0,
    height: u32 = 0,
    tile_w: u16 = 0,
    tile_h: u16 = 0,
    tile_cols: u16 = 0,
    tile_rows: u16 = 0,
};

pub const ZoomSource = extern struct {
    read: ?*const anyopaque = null,
    ctx: ?*anyopaque = null,
    width: u32 = 0,
    height: u32 = 0,
};

pub const ZoomScratch = extern struct {
    row: ?[*]u8 = null,
    row_cap: u32 = 0,
    strip: ?[*]u8 = null,
    strip_cap: u32 = 0,
    @"packed": ?[*]u8 = null,
    packed_cap: u32 = 0,
};

pub const ZoomPresent = extern struct {
    rect: Ra8UiRect = .{},
    refresh: u8 = 0,
    present: bool = false,
};

pub const ZoomViewCfg = extern struct {
    src: ZoomSource = .{},
    scratch: ZoomScratch = .{},
    dst: Ra8UiRect = .{},
    scale: u8 = 0,
    scale_max: u8 = 0,
    policy: u8 = 0,
    settle_ms: u16 = 0,
    focus_x: i32 = 0,
    focus_y: i32 = 0,
    tone: ?*const anyopaque = null,
};

pub const ZoomView = extern struct {
    src: ZoomSource = .{},
    scratch: ZoomScratch = .{},
    dst: Ra8UiRect = .{},
    anchor_x: i32 = 0,
    anchor_y: i32 = 0,
    last_input_ms: u32 = 0,
    settle_ms: u16 = 0,
    strip_rows: u16 = 0,
    scale: u8 = 0,
    scale_max: u8 = 0,
    policy: u8 = 0,
    pending_kind: u8 = 0,
    pending: bool = false,
    settle_armed: bool = false,
    active: bool = false,
    tone: ?*const anyopaque = null,
};

pub const EzScene = extern struct {
    cache: Ra8TileCache = .{},
    tiles: ZoomTileSrc = .{},
    src: ZoomSource = .{},
    page: ZoomView = .{},
    lens: ZoomView = .{},
    content: Ra8UiRect = .{},
    fb: ?*const anyopaque = null,
    fb_bytes: u32 = 0,
    fb_w: i32 = 0,
    fb_h: i32 = 0,
    lens_on: bool = false,
};

pub const EzSceneCfg = extern struct {
    fb: ?*anyopaque = null,
    fb_bytes: u32 = 0,
    fb_w: i32 = 0,
    fb_h: i32 = 0,
    cell_mem: ?[*]u8 = null,
    meta: ?[*]Ra8KeycacheCell = null,
    keys: ?[*]Ra8TileKey = null,
    dims: ?[*]Ra8TileDims = null,
    buckets: ?[*]i32 = null,
    row: ?[*]u8 = null,
    strip: ?[*]u8 = null,
    @"packed": ?[*]u8 = null,
};

pub const EzPresent = extern struct {
    rect: Ra8UiRect = .{},
    quality: bool = false,
    present: bool = false,
};

pub const EzSelftest = extern struct {
    crc_1x: u32 = 0,
    crc_pan: u32 = 0,
    crc_2x: u32 = 0,
    crc_lens: u32 = 0,
    hits: u32 = 0,
    misses: u32 = 0,
    evictions: u32 = 0,
    warmed: u16 = 0,
};

inline fn fw_gfx_rect(x: i32, y: i32, w: i32, h: i32, color: u32, filled: bool) c_int {
    const Abi = struct {
        extern fn fw_gfx_rect(x: i32, y: i32, w: i32, h: i32, color: u32, filled: bool) callconv(.c) u16;
    };
    return @intCast(Abi.fw_gfx_rect(x, y, w, h, color, filled));
}
extern fn fw_ui_rect_contains(r: *const Ra8UiRect, px: i32, py: i32) bool;
inline fn fw_tile_cache_init(tc: *Ra8TileCache, cfg: *const Ra8TileCacheCfg) c_int {
    const Abi = struct {
        extern fn fw_tile_cache_init(tc: *Ra8TileCache, cfg: *const Ra8TileCacheCfg) callconv(.c) u16;
    };
    return @intCast(Abi.fw_tile_cache_init(tc, cfg));
}
inline fn fw_tile_cache_stats(tc: *const Ra8TileCache, hits: *u32, misses: *u32, evictions: *u32) c_int {
    const Abi = struct {
        extern fn fw_tile_cache_stats(tc: *const Ra8TileCache, hits: *u32, misses: *u32, evictions: *u32) callconv(.c) u16;
    };
    return @intCast(Abi.fw_tile_cache_stats(tc, hits, misses, evictions));
}

inline fn zoom_tile_src_init(ts: *ZoomTileSrc, cache: *Ra8TileCache, image_id: u32, w: u32, h: u32, tw: u16, th: u16) c_int {
    const Abi = struct {
        extern fn zoom_tile_src_init(ts: *ZoomTileSrc, cache: *Ra8TileCache, image_id: u32, w: u32, h: u32, tw: u16, th: u16) callconv(.c) u16;
    };
    return @intCast(Abi.zoom_tile_src_init(ts, cache, image_id, w, h, tw, th));
}
inline fn zoom_tile_src_bind(ts: *ZoomTileSrc, out: *ZoomSource) c_int {
    const Abi = struct {
        extern fn zoom_tile_src_bind(ts: *ZoomTileSrc, out: *ZoomSource) callconv(.c) u16;
    };
    return @intCast(Abi.zoom_tile_src_bind(ts, out));
}
inline fn zoom_tiles_prefetch(ts: *ZoomTileSrc, v: *const ZoomView, dir: u8, max_tiles: u16, out_warmed: ?*u16) c_int {
    const Abi = struct {
        extern fn zoom_tiles_prefetch(ts: *ZoomTileSrc, v: *const ZoomView, dir: u8, max_tiles: u16, out_warmed: ?*u16) callconv(.c) u16;
    };
    return @intCast(Abi.zoom_tiles_prefetch(ts, v, dir, max_tiles, out_warmed));
}
inline fn zoom_view_open(v: *ZoomView, cfg: *const ZoomViewCfg) c_int {
    const Abi = struct {
        extern fn zoom_view_open(v: *ZoomView, cfg: *const ZoomViewCfg) callconv(.c) u16;
    };
    return @intCast(Abi.zoom_view_open(v, cfg));
}
inline fn zoom_view_invalidate(v: *ZoomView, now_ms: u32) c_int {
    const Abi = struct {
        extern fn zoom_view_invalidate(v: *ZoomView, now_ms: u32) callconv(.c) u16;
    };
    return @intCast(Abi.zoom_view_invalidate(v, now_ms));
}
inline fn zoom_view_set_scale(v: *ZoomView, scale: u8, focus_x: i32, focus_y: i32, now_ms: u32) c_int {
    const Abi = struct {
        extern fn zoom_view_set_scale(v: *ZoomView, scale: u8, focus_x: i32, focus_y: i32, now_ms: u32) callconv(.c) u16;
    };
    return @intCast(Abi.zoom_view_set_scale(v, scale, focus_x, focus_y, now_ms));
}
extern fn zoom_scale_cycle(scale: u8, min: u8, max: u8) u8;
inline fn zoom_view_pan_dir(v: *ZoomView, dir: u8, now_ms: u32) c_int {
    const Abi = struct {
        extern fn zoom_view_pan_dir(v: *ZoomView, dir: u8, now_ms: u32) callconv(.c) u16;
    };
    return @intCast(Abi.zoom_view_pan_dir(v, dir, now_ms));
}
inline fn zoom_view_window(v: *const ZoomView, out: *Ra8UiRect) c_int {
    const Abi = struct {
        extern fn zoom_view_window(v: *const ZoomView, out: *Ra8UiRect) callconv(.c) u16;
    };
    return @intCast(Abi.zoom_view_window(v, out));
}
extern fn zoom_view_tick(v: *ZoomView, now_ms: u32) bool;
inline fn zoom_view_present(v: *ZoomView, out: *ZoomPresent) c_int {
    const Abi = struct {
        extern fn zoom_view_present(v: *ZoomView, out: *ZoomPresent) callconv(.c) u16;
    };
    return @intCast(Abi.zoom_view_present(v, out));
}
inline fn zoom_view_render(v: *ZoomView) c_int {
    const Abi = struct {
        extern fn zoom_view_render(v: *ZoomView) callconv(.c) u16;
    };
    return @intCast(Abi.zoom_view_render(v));
}

pub export fn ez_page_sample(x: u32, y: u32) callconv(.c) u8 {
    const phase = ((x >> k_ez_grad_shift) +% (y >> k_ez_grad_shift)) & k_ez_grad_wrap;
    const band = if (phase <= k_ez_grad_mask) phase else (k_ez_grad_wrap - phase);
    const on_rule = (y & k_ez_rule_mask) < k_ez_rule_thick;
    const inked = ((x >> k_ez_word_shift) & k_ez_word_mask) != k_ez_word_blank;
    if (on_rule and inked) return k_ez_ink;
    return @truncate(k_ez_bg_lo + band);
}

fn ezFillTile(cell: [*]u8, org_x: u32, org_y: u32) void {
    for (0..k_ez_tile_edge) |r| {
        const row = cell + r * k_ez_tile_edge;
        for (0..k_ez_tile_edge) |c| {
            row[c] = ez_page_sample(org_x +% @as(u32, @intCast(c)), org_y +% @as(u32, @intCast(r)));
        }
    }
}

pub export fn ez_tile_decode(
    ctx: ?*anyopaque,
    key_opt: ?*const Ra8TileKey,
    cell_opt: ?[*]u8,
    cell_bytes: u32,
    out_w_opt: ?*u16,
    out_h_opt: ?*u16,
) callconv(.c) c_int {
    _ = ctx;
    const key = key_opt orelse return k_ra8_err_null_ptr;
    const cell = cell_opt orelse return k_ra8_err_null_ptr;
    const out_w = out_w_opt orelse return k_ra8_err_null_ptr;
    const out_h = out_h_opt orelse return k_ra8_err_null_ptr;
    if (cell_bytes < k_ez_cell_bytes) return k_ra8_err_no_mem;
    const org_x: u32 = @as(u32, key.tile_x) * k_ez_tile_edge;
    const org_y: u32 = @as(u32, key.tile_y) * k_ez_tile_edge;
    if (org_x >= k_ez_page_w or org_y >= k_ez_page_h) return k_ra8_err_out_of_range;
    ezFillTile(cell, org_x, org_y);
    out_w.* = k_ez_tile_edge;
    out_h.* = k_ez_tile_edge;
    return k_ra8_ok;
}

pub export fn ez_content_rect(fb_w: i32, fb_h: i32) callconv(.c) Ra8UiRect {
    return .{ .x = 0, .y = k_ez_status_h, .w = fb_w, .h = fb_h - k_ez_status_h };
}

fn ezLensRect(content: Ra8UiRect) Ra8UiRect {
    return .{
        .x = content.x + @divTrunc(content.w - k_ez_lens_edge, 2),
        .y = content.y + @divTrunc(content.h - k_ez_lens_edge, 2),
        .w = k_ez_lens_edge,
        .h = k_ez_lens_edge,
    };
}

fn ezScratchOf(cfg: *const EzSceneCfg) ZoomScratch {
    return .{
        .row = cfg.row,
        .row_cap = k_ez_row_bytes,
        .strip = cfg.strip,
        .strip_cap = k_ez_strip_bytes,
        .@"packed" = cfg.@"packed",
        .packed_cap = k_ez_packed_bytes,
    };
}

fn ezCfgPtrsOk(cfg: *const EzSceneCfg) c_int {
    if (cfg.fb == null or cfg.cell_mem == null or cfg.meta == null or cfg.keys == null or
        cfg.dims == null or cfg.buckets == null or cfg.row == null or cfg.strip == null or
        cfg.@"packed" == null)
    {
        return k_ra8_err_null_ptr;
    }
    return k_ra8_ok;
}

fn ezOpenViews(s: *EzScene, cfg: *const EzSceneCfg) c_int {
    const scratch = ezScratchOf(cfg);
    const page_cfg = ZoomViewCfg{
        .src = s.src,
        .scratch = scratch,
        .dst = s.content,
        .scale = k_zoom_scale_min,
        .scale_max = k_ez_page_scale_max,
        .policy = k_zoom_policy_responsive,
        .settle_ms = 0,
        .focus_x = 0,
        .focus_y = 0,
        .tone = null,
    };
    const rc = zoom_view_open(&s.page, &page_cfg);
    if (rc != k_ra8_ok) return rc;
    const lens = ezLensRect(s.content);
    const lens_cfg = ZoomViewCfg{
        .src = s.src,
        .scratch = scratch,
        .dst = lens,
        .scale = k_ez_lens_scale_min,
        .scale_max = k_ez_lens_scale_max,
        .policy = k_zoom_policy_responsive,
        .settle_ms = 0,
        .focus_x = 0,
        .focus_y = 0,
        .tone = null,
    };
    return zoom_view_open(&s.lens, &lens_cfg);
}

fn ezBindPage(s: *EzScene, cfg: *const EzSceneCfg) c_int {
    const cache_cfg = Ra8TileCacheCfg{
        .cell_mem = cfg.cell_mem,
        .cell_bytes = k_ez_cell_bytes,
        .cell_count = k_ez_cells,
        .meta = cfg.meta,
        .keys = cfg.keys,
        .dims = cfg.dims,
        .buckets = cfg.buckets,
        .bucket_count = k_ez_buckets,
        .decode = &ez_tile_decode,
        .decode_ctx = null,
    };
    var rc = fw_tile_cache_init(&s.cache, &cache_cfg);
    if (rc != k_ra8_ok) return rc;
    rc = zoom_tile_src_init(&s.tiles, &s.cache, k_ez_image_id, k_ez_page_w, k_ez_page_h, k_ez_tile_edge, k_ez_tile_edge);
    if (rc != k_ra8_ok) return rc;
    return zoom_tile_src_bind(&s.tiles, &s.src);
}

pub export fn ez_scene_init(s_opt: ?*EzScene, cfg_opt: ?*const EzSceneCfg) callconv(.c) c_int {
    const s = s_opt orelse return k_ra8_err_null_ptr;
    const cfg = cfg_opt orelse return k_ra8_err_null_ptr;
    s.lens_on = false;
    const pchk = ezCfgPtrsOk(cfg);
    if (pchk != k_ra8_ok) return pchk;
    if (cfg.fb_w <= k_ez_lens_edge or cfg.fb_h <= k_ez_status_h + k_ez_lens_edge) {
        return k_ra8_err_invalid_arg;
    }
    s.fb = cfg.fb;
    s.fb_bytes = cfg.fb_bytes;
    s.fb_w = cfg.fb_w;
    s.fb_h = cfg.fb_h;
    s.content = ez_content_rect(cfg.fb_w, cfg.fb_h);
    const brc = ezBindPage(s, cfg);
    if (brc != k_ra8_ok) return brc;
    return ezOpenViews(s, cfg);
}

pub export fn ez_zone_hit(s_opt: ?*const EzScene, x: i32, y: i32) callconv(.c) u8 {
    const s = s_opt orelse return k_ez_zone_none;
    if (y < k_ez_status_h) return k_ez_zone_toggle;
    if (!fw_ui_rect_contains(&s.content, x, y)) return k_ez_zone_none;
    const lens = ezLensRect(s.content);
    if (s.lens_on and fw_ui_rect_contains(&lens, x, y)) return k_ez_zone_lens;
    if (x < s.content.x + k_ez_edge_band) return k_ez_zone_pan_left;
    if (x >= (s.content.x + s.content.w) - k_ez_edge_band) return k_ez_zone_pan_right;
    if (y < s.content.y + k_ez_edge_band) return k_ez_zone_pan_up;
    if (y >= (s.content.y + s.content.h) - k_ez_edge_band) return k_ez_zone_pan_down;
    return k_ez_zone_zoom;
}

fn ezApplyPan(s: *EzScene, zone: u8, now_ms: u32) bool {
    const dir: u8 = switch (zone) {
        k_ez_zone_pan_left => k_zoom_pan_left,
        k_ez_zone_pan_right => k_zoom_pan_right,
        k_ez_zone_pan_up => k_zoom_pan_up,
        k_ez_zone_pan_down => k_zoom_pan_down,
        else => return false,
    };
    var before = Ra8UiRect{};
    var after = Ra8UiRect{};
    _ = zoom_view_window(&s.page, &before);
    if (zoom_view_pan_dir(&s.page, dir, now_ms) != k_ra8_ok) return false;
    _ = zoom_view_window(&s.page, &after);
    if (after.x == before.x and after.y == before.y) return false;
    _ = ez_scene_prefetch(s, dir, null);
    return true;
}

pub export fn ez_scene_tap(s_opt: ?*EzScene, x: i32, y: i32, now_ms: u32) callconv(.c) bool {
    const s = s_opt orelse return false;
    const zone = ez_zone_hit(s, x, y);
    if (zone == k_ez_zone_toggle) {
        s.lens_on = !s.lens_on;
        return zoom_view_invalidate(&s.page, now_ms) == k_ra8_ok;
    }
    if (zone == k_ez_zone_lens) {
        const next = zoom_scale_cycle(s.lens.scale, k_ez_lens_scale_min, k_ez_lens_scale_max);
        return zoom_view_set_scale(&s.lens, next, x, y, now_ms) == k_ra8_ok;
    }
    if (zone == k_ez_zone_zoom) {
        const next = zoom_scale_cycle(s.page.scale, k_zoom_scale_min, k_ez_page_scale_max);
        return zoom_view_set_scale(&s.page, next, x, y, now_ms) == k_ra8_ok;
    }
    return ezApplyPan(s, zone, now_ms);
}

fn ezDrawStatus(s: *const EzScene) c_int {
    const rc0 = fw_gfx_rect(0, 0, s.fb_w, k_ez_status_h, k_ez_col_bar, true);
    if (rc0 != k_ra8_ok) return rc0;
    const top = @divTrunc(k_ez_status_h - k_ez_ind_block, 2);
    const pitch = k_ez_ind_block + k_ez_ind_gap;
    var i: i32 = 0;
    while (i < k_ez_page_scale_max) : (i += 1) {
        const colour = if (i < @as(i32, s.page.scale)) k_ez_col_ind else k_ez_col_dim;
        const rc = fw_gfx_rect(top + (i * pitch), top, k_ez_ind_block, k_ez_ind_block, colour, true);
        if (rc != k_ra8_ok) return rc;
    }
    return k_ra8_ok;
}

fn ezDrawLensChrome(lens: Ra8UiRect) c_int {
    var i: i32 = 0;
    while (i < k_ez_lens_border) : (i += 1) {
        const rc = fw_gfx_rect(lens.x + i, lens.y + i, lens.w - (2 * i), lens.h - (2 * i), k_ez_col_lens, false);
        if (rc != k_ra8_ok) return rc;
    }
    return k_ra8_ok;
}

pub export fn ez_scene_render(s_opt: ?*EzScene) callconv(.c) c_int {
    const s = s_opt orelse return k_ra8_err_null_ptr;
    if (s.src.read == null) return k_ra8_err_null_ptr;
    var rc = zoom_view_render(&s.page);
    if (rc != k_ra8_ok) return rc;
    if (s.lens_on) {
        rc = zoom_view_render(&s.lens);
        if (rc != k_ra8_ok) return rc;
        rc = ezDrawLensChrome(ezLensRect(s.content));
        if (rc != k_ra8_ok) return rc;
    }
    return ezDrawStatus(s);
}

fn ezChoosePlan(s: *const EzScene, page_plan: *const ZoomPresent, lens_plan: *const ZoomPresent, out: *EzPresent) void {
    if (page_plan.present) {
        out.rect = s.content;
        out.quality = page_plan.refresh == k_zoom_refresh_quality;
        out.present = true;
        return;
    }
    if (lens_plan.present and s.lens_on) {
        out.rect = ezLensRect(s.content);
        out.quality = lens_plan.refresh == k_zoom_refresh_quality;
        out.present = true;
        return;
    }
    out.present = false;
}

pub export fn ez_scene_present(s_opt: ?*EzScene, out_opt: ?*EzPresent) callconv(.c) c_int {
    const s = s_opt orelse return k_ra8_err_null_ptr;
    const out = out_opt orelse return k_ra8_err_null_ptr;
    var page_plan = ZoomPresent{};
    var lens_plan = ZoomPresent{};
    var rc = zoom_view_present(&s.page, &page_plan);
    if (rc != k_ra8_ok) return rc;
    rc = zoom_view_present(&s.lens, &lens_plan);
    if (rc != k_ra8_ok) return rc;
    ezChoosePlan(s, &page_plan, &lens_plan, out);
    return k_ra8_ok;
}

pub export fn ez_scene_tick(s_opt: ?*EzScene, now_ms: u32) callconv(.c) bool {
    const s = s_opt orelse return false;
    const page_due = zoom_view_tick(&s.page, now_ms);
    const lens_due = zoom_view_tick(&s.lens, now_ms);
    if (page_due) return true;
    if (lens_due) return s.lens_on;
    return false;
}

pub export fn ez_scene_prefetch(s_opt: ?*EzScene, dir: u8, out_warmed: ?*u16) callconv(.c) c_int {
    const s = s_opt orelse return k_ra8_err_null_ptr;
    if (s.tiles.cache == null) return k_ra8_err_null_ptr;
    return zoom_tiles_prefetch(&s.tiles, &s.page, dir, k_ez_prefetch_max, out_warmed);
}

pub export fn ez_fnv1a(buf_opt: ?*const anyopaque, len: u32) callconv(.c) u32 {
    var hash: u32 = k_ez_fnv_offset;
    const buf = buf_opt orelse return hash;
    const bytes: [*]const u8 = @ptrCast(buf);
    for (bytes[0..len]) |b| {
        hash = (hash ^ b) *% k_ez_fnv_prime;
    }
    return hash;
}

fn ezRenderAndHash(s: *EzScene, out_hash: *u32) c_int {
    var rc = ez_scene_render(s);
    if (rc != k_ra8_ok) return rc;
    var plan = EzPresent{};
    rc = ez_scene_present(s, &plan);
    if (rc != k_ra8_ok) return rc;
    out_hash.* = ez_fnv1a(s.fb, s.fb_bytes);
    return k_ra8_ok;
}

fn ezSelftestStages(s: *EzScene, out: *EzSelftest) c_int {
    var rc = ezRenderAndHash(s, &out.crc_1x);
    if (rc != k_ra8_ok) return rc;
    rc = zoom_view_pan_dir(&s.page, k_zoom_pan_right, k_ez_st_t0);
    if (rc != k_ra8_ok) return rc;
    rc = ez_scene_prefetch(s, k_zoom_pan_right, &out.warmed);
    if (rc != k_ra8_ok) return rc;
    rc = ezRenderAndHash(s, &out.crc_pan);
    if (rc != k_ra8_ok) return rc;
    rc = zoom_view_set_scale(&s.page, k_ez_st_scale, k_ez_st_focus_x, k_ez_st_focus_y, k_ez_st_t0);
    if (rc != k_ra8_ok) return rc;
    rc = ezRenderAndHash(s, &out.crc_2x);
    if (rc != k_ra8_ok) return rc;
    s.lens_on = true;
    rc = zoom_view_invalidate(&s.lens, k_ez_st_t0);
    if (rc != k_ra8_ok) return rc;
    rc = zoom_view_invalidate(&s.page, k_ez_st_t0);
    if (rc != k_ra8_ok) return rc;
    return ezRenderAndHash(s, &out.crc_lens);
}

pub export fn ez_scene_selftest(s_opt: ?*EzScene, out_opt: ?*EzSelftest) callconv(.c) c_int {
    const s = s_opt orelse return k_ra8_err_null_ptr;
    const out = out_opt orelse return k_ra8_err_null_ptr;
    const rc = ezSelftestStages(s, out);
    if (rc != k_ra8_ok) return rc;
    return fw_tile_cache_stats(&s.cache, &out.hits, &out.misses, &out.evictions);
}

pub const ez_scene_t = EzScene;
pub const ez_scene_cfg_t = EzSceneCfg;
pub const ez_present_t = EzPresent;
pub const ez_selftest_t = EzSelftest;
