// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/graphics/src/test_longstrip.c`.

const std = @import("std");
const c = @import("graphics_test_compat");

const k_t_ftr_off_magic: usize = 12;
const k_band_index_poison: u16 = 0xFF;
const k_atlas_off_tile_h: usize = 10;
const k_atlas_off_bpp: usize = 12;
const k_atlas_off_codec: usize = 13;
const k_band_index_poison_wide: u16 = 0xFFFF;
const k_scroll_beyond_ends: i32 = 100000;

const k_t_wt_width: u32 = 192;
const k_t_wt_band_h: u32 = 64;
const k_t_wt_height: u32 = 800;
const k_t_wt_bands: u32 = 13;
const k_t_wt_last_band_h: u32 = 32;
const k_t_wt_bpp: u8 = 3;
const k_t_wt_view_w: u16 = 192;
const k_t_wt_view_h: u16 = 256;
const k_t_wt_max_scroll: i32 = 544;
const k_t_wt_band_bytes: u32 = 192 * 64 * 3;

const k_t_wt_cells: u32 = 4;
const k_t_wt_buckets: u32 = 8;

const k_t_hdr_bytes: u32 = 32;
const k_t_ftr_bytes: u32 = 16;
const k_t_idx_entry: u32 = 8;
const k_t_atlas_cap: usize = 512 * 1024;
const k_t_byte_mask: u32 = 0xFF;

const k_t_magic_jof1 = "JOF1";
const k_t_magic_jofe = "JOFE";

var s_atlas: [k_t_atlas_cap]u8 = @splat(0);
var s_cells: [k_t_wt_cells * k_t_wt_band_bytes]u8 = @splat(0);
var s_keys: [k_t_wt_cells]c.ra8_tile_key_t = @splat(.{});
var s_dims: [k_t_wt_cells]c.ra8_tile_dims_t = @splat(.{});
var s_meta: [k_t_wt_cells]c.fw_keycache_cell_t = @splat(.{});
var s_buckets: [k_t_wt_buckets]i32 = @splat(0);
var s_view_fb: [@as(usize, k_t_wt_view_h) * @as(usize, k_t_wt_view_w) * 3]u8 = @splat(0);
var s_canvas_covered: [k_t_wt_height]bool = @splat(false);

var s_store: c.jof_memstore_t = .{};
var s_dctx: c.longstrip_decode_ctx_t = .{};
var s_cache: c.fw_tile_cache_t = .{};

const BlitCtx = struct {
    scroll_y: i32 = 0,
    px_checked: u32 = 0,
};

var s_blit: BlitCtx = .{};

fn tWtPixel(canvas_x: u32, canvas_y: u32, out: *[3]u8) void {
    out[0] = @intCast(canvas_y & k_t_byte_mask);
    out[1] = @intCast((canvas_y >> 8) & k_t_byte_mask);
    out[2] = @intCast(canvas_x & k_t_byte_mask);
}

fn tWtPutU16(p: []u8, v: u16) void {
    p[0] = @truncate(v & 0xFF);
    p[1] = @truncate((v >> 8) & 0xFF);
}

fn tWtPutU32(p: []u8, v: u32) void {
    p[0] = @truncate(v & 0xFF);
    p[1] = @truncate((v >> 8) & 0xFF);
    p[2] = @truncate((v >> 16) & 0xFF);
    p[3] = @truncate((v >> 24) & 0xFF);
}

fn tWtWriteHeader(width: u32, height: u32, band_h: u32, bands: u32) void {
    @memset(s_atlas[0..k_t_hdr_bytes], 0);
    @memcpy(s_atlas[0..4], k_t_magic_jof1);
    tWtPutU16(s_atlas[4..], @intCast(width));
    tWtPutU16(s_atlas[6..], @intCast(height));
    tWtPutU16(s_atlas[8..], @intCast(width));
    tWtPutU16(s_atlas[k_atlas_off_tile_h..], @intCast(band_h));
    s_atlas[k_atlas_off_bpp] = k_t_wt_bpp;
    s_atlas[k_atlas_off_codec] = @intCast(c.k_jof_codec_raw);
    tWtPutU32(s_atlas[16..], bands);
}

fn tWtWriteBands(width: u32, height: u32, band_h: u32, bands: u32, tile_off: []u32, tile_len: []u32) u32 {
    var off: u32 = k_t_hdr_bytes;
    for (0..bands) |n| {
        const y0: u32 = @as(u32, @intCast(n)) * band_h;
        const th: u32 = @min(height - y0, band_h);
        tile_off[n] = off;
        tile_len[n] = width * th * k_t_wt_bpp;
        for (0..th) |r| {
            for (0..width) |x| {
                var px: [3]u8 = undefined;
                tWtPixel(@intCast(x), y0 + @as(u32, @intCast(r)), &px);
                @memcpy(s_atlas[off .. off + 3], &px);
                off += k_t_wt_bpp;
            }
        }
    }
    return off;
}

