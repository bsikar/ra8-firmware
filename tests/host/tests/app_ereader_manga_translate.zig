// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Host tests for ereader manga translation workflows.

const std = @import("std");
const c = @import("ereader_test_types.zig");
const mg = @import("mg_reader");
const mg_trn = @import("mg_translate");
const mg_fix = @import("mg_translate_fixture");

const mt_fb_w: u32 = 1024;
const mt_fb_h: u32 = 600;
const mt_tile_edge: u32 = 256;
const mt_cap_edge: u32 = 2048;
const mt_cell_bytes: u32 = 256 * 256;
const mt_view_cols: u32 = ((mt_fb_w + mt_tile_edge - 1) / mt_tile_edge) + 1;
const mt_view_rows: u32 = (((mt_fb_h - mg.k_mg_statusbar_h) + mt_tile_edge - 1) / mt_tile_edge) + 1;
const mt_cells: u32 = (mt_view_cols + 1) * (mt_view_rows + 1);
const mt_buckets: u32 = 64;
const mt_scratch: usize = 96 * 1024;
const mt_work: usize = 3203832;
const mt_store: usize = 4 * 1024 * 1024;
const mt_image_id: u32 = 1;
const mt_golden_crc: u32 = 0x5CBD900B;
const mt_title_alt: u32 = 202;
const mt_title_base: u32 = 300;
const mt_extra_titles: u32 = 20;
const mt_toggle_x: i32 = 950;
const mt_chap_x: i32 = 800;
const mt_bar_y: i32 = 24;
const mt_b0_panel_x: i32 = 200;
const mt_b0_panel_y: i32 = 180;
const mt_b1_panel_x: i32 = 500;
const mt_b1_panel_y: i32 = 250;
const mt_pan_r_x: i32 = 950;
const mt_pan_r_y: i32 = 300;
const mt_zoom_bg_x: i32 = 500;
const mt_zoom_bg_y: i32 = 390;
const mt_fit_b1_x: i32 = 445;
const mt_fit_b1_y: i32 = 118;
const mt_popup_hdr_w: usize = 32;
const mt_trn1_cap: usize = 4096;
const mt_corrupt_off: usize = 20;

var state_fb: [@as(usize, mt_fb_h) * @as(usize, mt_fb_w)]u16 = @splat(0);
var orig_fb: [@as(usize, mt_fb_h) * @as(usize, mt_fb_w)]u16 = @splat(0);
var orig_fb_ready: bool = false;
var state_cell_mem: [@as(usize, mt_cells) * @as(usize, mt_cell_bytes)]u8 = @splat(0);
var state_keys: [mt_cells]c.Ra8TileKey = @splat(.{});
var state_dims: [mt_cells]c.Ra8TileDims = @splat(.{});
var state_meta: [mt_cells]c.FwKeycacheCell = @splat(.{});
var state_buckets: [mt_buckets]i32 = @splat(0);
var state_scratch: [mt_scratch]u8 = @splat(0);
var state_work: [mt_work]u8 = @splat(0);
var store_buf: [mt_store]u8 = @splat(0);
var store: c.JofMemstore = .{};
var state_info: c.JofInfo = .{};
var state_cache: c.FwTileCache = .{};
var tile_src: mg.mg_tile_src_t = .{};
var reader: mg.mg_reader_t = std.mem.zeroes(mg.mg_reader_t);
var bad_buf: [mt_trn1_cap]u8 = @splat(0);

const MtPngCursor = struct {
    data: [*]const u8,
    len: u32,
    pos: u32,
};

fn mtPngPull(ctx: ?*anyopaque, buf_opt: ?[*]u8, cap: usize, got_opt: ?*usize) callconv(.c) c.Ra8Err {
    const buf = buf_opt orelse return c.ra8_err_null_ptr;
    const got = got_opt orelse return c.ra8_err_null_ptr;
    const cur: *MtPngCursor = @ptrCast(@alignCast(ctx.?));
    const avail: u32 = cur.len - cur.pos;
    const take: usize = if (cap < avail) cap else avail;
    @memcpy(buf[0..take], cur.data[cur.pos..][0..take]);
    cur.pos += @intCast(take);
    got.* = take;
    return c.ra8_ok;
}

