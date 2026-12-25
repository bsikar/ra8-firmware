// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zero-heap raster image decode + nearest-neighbour scale + blit
//! (src/reflow_image.c, RA8FW-1231).
//!
//! Zig port of the raster image surface declared in reflow_image.h:
//! probe dimensions and decode in-memory JPEG/PNG/GIF/BMP/WebP rasters
//! through the shared `fw_imgdec_mux` backend matrix (`fw_jpeg_imgdec_bind`
//! + `fw_webp_imgdec_bind` + `ra8_img_imgdec_bind`), compute an
//! aspect-preserving fit rectangle inside the layout box, then
//! nearest-neighbour blit the scaled image into the fw_gfx framebuffer,
//! one fw_gfx_pixel() per destination pixel. All transient scratch and
//! decoded canvases stay within the caller-owned `ra8_img_arena` bump arena,
//! drained on every return path (NASA Rule 3).
//!

const std = @import("std");
const imgdec = @import("ra8_img_imgdec.zig");
const svg_doc = @import("reflow_svg_doc.zig");

// ---- Error codes (ra8_err; ra8_err_t is a plain
// ---- c_int in the C ABI, so these mirror the C enumerators) ----

pub const k_ra8_ok: c_int = 0;
pub const k_ra8_err_no_mem: c_int = 0x102;
pub const k_ra8_err_invalid_arg: c_int = 0x103;
pub const k_ra8_err_invalid_size: c_int = 0x105;
pub const k_ra8_err_not_supported: c_int = 0x107;
pub const k_ra8_err_null_ptr: c_int = 0x504;

// ---- Pixel-packing and channel constants (no magic numbers) ----

/// Channel count for RGB888 surfaces.
const k_ra8_img_req_rgb: i32 = 3;
/// Channel count libwebp decodes into (RGBA8888).
const k_ra8_img_req_rgba: i32 = 4;
/// BT.601 integer luma weights (matches stbi__compute_y: (77*R + 150*G + 29*B) >> 8).
const k_ra8_luma_r: u32 = 77;
const k_ra8_luma_g: u32 = 150;
const k_ra8_luma_b: u32 = 29;
const k_ra8_luma_shift: u5 = 8;
/// Red byte offset within an RGB triple (same offsets in RGBA).
const k_ra8_img_ch_r: usize = 0;
/// Green byte offset within an RGB triple.
const k_ra8_img_ch_g: usize = 1;
/// Blue byte offset within an RGB triple.
const k_ra8_img_ch_b: usize = 2;
/// Minimum scaled / box edge length, pixels.
const k_ra8_img_min_edge: i32 = 1;
/// Red channel shift into 0x00RRGGBB.
const k_ra8_img_shift_r: u5 = 16;
/// Green channel shift into 0x00RRGGBB.
const k_ra8_img_shift_g: u5 = 8;
/// Mux capacity matching `k_ra8_imgdec_mux_max`.
const k_ra8_imgdec_mux_max: usize = 4;

// ---- Extern seam: shared decoder mux and platform sinks ----

const ra8_img_imgdec_bind = imgdec.ra8_img_imgdec_bind;
extern fn fw_jpeg_imgdec_bind(out: *Ra8Imgdec) callconv(.c) u16;
extern fn fw_webp_imgdec_bind(out: *Ra8Imgdec, scratch: *Ra8ImgArena) callconv(.c) u16;

extern fn fw_imgdec_mux_init(mux: *Ra8ImgdecMux) callconv(.c) u16;
extern fn fw_imgdec_mux_add(mux: *Ra8ImgdecMux, dec: *const Ra8Imgdec) callconv(.c) u16;
extern fn fw_imgdec_mux_decode(mux: *const Ra8ImgdecMux, req: *const Ra8ImgdecReq, out: *Ra8ImgdecImage) callconv(.c) u16;
extern fn fw_imgdec_mux_probe(mux: *const Ra8ImgdecMux, bytes: [*]const u8, byte_count: u32, pixel: u32, out_geom: *Ra8ImgdecGeom, out_member: ?*?*const Ra8Imgdec) callconv(.c) u16;
extern fn fw_imgdec_pixel_bytes(pixel: u32) callconv(.c) u32;

// SVG document surface (reflow_svg*.zig).
const ra8_svg_is_svg = svg_doc.ra8_svg_is_svg;
const ra8_svg_size = svg_doc.ra8_svg_size;

// fw_gfx framebuffer pixel and bulk blit hooks.
extern fn fw_gfx_pixel(x: c_int, y: c_int, color: u32) callconv(.c) c_int;
extern fn fw_gfx_blit(src_buf: *const anyopaque, src_w: u16, src_h: u16, src_format: u8, dst_x: i32, dst_y: i32) callconv(.c) u16;

// ra8_log backend entry (ra8_log_error() expands to this in ra8_log.h).
extern fn ra8_log_emit_error(tag: [*:0]const u8, message: [*:0]const u8) callconv(.c) void;

// ---- Shared ABI types (from ra8_img_imgdec.zig) ----

