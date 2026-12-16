// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `apps/board/stand_alone/ereader/tests/src/test_app_ereader_zoom.c`.

const std = @import("std");
const c = @import("ereader_test_abi.zig");
const ez = @import("ez_scene");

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
var s_cell_mem: [@as(usize, ez.k_ez_cells) * @as(usize, ez.k_ez_cell_bytes)]u8 = @splat(0);
var s_meta: [ez.k_ez_cells]c.fw_keycache_cell_t = @splat(std.mem.zeroes(c.fw_keycache_cell_t));
var s_keys: [ez.k_ez_cells]c.ra8_tile_key_t = @splat(std.mem.zeroes(c.ra8_tile_key_t));
var s_dims: [ez.k_ez_cells]c.ra8_tile_dims_t = @splat(std.mem.zeroes(c.ra8_tile_dims_t));
var s_buckets: [ez.k_ez_buckets]i32 = @splat(0);
var s_row: [ez.k_ez_row_bytes]u8 = @splat(0);
var s_strip: [ez.k_ez_strip_bytes]u8 = @splat(0);
var s_packed: [ez.k_ez_packed_bytes]u8 = @splat(0);
var s_scene: ez.ez_scene_t = std.mem.zeroes(ez.ez_scene_t);
var s_probe_cell: [ez.k_ez_cell_bytes]u8 = @splat(0);

fn tEzOpen() !void {
    s_fb = @splat(0);
    s_scene = std.mem.zeroes(ez.ez_scene_t);
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.fw_gfx_init(&s_fb, k_t_ez_fb_w, k_t_ez_fb_h, c.k_ra8_gfx_format_rgb565),
    );
    const cfg: ez.ez_scene_cfg_t = .{
        .fb = &s_fb,
        .fb_bytes = @intCast(@sizeOf(@TypeOf(s_fb))),
        .fb_w = k_t_ez_fb_w,
        .fb_h = k_t_ez_fb_h,
        .cell_mem = &s_cell_mem,
        .meta = @ptrCast(&s_meta),
        .keys = @ptrCast(&s_keys),
        .dims = @ptrCast(&s_dims),
        .buckets = &s_buckets,
        .row = &s_row,
        .strip = &s_strip,
        .@"packed" = &s_packed,
    };
    try std.testing.expectEqual(c.k_ra8_ok, ez.ez_scene_init(&s_scene, &cfg));
}

test "scene_init_validates" {
    s_scene = std.mem.zeroes(ez.ez_scene_t);
    var cfg: ez.ez_scene_cfg_t = .{};
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, ez.ez_scene_init(null, &cfg));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, ez.ez_scene_init(&s_scene, null));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, ez.ez_scene_init(&s_scene, &cfg));
    cfg.fb = &s_fb;
    cfg.cell_mem = &s_cell_mem;
    cfg.meta = @ptrCast(&s_meta);
    cfg.keys = @ptrCast(&s_keys);
    cfg.dims = @ptrCast(&s_dims);
    cfg.buckets = &s_buckets;
    cfg.row = &s_row;
    cfg.strip = &s_strip;
    cfg.@"packed" = &s_packed;
    cfg.fb_w = k_t_ez_tiny_fb;
    cfg.fb_h = k_t_ez_fb_h;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, ez.ez_scene_init(&s_scene, &cfg));
    cfg.fb_w = k_t_ez_fb_w;
    cfg.fb_h = k_t_ez_tiny_fb;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, ez.ez_scene_init(&s_scene, &cfg));
    try std.testing.expect(!s_scene.lens_on);
}

