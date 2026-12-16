// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! End-to-end C ABI verification of text shaping, UAX #9 bidi, combining-mark
//! rendering, RTL link hit-testing, and cache serialisation against RGB888.
//! Ported from `apps/shared_libs/fw_reflow/tests/src/test_reflow_shaping.c`.

const std = @import("std");
const testing = std.testing;
const c = @import("fw_reflow");
extern fn fw_gfx_init(fb: ?*anyopaque, width: u16, height: u16, format: u8) callconv(.c) u16;
const k_ra8_gfx_format_rgb888: u8 = 3;
const k_ra8_gfx_format_argb8888: u8 = 4;
const k_ra8_ok_u16: u16 = 0;

const TestGlyph = struct {
    cp: u32,
    adv: u16,
    x0: i16,
    y0: i16,
    x1: i16,
    y1: i16,
};

const PxBox = struct {
    count: u32,
    min_x: i32,
    max_x: i32,
    min_y: i32,
    max_y: i32,
};

const k_sh_vp_w: i32 = 200;
const k_sh_vp_h: i32 = 120;
const k_sh_ttf_cap: usize = 4096;
const k_sh_fb_bytes: usize = @as(usize, k_sh_vp_w) * @as(usize, k_sh_vp_h) * 3;
const k_sh_cache_sz: usize = 16384;

var s_ttf: [k_sh_ttf_cap]u8 = @splat(0);
var s_ttf_len: usize = 0;
var s_eng_a: c.reflow_t = undefined;
var s_eng_b: c.reflow_t = undefined;
var s_fb_a: [k_sh_fb_bytes]u8 = undefined;
var s_fb_b: [k_sh_fb_bytes]u8 = undefined;
var s_cache_blob: [k_sh_cache_sz]u8 = undefined;

const k_test_glyphs = [_]TestGlyph{
    .{ .cp = 0, .adv = 500, .x0 = 50, .y0 = 0, .x1 = 450, .y1 = 500 },
    .{ .cp = ' ', .adv = 300, .x0 = 0, .y0 = 0, .x1 = 0, .y1 = 0 },
    .{ .cp = 'e', .adv = 700, .x0 = 100, .y0 = 0, .x1 = 600, .y1 = 350 },
    .{ .cp = 0x0301, .adv = 0, .x0 = 0, .y0 = 0, .x1 = 200, .y1 = 140 },
    .{ .cp = 0x0300, .adv = 0, .x0 = 0, .y0 = 0, .x1 = 200, .y1 = 140 },
    .{ .cp = 0x0628, .adv = 500, .x0 = 50, .y0 = 0, .x1 = 450, .y1 = 350 },
    .{ .cp = 0xFE91, .adv = 500, .x0 = 50, .y0 = 0, .x1 = 450, .y1 = 350 },
    .{ .cp = 0xFE90, .adv = 500, .x0 = 50, .y0 = 0, .x1 = 450, .y1 = 350 },
    .{ .cp = 0x0644, .adv = 500, .x0 = 50, .y0 = 0, .x1 = 450, .y1 = 550 },
    .{ .cp = 0x0627, .adv = 400, .x0 = 100, .y0 = 0, .x1 = 300, .y1 = 550 },
    .{ .cp = 0xFEFB, .adv = 700, .x0 = 80, .y0 = 0, .x1 = 620, .y1 = 550 },
    .{ .cp = 0xFEFC, .adv = 700, .x0 = 80, .y0 = 0, .x1 = 620, .y1 = 550 },
    .{ .cp = 0x0915, .adv = 700, .x0 = 120, .y0 = 0, .x1 = 600, .y1 = 360 },
    .{ .cp = 0x093F, .adv = 400, .x0 = 50, .y0 = 0, .x1 = 220, .y1 = 740 },
    .{ .cp = 0x0E01, .adv = 500, .x0 = 60, .y0 = 0, .x1 = 440, .y1 = 400 },
    .{ .cp = 0x0E33, .adv = 500, .x0 = 60, .y0 = 0, .x1 = 440, .y1 = 400 },
    .{ .cp = 0x0E4D, .adv = 0, .x0 = 120, .y0 = 520, .x1 = 260, .y1 = 620 },
    .{ .cp = 0x0E32, .adv = 400, .x0 = 80, .y0 = 0, .x1 = 320, .y1 = 400 },
    .{ .cp = 0x0E49, .adv = 0, .x0 = 100, .y0 = 660, .x1 = 280, .y1 = 780 },
};

