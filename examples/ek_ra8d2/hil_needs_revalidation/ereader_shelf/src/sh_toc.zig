//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Scrollable Table of Contents screen for ereader_shelf.
//! [Ring 6 / App] {World: NS}

const sh = @import("sh_types.zig");
const util = @import("sh_util.zig");
const book = @import("sh_book.zig");

const k_sh_toc_text_pad: i32 = 24;
const k_sh_toc_num_w: i32 = 56;
const k_sh_toc_rule_h: i32 = 1;

fn shTocVisibleRows() i32 {
    return @divTrunc(@as(i32, @intCast(sh.k_sh_fb_h - sh.k_sh_bar_h)), @as(i32, @intCast(sh.k_sh_toc_row_h)));
}

fn shTocLabel(ci: u32, dst: []u8) void {
    var raw: [sh.k_sh_linebuf]u8 = @splat(0);
    book.shBookChapterLabel(ci, &raw);
    const w: i32 = @as(i32, @intCast(sh.k_sh_fb_w)) - k_sh_toc_num_w - (2 * k_sh_toc_text_pad);
    util.shFit(dst, @ptrCast(&raw), util.shCells(w));
}

pub fn shTocRender() void {
    _ = sh.ra8_gfx_clear(sh.k_sh_col_card);
    var right: [sh.k_sh_linebuf]u8 = @splat(0);
    var rp = util.shFmtUint(&right, 0, sh.g_sh.chapter_count);
    const suf = " ch.";
    for (suf) |c| {
        right[rp] = c;
        rp += 1;
    }
    right[rp] = 0;
    util.shTitlebar("< Cover", @ptrCast(&right));

    const rows = shTocVisibleRows();
    var r: i32 = 0;
    while (r < rows) : (r += 1) {
        const ci_i = sh.g_sh.toc_scroll + r;
        if (ci_i < 0) continue;
        const ci: u32 = @intCast(ci_i);
        if (ci >= sh.g_sh.chapter_count) break;
        const ry: i32 = @as(i32, @intCast(sh.k_sh_bar_h)) + (r * @as(i32, @intCast(sh.k_sh_toc_row_h)));
        const bg: u32 = if ((ci & 1) != 0) sh.k_sh_col_rowhi else sh.k_sh_col_card;
        _ = sh.ra8_gfx_rect(0, ry, @intCast(sh.k_sh_fb_w), @intCast(sh.k_sh_toc_row_h), bg, true);
        _ = sh.ra8_gfx_rect(0, ry + @as(i32, @intCast(sh.k_sh_toc_row_h)) - k_sh_toc_rule_h, @intCast(sh.k_sh_fb_w), k_sh_toc_rule_h, sh.k_sh_col_edge, true);

        var num: [16]u8 = @splat(0);
        const np = util.shFmtUint(&num, 0, ci + 1);
        num[np] = '.';
        num[np + 1] = 0;
        const ty = ry + @divTrunc(@as(i32, @intCast(sh.k_sh_toc_row_h - sh.k_sh_glyph_h)), 2);
        _ = sh.ra8_gfx_text_out(k_sh_toc_text_pad, ty, @ptrCast(&num), &sh.ra8_gfx_font_8x16, sh.k_sh_col_sub, bg);

        var label: [sh.k_sh_linebuf]u8 = @splat(0);
        shTocLabel(ci, &label);
        _ = sh.ra8_gfx_text_out(k_sh_toc_text_pad + k_sh_toc_num_w, ty, @ptrCast(&label), &sh.ra8_gfx_font_8x16, sh.k_sh_col_ink, bg);
    }
}

pub fn shTocHit(_: i32, y: i32) i32 {
    if (y < @as(i32, @intCast(sh.k_sh_bar_h))) return -1;
    const row = @divTrunc(y - @as(i32, @intCast(sh.k_sh_bar_h)), @as(i32, @intCast(sh.k_sh_toc_row_h)));
    const ci_i = sh.g_sh.toc_scroll + row;
    if (ci_i < 0) return -1;
    const ci: u32 = @intCast(ci_i);
    return if (ci < sh.g_sh.chapter_count) @intCast(ci) else -1;
}

pub fn shTocScroll(dir: i32) void {
    const rows = shTocVisibleRows();
    var top = sh.g_sh.toc_scroll + (dir * rows);
    const max_scroll: i32 = @as(i32, @intCast(sh.g_sh.chapter_count)) - rows;
    if (top > max_scroll) top = max_scroll;
    if (top < 0) top = 0;
    sh.g_sh.toc_scroll = top;
}
