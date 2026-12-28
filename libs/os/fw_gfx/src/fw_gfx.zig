//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Public pure-Zig module root for `fw_gfx`: text layout & bundled fonts,
//! host RGBA `Surface`, e-ink `EinkSurface`, dithering, tone mapping, and
//! direct rasteriser operations (zero C-ABI `extern fn` or archive exports).

pub const text = @import("internal/text.zig");
pub const Face = text.Face;
pub const Weight = text.Weight;
pub const Extent = text.Extent;
pub const PixelFn = text.PixelFn;

pub const surface = @import("internal/surface.zig");
pub const Surface = surface.Surface;
pub const Rect = surface.Rect;
pub const Format = surface.Format;
pub const PixelFormat = surface.PixelFormat;
pub const Capabilities = surface.Capabilities;

pub const eink_surface = @import("internal/eink_surface.zig");
pub const EinkSurface = eink_surface.EinkSurface;
pub const dither = @import("internal/dither.zig");
pub const tone = @import("internal/tone.zig");
pub const bind = @import("internal/bind.zig");
pub const root_impl = @import("internal/root.zig");
pub const gfx = @import("gfx.zig");
pub const font = @import("gfx_font.zig");

pub const ToneMap = tone.Map;
pub const ToneLut = tone.Lut;
pub const Font = root_impl.Font;
pub const BindSurface = bind.Surface;
pub const Accel = gfx.Accel;

pub const font_8x16: *const Font = &font.font_8x16;
pub const tone_lut_nominal: *const ToneLut = &gfx.tone_lut_nominal;

