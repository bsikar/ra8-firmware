// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `apps/board/stand_alone/ereader/tests/src/test_app_ereader_manga.c`.

const std = @import("std");
const c = @import("ereader_test_abi.zig");
const mg = @import("mg_reader");

const k_manga_line_cap: usize = 48;

const k_t_fb_w: u32 = 1024;
const k_t_fb_h: u32 = 600;
const k_t_tile_edge: u32 = 256;
const k_t_cap_edge: u32 = 2048;
const k_t_cell_bytes: u32 = 256 * 256;
const k_t_view_cols: u32 = ((k_t_fb_w + k_t_tile_edge - 1) / k_t_tile_edge) + 1;
const k_t_view_rows: u32 = (((k_t_fb_h - mg.k_mg_statusbar_h) + k_t_tile_edge - 1) / k_t_tile_edge) + 1;
const k_t_cells: u32 = (k_t_view_cols + 1) * (k_t_view_rows + 1);
const k_t_stress_cells: u32 = 4;
const k_t_buckets: u32 = 64;
const k_t_pan_cycles: u32 = 4;
const k_t_thrash_min_ratio: u32 = 4;
const k_t_scratch: usize = 96 * 1024;
const k_t_work: usize = 3203832;
const k_t_store: usize = 4 * 1024 * 1024;
const k_t_image_id: u32 = 1;
const k_t_pan_step: i32 = 256;

const k_t_lead_col: u16 = 5;

const k_t_gray8_bpp: u8 = 1;
const k_t_colour_bpp: u8 = 3;

const k_t_page_w: u16 = 1536;
const k_t_page_h: u16 = 2048;
const k_t_tiles_want: u32 = 48;
const k_t_golden_atlas_bytes: u32 = 44385;
const k_t_golden_crc: u32 = 0x5CBD900B;

const k_t_gray_c0r0: u8 = 60;
const k_t_gray_c5r7: u8 = 92;
const k_t_gray_edge: u8 = 0;

var s_fb: [@as(usize, k_t_fb_h) * @as(usize, k_t_fb_w)]u16 = @splat(0);
var s_cell_mem: [@as(usize, k_t_cells) * @as(usize, k_t_cell_bytes)]u8 = @splat(0);
var s_keys: [k_t_cells]c.ra8_tile_key_t = @splat(std.mem.zeroes(c.ra8_tile_key_t));
var s_dims: [k_t_cells]c.ra8_tile_dims_t = @splat(std.mem.zeroes(c.ra8_tile_dims_t));
var s_meta: [k_t_cells]c.fw_keycache_cell_t = @splat(std.mem.zeroes(c.fw_keycache_cell_t));
var s_buckets: [k_t_buckets]i32 = @splat(0);
var s_scratch: [k_t_scratch]u8 = @splat(0);
var s_work: [k_t_work]u8 = @splat(0);
var s_store_buf: [k_t_store]u8 = @splat(0);

var s_store: c.jof_memstore_t = .{};
var s_info: c.jof_info_t = .{};
var s_cache: c.fw_tile_cache_t = std.mem.zeroes(c.fw_tile_cache_t);
var s_tile_src: mg.mg_tile_src_t = .{};
var s_reader: mg.mg_reader_t = std.mem.zeroes(mg.mg_reader_t);

var s_probe_cell: [k_t_cell_bytes]u8 = @splat(0);
var s_stress_cell_mem: [@as(usize, k_t_stress_cells) * @as(usize, k_t_cell_bytes)]u8 = @splat(0);
var s_stress_keys: [k_t_stress_cells]c.ra8_tile_key_t = @splat(std.mem.zeroes(c.ra8_tile_key_t));
var s_stress_dims: [k_t_stress_cells]c.ra8_tile_dims_t = @splat(std.mem.zeroes(c.ra8_tile_dims_t));
var s_stress_meta: [k_t_stress_cells]c.fw_keycache_cell_t = @splat(std.mem.zeroes(c.fw_keycache_cell_t));
var s_stress_buckets: [k_t_buckets]i32 = @splat(0);