/// One spelling of fw_imgdec_scratch_t: the ra8_webp_arena_t alias shares it.
pub const Ra8ImgArena = imgdec.Ra8ImgArena;
const Ra8Imgdec = imgdec.Ra8Imgdec;
const Ra8ImgdecReq = imgdec.Ra8ImgdecReq;
const Ra8ImgdecImage = imgdec.Ra8ImgdecImage;
const Ra8ImgdecGeom = imgdec.Ra8ImgdecGeom;

/// Mirror of `fw_imgdec_mux_t`.
const Ra8ImgdecMux = extern struct {
    members: [k_ra8_imgdec_mux_max]Ra8Imgdec,
    count: u32,
};

/// Log tag for the image decode/blit module.
const s_tag_img: [*:0]const u8 = "ra8_img";

fn logErr(message: [*:0]const u8) void {
    ra8_log_emit_error(s_tag_img, message);
}

/// Bind JPEG (first-party), WebP, and stb-residual (PNG/GIF/BMP) into `mux`.
fn initDecoderMux(mux: *Ra8ImgdecMux, webp_scratch: *Ra8ImgArena, stb_scratch: *Ra8ImgArena) c_int {
    var err = fw_imgdec_mux_init(mux);
    if (err != 0) return @intCast(err);

    var bound_any: bool = false;
    var dec: Ra8Imgdec = .{ .iface = null, .ctx = null };

    err = fw_jpeg_imgdec_bind(&dec);
    if (err == 0 and fw_imgdec_mux_add(mux, &dec) == 0) {
        bound_any = true;
    }

    err = fw_webp_imgdec_bind(&dec, webp_scratch);
    if (err == 0 and fw_imgdec_mux_add(mux, &dec) == 0) {
        bound_any = true;
    }

    const stb_err = ra8_img_imgdec_bind(&dec, stb_scratch);
    if (stb_err == k_ra8_ok and fw_imgdec_mux_add(mux, &dec) == 0) {
        bound_any = true;
    }

    if (!bound_any) return @intCast(k_ra8_err_not_supported);
    return k_ra8_ok;
}

/// Probe `bytes` against each layout in priority order until a mux member matches.
fn probeForLayouts(
    mux: *const Ra8ImgdecMux,
    bytes: [*]const u8,
    byte_count: u32,
    layouts: []const u32,
    out_geom: *Ra8ImgdecGeom,
    out_want: *u32,
) c_int {
    for (layouts) |want| {
        const err = fw_imgdec_mux_probe(mux, bytes, byte_count, want, out_geom, null);
        if (err == @as(u16, @intCast(k_ra8_ok))) {
            out_want.* = want;
            return k_ra8_ok;
        }
        if (err != @as(u16, @intCast(k_ra8_err_not_supported))) {
            return @intCast(err);
        }
    }
    return k_ra8_err_not_supported;
}

/// Map a mux/backend failure onto `reflow_image`'s published error set.
pub fn webpClassify(err: c_int) c_int {
    if (err == k_ra8_ok or err == k_ra8_err_null_ptr or err == k_ra8_err_invalid_arg) {
        return err;
    }
    return k_ra8_err_not_supported;
}

/// Map a decode failure preserving `k_ra8_err_no_mem` alongside argument errors.
fn classifyDecodeErr(err: c_int) c_int {
    if (err == k_ra8_err_no_mem) return k_ra8_err_no_mem;
    return webpClassify(err);
}

/// Compute the aspect-preserving fit rectangle for an image in a box.
///
/// Picks the largest integer scale that maps the source into the box
/// while preserving aspect ratio. The tighter axis is determined by
/// comparing `box_w * src_h` with `box_h * src_w` using i64 products to
/// prevent overflow on large dimensions. Both output dimensions are
/// clamped to at least k_ra8_img_min_edge (1 pixel) so downstream callers
/// never receive a zero-size rectangle.
pub fn fitBox(src_w: i32, src_h: i32, box_w: i32, box_h: i32, fit_w: *i32, fit_h: *i32) void {
    if (src_w <= 0 or src_h <= 0 or box_w <= 0 or box_h <= 0) {
        fit_w.* = k_ra8_img_min_edge;
        fit_h.* = k_ra8_img_min_edge;
        return;
    }
    var sw: i64 = 0;
    var sh: i64 = 0;
    if (@as(i64, box_w) * @as(i64, src_h) <= @as(i64, box_h) * @as(i64, src_w)) {
        // Width is the tighter constraint: fill the box width.
        sw = @as(i64, box_w);
        sh = @divTrunc(@as(i64, src_h) * @as(i64, box_w), @as(i64, src_w));
    } else {
        // Height is the tighter constraint: fill the box height.
        sh = @as(i64, box_h);
        sw = @divTrunc(@as(i64, src_w) * @as(i64, box_h), @as(i64, src_h));
    }
    const max_i32: i64 = std.math.maxInt(i32);
    fit_w.* = @intCast(@min(@max(sw, @as(i64, k_ra8_img_min_edge)), max_i32));
    fit_h.* = @intCast(@min(@max(sh, @as(i64, k_ra8_img_min_edge)), max_i32));
}

