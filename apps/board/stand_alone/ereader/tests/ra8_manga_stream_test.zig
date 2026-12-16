// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `apps/board/stand_alone/ereader/tests/src/test_ra8_manga_stream.c`.

const std = @import("std");
const c = @import("ereader_test_abi.zig");
const harness = @import("manga_stream_harness.zig");

const k_mg_fwd_pages: u32 = 8;
const k_mg_fwd_bands: u32 = 16;
const k_mg_samples: u32 = 384;
const k_mg_sample_prime: u32 = 733;
const k_mg_backflip: u32 = 12;
const k_mg_cover_reread: u32 = 6;

var s_raw: [harness.k_mg_payload]u8 = @splat(0);

fn crosscheckRaw(st: *c.fw_vmem_stream_t, page: u32, band: u32) !void {
    const abs: u64 = (@as(u64, page) * @as(u64, harness.k_mg_atlas_size)) +
        @as(u64, c.k_jof_hdr_bytes) +
        (@as(u64, band) * @as(u64, harness.k_mg_payload));
    var got: u32 = 0;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.fw_vmem_stream_read_checked(st, abs, &s_raw, harness.k_mg_payload, &got),
    );
    try std.testing.expectEqual(harness.k_mg_payload, got);
    var i: u32 = 0;
    while (i < harness.k_mg_payload) : (i += harness.k_mg_pix_stride) {
        try std.testing.expectEqual(harness.payloadByte(page, band, i), s_raw[i]);
    }
}

fn skimForwardPages(
    st: *c.fw_vmem_stream_t,
    tc: *c.fw_tile_cache_t,
    hw: *harness.HighWater,
    info: *c.jof_info_t,
) !u32 {
    var touched: u32 = 0;
    var p: u32 = 1;
    while (p <= k_mg_fwd_pages) : (p += 1) {
        try harness.openPage(st, p, info);
        var band: u32 = 0;
        while (band < k_mg_fwd_bands) : (band += 1) {
            try harness.touchBand(tc, p, band, hw);
            touched += 1;
        }
    }
    return touched;
}

fn seekAcrossVolume(
    atlas_count: u32,
    st: *c.fw_vmem_stream_t,
    tc: *c.fw_tile_cache_t,
    hw: *harness.HighWater,
    info: *c.jof_info_t,
) !u32 {
    const total_bands: u32 = atlas_count * harness.k_mg_bands;
    var s: u32 = 0;
    while (s < k_mg_samples) : (s += 1) {
        const global: u32 = (s * k_mg_sample_prime) % total_bands;
        const page: u32 = global / harness.k_mg_bands;
        const band: u32 = global % harness.k_mg_bands;
        try harness.openPage(st, page, info);
        try harness.touchBand(tc, page, band, hw);
    }
    return k_mg_samples;
}

fn runMangaPattern(
    atlas_count: u32,
    st: *c.fw_vmem_stream_t,
    tc: *c.fw_tile_cache_t,
    hw: *harness.HighWater,
) !u32 {
    var info: c.jof_info_t = .{};

    // 1. Cover scroll: read every band of atlas 0 top-to-bottom (the flood).
    var band: u32 = 0;
    while (band < harness.k_mg_bands) : (band += 1) {
        try harness.touchBand(tc, 0, band, hw);
    }
    var distinct: u32 = harness.k_mg_bands;

    // 2. Forward multi-page scroll: open + skim the next few chapters.
    distinct += try skimForwardPages(st, tc, hw, &info);

    // 3. Cross-volume chapter jumps: random seeks across the WHOLE book.
    distinct += try seekAcrossVolume(atlas_count, st, tc, hw, &info);

    // 4. Far boundary: the last atlas's last band (deep-in-the-volume seek).
    const last_page: u32 = atlas_count - 1;
    try harness.openPage(st, last_page, &info);
    try harness.touchBand(tc, last_page, harness.k_mg_bands - 1, hw);
    distinct += 1;

    // 5. Scroll-up back-flip: re-read the top bands of the last forward page.
    band = 0;
    while (band < k_mg_backflip) : (band += 1) {
        try harness.touchBand(tc, k_mg_fwd_pages, band, hw);
    }

    // 6. Cover revisits: re-open + re-skim atlas 0 (its metadata stays hot).
    var r: u32 = 0;
    while (r < k_mg_cover_reread) : (r += 1) {
        try harness.openPage(st, 0, &info);
        try harness.touchBand(tc, 0, 0, hw);
    }
    return distinct;
}

