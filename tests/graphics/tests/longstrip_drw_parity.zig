// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Unit tests for `longstrip_drw_parity`.

const std = @import("std");
const c = @import("graphics_api");
const hal = @import("ra8_hal");

const parity_fb_addr: usize = c.k_ra8_board_sdram_base;
const parity_tex_addr: u32 = @intCast(c.k_ra8_board_sdram_base + 0x100000);
const parity_width: u32 = 32;
const parity_height: u32 = 96;
const parity_band_h: u32 = 32;
const parity_bands: u32 = 3;
const parity_view_w: u16 = 32;
const parity_view_h: u16 = 48;
const parity_bpp: u32 = 3;
const parity_hdr_size: u32 = 32;
const parity_ftr_size: u32 = 16;
const parity_idx_size: u32 = 8;
const parity_atlas: usize = 32768;
const parity_cells: u32 = 2;
const parity_buckets: u32 = 4;
const parity_budget: u32 = 64;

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

var atlas: [parity_atlas]u8 = @splat(0);
var cells: [parity_cells * parity_width * parity_band_h * parity_bpp]u8 = @splat(0);
var state_keys: [parity_cells]c.Ra8TileKey = @splat(.{});
var state_dims: [parity_cells]c.Ra8TileDims = @splat(.{});
var state_meta: [parity_cells]c.FwKeycacheCell = @splat(.{});
var state_buckets: [parity_buckets]i32 = @splat(0);
var state_sw_fb: [@as(usize, parity_view_w) * @as(usize, parity_view_h)]u16 = @splat(0);
var stage: [@as(usize, parity_view_w) * @as(usize, parity_view_h)]u16 = @splat(0);
var hw_mirror: [@as(usize, parity_view_w) * @as(usize, parity_view_h)]u16 = @splat(0);

fn putU16(p: []u8, v: u16) void {
    p[0] = @truncate(v & 0xFF);
    p[1] = @truncate((v >> 8) & 0xFF);
}

fn putU32(p: []u8, v: u32) void {
    p[0] = @truncate(v & 0xFF);
    p[1] = @truncate((v >> 8) & 0xFF);
    p[2] = @truncate((v >> 16) & 0xFF);
    p[3] = @truncate((v >> 24) & 0xFF);
}

fn buildRgb888Atlas() u32 {
    @memset(atlas[0..parity_hdr_size], 0);
    @memcpy(atlas[0..4], "JOF1");
    putU16(atlas[4..], @intCast(parity_width));
    putU16(atlas[6..], @intCast(parity_height));
    putU16(atlas[8..], @intCast(parity_width));
    putU16(atlas[10..], @intCast(parity_band_h));
    atlas[12] = @intCast(parity_bpp);
    atlas[13] = @intCast(c.jof_codec_raw);
    putU32(atlas[16..], parity_bands);

    var off: u32 = parity_hdr_size;
    var offs: [parity_bands]u32 = @splat(0);
    var lens: [parity_bands]u32 = @splat(0);
    for (0..parity_bands) |b| {
        offs[b] = off;
        lens[b] = parity_width * parity_band_h * parity_bpp;
        for (0..parity_band_h) |r| {
            for (0..parity_width) |col| {
                const cy: u32 = @intCast((b * parity_band_h) + r);
                atlas[off] = @truncate((cy * 3) + @as(u32, @intCast(col)));
                off += 1;
                atlas[off] = @truncate(cy * 5);
                off += 1;
                atlas[off] = @truncate((@as(u32, @intCast(col)) * 7) + (@as(u32, @intCast(b)) * 11));
                off += 1;
            }
        }
    }
    const idx_off = off;
    for (0..parity_bands) |b| {
        putU32(atlas[off..], offs[b]);
        putU32(atlas[off + 4 ..], lens[b]);
        off += parity_idx_size;
    }
    const total = off + parity_ftr_size;
    putU32(atlas[off..], idx_off);
    putU32(atlas[off + 4 ..], parity_bands);
    putU32(atlas[off + 8 ..], total);
    @memcpy(atlas[off + 12 .. off + 16], "JOFE");
    return total;
}

fn hwBlitAdapter(
    raw_ctx: ?*anyopaque,
    pixels: ?[*]const u8,
    src_w: u16,
    src_h: u16,
    bpp: u8,
    dst_x: i32,
    dst_y: i32,
    view_w: u16,
    view_h: u16,
) callconv(.c) c.Ra8Err {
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
        .stage_tex_addr = parity_tex_addr,
        .fb_ptr = null,
        .fb_pitch_px = ctx.pitch,
        .poll_budget = parity_budget,
    };
    const rc = hal.drw.ra8_drw_mve_blit_band(&job);
    if (rc != c.k_ra8_ok) return rc;

    var clip: c.LongstripClipRect = .{};
    if (c.longstrip_clip_band(dst_x, dst_y, src_w, src_h, view_w, view_h, &clip) == c.k_ra8_ok and clip.visible) {
        ctx.hw_blits += 1;
        if (c.ra8_drw_reg32(c.k_ra8_drw_off_lvyaddi).* != clip.width) return c.k_ra8_fail;
        if (c.ra8_drw_reg32(c.k_ra8_drw_off_lustart).* != 0) return c.k_ra8_fail;
        if (c.ra8_drw_reg32(c.k_ra8_drw_off_lvstarti).* != 0) return c.k_ra8_fail;
        for (0..clip.height) |r| {
            const soff = r * clip.width;
            const doff = (@as(usize, @intCast(clip.dst_y + @as(i32, @intCast(r)))) * ctx.pitch) + @as(usize, @intCast(clip.dst_x));
            @memcpy(hw_mirror[doff .. doff + clip.width], ctx.stage_565[soff .. soff + clip.width]);
        }
    }
    return c.k_ra8_ok;
}

