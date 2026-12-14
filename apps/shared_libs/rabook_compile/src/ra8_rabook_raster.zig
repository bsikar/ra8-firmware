//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Caller-arena raster normalizer for RABOOK image records
//! (`ra8_rabook_raster_encode`).

const std = @import("std");
const t = @import("rabook_types");
const ra8_imgdec = @import("ra8_imgdec");
const ra8_jpeg = @import("ra8_jpeg");
const webp = @import("webp");

const k_imgdec_mux_max: usize = 4;
const k_imgdec_format_none: u32 = 0;
const k_imgdec_format_jpeg: u32 = 1 << 0;
const k_imgdec_format_webp: u32 = 1 << 2;
const k_imgdec_pixel_grey8: u32 = 1 << 0;
const k_imgdec_pixel_rgb888: u32 = 1 << 1;
const k_imgdec_pixel_rgba8888: u32 = 1 << 2;
const k_imgdec_sniff_bytes: usize = 12;

const k_rgb_bytes_per_px: u32 = 3;
const k_rgba_bytes_per_px: u32 = 4;
const k_luma_r: u32 = 77;
const k_luma_g: u32 = 150;
const k_luma_b: u32 = 29;
const k_luma_shift: u5 = 8;

const ImgdecReq = extern struct {
    bytes: ?[*]const u8 = null,
    byte_count: u32 = 0,
    arena: ?*anyopaque = null,
    dst: ?[*]u8 = null,
    dst_bytes: u32 = 0,
    dst_stride: u32 = 0,
    format: u32 = 0,
    want: u32 = 0,
};

const ImgdecImage = extern struct {
    width_px: u32 = 0,
    height_px: u32 = 0,
    stride: u32 = 0,
    used_bytes: u32 = 0,
    format: u32 = 0,
    pixel: u32 = 0,
    had_alpha: bool = false,
};

const ImgdecGeom = extern struct {
    format: u32 = 0,
    width_px: u32 = 0,
    height_px: u32 = 0,
};

const ImgdecHandle = extern struct {
    iface: ?*const anyopaque = null,
    ctx: ?*anyopaque = null,
};

const ImgdecMux = extern struct {
    members: [k_imgdec_mux_max]ImgdecHandle = @splat(.{}),
    count: u32 = 0,
};

const DecodedRaster = struct {
    gray: [*]const u8,
    stb_pixels: ?[*]u8,
    width: u16,
    height: u16,
    webp: bool,
};

const ra8_imgdec_sniff = ra8_imgdec.c_abi.ra8_imgdec_sniff;
const ra8_imgdec_pixel_bytes = ra8_imgdec.c_abi.ra8_imgdec_pixel_bytes;
inline fn ra8_imgdec_mux_init(mux: *ImgdecMux) t.ra8_err_t { return ra8_imgdec.c_abi.ra8_imgdec_mux_init(mux); }
inline fn ra8_imgdec_mux_add(mux: *ImgdecMux, dec: *const ImgdecHandle) t.ra8_err_t { return ra8_imgdec.c_abi.ra8_imgdec_mux_add(mux, dec); }
inline fn ra8_imgdec_mux_probe(mux: *const ImgdecMux, bytes: ?[*]const u8, byte_count: u32, pixel: u32, out_geom: *ImgdecGeom, out_member: ?*?*const ImgdecHandle) t.ra8_err_t {
    return ra8_imgdec.c_abi.ra8_imgdec_mux_probe(mux, bytes, byte_count, pixel, out_geom, @ptrCast(out_member));
}
inline fn ra8_imgdec_mux_decode(mux: *const ImgdecMux, req: *const ImgdecReq, out: *ImgdecImage) t.ra8_err_t {
    return ra8_imgdec.c_abi.ra8_imgdec_mux_decode(mux, req, out);
}
const ra8_imgdec_scratch_init = ra8_imgdec.c_abi.ra8_imgdec_scratch_init;
const ra8_imgdec_scratch_alloc = ra8_imgdec.c_abi.ra8_imgdec_scratch_alloc;
const ra8_imgdec_scratch_free = ra8_imgdec.c_abi.ra8_imgdec_scratch_free;
inline fn ra8_jpeg_imgdec_bind(out: *ImgdecHandle) t.ra8_err_t { return ra8_jpeg.abi.imgdecBind(out); }
inline fn ra8_webp_imgdec_bind(out: *ImgdecHandle, scratch: *t.ImgdecScratch) t.ra8_err_t { return webp.abi.webpImgdecBind(out, scratch); }
extern fn ra8_img_imgdec_bind(out: *ImgdecHandle, scratch: *t.ImgdecScratch) callconv(.c) t.ra8_err_t;

