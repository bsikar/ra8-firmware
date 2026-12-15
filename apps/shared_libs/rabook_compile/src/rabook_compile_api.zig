//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Typed Zig module facade for `rabook_compile` (no `export fn` emissions).

pub const t = @import("rabook_types.zig");

pub const k_ra8_rabook_gray4_gray_levels: u16 = 16;
pub const k_ra8_rabook_gray4_quant_div: u16 = 17;
pub const k_ra8_rabook_gray4_round_half: u16 = 8;
pub const k_ra8_rabook_gray4_nib_max: u16 = 15;
pub const k_ra8_rabook_gray4_nib_per_byte: u16 = 2;

pub const abi = struct {
    pub extern fn rabook_compile_from_epub(
        book: ?*anyopaque,
        bufs: ?*const anyopaque,
        scr: ?*const anyopaque,
        mount: ?*anyopaque,
        out_path: ?[*:0]const u8,
    ) callconv(.c) t.ra8_err_t;

    pub extern fn rabook_compile_from_epub_to_buffer(
        book: ?*anyopaque,
        bufs: ?*const anyopaque,
        scr: ?*const anyopaque,
        out_blob: ?*?*const anyopaque,
        out_len: ?*u32,
    ) callconv(.c) t.ra8_err_t;

    pub extern fn ra8_rabook_gray4_output_dims(
        src_w: u16,
        src_h: u16,
        max_edge: u16,
        out_w: ?*u16,
        out_h: ?*u16,
    ) callconv(.c) void;

    pub extern fn ra8_rabook_gray4_downscale(
        src: [*c]const u8,
        src_w: u16,
        src_h: u16,
        dst: [*c]u8,
        dst_w: u16,
        dst_h: u16,
    ) callconv(.c) t.ra8_err_t;

    pub extern fn ra8_rabook_gray4_encode(
        gray_pixels: [*c]const u8,
        w: u16,
        h: u16,
        out: [*c]u8,
        out_cap: u32,
        out_size: ?*u32,
    ) callconv(.c) t.ra8_err_t;

    pub extern fn ra8_rabook_gray8_encode(
        gray_pixels: [*c]const u8,
        w: u16,
        h: u16,
        out: [*c]u8,
        out_cap: u32,
        out_size: ?*u32,
    ) callconv(.c) t.ra8_err_t;
};
