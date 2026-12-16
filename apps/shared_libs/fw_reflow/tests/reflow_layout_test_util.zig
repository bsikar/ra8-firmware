// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Shared engine fixture for `reflow_layout_content_mcdc_test` and
//! `reflow_layout_flow_mcdc_test` (`reflow_layout_test_util.h` port).

const std = @import("std");
const c = @import("fw_reflow");
extern const k_fixture_ahem: [1]u8;
extern const k_fixture_ahem_len: u32;

pub var s_eng: c.reflow_t = std.mem.zeroes(c.reflow_t);

pub const k_img_scratch_bytes: usize = 64 * 1024;
pub var s_img_scratch: [k_img_scratch_bytes]u8 = @splat(0);

pub const k_vp_w: u16 = 200;
pub const k_vp_h: u16 = 400;
pub const k_vp_h_short: u16 = 96;
pub const k_vp_w_tiny: u16 = 32;
pub const k_vp_h_tiny: u16 = 32;
pub const k_vp_w_half: u16 = 100;
pub const k_font_px: u16 = 16;

pub const k_body_color: u32 = 0xFFFFFF;
pub const k_link_color: u32 = 0x3060FF;

pub const LoaderSelect = enum {
    tall,
    png_2x2,
    junk,
    bmp_zero_w,
    bmp_zero_h,
};

pub var s_loader_select: LoaderSelect = .tall;

const s_bmp_zero_w = [_]u8{
    0x42, 0x4D,
    0x36, 0x00,
    0x00, 0x00,
    0x00, 0x00,
    0x00, 0x00,
    0x36, 0x00,
    0x00, 0x00,
    0x28, 0x00,
    0x00, 0x00,
    0x00, 0x00, 0x00, 0x00, // biWidth = 0
    0x01, 0x00, 0x00, 0x00, // biHeight = 1
    0x01, 0x00, 0x18, 0x00,
    0x00, 0x00, 0x00, 0x00,
    0x00, 0x00, 0x00, 0x00,
    0x00, 0x00, 0x00, 0x00,
    0x00, 0x00, 0x00, 0x00,
    0x00, 0x00, 0x00, 0x00,
    0x00, 0x00, 0x00, 0x00,
};

const s_bmp_zero_h = [_]u8{
    0x42, 0x4D,
    0x36, 0x00,
    0x00, 0x00,
    0x00, 0x00,
    0x00, 0x00,
    0x36, 0x00,
    0x00, 0x00,
    0x28, 0x00,
    0x00, 0x00,
    0x01, 0x00, 0x00, 0x00, // biWidth = 1
    0x00, 0x00, 0x00, 0x00, // biHeight = 0
    0x01, 0x00, 0x18, 0x00,
    0x00, 0x00, 0x00, 0x00,
    0x00, 0x00, 0x00, 0x00,
    0x00, 0x00, 0x00, 0x00,
    0x00, 0x00, 0x00, 0x00,
    0x00, 0x00, 0x00, 0x00,
    0x00, 0x00, 0x00, 0x00,
};

const s_png_tall = [_]u8{
    137, 80,  78,  71, 13,  10, 26,  10,  0,   0,   0,   13,  73,  72,  68,  82, 0,
    0,   0,   4,   0,  0,   0,  240, 8,   2,   0,   0,   0,   168, 144, 82,  38, 0,
    0,   0,   26,  73, 68,  65, 84,  120, 218, 237, 193, 129, 0,   0,   0,   0,  195,
    160, 249, 83,  95, 224, 8,  85,  1,   0,   0,   124, 3,   12,  48,  0,   1,  196,
    109, 199, 134, 0,  0,   0,  0,   73,  69,  78,  68,  174, 66,  96,  130,
};

const s_png_2x2 = [_]u8{
    137, 80,  78,  71, 13,  10,  26,  10,  0,   0,   0,   13,  73,  72,  68,  82,  0,   0,  0,   2,
    0,   0,   0,   2,  8,   2,   0,   0,   0,   253, 212, 154, 115, 0,   0,   0,   22,  73, 68,  65,
    84,  120, 156, 99, 248, 207, 192, 192, 240, 159, 129, 145, 129, 225, 255, 255, 255, 12, 0,   30,
    246, 4,   253, 9,  237, 52,  62,  0,   0,   0,   0,   73,  69,  78,  68,  174, 66,  96, 130,
};

const s_junk = [_]u8{ 1, 2, 3, 4, 5, 6, 7, 8 };

pub fn testImageLoader(
    ctx: ?*anyopaque,
    href: [*]const u8,
    href_len: c_uint,
    out_bytes: ?*[*]const u8,
    out_len: ?*usize,
) callconv(.c) c.ra8_err_t {
    _ = ctx;
    _ = href;
    _ = href_len;
    switch (s_loader_select) {
        .png_2x2 => {
            out_bytes.?.* = &s_png_2x2;
            out_len.?.* = s_png_2x2.len;
        },
        .junk => {
            out_bytes.?.* = &s_junk;
            out_len.?.* = s_junk.len;
        },
        .bmp_zero_w => {
            out_bytes.?.* = &s_bmp_zero_w;
            out_len.?.* = s_bmp_zero_w.len;
        },
        .bmp_zero_h => {
            out_bytes.?.* = &s_bmp_zero_h;
            out_len.?.* = s_bmp_zero_h.len;
        },
        .tall => {
            out_bytes.?.* = &s_png_tall;
            out_len.?.* = s_png_tall.len;
        },
    }
    return c.k_ra8_ok;
}

pub fn initEngine(w: u16, h: u16) !void {
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.reflow_init(
            w,
            h,
            @ptrCast(&k_fixture_ahem),
            k_fixture_ahem_len,
            k_font_px,
            k_body_color,
            k_link_color,
            &s_eng,
        ),
    );
}

pub fn lay(doc: []const u8) !u32 {
    var pages: u32 = 0;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.reflow_layout_chapter(&s_eng, doc.ptr, @intCast(doc.len), &pages),
    );
    return pages;
}

pub fn lineCount() u32 {
    if (s_eng.glyph_count == 0) return 0;
    var lines: u32 = 1;
    var py = s_eng.glyphs[0].y;
    for (0..s_eng.glyph_count) |i| {
        if (s_eng.glyphs[i].y != py) {
            lines += 1;
            py = s_eng.glyphs[i].y;
        }
    }
    return lines;
}