extern fn ra8_rabook_gray4_output_dims(src_w: u16, src_h: u16, max_edge: u16, out_w: *u16, out_h: *u16) callconv(.c) void;
extern fn ra8_rabook_gray4_downscale(src: [*]const u8, src_w: u16, src_h: u16, dst: [*]u8, dst_w: u16, dst_h: u16) callconv(.c) t.ra8_err_t;
extern fn ra8_rabook_gray4_encode(gray: [*]const u8, w: u16, h: u16, out: [*]u8, out_cap: u32, out_size: *u32) callconv(.c) t.ra8_err_t;
extern fn ra8_rabook_gray8_encode(gray: [*]const u8, w: u16, h: u16, out: [*]u8, out_cap: u32, out_size: *u32) callconv(.c) t.ra8_err_t;

fn packedToGray(frame: [*]u8, pixels: u32, step: u32) void {
    for (0..pixels) |i| {
        const p = i * step;
        const y = (@as(u32, frame[p]) * k_luma_r) +
            (@as(u32, frame[p + 1]) * k_luma_g) +
            (@as(u32, frame[p + 2]) * k_luma_b);
        frame[i] = @intCast(y >> k_luma_shift);
    }
}

fn outputDims(src_w: u16, src_h: u16, max_edge: u16) struct { w: u16, h: u16 } {
    if (max_edge == 0) return .{ .w = src_w, .h = src_h };
    var w: u16 = 0;
    var h: u16 = 0;
    ra8_rabook_gray4_output_dims(src_w, src_h, max_edge, &w, &h);
    return .{ .w = w, .h = h };
}

fn scaleGray(
    src_gray: [*]const u8,
    src_w: u16,
    src_h: u16,
    out_w: u16,
    out_h: u16,
    ws: *t.RasterWorkspace,
    out_gray: *[*]const u8,
) t.ra8_err_t {
    if (src_w == out_w and src_h == out_h) {
        out_gray.* = src_gray;
        return t.k_ra8_ok;
    }
    const pixels: usize = @as(usize, out_w) * out_h;
    const dst = ws.gray orelse return t.k_ra8_err_no_mem;
    if (pixels > ws.gray_cap) return t.k_ra8_err_no_mem;
    const rc = ra8_rabook_gray4_downscale(src_gray, src_w, src_h, dst, out_w, out_h);
    if (rc == t.k_ra8_ok) out_gray.* = dst;
    return rc;
}

fn encodeGray(
    gray: [*]const u8,
    w: u16,
    h: u16,
    pixel_format: u8,
    encoded: [*]u8,
    encoded_cap: usize,
    out_size: *u32,
) t.ra8_err_t {
    const bounded_cap: u32 = @intCast(@min(encoded_cap, std.math.maxInt(u32)));
    if (pixel_format == t.k_book_pixfmt_gray8) {
        return ra8_rabook_gray8_encode(gray, w, h, encoded, bounded_cap, out_size);
    }
    return ra8_rabook_gray4_encode(gray, w, h, encoded, bounded_cap, out_size);
}

fn initMux(mux: *ImgdecMux, ws: *t.RasterWorkspace) t.ra8_err_t {
    var rc = ra8_imgdec_mux_init(mux);
    if (rc != t.k_ra8_ok) return rc;

    var dec = ImgdecHandle{};
    rc = ra8_jpeg_imgdec_bind(&dec);
    if (rc != t.k_ra8_ok) return rc;
    rc = ra8_imgdec_mux_add(mux, &dec);
    if (rc != t.k_ra8_ok) return rc;

    if (ws.webp_arena) |arena| {
        rc = ra8_webp_imgdec_bind(&dec, arena);
        if (rc != t.k_ra8_ok) return rc;
        rc = ra8_imgdec_mux_add(mux, &dec);
        if (rc != t.k_ra8_ok) return rc;
    }
    if (ws.stb_arena) |arena| {
        rc = ra8_img_imgdec_bind(&dec, arena);
        if (rc != t.k_ra8_ok) return rc;
        rc = ra8_imgdec_mux_add(mux, &dec);
        if (rc != t.k_ra8_ok) return rc;
    }
    return t.k_ra8_ok;
}

