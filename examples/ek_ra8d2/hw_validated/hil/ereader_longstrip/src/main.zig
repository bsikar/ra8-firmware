//! Viewable continuous vertical-scroll (longstrip / manhwa) reader.

const std = @import("std");
const drw_target = @import("ls_drw_target.zig");

const k_ra8_ok: u32 = 0;
const k_ra8_err_out_of_range: u32 = 3;
const k_jof_codec_raw: u8 = 0;

const k_ra8_board_led_blue: u8 = 0;
const k_ra8_board_led_red: u8 = 2;
const k_ra8_board_sw1: u8 = 0;
const k_ra8_board_sw2: u8 = 1;
const k_ra8_board_sw_pressed: u8 = 1;
const k_ra8_board_bringup_led1: u32 = 1;
const k_ra8_board_bringup_led3: u32 = 4;
const k_ra8_touch_irq_pin_unset: u8 = 32;

const k_display_pixfmt_rgb565: u8 = 0;
const k_display_pixfmt_rgb888: u8 = 1;
const k_display_refresh_quality: u8 = 1;
const k_ra8_gfx_format_rgb565: u8 = 2;
const k_ra8_gfx_format_rgb888: u8 = 3;
const k_ra8_err_not_supported: u32 = 7;
const k_ra8_err_invalid_arg: u32 = 1;

const k_panel_width_px: u16 = 1024;
const k_panel_height_px: u16 = 600;
const k_ls_view_w: u16 = k_panel_width_px;
const k_ls_view_h: u16 = k_panel_height_px;
const k_ls_band_h: u16 = 280;
const k_ls_bands: u32 = 16;
const k_ls_status_h: u16 = 40;
const k_ls_rail_w: u16 = 12;
const k_ls_text_pad: i32 = 16;
const k_ls_glyph_h: u16 = 16;
const k_ls_settle_ms: u32 = 500;
const k_ls_frame_ms: u32 = 20;
const k_ls_led_every: u32 = 16;

const k_ls_canvas_w: u32 = k_panel_width_px;
const k_ls_canvas_h: u32 = k_ls_bands * k_ls_band_h;
const k_ls_bpp: u8 = 3;
const k_ls_band_bytes: u32 = @as(u32, k_panel_width_px) * k_ls_band_h * 3;
const k_ls_cells: usize = 6;
const k_ls_buckets: usize = 16;
const k_ls_image_id: u32 = 1;
const k_ls_scroll_page: i32 = (@as(i32, k_panel_height_px) * 9) / 10;

const k_ls_hdr_bytes: u32 = 32;
const k_ls_ftr_bytes: u32 = 16;
const k_ls_idx_entry: u32 = 8;
const k_ls_ftr_magic_off: u32 = 12;
const k_ls_atlas_total: usize = k_ls_hdr_bytes + (k_ls_bands * k_ls_idx_entry) + k_ls_ftr_bytes;

const k_ls_grad_lo: u32 = 55;
const k_ls_grad_span: u32 = 45;
const k_ls_pct_full: u32 = 100;
const k_ls_seam_h: u32 = 6;
const k_ls_seam_level: u8 = 0xF0;

const k_ls_zone_top: i32 = k_panel_height_px / 3;
const k_ls_zone_mid: i32 = (@as(i32, k_panel_height_px) * 2) / 3;

const k_ls_col_bg: u32 = 0x0A0A12;
const k_ls_col_status_bg: u32 = 0x101826;
const k_ls_col_text: u32 = 0xF0F4FF;
const k_ls_col_text_dim: u32 = 0x8FA0C0;
const k_ls_col_rail_bg: u32 = 0x263042;
const k_ls_col_rail_thumb: u32 = 0xF5C542;
const k_ls_rail_min_thumb: i32 = 32;

const k_ls_uart_baud: u32 = 115200;
const k_ls_fnv_offset: u32 = 2166136261;
const k_ls_fnv_prime: u32 = 16777619;
const k_ls_touch_max_points: u8 = 1;

const k_ls_palette = [_]u32{
    0xE6194B, 0xF58231, 0xFFE119, 0xBFEF45,
    0x3CB44B, 0x42D4F4, 0x4363D8, 0x911EB4,
    0xF032E6, 0xFABEBE, 0x469990, 0x9A6324,
    0x800000, 0x808000, 0x000075, 0xA9A9A9,
};

