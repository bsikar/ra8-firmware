// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Host unit tests + MC/DC for the link/anchor query API (`reflow_link.c`).
//! Ported from `apps/shared_libs/fw_reflow/tests/src/test_reflow_link.c`.

const std = @import("std");
const testing = std.testing;
const c = @import("fw_reflow");

const k_link_href_bytes: usize = 9;
const k_t_link_x: i16 = 20;
const k_t_link_y: i16 = 100;
const k_t_link_w: i16 = 80;
const k_t_link_h: i16 = 24;
const k_t_anchor_y: i32 = 50;
const k_t_href_len: u8 = 9;
const k_t_image_idx_poison: u32 = 0xFFFFFFFF;

var s_eng: c.reflow_t = undefined;

fn splitKind(href: []const u8) !c.reflow_href_kind_t {
    var kind: c.reflow_href_kind_t = c.k_reflow_href_empty;
    var pl: u32 = 0;
    var fo: u32 = 0;
    var fl: u32 = 0;
    try testing.expectEqual(
        c.k_ra8_ok,
        c.reflow_href_split(href.ptr, @intCast(href.len), &kind, &pl, &fo, &fl),
    );
    return kind;
}

test "reflow_href_split classify MC/DC" {
    try testing.expectEqual(c.k_reflow_href_fragment, try splitKind("#foot"));
    try testing.expectEqual(c.k_reflow_href_chapter, try splitKind("ch2.xhtml"));
    try testing.expectEqual(c.k_reflow_href_chapter_fragment, try splitKind("ch2.xhtml#f"));
    try testing.expectEqual(c.k_reflow_href_external, try splitKind("http://x/y"));
    try testing.expectEqual(c.k_reflow_href_external, try splitKind("mailto:a@b"));
    try testing.expectEqual(c.k_reflow_href_chapter, try splitKind("sub/ch.xhtml"));
    try testing.expectEqual(c.k_reflow_href_empty, try splitKind(""));
    try testing.expectEqual(c.k_reflow_href_fragment, try splitKind("#"));
}

test "reflow_href_split spans + null guard" {
    var kind: c.reflow_href_kind_t = c.k_reflow_href_empty;
    var pl: u32 = 0;
    var fo: u32 = 0;
    var fl: u32 = 0;
    const h = "chap.xhtml#sec3";
    try testing.expectEqual(
        c.k_ra8_ok,
        c.reflow_href_split(h.ptr, @intCast(h.len), &kind, &pl, &fo, &fl),
    );
    try testing.expectEqual(c.k_reflow_href_chapter_fragment, kind);
    try testing.expectEqual(@as(u32, 10), pl);
    try testing.expectEqual(@as(u32, 11), fo);
    try testing.expectEqual(@as(u32, 4), fl);
    try testing.expectEqualStrings("sec3", h[fo .. fo + 4]);
    try testing.expectEqual(c.k_ra8_err_null_ptr, c.reflow_href_split(null, 1, &kind, &pl, &fo, &fl));
}

fn setupLinkEngine() void {
    s_eng = std.mem.zeroes(c.reflow_t);
    s_eng.in_use = 1;
    @memcpy(s_eng.text_pool[0..k_link_href_bytes], "ch2.xhtml");
    s_eng.text_pool_used = k_t_href_len;
    s_eng.link_targets[0].href_off = 0;
    s_eng.link_targets[0].href_len = k_t_href_len;
    s_eng.link_target_count = 1;
    s_eng.link_rects[0].x = k_t_link_x;
    s_eng.link_rects[0].y = k_t_link_y;
    s_eng.link_rects[0].w = k_t_link_w;
    s_eng.link_rects[0].h = k_t_link_h;
    s_eng.link_rects[0].target = 0;
    s_eng.link_rects[0].page_index = 1;
    s_eng.link_rect_count = 1;
}

test "reflow_hit_test_link" {
    setupLinkEngine();
    var off: u32 = 0;
    var len: u32 = 0;
    try testing.expectEqual(c.k_ra8_ok, c.reflow_hit_test_link(&s_eng, 1, 40, 110, &off, &len));
    try testing.expectEqual(@as(u32, 0), off);
    try testing.expectEqual(@as(u32, 9), len);
    try testing.expectEqualStrings("ch2.xhtml", s_eng.text_pool[off .. off + 9]);
    try testing.expectEqual(c.k_ra8_err_not_found, c.reflow_hit_test_link(&s_eng, 1, 5, 110, &off, &len));
    try testing.expectEqual(c.k_ra8_err_not_found, c.reflow_hit_test_link(&s_eng, 0, 40, 110, &off, &len));
    try testing.expectEqual(c.k_ra8_err_null_ptr, c.reflow_hit_test_link(&s_eng, 1, 40, 110, null, &len));
}

