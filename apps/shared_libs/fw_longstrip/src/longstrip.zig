//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zig implementation of `longstrip` (RA8FW-1156): the continuous
//! vertical-scroll engine over a JOF band-tile atlas, importing `jof`,
//! `fw_mem`, and `fw_core` as pure-Zig modules.

const std = @import("std");
const fw_core = @import("fw_core");
const fw_mem = @import("fw_mem");
const jof = @import("fw_jof");
pub const types = @import("longstrip_types.zig");
const ls_h = types;
pub const compositor = @import("compositor.zig");

const s_tag: [*:0]const u8 = "longstrip";

const k_wt_fling_num: i32 = 7;
const k_wt_fling_den: i32 = 8;
const k_wt_tile_x: u16 = 0;
const k_wt_zoom: u16 = 0;

pub const k_longstrip_max_visible_bands: u16 = 4096;
pub const k_longstrip_max_prefetch: u16 = 8;

pub const RealSeams = struct {
    pub fn logError(tag: [*:0]const u8, message: [*:0]const u8) void {
        fw_core.log.emitError(tag, message);
    }

    pub fn jofParse(pread: ls_h.jof_pread_fn, pread_ctx: ?*anyopaque, total_size: u64, out_info: *ls_h.jof_info_t) ls_h.ra8_err_t {
        return jof.parse(pread, pread_ctx, total_size, out_info);
    }

    pub fn jofReadTile(
        pread: ls_h.jof_pread_fn,
        pread_ctx: ?*anyopaque,
        info: *const ls_h.jof_info_t,
        tile_x: u16,
        tile_y: u16,
        scratch: ?[*]u8,
        scratch_cap: u32,
        out_px: [*]u8,
        out_cap: u32,
        out_w: *u16,
        out_h: *u16,
    ) ls_h.ra8_err_t {
        return jof.readTile(pread, pread_ctx, info, tile_x, tile_y, scratch, scratch_cap, out_px, out_cap, out_w, out_h);
    }

    pub fn tileCacheGet(tc: *ls_h.fw_tile_cache_t, key: *const ls_h.ra8_tile_key_t, out_tile: *ls_h.ra8_tile_t) ls_h.ra8_err_t {
        switch (tc.get(key)) {
            .tile => |tile| {
                out_tile.* = tile;
                return ls_h.k_ra8_ok;
            },
            .failed => |err| return err.code(),
        }
    }

    pub fn tileCachePut(tc: *ls_h.fw_tile_cache_t, pixels: [*]const u8) ls_h.ra8_err_t {
        return tc.put(pixels).code();
    }
};

