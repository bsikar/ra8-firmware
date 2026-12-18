// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Shared Literata fixture for the v1 `reflow_c_test` and `reflow_api_mcdc_test`
//! siblings (`reflow_v1_test_util.h` port).

const std = @import("std");
const c = @import("fw_reflow");
const test_build_options = @import("test_build_options");

pub const k_test_viewport_w: u16 = 320;
pub const k_test_viewport_h: u16 = 240;
pub const k_test_font_px: u16 = 18;
pub const k_test_font_px_large: u16 = 36;
pub const k_test_fb_pixels: usize = @as(usize, k_test_viewport_w) * @as(usize, k_test_viewport_h);
pub const k_test_font_buf_bytes: usize = 2 * 1024 * 1024;
pub const k_test_color_body: u32 = 0x00FFFFFF;
pub const k_test_color_link: u32 = 0x000000FF;
pub const k_test_origin_dx: i32 = 120;
pub const k_test_origin_dy: i32 = 80;
pub const k_test_pages_poison: u32 = 99;
pub const k_test_stub_fill: u8 = 0xA5;

pub var s_font_buf: [k_test_font_buf_bytes]u8 = @splat(0);
pub var s_font_staging: [k_test_font_buf_bytes]u8 = @splat(0);
pub var s_font_len: usize = 0;
pub var s_engine: c.reflow_t = std.mem.zeroes(c.reflow_t);

var s_font_probed: bool = false;
var s_font_loaded: bool = false;

pub const s_xhtml_simple = "<html><body><h1>Title</h1><p>Body</p></body></html>";
pub const s_xhtml_multi = "<html><body>" ++
    "<p>Paragraph one with several words to wrap.</p>" ++
    "<p>Paragraph two follows on the next block.</p>" ++
    "<p>Paragraph three closes out the body content.</p>" ++
    "</body></html>";
pub const s_xhtml_styled = "<html><body><p>plain <b>bold</b> and <i>italic</i> mix</p></body></html>";

pub fn loadFont() bool {
    if (s_font_probed) return s_font_loaded;
    s_font_probed = true;
    const path = test_build_options.repo_root ++ "/libs/fw_fonts/Literata-Regular.ttf";
    const slice = std.Io.Dir.cwd().readFile(std.testing.io, path, &s_font_buf) catch {
        s_font_loaded = false;
        return false;
    };
    if (slice.len < 16) {
        s_font_loaded = false;
        return false;
    }
    s_font_len = slice.len;
    s_font_loaded = true;
    return true;
}

pub fn ensureFontOrStub() void {
    if (!loadFont()) {
        @memset(s_font_buf[0..32], k_test_stub_fill);
        s_font_len = 32;
    }
}