test "reflow_hit_test_link rect-bounds MC/DC" {
    setupLinkEngine();
    var off: u32 = 0;
    var len: u32 = 0;
    // V1: control
    try testing.expectEqual(c.k_ra8_ok, c.reflow_hit_test_link(&s_eng, 1, 40, 110, &off, &len));
    try testing.expectEqual(@as(u32, 0), off);
    try testing.expectEqual(@as(u32, 9), len);
    // V2..V5
    try testing.expectEqual(c.k_ra8_err_not_found, c.reflow_hit_test_link(&s_eng, 1, 19, 110, &off, &len));
    try testing.expectEqual(c.k_ra8_err_not_found, c.reflow_hit_test_link(&s_eng, 1, 100, 110, &off, &len));
    try testing.expectEqual(c.k_ra8_err_not_found, c.reflow_hit_test_link(&s_eng, 1, 40, 99, &off, &len));
    try testing.expectEqual(c.k_ra8_err_not_found, c.reflow_hit_test_link(&s_eng, 1, 40, 124, &off, &len));
}

test "reflow_find_anchor" {
    s_eng = std.mem.zeroes(c.reflow_t);
    s_eng.in_use = 1;
    @memcpy(s_eng.text_pool[0..4], "foot");
    s_eng.text_pool_used = 4;
    s_eng.anchors[0].id_off = 0;
    s_eng.anchors[0].id_len = 4;
    s_eng.anchors[0].page_index = 3;
    s_eng.anchors[0].y = k_t_anchor_y;
    s_eng.anchor_count = 1;

    var page: u32 = 0;
    try testing.expectEqual(c.k_ra8_ok, c.reflow_find_anchor(&s_eng, "foot", 4, &page));
    try testing.expectEqual(@as(u32, 3), page);
    try testing.expectEqual(c.k_ra8_err_not_found, c.reflow_find_anchor(&s_eng, "foo", 3, &page));
    try testing.expectEqual(c.k_ra8_err_not_found, c.reflow_find_anchor(&s_eng, "barz", 4, &page));
    try testing.expectEqual(c.k_ra8_err_invalid_arg, c.reflow_find_anchor(&s_eng, "foot", 0, &page));
}

test "reflow_hit_test_image rect-bounds MC/DC" {
    s_eng = std.mem.zeroes(c.reflow_t);
    s_eng.in_use = 1;
    s_eng.image_boxes[0].x = k_t_link_x;
    s_eng.image_boxes[0].y = k_t_link_y;
    s_eng.image_boxes[0].w = k_t_link_w;
    s_eng.image_boxes[0].h = k_t_link_h;
    s_eng.image_boxes[0].page_index = 1;
    s_eng.image_box_count = 1;

    var idx: u32 = k_t_image_idx_poison;
    // V1
    try testing.expectEqual(c.k_ra8_ok, c.reflow_hit_test_image(&s_eng, 1, 40, 110, &idx));
    try testing.expectEqual(@as(u32, 0), idx);
    // V2..V5
    try testing.expectEqual(c.k_ra8_err_not_found, c.reflow_hit_test_image(&s_eng, 1, 19, 110, &idx));
    try testing.expectEqual(c.k_ra8_err_not_found, c.reflow_hit_test_image(&s_eng, 1, 100, 110, &idx));
    try testing.expectEqual(c.k_ra8_err_not_found, c.reflow_hit_test_image(&s_eng, 1, 40, 99, &idx));
    try testing.expectEqual(c.k_ra8_err_not_found, c.reflow_hit_test_image(&s_eng, 1, 40, 124, &idx));
    // Wrong page
    try testing.expectEqual(c.k_ra8_err_not_found, c.reflow_hit_test_image(&s_eng, 0, 40, 110, &idx));
    // Null guards
    try testing.expectEqual(c.k_ra8_err_null_ptr, c.reflow_hit_test_image(null, 1, 40, 110, &idx));
    try testing.expectEqual(c.k_ra8_err_null_ptr, c.reflow_hit_test_image(&s_eng, 1, 40, 110, null));
}