/// One destination pixel write. The public path forwards to fw_gfx_pixel
/// (which clips to the bound framebuffer); the unit tests record instead,
/// keeping the blit math testable without the framebuffer stack.
const PixelEmitter = *const fn (x: i32, y: i32, color: u32) void;

fn gfxEmit(x: i32, y: i32, color: u32) void {
    _ = fw_gfx_pixel(x, y, color);
}

/// Nearest-neighbour blit a decoded image into the destination rectangle.
///
/// Iterates over every pixel in the fit_w x fit_h destination rectangle.
/// For each destination pixel (dx, dy) the corresponding source row and
/// column are computed with integer division scaled by i64 products to
/// avoid overflow: map_y = (dy * src_h) / fit_h and
/// map_x = (dx * src_w) / fit_w. The triple/quad at that position in the
/// row-major `pixels` buffer is packed into a 0x00RRGGBB word (the red,
/// green and blue bytes sit at the same offsets in the RGB and RGBA
/// packings, so only the stride differs) and emitted via `emit`.
pub fn blitScaled(pixels: [*]const u8, src_w: i32, src_h: i32, src_bpp: i32, fit_w: i32, fit_h: i32, dst_x: i32, dst_y: i32, emit: PixelEmitter) void {
    if (src_w <= 0 or src_h <= 0 or src_bpp < k_ra8_img_req_rgb or fit_w <= 0 or fit_h <= 0) {
        return;
    }
    var dy: i32 = 0;
    while (dy < fit_h) : (dy += 1) {
        const map_y: usize = @intCast(@divTrunc(@as(i64, dy) * @as(i64, src_h), @as(i64, fit_h)));
        var dx: i32 = 0;
        while (dx < fit_w) : (dx += 1) {
            const map_x: usize = @intCast(@divTrunc(@as(i64, dx) * @as(i64, src_w), @as(i64, fit_w)));
            const idx: usize = (map_y * @as(usize, @intCast(src_w)) + map_x) * @as(usize, @intCast(src_bpp));
            const color: u32 = (@as(u32, pixels[idx + k_ra8_img_ch_r]) << k_ra8_img_shift_r) |
                (@as(u32, pixels[idx + k_ra8_img_ch_g]) << k_ra8_img_shift_g) |
                @as(u32, pixels[idx + k_ra8_img_ch_b]);
            emit(dst_x + dx, dst_y + dy, color);
        }
    }
}

/// Drain transient bookkeeping fields of `arena` while keeping `base`, `cap`,
/// and `high_water` intact.
fn arenaRelease(arena: *Ra8ImgArena) void {
    arena.offset = 0;
    arena.live = 0;
}

/// Convert `px_count` tightly packed RGB or RGBA pixels to 8-bit grayscale
/// using BT.601 integer luma (`(77*R + 150*G + 29*B) >> 8`).
fn packedToGray8(src: [*]const u8, px_count: usize, step: usize, dst: [*]u8) void {
    var i: usize = 0;
    while (i < px_count) : (i += 1) {
        const base = i * step;
        const r: u32 = src[base + k_ra8_img_ch_r];
        const g: u32 = src[base + k_ra8_img_ch_g];
        const b: u32 = src[base + k_ra8_img_ch_b];
        dst[i] = @intCast((r * k_ra8_luma_r + g * k_ra8_luma_g + b * k_ra8_luma_b) >> k_ra8_luma_shift);
    }
}

/// Convert `px_count` tightly packed RGBA8888 pixels to 8-bit grayscale.
///
/// Uses the exact BT.601 integer coefficients used by stb_image (`(77*R +
/// 150*G + 29*B) >> 8`), discarding the alpha channel so PNG and WebP gray8
/// decodes agree byte-for-byte.
pub fn rgbaToGray8(rgba: [*]const u8, px_count: usize, dst: [*]u8) void {
    packedToGray8(rgba, px_count, @intCast(k_ra8_img_req_rgba), dst);
}

/// Convert `px_count` tightly packed RGB888 pixels to 8-bit grayscale.
pub fn rgbToGray8(rgb: [*]const u8, px_count: usize, dst: [*]u8) void {
    packedToGray8(rgb, px_count, @intCast(k_ra8_img_req_rgb), dst);
}

/// Build an aligned WebP scratch view out of the unused suffix past `used`.
fn tailScratchView(arena: *const Ra8ImgArena, used: usize, out_tail_off: *usize) Ra8ImgArena {
    const base_ptr = arena.base orelse {
        out_tail_off.* = arena.cap;
        return .{ .base = null, .cap = 0, .offset = 0, .live = 0, .high_water = 0 };
    };
    if (used >= arena.cap) {
        out_tail_off.* = arena.cap;
        return .{ .base = null, .cap = 0, .offset = 0, .live = 0, .high_water = 0 };
    }
    const rem = arena.cap - used;
    const cur_addr = @intFromPtr(base_ptr) +% used;
    const pad: usize = (16 -% (cur_addr & 15)) & 15;
    if (pad >= rem) {
        out_tail_off.* = arena.cap;
        return .{ .base = null, .cap = 0, .offset = 0, .live = 0, .high_water = 0 };
    }
    const tail_off = used + pad;
    out_tail_off.* = tail_off;
    return .{
        .base = base_ptr + tail_off,
        .cap = arena.cap - tail_off,
        .offset = 0,
        .live = 0,
        .high_water = 0,
    };
}