fn tWtWriteIndexAndFooter(off_in: u32, tiles: u32, tile_off: []const u32, tile_len: []const u32) u32 {
    var off = off_in;
    const index_off = off;
    for (0..tiles) |n| {
        tWtPutU32(s_atlas[off..], tile_off[n]);
        tWtPutU32(s_atlas[off + 4 ..], tile_len[n]);
        off += k_t_idx_entry;
    }
    const total = off + k_t_ftr_bytes;
    tWtPutU32(s_atlas[off..], index_off);
    tWtPutU32(s_atlas[off + 4 ..], tiles);
    tWtPutU32(s_atlas[off + 8 ..], total);
    @memcpy(s_atlas[off + k_t_ftr_off_magic .. off + k_t_ftr_off_magic + 4], k_t_magic_jofe);
    return total;
}

fn tWtBuildStrip() u32 {
    tWtWriteHeader(k_t_wt_width, k_t_wt_height, k_t_wt_band_h, k_t_wt_bands);
    var tile_off: [k_t_wt_bands]u32 = @splat(0);
    var tile_len: [k_t_wt_bands]u32 = @splat(0);
    const off = tWtWriteBands(k_t_wt_width, k_t_wt_height, k_t_wt_band_h, k_t_wt_bands, &tile_off, &tile_len);
    return tWtWriteIndexAndFooter(off, k_t_wt_bands, &tile_off, &tile_len);
}

fn tWtBuildTwoColumnAtlas() u32 {
    const width: u16 = 64;
    const height: u16 = 128;
    const tw: u16 = 32;
    const th: u16 = 64;
    @memset(s_atlas[0..k_t_hdr_bytes], 0);
    @memcpy(s_atlas[0..4], k_t_magic_jof1);
    tWtPutU16(s_atlas[4..], width);
    tWtPutU16(s_atlas[6..], height);
    tWtPutU16(s_atlas[8..], tw);
    tWtPutU16(s_atlas[k_atlas_off_tile_h..], th);
    s_atlas[k_atlas_off_bpp] = 1;
    s_atlas[k_atlas_off_codec] = @intCast(c.k_jof_codec_raw);
    const cols: u32 = (width + tw - 1) / tw;
    const rows: u32 = (height + th - 1) / th;
    const tiles: u32 = cols * rows;
    tWtPutU32(s_atlas[16..], tiles);
    var off: u32 = k_t_hdr_bytes;
    var offs: [8]u32 = @splat(0);
    var lens: [8]u32 = @splat(0);
    for (0..tiles) |n| {
        offs[n] = off;
        lens[n] = @as(u32, tw) * @as(u32, th);
        @memset(s_atlas[off .. off + lens[n]], @truncate(n));
        off += lens[n];
    }
    return tWtWriteIndexAndFooter(off, tiles, &offs, &lens);
}

fn tWtBlit(
    ctx: ?*anyopaque,
    px: [*c]const u8,
    sw: u16,
    sh: u16,
    bpp: u8,
    dst_x: i32,
    dst_y: i32,
) callconv(.c) c.ra8_err_t {
    const b: *BlitCtx = @ptrCast(@alignCast(ctx.?));
    if (bpp != k_t_wt_bpp or sw != k_t_wt_width) return c.k_ra8_fail;

    for (0..sh) |row_u| {
        const row: i32 = @intCast(row_u);
        const fy: i32 = dst_y + row;
        if (fy < 0 or fy >= @as(i32, k_t_wt_view_h)) continue;
        const canvas_y: u32 = @intCast(b.scroll_y + fy);
        if (canvas_y < k_t_wt_height) {
            s_canvas_covered[canvas_y] = true;
        }
        for (0..sw) |col_u| {
            const col: i32 = @intCast(col_u);
            const fx: i32 = dst_x + col;
            if (fx < 0 or fx >= @as(i32, k_t_wt_view_w)) continue;
            const soff = ((@as(usize, @intCast(row)) * sw) + @as(usize, @intCast(col))) * bpp;
            const sp = px[soff .. soff + 3];
            var expect: [3]u8 = undefined;
            tWtPixel(@intCast(col), canvas_y, &expect);
            if (!std.mem.eql(u8, &expect, sp)) return c.k_ra8_fail;
            const doff = ((@as(usize, @intCast(fy)) * k_t_wt_view_w) + @as(usize, @intCast(fx))) * 3;
            @memcpy(s_view_fb[doff .. doff + 3], sp);
            b.px_checked += 1;
        }
    }
    return c.k_ra8_ok;
}