const BringupCfg = extern struct {
    console_baud: u32 = 0,
    leds_mask: u32 = 0,
    enable_interrupts: bool = false,
};

const BringupOut = extern struct {
    cpuclk0_hz: u32 = 0,
    pclka_hz: u32 = 0,
};

const GlcdcTiming = extern struct {
    h_active: u16 = 1024,
    h_front: u16 = 160,
    h_back: u16 = 160,
    h_sync: u16 = 4,
    v_active: u16 = 600,
    v_front: u16 = 12,
    v_back: u16 = 23,
    v_sync: u16 = 3,
};

const DisplayCfg = extern struct {
    iface: *const anyopaque,
    framebuffer: *anyopaque,
    framebuffer_bytes: u32,
    width_px: u16,
    height_px: u16,
    pixfmt: u8,
    panel_timing: ?*const anyopaque,
};

const DisplayFb = extern struct {
    pixels: ?*anyopaque = null,
    width_px: u16 = 0,
    height_px: u16 = 0,
    stride_bytes: u32 = 0,
    pixfmt: u8 = 0,
};

const DisplayRect = extern struct {
    x: u16 = 0,
    y: u16 = 0,
    w: u16 = 0,
    h: u16 = 0,
};

const GfxSurface = extern struct {
    pixels: ?*anyopaque,
    w: u16,
    h: u16,
    stride_bytes: u32,
    fmt: u8,
};

const BoardTouchCfg = extern struct {
    max_points: u8 = 1,
    irq_pin: u8 = 32,
};

const TouchPoint = extern struct {
    x: u16 = 0,
    y: u16 = 0,
    track_id: u8 = 0,
    pressure: u8 = 0,
};

const KeycacheCell = extern struct {
    prev: i32 = 0,
    next: i32 = 0,
    hash_next: i32 = 0,
    pin_count: u16 = 0,
    seg: u8 = 0,
    valid: u8 = 0,
};

const TileKey = extern struct {
    image_id: u32 = 0,
    tile_x: u16 = 0,
    tile_y: u16 = 0,
    zoom: u16 = 0,
    reserved: u16 = 0,
};

const TileDims = extern struct {
    w: u16 = 0,
    h: u16 = 0,
};

const TileDecodeFn = ?*const fn (
    ctx: ?*anyopaque,
    key: *const TileKey,
    cell: [*]u8,
    cell_bytes: u32,
    out_w: *u16,
    out_h: *u16,
) callconv(.c) u32;

const TileCacheCfg = extern struct {
    cell_mem: [*]u8,
    cell_bytes: u32,
    cell_count: u32,
    meta: [*]KeycacheCell,
    keys: [*]TileKey,
    dims: [*]TileDims,
    buckets: [*]i32,
    bucket_count: u32,
    decode: TileDecodeFn,
    decode_ctx: ?*anyopaque,
};

const TileCache = extern struct {
    opaque_bytes: [104]u8 align(4) = @splat(0),
};

const JofMemstore = extern struct {
    buf: [*]u8 = undefined,
    cap: usize = 0,
    len: usize = 0,
};

const PreadFn = ?*const fn (
    ctx: ?*anyopaque,
    offset: u64,
    buf: [*]u8,
    len: usize,
    got: *usize,
) callconv(.c) u32;

const BlitFn = ?*const fn (
    ctx: ?*anyopaque,
    pixels: [*]const u8,
    src_w: u16,
    src_h: u16,
    bpp: u8,
    dst_x: i32,
    dst_y: i32,
) callconv(.c) u32;

const LongstripCfg = extern struct {
    pread: PreadFn,
    pread_ctx: ?*anyopaque,
    atlas_size: u64,
    cache: *TileCache,
    image_id: u32,
    viewport_w: u16,
    viewport_h: u16,
    blit: BlitFn,
    blit_ctx: ?*anyopaque,
};