/// Probe raster container geometry and select a supported destination layout.
fn probeRasterMux(
    bytes: [*]const u8,
    len: usize,
    layouts: []const u32,
    out_geom: *Ra8ImgdecGeom,
    out_want: *u32,
) c_int {
    if (len == 0 or len > @as(usize, std.math.maxInt(c_int))) {
        return k_ra8_err_not_supported;
    }
    var dummy_webp = Ra8ImgArena{ .base = null, .cap = 0, .offset = 0, .live = 0, .high_water = 0 };
    var dummy_stb = Ra8ImgArena{ .base = null, .cap = 0, .offset = 0, .live = 0, .high_water = 0 };
    var mux: Ra8ImgdecMux = undefined;
    const init_err = initDecoderMux(&mux, &dummy_webp, &dummy_stb);
    if (init_err != k_ra8_ok) {
        return webpClassify(init_err);
    }
    const err = probeForLayouts(&mux, bytes, @intCast(len), layouts, out_geom, out_want);
    if (err != k_ra8_ok) {
        return webpClassify(err);
    }
    return k_ra8_ok;
}

/// Carve `canvas_bytes` in the prefix of `arena` and decode via `fw_imgdec_mux`.
fn decodeToArenaPrefix(
    arena: *Ra8ImgArena,
    bytes: [*]const u8,
    byte_count: u32,
    geom: Ra8ImgdecGeom,
    want: u32,
    canvas_bytes: usize,
    out_pixels: *[*]u8,
) c_int {
    const base_ptr = arena.base orelse {
        arenaRelease(arena);
        return k_ra8_err_no_mem;
    };
    if (canvas_bytes == 0 or canvas_bytes > arena.cap or canvas_bytes > @as(usize, std.math.maxInt(u32))) {
        arenaRelease(arena);
        return k_ra8_err_no_mem;
    }

    arena.offset = canvas_bytes;
    arena.live = 1;
    if (canvas_bytes > arena.high_water) {
        arena.high_water = canvas_bytes;
    }

    var webp_tail_off: usize = canvas_bytes;
    var webp_scratch = tailScratchView(arena, canvas_bytes, &webp_tail_off);
    var mux: Ra8ImgdecMux = undefined;
    const init_err = initDecoderMux(&mux, &webp_scratch, arena);
    if (init_err != k_ra8_ok) {
        arenaRelease(arena);
        return classifyDecodeErr(init_err);
    }

    const req = Ra8ImgdecReq{
        .bytes = bytes,
        .byte_count = byte_count,
        .arena = null,
        .dst = base_ptr,
        .dst_bytes = @intCast(canvas_bytes),
        .dst_stride = 0,
        .format = geom.format,
        .want = want,
    };
    var img: Ra8ImgdecImage = undefined;
    const dec_err = fw_imgdec_mux_decode(&mux, &req, &img);
    const webp_peak = webp_tail_off +| webp_scratch.high_water;
    if (webp_peak > arena.high_water) {
        arena.high_water = webp_peak;
    }
    if (dec_err != 0) {
        arenaRelease(arena);
        logErr("img: mux decode failed");
        return classifyDecodeErr(@intCast(dec_err));
    }

    out_pixels.* = base_ptr;
    return k_ra8_ok;
}

/// Probe an image's intrinsic dimensions without a full decode.
///
/// Lets the layout pass size an `<img>` box from the source dimensions
/// before deciding to decode + blit. Allocates nothing. SVG is not a
/// raster: its intrinsic size comes from the document. Raster headers
/// route through `fw_imgdec_mux_probe`.
pub fn ra8_img_probe_size(bytes: ?[*]const u8, len: usize, out_w: ?*i32, out_h: ?*i32) callconv(.c) c_int {
    const b = bytes orelse {
        logErr("probe: null bytes");
        return k_ra8_err_null_ptr;
    };
    const ow = out_w orelse {
        logErr("probe: null out_w");
        return k_ra8_err_null_ptr;
    };
    const oh = out_h orelse {
        logErr("probe: null out_h");
        return k_ra8_err_null_ptr;
    };

    if (ra8_svg_is_svg(b, len)) {
        return ra8_svg_size(b, len, ow, oh);
    }

    const probe_layouts = [_]u32{ imgdec.k_ra8_imgdec_pixel_rgb888, imgdec.k_ra8_imgdec_pixel_rgba8888 };
    var geom: Ra8ImgdecGeom = undefined;
    var want: u32 = 0;
    const err = probeRasterMux(b, len, &probe_layouts, &geom, &want);
    if (err != k_ra8_ok) {
        logErr("probe: unsupported or invalid image");
        return err;
    }
    const w_i32 = std.math.cast(i32, geom.width_px) orelse return k_ra8_err_invalid_size;
    const h_i32 = std.math.cast(i32, geom.height_px) orelse return k_ra8_err_invalid_size;
    ow.* = w_i32;
    oh.* = h_i32;
    return k_ra8_ok;
}