fn internalHostLogSink(_: ?*anyopaque, _: u8) callconv(.c) void {}

const PngCursor = struct {
    data: [*]const u8,
    len: u32,
    pos: u32,
};

fn pngPull(ctx: ?*anyopaque, buf_opt: ?[*]u8, cap: usize, got_opt: ?*usize) callconv(.c) c.ra8_err_t {
    const buf = buf_opt orelse return c.k_ra8_err_null_ptr;
    const got = got_opt orelse return c.k_ra8_err_null_ptr;
    const cur: *PngCursor = @ptrCast(@alignCast(ctx.?));
    const avail: u32 = cur.len - cur.pos;
    const take: usize = if (cap < avail) cap else avail;
    @memcpy(buf[0..take], cur.data[cur.pos..][0..take]);
    cur.pos += @intCast(take);
    got.* = take;
    return c.k_ra8_ok;
}

fn setupReader() !void {
    var cur: PngCursor = .{ .data = c.k_mg_png, .len = c.k_mg_png_len, .pos = 0 };
    s_store = .{ .buf = &s_store_buf, .cap = s_store_buf.len, .len = 0 };
    const pcfg: c.jof_produce_cfg_t = .{
        .pull = pngPull,
        .pull_ctx = &cur,
        .sink = c.jof_memstore_sink,
        .sink_ctx = &s_store,
        .tile_w = @intCast(k_t_tile_edge),
        .tile_h = @intCast(k_t_tile_edge),
        .codec = c.k_jof_codec_deflate,
        .max_width = @intCast(k_t_cap_edge),
        .max_height = @intCast(k_t_cap_edge),
        .work = &s_work,
        .work_cap = s_work.len,
        .webp_work = null,
    };
    try std.testing.expectEqual(c.k_ra8_ok, c.jof_produce(&pcfg, &s_info));
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.jof_parse(c.jof_memstore_pread, &s_store, s_store.len, &s_info),
    );
    s_tile_src = .{
        .info = @ptrCast(&s_info),
        .pread = c.jof_memstore_pread,
        .pread_ctx = &s_store,
        .scratch = &s_scratch,
        .scratch_cap = @intCast(s_scratch.len),
    };
    const ccfg: c.fw_tile_cache_cfg_t = .{
        .cell_mem = &s_cell_mem,
        .cell_bytes = k_t_cell_bytes,
        .cell_count = k_t_cells,
        .meta = &s_meta,
        .keys = &s_keys,
        .dims = &s_dims,
        .buckets = &s_buckets,
        .bucket_count = k_t_buckets,
        .decode = @ptrCast(&mg.mg_tile_decode),
        .decode_ctx = &s_tile_src,
    };
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_tile_cache_init(&s_cache, &ccfg));
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.fw_gfx_init(&s_fb, @intCast(k_t_fb_w), @intCast(k_t_fb_h), c.k_ra8_gfx_format_rgb565),
    );
    const rcfg: mg.mg_reader_cfg_t = .{
        .fb = &s_fb,
        .fb_w = @intCast(k_t_fb_w),
        .fb_h = @intCast(k_t_fb_h),
        .cache = &s_cache,
        .info = @ptrCast(&s_info),
        .image_id = k_t_image_id,
    };
    try std.testing.expectEqual(c.k_ra8_ok, mg.mg_reader_init(&s_reader, &rcfg));
}

fn tPutU16(st: *c.jof_memstore_t, v: u16) !void {
    const b = [2]u8{ @truncate(v & 0xFF), @truncate(v >> 8) };
    try std.testing.expectEqual(c.k_ra8_ok, c.jof_memstore_sink(st, &b, b.len));
}