fn wrU16(dst: []u8, off: usize, v: u16) void {
    dst[off] = @intCast((v >> 8) & 0xFF);
    dst[off + 1] = @intCast(v & 0xFF);
}

fn wrU32(dst: []u8, off: usize, v: u32) void {
    wrU16(dst, off, @intCast((v >> 16) & 0xFFFF));
    wrU16(dst, off + 2, @intCast(v & 0xFFFF));
}

fn emitCmap4(out: []u8, n: usize) usize {
    var idx: [32]u16 = @splat(0);
    var cnt: usize = 0;
    for (0..n) |i| {
        if (k_test_glyphs[i].cp != 0) {
            idx[cnt] = @intCast(i);
            cnt += 1;
        }
    }
    for (0..cnt) |a| {
        for (a + 1..cnt) |b| {
            if (k_test_glyphs[idx[b]].cp < k_test_glyphs[idx[a]].cp) {
                const tmp = idx[a];
                idx[a] = idx[b];
                idx[b] = tmp;
            }
        }
    }
    const seg_cnt = cnt + 1;
    const seg_cnt_x2: u16 = @intCast(seg_cnt * 2);
    var sr: u16 = 2;
    var es: u16 = 0;
    while (@as(u32, sr) * 2 <= @as(u32, seg_cnt_x2)) {
        sr *= 2;
        es += 1;
    }
    const sub_off: usize = 12;
    wrU16(out, 0, 0);
    wrU16(out, 2, 1);
    wrU16(out, 4, 3);
    wrU16(out, 6, 1);
    wrU32(out, 8, 12);
    wrU16(out, sub_off + 0, 4);
    wrU16(out, sub_off + 4, 0);
    wrU16(out, sub_off + 6, seg_cnt_x2);
    wrU16(out, sub_off + 8, sr);
    wrU16(out, sub_off + 10, es);
    wrU16(out, sub_off + 12, seg_cnt_x2 - sr);

    var p: usize = sub_off + 14;
    for (0..cnt) |k| {
        wrU16(out, p + k * 2, @intCast(k_test_glyphs[idx[k]].cp));
    }
    wrU16(out, p + cnt * 2, 0xFFFF);
    p += seg_cnt * 2;
    wrU16(out, p, 0);
    p += 2;
    for (0..cnt) |k| {
        wrU16(out, p + k * 2, @intCast(k_test_glyphs[idx[k]].cp));
    }
    wrU16(out, p + cnt * 2, 0xFFFF);
    p += seg_cnt * 2;
    for (0..cnt) |k| {
        const delta: u16 = idx[k] -% @as(u16, @truncate(k_test_glyphs[idx[k]].cp));
        wrU16(out, p + k * 2, delta);
    }
    wrU16(out, p + cnt * 2, 1);
    p += seg_cnt * 2;
    @memset(out[p .. p + seg_cnt * 2], 0);
    p += seg_cnt * 2;
    wrU16(out, sub_off + 2, @intCast(p - sub_off));
    return p;
}

fn emitGlyfAndLoca(glyf: []u8, loca: []u8, n: usize) usize {
    var goff: usize = 0;
    for (0..n) |i| {
        const g = k_test_glyphs[i];
        wrU16(loca, i * 2, @intCast(goff / 2));
        if (g.x1 <= g.x0 or g.y1 <= g.y0) {
            continue;
        }
        wrU16(glyf, goff + 0, 1);
        wrU16(glyf, goff + 2, @bitCast(g.x0));
        wrU16(glyf, goff + 4, @bitCast(g.y0));
        wrU16(glyf, goff + 6, @bitCast(g.x1));
        wrU16(glyf, goff + 8, @bitCast(g.y1));
        wrU16(glyf, goff + 10, 3);
        wrU16(glyf, goff + 12, 0);
        @memset(glyf[goff + 14 .. goff + 18], 0x01);
        wrU16(glyf, goff + 18, @bitCast(g.x0));
        wrU16(glyf, goff + 20, 0);
        wrU16(glyf, goff + 22, @bitCast(g.x1 - g.x0));
        wrU16(glyf, goff + 24, 0);
        wrU16(glyf, goff + 26, @bitCast(g.y0));
        wrU16(glyf, goff + 28, @bitCast(g.y1 - g.y0));
        wrU16(glyf, goff + 30, 0);
        wrU16(glyf, goff + 32, @bitCast(g.y0 - g.y1));
        goff += 34;
    }
    wrU16(loca, n * 2, @intCast(goff / 2));
    return goff;
}