fn mtSilentLog(_: ?*anyopaque, _: u8) callconv(.c) void {}

fn mtSetupReader() !void {
    const need = c.jof_work_bytes(
        @intCast(mt_cap_edge),
        @intCast(mt_cap_edge),
        @intCast(mt_tile_edge),
        @intCast(mt_tile_edge),
    );
    try std.testing.expect(need > 0 and need <= state_work.len);
    var cur: MtPngCursor = .{ .data = c.mg_png, .len = c.k_mg_png_len, .pos = 0 };
    store = .{ .buf = &store_buf, .cap = store_buf.len, .len = 0 };
    const pcfg: c.JofProduceCfg = .{
        .pull = mtPngPull,
        .pull_ctx = &cur,
        .sink = c.jof_memstore_sink,
        .sink_ctx = &store,
        .tile_w = @intCast(mt_tile_edge),
        .tile_h = @intCast(mt_tile_edge),
        .codec = c.jof_codec_deflate,
        .max_width = @intCast(mt_cap_edge),
        .max_height = @intCast(mt_cap_edge),
        .work = &state_work,
        .work_cap = state_work.len,
    };
    try std.testing.expectEqual(c.ra8_ok, c.jof_produce(&pcfg, &state_info));
    try std.testing.expectEqual(
        c.ra8_ok,
        c.jof_parse(c.jof_memstore_pread, &store, store.len, &state_info),
    );
    tile_src = .{
        .info = @ptrCast(&state_info),
        .pread = c.jof_memstore_pread,
        .pread_ctx = &store,
        .scratch = &state_scratch,
        .scratch_cap = @intCast(state_scratch.len),
    };
    const ccfg: c.FwTileCacheCfg = .{
        .cell_mem = &state_cell_mem,
        .cell_bytes = mt_cell_bytes,
        .cell_count = mt_cells,
        .meta = &state_meta,
        .keys = &state_keys,
        .dims = &state_dims,
        .buckets = &state_buckets,
        .bucket_count = mt_buckets,
        .decode = @ptrCast(&mg.mg_tile_decode),
        .decode_ctx = &tile_src,
    };
    try std.testing.expectEqual(c.ra8_ok, c.fw_tile_cache_init(&state_cache, &ccfg));
    try std.testing.expectEqual(
        c.ra8_ok,
        c.fw_gfx_init(&state_fb, @intCast(mt_fb_w), @intCast(mt_fb_h), c.ra8_gfx_format_rgb565),
    );
    const rcfg: mg.mg_reader_cfg_t = .{
        .fb = &state_fb,
        .fb_w = @intCast(mt_fb_w),
        .fb_h = @intCast(mt_fb_h),
        .cache = &state_cache,
        .info = @ptrCast(&state_info),
        .image_id = mt_image_id,
    };
    try std.testing.expectEqual(c.ra8_ok, mg.mg_reader_init(&reader, &rcfg));
}

fn ensureOrigBaseline() !void {
    if (orig_fb_ready) return;
    try mtSetupReader();
    try std.testing.expectEqual(c.ra8_ok, mg.mg_reader_render(&reader));
    try std.testing.expectEqual(mt_golden_crc, mg.mg_fnv1a(&state_fb, @intCast(@sizeOf(@TypeOf(state_fb)))));
    @memcpy(&orig_fb, &state_fb);
    orig_fb_ready = true;
}

fn mtContentMatchesOrig() bool {
    const row_start: usize = mg.k_mg_statusbar_h;
    const row_limit: usize = mt_fb_h - mg.k_mg_minimap_h - mg.k_mg_minimap_pad - 1;
    for (row_start..row_limit) |row| {
        const off = row * mt_fb_w;
        if (!std.mem.eql(u16, state_fb[off..][0..mt_fb_w], orig_fb[off..][0..mt_fb_w])) {
            return false;
        }
    }
    return true;
}

