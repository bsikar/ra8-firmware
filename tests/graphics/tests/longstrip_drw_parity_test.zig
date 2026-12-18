// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/graphics/src/test_longstrip_drw_parity.c`.

const std = @import("std");
const c = @import("graphics_test_compat");
const hal = @import("ra8_hal");

const k_p_fb_addr: usize = c.k_ra8_board_sdram_base;
const k_p_tex_addr: u32 = @intCast(c.k_ra8_board_sdram_base + 0x100000);
const k_p_width: u32 = 32;
const k_p_height: u32 = 96;
const k_p_band_h: u32 = 32;
const k_p_bands: u32 = 3;
const k_p_view_w: u16 = 32;
const k_p_view_h: u16 = 48;
const k_p_bpp: u32 = 3;
const k_p_hdr_size: u32 = 32;
const k_p_ftr_size: u32 = 16;
const k_p_idx_size: u32 = 8;
const k_p_atlas: usize = 32768;
const k_p_cells: u32 = 2;
const k_p_buckets: u32 = 4;
const k_p_budget: u32 = 64;

const ParityCtx = struct {
    sw_fb: [*]u16,
    stage_565: [*]u16,
    stage_cap_px: u32,
    hw_blits: u32 = 0,
    hw_fills: u32 = 0,
    pitch: u16,
    view_w: u16,
    view_h: u16,
    expect_sw: ?[*]const u16 = null,
    scroll_y: i32 = 0,
};

var s_atlas: [k_p_atlas]u8 = @splat(0);
var s_cells: [k_p_cells * k_p_width * k_p_band_h * k_p_bpp]u8 = @splat(0);
var s_keys: [k_p_cells]c.ra8_tile_key_t = @splat(.{});
var s_dims: [k_p_cells]c.ra8_tile_dims_t = @splat(.{});
var s_meta: [k_p_cells]c.fw_keycache_cell_t = @splat(.{});
var s_buckets: [k_p_buckets]i32 = @splat(0);
var s_sw_fb: [@as(usize, k_p_view_w) * @as(usize, k_p_view_h)]u16 = @splat(0);
var s_stage: [@as(usize, k_p_view_w) * @as(usize, k_p_view_h)]u16 = @splat(0);
var s_hw_mirror: [@as(usize, k_p_view_w) * @as(usize, k_p_view_h)]u16 = @splat(0);

fn internalPutU16(p: []u8, v: u16) void {
    p[0] = @truncate(v & 0xFF);
    p[1] = @truncate((v >> 8) & 0xFF);
}

fn internalPutU32(p: []u8, v: u32) void {
    p[0] = @truncate(v & 0xFF);
    p[1] = @truncate((v >> 8) & 0xFF);
    p[2] = @truncate((v >> 16) & 0xFF);
    p[3] = @truncate((v >> 24) & 0xFF);
}

fn internalBuildRgb888Atlas() u32 {
    @memset(s_atlas[0..k_p_hdr_size], 0);
    @memcpy(s_atlas[0..4], "JOF1");
    internalPutU16(s_atlas[4..], @intCast(k_p_width));
    internalPutU16(s_atlas[6..], @intCast(k_p_height));
    internalPutU16(s_atlas[8..], @intCast(k_p_width));
    internalPutU16(s_atlas[10..], @intCast(k_p_band_h));
    s_atlas[12] = @intCast(k_p_bpp);
    s_atlas[13] = @intCast(c.k_jof_codec_raw);
    internalPutU32(s_atlas[16..], k_p_bands);

    var off: u32 = k_p_hdr_size;
    var offs: [k_p_bands]u32 = @splat(0);
    var lens: [k_p_bands]u32 = @splat(0);
    for (0..k_p_bands) |b| {
        offs[b] = off;
        lens[b] = k_p_width * k_p_band_h * k_p_bpp;
        for (0..k_p_band_h) |r| {
            for (0..k_p_width) |col| {
                const cy: u32 = @intCast((b * k_p_band_h) + r);
                s_atlas[off] = @truncate((cy * 3) + @as(u32, @intCast(col)));
                off += 1;
                s_atlas[off] = @truncate(cy * 5);
                off += 1;
                s_atlas[off] = @truncate((@as(u32, @intCast(col)) * 7) + (@as(u32, @intCast(b)) * 11));
                off += 1;
            }
        }
    }
    const idx_off = off;
    for (0..k_p_bands) |b| {
        internalPutU32(s_atlas[off..], offs[b]);
        internalPutU32(s_atlas[off + 4 ..], lens[b]);
        off += k_p_idx_size;
    }
    const total = off + k_p_ftr_size;
    internalPutU32(s_atlas[off..], idx_off);
    internalPutU32(s_atlas[off + 4 ..], k_p_bands);
    internalPutU32(s_atlas[off + 8 ..], total);
    @memcpy(s_atlas[off + 12 .. off + 16], "JOFE");
    return total;
}

