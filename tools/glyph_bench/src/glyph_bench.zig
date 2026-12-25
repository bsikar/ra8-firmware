//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig host driver for the glyph-cache budget sweep (`fw_glyph_atlas`).

const std = @import("std");
const fw_core = @import("fw_core");
const fw_mem = @import("fw_mem");
const ra8_posix = @import("ra8_posix");

const err_mod = fw_core.err;

extern fn ra8_log_init() callconv(.c) void;
extern fn ra8_log_set_byte_sink(
    sink: ?*const fn (?*anyopaque, u8) callconv(.c) void,
    ctx: ?*anyopaque,
) callconv(.c) void;
extern fn fw_glyph_atlas_init(
    handle: ?*fw_mem.Atlas,
    cfg: ?*const fw_mem.glyph_atlas.Cfg,
) callconv(.c) u16;
extern fn fw_glyph_atlas_get(
    handle: ?*fw_mem.Atlas,
    key: ?*const fw_mem.glyph_atlas.Key,
    out_glyph: ?*fw_mem.glyph_atlas.Glyph,
) callconv(.c) u16;
extern fn fw_glyph_atlas_put(handle: ?*fw_mem.Atlas, bitmap: ?[*]const u8) callconv(.c) u16;
extern fn fw_glyph_atlas_stats(
    handle: ?*const fw_mem.Atlas,
    out_hits: ?*u32,
    out_misses: ?*u32,
    out_evictions: ?*u32,
) callconv(.c) u16;
extern fn ra8_io_stream_putc(s: ?*ra8_posix.ra8_io_stream_t, ch: u8) callconv(.c) u16;
extern fn ra8_io_stream_puts(s: ?*ra8_posix.ra8_io_stream_t, str: ?[*:0]const u8) callconv(.c) u16;
extern fn ra8_io_stream_put_u32(s: ?*ra8_posix.ra8_io_stream_t, value: u32) callconv(.c) u16;
extern fn ra8_io_stream_put_u64(s: ?*ra8_posix.ra8_io_stream_t, value: u64) callconv(.c) u16;

const k_gb_pages: u32 = 200;
const k_gb_page_glyphs: u32 = 1800;
const k_gb_reread_pages: u32 = 3;
const k_gb_body_px: u32 = 24;
const k_gb_heading_px: u32 = 36;
const k_gb_heading_pct: u32 = 3;
const k_gb_cap_pct: u32 = 8;
const k_gb_punct_pct: u32 = 6;
const k_gb_digit_pct: u32 = 2;
const k_gb_pct_base: u32 = 100;
const k_gb_cell_bytes: u32 = 64;
const k_gb_buckets: u32 = 512;
const k_gb_prod_cell_kib: u32 = 36;
const k_gb_max_budget: u32 = 256;
const k_gb_decimal_scale: u32 = 100;
const k_gb_dec_radix: u32 = 10;
const k_gb_budget_width: u32 = 5;
const k_gb_ram_width: u32 = 12;
const k_gb_hit_width: u32 = 7;
const k_gb_raster_width: u32 = 14;
const k_gb_freq_total: u32 = 9999;
const k_gb_seed: u64 = 0xD1B54A32D192ED03;
const k_gb_access_total: u64 = @as(u64, k_gb_pages) * @as(u64, k_gb_reread_pages) * @as(u64, k_gb_page_glyphs);

const s_gb_budgets = [_]u32{ 16, 32, 48, 64, 96, 128, 192, 256 };
const s_gb_letter_freq = [26]u16{
    817, 150, 278, 425, 1270, 223, 202, 609, 697,
    15,  77,  403, 241, 675,  751, 193, 10,  599,
    633, 906, 276, 98,  236,  15,  197, 7,
};
const s_gb_punct = [_]u32{ ' ', '.', ',', ';', ':', '\'', '"', '-', '!', '?' };