fn wantForFormat(format: u32) u32 {
    return switch (format) {
        k_imgdec_format_webp => k_imgdec_pixel_rgba8888,
        k_imgdec_format_jpeg => k_imgdec_pixel_rgb888,
        else => k_imgdec_pixel_grey8,
    };
}

fn probeRaster(
    mux: *const ImgdecMux,
    source: [*]const u8,
    source_size: u32,
    want: u32,
    out_geom: *ImgdecGeom,
) t.ra8_err_t {
    const rc = ra8_imgdec_mux_probe(mux, source, source_size, want, out_geom, null);
    if (rc == t.k_ra8_err_invalid_size) return t.k_ra8_err_invalid_size;
    if (rc != t.k_ra8_ok) return t.k_ra8_err_validation_failed;
    if (out_geom.width_px == 0 or out_geom.height_px == 0 or
        out_geom.width_px > std.math.maxInt(u16) or out_geom.height_px > std.math.maxInt(u16))
    {
        return t.k_ra8_err_invalid_size;
    }
    return t.k_ra8_ok;
}

fn decodeWebp(
    mux: *const ImgdecMux,
    source: [*]const u8,
    source_size: u32,
    geom: *const ImgdecGeom,
    ws: *t.RasterWorkspace,
    out_gray: *[*]const u8,
) t.ra8_err_t {
    const frame_size = @as(u64, geom.width_px) * geom.height_px * k_rgba_bytes_per_px;
    if (frame_size > ws.rgba_cap) return t.k_ra8_err_no_mem;
    const rgba = ws.rgba orelse return t.k_ra8_err_no_mem;

    const req = ImgdecReq{
        .bytes = source,
        .byte_count = source_size,
        .dst = rgba,
        .dst_bytes = @intCast(frame_size),
        .format = geom.format,
        .want = k_imgdec_pixel_rgba8888,
    };
    var img = ImgdecImage{};
    const rc = ra8_imgdec_mux_decode(mux, &req, &img);
    if (rc != t.k_ra8_ok) return rc;

    packedToGray(rgba, img.width_px * img.height_px, k_rgba_bytes_per_px);
    out_gray.* = rgba;
    return t.k_ra8_ok;
}

fn decodeArenaPrefix(
    mux: *const ImgdecMux,
    source: [*]const u8,
    source_size: u32,
    geom: *const ImgdecGeom,
    want: u32,
    ws: *t.RasterWorkspace,
    out_pixels: *?[*]u8,
) t.ra8_err_t {
    const bpp = ra8_imgdec_pixel_bytes(want);
    const frame = @as(u64, geom.width_px) * geom.height_px * bpp;
    if (bpp == 0 or frame == 0 or frame > std.math.maxInt(u32) or frame > std.math.maxInt(usize)) {
        return t.k_ra8_err_invalid_size;
    }

    const arena = ws.stb_arena orelse return t.k_ra8_err_no_mem;
    if (ra8_imgdec_scratch_init(arena, arena.base, arena.cap) != t.k_ra8_ok) {
        return t.k_ra8_err_no_mem;
    }
    const pixels = ra8_imgdec_scratch_alloc(arena, @intCast(frame)) orelse return t.k_ra8_err_no_mem;

    const req = ImgdecReq{
        .bytes = source,
        .byte_count = source_size,
        .dst = pixels,
        .dst_bytes = @intCast(frame),
        .format = geom.format,
        .want = want,
    };
    var img = ImgdecImage{};
    const rc = ra8_imgdec_mux_decode(mux, &req, &img);
    if (rc != t.k_ra8_ok) {
        ra8_imgdec_scratch_free(arena, pixels);
        if (rc == t.k_ra8_err_no_mem or rc == t.k_ra8_err_invalid_size) return rc;
        return t.k_ra8_err_validation_failed;
    }
    if (want == k_imgdec_pixel_rgb888) {
        packedToGray(pixels, img.width_px * img.height_px, k_rgb_bytes_per_px);
    }
    out_pixels.* = pixels;
    return t.k_ra8_ok;
}