fn internalHwBlitAdapter(
    raw_ctx: ?*anyopaque,
    pixels: [*c]const u8,
    src_w: u16,
    src_h: u16,
    bpp: u8,
    dst_x: i32,
    dst_y: i32,
    view_w: u16,
    view_h: u16,
) callconv(.c) c.ra8_err_t {
    const ctx: *ParityCtx = @ptrCast(@alignCast(raw_ctx.?));
    const job = hal.drw.BandBlit{
        .src_pixels = pixels,
        .src_w = src_w,
        .src_h = src_h,
        .src_bpp = bpp,
        .dst_x = dst_x,
        .dst_y = dst_y,
        .view_w = view_w,
        .view_h = view_h,
        .stage_565 = ctx.stage_565,
        .stage_cap_px = ctx.stage_cap_px,
        .stage_tex_addr = k_p_tex_addr,
        .fb_ptr = null,
        .fb_pitch_px = ctx.pitch,
        .poll_budget = k_p_budget,
    };
    const rc = hal.drw.ra8_drw_mve_blit_band(&job);
    if (rc != c.k_ra8_ok) return rc;

    var clip: c.longstrip_clip_rect_t = .{};
    if (c.longstrip_clip_band(dst_x, dst_y, src_w, src_h, view_w, view_h, &clip) == c.k_ra8_ok and clip.visible) {
        ctx.hw_blits += 1;
        if (c.ra8_drw_reg32(c.k_ra8_drw_off_lvyaddi).* != clip.width) return c.k_ra8_fail;
        if (c.ra8_drw_reg32(c.k_ra8_drw_off_lustart).* != 0) return c.k_ra8_fail;
        if (c.ra8_drw_reg32(c.k_ra8_drw_off_lvstarti).* != 0) return c.k_ra8_fail;
        for (0..clip.height) |r| {
            const soff = r * clip.width;
            const doff = (@as(usize, @intCast(clip.dst_y + @as(i32, @intCast(r)))) * ctx.pitch) + @as(usize, @intCast(clip.dst_x));
            @memcpy(s_hw_mirror[doff .. doff + clip.width], ctx.stage_565[soff .. soff + clip.width]);
        }
    }
    return c.k_ra8_ok;
}

fn internalHwFillAdapter(
    raw_ctx: ?*anyopaque,
    x: i32,
    y: i32,
    w: u16,
    h: u16,
    argb: u32,
) callconv(.c) c.ra8_err_t {
    const ctx: *ParityCtx = @ptrCast(@alignCast(raw_ctx.?));
    const rect = c.ra8_drw_rect_t{
        .x = @intCast(x),
        .y = @intCast(y),
        .width_px = w,
        .height_px = h,
        .color_argb8888 = argb,
    };
    const rc = c.ra8_drw_fill_rect(&rect);
    if (rc == c.k_ra8_ok) {
        ctx.hw_fills += 1;
    }
    return rc;
}