const GbWorkspace = struct {
    cells: [k_gb_max_budget * k_gb_cell_bytes]u8 = @splat(0),
    keys: [k_gb_max_budget]fw_mem.glyph_atlas.Key = undefined,
    dims: [k_gb_max_budget]fw_mem.glyph_atlas.Dims = undefined,
    meta: [k_gb_max_budget]fw_mem.keycache.Cell = undefined,
    buckets: [k_gb_buckets]i32 = @splat(0),
};

var s_gb_workspace: GbWorkspace = .{};
var s_gb_host: ra8_posix.ra8_host_t = .{};

fn logByte(context: ?*anyopaque, byte: u8) callconv(.c) void {
    _ = ra8_io_stream_putc(@ptrCast(@alignCast(context)), byte);
}

fn outputInit() err_mod.ra8_err_t {
    var cfg: ra8_posix.ra8_host_cfg_t = .{ .bind_streams = true };
    const err = ra8_posix.abi.ra8_host_open(&s_gb_host, &cfg);
    if (err == err_mod.k_ra8_ok) {
        ra8_log_init();
        ra8_log_set_byte_sink(logByte, s_gb_host.diagnostic);
    }
    return err;
}

fn gbRng(s: *u64) u64 {
    var x = s.*;
    x ^= x << 13;
    x ^= x >> 7;
    x ^= x << 17;
    s.* = x;
    return x;
}

fn gbBelow(s: *u64, span: u32) u32 {
    return if (span == 0) 0 else @truncate(gbRng(s) % span);
}

fn gbPickLetter(s: *u64) u32 {
    var r = gbBelow(s, k_gb_freq_total);
    for (s_gb_letter_freq, 0..) |w, i| {
        if (r < w) return 'a' + @as(u32, @intCast(i));
        r -= w;
    }
    return 'a';
}

fn gbPickCodepoint(s: *u64) u32 {
    const roll = gbBelow(s, k_gb_pct_base);
    if (roll < k_gb_punct_pct) {
        return s_gb_punct[gbBelow(s, s_gb_punct.len)];
    }
    if (roll < k_gb_punct_pct + k_gb_digit_pct) {
        return '0' + gbBelow(s, 10);
    }
    var cp = gbPickLetter(s);
    if (gbBelow(s, k_gb_pct_base) < k_gb_cap_pct) {
        cp -= 32;
    }
    return cp;
}

fn gbRender(
    ctx: ?*anyopaque,
    key: ?*const fw_mem.glyph_atlas.Key,
    cell: ?[*]u8,
    cell_bytes: u32,
    out_w: ?*u16,
    out_h: ?*u16,
) callconv(.c) err_mod.ra8_err_t {
    _ = ctx;
    _ = key;
    if (cell_bytes > 0) {
        @memset(cell.?[0..cell_bytes], 0);
    }
    out_w.?.* = 1;
    out_h.?.* = 1;
    return err_mod.k_ra8_ok;
}

fn submitAccess(atlas: *fw_mem.Atlas, rng: *u64) err_mod.ra8_err_t {
    const heading = gbBelow(rng, k_gb_pct_base) < k_gb_heading_pct;
    var key = fw_mem.glyph_atlas.Key{
        .glyph_id = gbPickCodepoint(rng),
        .face_id = 0,
        .size_px = @intCast(if (heading) k_gb_heading_px else k_gb_body_px),
        .mode = 0,
        .reserved = 0,
    };
    var glyph: fw_mem.glyph_atlas.Glyph = std.mem.zeroes(fw_mem.glyph_atlas.Glyph);
    var err = fw_glyph_atlas_get(atlas, &key, &glyph);
    if (err == err_mod.k_ra8_ok) {
        err = fw_glyph_atlas_put(atlas, glyph.bitmap);
    }
    return err;
}

fn replayPageGlyphs(atlas: *fw_mem.Atlas, page_rng: *u64) err_mod.ra8_err_t {
    for (0..k_gb_page_glyphs) |_| {
        const err = submitAccess(atlas, page_rng);
        if (err != err_mod.k_ra8_ok) return err;
    }
    return err_mod.k_ra8_ok;
}