fn hwFillAdapter(
    raw_ctx: ?*anyopaque,
    x: i32,
    y: i32,
    w: u16,
    h: u16,
    argb: u32,
) callconv(.c) c.Ra8Err {
    const ctx: *ParityCtx = @ptrCast(@alignCast(raw_ctx.?));
    const rect = c.Ra8DrwRect{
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

fn openParityStrip(
    wt: *c.Longstrip,
    cache: *c.FwTileCache,
    tgt: *c.LongstripTarget,
    store: *c.JofMemstore,
    dctx: *c.LongstripDecodeCtx,
) !void {
    const total = buildRgb888Atlas();
    store.* = .{ .buf = &atlas, .cap = parity_atlas, .len = total };
    dctx.* = .{ .pread = c.jof_memstore_pread, .pread_ctx = store };
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.jof_parse(c.jof_memstore_pread, store, total, &dctx.info));

    const ccfg = c.FwTileCacheCfg{
        .cell_mem = &cells,
        .cell_bytes = parity_width * parity_band_h * parity_bpp,
        .cell_count = parity_cells,
        .meta = &state_meta,
        .keys = &state_keys,
        .dims = &state_dims,
        .buckets = &state_buckets,
        .bucket_count = parity_buckets,
        .decode = c.longstrip_tile_decode,
        .decode_ctx = dctx,
    };
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.fw_tile_cache_init(cache, &ccfg));

    const cfg = c.LongstripCfg{
        .pread = c.jof_memstore_pread,
        .pread_ctx = store,
        .atlas_size = total,
        .cache = cache,
        .image_id = 7,
        .viewport_w = parity_view_w,
        .viewport_h = parity_view_h,
        .blit = c.longstrip_target_blit,
        .blit_ctx = tgt,
    };
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.longstrip_open(wt, &cfg));
}

test "longstrip_drw_parity: SW vs DRW+MVE bit-exact across scroll" {
    c.ra8_fake_mmap_reset();
    _ = c.ra8_mstp_init();
    const dcfg = c.Ra8DrwConfig{
        .framebuffer_addr = parity_fb_addr,
        .pitch_px = parity_view_w,
        .format = c.k_ra8_drw_writefmt_rgb565,
    };
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_drw_init(&dcfg));

    var pctx = ParityCtx{
        .sw_fb = &state_sw_fb,
        .stage_565 = &stage,
        .stage_cap_px = @as(u32, parity_view_w) * @as(u32, parity_view_h),
        .pitch = parity_view_w,
        .view_w = parity_view_w,
        .view_h = parity_view_h,
    };
    var tgt = c.LongstripTarget{
        .fb565 = &state_sw_fb,
        .fb_pitch_px = parity_view_w,
        .view_w = parity_view_w,
        .view_h = parity_view_h,
        .hw = .{
            .blit_band = hwBlitAdapter,
            .fill_rect = hwFillAdapter,
            .ctx = &pctx,
        },
    };
    var wt: c.Longstrip = .{};
    var cache: c.FwTileCache = .{};
    var store: c.JofMemstore = .{};
    var dctx: c.LongstripDecodeCtx = .{};
    try openParityStrip(&wt, &cache, &tgt, &store, &dctx);
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.longstrip_scroll_by(&wt, 20));

    state_sw_fb = @splat(0);
    hw_mirror = @splat(0);
    tgt.prefer_hw = false;
    var s1: c.LongstripRenderStats = .{};
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.longstrip_render(&wt, &s1));
    try std.testing.expectEqual(@as(u32, 3), s1.bands_drawn);

    tgt.prefer_hw = true;
    var s2: c.LongstripRenderStats = .{};
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.longstrip_render(&wt, &s2));
    try std.testing.expectEqual(@as(u32, 3), pctx.hw_blits);
    try std.testing.expectEqualSlices(u16, &state_sw_fb, &hw_mirror);

    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.longstrip_target_fill(&tgt, -4, 4, 16, 8, 0xFFAA5500));
    try std.testing.expectEqual(@as(u32, 1), pctx.hw_fills);
    try std.testing.expectEqual(@as(u32, 0xFFAA5500), c.ra8_drw_reg32(c.k_ra8_drw_off_color1).*);
}
