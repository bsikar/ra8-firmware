//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Streamed JOF long-strip rendering over a one-band caller cache.
//! Binds the portable JOF and long-strip engines to raw positional
//! reads, one caller-owned decoded band, and caller-selected RGB565 targets.

const std = @import("std");
const abi = @import("viewer_api.zig");

pub const panic = std.debug.no_panic;

const k_jof_rgb565_r_shift: u4 = 11;
const k_jof_rgb565_g_shift: u4 = 5;
const k_jof_rgb565_r5_drop: u3 = 3;
const k_jof_rgb565_g6_drop: u3 = 2;
const k_jof_rgb565_hi_shift: u4 = 8;

const k_viewer_bpp_gray: u8 = 1;
const k_viewer_bpp_rgb565: u8 = 2;
const k_viewer_px_r: usize = 0;
const k_viewer_px_g: usize = 1;
const k_viewer_px_b: usize = 2;

const k_white_rgb565: u16 = (@as(u16, abi.k_viewer_white_byte) << 8) | abi.k_viewer_white_byte;

fn ra8_viewer_pack565(rr: u8, gg: u8, bb: u8) callconv(.c) u16 {
    const r5: u16 = @as(u16, rr >> k_jof_rgb565_r5_drop);
    const g6: u16 = @as(u16, gg >> k_jof_rgb565_g6_drop);
    const b5: u16 = @as(u16, bb >> k_jof_rgb565_r5_drop);
    return (r5 << k_jof_rgb565_r_shift) | (g6 << k_jof_rgb565_g_shift) | b5;
}

fn ra8_viewer_pack565_le_pair(lo: u8, hi: u8) callconv(.c) u16 {
    return @as(u16, lo) | (@as(u16, hi) << k_jof_rgb565_hi_shift);
}

fn internalBandPixel(source: [*]const u8, bpp: u8) u16 {
    if (bpp == k_viewer_bpp_gray) {
        const g = source[k_viewer_px_r];
        return ra8_viewer_pack565(g, g, g);
    }
    if (bpp == k_viewer_bpp_rgb565) {
        return ra8_viewer_pack565_le_pair(source[k_viewer_px_r], source[k_viewer_px_g]);
    }
    return ra8_viewer_pack565(source[k_viewer_px_r], source[k_viewer_px_g], source[k_viewer_px_b]);
}

fn internalJofBlit(
    ctx: ?*anyopaque,
    pixels: ?*const u8,
    source_width: u16,
    source_height: u16,
    bpp: u8,
    destination_x: i32,
    destination_y: i32,
) callconv(.c) abi.ra8_err_t {
    const reader: *abi.ra8_viewer_reader_t = @ptrCast(@alignCast(ctx.?));
    const px_ptr: [*]const u8 = @ptrCast(pixels.?);
    const target_width: i32 = @intCast(reader.rt_w);
    const target_height: i32 = @intCast(reader.rt_h);
    const src_w: i32 = @intCast(source_width);
    const src_h: i32 = @intCast(source_height);
    const rt565: [*]u16 = @ptrCast(reader.rt565);

    var row: i32 = 0;
    while (row < src_h) : (row += 1) {
        const y = destination_y + row;
        if (y < 0 or y >= target_height) continue;
        var column: i32 = 0;
        while (column < src_w) : (column += 1) {
            const x = destination_x + column + reader.jof.x_off;
            if (x < 0 or x >= target_width) continue;
            const source_index: usize =
                (@as(usize, @intCast(row)) * @as(usize, source_width) + @as(usize, @intCast(column))) *
                @as(usize, bpp);
            const target_index: usize =
                @as(usize, @intCast(y)) * @as(usize, @intCast(target_width)) + @as(usize, @intCast(x));
            rt565[target_index] = internalBandPixel(px_ptr + source_index, bpp);
        }
    }
    return abi.k_ra8_ok;
}