/// Decode `bytes` and blit it, scaled to fit, into the bound framebuffer.
///
/// Routes JPEG/PNG/GIF/BMP/WebP through `fw_imgdec_mux_decode` into a
/// caller-arena prefix buffer while backends draw transient scratch from
/// the aligned tail, computes a fit rectangle inside `box_w x box_h`, then
/// nearest-neighbour blits the scaled image via fw_gfx. `arena` is reset
/// on every return path after argument validation.
pub fn ra8_img_decode_blit(arena: ?*Ra8ImgArena, bytes: ?[*]const u8, len: usize, dst_x: i32, dst_y: i32, box_w: i32, box_h: i32, out_w: ?*i32, out_h: ?*i32) callconv(.c) c_int {
    const a = arena orelse {
        logErr("blit: null arena");
        return k_ra8_err_null_ptr;
    };
    const b = bytes orelse {
        logErr("blit: null bytes");
        return k_ra8_err_null_ptr;
    };
    if ((len == 0) or (box_w < k_ra8_img_min_edge) or (box_h < k_ra8_img_min_edge)) {
        logErr("blit: empty input or box");
        return k_ra8_err_invalid_arg;
    }

    const blit_layouts = [_]u32{ imgdec.k_ra8_imgdec_pixel_rgb888, imgdec.k_ra8_imgdec_pixel_rgba8888 };
    var geom: Ra8ImgdecGeom = undefined;
    var want: u32 = 0;
    const probe_err = probeRasterMux(b, len, &blit_layouts, &geom, &want);
    if (probe_err != k_ra8_ok) {
        arenaRelease(a);
        return probe_err;
    }

    const bpp = fw_imgdec_pixel_bytes(want);
    const px_count = std.math.mul(usize, geom.width_px, geom.height_px) catch {
        arenaRelease(a);
        return k_ra8_err_no_mem;
    };
    const canvas_bytes = std.math.mul(usize, px_count, bpp) catch {
        arenaRelease(a);
        return k_ra8_err_no_mem;
    };

    if (len > std.math.maxInt(u32) or geom.width_px == 0 or geom.height_px == 0 or
        geom.width_px > std.math.maxInt(i32) or geom.height_px > std.math.maxInt(i32) or
        bpp < @as(u32, @intCast(k_ra8_img_req_rgb)))
    {
        arenaRelease(a);
        return k_ra8_err_invalid_arg;
    }
    var pixels: [*]u8 = undefined;
    const dec_err = decodeToArenaPrefix(a, b, @intCast(len), geom, want, canvas_bytes, &pixels);
    if (dec_err != k_ra8_ok) {
        return dec_err;
    }

    var fit_w: i32 = 0;
    var fit_h: i32 = 0;
    fitBox(@intCast(geom.width_px), @intCast(geom.height_px), box_w, box_h, &fit_w, &fit_h);
    const is_unscaled_rgb888 = (fit_w == @as(i32, @intCast(geom.width_px))) and
        (fit_h == @as(i32, @intCast(geom.height_px))) and
        (bpp == @as(u32, @intCast(k_ra8_img_req_rgb))) and
        (fit_w <= std.math.maxInt(u16)) and (fit_h <= std.math.maxInt(u16));
    if (is_unscaled_rgb888) {
        if (fw_gfx_blit(pixels, @intCast(fit_w), @intCast(fit_h), @intCast(k_ra8_img_req_rgb), dst_x, dst_y) != 0) {
            blitScaled(pixels, @intCast(geom.width_px), @intCast(geom.height_px), @intCast(bpp), fit_w, fit_h, dst_x, dst_y, gfxEmit);
        }
    } else {
        blitScaled(pixels, @intCast(geom.width_px), @intCast(geom.height_px), @intCast(bpp), fit_w, fit_h, dst_x, dst_y, gfxEmit);
    }
    arenaRelease(a);

    if (out_w) |p| {
        p.* = fit_w;
    }
    if (out_h) |p| {
        p.* = fit_h;
    }
    return k_ra8_ok;
}