test "page_sampler_is_pure_and_bounded" {
    const a = ez.ez_page_sample(1234, 567);
    try std.testing.expectEqual(a, ez.ez_page_sample(1234, 567));
    try std.testing.expect(ez.ez_page_sample(0, 0) < ez.ez_page_sample(0, k_t_ez_rule_y));

    var key: ez.Ra8TileKey = .{
        .image_id = ez.k_ez_image_id,
        .tile_x = k_t_ez_tile_x,
        .tile_y = k_t_ez_tile_y,
    };
    var tw: u16 = 0;
    var th: u16 = 0;
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        ez.ez_tile_decode(null, null, &s_probe_cell, s_probe_cell.len, &tw, &th),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_no_mem,
        ez.ez_tile_decode(null, &key, &s_probe_cell, 1, &tw, &th),
    );
    try std.testing.expectEqual(
        c.k_ra8_ok,
        ez.ez_tile_decode(null, &key, &s_probe_cell, s_probe_cell.len, &tw, &th),
    );
    try std.testing.expectEqual(@as(u16, ez.k_ez_tile_edge), tw);
    try std.testing.expectEqual(@as(u16, ez.k_ez_tile_edge), th);
    try std.testing.expectEqual(
        ez.ez_page_sample(@as(u32, k_t_ez_tile_x) * ez.k_ez_tile_edge, @as(u32, k_t_ez_tile_y) * ez.k_ez_tile_edge),
        s_probe_cell[0],
    );

    key.tile_x = k_t_ez_off_tile;
    try std.testing.expectEqual(
        c.k_ra8_err_out_of_range,
        ez.ez_tile_decode(null, &key, &s_probe_cell, s_probe_cell.len, &tw, &th),
    );
    key.tile_x = k_t_ez_tile_x;
    key.tile_y = k_t_ez_off_tile;
    try std.testing.expectEqual(
        c.k_ra8_err_out_of_range,
        ez.ez_tile_decode(null, &key, &s_probe_cell, s_probe_cell.len, &tw, &th),
    );
}

test "zones_route_taps" {
    try tEzOpen();
    const cont = s_scene.content;
    try std.testing.expectEqual(ez.k_ez_zone_none, ez.ez_zone_hit(null, 0, 0));
    try std.testing.expectEqual(ez.k_ez_zone_toggle, ez.ez_zone_hit(&s_scene, 10, 10));
    try std.testing.expectEqual(
        ez.k_ez_zone_pan_left,
        ez.ez_zone_hit(&s_scene, cont.x + 4, cont.y + @divTrunc(cont.h, 2)),
    );
    try std.testing.expectEqual(
        ez.k_ez_zone_pan_right,
        ez.ez_zone_hit(&s_scene, (cont.x + cont.w) - 4, cont.y + @divTrunc(cont.h, 2)),
    );
    try std.testing.expectEqual(
        ez.k_ez_zone_pan_up,
        ez.ez_zone_hit(&s_scene, cont.x + @divTrunc(cont.w, 2), cont.y + 4),
    );
    try std.testing.expectEqual(
        ez.k_ez_zone_pan_down,
        ez.ez_zone_hit(&s_scene, cont.x + @divTrunc(cont.w, 2), (cont.y + cont.h) - 4),
    );
    try std.testing.expectEqual(
        ez.k_ez_zone_zoom,
        ez.ez_zone_hit(&s_scene, cont.x + @divTrunc(cont.w, 2), cont.y + @divTrunc(cont.h, 2)),
    );
    s_scene.lens_on = true;
    try std.testing.expectEqual(
        ez.k_ez_zone_lens,
        ez.ez_zone_hit(&s_scene, cont.x + @divTrunc(cont.w, 2), cont.y + @divTrunc(cont.h, 2)),
    );
    s_scene.lens_on = false;
    try std.testing.expectEqual(
        ez.k_ez_zone_none,
        ez.ez_zone_hit(&s_scene, cont.x + @divTrunc(cont.w, 2), cont.y + cont.h + 10),
    );

    try std.testing.expect(!ez.ez_scene_tap(null, 0, 0, 0));
    try std.testing.expectEqual(@as(u8, 1), s_scene.page.scale);
    try std.testing.expect(ez.ez_scene_tap(&s_scene, cont.x + @divTrunc(cont.w, 2), cont.y + @divTrunc(cont.h, 2), 1));
    try std.testing.expectEqual(@as(u8, 2), s_scene.page.scale);
    try std.testing.expect(ez.ez_scene_tap(&s_scene, cont.x + @divTrunc(cont.w, 2), cont.y + @divTrunc(cont.h, 2), 2));
    try std.testing.expectEqual(@as(u8, ez.k_ez_page_scale_max), s_scene.page.scale);
    try std.testing.expect(ez.ez_scene_tap(&s_scene, cont.x + @divTrunc(cont.w, 2), cont.y + @divTrunc(cont.h, 2), 3));
    try std.testing.expectEqual(@as(u8, 1), s_scene.page.scale);
    try std.testing.expect(ez.ez_scene_tap(&s_scene, 10, 10, 4));
    try std.testing.expect(s_scene.lens_on);
    try std.testing.expectEqual(@as(u8, ez.k_ez_lens_scale_min), s_scene.lens.scale);
    try std.testing.expect(ez.ez_scene_tap(&s_scene, cont.x + @divTrunc(cont.w, 2), cont.y + @divTrunc(cont.h, 2), 5));
    try std.testing.expectEqual(@as(u8, ez.k_ez_lens_scale_max), s_scene.lens.scale);
    try std.testing.expect(!ez.ez_scene_tap(&s_scene, cont.x + @divTrunc(cont.w, 2), cont.y + 4, 6));
}