fn internalWire(reader: *abi.ra8_viewer_reader_t, band_bytes: usize) abi.ra8_err_t {
    const jof = &reader.jof;
    jof.dctx.scratch = jof.scratch;
    jof.dctx.scratch_cap = @intCast(jof.scratch_cap);
    const cache_config: abi.fw_tile_cache_cfg_t = .{
        .cell_mem = jof.cells,
        .cell_bytes = @intCast(band_bytes),
        .cell_count = abi.k_viewer_jof_cells,
        .meta = jof.meta,
        .keys = jof.keys,
        .dims = jof.dims,
        .buckets = jof.buckets,
        .bucket_count = abi.k_viewer_jof_buckets,
        .decode = abi.longstrip_tile_decode,
        .decode_ctx = &jof.dctx,
    };
    const err = abi.fw_tile_cache_init(&jof.cache, &cache_config);
    if (err != abi.k_ra8_ok) return err;

    jof.viewport_h = abi.k_ra8_viewer_fb_height;
    jof.x_off = 0;
    const strip_config: abi.longstrip_cfg_t = .{
        .pread = abi.priv_viewer_pread,
        .pread_ctx = &reader.source,
        .atlas_size = reader.source.size,
        .cache = &jof.cache,
        .image_id = 1,
        .viewport_w = jof.dctx.info.width,
        .viewport_h = abi.k_ra8_viewer_fb_height,
        .blit = internalJofBlit,
        .blit_ctx = reader,
    };
    return abi.longstrip_open(&jof.strip, &strip_config);
}

fn internalSeek(jof: *abi.viewer_jof_t, page: u32) abi.ra8_err_t {
    const top: u32 = page *| jof.viewport_h;
    const canvas: u32 = jof.dctx.info.height;
    const remaining: u32 = if (canvas > top) (canvas - top) else 0;
    const content: u32 = if (remaining < jof.viewport_h) remaining else jof.viewport_h;
    if (content == 0) return abi.k_ra8_err_out_of_range;

    const err = abi.longstrip_set_viewport(&jof.strip, jof.dctx.info.width, @intCast(content));
    if (err != abi.k_ra8_ok) return err;
    return abi.longstrip_scroll_by(&jof.strip, @as(i32, @intCast(top)) - jof.strip.scroll_y);
}

pub fn priv_viewer_open_jof(reader_ptr: ?*abi.ra8_viewer_reader_t) callconv(.c) abi.ra8_err_t {
    const reader = reader_ptr.?;
    const jof = &reader.jof;
    jof.dctx.pread = abi.priv_viewer_pread;
    jof.dctx.pread_ctx = &reader.source;
    var err = abi.jof_parse(abi.priv_viewer_pread, &reader.source, reader.source.size, &jof.dctx.info);
    const band: u64 = @as(u64, jof.dctx.info.tile_w) * @as(u64, jof.dctx.info.tile_h) * @as(u64, jof.dctx.info.bpp);
    if (err == abi.k_ra8_ok and band == 0) {
        err = abi.k_ra8_err_invalid_size;
    }
    if (err == abi.k_ra8_ok) {
        err = abi.ra8_decomp_check_declared(&reader.limits, reader.source.size, band);
    }
    const scratch_required: usize = if (jof.dctx.info.codec == @as(u8, @intCast(abi.k_jof_codec_raw)))
        1
    else
        @intCast(abi.jof_stored_bound(@intCast(band)));
    if (err == abi.k_ra8_ok and (@as(usize, @intCast(band)) > jof.cell_cap or scratch_required > jof.scratch_cap)) {
        err = abi.k_ra8_err_invalid_size;
    }
    if (err != abi.k_ra8_ok) return err;
    return internalWire(reader, @intCast(band));
}

