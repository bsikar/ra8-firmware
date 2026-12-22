//! DRW + Helium MVE longstrip compositor callbacks for ereader_longstrip.

const k_ra8_ok: u32 = 0;
const k_ra8_err_invalid_arg: u32 = 1;
const k_ra8_drw_writefmt_rgb565: u8 = 1;
const k_ls_drw_poll_budget: u32 = 1000000;
const k_ls_alpha_opaque: u32 = 0xFF000000;

pub const HwBlitFn = ?*const fn (
    ctx: ?*anyopaque,
    pixels: [*]const u8,
    src_w: u16,
    src_h: u16,
    bpp: u8,
    dst_x: i32,
    dst_y: i32,
    view_w: u16,
    view_h: u16,
) callconv(.c) u32;

pub const HwFillFn = ?*const fn (
    ctx: ?*anyopaque,
    x: i32,
    y: i32,
    w: u16,
    h: u16,
    argb8888: u32,
) callconv(.c) u32;

pub const LongstripHwOps = extern struct {
    blit_band: HwBlitFn = null,
    fill_rect: HwFillFn = null,
    ctx: ?*anyopaque = null,
};

pub const LongstripTarget = extern struct {
    fb565: ?[*]u16 = null,
    fb_pitch_px: u16 = 0,
    view_w: u16 = 0,
    view_h: u16 = 0,
    x_off: i32 = 0,
    prefer_hw: bool = false,
    hw: LongstripHwOps = .{},
};

const DrwConfig = extern struct {
    framebuffer_addr: usize = 0,
    pitch_px: u16 = 0,
    format: u8 = 0,
    enable_caches: bool = false,
    enable_buffered_writes: bool = false,
};

const DrwRect = extern struct {
    x: i16 = 0,
    y: i16 = 0,
    width_px: u16 = 0,
    height_px: u16 = 0,
    color_argb8888: u32 = 0,
};

const DrwMveBandBlit = extern struct {
    src_pixels: [*]const u8,
    src_w: u16,
    src_h: u16,
    src_bpp: u8,
    dst_x: i32,
    dst_y: i32,
    view_w: u16,
    view_h: u16,
    stage_565: [*]u16,
    stage_cap_px: u32,
    stage_tex_addr: u32 = 0,
    src_tex_addr: u32 = 0,
    fb_ptr: [*]u16,
    fb_pitch_px: u16,
    poll_budget: u32,
};

comptime {
    if (@sizeOf(LongstripHwOps) != 12) @compileError("LongstripHwOps size mismatch");
    if (@sizeOf(LongstripTarget) != 32) @compileError("LongstripTarget size mismatch");
    if (@sizeOf(DrwConfig) != 12) @compileError("DrwConfig size mismatch");
}

inline fn ra8_cache_dcache_clean_invalidate_by_addr(addr: *const anyopaque, size: u32) u32 {
    const Abi = struct {
        extern fn ra8_cache_dcache_clean_invalidate_by_addr(addr: *const anyopaque, size: u32) callconv(.c) u16;
    };
    return @intCast(Abi.ra8_cache_dcache_clean_invalidate_by_addr(addr, size));
}
inline fn ra8_cache_dcache_invalidate_by_addr(addr: *const anyopaque, size: u32) u32 {
    const Abi = struct {
        extern fn ra8_cache_dcache_invalidate_by_addr(addr: *const anyopaque, size: u32) callconv(.c) u16;
    };
    return @intCast(Abi.ra8_cache_dcache_invalidate_by_addr(addr, size));
}
inline fn ra8_drw_mve_blit_band(blit: *const DrwMveBandBlit) u32 {
    const Abi = struct {
        extern fn ra8_drw_mve_blit_band(blit: *const DrwMveBandBlit) callconv(.c) u16;
    };
    return @intCast(Abi.ra8_drw_mve_blit_band(blit));
}
inline fn ra8_drw_fill_rect(rect: *const DrwRect) u32 {
    const Abi = struct {
        extern fn ra8_drw_fill_rect(rect: *const DrwRect) callconv(.c) u16;
    };
    return @intCast(Abi.ra8_drw_fill_rect(rect));
}
inline fn ra8_drw_wait_idle(poll_budget: u32) u32 {
    const Abi = struct {
        extern fn ra8_drw_wait_idle(poll_budget: u32) callconv(.c) u16;
    };
    return @intCast(Abi.ra8_drw_wait_idle(poll_budget));
}
inline fn ra8_drw_init(cfg: *const DrwConfig) u32 {
    const Abi = struct {
        extern fn ra8_drw_init(cfg: *const DrwConfig) callconv(.c) u16;
    };
    return @intCast(Abi.ra8_drw_init(cfg));
}