fn tPutU32(st: *c.jof_memstore_t, v: u32) !void {
    const b = [4]u8{
        @truncate(v & 0xFF),
        @truncate((v >> 8) & 0xFF),
        @truncate((v >> 16) & 0xFF),
        @truncate((v >> 24) & 0xFF),
    };
    try std.testing.expectEqual(c.k_ra8_ok, c.jof_memstore_sink(st, &b, b.len));
}

fn tPutBytes(st: *c.jof_memstore_t, p: []const u8) !void {
    try std.testing.expectEqual(c.k_ra8_ok, c.jof_memstore_sink(st, p.ptr, p.len));
}

fn buildBpp3Atlas(st: *c.jof_memstore_t) !void {
    st.* = .{ .buf = &s_store_buf, .cap = s_store_buf.len, .len = 0 };
    const magic = [4]u8{ 'J', 'O', 'F', '1' };
    try tPutBytes(st, &magic);
    try tPutU16(st, 1); // width
    try tPutU16(st, 1); // height
    try tPutU16(st, 1); // tile_w
    try tPutU16(st, 1); // tile_h
    const bpp_codec = [2]u8{ k_t_colour_bpp, c.k_jof_codec_raw };
    try tPutBytes(st, &bpp_codec);
    try tPutU16(st, 0); // reserved
    try tPutU32(st, 1); // tile_count
    const hdr_pad: [12]u8 = @splat(0);
    try tPutBytes(st, &hdr_pad);

    const tile_off: u32 = @intCast(st.len); // == 32
    const px = [3]u8{ 0x10, 0x20, 0x30 };
    try tPutBytes(st, &px);
    const tile_len: u32 = @as(u32, @intCast(st.len)) - tile_off;

    const index_off: u32 = @intCast(st.len);
    try tPutU32(st, tile_off);
    try tPutU32(st, tile_len);

    try tPutU32(st, index_off);
    try tPutU32(st, 1); // footer tile_count
    try tPutU32(st, @as(u32, @intCast(st.len)) + 8); // total = current + remaining 8 footer bytes
    const fmagic = [4]u8{ 'J', 'O', 'F', 'E' };
    try tPutBytes(st, &fmagic);
}

const PanStore = struct {
    cell_mem: [*]u8,
    keys: [*]c.ra8_tile_key_t,
    dims: [*]c.ra8_tile_dims_t,
    meta: [*]c.fw_keycache_cell_t,
    buckets: [*]i32,
    bucket_count: u32,
    cell_count: u32,
};

const PanStats = struct {
    decodes: u32,
    evictions: u32,
};

fn runPanThrash(store: *const PanStore) !PanStats {
    var cache: c.fw_tile_cache_t = std.mem.zeroes(c.fw_tile_cache_t);
    const ccfg: c.fw_tile_cache_cfg_t = .{
        .cell_mem = store.cell_mem,
        .cell_bytes = k_t_cell_bytes,
        .cell_count = store.cell_count,
        .meta = store.meta,
        .keys = store.keys,
        .dims = store.dims,
        .buckets = store.buckets,
        .bucket_count = store.bucket_count,
        .decode = @ptrCast(&mg.mg_tile_decode),
        .decode_ctx = &s_tile_src,
    };
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_tile_cache_init(&cache, &ccfg));
    var reader: mg.mg_reader_t = std.mem.zeroes(mg.mg_reader_t);
    const rcfg: mg.mg_reader_cfg_t = .{
        .fb = &s_fb,
        .fb_w = @intCast(k_t_fb_w),
        .fb_h = @intCast(k_t_fb_h),
        .cache = &cache,
        .info = @ptrCast(&s_info),
        .image_id = k_t_image_id,
    };
    try std.testing.expectEqual(c.k_ra8_ok, mg.mg_reader_init(&reader, &rcfg));
    try std.testing.expectEqual(c.k_ra8_ok, mg.mg_reader_render(&reader)); // initial 1:1 frame
    var i: u32 = 0;
    while (i < k_t_pan_cycles) : (i += 1) {
        try std.testing.expect(mg.mg_reader_tap(&reader, 950, 300)); // pan right one tile
        try std.testing.expectEqual(c.k_ra8_ok, mg.mg_reader_render(&reader));
        try std.testing.expect(mg.mg_reader_tap(&reader, 50, 300)); // pan left one tile
        try std.testing.expectEqual(c.k_ra8_ok, mg.mg_reader_render(&reader));
    }
    var decodes: u32 = 0;
    var evicts: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_tile_cache_stats(&cache, null, &decodes, &evicts));
    return .{ .decodes = decodes, .evictions = evicts };
}