pub fn For(comptime Seams: type) type {
    return struct {
        fn null_check(msg: [*:0]const u8, ptr: anytype) bool {
            if (ptr == null) {
                Seams.logError(s_tag, msg);
                return false;
            }
            return true;
        }

        pub fn tileDecode(
            ctx: ?*anyopaque,
            key: ?*const ls_h.ra8_tile_key_t,
            cell: ?[*]u8,
            cell_bytes: u32,
            out_w: ?*u16,
            out_h: ?*u16,
        ) ls_h.ra8_err_t {
            if (!null_check("decode ctx must not be nullptr", ctx)) return ls_h.k_ra8_err_null_ptr;
            if (!null_check("key must not be nullptr", key)) return ls_h.k_ra8_err_null_ptr;
            if (!null_check("cell must not be nullptr", cell)) return ls_h.k_ra8_err_null_ptr;
            if (!null_check("out_w must not be nullptr", out_w)) return ls_h.k_ra8_err_null_ptr;
            if (!null_check("out_h must not be nullptr", out_h)) return ls_h.k_ra8_err_null_ptr;
            const dc: *ls_h.longstrip_decode_ctx_t = @ptrCast(@alignCast(ctx.?));
            return Seams.jofReadTile(
                dc.pread,
                dc.pread_ctx,
                &dc.info,
                key.?.tile_x,
                key.?.tile_y,
                dc.scratch,
                dc.scratch_cap,
                cell.?,
                cell_bytes,
                out_w.?,
                out_h.?,
            );
        }

        fn internal_bind(wt: *ls_h.longstrip_t, cfg: *const ls_h.longstrip_cfg_t, info: *const ls_h.jof_info_t) void {
            wt.info = info.*;
            wt.canvas_w = @intCast(info.width);
            wt.canvas_h = @intCast(info.height);
            wt.band_h = @intCast(info.tile_h);
            wt.band_count = @intCast(info.tile_rows);
            wt.viewport_w = cfg.viewport_w;
            wt.viewport_h = cfg.viewport_h;
            wt.scroll_y = 0;
            wt.max_scroll = if (info.height > @as(u32, cfg.viewport_h))
                @intCast(info.height - @as(u32, cfg.viewport_h))
            else
                0;
            wt.velocity = 0;
            wt.cache = cfg.cache;
            wt.image_id = cfg.image_id;
            wt.blit = cfg.blit;
            wt.blit_ctx = cfg.blit_ctx;
        }

        fn internal_check_ptrs(wt: ?*const ls_h.longstrip_t, cfg: ?*const ls_h.longstrip_cfg_t) ls_h.ra8_err_t {
            if (!null_check("wt must not be nullptr", wt)) return ls_h.k_ra8_err_null_ptr;
            if (!null_check("cfg must not be nullptr", cfg)) return ls_h.k_ra8_err_null_ptr;
            if (!null_check("cfg->pread must not be nullptr", cfg.?.pread)) return ls_h.k_ra8_err_null_ptr;
            if (!null_check("cfg->cache must not be nullptr", cfg.?.cache)) return ls_h.k_ra8_err_null_ptr;
            if (!null_check("cfg->blit must not be nullptr", cfg.?.blit)) return ls_h.k_ra8_err_null_ptr;
            return ls_h.k_ra8_ok;
        }

        pub fn open(wt: ?*ls_h.longstrip_t, cfg: ?*const ls_h.longstrip_cfg_t) ls_h.ra8_err_t {
            const ptr_err = internal_check_ptrs(wt, cfg);
            if (ptr_err != ls_h.k_ra8_ok) return ptr_err;
            const c = cfg.?;
            if ((c.viewport_w == 0) or (c.viewport_h == 0)) return ls_h.k_ra8_err_invalid_arg;
            var info = std.mem.zeroes(ls_h.jof_info_t);
            const err = Seams.jofParse(c.pread, c.pread_ctx, c.atlas_size, &info);
            if (err != ls_h.k_ra8_ok) return err;
            if ((info.tile_cols != 1) or (info.tile_w != info.width) or (info.tile_h == 0) or (info.tile_rows == 0)) {
                return ls_h.k_ra8_err_not_supported;
            }
            if (info.width == 0 or info.height == 0 or
                info.width > @as(u32, std.math.maxInt(i32)) or
                info.height > @as(u32, std.math.maxInt(i32)) or
                info.tile_h > @as(u32, std.math.maxInt(u16)) or
                info.tile_rows > @as(u32, std.math.maxInt(u16)))
            {
                return ls_h.k_ra8_err_not_supported;
            }
            internal_bind(wt.?, c, &info);
            return ls_h.k_ra8_ok;
        }

        pub fn setViewport(wt: ?*ls_h.longstrip_t, viewport_w: u16, viewport_h: u16) ls_h.ra8_err_t {
            if (!null_check("wt must not be nullptr", wt)) return ls_h.k_ra8_err_null_ptr;
            if ((viewport_w == 0) or (viewport_h == 0)) return ls_h.k_ra8_err_invalid_arg;
            const w = wt.?;
            w.viewport_w = viewport_w;
            w.viewport_h = viewport_h;
            w.max_scroll = if (w.canvas_h > @as(u32, viewport_h))
                @intCast(@min(w.canvas_h - @as(u32, viewport_h), @as(u32, std.math.maxInt(i32))))
            else
                0;
            w.scroll_y = clampScroll(w, w.scroll_y);
            return ls_h.k_ra8_ok;
        }

        pub fn clampScroll(wt: ?*const ls_h.longstrip_t, y: i32) i32 {
            if (wt == null or y <= 0 or wt.?.max_scroll <= 0) return 0;
            if (y >= wt.?.max_scroll) return wt.?.max_scroll;
            return y;
        }

        pub fn bandAtY(wt: ?*const ls_h.longstrip_t, y: u32, out_band: ?*u16) ls_h.ra8_err_t {
            if (!null_check("wt must not be nullptr", wt)) return ls_h.k_ra8_err_null_ptr;
            if (!null_check("out_band must not be nullptr", out_band)) return ls_h.k_ra8_err_null_ptr;
            const w = wt.?;
            if (w.band_h == 0 or w.band_count == 0 or w.canvas_h == 0) return ls_h.k_ra8_err_invalid_arg;
            if (y >= w.canvas_h) return ls_h.k_ra8_err_out_of_range;
            const band_idx = y / @as(u32, w.band_h);
            if (band_idx >= @as(u32, w.band_count)) return ls_h.k_ra8_err_out_of_range;
            out_band.?.* = @intCast(band_idx);
            return ls_h.k_ra8_ok;
        }

        pub fn visibleBands(wt: ?*const ls_h.longstrip_t, scroll_y: i32, out_first: ?*u16, out_last: ?*u16) ls_h.ra8_err_t {
            if (!null_check("wt must not be nullptr", wt)) return ls_h.k_ra8_err_null_ptr;
            if (!null_check("out_first must not be nullptr", out_first)) return ls_h.k_ra8_err_null_ptr;
            if (!null_check("out_last must not be nullptr", out_last)) return ls_h.k_ra8_err_null_ptr;
            const w = wt.?;
            if (w.band_h == 0 or w.band_count == 0 or w.canvas_h == 0 or w.viewport_h == 0) {
                return ls_h.k_ra8_err_invalid_arg;
            }
            const sy: u32 = @intCast(clampScroll(w, scroll_y));
            const max_band: u32 = @as(u32, w.band_count) - 1;
            const first: u16 = @intCast(@min(sy / @as(u32, w.band_h), max_band));
            const bottom_u64: u64 = @min(@as(u64, sy) + @as(u64, w.viewport_h), @as(u64, w.canvas_h));
            const last_u64: u64 = if (bottom_u64 == 0) 0 else (bottom_u64 - 1) / @as(u64, w.band_h);
            const last: u16 = @intCast(@min(last_u64, @as(u64, max_band)));
            out_first.?.* = first;
            out_last.?.* = last;
            return ls_h.k_ra8_ok;
        }

        pub fn scrollBy(wt: ?*ls_h.longstrip_t, delta: i32) ls_h.ra8_err_t {
            if (!null_check("wt must not be nullptr", wt)) return ls_h.k_ra8_err_null_ptr;
            const w = wt.?;
            const wide: i64 = @as(i64, w.scroll_y) + @as(i64, delta);
            const cand: i32 = if (wide < 0) 0 else if (wide > @as(i64, w.max_scroll)) w.max_scroll else @intCast(wide);
            if (cand == 0 or cand == w.max_scroll) w.velocity = 0;
            w.scroll_y = cand;
            return ls_h.k_ra8_ok;
        }

        pub fn fling(wt: ?*ls_h.longstrip_t, v0: i32) ls_h.ra8_err_t {
            if (!null_check("wt must not be nullptr", wt)) return ls_h.k_ra8_err_null_ptr;
            wt.?.velocity = v0;
            return ls_h.k_ra8_ok;
        }

        fn internal_at_top(wt: *const ls_h.longstrip_t) bool {
            return (wt.scroll_y == 0) and (wt.velocity < 0);
        }

        fn internal_at_bottom(wt: *const ls_h.longstrip_t) bool {
            return (wt.scroll_y == wt.max_scroll) and (wt.velocity > 0);
        }

        fn internal_fling_should_stop(wt: *const ls_h.longstrip_t) bool {
            return (wt.velocity == 0) or internal_at_top(wt) or internal_at_bottom(wt);
        }

        pub fn tick(wt: ?*ls_h.longstrip_t) bool {
            if (wt == null) return false;
            const w = wt.?;
            if (w.velocity == 0) return false;
            const wide: i64 = @as(i64, w.scroll_y) + @as(i64, w.velocity);
            w.scroll_y = if (wide < 0) 0 else if (wide > @as(i64, w.max_scroll)) w.max_scroll else @intCast(wide);
            w.velocity = @intCast(@divTrunc(@as(i64, w.velocity) * @as(i64, k_wt_fling_num), @as(i64, k_wt_fling_den)));
            if ((w.velocity == 0) or internal_fling_should_stop(w)) {
                w.velocity = 0;
                return false;
            }
            return true;
        }

        fn internal_warm_band(wt: *ls_h.longstrip_t, band: u16) void {
            var key = std.mem.zeroes(ls_h.ra8_tile_key_t);
            key.image_id = wt.image_id;
            key.tile_x = k_wt_tile_x;
            key.tile_y = band;
            key.zoom = k_wt_zoom;
            var tile = std.mem.zeroes(ls_h.ra8_tile_t);
            const cache = wt.cache orelse return;
            if (Seams.tileCacheGet(cache, &key, &tile) == ls_h.k_ra8_ok) {
                if (tile.pixels) |px| _ = Seams.tileCachePut(cache, px);
            }
        }

        pub fn prefetch(wt: ?*ls_h.longstrip_t, depth: u16) ls_h.ra8_err_t {
            if (!null_check("wt must not be nullptr", wt)) return ls_h.k_ra8_err_null_ptr;
            const w = wt.?;
            var first: u16 = 0;
            var last: u16 = 0;
            const err = visibleBands(w, w.scroll_y, &first, &last);
            if (err != ls_h.k_ra8_ok) return err;
            const cap: u16 = if (depth > k_longstrip_max_prefetch) k_longstrip_max_prefetch else depth;
            const downward: bool = (w.velocity >= 0);
            var i: u16 = 1;
            while (i <= cap) : (i += 1) {
                var target: u16 = 0;
                if (downward) {
                    const t: u32 = @as(u32, last) + @as(u32, i);
                    if (t >= @as(u32, w.band_count)) break;
                    target = @intCast(t);
                } else {
                    if (first < i) break;
                    target = first - i;
                }
                internal_warm_band(w, target);
            }
            return ls_h.k_ra8_ok;
        }

        fn internal_accumulate_coverage(wt: *const ls_h.longstrip_t, dst_y: i32, band_h: u16, stats: *ls_h.longstrip_render_stats_t) void {
            const top: i64 = if (dst_y > 0) @as(i64, dst_y) else 0;
            const vh: i64 = @as(i64, wt.viewport_h);
            const bot: i64 = @min(@as(i64, dst_y) + @as(i64, band_h), vh);
            if (bot > top) stats.covered_rows +|= @intCast(bot - top);
        }

        fn internal_draw_band(wt: *ls_h.longstrip_t, band: u16, dst_x: i32, stats: *ls_h.longstrip_render_stats_t) ls_h.ra8_err_t {
            const blit_fn = wt.blit orelse return ls_h.k_ra8_err_null_ptr;
            var key = std.mem.zeroes(ls_h.ra8_tile_key_t);
            key.image_id = wt.image_id;
            key.tile_x = k_wt_tile_x;
            key.tile_y = band;
            key.zoom = k_wt_zoom;
            var tile = std.mem.zeroes(ls_h.ra8_tile_t);
            const cache = wt.cache orelse return ls_h.k_ra8_err_null_ptr;
            if (Seams.tileCacheGet(cache, &key, &tile) != ls_h.k_ra8_ok) {
                stats.skipped +|= 1;
                return ls_h.k_ra8_ok;
            }
            const dst_y_wide: i64 = @as(i64, @as(u32, band) * @as(u32, wt.band_h)) - @as(i64, wt.scroll_y);
            const dst_y: i32 = @intCast(std.math.clamp(dst_y_wide, std.math.minInt(i32), std.math.maxInt(i32)));
            const berr = blit_fn(wt.blit_ctx, if (tile.pixels) |p| @ptrCast(p) else null, tile.width, tile.height, wt.info.bpp, dst_x, dst_y);
            if (berr == ls_h.k_ra8_ok) {
                stats.bands_drawn +|= 1;
                internal_accumulate_coverage(wt, dst_y, tile.height, stats);
            } else {
                stats.skipped +|= 1;
            }
            const perr = if (tile.pixels) |px| Seams.tileCachePut(cache, px) else ls_h.k_ra8_err_null_ptr;
            return if (berr != ls_h.k_ra8_ok) berr else perr;
        }

        pub fn render(wt: ?*ls_h.longstrip_t, stats: ?*ls_h.longstrip_render_stats_t) ls_h.ra8_err_t {
            if (!null_check("wt must not be nullptr", wt)) return ls_h.k_ra8_err_null_ptr;
            const w = wt.?;
            var local = std.mem.zeroes(ls_h.longstrip_render_stats_t);
            w.scroll_y = clampScroll(w, w.scroll_y);
            var first: u16 = 0;
            var last: u16 = 0;
            var err = visibleBands(w, w.scroll_y, &first, &last);
            if (err != ls_h.k_ra8_ok) return err;
            const dx_wide: i64 = @divTrunc(@as(i64, w.viewport_w) - @as(i64, w.canvas_w), 2);
            const dst_x: i32 = @intCast(std.math.clamp(dx_wide, std.math.minInt(i32), std.math.maxInt(i32)));
            var b: u32 = @as(u32, first);
            while (b <= @as(u32, last)) : (b += 1) {
                err = internal_draw_band(w, @intCast(b), dst_x, &local);
                if (err != ls_h.k_ra8_ok) break;
            }
            if (stats != null) stats.?.* = local;
            return err;
        }
    };
}

