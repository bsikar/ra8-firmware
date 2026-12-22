//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! 4bpp grayscale cover/image decode and scaled blit for ereader_shelf.
//! [Ring 6 / App] {World: NS}

const sh = @import("sh_types.zig");
const util = @import("sh_util.zig");

const k_sh_nib_sh: u3 = 4;
const k_sh_two: usize = 2;
const k_sh_img_max_w: u32 = 2048;

var s_sh_gray8_row: [k_sh_img_max_w]u8 = @splat(0);
const k_loupe_src_w = sh.k_sh_loupe_w / sh.k_sh_loupe_zoom;
const k_loupe_src_h = sh.k_sh_loupe_h / sh.k_sh_loupe_zoom;
var s_sh_loupe: [(k_loupe_src_w * k_loupe_src_h) / k_sh_two]u8 = @splat(0);
var s_sh_cover_row: [sh.k_sh_fb_w]u8 = @splat(0);

inline fn book_src_image(src: *const sh.BookSrc, img_idx: u32, out_img: *sh.BookImage) u32 {
    const Abi = struct {
        extern fn book_src_image(src: *const sh.BookSrc, img_idx: u32, out_img: *sh.BookImage) callconv(.c) u16;
    };
    return @intCast(Abi.book_src_image(src, img_idx, out_img));
}
extern fn book_src_image_rect(
    src: *const sh.BookSrc,
    img: *const sh.BookImage,
    sx: u32,
    sy: u32,
    w: u32,
    h: u32,
    out_gray8: [*]u8,
    stride: u32,
) callconv(.c) u32;

fn shGray4FetchRow(src: *const sh.BookSrc, img: *const sh.BookImage, sy: u32) bool {
    return book_src_image_rect(src, img, 0, sy, img.width, 1, &s_sh_gray8_row, img.width) == sh.k_ra8_ok;
}

fn shFitBox(src_w: i32, src_h: i32, box_w: i32, box_h: i32, fit_w: *i32, fit_h: *i32) void {
    var fw: i32 = box_w;
    var fh: i32 = if (src_w > 0) @divTrunc(box_w * src_h, src_w) else box_h;
    if (fh > box_h) {
        fh = box_h;
        fw = if (src_h > 0) @divTrunc(box_h * src_w, src_h) else box_w;
    }
    fit_w.* = if (fw < 1) 1 else fw;
    fit_h.* = if (fh < 1) 1 else fh;
}

fn shGray4Image(src: *const sh.BookSrc, img_idx: u32, out_img: *sh.BookImage) bool {
    if (book_src_image(src, img_idx, out_img) != sh.k_ra8_ok) return false;
    if (out_img.format != sh.k_book_image_gray4) return false;
    if (out_img.width == 0 or out_img.height == 0) return false;
    return out_img.width <= k_sh_img_max_w;
}

fn shClampi(v: i32, lo: i32, hi: i32) i32 {
    const x = if (v < lo) lo else v;
    return if (x > hi) hi else x;
}

fn shLoupePack(j: i32, i: i32, w: i32, g8: u8) void {
    const flat: usize = @as(usize, @intCast(j)) * @as(usize, @intCast(w)) + @as(usize, @intCast(i));
    const nib: u8 = g8 >> k_sh_nib_sh;
    const bi: usize = flat >> 1;
    if ((flat & 1) == 0) {
        s_sh_loupe[bi] = nib << k_sh_nib_sh;
    } else {
        s_sh_loupe[bi] |= nib;
    }
}

fn shLoupeStage(src: *const sh.BookSrc, img: *const sh.BookImage, sx: i32, sy: i32, w: i32, h: i32) bool {
    var j: i32 = 0;
    while (j < h) : (j += 1) {
        if (book_src_image_rect(
            src,
            img,
            @intCast(sx),
            @intCast(sy + j),
            @intCast(w),
            1,
            &s_sh_gray8_row,
            @intCast(w),
        ) != sh.k_ra8_ok) {
            return false;
        }
        var i: i32 = 0;
        while (i < w) : (i += 1) {
            shLoupePack(j, i, w, s_sh_gray8_row[@intCast(i)]);
        }
    }
    return true;
}

fn shLoupeChrome(dst_x: i32, dst_y: i32) void {
    const r: sh.Ra8UiRect = .{
        .x = dst_x,
        .y = dst_y,
        .w = @intCast(sh.k_sh_loupe_w),
        .h = @intCast(sh.k_sh_loupe_h),
    };
    util.shBorder(r, sh.k_sh_col_ink, sh.k_sh_loupe_border);
}

pub fn shImageDecodeGray8(
    src: *const sh.BookSrc,
    img_idx: u32,
    out: [*]u8,
    box_w: i32,
    box_h: i32,
    out_w: *i32,
    out_h: *i32,
) u32 {
    var img: sh.BookImage = .{};
    if (!shGray4Image(src, img_idx, &img) or box_w <= 0 or box_h <= 0) {
        return sh.k_ra8_err_invalid_arg;
    }
    var fw: i32 = 0;
    var fh: i32 = 0;
    shFitBox(@intCast(img.width), @intCast(img.height), box_w, box_h, &fw, &fh);
    var last_sy: u32 = 0xFFFFFFFF;
    var dy: i32 = 0;
    while (dy < fh) : (dy += 1) {
        const sy: u32 = @intCast(@divTrunc(dy * @as(i32, @intCast(img.height)), fh));
        if (sy != last_sy and !shGray4FetchRow(src, &img, sy)) {
            return sh.k_ra8_err_invalid_arg;
        }
        last_sy = sy;
        var dx: i32 = 0;
        while (dx < fw) : (dx += 1) {
            const sx: usize = @intCast(@divTrunc(dx * @as(i32, @intCast(img.width)), fw));
            out[@as(usize, @intCast(dy * fw + dx))] = s_sh_gray8_row[sx];
        }
    }
    out_w.* = fw;
    out_h.* = fh;
    return sh.k_ra8_ok;
}