fn presentLensOnly(content: ez.Ra8UiRect) !void {
    var plan: ez.ez_present_t = .{};
    try std.testing.expect(ez.ez_scene_tap(
        &s_scene,
        content.x + @divTrunc(content.w, 2),
        content.y + @divTrunc(content.h, 2),
        k_t_ez_burst_ms,
    ));
    try std.testing.expectEqual(c.k_ra8_ok, ez.ez_scene_render(&s_scene));
    try std.testing.expectEqual(c.k_ra8_ok, ez.ez_scene_present(&s_scene, &plan));
    try std.testing.expect(plan.present);
    try std.testing.expectEqual(@as(i32, ez.k_ez_lens_edge), plan.rect.w);
    try std.testing.expectEqual(@as(i32, ez.k_ez_lens_edge), plan.rect.h);
    try std.testing.expect(!plan.quality);
    try std.testing.expect(!ez.ez_scene_tick(null, 0));
    try std.testing.expect(ez.ez_scene_tick(&s_scene, k_t_ez_burst_ms + c.k_zoom_settle_ms_default));
    try std.testing.expectEqual(c.k_ra8_ok, ez.ez_scene_present(&s_scene, &plan));
    try std.testing.expect(plan.present);
    try std.testing.expect(plan.quality);
}

test "present_narrows_to_the_lens" {
    try tEzOpen();
    const cont = s_scene.content;
    var plan: ez.ez_present_t = .{};
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, ez.ez_scene_present(null, &plan));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, ez.ez_scene_present(&s_scene, null));

    try std.testing.expectEqual(c.k_ra8_ok, ez.ez_scene_render(&s_scene));
    try std.testing.expectEqual(c.k_ra8_ok, ez.ez_scene_present(&s_scene, &plan));
    try std.testing.expect(plan.present);
    try std.testing.expect(plan.quality);
    try std.testing.expectEqual(cont.w, plan.rect.w);
    try std.testing.expectEqual(cont.h, plan.rect.h);

    try std.testing.expectEqual(c.k_ra8_ok, ez.ez_scene_present(&s_scene, &plan));
    try std.testing.expect(!plan.present);

    try std.testing.expect(ez.ez_scene_tap(&s_scene, 10, 10, 100));
    try std.testing.expectEqual(c.k_ra8_ok, ez.ez_scene_render(&s_scene));
    try std.testing.expectEqual(c.k_ra8_ok, ez.ez_scene_present(&s_scene, &plan));
    try std.testing.expect(plan.present);
    try std.testing.expectEqual(cont.w, plan.rect.w);

    try std.testing.expect(ez.ez_scene_tap(&s_scene, 10, 10, 110));
    try std.testing.expect(!s_scene.lens_on);
    try std.testing.expectEqual(c.k_ra8_ok, ez.ez_scene_render(&s_scene));
    try std.testing.expectEqual(c.k_ra8_ok, ez.ez_scene_present(&s_scene, &plan));
    try std.testing.expect(plan.present);
    try std.testing.expectEqual(cont.w, plan.rect.w);

    try std.testing.expect(ez.ez_scene_tap(&s_scene, 10, 10, 120));
    try std.testing.expect(s_scene.lens_on);
    try std.testing.expectEqual(c.k_ra8_ok, ez.ez_scene_render(&s_scene));
    try std.testing.expectEqual(c.k_ra8_ok, ez.ez_scene_present(&s_scene, &plan));

    try presentLensOnly(cont);
}