fn tWtOpen(wt: *c.longstrip_t) !void {
    const total = tWtBuildStrip();
    s_store = .{ .buf = &s_atlas, .cap = k_t_atlas_cap, .len = total };
    s_dctx = .{
        .pread = c.jof_memstore_pread,
        .pread_ctx = &s_store,
        .scratch = null,
        .scratch_cap = 0,
    };
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.jof_parse(c.jof_memstore_pread, &s_store, total, &s_dctx.info));

    const ccfg = c.fw_tile_cache_cfg_t{
        .cell_mem = &s_cells,
        .cell_bytes = k_t_wt_band_bytes,
        .cell_count = k_t_wt_cells,
        .meta = &s_meta,
        .keys = &s_keys,
        .dims = &s_dims,
        .buckets = &s_buckets,
        .bucket_count = k_t_wt_buckets,
        .decode = c.longstrip_tile_decode,
        .decode_ctx = &s_dctx,
    };
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.fw_tile_cache_init(&s_cache, &ccfg));

    const wcfg = c.longstrip_cfg_t{
        .pread = c.jof_memstore_pread,
        .pread_ctx = &s_store,
        .atlas_size = total,
        .cache = &s_cache,
        .image_id = 1,
        .viewport_w = k_t_wt_view_w,
        .viewport_h = k_t_wt_view_h,
        .blit = tWtBlit,
        .blit_ctx = &s_blit,
    };
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.longstrip_open(wt, &wcfg));
}

// MC/DC: Decision A `if (viewport_w == 0 || viewport_h == 0)` (2 conditions).
test "open_validates_inputs" {
    var wt: c.longstrip_t = .{};
    try tWtOpen(&wt);
    try std.testing.expectEqual(@as(u16, k_t_wt_bands), wt.band_count);
    try std.testing.expectEqual(@as(u16, k_t_wt_band_h), wt.band_h);
    try std.testing.expectEqual(k_t_wt_height, wt.canvas_h);
    try std.testing.expectEqual(k_t_wt_max_scroll, wt.max_scroll);

    const total = s_store.len;
    var cfg = c.longstrip_cfg_t{
        .pread = c.jof_memstore_pread,
        .pread_ctx = &s_store,
        .atlas_size = total,
        .cache = &s_cache,
        .image_id = 1,
        .viewport_w = k_t_wt_view_w,
        .viewport_h = k_t_wt_view_h,
        .blit = tWtBlit,
        .blit_ctx = &s_blit,
    };

    cfg.viewport_w = 0;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_arg), c.longstrip_open(&wt, &cfg));
    cfg.viewport_w = k_t_wt_view_w;

    cfg.viewport_h = 0;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_arg), c.longstrip_open(&wt, &cfg));
    cfg.viewport_h = k_t_wt_view_h;

    var nn = cfg;
    nn.pread = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.longstrip_open(&wt, &nn));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.longstrip_open(null, &cfg));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.longstrip_open(&wt, null));
}

test "open_rejects_non_band_atlas" {
    var wt_open: c.longstrip_t = .{};
    try tWtOpen(&wt_open);

    const total = tWtBuildTwoColumnAtlas();
    s_store = .{ .buf = &s_atlas, .cap = k_t_atlas_cap, .len = total };
    const cfg = c.longstrip_cfg_t{
        .pread = c.jof_memstore_pread,
        .pread_ctx = &s_store,
        .atlas_size = total,
        .cache = &s_cache,
        .image_id = 2,
        .viewport_w = 64,
        .viewport_h = 64,
        .blit = tWtBlit,
        .blit_ctx = &s_blit,
    };
    var wt: c.longstrip_t = .{};
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_not_supported), c.longstrip_open(&wt, &cfg));
}

