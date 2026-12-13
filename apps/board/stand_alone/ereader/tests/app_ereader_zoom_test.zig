// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `apps/board/stand_alone/ereader/tests/src/test_app_ereader_zoom.c`.

const std = @import("std");
const c = @import("c");

const k_t_ez_fb_w: u16 = 1024;
const k_t_ez_fb_h: u16 = 600;

const k_t_ez_crc_1x: u32 = 0xEA5CD9B4;
const k_t_ez_crc_pan: u32 = 0xD5BD08D3;
const k_t_ez_crc_2x: u32 = 0x6C68D8BF;
const k_t_ez_crc_lens: u32 = 0x8B3C5733;
const k_t_ez_hits: u32 = 6680;
const k_t_ez_misses: u32 = 27;
const k_t_ez_evicts: u32 = 0;
const k_t_ez_warmed: u16 = 3;
const k_t_ez_tiny_fb: u16 = 64;
const k_t_ez_off_tile: u16 = 999;
const k_t_ez_tile_x: u16 = 2;
const k_t_ez_tile_y: u16 = 3;
const k_t_ez_rule_y: u32 = 8;
const k_t_ez_burst_ms: u32 = 200;

var s_fb: [@as(usize, k_t_ez_fb_h) * @as(usize, k_t_ez_fb_w)]u16 = @splat(0);
var s_cell_mem: [@as(usize, c.k_ez_cells) * @as(usize, c.k_ez_cell_bytes)]u8 = @splat(0);
var s_meta: [c.k_ez_cells]c.ra8_keycache_cell_t = @splat(std.mem.zeroes(c.ra8_keycache_cell_t));
var s_keys: [c.k_ez_cells]c.ra8_tile_key_t = @splat(std.mem.zeroes(c.ra8_tile_key_t));
var s_dims: [c.k_ez_cells]c.ra8_tile_dims_t = @splat(std.mem.zeroes(c.ra8_tile_dims_t));
var s_buckets: [c.k_ez_buckets]i32 = @splat(0);
var s_row: [c.k_ez_row_bytes]u8 = @splat(0);
var s_strip: [c.k_ez_strip_bytes]u8 = @splat(0);
var s_packed: [c.k_ez_packed_bytes]u8 = @splat(0);
var s_scene: c.ez_scene_t = std.mem.zeroes(c.ez_scene_t);
var s_probe_cell: [c.k_ez_cell_bytes]u8 = @splat(0);

fn tEzOpen() !void {
    s_fb = @splat(0);
    s_scene = std.mem.zeroes(c.ez_scene_t);
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_gfx_init(&s_fb, k_t_ez_fb_w, k_t_ez_fb_h, c.k_ra8_gfx_format_rgb565),
    );
    const cfg: c.ez_scene_cfg_t = .{
        .fb = &s_fb,
        .fb_bytes = @intCast(@sizeOf(@TypeOf(s_fb))),
        .fb_w = k_t_ez_fb_w,
        .fb_h = k_t_ez_fb_h,
        .cell_mem = &s_cell_mem,
        .meta = &s_meta,
        .keys = &s_keys,
        .dims = &s_dims,
        .buckets = &s_buckets,
        .row = &s_row,
        .strip = &s_strip,
        .@"packed" = &s_packed,
    };
    try std.testing.expectEqual(c.k_ra8_ok, c.ez_scene_init(&s_scene, &cfg));
}

test "scene_init_validates" {
    s_scene = std.mem.zeroes(c.ez_scene_t);
    var cfg: c.ez_scene_cfg_t = .{};
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ez_scene_init(null, &cfg));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ez_scene_init(&s_scene, null));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ez_scene_init(&s_scene, &cfg));
    cfg.fb = &s_fb;
    cfg.cell_mem = &s_cell_mem;
    cfg.meta = &s_meta;
    cfg.keys = &s_keys;
    cfg.dims = &s_dims;
    cfg.buckets = &s_buckets;
    cfg.row = &s_row;
    cfg.strip = &s_strip;
    cfg.@"packed" = &s_packed;
    cfg.fb_w = k_t_ez_tiny_fb;
    cfg.fb_h = k_t_ez_fb_h;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ez_scene_init(&s_scene, &cfg));
    cfg.fb_w = k_t_ez_fb_w;
    cfg.fb_h = k_t_ez_tiny_fb;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ez_scene_init(&s_scene, &cfg));
    try std.testing.expect(!s_scene.lens_on);
}

