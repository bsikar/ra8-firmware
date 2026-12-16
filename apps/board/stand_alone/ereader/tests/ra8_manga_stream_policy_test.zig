// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `apps/board/stand_alone/ereader/tests/src/test_ra8_manga_stream_policy.c`.

const std = @import("std");
const c = @import("ereader_test_abi.zig");
const harness = @import("manga_stream_harness.zig");

const k_mg_scan_atlases: u32 = 220;
const k_mg_scan_warm: u32 = 8;
const k_mg_scan_flood: u32 = 192;
const k_mg_scan_band: u32 = 5;

const k_mg_tune_atlases: u32 = 40;
const k_mg_tune_ws: u32 = 6;
const k_mg_tune_rounds: u32 = 4;
const k_mg_tune_bands: u32 = 3;
const k_mg_tune_pct_good: u8 = 60;
const k_mg_tune_pct_tiny: u8 = 2;

fn reparseWarmDelta(vm: *const c.fw_vmem_t, st: *c.fw_vmem_stream_t, info: *c.jof_info_t) !u32 {
    var before: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_vmem_stats(vm, null, &before, null));
    var p: u32 = 0;
    while (p < k_mg_scan_warm) : (p += 1) {
        try harness.openPage(st, p, info);
    }
    var after: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_vmem_stats(vm, null, &after, null));
    return after - before;
}

test "manga stream: bookmarked chapter metadata survives a cross-chapter flood" {
    var vs: c.ra8_vsource_t = .{};
    var objs: [1]c.ra8_vsource_obj_t = @splat(std.mem.zeroes(c.ra8_vsource_obj_t));
    var vm: c.fw_vmem_t = std.mem.zeroes(c.fw_vmem_t);
    var st: c.fw_vmem_stream_t = std.mem.zeroes(c.fw_vmem_stream_t);
    var tc: c.fw_tile_cache_t = std.mem.zeroes(c.fw_tile_cache_t);
    var dc: harness.DecodeCtx = .{};
    var info: c.jof_info_t = .{};
    _ = try harness.setup(k_mg_scan_atlases, 0, &vs, &objs, &vm, &st, &tc, &dc, &info);
    var hw: harness.HighWater = .{};

    // Warm the bookmarked chapters' header + footer into the protected segment
    // (2nd parse of each re-references those frames -> SLRU promote).
    var pass: u32 = 0;
    while (pass < 2) : (pass += 1) {
        var p: u32 = 0;
        while (p < k_mg_scan_warm) : (p += 1) {
            try harness.openPage(&st, p, &info);
        }
    }
    // The warmed metadata is resident now: an immediate re-parse pages in nothing.
    try std.testing.expectEqual(@as(u32, 0), try reparseWarmDelta(&vm, &st, &info));

    // One-shot cross-chapter flood: one band from each of many DISTINCT other
    // chapters. Every read touches frames unique to its atlas exactly once, so the
    // flood stays probationary and promotes nothing.
    var f: u32 = 0;
    while (f < k_mg_scan_flood) : (f += 1) {
        const page: u32 = k_mg_scan_warm + f;
        try harness.touchBand(&tc, page, k_mg_scan_band, &hw);
    }

    // Scan resistance: the protected bookmark metadata SURVIVED the flood, so the
    // post-flood re-parse still pages nothing new in -- a plain LRU would have
    // thrashed it out after ~64 frames.
    try std.testing.expectEqual(@as(u32, 0), try reparseWarmDelta(&vm, &st, &info));

    // Residency stayed bounded across the whole flood.
    try std.testing.expectEqual(harness.k_mg_frames, harness.pcValid());
}

fn tuneMisses(protected_pct: u8) !u32 {
    var vs: c.ra8_vsource_t = .{};
    var objs: [1]c.ra8_vsource_obj_t = @splat(std.mem.zeroes(c.ra8_vsource_obj_t));
    var vm: c.fw_vmem_t = std.mem.zeroes(c.fw_vmem_t);
    var st: c.fw_vmem_stream_t = std.mem.zeroes(c.fw_vmem_stream_t);
    var tc: c.fw_tile_cache_t = std.mem.zeroes(c.fw_tile_cache_t);
    var dc: harness.DecodeCtx = .{};
    var info: c.jof_info_t = .{};
    _ = try harness.setup(k_mg_tune_atlases, protected_pct, &vs, &objs, &vm, &st, &tc, &dc, &info);
    var hw: harness.HighWater = .{};

    var round: u32 = 0;
    while (round < k_mg_tune_rounds) : (round += 1) {
        var a: u32 = 0;
        while (a < k_mg_tune_ws) : (a += 1) {
            try harness.openPage(&st, a, &info);
            var band: u32 = 0;
            while (band < k_mg_tune_bands) : (band += 1) {
                try harness.touchBand(&tc, a, band, &hw);
            }
        }
    }
    // Residency stays bounded regardless of the split.
    try std.testing.expectEqual(harness.k_mg_frames, harness.pcValid());
    var miss: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_vmem_stats(&vm, null, &miss, null));
    return miss;
}

test "manga stream: page-cache split tuning has teeth" {
    const miss_good = try tuneMisses(k_mg_tune_pct_good);
    const miss_tiny = try tuneMisses(k_mg_tune_pct_tiny);
    // A protected segment sized for the metadata working set holds it across
    // rounds; a 2% split thrashes it, re-paging metadata every round.
    try std.testing.expect(miss_tiny > miss_good);
}