test "geometry_band_math" {
    var wt: c.longstrip_t = .{};
    try tWtOpen(&wt);

    var band: u16 = k_band_index_poison_wide;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.longstrip_band_at_y(&wt, 0, &band));
    try std.testing.expectEqual(@as(u16, 0), band);
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.longstrip_band_at_y(&wt, 63, &band));
    try std.testing.expectEqual(@as(u16, 0), band);
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.longstrip_band_at_y(&wt, 64, &band));
    try std.testing.expectEqual(@as(u16, 1), band);
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.longstrip_band_at_y(&wt, 799, &band));
    try std.testing.expectEqual(@as(u16, 12), band);
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_out_of_range), c.longstrip_band_at_y(&wt, 800, &band));

    try std.testing.expectEqual(@as(i32, 0), c.longstrip_clamp_scroll(&wt, -100));
    try std.testing.expectEqual(k_t_wt_max_scroll, c.longstrip_clamp_scroll(&wt, 100000));
    try std.testing.expectEqual(@as(i32, 300), c.longstrip_clamp_scroll(&wt, 300));

    var first: u16 = k_band_index_poison;
    var last: u16 = k_band_index_poison;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.longstrip_visible_bands(&wt, 0, &first, &last));
    try std.testing.expectEqual(@as(u16, 0), first);
    try std.testing.expectEqual(@as(u16, 3), last);

    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.longstrip_visible_bands(&wt, k_t_wt_max_scroll, &first, &last));
    try std.testing.expectEqual(@as(u16, 8), first);
    try std.testing.expectEqual(@as(u16, 12), last);
}

test "scroll_zero_skip_full_traversal" {
    var wt: c.longstrip_t = .{};
    try tWtOpen(&wt);
    s_canvas_covered = @splat(false);

    const step: i32 = 40;
    var done = false;
    var target: i32 = 0;
    while (!done) : (target += step) {
        const t: i32 = if (target >= k_t_wt_max_scroll) k_t_wt_max_scroll else target;
        if (t == k_t_wt_max_scroll) done = true;

        _ = c.longstrip_scroll_by(&wt, t - wt.scroll_y);
        try std.testing.expectEqual(t, wt.scroll_y);
        s_blit.scroll_y = wt.scroll_y;
        s_blit.px_checked = 0;

        var st: c.longstrip_render_stats_t = .{};
        try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.longstrip_render(&wt, &st));
        try std.testing.expectEqual(@as(u32, 0), st.skipped);
        const rem: u32 = k_t_wt_height - @as(u32, @intCast(wt.scroll_y));
        const expect_rows: u32 = @min(rem, @as(u32, k_t_wt_view_h));
        try std.testing.expectEqual(expect_rows, st.covered_rows);
        try std.testing.expect(st.bands_drawn >= 4);
        try std.testing.expect(s_blit.px_checked > 0);
    }

    for (s_canvas_covered) |covered| {
        try std.testing.expect(covered);
    }
}

// MC/DC: Decision `if (scroll_y == 0 || scroll_y == max_scroll)` -> zero velocity (2 conditions).
test "scroll_by_end_pin" {
    var wt: c.longstrip_t = .{};
    try tWtOpen(&wt);

    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.longstrip_fling(&wt, 7));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.longstrip_scroll_by(&wt, 300));
    try std.testing.expectEqual(@as(i32, 300), wt.scroll_y);
    try std.testing.expectEqual(@as(i32, 7), wt.velocity);

    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.longstrip_fling(&wt, 9));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.longstrip_scroll_by(&wt, 100000));
    try std.testing.expectEqual(k_t_wt_max_scroll, wt.scroll_y);
    try std.testing.expectEqual(@as(i32, 0), wt.velocity);

    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.longstrip_fling(&wt, -9));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.longstrip_scroll_by(&wt, -100000));
    try std.testing.expectEqual(@as(i32, 0), wt.scroll_y);
    try std.testing.expectEqual(@as(i32, 0), wt.velocity);
}

test "fling_converges_and_clamps" {
    var wt: c.longstrip_t = .{};
    try tWtOpen(&wt);

    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.longstrip_fling(&wt, 200));
    var ticks: i32 = 0;
    var moved_from_top = false;
    while (c.longstrip_tick(&wt)) {
        if (wt.scroll_y > 0) moved_from_top = true;
        ticks += 1;
        try std.testing.expect(ticks < 1000);
    }
    try std.testing.expect(moved_from_top);
    try std.testing.expectEqual(@as(i32, 0), wt.velocity);
    try std.testing.expect(wt.scroll_y > 0);

    _ = c.longstrip_scroll_by(&wt, k_scroll_beyond_ends);
    try std.testing.expectEqual(k_t_wt_max_scroll, wt.scroll_y);
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.longstrip_fling(&wt, -200));
    ticks = 0;
    while (c.longstrip_tick(&wt)) {
        ticks += 1;
        try std.testing.expect(ticks < 1000);
    }
    try std.testing.expectEqual(@as(i32, 0), wt.velocity);
    try std.testing.expect(wt.scroll_y < k_t_wt_max_scroll);

    try std.testing.expect(!c.longstrip_tick(&wt));
}

