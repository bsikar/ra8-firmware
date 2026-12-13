//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Caller-workspace CBZ, CBR, and CBT reader engine.
//! Extracts one bounded encoded page through `comic`, probes and decodes it
//! through the caller-bound stb arena, and renders into either the fixed
//! framebuffer or a caller-owned scroll tile without heap usage.

const std = @import("std");
const c = @import("c");

pub const panic = std.debug.no_panic;

const ViewerFitBox = struct {
    x: i32,
    y: i32,
    width: i32,
    height: i32,
};

fn internalFitCentered(
    source_width: i32,
    source_height: i32,
    target_width: i32,
    target_height: i32,
) ViewerFitBox {
    const tw: i64 = target_width;
    const th: i64 = target_height;
    var width: i64 = tw;
    var height: i64 = @divTrunc(@as(i64, source_height) * tw, source_width);
    if (height > th) {
        height = th;
        width = @divTrunc(@as(i64, source_width) * th, source_height);
    }
    if (width < 1) width = 1;
    if (height < 1) height = 1;
    return .{
        .x = @intCast(@divTrunc(tw - width, 2)),
        .y = @intCast(@divTrunc(th - height, 2)),
        .width = @intCast(width),
        .height = @intCast(height),
    };
}

fn internalCapRender(
    native_width: u32,
    native_height: u32,
) struct { w: u32, h: u32 } {
    const edge: u32 = c.k_ra8_gfx_max_dim;
    var width: u32 = native_width;
    var height: u32 = native_height;
    if (width > edge) {
        height = @intCast((@as(u64, height) * @as(u64, edge)) / @as(u64, width));
        width = edge;
    }
    if (height > edge) {
        width = @intCast((@as(u64, width) * @as(u64, edge)) / @as(u64, height));
        height = edge;
    }
    return .{
        .w = if (width == 0) 1 else width,
        .h = if (height == 0) 1 else height,
    };
}

fn internalReadPage(reader: *c.ra8_viewer_reader_t, page: u32, out_bytes: *usize) c.ra8_err_t {
    var declared: u64 = 0;
    var err = c.comic_page_info(&reader.comic.archive, page, null, 0, null, &declared, null);
    if (err == c.k_ra8_ok) {
        err = c.ra8_decomp_check_declared(&reader.limits, reader.source.size, declared);
    }
    if (err == c.k_ra8_ok and declared > @as(u64, reader.comic.page_cap)) {
        err = c.k_ra8_err_invalid_size;
    }
    if (err != c.k_ra8_ok) return err;

    out_bytes.* = 0;
    err = c.comic_page_read(&reader.comic.archive, page, reader.comic.page, reader.comic.page_cap, out_bytes);
    if (err == c.k_ra8_ok and @as(u64, out_bytes.*) != declared) {
        return c.k_ra8_err_invalid_size;
    }
    return err;
}

fn internalProbePage(reader: *c.ra8_viewer_reader_t, page: u32) c.ra8_err_t {
    var encoded: usize = 0;
    var err = internalReadPage(reader, page, &encoded);
    var width: i32 = 0;
    var height: i32 = 0;
    if (err == c.k_ra8_ok) {
        var arena: c.ra8_img_arena_t = std.mem.zeroes(c.ra8_img_arena_t);
        arena.base = reader.comic.arena;
        arena.cap = reader.comic.arena_cap;
        c.ra8_img_arena_bind(&arena);
        err = c.ra8_img_probe_size(reader.comic.page, encoded, &width, &height);
        c.ra8_img_arena_unbind();
    }
    if (err == c.k_ra8_ok and (width <= 0 or height <= 0)) {
        err = c.k_ra8_err_invalid_size;
    }
    if (err == c.k_ra8_ok) {
        const capped = internalCapRender(@intCast(width), @intCast(height));
        reader.tile_wpx[page] = capped.w;
        reader.tile_hpx[page] = capped.h;
    }
    return err;
}

fn internalDecode(reader: *c.ra8_viewer_reader_t, page: u32, fit: *const ViewerFitBox) c.ra8_err_t {
    var encoded: usize = 0;
    var err = internalReadPage(reader, page, &encoded);
    if (err == c.k_ra8_ok) {
        err = c.ra8_gfx_clear(c.k_viewer_background);
    }
    if (err == c.k_ra8_ok) {
        var arena: c.ra8_img_arena_t = std.mem.zeroes(c.ra8_img_arena_t);
        arena.base = reader.comic.arena;
        arena.cap = reader.comic.arena_cap;
        err = c.ra8_img_decode_blit(
            &arena,
            reader.comic.page,
            encoded,
            fit.x,
            fit.y,
            fit.width,
            fit.height,
            null,
            null,
        );
    }
    return err;
}