pub const impl = For(RealSeams);

pub fn clipBand(dst_x: i32, dst_y: i32, src_w: u16, src_h: u16, view_w: u16, view_h: u16, out: ?*ls_h.longstrip_clip_rect_t) ls_h.ra8_err_t {
    const out_ptr = out orelse return ls_h.k_ra8_err_null_ptr;
    return compositor.clipBand(dst_x, dst_y, src_w, src_h, view_w, view_h, out_ptr);
}

pub fn swBlitRgb565(fb565: ?[*]u16, fb_pitch_px: u16, view_w: u16, view_h: u16, pixels: ?[*]const u8, src_w: u16, src_h: u16, bpp: u8, dst_x: i32, dst_y: i32) ls_h.ra8_err_t {
    const fb = fb565 orelse return ls_h.k_ra8_err_null_ptr;
    const px = pixels orelse return ls_h.k_ra8_err_null_ptr;
    return compositor.swBlitRgb565(fb, fb_pitch_px, view_w, view_h, px, src_w, src_h, bpp, dst_x, dst_y);
}

pub fn targetBlit(target_ctx: ?*anyopaque, pixels: ?[*]const u8, src_w: u16, src_h: u16, bpp: u8, dst_x: i32, dst_y: i32) ls_h.ra8_err_t {
    const ctx = target_ctx orelse return ls_h.k_ra8_err_null_ptr;
    const px = pixels orelse return ls_h.k_ra8_err_null_ptr;
    const target: *const ls_h.longstrip_target_t = @ptrCast(@alignCast(ctx));
    return compositor.targetBlit(target, px, src_w, src_h, bpp, dst_x, dst_y);
}

pub fn targetFill(target: ?*const ls_h.longstrip_target_t, x: i32, y: i32, w: u16, h: u16, argb8888: u32) ls_h.ra8_err_t {
    const t = target orelse return ls_h.k_ra8_err_null_ptr;
    return compositor.targetFill(t, x, y, w, h, argb8888);
}