fn assertTileResident(tx: u16, ty: u16) !void {
    const key: c.ra8_tile_key_t = .{
        .image_id = k_t_image_id,
        .tile_x = tx,
        .tile_y = ty,
        .zoom = 0,
    };
    var t: c.ra8_tile_t = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_tile_cache_get(&s_cache, &key, &t));
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_tile_cache_put(&s_cache, t.pixels));
}

test "ereader_manga: work arena covers the advertised produce cap" {
    c.ra8_log_set_byte_sink(internalHostLogSink, null);
    defer c.ra8_log_set_byte_sink(null, null);

    const need = c.jof_work_bytes(
        @intCast(k_t_cap_edge),
        @intCast(k_t_cap_edge),
        @intCast(k_t_tile_edge),
        @intCast(k_t_tile_edge),
    );
    // Vector 1: the real configuration -- a usable requirement the arena covers.
    try std.testing.expect(need != 0);
    try std.testing.expect(s_work.len >= need);
    // Vector 2: nonsense geometry returns 0, which the boot guard rejects.
    try std.testing.expectEqual(
        @as(u32, 0),
        c.jof_work_bytes(@intCast(k_t_cap_edge), @intCast(k_t_cap_edge), 0, 0),
    );
    // Vector 3: the previously shipped 2 MiB arena does NOT cover this cap.
    try std.testing.expect(need > (2 * 1024 * 1024));
}

test "ereader_manga: produce + tile render == golden banner" {
    c.ra8_log_set_byte_sink(internalHostLogSink, null);
    defer c.ra8_log_set_byte_sink(null, null);

    try setupReader();
    try std.testing.expectEqual(k_t_page_w, s_info.width);
    try std.testing.expectEqual(k_t_page_h, s_info.height);
    try std.testing.expectEqual(k_t_tiles_want, s_info.tile_count);
    try std.testing.expectEqual(k_t_golden_atlas_bytes, s_info.total_size);

    try std.testing.expectEqual(c.k_ra8_ok, mg.mg_reader_render(&s_reader));
    const crc = mg.mg_fnv1a(&s_fb, @intCast(@sizeOf(@TypeOf(s_fb))));
    try std.testing.expectEqual(k_t_golden_crc, crc);
}

test "ereader_manga: decoded tile matches the baked page pattern" {
    c.ra8_log_set_byte_sink(internalHostLogSink, null);
    defer c.ra8_log_set_byte_sink(null, null);

    try setupReader();
    var tw: u16 = 0;
    var th: u16 = 0;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.jof_read_tile(
            c.jof_memstore_pread,
            &s_store,
            &s_info,
            0,
            0,
            &s_scratch,
            @intCast(s_scratch.len),
            &s_probe_cell,
            @intCast(s_probe_cell.len),
            &tw,
            &th,
        ),
    );
    try std.testing.expectEqual(@as(u16, @intCast(k_t_tile_edge)), tw);
    try std.testing.expectEqual(@as(u16, @intCast(k_t_tile_edge)), th);
    try std.testing.expectEqual(k_t_gray_edge, s_probe_cell[0]);
    try std.testing.expectEqual(k_t_gray_c0r0, s_probe_cell[(128 * @as(usize, tw)) + 10]);

    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.jof_read_tile(
            c.jof_memstore_pread,
            &s_store,
            &s_info,
            5,
            7,
            &s_scratch,
            @intCast(s_scratch.len),
            &s_probe_cell,
            @intCast(s_probe_cell.len),
            &tw,
            &th,
        ),
    );
    try std.testing.expectEqual(k_t_gray_c5r7, s_probe_cell[(128 * @as(usize, tw)) + 10]);
}