fn gateSize(atlas_count: u32, target: u64) !void {
    var vs: c.ra8_vsource_t = .{};
    var objs: [1]c.ra8_vsource_obj_t = @splat(std.mem.zeroes(c.ra8_vsource_obj_t));
    var vm: c.fw_vmem_t = std.mem.zeroes(c.fw_vmem_t);
    var st: c.fw_vmem_stream_t = std.mem.zeroes(c.fw_vmem_stream_t);
    var tc: c.fw_tile_cache_t = std.mem.zeroes(c.fw_tile_cache_t);
    var dc: harness.DecodeCtx = .{};
    var info: c.jof_info_t = .{};
    const vol = try harness.setup(atlas_count, 0, &vs, &objs, &vm, &st, &tc, &dc, &info);

    // The modelled volume genuinely spans the cited manga scale.
    try std.testing.expect(vol >= target);

    // A boundary band is byte-identical through the raw page-cache bytes
    // (independent of the tile cache) before the flood.
    try crosscheckRaw(&st, atlas_count - 1, harness.k_mg_bands - 1);

    var hw: harness.HighWater = .{};
    const distinct = try runMangaPattern(atlas_count, &st, &tc, &hw);

    // (1) Bounded residency: both caches saturated at -- and never exceeded --
    //     their fixed budgets, whatever the volume size.
    try std.testing.expectEqual(harness.k_mg_frames, hw.pc_frames);
    try std.testing.expectEqual(harness.k_mg_cells, hw.tc_cells);
    try std.testing.expectEqual(harness.k_mg_frames, harness.pcValid());
    try std.testing.expectEqual(harness.k_mg_cells, harness.tcValid());

    // (2) 1-in-1-out on BOTH caches: every post-fill miss evicts exactly one.
    var pc_hits: u32 = 0;
    var pc_miss: u32 = 0;
    var pc_evic: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_vmem_stats(&vm, &pc_hits, &pc_miss, &pc_evic));
    try std.testing.expectEqual(pc_miss - harness.k_mg_frames, pc_evic);
    var tc_hits: u32 = 0;
    var tc_miss: u32 = 0;
    var tc_evic: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_tile_cache_stats(&tc, &tc_hits, &tc_miss, &tc_evic));
    try std.testing.expectEqual(tc_miss - harness.k_mg_cells, tc_evic);

    // (3) The working set genuinely dwarfs the decoded budget (>= 100x).
    try std.testing.expect(distinct > (harness.k_mg_cells * harness.k_mg_min_oversub));

    // The fixed resident budget is a tiny fraction of the modelled volume.
    const resident: u64 = (@as(u64, harness.k_mg_frames) * @as(u64, harness.k_mg_frame_bytes)) +
        (@as(u64, harness.k_mg_cells) * @as(u64, harness.k_mg_cell_bytes));
    try std.testing.expect(vol > (resident * @as(u64, harness.k_mg_min_oversub)));
}

test "manga stream: 612 MB + 2.75 GB through a fixed budget" {
    // 25 atlases * ~24 MiB ~= 630 MB >= 612 MB; 110 atlases ~= 2.77 GB >= 2.75 GB.
    const small_atlases: u32 = @intCast((harness.k_mg_target_small / harness.k_mg_atlas_size) + 1);
    const big_atlases: u32 = @intCast((harness.k_mg_target_big / harness.k_mg_atlas_size) + 1);
    try gateSize(small_atlases, harness.k_mg_target_small);
    try gateSize(big_atlases, harness.k_mg_target_big);
}