test "ereader_manga_translate: unbound baseline unchanged" {
    c.ra8_log_set_byte_sink(mtSilentLog, null);
    defer c.ra8_log_set_byte_sink(null, null);

    try mtSetupReader();
    try std.testing.expect(reader.trn == null);
    try std.testing.expectEqual(c.ra8_ok, mg.mg_reader_render(&reader));
    try std.testing.expectEqual(mt_golden_crc, mg.mg_fnv1a(&state_fb, @intCast(@sizeOf(@TypeOf(state_fb)))));
    @memcpy(&orig_fb, &state_fb);
    orig_fb_ready = true;
    try std.testing.expectEqual(mg.k_mg_zone_none, mg.mg_zone_hit(&reader, mt_toggle_x, mt_bar_y));
    var st: [mt_popup_hdr_w]u8 = @splat(0);
    try std.testing.expectEqual(c.ra8_ok, mg.mg_reader_status(&reader, &st, @intCast(st.len)));
    try std.testing.expectEqualStrings("MANGA  1:1  x=0 y=0", std.mem.sliceTo(&st, 0));
}

test "ereader_manga_translate: per-title toggle and LRU isolation" {
    c.ra8_log_set_byte_sink(mtSilentLog, null);
    defer c.ra8_log_set_byte_sink(null, null);

    try ensureOrigBaseline();
    try mtSetupReader();
    try std.testing.expect(mg_fix.mg_translate_fixture_attach(@ptrCast(&reader)));
    const ctrn = mg_fix.mg_translate_fixture_ctx();
    try std.testing.expect(ctrn != null);
    const trn: *mg_trn.mg_translate_ctx_t = @ptrCast(@alignCast(reader.trn.?));
    try std.testing.expect(!mg_trn.mg_translate_get_title_mode(trn, mg_fix.k_mg_trn_fix_title_id));
    try std.testing.expectEqual(c.ra8_ok, mg.mg_reader_render(&reader));
    try std.testing.expect(mtContentMatchesOrig());

    var mode_lbl: [mg_trn.k_mg_trn_label_cap]u8 = @splat(0);
    try std.testing.expectEqual(
        c.ra8_ok,
        mg_trn.mg_translate_format_mode_pill(trn, &mode_lbl, @intCast(mode_lbl.len)),
    );
    try std.testing.expectEqualStrings("ORIG", std.mem.sliceTo(&mode_lbl, 0));

    try std.testing.expectEqual(
        mg.k_mg_zone_trn_toggle,
        mg.mg_zone_hit(&reader, mt_toggle_x, mt_bar_y),
    );
    try std.testing.expect(mg.mg_reader_tap(&reader, mt_toggle_x, mt_bar_y));
    try std.testing.expect(mg_trn.mg_translate_get_title_mode(trn, mg_fix.k_mg_trn_fix_title_id));
    try std.testing.expect(mg_trn.mg_translate_overlays_active(trn));
    try std.testing.expectEqual(c.ra8_ok, mg.mg_reader_render(&reader));
    try std.testing.expect(!mtContentMatchesOrig());
    try std.testing.expect(trn.last_damage_count >= 2);
    try std.testing.expectEqual(
        c.ra8_ok,
        mg_trn.mg_translate_format_mode_pill(trn, &mode_lbl, @intCast(mode_lbl.len)),
    );
    try std.testing.expectEqualStrings("TRN", std.mem.sliceTo(&mode_lbl, 0));

    var alt: mg_trn.mg_trn_chapter_t = .{};
    alt.chapter_order = 1;
    try std.testing.expectEqual(
        c.ra8_ok,
        mg_trn.mg_translate_open_title(trn, mt_title_alt, @ptrCast(&alt), 1, 0),
    );
    try std.testing.expect(!mg_trn.mg_translate_get_title_mode(trn, mt_title_alt));
    try std.testing.expect(mg_trn.mg_translate_get_title_mode(trn, mg_fix.k_mg_trn_fix_title_id));

    var i: u32 = 0;
    while (i < mt_extra_titles) : (i += 1) {
        try std.testing.expectEqual(
            c.ra8_ok,
            mg_trn.mg_translate_set_title_mode(trn, mt_title_base + i, (i & 1) == 0),
        );
    }
    try std.testing.expect(mg_trn.mg_translate_get_title_mode(trn, mt_title_base + mt_extra_titles - 2));
    try std.testing.expect(!mg_trn.mg_translate_get_title_mode(trn, mt_title_base + mt_extra_titles - 1));
}