fn decodeSource(
    source: [*]const u8,
    source_size: usize,
    ws: *t.RasterWorkspace,
) struct { err: t.ra8_err_t, decoded: ?DecodedRaster } {
    if (source_size > std.math.maxInt(c_int)) {
        return .{ .err = t.k_ra8_err_invalid_size, .decoded = null };
    }
    const window: u32 = @intCast(@min(source_size, k_imgdec_sniff_bytes));
    var format: u32 = k_imgdec_format_none;
    if (ra8_imgdec_sniff(source, window, &format) != t.k_ra8_ok) {
        return .{ .err = t.k_ra8_err_validation_failed, .decoded = null };
    }

    const is_webp = format == k_imgdec_format_webp;
    if (is_webp) {
        if (ws.webp_arena == null or ws.rgba == null) {
            return .{ .err = t.k_ra8_err_no_mem, .decoded = null };
        }
    } else if (ws.stb_arena == null) {
        return .{ .err = t.k_ra8_err_no_mem, .decoded = null };
    }

    var mux = ImgdecMux{};
    var rc = initMux(&mux, ws);
    if (rc != t.k_ra8_ok) return .{ .err = rc, .decoded = null };

    const want = wantForFormat(format);
    var geom = ImgdecGeom{};
    rc = probeRaster(&mux, source, @intCast(source_size), want, &geom);
    if (rc != t.k_ra8_ok) return .{ .err = rc, .decoded = null };

    const width: u16 = @intCast(geom.width_px);
    const height: u16 = @intCast(geom.height_px);
    if (is_webp) {
        var gray: [*]const u8 = undefined;
        rc = decodeWebp(&mux, source, @intCast(source_size), &geom, ws, &gray);
        if (rc != t.k_ra8_ok) return .{ .err = rc, .decoded = null };
        return .{ .err = t.k_ra8_ok, .decoded = .{ .gray = gray, .stb_pixels = null, .width = width, .height = height, .webp = true } };
    }

    var stb_pixels: ?[*]u8 = null;
    rc = decodeArenaPrefix(&mux, source, @intCast(source_size), &geom, want, ws, &stb_pixels);
    if (rc != t.k_ra8_ok) return .{ .err = rc, .decoded = null };
    return .{ .err = t.k_ra8_ok, .decoded = .{ .gray = stb_pixels.?, .stb_pixels = stb_pixels, .width = width, .height = height, .webp = false } };
}

fn encodeSource(
    source: [*]const u8,
    source_size: usize,
    max_edge: u16,
    pixel_format: u8,
    ws: *t.RasterWorkspace,
    encoded: [*]u8,
    encoded_cap: usize,
    result: *t.RasterResult,
) t.ra8_err_t {
    const dec_res = decodeSource(source, source_size, ws);
    if (dec_res.err != t.k_ra8_ok) return dec_res.err;
    const decoded = dec_res.decoded.?;

    const dims = outputDims(decoded.width, decoded.height, max_edge);
    var scaled: [*]const u8 = undefined;
    var rc = scaleGray(decoded.gray, decoded.width, decoded.height, dims.w, dims.h, ws, &scaled);
    if (rc == t.k_ra8_ok) {
        rc = encodeGray(scaled, dims.w, dims.h, pixel_format, encoded, encoded_cap, &result.encoded_size);
    }
    if (!decoded.webp) {
        if (decoded.stb_pixels) |px| {
            if (ws.stb_arena) |arena| ra8_imgdec_scratch_free(arena, px);
        }
    }
    if (rc != t.k_ra8_ok) {
        result.* = .{};
        return rc;
    }
    result.width = dims.w;
    result.height = dims.h;
    result.pixel_format = pixel_format;
    return t.k_ra8_ok;
}

/// Decode, optionally downscale, and pack an encoded raster image into gray4/gray8.
pub export fn ra8_rabook_raster_encode(
    source_opt: ?[*]const u8,
    source_size: usize,
    max_edge: u16,
    pixel_format: u8,
    ws_opt: ?*t.RasterWorkspace,
    encoded_opt: ?[*]u8,
    encoded_cap: usize,
    result_opt: ?*t.RasterResult,
) callconv(.c) t.ra8_err_t {
    const source = source_opt orelse return t.k_ra8_err_null_ptr;
    const ws = ws_opt orelse return t.k_ra8_err_null_ptr;
    const encoded = encoded_opt orelse return t.k_ra8_err_null_ptr;
    const result = result_opt orelse return t.k_ra8_err_null_ptr;

    result.* = .{};
    if (source_size == 0) return t.k_ra8_err_invalid_arg;
    if (pixel_format != t.k_book_pixfmt_gray4 and pixel_format != t.k_book_pixfmt_gray8) {
        return t.k_ra8_err_invalid_arg;
    }
    return encodeSource(source, source_size, max_edge, pixel_format, ws, encoded, encoded_cap, result);
}