/// Decode raster `bytes` to tightly packed gray8 using caller-owned storage.
pub fn ra8_img_decode_gray8(
    arena: ?*Ra8ImgArena,
    bytes: ?[*]const u8,
    len: usize,
    dst: ?[*]u8,
    dst_cap: usize,
    out_w: ?*u32,
    out_h: ?*u32,
) callconv(.c) c_int {
    if (arena == null or bytes == null or dst == null or out_w == null or out_h == null) {
        logErr("gray8: null argument");
        return k_ra8_err_null_ptr;
    }
    const a = arena orelse return k_ra8_err_null_ptr;
    const b = bytes orelse return k_ra8_err_null_ptr;
    const d = dst orelse return k_ra8_err_null_ptr;
    const ow = out_w orelse return k_ra8_err_null_ptr;
    const oh = out_h orelse return k_ra8_err_null_ptr;
    if (len == 0 or dst_cap == 0 or len > @as(usize, std.math.maxInt(c_int))) {
        logErr("gray8: empty or oversized input");
        return k_ra8_err_invalid_arg;
    }
    if (ra8_svg_is_svg(b, len)) {
        logErr("gray8: svg is not raster");
        return k_ra8_err_not_supported;
    }

    const gray_layouts = [_]u32{
        imgdec.k_ra8_imgdec_pixel_grey8,
        imgdec.k_ra8_imgdec_pixel_rgb888,
        imgdec.k_ra8_imgdec_pixel_rgba8888,
    };
    var geom: Ra8ImgdecGeom = undefined;
    var want: u32 = 0;
    const probe_err = probeRasterMux(b, len, &gray_layouts, &geom, &want);
    if (probe_err != k_ra8_ok) {
        arenaRelease(a);
        return probe_err;
    }

    const px_count = std.math.mul(usize, geom.width_px, geom.height_px) catch {
        arenaRelease(a);
        return k_ra8_err_no_mem;
    };
    if (dst_cap < px_count or px_count > std.math.maxInt(u32)) {
        arenaRelease(a);
        logErr("gray8: dst buffer too small");
        return k_ra8_err_no_mem;
    }

    if (want == imgdec.k_ra8_imgdec_pixel_grey8) {
        a.offset = 0;
        a.live = 0;
        var dummy_webp = Ra8ImgArena{ .base = null, .cap = 0, .offset = 0, .live = 0, .high_water = 0 };
        var mux: Ra8ImgdecMux = undefined;
        const init_err = initDecoderMux(&mux, &dummy_webp, a);
        if (init_err != k_ra8_ok) {
            arenaRelease(a);
            return classifyDecodeErr(init_err);
        }
        const req = Ra8ImgdecReq{
            .bytes = b,
            .byte_count = @intCast(len),
            .arena = null,
            .dst = d,
            .dst_bytes = @intCast(px_count),
            .dst_stride = 0,
            .format = geom.format,
            .want = want,
        };
        var img: Ra8ImgdecImage = undefined;
        const dec_err = fw_imgdec_mux_decode(&mux, &req, &img);
        arenaRelease(a);
        if (dec_err != 0) {
            logErr("gray8: mux decode failed");
            return classifyDecodeErr(@intCast(dec_err));
        }
        ow.* = img.width_px;
        oh.* = img.height_px;
        return k_ra8_ok;
    }

    const bpp = fw_imgdec_pixel_bytes(want);
    if (bpp < @as(u32, @intCast(k_ra8_img_req_rgb))) {
        arenaRelease(a);
        return k_ra8_err_not_supported;
    }
    const canvas_bytes = std.math.mul(usize, px_count, bpp) catch {
        arenaRelease(a);
        return k_ra8_err_no_mem;
    };
    var pixels: [*]u8 = undefined;
    const dec_err = decodeToArenaPrefix(a, b, @intCast(len), geom, want, canvas_bytes, &pixels);
    if (dec_err != k_ra8_ok) {
        return dec_err;
    }
    packedToGray8(pixels, px_count, @intCast(bpp), d);
    arenaRelease(a);
    ow.* = geom.width_px;
    oh.* = geom.height_px;
    return k_ra8_ok;
}

const image = @This();
// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

// Unit tests for zero-heap raster image decode and scaling (`src/reflow_image.zig`).

const testing = std.testing;

test "fit box fills the tighter width axis" {
    var fw: i32 = 0;
    var fh: i32 = 0;
    image.fitBox(100, 50, 40, 100, &fw, &fh);
    try testing.expectEqual(@as(i32, 40), fw);
    try testing.expectEqual(@as(i32, 20), fh);
}

test "fit box fills the tighter height axis" {
    var fw: i32 = 0;
    var fh: i32 = 0;
    image.fitBox(50, 100, 100, 40, &fw, &fh);
    try testing.expectEqual(@as(i32, 20), fw);
    try testing.expectEqual(@as(i32, 40), fh);
}

test "fit box clamps degenerate scales to the minimum edge" {
    var fw: i32 = 0;
    var fh: i32 = 0;
    image.fitBox(1000, 2, 10, 10, &fw, &fh);
    try testing.expectEqual(@as(i32, 10), fw);
    try testing.expectEqual(@as(i32, 1), fh);
}

test "fit box uses i64 products on large dimensions" {
    var fw: i32 = 0;
    var fh: i32 = 0;
    image.fitBox(60000, 60000, 30000, 30000, &fw, &fh);
    try testing.expectEqual(@as(i32, 30000), fw);
    try testing.expectEqual(@as(i32, 30000), fh);
}

const t_max_emit = 256;
var t_xy: [t_max_emit][2]i32 = undefined;
var t_color: [t_max_emit]u32 = undefined;
var t_count: usize = 0;

fn tEmit(x: i32, y: i32, color: u32) void {
    if (t_count < t_max_emit) {
        t_xy[t_count] = .{ x, y };
        t_color[t_count] = color;
    }
    t_count += 1;
}