test "ereader_manga_translate: bubble tap source + OCR confidence" {
    c.ra8_log_set_byte_sink(mtSilentLog, null);
    defer c.ra8_log_set_byte_sink(null, null);

    try mtSetupReader();
    try std.testing.expect(mg_fix.mg_translate_fixture_attach(@ptrCast(&reader)));
    const trn: *mg_trn.mg_translate_ctx_t = @ptrCast(@alignCast(reader.trn.?));
    try std.testing.expect(mg.mg_reader_tap(&reader, mt_toggle_x, mt_bar_y));
    try std.testing.expectEqual(c.ra8_ok, mg.mg_reader_render(&reader));
    const crc_no_popup = mg.mg_fnv1a(&state_fb, @intCast(@sizeOf(@TypeOf(state_fb))));

    try std.testing.expect(mg.mg_reader_tap(&reader, mt_b0_panel_x, mt_b0_panel_y));
    try std.testing.expect(trn.popup.open);
    try std.testing.expectEqual(@as(u16, 0), trn.popup.reading_order);
    try std.testing.expectEqual(@as(u16, @intCast(mg_fix.k_mg_trn_fix_b0_conf_bps)), trn.popup.ocr_confidence_bps);
    try std.testing.expectEqualStrings(
        "\xE3\x81\x8A\xE3\x81\xAF\xE3\x82\x88\xE3\x81\x86!",
        std.mem.sliceTo(&trn.popup.source_utf8, 0),
    );
    var hdr: [mg_trn.k_mg_trn_label_cap]u8 = @splat(0);
    var body: [mg_trn.k_mg_trn_preview_cap]u8 = @splat(0);
    try std.testing.expectEqual(
        c.ra8_ok,
        mg_trn.mg_translate_format_popup_header(&trn.popup, &hdr, @intCast(hdr.len)),
    );
    try std.testing.expectEqual(
        c.ra8_ok,
        mg_trn.mg_translate_format_popup_body(&trn.popup, &body, @intCast(body.len)),
    );
    try std.testing.expectEqualStrings("ORIG 96.5% (#1)", std.mem.sliceTo(&hdr, 0));
    try std.testing.expectEqualStrings("[U+304A][U+306F][U+3088][U+3046]!", std.mem.sliceTo(&body, 0));
    try std.testing.expectEqual(c.ra8_ok, mg.mg_reader_render(&reader));
    try std.testing.expect(crc_no_popup != mg.mg_fnv1a(&state_fb, @intCast(@sizeOf(@TypeOf(state_fb)))));

    try std.testing.expect(mg.mg_reader_tap(&reader, mt_b1_panel_x, mt_b1_panel_y));
    try std.testing.expect(trn.popup.open);
    try std.testing.expectEqual(@as(u16, 1), trn.popup.reading_order);
    try std.testing.expectEqual(@as(u16, @intCast(mg_fix.k_mg_trn_fix_b1_conf_bps)), trn.popup.ocr_confidence_bps);
    try std.testing.expectEqual(
        c.ra8_ok,
        mg_trn.mg_translate_format_popup_header(&trn.popup, &hdr, @intCast(hdr.len)),
    );
    try std.testing.expectEqualStrings("ORIG 88.4% (#2)", std.mem.sliceTo(&hdr, 0));

    try std.testing.expect(mg.mg_reader_tap(&reader, mt_b1_panel_x, mt_b1_panel_y));
    try std.testing.expect(!trn.popup.open);

    try std.testing.expect(mg.mg_reader_tap(&reader, mt_zoom_bg_x, mt_zoom_bg_y));
    try std.testing.expectEqual(@as(u8, mg.k_mg_zoom_fit), reader.zoom);
    try std.testing.expect(mg.mg_reader_tap(&reader, mt_fit_b1_x, mt_fit_b1_y));
    try std.testing.expect(trn.popup.open);
    try std.testing.expectEqual(@as(u16, 1), trn.popup.reading_order);
    try std.testing.expect(mg.mg_reader_tap(&reader, mt_zoom_bg_x, mt_zoom_bg_y));
    try std.testing.expect(!trn.popup.open);
    try std.testing.expect(mg.mg_reader_tap(&reader, mt_zoom_bg_x, mt_zoom_bg_y));
    try std.testing.expectEqual(@as(u8, mg.k_mg_zoom_full), reader.zoom);
    try std.testing.expect(mg.mg_reader_tap(&reader, mt_pan_r_x, mt_pan_r_y));
    try std.testing.expectEqual(@as(i32, 256), reader.view_x);
    try std.testing.expect(mg.mg_reader_tap(&reader, mt_b1_panel_x - 256, mt_b1_panel_y));
    try std.testing.expect(trn.popup.open);
    try std.testing.expectEqual(@as(u16, 1), trn.popup.reading_order);
}