fn pad4(len: usize) usize {
    return (len + 3) & ~@as(usize, 3);
}

fn appendTbl(tag: *const [4]u8, src: []const u8, dir_idx: u32, data_off: *usize) void {
    const off = data_off.*;
    const rec: usize = 12 + @as(usize, dir_idx) * 16;
    @memcpy(s_ttf[rec .. rec + 4], tag);
    wrU32(&s_ttf, rec + 4, 0);
    wrU32(&s_ttf, rec + 8, @intCast(off));
    wrU32(&s_ttf, rec + 12, @intCast(src.len));
    @memcpy(s_ttf[off .. off + src.len], src);
    const padded = pad4(src.len);
    if (padded > src.len) {
        @memset(s_ttf[off + src.len .. off + padded], 0);
    }
    data_off.* = off + padded;
}

fn buildTestTtf() void {
    if (s_ttf_len != 0) return;
    var cmap: [512]u8 = @splat(0);
    var glyf: [1024]u8 = @splat(0);
    var loca: [64]u8 = @splat(0);
    var head: [54]u8 = @splat(0);
    var hhea: [36]u8 = @splat(0);
    var hmtx: [128]u8 = @splat(0);
    var maxp: [32]u8 = @splat(0);
    const n = k_test_glyphs.len;

    const cmap_len = emitCmap4(&cmap, n);
    const glyf_len = emitGlyfAndLoca(&glyf, &loca, n);
    const loca_len = (n + 1) * 2;

    wrU32(&head, 0, 0x00010000);
    wrU32(&head, 12, 0x5F0F3CF5);
    wrU16(&head, 18, 1000);
    wrU16(&head, 38, 1000);
    wrU16(&head, 40, 1000);
    wrU16(&head, 42, 1000);
    wrU16(&head, 50, 0);

    wrU32(&hhea, 0, 0x00010000);
    wrU16(&hhea, 4, 800);
    wrU16(&hhea, 6, @bitCast(@as(i16, -200)));
    wrU16(&hhea, 8, 200);
    wrU16(&hhea, 34, @intCast(n));

    for (0..n) |i| {
        wrU16(&hmtx, i * 4, k_test_glyphs[i].adv);
        wrU16(&hmtx, i * 4 + 2, @bitCast(k_test_glyphs[i].x0));
    }

    wrU32(&maxp, 0, 0x00010000);
    wrU16(&maxp, 4, @intCast(n));

    wrU32(&s_ttf, 0, 0x00010000);
    wrU16(&s_ttf, 4, 7);
    wrU16(&s_ttf, 6, 64);
    wrU16(&s_ttf, 8, 2);
    wrU16(&s_ttf, 10, 48);

    var off: usize = 12 + 7 * 16;
    appendTbl("cmap", cmap[0..cmap_len], 0, &off);
    appendTbl("glyf", glyf[0..glyf_len], 1, &off);
    appendTbl("head", &head, 2, &off);
    appendTbl("hhea", &hhea, 3, &off);
    appendTbl("hmtx", hmtx[0 .. n * 4], 4, &off);
    appendTbl("loca", loca[0..loca_len], 5, &off);
    appendTbl("maxp", &maxp, 6, &off);
    s_ttf_len = off;
}