fn replayWorkload(atlas: *fw_mem.Atlas) err_mod.ra8_err_t {
    var session_rng: u64 = k_gb_seed;
    for (0..k_gb_pages) |_| {
        const page_start = session_rng;
        var next_page = page_start;
        for (0..k_gb_reread_pages) |repeat| {
            var page_rng = page_start;
            const err = replayPageGlyphs(atlas, &page_rng);
            if (err != err_mod.k_ra8_ok) return err;
            if (repeat == 0) next_page = page_rng;
        }
        session_rng = next_page;
    }
    return err_mod.k_ra8_ok;
}

fn runBudget(budget: u32, out_hits: *u32, out_rasters: *u32) err_mod.ra8_err_t {
    @memset(std.mem.asBytes(&s_gb_workspace), 0);
    const cfg = fw_mem.glyph_atlas.Cfg{
        .cell_mem = &s_gb_workspace.cells,
        .cell_bytes = k_gb_cell_bytes,
        .cell_count = budget,
        .meta = &s_gb_workspace.meta,
        .keys = &s_gb_workspace.keys,
        .dims = &s_gb_workspace.dims,
        .buckets = &s_gb_workspace.buckets,
        .bucket_count = k_gb_buckets,
        .render = gbRender,
        .render_ctx = null,
    };
    var atlas: fw_mem.Atlas = std.mem.zeroes(fw_mem.Atlas);
    var err = fw_glyph_atlas_init(&atlas, &cfg);
    if (err == err_mod.k_ra8_ok) err = replayWorkload(&atlas);
    if (err == err_mod.k_ra8_ok) err = fw_glyph_atlas_stats(&atlas, out_hits, out_rasters, null);
    return err;
}

fn putPaddedU64(stream: ?*ra8_posix.ra8_io_stream_t, value: u64, width: u32) err_mod.ra8_err_t {
    var digits: u32 = 1;
    var copy = value;
    while (copy >= k_gb_dec_radix) : (copy /= k_gb_dec_radix) {
        digits += 1;
    }
    var i: u32 = digits;
    while (i < width) : (i += 1) {
        const err = ra8_io_stream_putc(stream, ' ');
        if (err != err_mod.k_ra8_ok) return err;
    }
    return ra8_io_stream_put_u64(stream, value);
}

fn reportHeader() err_mod.ra8_err_t {
    var err = ra8_io_stream_puts(s_gb_host.output, "# Glyph-cache budget sweep\n\nWorkload: ");
    if (err == err_mod.k_ra8_ok) err = ra8_io_stream_put_u32(s_gb_host.output, k_gb_pages);
    if (err == err_mod.k_ra8_ok) err = ra8_io_stream_puts(s_gb_host.output, " pages x ");
    if (err == err_mod.k_ra8_ok) err = ra8_io_stream_put_u32(s_gb_host.output, k_gb_reread_pages);
    if (err == err_mod.k_ra8_ok) err = ra8_io_stream_puts(s_gb_host.output, " re-renders x ");
    if (err == err_mod.k_ra8_ok) err = ra8_io_stream_put_u32(s_gb_host.output, k_gb_page_glyphs);
    if (err == err_mod.k_ra8_ok) err = ra8_io_stream_puts(s_gb_host.output, " glyphs = ");
    if (err == err_mod.k_ra8_ok) err = ra8_io_stream_put_u64(s_gb_host.output, k_gb_access_total);
    if (err == err_mod.k_ra8_ok) {
        err = ra8_io_stream_puts(
            s_gb_host.output,
            " glyph gets\n(English letter frequencies + caps/punct/digits; body ",
        );
    }
    if (err == err_mod.k_ra8_ok) err = ra8_io_stream_put_u32(s_gb_host.output, k_gb_body_px);
    if (err == err_mod.k_ra8_ok) err = ra8_io_stream_puts(s_gb_host.output, "px, heading ");
    if (err == err_mod.k_ra8_ok) err = ra8_io_stream_put_u32(s_gb_host.output, k_gb_heading_px);
    if (err == err_mod.k_ra8_ok) {
        err = ra8_io_stream_puts(
            s_gb_host.output,
            "px)\n\n| cells | RAM @36KiB/cell | hit rate % | rasterisations |\n|------:|----------------:|-----------:|---------------:|\n",
        );
    }
    return err;
}