fn tReset() void {
    t_count = 0;
}

test "blit maps 1:1 for an unscaled image and packs 0x00RRGGBB" {
    const px = [_]u8{
        0x10, 0x20, 0x30,
        0x40, 0x50, 0x60,
        0x70, 0x80, 0x90,
        0xa0, 0xb0, 0xc0,
    };
    tReset();
    image.blitScaled(&px, 2, 2, 3, 2, 2, 5, 7, tEmit);
    try testing.expectEqual(@as(usize, 4), t_count);
    try testing.expectEqual([2]i32{ 5, 7 }, t_xy[0]);
    try testing.expectEqual([2]i32{ 6, 7 }, t_xy[1]);
    try testing.expectEqual([2]i32{ 5, 8 }, t_xy[2]);
    try testing.expectEqual([2]i32{ 6, 8 }, t_xy[3]);
    try testing.expectEqual(@as(u32, 0x102030), t_color[0]);
    try testing.expectEqual(@as(u32, 0x405060), t_color[1]);
    try testing.expectEqual(@as(u32, 0x708090), t_color[2]);
    try testing.expectEqual(@as(u32, 0xa0b0c0), t_color[3]);
}

test "blit picks nearest-neighbour source columns when downscaling" {
    const px = [_]u8{
        1,  2,  3,
        4,  5,  6,
        7,  8,  9,
        10, 11, 12,
    };
    tReset();
    image.blitScaled(&px, 4, 1, 3, 2, 1, 0, 0, tEmit);
    try testing.expectEqual(@as(usize, 2), t_count);
    try testing.expectEqual(@as(u32, 0x010203), t_color[0]);
    try testing.expectEqual(@as(u32, 0x070809), t_color[1]);
}

test "blit strides by src_bpp for RGBA sources" {
    const px = [_]u8{
        0x11, 0x22, 0x33, 0xff,
        0x44, 0x55, 0x66, 0x80,
    };
    tReset();
    image.blitScaled(&px, 1, 2, 4, 1, 2, 0, 0, tEmit);
    try testing.expectEqual(@as(usize, 2), t_count);
    try testing.expectEqual(@as(u32, 0x112233), t_color[0]);
    try testing.expectEqual(@as(u32, 0x445566), t_color[1]);
}

test "webp classification passes the shared statuses through" {
    try testing.expectEqual(image.k_ra8_ok, image.webpClassify(image.k_ra8_ok));
    try testing.expectEqual(image.k_ra8_err_null_ptr, image.webpClassify(image.k_ra8_err_null_ptr));
    try testing.expectEqual(image.k_ra8_err_invalid_arg, image.webpClassify(image.k_ra8_err_invalid_arg));
    try testing.expectEqual(image.k_ra8_err_not_supported, image.webpClassify(image.k_ra8_err_not_supported));
    try testing.expectEqual(image.k_ra8_err_not_supported, image.webpClassify(image.k_ra8_err_no_mem));
    try testing.expectEqual(image.k_ra8_err_not_supported, image.webpClassify(0x105));
}

test "decode blit rejects a null arena and null bytes" {
    try testing.expectEqual(image.k_ra8_err_null_ptr, image.ra8_img_decode_blit(null, "x", 1, 0, 0, 1, 1, null, null));
    var scratch = Ra8ImgArena{ .base = null, .cap = 16, .offset = 0, .live = 0, .high_water = 0 };
    try testing.expectEqual(image.k_ra8_err_null_ptr, image.ra8_img_decode_blit(&scratch, null, 1, 0, 0, 1, 1, null, null));
}

test "decode blit rejects an empty input or an empty box" {
    var scratch = Ra8ImgArena{ .base = null, .cap = 16, .offset = 0, .live = 0, .high_water = 0 };
    try testing.expectEqual(image.k_ra8_err_invalid_arg, image.ra8_img_decode_blit(&scratch, "x", 0, 0, 0, 1, 1, null, null));
    try testing.expectEqual(image.k_ra8_err_invalid_arg, image.ra8_img_decode_blit(&scratch, "x", 1, 0, 0, 0, 1, null, null));
    try testing.expectEqual(image.k_ra8_err_invalid_arg, image.ra8_img_decode_blit(&scratch, "x", 1, 0, 0, 1, 0, null, null));
}

test "decode blit drains the arena on the decode-failure path" {
    var backing: [64]u8 = undefined;
    var scratch = Ra8ImgArena{
        .base = &backing,
        .cap = backing.len,
        .offset = 24,
        .live = 3,
        .high_water = 24,
    };
    try testing.expectEqual(image.k_ra8_err_not_supported, image.ra8_img_decode_blit(&scratch, "x", 1, 0, 0, 1, 1, null, null));
    try testing.expectEqual(@as(usize, 0), scratch.offset);
    try testing.expectEqual(@as(usize, 0), scratch.live);
    try testing.expectEqual(@as(usize, 24), scratch.high_water);
}

test "probe rejects the seam's not-supported stack" {
    var w: i32 = 0;
    var h: i32 = 0;
    try testing.expectEqual(image.k_ra8_err_not_supported, image.ra8_img_probe_size("x", 1, &w, &h));
}

