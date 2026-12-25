//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! NSC veneers for the Secure-owned 2D Drawing Engine (DRW).

const std = @import("std");
const abi = @import("internal/types.zig");
const cmse = @import("internal/cmse.zig");

const s_tag: [*:0]const u8 = "NSCDRW";
const k_nsc_drw_poll_budget: u32 = 1_000_000;
const k_nsc_drw_max_dim_px: u16 = 1024;
const k_nsc_drw_align_mask: usize = 3;

const k_ra8_drw_writefmt_a8: u8 = 0;
const k_ra8_drw_writefmt_rgb565: u8 = 1;
const k_ra8_drw_writefmt_argb8888: u8 = 2;
const k_ra8_drw_writefmt_argb4444: u8 = 3;
const k_ra8_drw_min_dim_px: u16 = 1;
const k_ra8_drw_max_width_px: u16 = 1024;
const k_ra8_drw_max_height_px: u16 = 1024;

const NscDrwState = struct {
    fb_addr: usize = 0,
    pitch_px: u16 = 0,
    height_px: u16 = 0,
    bpp: u8 = 0,
    ready: bool = false,
};

var s_drw_state: NscDrwState = .{};

const hal_abi = @import("ra8_hal").abi;
fn ra8_drw_init(cfg: *const abi.DrwConfig) abi.Err {
    return hal_abi.ra8_drw_init(cfg);
}
fn ra8_drw_fill_rect(rect: *const abi.DrwRect) abi.Err {
    return hal_abi.ra8_drw_fill_rect(rect);
}
const ra8_drw_wait_idle = hal_abi.ra8_drw_wait_idle;
const ra8_drw_deinit = hal_abi.ra8_drw_deinit;
const ra8_cache_dcache_clean_invalidate_by_addr = hal_abi.ra8_cache_dcache_clean_invalidate_by_addr;
const ra8_cache_dcache_invalidate_by_addr = hal_abi.ra8_cache_dcache_invalidate_by_addr;

fn writefmtBpp(fmt: u8) u8 {
    return switch (fmt) {
        k_ra8_drw_writefmt_a8 => 1,
        k_ra8_drw_writefmt_rgb565, k_ra8_drw_writefmt_argb4444 => 2,
        k_ra8_drw_writefmt_argb8888 => 4,
        else => 0,
    };
}

fn rectInSurface(x: i16, y: i16, w: u16, h: u16) bool {
    if (w < k_ra8_drw_min_dim_px or h < k_ra8_drw_min_dim_px or
        w > k_ra8_drw_max_width_px or h > k_ra8_drw_max_height_px)
    {
        return false;
    }
    const x_u32 = std.math.cast(u32, x) orelse return false;
    const y_u32 = std.math.cast(u32, y) orelse return false;
    const x_end: u32 = x_u32 + @as(u32, w);
    const y_end: u32 = y_u32 + @as(u32, h);
    return x_end <= s_drw_state.pitch_px and y_end <= s_drw_state.height_px;
}

fn syncFbRect(rect: *const abi.DrwRect, clean_before: bool) abi.Err {
    const row_bytes: u32 = @as(u32, rect.width_px) * @as(u32, s_drw_state.bpp);
    const pitch_b: usize = @as(usize, s_drw_state.pitch_px) * @as(usize, s_drw_state.bpp);
    const y_usize = std.math.cast(usize, rect.y) orelse return abi.k_ra8_err_invalid_arg;
    const x_usize = std.math.cast(usize, rect.x) orelse return abi.k_ra8_err_invalid_arg;

    if (rect.x == 0 and rect.width_px == s_drw_state.pitch_px) {
        const y_off = std.math.mul(usize, y_usize, pitch_b) catch return abi.k_ra8_err_invalid_arg;
        const start = std.math.add(usize, s_drw_state.fb_addr, y_off) catch return abi.k_ra8_err_invalid_arg;
        const total = std.math.mul(u32, @as(u32, rect.height_px), row_bytes) catch return abi.k_ra8_err_invalid_arg;
        const ptr: *const anyopaque = @ptrFromInt(start);
        return if (clean_before)
            ra8_cache_dcache_clean_invalidate_by_addr(ptr, total)
        else
            ra8_cache_dcache_invalidate_by_addr(ptr, total);
    }

    var r: u16 = 0;
    while (r < rect.height_px) : (r += 1) {
        const row_idx = std.math.add(usize, y_usize, @as(usize, r)) catch return abi.k_ra8_err_invalid_arg;
        const row_off = std.math.mul(usize, row_idx, pitch_b) catch return abi.k_ra8_err_invalid_arg;
        const col_off = std.math.mul(usize, x_usize, @as(usize, s_drw_state.bpp)) catch return abi.k_ra8_err_invalid_arg;
        const row_base = std.math.add(usize, s_drw_state.fb_addr, row_off) catch return abi.k_ra8_err_invalid_arg;
        const row_addr = std.math.add(usize, row_base, col_off) catch return abi.k_ra8_err_invalid_arg;
        const ptr: *const anyopaque = @ptrFromInt(row_addr);
        const rc = if (clean_before)
            ra8_cache_dcache_clean_invalidate_by_addr(ptr, row_bytes)
        else
            ra8_cache_dcache_invalidate_by_addr(ptr, row_bytes);
        if (rc != abi.k_ra8_ok) return rc;
    }
    return abi.k_ra8_ok;
}

