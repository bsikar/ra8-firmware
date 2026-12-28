//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig host driver for the glyph-cache budget sweep (`fw_glyph_atlas`).

const std = @import("std");
const fw_core = @import("fw_core");
const fw_mem = @import("fw_mem");

const pages: u32 = 200;
const page_glyphs: u32 = 1800;
const reread_pages: u32 = 3;
const body_px: u32 = 24;
const heading_px: u32 = 36;
const heading_pct: u32 = 3;
const cap_pct: u32 = 8;
const punct_pct: u32 = 6;
const digit_pct: u32 = 2;
const pct_base: u32 = 100;
const cell_bytes: u32 = 64;
const buckets: u32 = 512;
const prod_cell_kib: u32 = 36;
const max_budget: u32 = 256;
const decimal_scale: u32 = 100;
const freq_total: u32 = 9999;
const seed: u64 = 0xD1B54A32D192ED03;
const access_total: u64 = @as(u64, pages) * @as(u64, reread_pages) * @as(u64, page_glyphs);

const budgets = [_]u32{ 16, 32, 48, 64, 96, 128, 192, 256 };
const letter_freq = [26]u16{
    817, 150, 278, 425, 1270, 223, 202, 609, 697,
    15,  77,  403, 241, 675,  751, 193, 10,  599,
    633, 906, 276, 98,  236,  15,  197, 7,
};
const punct = [_]u32{ ' ', '.', ',', ';', ':', '\'', '"', '-', '!', '?' };

const empty_key: fw_mem.glyph_atlas.Key = .{
    .glyph_id = 0,
    .face_id = 0,
    .size_px = 0,
    .mode = 0,
    .reserved = 0,
};

const empty_dims: fw_mem.glyph_atlas.Dims = .{
    .w = 0,
    .h = 0,
};

const empty_atlas: fw_mem.Atlas = .{
    .kc = .{
        .cfg = .{
            .cell_mem = null,
            .cell_bytes = 0,
            .cell_count = 0,
            .key_mem = null,
            .key_bytes = 0,
            .user_mem = null,
            .user_bytes = 0,
            .meta = null,
            .buckets = null,
            .bucket_count = 0,
            .render = null,
            .render_ctx = null,
            .evict = .lru,
            .protected_pct = 0,
            .hash = null,
            .hash_ctx = null,
        },
        .sets = .{},
        .hits = 0,
        .misses = 0,
        .evictions = 0,
    },
    .render = null,
    .render_ctx = null,
};

const Workspace = struct {
    cells: [max_budget * cell_bytes]u8 = @splat(0),
    keys: [max_budget]fw_mem.glyph_atlas.Key = @splat(empty_key),
    dims: [max_budget]fw_mem.glyph_atlas.Dims = @splat(empty_dims),
    meta: [max_budget]fw_mem.keycache.Cell = @splat(.{}),
    buckets: [buckets]i32 = @splat(0),
};

var workspace: Workspace = .{};

const BudgetStats = struct {
    hits: u32,
    rasters: u32,
};

fn rngNext(state: *u64) u64 {
    var x = state.*;
    x ^= x << 13;
    x ^= x >> 7;
    x ^= x << 17;
    state.* = x;
    return x;
}

fn rngBelow(state: *u64, span: u32) u32 {
    return if (span == 0) 0 else @truncate(rngNext(state) % span);
}

fn pickLetter(state: *u64) u32 {
    var r = rngBelow(state, freq_total);
    for (letter_freq, 0..) |w, i| {
        if (r < w) return 'a' + @as(u32, @intCast(i));
        r -= w;
    }
    return 'a';
}

fn pickCodepoint(state: *u64) u32 {
    const roll = rngBelow(state, pct_base);
    if (roll < punct_pct) {
        return punct[rngBelow(state, punct.len)];
    }
    if (roll < punct_pct + digit_pct) {
        return '0' + rngBelow(state, 10);
    }
    var cp = pickLetter(state);
    if (rngBelow(state, pct_base) < cap_pct) {
        cp -= 32;
    }
    return cp;
}

// Required C-ABI callback signature for fw_mem.glyph_atlas.RenderFn (outside tools/* scope).
fn renderGlyph(
    ctx: ?*anyopaque,
    key: ?*const fw_mem.glyph_atlas.Key,
    cell: ?[*]u8,
    bytes: u32,
    out_w: ?*u16,
    out_h: ?*u16,
) callconv(.c) u16 {
    _ = ctx;
    _ = key;
    if (bytes > 0) {
        @memset(cell.?[0..bytes], 0);
    }
    out_w.?.* = 1;
    out_h.?.* = 1;
    return fw_mem.Err.ok.code();
}

