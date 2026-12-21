//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Small shared drawing and formatting helpers for ereader_shelf.
//! [Ring 6 / App] {World: NS}

const sh = @import("sh_types.zig");

const k_sh_ellipsis_min: usize = 2;

pub fn shCells(pixels: i32) i32 {
    return @divTrunc(pixels, @as(i32, @intCast(sh.k_sh_glyph_w)));
}

pub fn shFit(dst: []u8, src: [*:0]const u8, max_chars: i32) void {
    if (dst.len == 0) return;
    var limit: usize = if (max_chars < 1) 1 else @intCast(max_chars);
    if (limit >= dst.len) {
        limit = dst.len - 1;
    }
    const len = sh.cStrLen(src);
    if (len <= limit) {
        sh.cBytesCopy(dst.ptr, src, len);
        dst[len] = 0;
        return;
    }
    if (dst.len < k_sh_ellipsis_min + 1) {
        const keep_short = dst.len - 1;
        sh.cBytesCopy(dst.ptr, src, keep_short);
        dst[keep_short] = 0;
        return;
    }
    const keep: usize = if (limit < k_sh_ellipsis_min) 0 else limit - k_sh_ellipsis_min;
    sh.cBytesCopy(dst.ptr, src, keep);
    dst[keep] = '.';
    dst[keep + 1] = '.';
    dst[keep + 2] = 0;
}

pub fn shFmtUint(dst: []u8, start_pos: usize, value: u32) usize {
    var v = value;
    var pos = start_pos;
    var tmp: [sh.k_sh_dec_base]u8 = @splat(0);
    var n: usize = 0;
    if (v == 0) {
        tmp[n] = '0';
        n += 1;
    }
    while (v > 0 and n < sh.k_sh_dec_base) {
        tmp[n] = @as(u8, @intCast('0' + (v % sh.k_sh_dec_base)));
        n += 1;
        v /= sh.k_sh_dec_base;
    }
    var k: usize = 0;
    while (k < n and pos < dst.len) : (k += 1) {
        dst[pos] = tmp[n - 1 - k];
        pos += 1;
    }
    return pos;
}

pub fn shBorder(r: sh.Ra8UiRect, colour: u32, width: i32) void {
    var i: i32 = 0;
    while (i < width) : (i += 1) {
        _ = sh.fw_gfx_rect(r.x + i, r.y + i, r.w - (2 * i), r.h - (2 * i), colour, false);
    }
}

pub fn shTitlebar(title: [*:0]const u8, right: ?[*:0]const u8) void {
    _ = sh.fw_gfx_rect(0, 0, @intCast(sh.k_sh_fb_w), @intCast(sh.k_sh_bar_h), sh.k_sh_col_bar, true);
    const ty: i32 = @intCast((sh.k_sh_bar_h - sh.k_sh_glyph_h) / 2);
    _ = sh.fw_gfx_text_out(@intCast(sh.k_sh_pad), ty, title, &sh.fw_gfx_font_8x16, sh.k_sh_col_barfg, sh.k_sh_col_bar);
    if (right) |r| {
        const rlen: i32 = @intCast(sh.cStrLen(r));
        const rx: i32 = @as(i32, @intCast(sh.k_sh_fb_w)) - @as(i32, @intCast(sh.k_sh_pad)) - (rlen * @as(i32, @intCast(sh.k_sh_glyph_w)));
        _ = sh.fw_gfx_text_out(rx, ty, r, &sh.fw_gfx_font_8x16, sh.k_sh_col_barfg, sh.k_sh_col_bar);
    }
}