test "scene_decisions_are_covered" {
    try tEzOpen();
    const cont = s_scene.content;

    // V3: up-pan clamps to no movement.
    try std.testing.expect(!ez.ez_scene_tap(&s_scene, cont.x + @divTrunc(cont.w, 2), cont.y + 4, 1));
    // V1: right-pan moves x only.
    try std.testing.expect(ez.ez_scene_tap(&s_scene, (cont.x + cont.w) - 4, cont.y + @divTrunc(cont.h, 2), 2));
    // V2: down-pan moves y only.
    try std.testing.expect(ez.ez_scene_tap(&s_scene, cont.x + @divTrunc(cont.w, 2), (cont.y + cont.h) - 4, 3));

    var plan: ez.ez_present_t = .{};
    try std.testing.expectEqual(c.k_ra8_ok, ez.ez_scene_present(&s_scene, &plan));
    // V4: page's own settle is due.
    try std.testing.expect(ez.ez_scene_tick(&s_scene, 3 + c.k_zoom_settle_ms_default));
    try std.testing.expectEqual(c.k_ra8_ok, ez.ez_scene_present(&s_scene, &plan));
    try std.testing.expect(!ez.ez_scene_tick(&s_scene, 3 + c.k_zoom_settle_ms_default));

    // V5: with loupe open, its settle asks for repaint.
    try std.testing.expect(ez.ez_scene_tap(&s_scene, 10, 10, 10));
    try std.testing.expect(s_scene.lens_on);
    try std.testing.expectEqual(c.k_ra8_ok, ez.ez_scene_present(&s_scene, &plan));
    try std.testing.expect(ez.ez_scene_tap(&s_scene, cont.x + @divTrunc(cont.w, 2), cont.y + @divTrunc(cont.h, 2), 20));
    try std.testing.expectEqual(c.k_ra8_ok, ez.ez_scene_present(&s_scene, &plan));
    try std.testing.expect(ez.ez_scene_tick(&s_scene, 20 + c.k_zoom_settle_ms_default));
    try std.testing.expectEqual(c.k_ra8_ok, ez.ez_scene_present(&s_scene, &plan));

    // V6: same armed loupe with lens CLOSED must not ask for repaint.
    try std.testing.expect(ez.ez_scene_tap(&s_scene, cont.x + @divTrunc(cont.w, 2), cont.y + @divTrunc(cont.h, 2), 30));
    try std.testing.expectEqual(c.k_ra8_ok, ez.ez_scene_present(&s_scene, &plan));
    s_scene.lens_on = false;
    try std.testing.expect(!ez.ez_scene_tick(&s_scene, 30 + c.k_zoom_settle_ms_default));
    try std.testing.expectEqual(c.k_ra8_ok, ez.ez_scene_present(&s_scene, &plan));
    try std.testing.expect(!plan.present);
}

test "selftest_matches_the_golden" {
    try tEzOpen();
    var st: ez.ez_selftest_t = .{};
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, ez.ez_scene_selftest(null, &st));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, ez.ez_scene_selftest(&s_scene, null));
    try std.testing.expectEqual(c.k_ra8_ok, ez.ez_scene_selftest(&s_scene, &st));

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

    const page_tiles: u32 = (ez.k_ez_page_w / ez.k_ez_tile_edge) * (ez.k_ez_page_h / ez.k_ez_tile_edge);
    try std.testing.expect(st.misses < page_tiles);
    try std.testing.expect(st.misses <= ez.k_ez_cells);
    try std.testing.expectEqual(@as(u32, 0), st.evictions);
}

test "prefetch_is_bounded" {
    try tEzOpen();
    var warmed: u16 = 0;
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, ez.ez_scene_prefetch(null, ez.k_zoom_pan_right, &warmed));
    try std.testing.expectEqual(c.k_ra8_ok, ez.ez_scene_prefetch(&s_scene, ez.k_zoom_pan_none, &warmed));
    try std.testing.expectEqual(@as(u16, 0), warmed);
    try std.testing.expectEqual(c.k_ra8_ok, ez.ez_scene_prefetch(&s_scene, ez.k_zoom_pan_right, &warmed));
    try std.testing.expect(warmed <= @as(u16, @intCast(ez.k_ez_prefetch_max)));
}

test "fnv1a_matches_the_reference" {
    try std.testing.expectEqual(@as(u32, 2166136261), ez.ez_fnv1a(null, 0));
    try std.testing.expectEqual(@as(u32, 2166136261), ez.ez_fnv1a("", 0));
    try std.testing.expectEqual(@as(u32, 0xE40C292C), ez.ez_fnv1a("a", 1));
    try std.testing.expectEqual(@as(u32, 0xBF9CF968), ez.ez_fnv1a("foobar", 6));
}