test "page_sampler_is_pure_and_bounded" {
    const a = c.ez_page_sample(1234, 567);
    try std.testing.expectEqual(a, c.ez_page_sample(1234, 567));
    try std.testing.expect(c.ez_page_sample(0, 0) < c.ez_page_sample(0, k_t_ez_rule_y));

    var key: c.ra8_tile_key_t = .{
        .image_id = c.k_ez_image_id,
        .tile_x = k_t_ez_tile_x,
        .tile_y = k_t_ez_tile_y,
    };
    var tw: u16 = 0;
    var th: u16 = 0;
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.ez_tile_decode(null, null, &s_probe_cell, s_probe_cell.len, &tw, &th),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_no_mem,
        c.ez_tile_decode(null, &key, &s_probe_cell, 1, &tw, &th),
    );
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ez_tile_decode(null, &key, &s_probe_cell, s_probe_cell.len, &tw, &th),
    );
    try std.testing.expectEqual(@as(u16, c.k_ez_tile_edge), tw);
    try std.testing.expectEqual(@as(u16, c.k_ez_tile_edge), th);
    try std.testing.expectEqual(
        c.ez_page_sample(@as(u32, k_t_ez_tile_x) * c.k_ez_tile_edge, @as(u32, k_t_ez_tile_y) * c.k_ez_tile_edge),
        s_probe_cell[0],
    );

    key.tile_x = k_t_ez_off_tile;
    try std.testing.expectEqual(
        c.k_ra8_err_out_of_range,
        c.ez_tile_decode(null, &key, &s_probe_cell, s_probe_cell.len, &tw, &th),
    );
    key.tile_x = k_t_ez_tile_x;
    key.tile_y = k_t_ez_off_tile;
    try std.testing.expectEqual(
        c.k_ra8_err_out_of_range,
        c.ez_tile_decode(null, &key, &s_probe_cell, s_probe_cell.len, &tw, &th),
    );
}

test "zones_route_taps" {
    try tEzOpen();
    const cont = s_scene.content;
    try std.testing.expectEqual(c.k_ez_zone_none, c.ez_zone_hit(null, 0, 0));
    try std.testing.expectEqual(c.k_ez_zone_toggle, c.ez_zone_hit(&s_scene, 10, 10));
    try std.testing.expectEqual(
        c.k_ez_zone_pan_left,
        c.ez_zone_hit(&s_scene, cont.x + 4, cont.y + @divTrunc(cont.h, 2)),
    );
    try std.testing.expectEqual(
        c.k_ez_zone_pan_right,
        c.ez_zone_hit(&s_scene, (cont.x + cont.w) - 4, cont.y + @divTrunc(cont.h, 2)),
    );
    try std.testing.expectEqual(
        c.k_ez_zone_pan_up,
        c.ez_zone_hit(&s_scene, cont.x + @divTrunc(cont.w, 2), cont.y + 4),
    );
    try std.testing.expectEqual(
        c.k_ez_zone_pan_down,
        c.ez_zone_hit(&s_scene, cont.x + @divTrunc(cont.w, 2), (cont.y + cont.h) - 4),
    );
    try std.testing.expectEqual(
        c.k_ez_zone_zoom,
        c.ez_zone_hit(&s_scene, cont.x + @divTrunc(cont.w, 2), cont.y + @divTrunc(cont.h, 2)),
    );
    s_scene.lens_on = true;
    try std.testing.expectEqual(
        c.k_ez_zone_lens,
        c.ez_zone_hit(&s_scene, cont.x + @divTrunc(cont.w, 2), cont.y + @divTrunc(cont.h, 2)),
    );
    s_scene.lens_on = false;
    try std.testing.expectEqual(
        c.k_ez_zone_none,
        c.ez_zone_hit(&s_scene, cont.x + @divTrunc(cont.w, 2), cont.y + cont.h + 10),
    );

    try std.testing.expect(!c.ez_scene_tap(null, 0, 0, 0));
    try std.testing.expectEqual(@as(u8, 1), s_scene.page.scale);
    try std.testing.expect(c.ez_scene_tap(&s_scene, cont.x + @divTrunc(cont.w, 2), cont.y + @divTrunc(cont.h, 2), 1));
    try std.testing.expectEqual(@as(u8, 2), s_scene.page.scale);
    try std.testing.expect(c.ez_scene_tap(&s_scene, cont.x + @divTrunc(cont.w, 2), cont.y + @divTrunc(cont.h, 2), 2));
    try std.testing.expectEqual(@as(u8, c.k_ez_page_scale_max), s_scene.page.scale);
    try std.testing.expect(c.ez_scene_tap(&s_scene, cont.x + @divTrunc(cont.w, 2), cont.y + @divTrunc(cont.h, 2), 3));
    try std.testing.expectEqual(@as(u8, 1), s_scene.page.scale);
    try std.testing.expect(c.ez_scene_tap(&s_scene, 10, 10, 4));
    try std.testing.expect(s_scene.lens_on);
    try std.testing.expectEqual(@as(u8, c.k_ez_lens_scale_min), s_scene.lens.scale);
    try std.testing.expect(c.ez_scene_tap(&s_scene, cont.x + @divTrunc(cont.w, 2), cont.y + @divTrunc(cont.h, 2), 5));
    try std.testing.expectEqual(@as(u8, c.k_ez_lens_scale_max), s_scene.lens.scale);
    try std.testing.expect(!c.ez_scene_tap(&s_scene, cont.x + @divTrunc(cont.w, 2), cont.y + 4, 6));
}