pub export fn priv_viewer_comic_read(
    ctx: ?*anyopaque,
    offset: u64,
    buffer: ?*anyopaque,
    length: usize,
) callconv(.c) usize {
    var got: usize = 0;
    return if (c.priv_viewer_pread(ctx, offset, @ptrCast(buffer), length, &got) == c.k_ra8_ok) got else 0;
}

pub export fn priv_viewer_open_comic(reader_ptr: ?*c.ra8_viewer_reader_t) callconv(.c) c.ra8_err_t {
    const reader = reader_ptr.?;
    return c.comic_open(
        &reader.comic.archive,
        priv_viewer_comic_read,
        &reader.source,
        reader.source.size,
        reader.comic.pages,
        c.k_viewer_comic_page_cap,
        reader.comic.names,
        c.k_viewer_comic_name_bytes,
    );
}

pub export fn priv_viewer_comic_container(
    reader_ptr: ?*c.ra8_viewer_reader_t,
    page: u32,
    out_ptr: ?*c.ra8_imgdec_name_t,
) callconv(.c) c.ra8_err_t {
    const out = out_ptr orelse return c.k_ra8_err_null_ptr;
    out.* = std.mem.zeroes(c.ra8_imgdec_name_t);
    const reader = reader_ptr orelse return c.k_ra8_err_null_ptr;

    var encoded: usize = 0;
    const err = internalReadPage(reader, page, &encoded);
    if (err != c.k_ra8_ok) return err;

    const sniff: usize = c.k_ra8_imgdec_sniff_bytes;
    const prefix: u32 = @intCast(if (encoded < sniff) encoded else sniff);
    return c.ra8_imgdec_identify(reader.comic.page, prefix, out);
}

pub export fn priv_viewer_size_comic_tiles(reader_ptr: ?*c.ra8_viewer_reader_t) callconv(.c) c.ra8_err_t {
    const reader = reader_ptr.?;
    var page: u32 = 0;
    while (page < reader.tile_n) : (page += 1) {
        const err = internalProbePage(reader, page);
        if (err != c.k_ra8_ok) return err;
    }
    return c.k_ra8_ok;
}

pub export fn priv_viewer_render_comic(reader_ptr: ?*c.ra8_viewer_reader_t, page: u32) callconv(.c) c.ra8_err_t {
    const reader = reader_ptr.?;
    const source_width: u32 = reader.tile_wpx[page];
    const source_height: u32 = reader.tile_hpx[page];
    const fit = internalFitCentered(
        @intCast(source_width),
        @intCast(source_height),
        c.k_ra8_viewer_fb_width,
        c.k_ra8_viewer_fb_height,
    );
    const err = c.ra8_gfx_init(
        reader.fb,
        c.k_ra8_viewer_fb_width,
        c.k_ra8_viewer_fb_height,
        c.k_ra8_gfx_format_rgb565,
    );
    return if (err == c.k_ra8_ok) internalDecode(reader, page, &fit) else err;
}

pub export fn priv_viewer_tile_comic(
    reader_ptr: ?*c.ra8_viewer_reader_t,
    index: u32,
    pixels_ptr: ?[*]u16,
    pixel_bytes: usize,
    width: ?*u32,
    height: ?*u32,
) callconv(.c) c.ra8_err_t {
    const reader = reader_ptr.?;
    const pixels = pixels_ptr.?;
    const render_width: u32 = reader.tile_wpx[index];
    const render_height: u32 = reader.tile_hpx[index];
    const required: u64 = @as(u64, render_width) * @as(u64, render_height) * @sizeOf(u16);
    if (required > @as(u64, pixel_bytes) or render_width > std.math.maxInt(u16) or render_height > std.math.maxInt(u16)) {
        return c.k_ra8_err_invalid_size;
    }
    var err = c.ra8_gfx_init(
        pixels,
        @intCast(render_width),
        @intCast(render_height),
        c.k_ra8_gfx_format_rgb565,
    );
    if (err == c.k_ra8_ok) {
        const fit: ViewerFitBox = .{
            .x = 0,
            .y = 0,
            .width = @intCast(render_width),
            .height = @intCast(render_height),
        };
        err = internalDecode(reader, index, &fit);
    }
    const restored = c.ra8_gfx_init(
        reader.fb,
        c.k_ra8_viewer_fb_width,
        c.k_ra8_viewer_fb_height,
        c.k_ra8_gfx_format_rgb565,
    );
    if (err == c.k_ra8_ok and restored != c.k_ra8_ok) {
        err = restored;
    }
    if (err == c.k_ra8_ok) {
        width.?.* = render_width;
        height.?.* = render_height;
    }
    return err;
}