test "ereader_manga: mg_zone_hit tap-zone classification" {
    c.ra8_log_set_byte_sink(internalHostLogSink, null);
    defer c.ra8_log_set_byte_sink(null, null);

    try setupReader();
    try std.testing.expectEqual(mg.k_mg_zone_none, mg.mg_zone_hit(&s_reader, 500, 20)); // status bar
    try std.testing.expectEqual(mg.k_mg_zone_none, mg.mg_zone_hit(&s_reader, -1, 300)); // left of panel
    try std.testing.expectEqual(mg.k_mg_zone_none, mg.mg_zone_hit(&s_reader, 1024, 300)); // right of panel
    try std.testing.expectEqual(mg.k_mg_zone_none, mg.mg_zone_hit(&s_reader, 500, 600)); // below panel
    try std.testing.expectEqual(mg.k_mg_zone_pan_up, mg.mg_zone_hit(&s_reader, 500, 100));
    try std.testing.expectEqual(mg.k_mg_zone_pan_down, mg.mg_zone_hit(&s_reader, 500, 500));
    try std.testing.expectEqual(mg.k_mg_zone_pan_left, mg.mg_zone_hit(&s_reader, 50, 300));
    try std.testing.expectEqual(mg.k_mg_zone_pan_right, mg.mg_zone_hit(&s_reader, 950, 300));
    try std.testing.expectEqual(mg.k_mg_zone_zoom, mg.mg_zone_hit(&s_reader, 500, 300));
    try std.testing.expectEqual(mg.k_mg_zone_none, mg.mg_zone_hit(null, 500, 300)); // null guard
}

test "ereader_manga: mg_reader_tap pan / clamp / zoom" {
    c.ra8_log_set_byte_sink(internalHostLogSink, null);
    defer c.ra8_log_set_byte_sink(null, null);

    try setupReader();
    try std.testing.expectEqual(@as(i32, 0), s_reader.view_x);
    try std.testing.expect(mg.mg_reader_tap(&s_reader, 950, 300));
    try std.testing.expectEqual(k_t_pan_step, s_reader.view_x);
    try std.testing.expect(mg.mg_reader_tap(&s_reader, 950, 300));
    try std.testing.expectEqual(@as(i32, @intCast(k_t_page_w - k_t_fb_w)), s_reader.view_x);
    try std.testing.expect(!mg.mg_reader_tap(&s_reader, 950, 300));
    try std.testing.expect(mg.mg_reader_tap(&s_reader, 500, 300));
    try std.testing.expectEqual(@as(u8, mg.k_mg_zoom_fit), s_reader.zoom);
    try std.testing.expectEqual(@as(i32, 0), s_reader.view_x);
    try std.testing.expectEqual(c.k_ra8_ok, mg.mg_reader_render(&s_reader));
    try std.testing.expect(!mg.mg_reader_tap(&s_reader, 950, 300));
    try std.testing.expect(mg.mg_reader_tap(&s_reader, 500, 300)); // back to 1:1
    try std.testing.expect(mg.mg_reader_tap(&s_reader, 500, 500));
    try std.testing.expectEqual(k_t_pan_step, s_reader.view_y);
}