test "ereader_manga_translate: queued markers and missing/stale fallback" {
    c.ra8_log_set_byte_sink(mtSilentLog, null);
    defer c.ra8_log_set_byte_sink(null, null);

    try ensureOrigBaseline();
    try mtSetupReader();
    try std.testing.expect(mg_fix.mg_translate_fixture_attach(@ptrCast(&reader)));
    const trn: *mg_trn.mg_translate_ctx_t = @ptrCast(@alignCast(reader.trn.?));
    try std.testing.expect(mg.mg_reader_tap(&reader, mt_toggle_x, mt_bar_y));

    var chap_lbl: [mg_trn.k_mg_trn_label_cap]u8 = @splat(0);
    var mode_lbl: [mg_trn.k_mg_trn_label_cap]u8 = @splat(0);
    try std.testing.expectEqual(mg_trn.k_mg_trn_job_none, mg_trn.mg_translate_query_chapter_marker(trn, 0));
    try std.testing.expectEqual(mg_trn.k_mg_trn_job_queued, mg_trn.mg_translate_query_chapter_marker(trn, 1));
    try std.testing.expectEqual(mg_trn.k_mg_trn_job_translating, mg_trn.mg_translate_query_chapter_marker(trn, 2));
    try std.testing.expectEqual(mg_trn.k_mg_trn_job_none, mg_trn.mg_translate_query_chapter_marker(trn, 3));

    try std.testing.expect(mg.mg_reader_tap(&reader, mt_chap_x, mt_bar_y));
    try std.testing.expectEqual(mg_trn.k_mg_trn_sidecar_none, mg_trn.mg_translate_sidecar_state(trn));
    try std.testing.expect(mg_trn.mg_translate_is_fallback_active(trn));
    try std.testing.expect(!mg_trn.mg_translate_overlays_active(trn));
    try std.testing.expectEqual(c.ra8_ok, mg.mg_reader_render(&reader));
    try std.testing.expect(mtContentMatchesOrig());
    try std.testing.expectEqual(
        c.ra8_ok,
        mg_trn.mg_translate_format_chapter_pill(trn, &chap_lbl, @intCast(chap_lbl.len)),
    );
    try std.testing.expectEqual(
        c.ra8_ok,
        mg_trn.mg_translate_format_mode_pill(trn, &mode_lbl, @intCast(mode_lbl.len)),
    );
    try std.testing.expectEqualStrings("CH2:QUEUED", std.mem.sliceTo(&chap_lbl, 0));
    try std.testing.expectEqualStrings("ORIG!", std.mem.sliceTo(&mode_lbl, 0));

    try std.testing.expect(mg.mg_reader_tap(&reader, mt_chap_x, mt_bar_y));
    try std.testing.expectEqual(
        c.ra8_ok,
        mg_trn.mg_translate_format_chapter_pill(trn, &chap_lbl, @intCast(chap_lbl.len)),
    );
    try std.testing.expectEqualStrings("CH3:TRANS..", std.mem.sliceTo(&chap_lbl, 0));

    try std.testing.expect(mg.mg_reader_tap(&reader, mt_chap_x, mt_bar_y));
    try std.testing.expectEqual(mg_trn.k_mg_trn_sidecar_stale, mg_trn.mg_translate_sidecar_state(trn));
    try std.testing.expect(mg_trn.mg_translate_is_fallback_active(trn));
    try std.testing.expectEqual(c.ra8_ok, mg.mg_reader_render(&reader));
    try std.testing.expect(mtContentMatchesOrig());
    try std.testing.expectEqual(
        c.ra8_ok,
        mg_trn.mg_translate_format_chapter_pill(trn, &chap_lbl, @intCast(chap_lbl.len)),
    );
    try std.testing.expectEqualStrings("CH4:STALE", std.mem.sliceTo(&chap_lbl, 0));

    try std.testing.expect(mg.mg_reader_tap(&reader, mt_chap_x, mt_bar_y));
    try std.testing.expectEqual(@as(usize, 0), trn.active_chapter);
    try std.testing.expect(mg_trn.mg_translate_overlays_active(trn));
}

