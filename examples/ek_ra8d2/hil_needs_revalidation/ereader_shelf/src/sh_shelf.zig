//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Bookshelf screen: grid of book cards with cover thumbnails.
//! [Ring 6 / App] {World: NS}

const sh = @import("sh_types.zig");
const util = @import("sh_util.zig");
const img = @import("sh_image.zig");

const k_sh_box_cap: usize = 32;
const k_sh_sel_border: i32 = 4;
const k_sh_card_bord: i32 = 2;
const k_sh_title_gap: i32 = 6;
const k_sh_two: i32 = 2;
const k_sh_card_h: i32 = 272;

extern fn ra8_box_tree_init(tree: *sh.Ra8BoxTree, store: [*]sh.Ra8Box, cap: u16) callconv(.c) u32;
extern fn ra8_box_add(tree: *sh.Ra8BoxTree, parent: i16, box: *const sh.Ra8Box) callconv(.c) i16;
extern fn ra8_box_layout(tree: *sh.Ra8BoxTree, root: i16, area: *const sh.Ra8UiRect) callconv(.c) u32;

pub fn shDecodeCover(idx: u16, src: *const sh.BookSrc) void {
    sh.g_sh.thumb_w[idx] = 0;
    sh.g_sh.thumb_h[idx] = 0;
    const cover = src.hdr.cover_image_index;
    if (cover == sh.k_book_nil) return;
    var w: i32 = 0;
    var h: i32 = 0;
    if (img.shImageDecodeGray8(
        src,
        cover,
        &sh.g_sh.thumb[idx],
        @intCast(sh.k_sh_thumb_w),
        @intCast(sh.k_sh_thumb_h),
        &w,
        &h,
    ) == sh.k_ra8_ok) {
        sh.g_sh.thumb_w[idx] = @intCast(w);
        sh.g_sh.thumb_h[idx] = @intCast(h);
    }
}

pub fn shShelfBuildThumbs() void {
    var i: u16 = 0;
    while (i < sh.g_sh.book_count) : (i += 1) {
        sh.g_sh.thumb_w[i] = 0;
        sh.g_sh.thumb_h[i] = 0;
        const e = &sh.g_sh.entry[i];
        const thumb_ptr = e.thumb orelse continue;
        if (e.from_sd or e.thumb_len == 0) continue;
        const want: usize = @as(usize, e.thumb_w) * @as(usize, e.thumb_h);
        var got: usize = 0;
        if (sh.shInflate(thumb_ptr, e.thumb_len, &sh.g_sh.thumb[i], sh.g_sh.thumb[i].len, &got) != sh.k_ra8_ok) {
            continue;
        }
        if (got != want) continue;
        sh.g_sh.thumb_w[i] = e.thumb_w;
        sh.g_sh.thumb_h[i] = e.thumb_h;
    }
}