fn internalOpenParityStrip(
    wt: *c.longstrip_t,
    cache: *c.fw_tile_cache_t,
    tgt: *c.longstrip_target_t,
    store: *c.jof_memstore_t,
    dctx: *c.longstrip_decode_ctx_t,
) !void {
    const total = internalBuildRgb888Atlas();
    store.* = .{ .buf = &s_atlas, .cap = k_p_atlas, .len = total };
    dctx.* = .{ .pread = c.jof_memstore_pread, .pread_ctx = store };
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.jof_parse(c.jof_memstore_pread, store, total, &dctx.info));

    const ccfg = c.fw_tile_cache_cfg_t{
        .cell_mem = &s_cells,
        .cell_bytes = k_p_width * k_p_band_h * k_p_bpp,
        .cell_count = k_p_cells,
        .meta = &s_meta,
        .keys = &s_keys,
        .dims = &s_dims,
        .buckets = &s_buckets,
        .bucket_count = k_p_buckets,
        .decode = c.longstrip_tile_decode,
        .decode_ctx = dctx,
    };
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.fw_tile_cache_init(cache, &ccfg));

    const cfg = c.longstrip_cfg_t{
        .pread = c.jof_memstore_pread,
        .pread_ctx = store,
        .atlas_size = total,
        .cache = cache,
        .image_id = 7,
        .viewport_w = k_p_view_w,
        .viewport_h = k_p_view_h,
        .blit = c.longstrip_target_blit,
        .blit_ctx = tgt,
    };
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.longstrip_open(wt, &cfg));
}

test "longstrip_drw_parity: SW vs DRW+MVE bit-exact across scroll" {
    c.ra8_fake_mmap_reset();
    _ = c.ra8_mstp_init();
    const dcfg = c.ra8_drw_config_t{
        .framebuffer_addr = k_p_fb_addr,
        .pitch_px = k_p_view_w,
        .format = c.k_ra8_drw_writefmt_rgb565,
    };
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_drw_init(&dcfg));

    var pctx = ParityCtx{
        .sw_fb = &s_sw_fb,
        .stage_565 = &s_stage,
        .stage_cap_px = @as(u32, k_p_view_w) * @as(u32, k_p_view_h),
        .pitch = k_p_view_w,
        .view_w = k_p_view_w,
        .view_h = k_p_view_h,
    };
    var tgt = c.longstrip_target_t{
        .fb565 = &s_sw_fb,
        .fb_pitch_px = k_p_view_w,
        .view_w = k_p_view_w,
        .view_h = k_p_view_h,
        .hw = .{
            .blit_band = internalHwBlitAdapter,
            .fill_rect = internalHwFillAdapter,
            .ctx = &pctx,
        },
    };
    var wt: c.longstrip_t = .{};
    var cache: c.fw_tile_cache_t = .{};
    var store: c.jof_memstore_t = .{};
    var dctx: c.longstrip_decode_ctx_t = .{};
    try internalOpenParityStrip(&wt, &cache, &tgt, &store, &dctx);
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.longstrip_scroll_by(&wt, 20));

    s_sw_fb = @splat(0);
    s_hw_mirror = @splat(0);
    tgt.prefer_hw = false;
    var s1: c.longstrip_render_stats_t = .{};
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.longstrip_render(&wt, &s1));
    try std.testing.expectEqual(@as(u32, 3), s1.bands_drawn);

    tgt.prefer_hw = true;
    var s2: c.longstrip_render_stats_t = .{};
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.longstrip_render(&wt, &s2));
    try std.testing.expectEqual(@as(u32, 3), pctx.hw_blits);
    try std.testing.expectEqualSlices(u16, &s_sw_fb, &s_hw_mirror);

    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.longstrip_target_fill(&tgt, -4, 4, 16, 8, 0xFFAA5500));
    try std.testing.expectEqual(@as(u32, 1), pctx.hw_fills);
    try std.testing.expectEqual(@as(u32, 0xFFAA5500), c.ra8_drw_reg32(c.k_ra8_drw_off_color1).*);
}