fn reportRow(budget: u32, hits: u32, rasters: u32) err_mod.ra8_err_t {
    const scaled = ((@as(u64, hits) * k_gb_pct_base * k_gb_decimal_scale) + (k_gb_access_total / 2)) / k_gb_access_total;
    const whole = scaled / k_gb_decimal_scale;
    const fraction: u32 = @truncate(scaled % k_gb_decimal_scale);
    var err = ra8_io_stream_puts(s_gb_host.output, "| ");
    if (err == err_mod.k_ra8_ok) err = putPaddedU64(s_gb_host.output, budget, k_gb_budget_width);
    if (err == err_mod.k_ra8_ok) err = ra8_io_stream_puts(s_gb_host.output, " | ");
    if (err == err_mod.k_ra8_ok) err = putPaddedU64(s_gb_host.output, @as(u64, budget) * k_gb_prod_cell_kib, k_gb_ram_width);
    if (err == err_mod.k_ra8_ok) err = ra8_io_stream_puts(s_gb_host.output, " KiB | ");
    if (err == err_mod.k_ra8_ok) err = putPaddedU64(s_gb_host.output, whole, k_gb_hit_width);
    if (err == err_mod.k_ra8_ok) err = ra8_io_stream_putc(s_gb_host.output, '.');
    if (err == err_mod.k_ra8_ok and fraction < k_gb_dec_radix) err = ra8_io_stream_putc(s_gb_host.output, '0');
    if (err == err_mod.k_ra8_ok) err = ra8_io_stream_put_u32(s_gb_host.output, fraction);
    if (err == err_mod.k_ra8_ok) err = ra8_io_stream_puts(s_gb_host.output, " | ");
    if (err == err_mod.k_ra8_ok) err = putPaddedU64(s_gb_host.output, rasters, k_gb_raster_width);
    if (err == err_mod.k_ra8_ok) err = ra8_io_stream_puts(s_gb_host.output, " |\n");
    return err;
}

fn runReport() err_mod.ra8_err_t {
    var err = reportHeader();
    for (s_gb_budgets) |budget| {
        if (err != err_mod.k_ra8_ok) break;
        var hits: u32 = 0;
        var rasters: u32 = 0;
        err = runBudget(budget, &hits, &rasters);
        if (err == err_mod.k_ra8_ok) err = reportRow(budget, hits, rasters);
    }
    if (err == err_mod.k_ra8_ok) {
        err = ra8_io_stream_puts(
            s_gb_host.output,
            "\nWithout a cache the renderer rasterises once per glyph get (",
        );
    }
    if (err == err_mod.k_ra8_ok) err = ra8_io_stream_put_u64(s_gb_host.output, k_gb_access_total);
    if (err == err_mod.k_ra8_ok) err = ra8_io_stream_puts(s_gb_host.output, ").\n");
    return err;
}

pub fn main() u8 {
    if (outputInit() != err_mod.k_ra8_ok) return 1;
    const err = runReport();
    var exit_status: u8 = 0;
    if (err != err_mod.k_ra8_ok) {
        _ = ra8_io_stream_puts(s_gb_host.diagnostic, "glyph_bench: workload or output failed\n");
        exit_status = 1;
    }
    _ = ra8_posix.abi.ra8_host_close(&s_gb_host);
    return exit_status;
}

test "glyph_bench PRNG and codepoint distribution stay bounded and deterministic" {
    const testing = std.testing;
    var s1: u64 = k_gb_seed;
    var s2: u64 = k_gb_seed;
    try testing.expectEqual(gbRng(&s1), gbRng(&s2));
    for (0..64) |_| {
        const b = gbBelow(&s1, 100);
        try testing.expect(b < 100);
        const letter = gbPickLetter(&s1);
        try testing.expect(letter >= 'a' and letter <= 'z');
        const cp = gbPickCodepoint(&s1);
        try testing.expect(cp >= 0x20 and cp <= 0x7E);
    }
}