fn submitAccess(atlas: *fw_mem.Atlas, rng: *u64) fw_mem.Err {
    const heading = rngBelow(rng, pct_base) < heading_pct;
    const key: fw_mem.glyph_atlas.Key = .{
        .glyph_id = pickCodepoint(rng),
        .face_id = 0,
        .size_px = @intCast(if (heading) heading_px else body_px),
        .mode = 0,
        .reserved = 0,
    };
    return switch (atlas.get(&key)) {
        .glyph => |glyph| atlas.put(glyph.bitmap.?),
        .failed => |err| err,
    };
}

fn replayPageGlyphs(atlas: *fw_mem.Atlas, page_rng: *u64) fw_mem.Err {
    for (0..page_glyphs) |_| {
        const err = submitAccess(atlas, page_rng);
        if (err != .ok) return err;
    }
    return .ok;
}

fn replayWorkload(atlas: *fw_mem.Atlas) fw_mem.Err {
    var session_rng: u64 = seed;
    for (0..pages) |_| {
        const page_start = session_rng;
        var next_page = page_start;
        for (0..reread_pages) |repeat| {
            var page_rng = page_start;
            const err = replayPageGlyphs(atlas, &page_rng);
            if (err != .ok) return err;
            if (repeat == 0) next_page = page_rng;
        }
        session_rng = next_page;
    }
    return .ok;
}

fn runBudget(budget: u32) !BudgetStats {
    workspace = .{};
    const cfg: fw_mem.glyph_atlas.Cfg = .{
        .cell_mem = &workspace.cells,
        .cell_bytes = cell_bytes,
        .cell_count = budget,
        .meta = &workspace.meta,
        .keys = &workspace.keys,
        .dims = &workspace.dims,
        .buckets = &workspace.buckets,
        .bucket_count = buckets,
        .render = renderGlyph,
        .render_ctx = null,
    };
    var atlas = empty_atlas;
    if (atlas.init(&cfg) != .ok) return error.AtlasFailed;
    if (replayWorkload(&atlas) != .ok) return error.AtlasFailed;
    var hits: u32 = 0;
    var rasters: u32 = 0;
    if (atlas.stats(&hits, &rasters, null) != .ok) return error.AtlasFailed;
    return .{ .hits = hits, .rasters = rasters };
}

fn writeReport(writer: anytype) !void {
    try writer.print(
        "# Glyph-cache budget sweep\n\nWorkload: {d} pages x {d} re-renders x {d} glyphs = {d} glyph gets\n(English letter frequencies + caps/punct/digits; body {d}px, heading {d}px)\n\n| cells | RAM @36KiB/cell | hit rate % | rasterisations |\n|------:|----------------:|-----------:|---------------:|\n",
        .{ pages, reread_pages, page_glyphs, access_total, body_px, heading_px },
    );
    for (budgets) |budget| {
        const stats = try runBudget(budget);
        const scaled = ((@as(u64, stats.hits) * pct_base * decimal_scale) + (access_total / 2)) / access_total;
        const whole = scaled / decimal_scale;
        const fraction: u32 = @truncate(scaled % decimal_scale);
        try writer.print(
            "| {d: >5} | {d: >12} KiB | {d: >7}.{d:0>2} | {d: >14} |\n",
            .{ budget, @as(u64, budget) * prod_cell_kib, whole, fraction, stats.rasters },
        );
    }
    try writer.print(
        "\nWithout a cache the renderer rasterises once per glyph get ({d}).\n",
        .{access_total},
    );
}

pub fn main(init: std.process.Init) u8 {
    fw_core.log.init();
    var stdout_buf: [4096]u8 = undefined;
    var stdout = std.Io.File.stdout().writer(init.io, &stdout_buf);
    writeReport(&stdout.interface) catch {
        std.Io.File.stderr().writeStreamingAll(init.io, "glyph_bench: workload or output failed\n") catch {};
        return 1;
    };
    stdout.interface.flush() catch {
        std.Io.File.stderr().writeStreamingAll(init.io, "glyph_bench: workload or output failed\n") catch {};
        return 1;
    };
    return 0;
}

test "glyph_bench PRNG and codepoint distribution stay bounded and deterministic" {
    const testing = std.testing;
    var s1: u64 = seed;
    var s2: u64 = seed;
    try testing.expectEqual(rngNext(&s1), rngNext(&s2));
    for (0..64) |_| {
        const b = rngBelow(&s1, 100);
        try testing.expect(b < 100);
        const letter = pickLetter(&s1);
        try testing.expect(letter >= 'a' and letter <= 'z');
        const cp = pickCodepoint(&s1);
        try testing.expect(cp >= 0x20 and cp <= 0x7E);
    }
}