fn presentLensOnly(content: c.ra8_ui_rect_t) !void {
    var plan: c.ez_present_t = .{};
    try std.testing.expect(c.ez_scene_tap(
        &s_scene,
        content.x + @divTrunc(content.w, 2),
        content.y + @divTrunc(content.h, 2),
        k_t_ez_burst_ms,
    ));
    try std.testing.expectEqual(c.k_ra8_ok, c.ez_scene_render(&s_scene));
    try std.testing.expectEqual(c.k_ra8_ok, c.ez_scene_present(&s_scene, &plan));
    try std.testing.expect(plan.present);
    try std.testing.expectEqual(@as(i32, c.k_ez_lens_edge), plan.rect.w);
    try std.testing.expectEqual(@as(i32, c.k_ez_lens_edge), plan.rect.h);
    try std.testing.expect(!plan.quality);
    try std.testing.expect(!c.ez_scene_tick(null, 0));
    try std.testing.expect(c.ez_scene_tick(&s_scene, k_t_ez_burst_ms + c.k_zoom_settle_ms_default));
    try std.testing.expectEqual(c.k_ra8_ok, c.ez_scene_present(&s_scene, &plan));
    try std.testing.expect(plan.present);
    try std.testing.expect(plan.quality);
}

test "present_narrows_to_the_lens" {
    try tEzOpen();
    const cont = s_scene.content;
    var plan: c.ez_present_t = .{};
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ez_scene_present(null, &plan));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ez_scene_present(&s_scene, null));

    try std.testing.expectEqual(c.k_ra8_ok, c.ez_scene_render(&s_scene));
    try std.testing.expectEqual(c.k_ra8_ok, c.ez_scene_present(&s_scene, &plan));
    try std.testing.expect(plan.present);
    try std.testing.expect(plan.quality);
    try std.testing.expectEqual(cont.w, plan.rect.w);
    try std.testing.expectEqual(cont.h, plan.rect.h);

    try std.testing.expectEqual(c.k_ra8_ok, c.ez_scene_present(&s_scene, &plan));
    try std.testing.expect(!plan.present);

    try std.testing.expect(c.ez_scene_tap(&s_scene, 10, 10, 100));
    try std.testing.expectEqual(c.k_ra8_ok, c.ez_scene_render(&s_scene));
    try std.testing.expectEqual(c.k_ra8_ok, c.ez_scene_present(&s_scene, &plan));
    try std.testing.expect(plan.present);
    try std.testing.expectEqual(cont.w, plan.rect.w);

    try std.testing.expect(c.ez_scene_tap(&s_scene, 10, 10, 110));
    try std.testing.expect(!s_scene.lens_on);
    try std.testing.expectEqual(c.k_ra8_ok, c.ez_scene_render(&s_scene));
    try std.testing.expectEqual(c.k_ra8_ok, c.ez_scene_present(&s_scene, &plan));
    try std.testing.expect(plan.present);
    try std.testing.expectEqual(cont.w, plan.rect.w);

    try std.testing.expect(c.ez_scene_tap(&s_scene, 10, 10, 120));
    try std.testing.expect(s_scene.lens_on);
    try std.testing.expectEqual(c.k_ra8_ok, c.ez_scene_render(&s_scene));
    try std.testing.expectEqual(c.k_ra8_ok, c.ez_scene_present(&s_scene, &plan));

    try presentLensOnly(cont);
}

