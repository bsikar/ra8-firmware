//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Cover / title page for the open book.
//! [Ring 6 / App] {World: NS}

const sh = @import("sh_types.zig");
const util = @import("sh_util.zig");
const book = @import("sh_book.zig");
const img = @import("sh_image.zig");

const k_sh_cv_box_x: i32 = 32;
const k_sh_cv_box_y: i32 = 80;
const k_sh_cv_box_w: i32 = 340;
const k_sh_cv_box_h: i32 = 490;
const k_sh_cv_panel_x: i32 = 420;
const k_sh_cv_title_y: i32 = 110;
const k_sh_cv_auth_y: i32 = 150;
const k_sh_cv_btn_w: i32 = 360;
const k_sh_cv_btn_h: i32 = 52;
const k_sh_cv_read_y: i32 = 250;
const k_sh_cv_toc_y: i32 = 326;
const k_sh_cv_btn_pad: i32 = 16;

fn shCoverButton(y: i32, label: [*:0]const u8) void {
    _ = sh.ra8_gfx_rect(k_sh_cv_panel_x, y, k_sh_cv_btn_w, k_sh_cv_btn_h, sh.k_sh_col_bar, true);
    _ = sh.ra8_gfx_text_out(
        k_sh_cv_panel_x + k_sh_cv_btn_pad,
        y + @divTrunc(k_sh_cv_btn_h - @as(i32, @intCast(sh.k_sh_glyph_h)), 2),
        label,
        &sh.ra8_gfx_font_8x16,
        sh.k_sh_col_barfg,
        sh.k_sh_col_bar,
    );
}

pub fn shCoverRender() void {
    _ = sh.ra8_gfx_clear(sh.k_sh_col_bg);
    util.shTitlebar("< Library", null);
    book.shBookCoverFullscreen(k_sh_cv_box_x, k_sh_cv_box_y, k_sh_cv_box_w, k_sh_cv_box_h);
    const e = &sh.g_sh.entry[sh.g_sh.selected];
    var buf: [sh.k_sh_linebuf]u8 = @splat(0);
    const panel_w: i32 = @as(i32, @intCast(sh.k_sh_fb_w)) - k_sh_cv_panel_x - @as(i32, @intCast(sh.k_sh_pad));
    util.shFit(&buf, @ptrCast(&e.title), util.shCells(panel_w));
    _ = sh.ra8_gfx_text_out(k_sh_cv_panel_x, k_sh_cv_title_y, @ptrCast(&buf), &sh.ra8_gfx_font_8x16, sh.k_sh_col_card, sh.k_sh_col_bg);
    util.shFit(&buf, @ptrCast(&e.author), util.shCells(panel_w));
    _ = sh.ra8_gfx_text_out(k_sh_cv_panel_x, k_sh_cv_auth_y, @ptrCast(&buf), &sh.ra8_gfx_font_8x16, sh.k_sh_col_sub, sh.k_sh_col_bg);
    _ = sh.ra8_gfx_text_out(
        k_sh_cv_panel_x,
        k_sh_cv_auth_y + @as(i32, @intCast(sh.k_sh_glyph_h)),
        if (e.from_sd) "Source: SD card" else "Source: baked (MRAM)",
        &sh.ra8_gfx_font_8x16,
        sh.k_sh_col_sub,
        sh.k_sh_col_bg,
    );
    shCoverButton(k_sh_cv_read_y, "Read this book");
    shCoverButton(k_sh_cv_toc_y, "Table of Contents");
}

fn shInRect(x: i32, y: i32, rx: i32, ry: i32, rw: i32, rh: i32) bool {
    return (x >= rx) and (x < (rx + rw)) and (y >= ry) and (y < (ry + rh));
}

pub fn shCoverAction(x: i32, y: i32) sh.ShCoverAct {
    if (shInRect(x, y, k_sh_cv_panel_x, k_sh_cv_toc_y, k_sh_cv_btn_w, k_sh_cv_btn_h)) return .toc;
    if (shInRect(x, y, k_sh_cv_panel_x, k_sh_cv_read_y, k_sh_cv_btn_w, k_sh_cv_btn_h) or
        shInRect(x, y, k_sh_cv_box_x, k_sh_cv_box_y, k_sh_cv_box_w, k_sh_cv_box_h))
    {
        return .read;
    }
    return .none;
}

pub fn shCoverLoupeMap(px: i32, py: i32, out_cx: *i32, out_cy: *i32) bool {
    if (sh.g_sh.open_fmt != .rabook or sh.g_sh.book_src.vm == null) return false;
    const cover = sh.g_sh.book_src.hdr.cover_image_index;
    if (cover == sh.k_book_nil) return false;
    return img.shImageLoupeMap(&sh.g_sh.book_src, cover, k_sh_cv_box_x, k_sh_cv_box_y, k_sh_cv_box_w, k_sh_cv_box_h, px, py, out_cx, out_cy);
}

pub fn shCoverLoupeRender() void {
    if (sh.g_sh.open_fmt != .rabook or sh.g_sh.book_src.vm == null) return;
    const cover = sh.g_sh.book_src.hdr.cover_image_index;
    if (cover == sh.k_book_nil) return;
    const dx: i32 = @divTrunc(@as(i32, @intCast(sh.k_sh_fb_w - sh.k_sh_loupe_w)), 2);
    const dy: i32 = @divTrunc(@as(i32, @intCast(sh.k_sh_fb_h - sh.k_sh_loupe_h)), 2);
    _ = img.shImageLoupe(&sh.g_sh.book_src, cover, sh.g_sh.loupe_cx, sh.g_sh.loupe_cy, dx, dy);
}