var s_fb565: ?[*]u16 = null;
var s_stage_565: ?[*]u16 = null;
var s_stage_cap: u32 = 0;
var s_pitch_px: u16 = 0;
var s_target: LongstripTarget = .{};

fn syncFbRect(x: i32, y: i32, w: u16, h: u16, clean_before: bool) void {
    const fb = s_fb565 orelse return;
    const row_bytes: u32 = @as(u32, w) * @sizeOf(u16);
    if (x == 0 and w == s_pitch_px) {
        const start: usize = @intCast(@as(i64, y) * @as(i64, s_pitch_px));
        const total: u32 = @as(u32, h) * row_bytes;
        if (clean_before) {
            _ = ra8_cache_dcache_clean_invalidate_by_addr(&fb[start], total);
        } else {
            _ = ra8_cache_dcache_invalidate_by_addr(&fb[start], total);
        }
        return;
    }
    for (0..h) |r| {
        const row_y: i64 = @as(i64, y) + @as(i64, @intCast(r));
        const off: usize = @intCast(row_y * @as(i64, s_pitch_px) + @as(i64, x));
        if (clean_before) {
            _ = ra8_cache_dcache_clean_invalidate_by_addr(&fb[off], row_bytes);
        } else {
            _ = ra8_cache_dcache_invalidate_by_addr(&fb[off], row_bytes);
        }
    }
}

fn hwBlitBand(
    ctx: ?*anyopaque,
    pixels: [*]const u8,
    src_w: u16,
    src_h: u16,
    bpp: u8,
    dst_x: i32,
    dst_y: i32,
    view_w: u16,
    view_h: u16,
) callconv(.c) u32 {
    _ = ctx;
    const job: DrwMveBandBlit = .{
        .src_pixels = pixels,
        .src_w = src_w,
        .src_h = src_h,
        .src_bpp = bpp,
        .dst_x = dst_x,
        .dst_y = dst_y,
        .view_w = view_w,
        .view_h = view_h,
        .stage_565 = s_stage_565.?,
        .stage_cap_px = s_stage_cap,
        .fb_ptr = s_fb565.?,
        .fb_pitch_px = s_pitch_px,
        .poll_budget = k_ls_drw_poll_budget,
    };
    return ra8_drw_mve_blit_band(&job);
}

fn hwFillRect(
    ctx: ?*anyopaque,
    x: i32,
    y: i32,
    w: u16,
    h: u16,
    argb8888: u32,
) callconv(.c) u32 {
    _ = ctx;
    const rect: DrwRect = .{
        .x = @intCast(x),
        .y = @intCast(y),
        .width_px = w,
        .height_px = h,
        .color_argb8888 = k_ls_alpha_opaque | argb8888,
    };
    syncFbRect(x, y, w, h, true);
    var rc = ra8_drw_fill_rect(&rect);
    if (rc == k_ra8_ok) {
        rc = ra8_drw_wait_idle(k_ls_drw_poll_budget);
    }
    syncFbRect(x, y, w, h, false);
    return rc;
}

pub fn init(
    fb565: [*]u16,
    view_w: u16,
    view_h: u16,
    stage_565: [*]u16,
    stage_cap: u32,
) u32 {
    if (view_w == 0 or view_h == 0 or stage_cap < view_w) {
        return k_ra8_err_invalid_arg;
    }
    s_fb565 = fb565;
    s_stage_565 = stage_565;
    s_stage_cap = stage_cap;
    s_pitch_px = view_w;
    s_target = .{
        .fb565 = fb565,
        .fb_pitch_px = view_w,
        .view_w = view_w,
        .view_h = view_h,
        .x_off = 0,
        .prefer_hw = true,
        .hw = .{
            .blit_band = hwBlitBand,
            .fill_rect = hwFillRect,
            .ctx = null,
        },
    };
    const cfg: DrwConfig = .{
        .framebuffer_addr = @intFromPtr(fb565),
        .pitch_px = view_w,
        .format = k_ra8_drw_writefmt_rgb565,
        .enable_caches = false,
        .enable_buffered_writes = false,
    };
    return ra8_drw_init(&cfg);
}

pub fn target() *LongstripTarget {
    return &s_target;
}