const JofInfo = extern struct {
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

const Longstrip = extern struct {
    info: JofInfo = .{},
    canvas_w: u32 = 0,
    canvas_h: u32 = 0,
    band_h: u16 = 0,
    band_count: u16 = 0,
    viewport_w: u16 = 0,
    viewport_h: u16 = 0,
    scroll_y: i32 = 0,
    max_scroll: i32 = 0,
    velocity: i32 = 0,
    cache: ?*TileCache = null,
    image_id: u32 = 0,
    blit: BlitFn = null,
    blit_ctx: ?*anyopaque = null,
};

const LongstripRenderStats = extern struct {
    bands_drawn: u16 = 0,
    skipped: u16 = 0,
    covered_rows: u32 = 0,
};

const PaintCtx = struct {
    width: u32 = 0,
    canvas_h: u32 = 0,
    band_h: u16 = 0,
    bpp: u8 = 0,
};

comptime {
    if (@sizeOf(TileCache) != 104) @compileError("TileCache size mismatch");
    if (@sizeOf(Longstrip) != 72) @compileError("Longstrip size mismatch");
    if (@offsetOf(Longstrip, "band_count") != 38) @compileError("Longstrip.band_count offset");
    if (@offsetOf(Longstrip, "scroll_y") != 44) @compileError("Longstrip.scroll_y offset");
    if (@sizeOf(LongstripCfg) != 40) @compileError("LongstripCfg size mismatch");
}

extern const k_display_backend_lcd_ra8_glcdc: anyopaque;
extern const fw_gfx_font_8x16: anyopaque;

extern fn ra8_board_bringup(cfg: *const BringupCfg, out: *BringupOut) u32;
extern fn ra8_board_uart_console_write(data: [*]const u8, len: usize) u32;
extern fn ra8_board_led_on(led: u8) u32;
extern fn ra8_board_led_toggle(led: u8) u32;
extern fn ra8_board_touch_open(cfg: *const BoardTouchCfg) u32;
inline fn ra8_touch_read(out_points: [*]TouchPoint, max_count: u8, got_count: *u8) u32 {
    const Abi = struct {
        extern fn ra8_touch_read(out_points: [*]TouchPoint, max_count: u8, got_count: *u8) callconv(.c) u16;
    };
    return @intCast(Abi.ra8_touch_read(out_points, max_count, got_count));
}
extern fn ra8_board_sw_init(sw: u8) u32;
extern fn ra8_board_sw_read(sw: u8, out_pressed: *u8) u32;
inline fn ra8_sdramc_init() u32 {
    const Abi = struct {
        extern fn ra8_sdramc_init() callconv(.c) u16;
    };
    return @intCast(Abi.ra8_sdramc_init());
}
extern fn ra8_delay_ms(ms: u32) void;
inline fn display_init(cfg: *const DisplayCfg, out_handle: *?*anyopaque) u32 {
    const Abi = struct {
        extern fn display_init(cfg: *const DisplayCfg, out_handle: *?*anyopaque) callconv(.c) u16;
    };
    return @intCast(Abi.display_init(cfg, out_handle));
}
inline fn display_get_framebuffer(d: *const anyopaque, out: *DisplayFb) u32 {
    const Abi = struct {
        extern fn display_get_framebuffer(d: *const anyopaque, out: *DisplayFb) callconv(.c) u16;
    };
    return @intCast(Abi.display_get_framebuffer(d, out));
}
inline fn display_flush(d: *const anyopaque, rect: DisplayRect, hint: u8) u32 {
    const Abi = struct {
        extern fn display_flush(d: *const anyopaque, rect: DisplayRect, hint: u8) callconv(.c) u16;
    };
    return @intCast(Abi.display_flush(d, rect, hint));
}
extern fn display_full_rect(d: *const anyopaque) DisplayRect;
inline fn fw_gfx_init_surface(s: *const GfxSurface) u32 {
    const Abi = struct {
        extern fn fw_gfx_init_surface(s: *const GfxSurface) callconv(.c) u16;
    };
    return @intCast(Abi.fw_gfx_init_surface(s));
}
inline fn fw_gfx_reset_clip() u32 {
    const Abi = struct {
        extern fn fw_gfx_reset_clip() callconv(.c) u16;
    };
    return @intCast(Abi.fw_gfx_reset_clip());
}
inline fn fw_gfx_text_out(x: i32, y: i32, str: [*:0]const u8, font: *const anyopaque, fg: u32, bg: u32) u32 {
    const Abi = struct {
        extern fn fw_gfx_text_out(x: i32, y: i32, str: [*:0]const u8, font: *const anyopaque, fg: u32, bg: u32) callconv(.c) u16;
    };
    return @intCast(Abi.fw_gfx_text_out(x, y, str, font, fg, bg));
}
inline fn fw_gfx_text_size(str: [*:0]const u8, font: *const anyopaque, out_w: *u32, out_h: *u32) u32 {
    const Abi = struct {
        extern fn fw_gfx_text_size(str: [*:0]const u8, font: *const anyopaque, out_w: *u32, out_h: *u32) callconv(.c) u16;
    };
    return @intCast(Abi.fw_gfx_text_size(str, font, out_w, out_h));
}
fn jof_memstore_pread(ctx: ?*anyopaque, offset: u64, buf: [*]u8, len: usize, got: *usize) callconv(.c) u32 {
    const Abi = struct {
        extern fn jof_memstore_pread(ctx: ?*anyopaque, offset: u64, buf: [*]u8, len: usize, got: *usize) callconv(.c) u16;
    };
    return @intCast(Abi.jof_memstore_pread(ctx, offset, buf, len, got));
}
inline fn fw_tile_cache_init(tc: *TileCache, cfg: *const TileCacheCfg) u32 {
    const Abi = struct {
        extern fn fw_tile_cache_init(tc: *TileCache, cfg: *const TileCacheCfg) callconv(.c) u16;
    };
    return @intCast(Abi.fw_tile_cache_init(tc, cfg));
}
inline fn longstrip_open(wt: *Longstrip, cfg: *const LongstripCfg) u32 {
    const Abi = struct {
        extern fn longstrip_open(wt: *Longstrip, cfg: *const LongstripCfg) callconv(.c) u16;
    };
    return @intCast(Abi.longstrip_open(wt, cfg));
}
inline fn longstrip_scroll_by(wt: *Longstrip, delta: i32) u32 {
    const Abi = struct {
        extern fn longstrip_scroll_by(wt: *Longstrip, delta: i32) callconv(.c) u16;
    };
    return @intCast(Abi.longstrip_scroll_by(wt, delta));
}
inline fn longstrip_render(wt: *Longstrip, stats: *LongstripRenderStats) u32 {
    const Abi = struct {
        extern fn longstrip_render(wt: *Longstrip, stats: *LongstripRenderStats) callconv(.c) u16;
    };
    return @intCast(Abi.longstrip_render(wt, stats));
}
extern fn longstrip_target_blit(
    target_ctx: ?*anyopaque,
    pixels: [*]const u8,
    src_w: u16,
    src_h: u16,
    bpp: u8,
    dst_x: i32,
    dst_y: i32,
) u32;
extern fn longstrip_target_fill(
    target: *const drw_target.LongstripTarget,
    x: i32,
    y: i32,
    w: u16,
    h: u16,
    argb8888: u32,
) u32;

var s_framebuffer: [@as(usize, k_ls_view_h) * k_ls_view_w]u16 align(64) linksection(".sdram_data") = undefined;
var s_cells: [k_ls_cells * k_ls_band_bytes]u8 linksection(".sdram_data") = undefined;
var s_drw_stage_565: [@as(usize, k_ls_view_w) * k_ls_band_h]u16 align(32) linksection(".sdram_data") = undefined;

var s_atlas: [k_ls_atlas_total]u8 = undefined;
var s_keys: [k_ls_cells]TileKey = undefined;
var s_dims: [k_ls_cells]TileDims = undefined;
var s_meta: [k_ls_cells]KeycacheCell = undefined;
var s_buckets: [k_ls_buckets]i32 = undefined;

var s_store: JofMemstore = .{};
var s_cache: TileCache = .{};
var s_strip: Longstrip = .{};
var s_paint: PaintCtx = .{};

const s_panel_timing: GlcdcTiming = .{};
var s_display: ?*anyopaque = null;
var s_fb: DisplayFb = .{};
var s_chrome: bool = true;
var s_last_skipped: u16 = 0;
var s_was_sw1: bool = false;
var s_was_sw2: bool = false;

export var g_ls_loop_ticks: u32 = 0;
export var g_ls_scroll_y: u32 = 0;
export var g_ls_redraws: u32 = 0;
export var g_ls_frame_crc: u32 = 0;

fn print(msg: []const u8) void {
    _ = ra8_board_uart_console_write(msg.ptr, msg.len);
}

fn printHex(value: u32) void {
    var buf: [8]u8 = undefined;
    for (0..8) |i| {
        const shift: u5 = @intCast((7 - i) * 4);
        const nib: u8 = @intCast((value >> shift) & 0x0F);
        buf[i] = if (nib < 10) ('0' + nib) else ('A' + (nib - 10));
    }
    print(&buf);
}

fn printUint(v_in: u32) void {
    var buf: [10]u8 = undefined;
    var n: usize = 0;
    var v = v_in;
    if (v == 0) {
        buf[0] = '0';
        n = 1;
    }
    while (v > 0 and n < 10) {
        buf[n] = @intCast('0' + (v % 10));
        n += 1;
        v /= 10;
    }
    var i: usize = 0;
    while (i < n) : (i += 1) {
        print(buf[n - 1 - i ..][0..1]);
    }
}

fn utoa(buf: *[11]u8, v_in: u32) [*:0]const u8 {
    var tmp: [10]u8 = undefined;
    var n: usize = 0;
    var v = v_in;
    if (v == 0) {
        tmp[0] = '0';
        n = 1;
    }
    while (v > 0 and n < 10) {
        tmp[n] = @intCast('0' + (v % 10));
        n += 1;
        v /= 10;
    }
    for (0..n) |i| {
        buf[i] = tmp[n - 1 - i];
    }
    buf[n] = 0;
    return @ptrCast(buf);
}

fn panicHalt() noreturn {
    _ = ra8_board_led_on(k_ra8_board_led_red);
    while (true) {
        asm volatile ("wfi");
    }
}

fn displayBindGfx(fb: *const DisplayFb) u32 {
    if (fb.pixels == null) return 2;
    const gfx_fmt: u8 = switch (fb.pixfmt) {
        k_display_pixfmt_rgb565 => k_ra8_gfx_format_rgb565,
        k_display_pixfmt_rgb888 => k_ra8_gfx_format_rgb888,
        2, 3 => return k_ra8_err_not_supported,
        else => return k_ra8_err_invalid_arg,
    };
    const surf: GfxSurface = .{
        .pixels = fb.pixels,
        .w = fb.width_px,
        .h = fb.height_px,
        .stride_bytes = fb.stride_bytes,
        .fmt = gfx_fmt,
    };
    return fw_gfx_init_surface(&surf);
}

fn putU16(p: [*]u8, v: u16) void {
    p[0] = @truncate(v);
    p[1] = @truncate(v >> 8);
}

fn putU32(p: [*]u8, v: u32) void {
    p[0] = @truncate(v);
    p[1] = @truncate(v >> 8);
    p[2] = @truncate(v >> 16);
    p[3] = @truncate(v >> 24);
}

fn buildAtlas() u32 {
    @memset(s_atlas[0..k_ls_hdr_bytes], 0);
    s_atlas[0] = 'J';
    s_atlas[1] = 'O';
    s_atlas[2] = 'F';
    s_atlas[3] = '1';
    putU16(s_atlas[4..].ptr, @intCast(k_ls_canvas_w));
    putU16(s_atlas[6..].ptr, @intCast(k_ls_canvas_h));
    putU16(s_atlas[8..].ptr, @intCast(k_ls_canvas_w));
    putU16(s_atlas[10..].ptr, k_ls_band_h);
    s_atlas[12] = k_ls_bpp;
    s_atlas[13] = k_jof_codec_raw;
    putU32(s_atlas[16..].ptr, k_ls_bands);

    const index_off: u32 = k_ls_hdr_bytes;
    for (0..k_ls_bands) |n| {
        const y0: u32 = @intCast(n * k_ls_band_h);
        const rem: u32 = k_ls_canvas_h - y0;
        const th: u32 = if (rem < k_ls_band_h) rem else k_ls_band_h;
        const e_off: usize = index_off + (n * k_ls_idx_entry);
        putU32(s_atlas[e_off..].ptr, index_off);
        putU32(s_atlas[e_off + 4 ..].ptr, k_ls_canvas_w * th * k_ls_bpp);
    }
    const ftr: usize = index_off + (k_ls_bands * k_ls_idx_entry);
    putU32(s_atlas[ftr..].ptr, index_off);
    putU32(s_atlas[ftr + 4 ..].ptr, k_ls_bands);
    putU32(s_atlas[ftr + 8 ..].ptr, @intCast(k_ls_atlas_total));
    const mag = ftr + k_ls_ftr_magic_off;
    s_atlas[mag + 0] = 'J';
    s_atlas[mag + 1] = 'O';
    s_atlas[mag + 2] = 'F';
    s_atlas[mag + 3] = 'E';
    return @intCast(k_ls_atlas_total);
}

fn scaleU8(v: u8, pct: u32) u8 {
    return @intCast((@as(u32, v) * pct) / k_ls_pct_full);
}

fn rowColor(base: u32, r: u32, th: u32) [3]u8 {
    if (r < k_ls_seam_h) {
        return .{ k_ls_seam_level, k_ls_seam_level, k_ls_seam_level };
    }
    const span: u32 = if (th > 1) th - 1 else 1;
    const pct: u32 = k_ls_grad_lo + ((k_ls_grad_span * r) / span);
    return .{
        scaleU8(@truncate(base >> 16), pct),
        scaleU8(@truncate(base >> 8), pct),
        scaleU8(@truncate(base), pct),
    };
}

fn bandDecode(
    ctx: ?*anyopaque,
    key: *const TileKey,
    cell: [*]u8,
    cell_bytes: u32,
    out_w: *u16,
    out_h: *u16,
) callconv(.c) u32 {
    const pc: *const PaintCtx = @ptrCast(@alignCast(ctx orelse return 2));
    const y0: u32 = @as(u32, key.tile_y) * @as(u32, pc.band_h);
    var th: u32 = pc.band_h;
    if (y0 + th > pc.canvas_h) {
        th = pc.canvas_h - y0;
    }
    if (pc.width * th * pc.bpp > cell_bytes) {
        return k_ra8_err_out_of_range;
    }
    const base = k_ls_palette[@as(usize, key.tile_y) % k_ls_palette.len];
    var off: usize = 0;
    for (0..th) |r| {
        const rgb = rowColor(base, @intCast(r), th);
        for (0..pc.width) |_| {
            cell[off] = rgb[0];
            cell[off + 1] = rgb[1];
            cell[off + 2] = rgb[2];
            off += pc.bpp;
        }
    }
    out_w.* = @intCast(pc.width);
    out_h.* = @intCast(th);
    return k_ra8_ok;
}

fn lsBlit(
    ctx: ?*anyopaque,
    pixels: [*]const u8,
    src_w: u16,
    src_h: u16,
    bpp: u8,
    dst_x: i32,
    dst_y: i32,
) callconv(.c) u32 {
    _ = ctx;
    return longstrip_target_blit(drw_target.target(), pixels, src_w, src_h, bpp, dst_x, dst_y);
}

fn openStrip(total: u32) void {
    if (drw_target.init(
        &s_framebuffer,
        k_ls_view_w,
        k_ls_view_h,
        &s_drw_stage_565,
        @as(u32, k_ls_view_w) * k_ls_band_h,
    ) != k_ra8_ok) {
        panicHalt();
    }
    s_store = .{ .buf = &s_atlas, .cap = k_ls_atlas_total, .len = total };
    s_paint = .{
        .width = k_ls_canvas_w,
        .canvas_h = k_ls_canvas_h,
        .band_h = k_ls_band_h,
        .bpp = k_ls_bpp,
    };
    const ccfg: TileCacheCfg = .{
        .cell_mem = &s_cells,
        .cell_bytes = k_ls_band_bytes,
        .cell_count = k_ls_cells,
        .meta = &s_meta,
        .keys = &s_keys,
        .dims = &s_dims,
        .buckets = &s_buckets,
        .bucket_count = k_ls_buckets,
        .decode = bandDecode,
        .decode_ctx = &s_paint,
    };
    if (fw_tile_cache_init(&s_cache, &ccfg) != k_ra8_ok) panicHalt();

    const lcfg: LongstripCfg = .{
        .pread = jof_memstore_pread,
        .pread_ctx = &s_store,
        .atlas_size = total,
        .cache = &s_cache,
        .image_id = k_ls_image_id,
        .viewport_w = k_ls_view_w,
        .viewport_h = k_ls_view_h,
        .blit = lsBlit,
        .blit_ctx = null,
    };
    if (longstrip_open(&s_strip, &lcfg) != k_ra8_ok) panicHalt();
}

fn drawText(x: i32, y: i32, str: [*:0]const u8, color: u32) i32 {
    _ = fw_gfx_text_out(x, y, str, &fw_gfx_font_8x16, color, k_ls_col_status_bg);
    var w: u32 = 0;
    var h: u32 = 0;
    if (fw_gfx_text_size(str, &fw_gfx_font_8x16, &w, &h) != k_ra8_ok) return x;
    return x + @as(i32, @intCast(w));
}

fn drawStatus() void {
    const tgt = drw_target.target();
    _ = longstrip_target_fill(tgt, 0, 0, k_ls_view_w, k_ls_status_h, k_ls_col_status_bg);
    const y: i32 = (k_ls_status_h - k_ls_glyph_h) / 2;
    const band: u32 = if (s_strip.band_h > 0)
        (@divTrunc(@as(u32, @bitCast(s_strip.scroll_y)), s_strip.band_h) + 1)
    else
        1;
    const pct: u32 = if (s_strip.max_scroll > 0)
        (@as(u32, @bitCast(s_strip.scroll_y)) * k_ls_pct_full) / @as(u32, @bitCast(s_strip.max_scroll))
    else
        0;
    var num: [11]u8 = undefined;
    var x: i32 = k_ls_text_pad;
    x = drawText(x, y, "LONGSTRIP", k_ls_col_text);
    x = drawText(x, y, "   band ", k_ls_col_text_dim);
    x = drawText(x, y, utoa(&num, band), k_ls_col_text);
    x = drawText(x, y, "/", k_ls_col_text_dim);
    x = drawText(x, y, utoa(&num, k_ls_bands), k_ls_col_text);
    x = drawText(x, y, "   pos ", k_ls_col_text_dim);
    x = drawText(x, y, utoa(&num, pct), k_ls_col_text);
    x = drawText(x, y, "%   skip ", k_ls_col_text_dim);
    _ = drawText(x, y, utoa(&num, s_last_skipped), k_ls_col_text);
}

fn drawRail() void {
    const tgt = drw_target.target();
    const rx: i32 = @as(i32, k_ls_view_w) - k_ls_rail_w;
    _ = longstrip_target_fill(tgt, rx, 0, k_ls_rail_w, k_ls_view_h, k_ls_col_rail_bg);
    var th: i32 = @intCast((@as(u32, k_ls_view_h) * k_ls_view_h) / k_ls_canvas_h);
    if (th < k_ls_rail_min_thumb) th = k_ls_rail_min_thumb;
    const range: i32 = @as(i32, k_ls_view_h) - th;
    var ty: i32 = 0;
    if (s_strip.max_scroll > 0 and range > 0) {
        ty = @intCast((@as(u32, @bitCast(s_strip.scroll_y)) * @as(u32, @intCast(range))) / @as(u32, @bitCast(s_strip.max_scroll)));
    }
    _ = longstrip_target_fill(tgt, rx, ty, k_ls_rail_w, @intCast(th), k_ls_col_rail_thumb);
}

fn redraw() void {
    _ = fw_gfx_reset_clip();
    _ = longstrip_target_fill(drw_target.target(), 0, 0, k_ls_view_w, k_ls_view_h, k_ls_col_bg);
    var st: LongstripRenderStats = .{};
    _ = longstrip_render(&s_strip, &st);
    s_last_skipped = st.skipped;
    if (s_chrome) {
        drawRail();
        drawStatus();
    }
    g_ls_scroll_y = @bitCast(s_strip.scroll_y);
    g_ls_redraws += 1;
}

fn present() void {
    const d = s_display orelse return;
    _ = display_flush(d, display_full_rect(d), k_display_refresh_quality);
}

fn hashFb() u32 {
    const bytes = std.mem.sliceAsBytes(&s_framebuffer);
    var hsh: u32 = k_ls_fnv_offset;
    for (bytes) |b| {
        hsh = (hsh ^ b) *% k_ls_fnv_prime;
    }
    return hsh;
}

fn emitBanner() void {
    g_ls_frame_crc = hashFb();
    print("ereader-longstrip: bands=");
    printUint(k_ls_bands);
    print(" view=");
    printUint(k_ls_view_w);
    print("x");
    printUint(k_ls_view_h);
    print(" scroll=");
    printUint(@bitCast(s_strip.scroll_y));
    print(" crc=");
    printHex(g_ls_frame_crc);
    print("\r\n");
}

fn applyNav(delta: i32, toggle: bool) void {
    if (toggle) {
        s_chrome = !s_chrome;
    } else {
        const before = s_strip.scroll_y;
        _ = longstrip_scroll_by(&s_strip, delta);
        if (s_strip.scroll_y == before and delta != 0) return;
    }
    redraw();
    present();
}

fn handleTap(y: i32) void {
    if (y < k_ls_zone_top) {
        applyNav(-k_ls_scroll_page, false);
    } else if (y < k_ls_zone_mid) {
        applyNav(0, true);
    } else {
        applyNav(k_ls_scroll_page, false);
    }
}

fn pollTouch() void {
    var pt: TouchPoint = .{};
    var got: u8 = 0;
    if (ra8_touch_read(@ptrCast(&pt), k_ls_touch_max_points, &got) != k_ra8_ok) return;
    if (got > 0) handleTap(pt.y);
}

fn pollButtons() void {
    var s1: u8 = 0;
    var s2: u8 = 0;
    const d1 = ra8_board_sw_read(k_ra8_board_sw1, &s1) == k_ra8_ok and s1 == k_ra8_board_sw_pressed;
    const d2 = ra8_board_sw_read(k_ra8_board_sw2, &s2) == k_ra8_ok and s2 == k_ra8_board_sw_pressed;
    if (d1 and !s_was_sw1) applyNav(k_ls_scroll_page, false);
    if (d2 and !s_was_sw2) applyNav(-k_ls_scroll_page, false);
    s_was_sw1 = d1;
    s_was_sw2 = d2;
}

pub fn main() void {
    const bringup_cfg: BringupCfg = .{
        .console_baud = k_ls_uart_baud,
        .leds_mask = k_ra8_board_bringup_led1 | k_ra8_board_bringup_led3,
        .enable_interrupts = true,
    };
    var bringup_out: BringupOut = .{};
    if (ra8_board_bringup(&bringup_cfg, &bringup_out) != k_ra8_ok) panicHalt();
    print("ereader-longstrip: boot\r\n");

    ra8_delay_ms(k_ls_settle_ms);
    if (ra8_sdramc_init() != k_ra8_ok) panicHalt();
    const k_ls_display_cfg: DisplayCfg = .{
        .iface = &k_display_backend_lcd_ra8_glcdc,
        .framebuffer = &s_framebuffer,
        .framebuffer_bytes = @sizeOf(@TypeOf(s_framebuffer)),
        .width_px = k_ls_view_w,
        .height_px = k_ls_view_h,
        .pixfmt = k_display_pixfmt_rgb565,
        .panel_timing = &s_panel_timing,
    };
    if (display_init(&k_ls_display_cfg, &s_display) != k_ra8_ok) panicHalt();
    if (display_get_framebuffer(s_display.?, &s_fb) != k_ra8_ok) panicHalt();
    if (displayBindGfx(&s_fb) != k_ra8_ok) panicHalt();

    const tcfg: BoardTouchCfg = .{
        .max_points = k_ls_touch_max_points,
        .irq_pin = k_ra8_touch_irq_pin_unset,
    };
    _ = ra8_board_touch_open(&tcfg);
    _ = ra8_board_sw_init(k_ra8_board_sw1);
    _ = ra8_board_sw_init(k_ra8_board_sw2);

    const total = buildAtlas();
    openStrip(total);

    redraw();
    present();
    emitBanner();

    while (true) {
        pollTouch();
        pollButtons();
        if (g_ls_loop_ticks % k_ls_led_every == 0) {
            _ = ra8_board_led_toggle(k_ra8_board_led_blue);
        }
        g_ls_loop_ticks += 1;
        ra8_delay_ms(k_ls_frame_ms);
    }
}