test "ereader_manga: mg_reader_status formatting" {
    c.ra8_log_set_byte_sink(internalHostLogSink, null);
    defer c.ra8_log_set_byte_sink(null, null);

    try setupReader();
    var line: [k_manga_line_cap]u8 = @splat(0);
    try std.testing.expectEqual(c.k_ra8_ok, mg.mg_reader_status(&s_reader, &line, @intCast(line.len)));
    try std.testing.expectEqualStrings("MANGA  1:1  x=0 y=0", std.mem.sliceTo(&line, 0));
    try std.testing.expect(mg.mg_reader_tap(&s_reader, 950, 300)); // pan right one step
    try std.testing.expectEqual(c.k_ra8_ok, mg.mg_reader_status(&s_reader, &line, @intCast(line.len)));
    try std.testing.expectEqualStrings("MANGA  1:1  x=256 y=0", std.mem.sliceTo(&line, 0));
    var tiny = [1]u8{'x'};
    try std.testing.expectEqual(c.k_ra8_ok, mg.mg_reader_status(&s_reader, &tiny, @intCast(tiny.len)));
    try std.testing.expectEqual(@as(u8, 0), tiny[0]);
}

test "ereader_manga: partial edge tiles are clipped" {
    c.ra8_log_set_byte_sink(internalHostLogSink, null);
    defer c.ra8_log_set_byte_sink(null, null);

    try setupReader();
    s_reader.view_x = 1;
    s_reader.view_y = 1;
    try std.testing.expectEqual(c.k_ra8_ok, mg.mg_reader_render(&s_reader));
    try std.testing.expectEqual(@as(i32, 1), s_reader.view_x);
    try std.testing.expectEqual(@as(i32, 1), s_reader.view_y);
}

test "ereader_manga: each geometry bound is enforced" {
    c.ra8_log_set_byte_sink(internalHostLogSink, null);
    defer c.ra8_log_set_byte_sink(null, null);

    try setupReader();
    var reader: mg.mg_reader_t = std.mem.zeroes(mg.mg_reader_t);
    var info: c.jof_info_t = s_info;
    var cfg: mg.mg_reader_cfg_t = .{
        .fb = &s_fb,
        .fb_w = @intCast(k_t_fb_w),
        .fb_h = @intCast(k_t_fb_h),
        .cache = &s_cache,
        .info = @ptrCast(&info),
        .image_id = k_t_image_id,
    };

    try std.testing.expectEqual(c.k_ra8_ok, mg.mg_reader_init(&reader, &cfg));
    cfg.fb_w = 0;
    try std.testing.expectEqual(c.k_ra8_err_invalid_size, mg.mg_reader_init(&reader, &cfg));
    cfg.fb_w = @intCast(k_t_fb_w);
    cfg.fb_h = @intCast(mg.k_mg_statusbar_h);
    try std.testing.expectEqual(c.k_ra8_err_invalid_size, mg.mg_reader_init(&reader, &cfg));
    cfg.fb_h = @intCast(k_t_fb_h);

    info.width = 0;
    try std.testing.expectEqual(c.k_ra8_err_invalid_size, mg.mg_reader_init(&reader, &cfg));
    info = s_info;
    info.height = 0;
    try std.testing.expectEqual(c.k_ra8_err_invalid_size, mg.mg_reader_init(&reader, &cfg));
    info = s_info;
    info.tile_w = 0;
    try std.testing.expectEqual(c.k_ra8_err_invalid_size, mg.mg_reader_init(&reader, &cfg));
    info = s_info;
    info.tile_h = 0;
    try std.testing.expectEqual(c.k_ra8_err_invalid_size, mg.mg_reader_init(&reader, &cfg));
    info = s_info;
    try std.testing.expectEqual(c.k_ra8_ok, mg.mg_reader_init(&reader, &cfg));
}

test "ereader_manga: reader rejects a non-gray8 (colour) JOF atlas" {
    c.ra8_log_set_byte_sink(internalHostLogSink, null);
    defer c.ra8_log_set_byte_sink(null, null);

    try setupReader();
    var store3: c.jof_memstore_t = .{};
    try buildBpp3Atlas(&store3);
    var info3: c.jof_info_t = .{};
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.jof_parse(c.jof_memstore_pread, &store3, store3.len, &info3),
    );
    try std.testing.expectEqual(k_t_colour_bpp, info3.bpp);
    var reader3: mg.mg_reader_t = std.mem.zeroes(mg.mg_reader_t);
    const rcfg3: mg.mg_reader_cfg_t = .{
        .fb = &s_fb,
        .fb_w = @intCast(k_t_fb_w),
        .fb_h = @intCast(k_t_fb_h),
        .cache = &s_cache,
        .info = @ptrCast(&info3),
        .image_id = k_t_image_id,
    };
    try std.testing.expectEqual(c.k_ra8_err_not_supported, mg.mg_reader_init(&reader3, &rcfg3));

    try setupReader();
    try std.testing.expectEqual(k_t_gray8_bpp, s_info.bpp);
    try std.testing.expectEqual(c.k_ra8_ok, mg.mg_reader_render(&s_reader));
}