fn scanInk(fb: []const u8, x0: i32, y0: i32, x1: i32, y1: i32) PxBox {
    var b = PxBox{
        .count = 0,
        .min_x = k_sh_vp_w,
        .max_x = -1,
        .min_y = k_sh_vp_h,
        .max_y = -1,
    };
    var y: i32 = y0;
    while (y < y1) : (y += 1) {
        var x: i32 = x0;
        while (x < x1) : (x += 1) {
            const idx: usize = (@as(usize, @intCast(y)) * @as(usize, @intCast(k_sh_vp_w)) + @as(usize, @intCast(x))) * 3;
            if (fb[idx] < 0xF0 or fb[idx + 1] < 0xF0 or fb[idx + 2] < 0xF0) {
                b.count += 1;
                if (x < b.min_x) b.min_x = x;
                if (x > b.max_x) b.max_x = x;
                if (y < b.min_y) b.min_y = y;
                if (y > b.max_y) b.max_y = y;
            }
        }
    }
    return b;
}

test "reflow_shaping: combining mark render" {
    buildTestTtf();
    s_eng_a = std.mem.zeroes(c.reflow_t);
    const html = "<p>e\xcc\x81\xcc\x80</p>";
    var pages: u32 = 0;

    try testing.expectEqual(c.k_ra8_ok, c.reflow_init(k_sh_vp_w, k_sh_vp_h, &s_ttf, s_ttf_len, 18, 0x000000, 0x0000FF, &s_eng_a));
    try testing.expectEqual(c.k_ra8_ok, c.reflow_layout_chapter(&s_eng_a, html, html.len, &pages));
    try testing.expectEqual(@as(u32, 1), pages);

    @memset(&s_fb_a, 0xFF);
    try testing.expectEqual(k_ra8_ok_u16, fw_gfx_init(&s_fb_a, k_sh_vp_w, k_sh_vp_h, k_ra8_gfx_format_rgb888));
    try testing.expectEqual(c.k_ra8_ok, c.reflow_render_page(&s_eng_a, 0, null));

    const box = scanInk(&s_fb_a, 0, 0, k_sh_vp_w, k_sh_vp_h);
    try testing.expect(box.count > 20);
    try testing.expect(box.min_x >= 14 and box.max_x <= 32);
    try testing.expect(box.min_y < 24);
    try testing.expectEqual(c.k_ra8_ok, c.reflow_close(&s_eng_a));
}

test "reflow_shaping: arabic RTL link and ZWNJ" {
    buildTestTtf();
    s_eng_a = std.mem.zeroes(c.reflow_t);
    const rtl_html =
        "<p dir=\"rtl\"><a href=\"rtl.xhtml\">\xd9\x84\xd8\xa7 </a>\xd8\xa8</p>" ++
        "<table><tr><td>\xd8\xa8\xd9\x84\xd8\xa7</td></tr></table>";
    const ctrl_html = "<p dir=\"rtl\">\xd8\xa8\xe2\x80\x8c\xd8\xa8\xe2\x80\x8f</p>";
    const plain_html = "<p dir=\"rtl\">\xd8\xa8\xd8\xa8</p>";
    var pages: u32 = 0;

    try testing.expectEqual(c.k_ra8_ok, c.reflow_init(k_sh_vp_w, k_sh_vp_h, &s_ttf, s_ttf_len, 18, 0x000000, 0x0000FF, &s_eng_a));
    try testing.expectEqual(c.k_ra8_ok, c.reflow_layout_chapter(&s_eng_a, rtl_html, rtl_html.len, &pages));
    @memset(&s_fb_a, 0xFF);
    try testing.expectEqual(k_ra8_ok_u16, fw_gfx_init(&s_fb_a, k_sh_vp_w, k_sh_vp_h, k_ra8_gfx_format_rgb888));
    try testing.expectEqual(c.k_ra8_ok, c.reflow_render_page(&s_eng_a, 0, null));

    const pbox = scanInk(&s_fb_a, 0, 0, k_sh_vp_w, 40);
    try testing.expect(pbox.count > 20);
    try testing.expect(pbox.max_x > 165);

    var hoff: u32 = 0;
    var hlen: u32 = 0;
    try testing.expectEqual(c.k_ra8_ok, c.reflow_hit_test_link(&s_eng_a, 0, pbox.max_x - 2, pbox.min_y + 3, &hoff, &hlen));
    try testing.expectEqual(@as(u32, 9), hlen);
    try testing.expectEqual(c.k_ra8_err_not_found, c.reflow_hit_test_link(&s_eng_a, 0, pbox.min_x + 1, pbox.min_y + 3, &hoff, &hlen));

    @memset(&s_fb_a, 0xFF);
    try testing.expectEqual(c.k_ra8_ok, c.reflow_layout_chapter(&s_eng_a, plain_html, plain_html.len, &pages));
    try testing.expectEqual(c.k_ra8_ok, c.reflow_render_page(&s_eng_a, 0, null));
    const plain_box = scanInk(&s_fb_a, 0, 0, k_sh_vp_w, 60);

    @memset(&s_fb_a, 0xFF);
    try testing.expectEqual(c.k_ra8_ok, c.reflow_layout_chapter(&s_eng_a, ctrl_html, ctrl_html.len, &pages));
    try testing.expectEqual(c.k_ra8_ok, c.reflow_render_page(&s_eng_a, 0, null));
    const ctrl_box = scanInk(&s_fb_a, 0, 0, k_sh_vp_w, 60);
    try testing.expectEqual(plain_box.count, ctrl_box.count);
    try testing.expectEqual(c.k_ra8_ok, c.reflow_close(&s_eng_a));
}