pub fn shImageBlitGray8(src: ?[*]const u8, w: i32, h: i32, dst_x: i32, dst_y: i32) void {
    const s = src orelse return;
    if (w <= 0 or h <= 0) return;
    _ = sh.fw_gfx_blit_gray8(s, w, h, dst_x, dst_y);
}

pub fn shImageBlitCover(
    src: *const sh.BookSrc,
    img_idx: u32,
    dst_x: i32,
    dst_y: i32,
    box_w: i32,
    box_h: i32,
    out_w: ?*i32,
    out_h: ?*i32,
) u32 {
    var img: sh.BookImage = .{};
    if (!shGray4Image(src, img_idx, &img) or box_w <= 0 or box_h <= 0) {
        return sh.k_ra8_err_invalid_arg;
    }
    var fw: i32 = 0;
    var fh: i32 = 0;
    shFitBox(@intCast(img.width), @intCast(img.height), box_w, box_h, &fw, &fh);
    const ox = dst_x + @divTrunc(box_w - fw, @as(i32, @intCast(k_sh_two)));
    const oy = dst_y + @divTrunc(box_h - fh, @as(i32, @intCast(k_sh_two)));
    const rw: i32 = if (fw < @as(i32, @intCast(sh.k_sh_fb_w))) fw else @intCast(sh.k_sh_fb_w);
    var last_sy: u32 = 0xFFFFFFFF;
    var dy: i32 = 0;
    while (dy < fh) : (dy += 1) {
        const sy: u32 = @intCast(@divTrunc(dy * @as(i32, @intCast(img.height)), fh));
        if (sy != last_sy and !shGray4FetchRow(src, &img, sy)) {
            return sh.k_ra8_err_invalid_arg;
        }
        last_sy = sy;
        var dx: i32 = 0;
        while (dx < rw) : (dx += 1) {
            const sx: usize = @intCast(@divTrunc(dx * @as(i32, @intCast(img.width)), fw));
            s_sh_cover_row[@intCast(dx)] = s_sh_gray8_row[sx];
        }
        _ = sh.fw_gfx_blit_gray8(&s_sh_cover_row, rw, 1, ox, oy + dy);
    }
    if (out_w) |ow| ow.* = fw;
    if (out_h) |oh| oh.* = fh;
    return sh.k_ra8_ok;
}

pub fn shImageLoupe(src: *const sh.BookSrc, img_idx: u32, src_cx: i32, src_cy: i32, dst_x: i32, dst_y: i32) u32 {
    var img: sh.BookImage = .{};
    if (!shGray4Image(src, img_idx, &img)) {
        return sh.k_ra8_err_invalid_arg;
    }
    const sub_w: i32 = @intCast(sh.k_sh_loupe_w / sh.k_sh_loupe_zoom);
    const sub_h: i32 = @intCast(sh.k_sh_loupe_h / sh.k_sh_loupe_zoom);
    const iw: i32 = @intCast(img.width);
    const ih: i32 = @intCast(img.height);
    const w: i32 = if (iw < sub_w) iw else sub_w;
    const h: i32 = if (ih < sub_h) ih else sub_h;
    const sx = shClampi(src_cx - @divTrunc(w, @as(i32, @intCast(k_sh_two))), 0, iw - w);
    const sy = shClampi(src_cy - @divTrunc(h, @as(i32, @intCast(k_sh_two))), 0, ih - h);
    if (!shLoupeStage(src, &img, sx, sy, w, h)) {
        return sh.k_ra8_err_invalid_arg;
    }
    _ = sh.fw_gfx_set_clip(dst_x, dst_y, @intCast(sh.k_sh_loupe_w), @intCast(sh.k_sh_loupe_h));
    _ = sh.fw_gfx_blit_gray4_zoom(&s_sh_loupe, w, h, 0, 0, w, h, @intCast(sh.k_sh_loupe_zoom), dst_x, dst_y);
    _ = sh.fw_gfx_reset_clip();
    shLoupeChrome(dst_x, dst_y);
    return sh.k_ra8_ok;
}

pub fn shImageLoupeMap(
    src: *const sh.BookSrc,
    img_idx: u32,
    box_x: i32,
    box_y: i32,
    box_w: i32,
    box_h: i32,
    px: i32,
    py: i32,
    out_cx: *i32,
    out_cy: *i32,
) bool {
    var img: sh.BookImage = .{};
    if (!shGray4Image(src, img_idx, &img) or box_w <= 0 or box_h <= 0) {
        return false;
    }
    var fw: i32 = 0;
    var fh: i32 = 0;
    shFitBox(@intCast(img.width), @intCast(img.height), box_w, box_h, &fw, &fh);
    const ox = box_x + @divTrunc(box_w - fw, @as(i32, @intCast(k_sh_two)));
    const oy = box_y + @divTrunc(box_h - fh, @as(i32, @intCast(k_sh_two)));
    const inside = (px >= ox) and (px < (ox + fw)) and (py >= oy) and (py < (oy + fh));
    if (!inside) return false;
    out_cx.* = @divTrunc((px - ox) * @as(i32, @intCast(img.width)), fw);
    out_cy.* = @divTrunc((py - oy) * @as(i32, @intCast(img.height)), fh);
    return true;
}