pub fn priv_viewer_render_jof(reader_ptr: ?*abi.ra8_viewer_reader_t, page: u32) callconv(.c) abi.ra8_err_t {
    const reader = reader_ptr.?;
    const jof = &reader.jof;
    reader.rt565 = reader.fb;
    reader.rt_w = abi.k_ra8_viewer_fb_width;
    reader.rt_h = abi.k_ra8_viewer_fb_height;
    const strip_width: i32 = @intCast(jof.dctx.info.width);
    const rt_w_i32: i32 = @intCast(reader.rt_w);
    jof.x_off = if (rt_w_i32 > strip_width) @divTrunc(rt_w_i32 - strip_width, 2) else 0;
    const fb_slice = @as([*]u16, @ptrCast(reader.fb))[0 .. @as(usize, reader.rt_w) * @as(usize, reader.rt_h)];
    @memset(fb_slice, k_white_rgb565);

    var err = internalSeek(jof, page);
    if (err == abi.k_ra8_ok) {
        var stats: abi.longstrip_render_stats_t = std.mem.zeroes(abi.longstrip_render_stats_t);
        err = abi.longstrip_render(&jof.strip, &stats);
    }
    return err;
}

pub fn priv_viewer_tile_jof(
    reader_ptr: ?*abi.ra8_viewer_reader_t,
    index: u32,
    pixels_ptr: ?[*]u16,
    pixel_bytes: usize,
    width: ?*u32,
    height: ?*u32,
) callconv(.c) abi.ra8_err_t {
    const reader = reader_ptr.?;
    const pixels = pixels_ptr.?;
    const jof = &reader.jof;
    const native_width: u32 = reader.tile_wpx.?[index];
    const native_height: u32 = reader.tile_hpx.?[index];
    const required: usize = @as(usize, native_width) * @as(usize, native_height) * @sizeOf(u16);
    if (native_width == 0 or native_height == 0 or pixel_bytes < required) {
        return abi.k_ra8_err_invalid_size;
    }
    reader.rt565 = pixels;
    reader.rt_w = native_width;
    reader.rt_h = native_height;
    jof.x_off = 0;
    @memset(pixels[0 .. @as(usize, native_width) * @as(usize, native_height)], k_white_rgb565);

    var err = internalSeek(jof, index);
    if (err == abi.k_ra8_ok) {
        var stats: abi.longstrip_render_stats_t = std.mem.zeroes(abi.longstrip_render_stats_t);
        err = abi.longstrip_render(&jof.strip, &stats);
    }
    reader.rt565 = reader.fb;
    reader.rt_w = abi.k_ra8_viewer_fb_width;
    reader.rt_h = abi.k_ra8_viewer_fb_height;
    if (err == abi.k_ra8_ok) {
        width.?.* = native_width;
        height.?.* = native_height;
    }
    return err;
}

pub fn priv_viewer_size_jof_tiles(reader_ptr: ?*abi.ra8_viewer_reader_t, count: u32) callconv(.c) void {
    const reader = reader_ptr.?;
    const width: u32 = reader.jof.dctx.info.width;
    const viewport: u32 = reader.jof.viewport_h;
    const canvas: u32 = reader.jof.dctx.info.height;
    var index: u32 = 0;
    while (index < count) : (index += 1) {
        const top: u32 = index * viewport;
        var height: u32 = if (canvas > top) (canvas - top) else 0;
        if (height > viewport) {
            height = viewport;
        }
        reader.tile_wpx.?[index] = width;
        reader.tile_hpx.?[index] = height;
    }
}

test "rabook_viewer jof RGB565 packing and band pixel conversion match little-endian contract" {
    const testing = std.testing;
    try testing.expectEqual(@as(u16, 0x0000), ra8_viewer_pack565(0, 0, 0));
    try testing.expectEqual(@as(u16, 0xFFFF), ra8_viewer_pack565(255, 255, 255));
    try testing.expectEqual(@as(u16, 0xF800), ra8_viewer_pack565(255, 0, 0));
    try testing.expectEqual(@as(u16, 0x07E0), ra8_viewer_pack565(0, 255, 0));
    try testing.expectEqual(@as(u16, 0x001F), ra8_viewer_pack565(0, 0, 255));
    try testing.expectEqual(@as(u16, 0x1234), ra8_viewer_pack565_le_pair(0x34, 0x12));
    const gray = [_]u8{0xFF};
    try testing.expectEqual(@as(u16, 0xFFFF), internalBandPixel(&gray, k_viewer_bpp_gray));
}