fn drwInit(cfg: ?*const abi.DrwConfig, height_px: u16) callconv(.c) abi.Err {
    const cfg_ptr = cfg orelse {
        abi.ra8_log_emit_error(s_tag, "drw_init: cfg");
        return abi.k_ra8_err_null_ptr;
    };
    if (!cmse.nsRangeR(cfg_ptr, @sizeOf(abi.DrwConfig))) return abi.k_ra8_err_invalid_arg;

    const local_cfg = cfg_ptr.*;
    if (local_cfg.framebuffer_addr == 0) return abi.k_ra8_err_null_ptr;
    const bpp = writefmtBpp(local_cfg.format);
    if (bpp == 0 or local_cfg.pitch_px == 0 or height_px == 0 or
        local_cfg.pitch_px > k_nsc_drw_max_dim_px or
        height_px > k_nsc_drw_max_dim_px or
        (local_cfg.framebuffer_addr & k_nsc_drw_align_mask) != 0)
    {
        return abi.k_ra8_err_invalid_arg;
    }

    const fb_bytes_wide: u64 = @as(u64, local_cfg.pitch_px) * @as(u64, height_px) * @as(u64, bpp);
    const fb_bytes_u32 = std.math.cast(u32, fb_bytes_wide) orelse return abi.k_ra8_err_invalid_arg;
    if (fb_bytes_u32 == 0) {
        return abi.k_ra8_err_invalid_arg;
    }
    if (!cmse.nsRangeRW(@ptrFromInt(local_cfg.framebuffer_addr), fb_bytes_u32)) {
        return abi.k_ra8_err_invalid_arg;
    }

    const err = ra8_drw_init(&local_cfg);
    if (err != abi.k_ra8_ok) {
        s_drw_state = .{};
        return err;
    }

    s_drw_state = .{
        .fb_addr = local_cfg.framebuffer_addr,
        .pitch_px = local_cfg.pitch_px,
        .height_px = height_px,
        .bpp = bpp,
        .ready = true,
    };
    return abi.k_ra8_ok;
}

fn drwFillRect(rect: ?*const abi.DrwRect) callconv(.c) abi.Err {
    const rect_ptr = rect orelse {
        abi.ra8_log_emit_error(s_tag, "drw_fill: rect");
        return abi.k_ra8_err_null_ptr;
    };
    if (!s_drw_state.ready) return abi.k_ra8_err_not_initialized;
    if (!cmse.nsRangeR(rect_ptr, @sizeOf(abi.DrwRect))) return abi.k_ra8_err_invalid_arg;

    const local_rect = rect_ptr.*;
    if (!rectInSurface(local_rect.x, local_rect.y, local_rect.width_px, local_rect.height_px)) {
        return abi.k_ra8_err_invalid_arg;
    }

    var rc = syncFbRect(&local_rect, true);
    if (rc != abi.k_ra8_ok) return rc;
    rc = ra8_drw_fill_rect(&local_rect);
    if (rc == abi.k_ra8_ok) {
        rc = ra8_drw_wait_idle(k_nsc_drw_poll_budget);
    }
    const inv_rc = syncFbRect(&local_rect, false);
    return if (rc != abi.k_ra8_ok) rc else inv_rc;
}

fn drwDeinit() callconv(.c) abi.Err {
    s_drw_state = .{};
    return ra8_drw_deinit();
}

comptime {
    cmse.exportVeneer("ra8_nsc_drw_init", &drwInit, .u16_err);
    cmse.exportVeneer("ra8_nsc_drw_fill_rect", &drwFillRect, .u16_err);
    cmse.exportVeneer("ra8_nsc_drw_deinit", &drwDeinit, .u16_err);
}