/// Direct pure-Zig bindings matching the rasteriser entry points (no `extern fn`).
pub const abi = struct {
    pub const fw_gfx_font_8x16: *const Font = &font.font_8x16;
    pub const tone_lut_nominal_ref: *const ToneLut = &gfx.tone_lut_nominal;

    pub fn fw_gfx_init(fb: ?*anyopaque, width: u16, height: u16, fmt: u8) u16 {
        return gfx.fw_gfx_init(fb, width, height, fmt);
    }
    pub fn fw_gfx_init_surface(s: ?*const anyopaque) u16 {
        return gfx.fw_gfx_init_surface(if (s) |p| @ptrCast(@alignCast(p)) else null);
    }
    pub fn fw_gfx_deinit() u16 {
        return gfx.fw_gfx_deinit();
    }
    pub fn fw_gfx_set_accel(accel: ?*const anyopaque) u16 {
        return gfx.fw_gfx_set_accel(if (accel) |p| @ptrCast(@alignCast(p)) else null);
    }
    pub fn fw_gfx_clear(color: u32) u16 {
        return gfx.fw_gfx_clear(color);
    }
    pub fn fw_gfx_set_clip(x: i32, y: i32, w: i32, h: i32) u16 {
        return gfx.fw_gfx_set_clip(x, y, w, h);
    }
    pub fn fw_gfx_reset_clip() u16 {
        return gfx.fw_gfx_reset_clip();
    }
    pub fn fw_gfx_pixel(x: i32, y: i32, color: u32) u16 {
        return gfx.fw_gfx_pixel(x, y, color);
    }
    pub fn fw_gfx_line(x0: i32, y0: i32, x1: i32, y1: i32, color: u32) u16 {
        return gfx.fw_gfx_line(x0, y0, x1, y1, color);
    }
    pub fn fw_gfx_rect(x: i32, y: i32, w: i32, h: i32, color: u32, filled: bool) u16 {
        return gfx.fw_gfx_rect(x, y, w, h, color, @intFromBool(filled));
    }
    pub fn fw_gfx_circle(cx: i32, cy: i32, r: i32, color: u32, filled: u8) u16 {
        return gfx.fw_gfx_circle(cx, cy, r, color, filled);
    }
    pub fn fw_gfx_blit(src: ?*const anyopaque, src_w: u16, src_h: u16, src_fmt: u8, dst_x: i32, dst_y: i32) u16 {
        return gfx.fw_gfx_blit(src, src_w, src_h, src_fmt, dst_x, dst_y);
    }
    pub fn fw_gfx_blit_gray8(src: ?[*]const u8, w: i32, h: i32, dst_x: i32, dst_y: i32) u16 {
        return gfx.fw_gfx_blit_gray8(src, w, h, dst_x, dst_y);
    }
    pub fn fw_gfx_blit_gray4_zoom(src: ?[*]const u8, src_w: i32, src_h: i32, sx: i32, sy: i32, sw: i32, sh: i32, zoom_val: i32, dst_x: i32, dst_y: i32) u16 {
        return gfx.fw_gfx_blit_gray4_zoom(src, src_w, src_h, sx, sy, sw, sh, zoom_val, dst_x, dst_y);
    }
    pub fn fw_gfx_text_out(x: i32, y: i32, str: ?[*:0]const u8, f: ?*const anyopaque, fg: u32, bg: u32) u16 {
        return gfx.fw_gfx_text_out(x, y, str, if (f) |p| @ptrCast(@alignCast(p)) else null, fg, bg);
    }
    pub fn fw_gfx_text_out_face(x: i32, y: i32, str: ?[*:0]const u8, face: u8, fg: u32, bg: u32) u16 {
        return gfx.fw_gfx_text_out_face(x, y, str, face, fg, bg);
    }
    pub fn fw_gfx_text_out_style(x: i32, y: i32, str: ?[*:0]const u8, face: u8, weight: u8, fg: u32, bg: u32) u16 {
        return gfx.fw_gfx_text_out_style(x, y, str, face, weight, fg, bg);
    }
    pub fn fw_gfx_text_size(str: ?[*:0]const u8, f: ?*const anyopaque, out_w: ?*u32, out_h: ?*u32) u16 {
        return gfx.fw_gfx_text_size(str, if (f) |p| @ptrCast(@alignCast(p)) else null, out_w, out_h);
    }
    pub fn fw_gfx_tone_lut_validate(lut: ?*const anyopaque) u16 {
        return gfx.fw_gfx_tone_lut_validate(if (lut) |p| @ptrCast(@alignCast(p)) else null);
    }
    pub fn fw_gfx_tone_prepare(lut: ?*const anyopaque, out: ?*ToneMap) u16 {
        return gfx.fw_gfx_tone_prepare(if (lut) |p| @ptrCast(@alignCast(p)) else null, out);
    }
    pub fn fw_gfx_tone_quantise(map: ?*const ToneMap, gray8: u8, thr: u8) u8 {
        const m = map orelse return 0;
        return gfx.fw_gfx_tone_quantise(m, gray8, thr);
    }
    pub fn fw_gfx_dither_gray4_level(gray8: u8, x: i32, y: i32) u8 {
        return gfx.fw_gfx_dither_gray4_level(gray8, x, y);
    }
    pub fn fw_gfx_dither_gray4_level_tone(map: ?*const ToneMap, gray8: u8, x: i32, y: i32) u8 {
        return gfx.fw_gfx_dither_gray4_level_tone(map, gray8, x, y);
    }
    pub fn fw_gfx_dither_gray8_to_gray4(src: ?[*]const u8, w: i32, h: i32, origin_x: i32, origin_y: i32, out: ?[*]u8, out_cap: u32, out_size: ?*u32) u16 {
        return gfx.fw_gfx_dither_gray8_to_gray4(src, w, h, origin_x, origin_y, out, out_cap, out_size);
    }
    pub fn fw_gfx_dither_gray8_to_gray4_tone(map: ?*const ToneMap, src: ?[*]const u8, w: i32, h: i32, origin_x: i32, origin_y: i32, out: ?[*]u8, out_cap: u32, out_size: ?*u32) u16 {
        return gfx.fw_gfx_dither_gray8_to_gray4_tone(map, src, w, h, origin_x, origin_y, out, out_cap, out_size);
    }
    pub fn fw_gfx_blit_gray8_dither(src: ?[*]const u8, w: i32, h: i32, dst_x: i32, dst_y: i32) u16 {
        return gfx.fw_gfx_blit_gray8_dither(src, w, h, dst_x, dst_y);
    }
    pub fn fw_gfx_blit_gray8_dither_tone(map: ?*const ToneMap, src: ?[*]const u8, w: i32, h: i32, dst_x: i32, dst_y: i32) u16 {
        return gfx.fw_gfx_blit_gray8_dither_tone(map, src, w, h, dst_x, dst_y);
    }
};