test "ereader_manga: sized tile cache stops the pan thrash" {
    c.ra8_log_set_byte_sink(internalHostLogSink, null);
    defer c.ra8_log_set_byte_sink(null, null);

    try setupReader();

    const stress: PanStore = .{
        .cell_mem = &s_stress_cell_mem,
        .keys = &s_stress_keys,
        .dims = &s_stress_dims,
        .meta = &s_stress_meta,
        .buckets = &s_stress_buckets,
        .bucket_count = k_t_buckets,
        .cell_count = k_t_stress_cells,
    };
    const sized: PanStore = .{
        .cell_mem = &s_cell_mem,
        .keys = &s_keys,
        .dims = &s_dims,
        .meta = &s_meta,
        .buckets = &s_buckets,
        .bucket_count = k_t_buckets,
        .cell_count = k_t_cells,
    };

    const before = try runPanThrash(&stress);
    const after = try runPanThrash(&sized);

    try std.testing.expectEqual(@as(u32, 0), after.evictions);
    try std.testing.expect(before.evictions > 0);
    try std.testing.expect(before.decodes > after.decodes);
    try std.testing.expect(before.decodes >= (after.decodes * k_t_thrash_min_ratio));
}

test "ereader_manga: pan prefetch warms the next column, resident" {
    c.ra8_log_set_byte_sink(internalHostLogSink, null);
    defer c.ra8_log_set_byte_sink(null, null);

    try setupReader();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, mg.mg_reader_prefetch(null));
    try std.testing.expectEqual(c.k_ra8_ok, mg.mg_reader_render(&s_reader));
    try std.testing.expectEqual(c.k_ra8_ok, mg.mg_reader_prefetch(&s_reader));

    try std.testing.expect(mg.mg_reader_tap(&s_reader, 950, 300));
    try std.testing.expectEqual(k_t_pan_step, s_reader.view_x);
    try std.testing.expectEqual(c.k_ra8_ok, mg.mg_reader_render(&s_reader));

    try std.testing.expectEqual(c.k_ra8_ok, mg.mg_reader_prefetch(&s_reader));

    var miss_before: u32 = 0;
    var evic_before: u32 = 0;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.fw_tile_cache_stats(&s_cache, null, &miss_before, &evic_before),
    );
    try assertTileResident(k_t_lead_col, 0);
    try assertTileResident(k_t_lead_col, 2);
    try assertTileResident(1, 0);
    var miss_after: u32 = 0;
    var evic_after: u32 = 0;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.fw_tile_cache_stats(&s_cache, null, &miss_after, &evic_after),
    );
    try std.testing.expectEqual(miss_before, miss_after);
    try std.testing.expectEqual(evic_before, evic_after);

    try std.testing.expect(mg.mg_reader_tap(&s_reader, 500, 500)); // pan down
    try std.testing.expectEqual(c.k_ra8_ok, mg.mg_reader_render(&s_reader));
    try std.testing.expectEqual(c.k_ra8_ok, mg.mg_reader_prefetch(&s_reader));
    try std.testing.expect(mg.mg_reader_tap(&s_reader, 500, 100)); // pan up
    try std.testing.expectEqual(c.k_ra8_ok, mg.mg_reader_render(&s_reader));
    try std.testing.expectEqual(c.k_ra8_ok, mg.mg_reader_prefetch(&s_reader));
}