test "scene_decisions_are_covered" {
    try tEzOpen();
    const cont = s_scene.content;

    // V3: up-pan clamps to no movement.
    try std.testing.expect(!c.ez_scene_tap(&s_scene, cont.x + @divTrunc(cont.w, 2), cont.y + 4, 1));
    // V1: right-pan moves x only.
    try std.testing.expect(c.ez_scene_tap(&s_scene, (cont.x + cont.w) - 4, cont.y + @divTrunc(cont.h, 2), 2));
    // V2: down-pan moves y only.
    try std.testing.expect(c.ez_scene_tap(&s_scene, cont.x + @divTrunc(cont.w, 2), (cont.y + cont.h) - 4, 3));

    var plan: c.ez_present_t = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ez_scene_present(&s_scene, &plan));
    // V4: page's own settle is due.
    try std.testing.expect(c.ez_scene_tick(&s_scene, 3 + c.k_zoom_settle_ms_default));
    try std.testing.expectEqual(c.k_ra8_ok, c.ez_scene_present(&s_scene, &plan));
    try std.testing.expect(!c.ez_scene_tick(&s_scene, 3 + c.k_zoom_settle_ms_default));

    // V5: with loupe open, its settle asks for repaint.
    try std.testing.expect(c.ez_scene_tap(&s_scene, 10, 10, 10));
    try std.testing.expect(s_scene.lens_on);
    try std.testing.expectEqual(c.k_ra8_ok, c.ez_scene_present(&s_scene, &plan));
    try std.testing.expect(c.ez_scene_tap(&s_scene, cont.x + @divTrunc(cont.w, 2), cont.y + @divTrunc(cont.h, 2), 20));
    try std.testing.expectEqual(c.k_ra8_ok, c.ez_scene_present(&s_scene, &plan));
    try std.testing.expect(c.ez_scene_tick(&s_scene, 20 + c.k_zoom_settle_ms_default));
    try std.testing.expectEqual(c.k_ra8_ok, c.ez_scene_present(&s_scene, &plan));

    // V6: same armed loupe with lens CLOSED must not ask for repaint.
    try std.testing.expect(c.ez_scene_tap(&s_scene, cont.x + @divTrunc(cont.w, 2), cont.y + @divTrunc(cont.h, 2), 30));
    try std.testing.expectEqual(c.k_ra8_ok, c.ez_scene_present(&s_scene, &plan));
    s_scene.lens_on = false;
    try std.testing.expect(!c.ez_scene_tick(&s_scene, 30 + c.k_zoom_settle_ms_default));
    try std.testing.expectEqual(c.k_ra8_ok, c.ez_scene_present(&s_scene, &plan));
    try std.testing.expect(!plan.present);
}

test "selftest_matches_the_golden" {
    try tEzOpen();
    var st: c.ez_selftest_t = .{};
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ez_scene_selftest(null, &st));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ez_scene_selftest(&s_scene, null));
    try std.testing.expectEqual(c.k_ra8_ok, c.ez_scene_selftest(&s_scene, &st));

    try std.testing.expectEqual(k_t_ez_crc_1x, st.crc_1x);
    try std.testing.expectEqual(k_t_ez_crc_pan, st.crc_pan);
    try std.testing.expectEqual(k_t_ez_crc_2x, st.crc_2x);
    try std.testing.expectEqual(k_t_ez_crc_lens, st.crc_lens);
    try std.testing.expectEqual(k_t_ez_hits, st.hits);
    try std.testing.expectEqual(k_t_ez_misses, st.misses);
    try std.testing.expectEqual(k_t_ez_evicts, st.evictions);
    try std.testing.expectEqual(k_t_ez_warmed, st.warmed);

    try std.testing.expect(st.crc_1x != st.crc_pan);
    try std.testing.expect(st.crc_pan != st.crc_2x);
    try std.testing.expect(st.crc_2x != st.crc_lens);

    const page_tiles: u32 = (c.k_ez_page_w / c.k_ez_tile_edge) * (c.k_ez_page_h / c.k_ez_tile_edge);
    try std.testing.expect(st.misses < page_tiles);
    try std.testing.expect(st.misses <= c.k_ez_cells);
    try std.testing.expectEqual(@as(u32, 0), st.evictions);
}

test "prefetch_is_bounded" {
    try tEzOpen();
    var warmed: u16 = 0;
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ez_scene_prefetch(null, c.k_zoom_pan_right, &warmed));
    try std.testing.expectEqual(c.k_ra8_ok, c.ez_scene_prefetch(&s_scene, c.k_zoom_pan_none, &warmed));
    try std.testing.expectEqual(@as(u16, 0), warmed);
    try std.testing.expectEqual(c.k_ra8_ok, c.ez_scene_prefetch(&s_scene, c.k_zoom_pan_right, &warmed));
    try std.testing.expect(warmed <= @as(u16, @intCast(c.k_ez_prefetch_max)));
}

test "fnv1a_matches_the_reference" {
    try std.testing.expectEqual(@as(u32, 2166136261), c.ez_fnv1a(null, 0));
    try std.testing.expectEqual(@as(u32, 2166136261), c.ez_fnv1a("", 0));
    try std.testing.expectEqual(@as(u32, 0xE40C292C), c.ez_fnv1a("a", 1));
    try std.testing.expectEqual(@as(u32, 0xBF9CF968), c.ez_fnv1a("foobar", 6));
}