test "reflow_shaping: indic, thai, and cache roundtrip" {
    buildTestTtf();
    s_eng_a = std.mem.zeroes(c.reflow_t);
    s_eng_b = std.mem.zeroes(c.reflow_t);
    const doc = "<p>\xe0\xa4\x95\xe0\xa4\xbf</p><p>\xe0\xb8\x81\xe0\xb9\x89\xe0\xb8\xb3</p>";
    var pages: u32 = 0;
    var need: usize = 0;
    var wrote: usize = 0;

    try testing.expectEqual(c.k_ra8_ok, c.reflow_init(k_sh_vp_w, k_sh_vp_h, &s_ttf, s_ttf_len, 18, 0x000000, 0x0000FF, &s_eng_a));
    try testing.expectEqual(c.k_ra8_ok, c.reflow_layout_chapter(&s_eng_a, doc, doc.len, &pages));
    try testing.expectEqual(c.k_ra8_ok, c.reflow_cache_size(&s_eng_a, &need));
    try testing.expect(need <= s_cache_blob.len);
    try testing.expectEqual(c.k_ra8_ok, c.reflow_cache_serialize(&s_eng_a, doc, doc.len, &s_cache_blob, s_cache_blob.len, &wrote));

    @memset(&s_fb_a, 0xFF);
    try testing.expectEqual(k_ra8_ok_u16, fw_gfx_init(&s_fb_a, k_sh_vp_w, k_sh_vp_h, k_ra8_gfx_format_rgb888));
    try testing.expectEqual(c.k_ra8_ok, c.reflow_render_page(&s_eng_a, 0, null));

    const left_matra = scanInk(&s_fb_a, 14, 0, 22, 42);
    const right_ka = scanInk(&s_fb_a, 24, 0, 42, 42);
    try testing.expect(left_matra.count > 4 and right_ka.count > 4);
    try testing.expect(left_matra.min_y < right_ka.min_y);

    @memset(&s_fb_b, 0xFF);
    try testing.expectEqual(c.k_ra8_ok, c.reflow_init(k_sh_vp_w, k_sh_vp_h, &s_ttf, s_ttf_len, 18, 0x000000, 0x0000FF, &s_eng_b));
    try testing.expectEqual(c.k_ra8_ok, c.reflow_cache_load(&s_eng_b, doc, doc.len, &s_cache_blob, wrote));
    try testing.expectEqual(k_ra8_ok_u16, fw_gfx_init(&s_fb_b, k_sh_vp_w, k_sh_vp_h, k_ra8_gfx_format_rgb888));
    try testing.expectEqual(c.k_ra8_ok, c.reflow_render_page(&s_eng_b, 0, null));
    try testing.expectEqualSlices(u8, &s_fb_a, &s_fb_b);

    try testing.expectEqual(c.k_ra8_ok, c.reflow_close(&s_eng_a));
    try testing.expectEqual(c.k_ra8_ok, c.reflow_close(&s_eng_b));
}