test "probe rejects null arguments" {
    var w: i32 = 0;
    var h: i32 = 0;
    try testing.expectEqual(image.k_ra8_err_null_ptr, image.ra8_img_probe_size(null, 1, &w, &h));
    try testing.expectEqual(image.k_ra8_err_null_ptr, image.ra8_img_probe_size("x", 1, null, &h));
    try testing.expectEqual(image.k_ra8_err_null_ptr, image.ra8_img_probe_size("x", 1, &w, null));
}

test "rgbaToGray8 matches BT.601 integer luma and ignores alpha" {
    const rgba = [_]u8{
        255, 0,   0,   0x11,
        0,   255, 0,   0x22,
        0,   0,   255, 0x33,
        255, 255, 255, 0x00,
    };
    var gray: [4]u8 = undefined;
    image.rgbaToGray8(&rgba, 4, &gray);
    try testing.expectEqual([4]u8{ 76, 149, 28, 255 }, gray);
}

test "rgbToGray8 matches BT.601 integer luma" {
    const rgb = [_]u8{
        255, 0,   0,
        0,   255, 0,
        0,   0,   255,
        255, 255, 255,
    };
    var gray: [4]u8 = undefined;
    image.rgbToGray8(&rgb, 4, &gray);
    try testing.expectEqual([4]u8{ 76, 149, 28, 255 }, gray);
}

test "decode gray8 rejects null arguments and invalid sizes" {
    var scratch = Ra8ImgArena{ .base = null, .cap = 16, .offset = 0, .live = 0, .high_water = 0 };
    var dst: [4]u8 = undefined;
    var w: u32 = 0;
    var h: u32 = 0;
    try testing.expectEqual(image.k_ra8_err_null_ptr, image.ra8_img_decode_gray8(null, "x", 1, &dst, dst.len, &w, &h));
    try testing.expectEqual(image.k_ra8_err_null_ptr, image.ra8_img_decode_gray8(&scratch, null, 1, &dst, dst.len, &w, &h));
    try testing.expectEqual(image.k_ra8_err_null_ptr, image.ra8_img_decode_gray8(&scratch, "x", 1, null, dst.len, &w, &h));
    try testing.expectEqual(image.k_ra8_err_null_ptr, image.ra8_img_decode_gray8(&scratch, "x", 1, &dst, dst.len, null, &h));
    try testing.expectEqual(image.k_ra8_err_null_ptr, image.ra8_img_decode_gray8(&scratch, "x", 1, &dst, dst.len, &w, null));
    try testing.expectEqual(image.k_ra8_err_invalid_arg, image.ra8_img_decode_gray8(&scratch, "x", 0, &dst, dst.len, &w, &h));
    try testing.expectEqual(image.k_ra8_err_invalid_arg, image.ra8_img_decode_gray8(&scratch, "x", 1, &dst, 0, &w, &h));
}

test "decode gray8 drains the arena on the decode-failure path" {
    var backing: [64]u8 = undefined;
    var scratch = Ra8ImgArena{
        .base = &backing,
        .cap = backing.len,
        .offset = 16,
        .live = 2,
        .high_water = 16,
    };
    var dst: [4]u8 = undefined;
    var w: u32 = 0;
    var h: u32 = 0;
    try testing.expectEqual(image.k_ra8_err_not_supported, image.ra8_img_decode_gray8(&scratch, "x", 1, &dst, dst.len, &w, &h));
    try testing.expectEqual(@as(usize, 0), scratch.offset);
    try testing.expectEqual(@as(usize, 0), scratch.live);
    try testing.expectEqual(@as(usize, 16), scratch.high_water);
}

test "fitBox and blitScaled guard non-positive dimensions safely" {
    var fw: i32 = 0;
    var fh: i32 = 0;
    image.fitBox(0, 10, 40, 40, &fw, &fh);
    try testing.expectEqual(@as(i32, 1), fw);
    try testing.expectEqual(@as(i32, 1), fh);
    image.fitBox(10, -5, 40, 40, &fw, &fh);
    try testing.expectEqual(@as(i32, 1), fw);
    try testing.expectEqual(@as(i32, 1), fh);

    const px = [_]u8{ 1, 2, 3 };
    tReset();
    image.blitScaled(&px, 0, 1, 3, 1, 1, 0, 0, tEmit);
    image.blitScaled(&px, 1, 1, 2, 1, 1, 0, 0, tEmit);
    image.blitScaled(&px, 1, 1, 3, 0, 1, 0, 0, tEmit);
    try testing.expectEqual(@as(usize, 0), t_count);

    var backing: [16]u8 = undefined;
    const arena = Ra8ImgArena{ .base = &backing, .cap = backing.len, .offset = 0, .live = 0, .high_water = 0 };
    var tail_off: usize = 0;
    const tail = tailScratchView(&arena, backing.len + 4, &tail_off);
    try testing.expect(tail.base == null);
    try testing.expectEqual(@as(usize, 0), tail.cap);
    try testing.expectEqual(backing.len, tail_off);
}