// MC/DC: Decision `if (depth == 0 || band_count <= visible_span)` -> skip (2 cond).
test "prefetch_bounded" {
    var wt: c.longstrip_t = .{};
    try tWtOpen(&wt);

    var hits0: u32 = 0;
    var miss0: u32 = 0;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.fw_tile_cache_stats(&s_cache, &hits0, &miss0, null));

    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.longstrip_prefetch(&wt, 0));
    var miss1: u32 = 0;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.fw_tile_cache_stats(&s_cache, null, &miss1, null));
    try std.testing.expectEqual(miss0, miss1);

    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.longstrip_fling(&wt, 5));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.longstrip_prefetch(&wt, 2));
    var miss2: u32 = 0;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.fw_tile_cache_stats(&s_cache, null, &miss2, null));
    try std.testing.expect(miss2 > miss1);

    s_blit.scroll_y = wt.scroll_y;
    s_blit.px_checked = 0;
    var st: c.longstrip_render_stats_t = .{};
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.longstrip_render(&wt, &st));
    try std.testing.expectEqual(@as(u32, 0), st.skipped);

    var small = wt;
    small.band_count = 1;
    small.scroll_y = 0;
    small.max_scroll = 0;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.longstrip_prefetch(&small, 2));
}

test "bounded_resident_memory" {
    var wt: c.longstrip_t = .{};
    try tWtOpen(&wt);

    var target: i32 = 0;
    while (target <= k_t_wt_max_scroll) : (target += 32) {
        _ = c.longstrip_scroll_by(&wt, target - wt.scroll_y);
        s_blit.scroll_y = wt.scroll_y;
        var st: c.longstrip_render_stats_t = .{};
        try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.longstrip_render(&wt, &st));
        try std.testing.expectEqual(@as(u32, 0), st.skipped);
    }
    var ev: u32 = 0;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.fw_tile_cache_stats(&s_cache, null, null, &ev));
    try std.testing.expect(ev >= (k_t_wt_bands - k_t_wt_cells));

    var miss_before: u32 = 0;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.fw_tile_cache_stats(&s_cache, null, &miss_before, null));
    _ = c.longstrip_scroll_by(&wt, -k_scroll_beyond_ends);
    s_blit.scroll_y = wt.scroll_y;
    var st: c.longstrip_render_stats_t = .{};
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.longstrip_render(&wt, &st));
    var miss_after: u32 = 0;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.fw_tile_cache_stats(&s_cache, null, &miss_after, null));
    try std.testing.expect(miss_after > miss_before);
}

// MC/DC: Decision `if ((viewport_w == 0U) || (viewport_h == 0U))` (2 conditions).
test "set_viewport_validates" {
    var wt: c.longstrip_t = .{};
    try tWtOpen(&wt);

    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.longstrip_set_viewport(&wt, k_t_wt_view_w, k_t_wt_view_h));
    try std.testing.expectEqual(k_t_wt_max_scroll, wt.max_scroll);

    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_arg), c.longstrip_set_viewport(&wt, 0, k_t_wt_view_h));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_arg), c.longstrip_set_viewport(&wt, k_t_wt_view_w, 0));

    try std.testing.expectEqual(k_t_wt_max_scroll, wt.max_scroll);
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.longstrip_set_viewport(null, 1, 1));
}

test "paginated_last_page_is_not_clamped" {
    var wt: c.longstrip_t = .{};
    try tWtOpen(&wt);

    const page_h: u32 = k_t_wt_view_h;
    const pages: u32 = (k_t_wt_height + page_h - 1) / page_h;
    try std.testing.expectEqual(@as(u32, 4), pages);
    for (0..pages) |p| {
        const top: u32 = @as(u32, @intCast(p)) * page_h;
        const remain: u32 = k_t_wt_height - top;
        const content: u32 = @min(remain, page_h);
        try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.longstrip_set_viewport(&wt, k_t_wt_view_w, @intCast(content)));
        try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.longstrip_scroll_by(&wt, @as(i32, @intCast(top)) - wt.scroll_y));
        try std.testing.expectEqual(@as(i32, @intCast(top)), wt.scroll_y);
        s_blit.scroll_y = wt.scroll_y;
        var st: c.longstrip_render_stats_t = .{};
        try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.longstrip_render(&wt, &st));
        try std.testing.expectEqual(content, st.covered_rows);
    }
    try std.testing.expectEqual(@as(i32, @intCast(k_t_wt_height - k_t_wt_last_band_h)), wt.scroll_y);
}
