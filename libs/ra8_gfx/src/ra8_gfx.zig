//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! ra8_gfx as a Zig module host code imports (RA8FW-949): the fonts the
//! panel draws with (the 8x16 sans cell face, the Literata reading atlas
//! and the display atlases) and the text layout that measures and draws
//! runs in them. The emulator and host GUI apps take it from the root
//! build.zig as `dependency.module("ra8_gfx")`, so desktop text uses the
//! same glyphs as the panel. Plain Zig with no chip code: pixels go out
//! through the caller's `PixelFn`, so any framebuffer can take them.
//! `Surface` is the host RGBA backend (RA8FW-950) desktop apps draw into.

/// Text layout, measurement and rasterisation over the bundled fonts.
pub const text = @import("internal/text.zig");

pub const Face = text.Face;
pub const Weight = text.Weight;
pub const Extent = text.Extent;
pub const PixelFn = text.PixelFn;

/// The host argb8888 surface: fills, blended fills, lines, text, blits,
/// capabilities and a clip stack (RA8FW-950, RA8FW-1015).
pub const surface = @import("internal/surface.zig");
pub const Surface = surface.Surface;
pub const Rect = surface.Rect;
pub const Format = surface.Format;
pub const PixelFormat = surface.PixelFormat;
pub const Capabilities = surface.Capabilities;

/// Chip and host e-ink gray4 panel surface with blue-noise dithering (RA8FW-1012).
pub const eink_surface = @import("internal/eink_surface.zig");
pub const EinkSurface = eink_surface.EinkSurface;
pub const dither = @import("internal/dither.zig");
pub const tone = @import("internal/tone.zig");

pub const ToneMap = tone.Map;

pub const abi = struct {
    pub extern fn ra8_gfx_rect(x: i32, y: i32, w: i32, h: i32, color: u32, filled: bool) callconv(.c) u16;
    pub extern fn ra8_gfx_text_out_face(x: i32, y: i32, str: [*:0]const u8, face: u8, fg: u32, bg: u32) callconv(.c) u16;
    pub extern fn ra8_gfx_blit_gray4_zoom(src: [*]const u8, src_w: i32, src_h: i32, sx: i32, sy: i32, sw: i32, sh: i32, zoom_val: i32, dst_x: i32, dst_y: i32) callconv(.c) u16;
    pub extern fn ra8_gfx_dither_gray8_to_gray4_tone(map: ?*const ToneMap, src: [*]const u8, w: i32, h: i32, origin_x: i32, origin_y: i32, out: [*]u8, out_cap: u32, out_size: *u32) callconv(.c) u16;
};
