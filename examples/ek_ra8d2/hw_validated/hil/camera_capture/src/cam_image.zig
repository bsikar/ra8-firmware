//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! UYVY-to-RGB888 conversion and 0/90/180/270 SDRAM image production.
//! [Ring 6 / APP] {World: S}

pub const k_cam_image_width_px: u32 = 640;
pub const k_cam_image_height_px: u32 = 480;
pub const k_cam_uyvy_frame_bytes: u32 = 614400;
pub const k_cam_rgb_bytes_per_px: u32 = 3;
pub const k_cam_rgb_frame_bytes: u32 = 921600;
pub const k_cam_image_cache_line_bytes: u32 = 32;

const core = @import("fw_core");
const hal = @import("ra8_hal");

const k_ra8_ok: u16 = core.err.ok;
const k_ra8_err_null_ptr: u16 = core.err.null_ptr;
const k_ra8_err_invalid_arg: u16 = core.err.invalid_arg;

const k_cam_yuv_luma_black: i32 = 16;
const k_cam_yuv_chroma_mid: i32 = 128;
const k_cam_yuv_luma_scale: i32 = 298;
const k_cam_yuv_red_cr: i32 = 409;
const k_cam_yuv_green_cb: i32 = 100;
const k_cam_yuv_green_cr: i32 = 208;
const k_cam_yuv_blue_cb: i32 = 516;
const k_cam_yuv_rounding: i32 = 128;
const k_cam_yuv_shift: u5 = 8;

const CamRgb = struct {
    red: u8,
    green: u8,
    blue: u8,
};

pub export var g_cam_rgb_0: [k_cam_rgb_frame_bytes]u8 align(k_cam_image_cache_line_bytes) linksection(".sdram_data") = @splat(0);
pub export var g_cam_rgb_90: [k_cam_rgb_frame_bytes]u8 align(k_cam_image_cache_line_bytes) linksection(".sdram_data") = @splat(0);
pub export var g_cam_rgb_180: [k_cam_rgb_frame_bytes]u8 align(k_cam_image_cache_line_bytes) linksection(".sdram_data") = @splat(0);
pub export var g_cam_rgb_270: [k_cam_rgb_frame_bytes]u8 align(k_cam_image_cache_line_bytes) linksection(".sdram_data") = @splat(0);
pub export const g_cam_rgb_frame_bytes: u32 = k_cam_rgb_frame_bytes;

fn clamp(component: i32) u8 {
    if (component < 0) return 0;
    if (component > 255) return 255;
    return @intCast(component);
}

fn ycbcrToRgb(y: u8, cb: u8, cr: u8) CamRgb {
    var luma: i32 = @as(i32, y) - k_cam_yuv_luma_black;
    if (luma < 0) luma = 0;
    const blue_delta: i32 = @as(i32, cb) - k_cam_yuv_chroma_mid;
    const red_delta: i32 = @as(i32, cr) - k_cam_yuv_chroma_mid;
    return .{
        .red = clamp((k_cam_yuv_luma_scale * luma + k_cam_yuv_red_cr * red_delta + k_cam_yuv_rounding) >> k_cam_yuv_shift),
        .green = clamp((k_cam_yuv_luma_scale * luma - k_cam_yuv_green_cb * blue_delta - k_cam_yuv_green_cr * red_delta + k_cam_yuv_rounding) >> k_cam_yuv_shift),
        .blue = clamp((k_cam_yuv_luma_scale * luma + k_cam_yuv_blue_cb * blue_delta + k_cam_yuv_rounding) >> k_cam_yuv_shift),
    };
}

fn scatter(x: u32, y: u32, rgb: CamRgb) void {
    const w = k_cam_image_width_px;
    const h = k_cam_image_height_px;
    const bpp = k_cam_rgb_bytes_per_px;
    const idx0 = ((y * w) + x) * bpp;
    const idx90 = ((x * h) + (h - 1 - y)) * bpp;
    const idx180 = (((h - 1 - y) * w) + (w - 1 - x)) * bpp;
    const idx270 = (((w - 1 - x) * h) + y) * bpp;
    const outputs = [4][*]u8{
        @ptrCast(&g_cam_rgb_0[idx0]),
        @ptrCast(&g_cam_rgb_90[idx90]),
        @ptrCast(&g_cam_rgb_180[idx180]),
        @ptrCast(&g_cam_rgb_270[idx270]),
    };
    for (outputs) |out| {
        out[0] = rgb.red;
        out[1] = rgb.green;
        out[2] = rgb.blue;
    }
}

fn convert(uyvy: [*]const u8) void {
    const w = k_cam_image_width_px;
    const h = k_cam_image_height_px;
    var y: u32 = 0;
    while (y < h) : (y += 1) {
        var x: u32 = 0;
        while (x < w) : (x += 2) {
            const source = ((y * w) + x) * 2;
            const cb = uyvy[source];
            const y0 = uyvy[source + 1];
            const cr = uyvy[source + 2];
            const y1 = uyvy[source + 3];
            scatter(x, y, ycbcrToRgb(y0, cb, cr));
            scatter(x + 1, y, ycbcrToRgb(y1, cb, cr));
        }
    }
}

fn cleanOutputs() u16 {
    const e0 = hal.abi.ra8_cache_dcache_clean_by_addr(&g_cam_rgb_0, k_cam_rgb_frame_bytes);
    if (e0 != k_ra8_ok) return e0;
    const e90 = hal.abi.ra8_cache_dcache_clean_by_addr(&g_cam_rgb_90, k_cam_rgb_frame_bytes);
    if (e90 != k_ra8_ok) return e90;
    const e180 = hal.abi.ra8_cache_dcache_clean_by_addr(&g_cam_rgb_180, k_cam_rgb_frame_bytes);
    if (e180 != k_ra8_ok) return e180;
    return hal.abi.ra8_cache_dcache_clean_by_addr(&g_cam_rgb_270, k_cam_rgb_frame_bytes);
}

pub export fn cam_image_generate(uyvy_opt: ?[*]const u8, source_bytes: u32) callconv(.c) u16 {
    const uyvy = uyvy_opt orelse return k_ra8_err_null_ptr;
    if (source_bytes != k_cam_uyvy_frame_bytes) return k_ra8_err_invalid_arg;
    convert(uyvy);
    return cleanOutputs();
}