test "ereader_manga_translate: corrupt sidecar and defensive error guards" {
    c.ra8_log_set_byte_sink(mtSilentLog, null);
    defer c.ra8_log_set_byte_sink(null, null);

    try mtSetupReader();
    try std.testing.expect(mg_fix.mg_translate_fixture_attach(@ptrCast(&reader)));
    const src_ctx: *mg_trn.mg_translate_ctx_t = @ptrCast(@alignCast(reader.trn.?));
    const good_len = src_ctx.chapters[0].sidecar_len;
    try std.testing.expect(good_len > mt_corrupt_off and good_len <= bad_buf.len);
    @memcpy(bad_buf[0..good_len], src_ctx.chapters[0].sidecar_buf.?[0..good_len]);
    bad_buf[mt_corrupt_off] ^= 0xFF;

    var local: mg_trn.mg_translate_ctx_t = std.mem.zeroes(mg_trn.mg_translate_ctx_t);
    try std.testing.expectEqual(c.ra8_err_null_ptr, mg_trn.mg_translate_init(null));
    try std.testing.expectEqual(c.ra8_ok, mg_trn.mg_translate_init(&local));
    try std.testing.expectEqual(c.ra8_err_invalid_size, mg_trn.mg_translate_bind_job(&local, &bad_buf, 0));
    try std.testing.expectEqual(c.ra8_err_null_ptr, mg_trn.mg_translate_bind_job(&local, null, 4));

    const corrupt_ch: mg_trn.mg_trn_chapter_t = .{
        .chapter_order = 9,
        .expected_key = src_ctx.chapters[0].expected_key,
        .sidecar_buf = &bad_buf,
        .sidecar_len = good_len,
        .static_marker = mg_trn.k_mg_trn_job_paused,
    };
    try std.testing.expectEqual(c.ra8_ok, mg_trn.mg_translate_open_title(&local, 77, @ptrCast(&corrupt_ch), 1, 0));
    try std.testing.expectEqual(c.ra8_ok, mg_trn.mg_translate_set_title_mode(&local, 77, true));
    try std.testing.expectEqual(mg_trn.k_mg_trn_sidecar_corrupt, mg_trn.mg_translate_sidecar_state(&local));
    try std.testing.expect(mg_trn.mg_translate_is_fallback_active(&local));
    try std.testing.expect(!mg_trn.mg_translate_overlays_active(&local));
    var lbl: [mg_trn.k_mg_trn_label_cap]u8 = @splat(0);
    try std.testing.expectEqual(
        c.ra8_ok,
        mg_trn.mg_translate_format_chapter_pill(&local, &lbl, @intCast(lbl.len)),
    );
    try std.testing.expectEqualStrings("CH9:PAUSED", std.mem.sliceTo(&lbl, 0));

    var oob_page = src_ctx.chapters[0];
    oob_page.page_index = 99;
    try std.testing.expectEqual(c.ra8_ok, mg_trn.mg_translate_open_title(&local, 78, @ptrCast(&oob_page), 1, 0));
    try std.testing.expectEqual(mg_trn.k_mg_trn_sidecar_stale, mg_trn.mg_translate_sidecar_state(&local));
}