fn shDrawCard(r: sh.Ra8UiRect, idx: u16) void {
    const sel = (idx == sh.g_sh.selected);
    const bg: u32 = if (sel) sh.k_sh_col_card_hi else sh.k_sh_col_card;
    _ = sh.ra8_gfx_rect(r.x, r.y, r.w, r.h, bg, true);
    util.shBorder(r, if (sel) sh.k_sh_col_sel else sh.k_sh_col_edge, if (sel) k_sh_sel_border else k_sh_card_bord);

    const tw: i32 = @intCast(sh.g_sh.thumb_w[idx]);
    const th: i32 = @intCast(sh.g_sh.thumb_h[idx]);
    const cx = r.x + @divTrunc(r.w - tw, k_sh_two);
    const cy = r.y + @as(i32, @intCast(sh.k_sh_card_pad));
    if (tw > 0) {
        img.shImageBlitGray8(&sh.g_sh.thumb[idx], tw, th, cx, cy);
        util.shBorder(.{ .x = cx, .y = cy, .w = tw, .h = th }, sh.k_sh_col_edge, 1);
    } else {
        _ = sh.ra8_gfx_rect(cx, cy, @intCast(sh.k_sh_thumb_w), @intCast(sh.k_sh_thumb_h), sh.k_sh_col_edge, false);
    }

    var buf: [sh.k_sh_linebuf]u8 = @splat(0);
    const inner = r.w - (2 * @as(i32, @intCast(sh.k_sh_card_pad)));
    const ty = cy + @as(i32, @intCast(sh.k_sh_thumb_h)) + k_sh_title_gap;
    util.shFit(&buf, @ptrCast(&sh.g_sh.entry[idx].title), util.shCells(inner));
    _ = sh.ra8_gfx_text_out(r.x + @as(i32, @intCast(sh.k_sh_card_pad)), ty, @ptrCast(&buf), &sh.ra8_gfx_font_8x16, sh.k_sh_col_ink, bg);
    util.shFit(&buf, @ptrCast(&sh.g_sh.entry[idx].author), util.shCells(inner));
    _ = sh.ra8_gfx_text_out(r.x + @as(i32, @intCast(sh.k_sh_card_pad)), ty + @as(i32, @intCast(sh.k_sh_glyph_h)), @ptrCast(&buf), &sh.ra8_gfx_font_8x16, sh.k_sh_col_sub, bg);
}

fn shLayoutCards() u16 {
    var store: [k_sh_box_cap]sh.Ra8Box = @splat(.{});
    var tree: sh.Ra8BoxTree = .{};
    if (ra8_box_tree_init(&tree, &store, k_sh_box_cap) != sh.k_ra8_ok) return 0;
    const grid: sh.Ra8Box = .{
        .kind = sh.k_ra8_box_grid,
        .grid_cols = @intCast(sh.k_sh_grid_cols),
        .flex = 1,
        .pad = @intCast(sh.k_sh_pad),
        .gap = @intCast(sh.k_sh_gap),
    };
    const gi = ra8_box_add(&tree, @intCast(sh.k_ra8_box_none), &grid);
    var i: u16 = 0;
    while (i < sh.g_sh.book_count) : (i += 1) {
        const cell: sh.Ra8Box = .{ .kind = sh.k_ra8_box_leaf, .flex = 1, .tag = @intCast(i) };
        _ = ra8_box_add(&tree, gi, &cell);
    }
    const rows: i32 = @intCast((sh.g_sh.book_count + sh.k_sh_grid_cols - 1) / sh.k_sh_grid_cols);
    const avail: i32 = @intCast(sh.k_sh_fb_h - sh.k_sh_bar_h);
    var ah: i32 = (rows * k_sh_card_h) + @as(i32, @intCast(sh.k_sh_pad));
    if (ah > avail) ah = avail;
    const area: sh.Ra8UiRect = .{ .x = 0, .y = @intCast(sh.k_sh_bar_h), .w = @intCast(sh.k_sh_fb_w), .h = ah };
    if (ra8_box_layout(&tree, gi, &area) != sh.k_ra8_ok) return 0;
    i = 0;
    while (i < sh.g_sh.book_count) : (i += 1) {
        sh.g_sh.card_rect[i] = store[@as(usize, @intCast(gi)) + 1 + i].rect;
    }
    return sh.g_sh.book_count;
}

pub fn shShelfRender() void {
    _ = sh.ra8_gfx_clear(sh.k_sh_col_bg);
    util.shTitlebar("Library", if (sh.g_sh.sd_ready) "SD + baked" else "baked");
    const n = shLayoutCards();
    var i: u16 = 0;
    while (i < n) : (i += 1) {
        shDrawCard(sh.g_sh.card_rect[i], i);
    }
}

pub fn shShelfHit(x: i32, y: i32) i32 {
    var i: u16 = 0;
    while (i < sh.g_sh.book_count) : (i += 1) {
        const r = sh.g_sh.card_rect[i];
        if (x >= r.x and x < (r.x + r.w) and y >= r.y and y < (r.y + r.h)) return @intCast(i);
    }
    return -1;
}
