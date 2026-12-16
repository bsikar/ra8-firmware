// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `apps/shared_libs/fw_zoom/tests/src/test_zoom_sources.c`.

const std = @import("std");
const fw_zoom = @import("fw_zoom");
const fw_book = @import("fw_book");
const fw_mem = @import("fw_mem");

const z = fw_zoom.abi;
const Err = fw_zoom.Err;

fn errFromInt(code: anytype) Err {
    return @fromBackingInt(@intCast(code));
}

const k_t_img_w: u32 = 100;
const k_t_img_h: u32 = 70;
const k_t_tile: u32 = 32;
const k_t_cols: u16 = 4;
const k_t_rows: u16 = 3;
const k_t_cells: u32 = 6;
const k_t_buckets: u32 = 8;
const k_t_image_id: u32 = 7;
const k_t_out_w: u32 = 64;
const k_t_out_h: u32 = 40;
const k_t_byte_mask: u32 = 0xFF;
const k_t_rect_x: u32 = 20;
const k_t_rect_y: u32 = 20;
const k_t_rect_w: u32 = 40;
const k_t_rect_h: u32 = 20;
const k_t_edge_x: u32 = 90;
const k_t_edge_y: u32 = 62;
const k_t_edge_w: u32 = 10;
const k_t_edge_h: u32 = 8;
const k_t_pf_view_w: u32 = 32;
const k_t_pf_view_h: u32 = 16;
const k_t_pf_rows: u32 = 2;
const k_t_poison_a: u8 = 0xAA;
const k_t_poison_b: u8 = 0x55;
const k_t_grid_over: u32 = 70000;

var s_out: [k_t_out_h * k_t_out_w]u8 = @splat(0);
var s_decodes: u32 = 0;
var s_bad_width: bool = false;
var s_bad_height: bool = false;

var s_cell_storage: [k_t_cells * k_t_tile * k_t_tile]u8 = @splat(0);
var s_metadata: [k_t_cells]fw_mem.keycache.Cell = std.mem.zeroes([k_t_cells]fw_mem.keycache.Cell);
var s_keys: [k_t_cells]fw_mem.tile_cache.Key = std.mem.zeroes([k_t_cells]fw_mem.tile_cache.Key);
var s_dimensions: [k_t_cells]fw_mem.tile_cache.Dims = std.mem.zeroes([k_t_cells]fw_mem.tile_cache.Dims);
var s_buckets: [k_t_buckets]i32 = @splat(0);

fn tImgSample(x: u32, y: u32) u8 {
    return @intCast(((y * k_t_img_w) + x) & k_t_byte_mask);
}

fn tTileDecode(
    ctx: ?*anyopaque,
    key: ?*const fw_mem.tile_cache.Key,
    cell: ?[*]u8,
    cell_bytes: u32,
    out_w: ?*u16,
    out_h: ?*u16,
) callconv(.c) u16 {
    _ = ctx;
    s_decodes += 1;
    const k = key.?;
    const org_x = @as(u32, k.tile_x) * k_t_tile;
    const org_y = @as(u32, k.tile_y) * k_t_tile;
    const tw = if (org_x + k_t_tile > k_t_img_w) k_t_img_w - org_x else k_t_tile;
    const th = if (org_y + k_t_tile > k_t_img_h) k_t_img_h - org_y else k_t_tile;
    if (cell_bytes < tw * th) {
        return fw_mem.Err.no_mem.code();
    }
    for (0..th) |r| {
        for (0..tw) |col| {
            cell.?[r * tw + col] = tImgSample(org_x + @as(u32, @intCast(col)), org_y + @as(u32, @intCast(r)));
        }
    }
    out_w.?.* = if (s_bad_width) 1 else @intCast(tw);
    out_h.?.* = if (s_bad_height) 1 else @intCast(th);
    return fw_mem.Err.ok.code();
}

fn tTilesOpen(cache: *fw_mem.Tiles, ts: *fw_zoom.TileSrc) !void {
    const cfg: fw_mem.tile_cache.Cfg = .{
        .cell_mem = &s_cell_storage,
        .cell_bytes = k_t_tile * k_t_tile,
        .cell_count = k_t_cells,
        .meta = &s_metadata,
        .keys = &s_keys,
        .dims = &s_dimensions,
        .buckets = &s_buckets,
        .bucket_count = k_t_buckets,
        .decode = tTileDecode,
        .decode_ctx = null,
    };
    s_decodes = 0;
    s_bad_width = false;
    s_bad_height = false;
    try std.testing.expectEqual(fw_mem.Err.ok, fw_mem.Tiles.init(cache, &cfg));
    try std.testing.expectEqual(
        Err.ok,
        z.zoom_tile_src_init(ts, @ptrCast(cache), k_t_image_id, k_t_img_w, k_t_img_h, @intCast(k_t_tile), @intCast(k_t_tile)),
    );
}

test "tile_rect_of_pixels" {
    var r = std.mem.zeroes(fw_mem.tile_cache.Rect);
    try std.testing.expectEqual(Err.null_ptr, errFromInt(fw_mem.abi.ra8_tile_rect_of_pixels(0, 0, 4, 4, 32, 32, 4, 3, null)));
    try std.testing.expectEqual(Err.ok, errFromInt(fw_mem.abi.ra8_tile_rect_of_pixels(30, 30, 40, 20, 32, 32, 4, 3, &r)));
    try std.testing.expectEqual(@as(u16, 0), r.tx0);
    try std.testing.expectEqual(@as(u16, 2), r.tx1);
    try std.testing.expectEqual(@as(u16, 0), r.ty0);
    try std.testing.expectEqual(@as(u16, 1), r.ty1);

    try std.testing.expectEqual(Err.ok, errFromInt(fw_mem.abi.ra8_tile_rect_of_pixels(33, 65, 1, 1, 32, 32, 4, 3, &r)));
    try std.testing.expectEqual(@as(u16, 1), r.tx0);
    try std.testing.expectEqual(@as(u16, 1), r.tx1);
    try std.testing.expectEqual(@as(u16, 2), r.ty0);
    try std.testing.expectEqual(@as(u16, 2), r.ty1);

    try std.testing.expectEqual(Err.ok, errFromInt(fw_mem.abi.ra8_tile_rect_of_pixels(0, 0, 4000, 4000, 32, 32, 4, 3, &r)));
    try std.testing.expectEqual(@as(u16, 3), r.tx1);
    try std.testing.expectEqual(@as(u16, 2), r.ty1);

    try std.testing.expectEqual(Err.invalid_arg, errFromInt(fw_mem.abi.ra8_tile_rect_of_pixels(0, 0, 0, 20, 32, 32, 4, 3, &r)));
    try std.testing.expectEqual(Err.invalid_arg, errFromInt(fw_mem.abi.ra8_tile_rect_of_pixels(0, 0, 40, 0, 32, 32, 4, 3, &r)));
    try std.testing.expectEqual(Err.invalid_arg, errFromInt(fw_mem.abi.ra8_tile_rect_of_pixels(0, 0, 40, 20, 0, 32, 4, 3, &r)));
    try std.testing.expectEqual(Err.invalid_arg, errFromInt(fw_mem.abi.ra8_tile_rect_of_pixels(0, 0, 40, 20, 32, 0, 4, 3, &r)));
    try std.testing.expectEqual(Err.invalid_arg, errFromInt(fw_mem.abi.ra8_tile_rect_of_pixels(0, 0, 40, 20, 32, 32, 0, 3, &r)));
    try std.testing.expectEqual(Err.invalid_arg, errFromInt(fw_mem.abi.ra8_tile_rect_of_pixels(0, 0, 40, 20, 32, 32, 4, 0, &r)));
}

test "tile_src_init_validates" {
    var cache = std.mem.zeroes(fw_mem.Tiles);
    var ts = std.mem.zeroes(fw_zoom.TileSrc);
    try tTilesOpen(&cache, &ts);
    try std.testing.expectEqual(k_t_cols, ts.tile_cols);
    try std.testing.expectEqual(k_t_rows, ts.tile_rows);

    try std.testing.expectEqual(Err.null_ptr, z.zoom_tile_src_init(null, @ptrCast(&cache), 1, 8, 8, 4, 4));
    try std.testing.expectEqual(Err.null_ptr, z.zoom_tile_src_init(&ts, null, 1, 8, 8, 4, 4));

    try std.testing.expectEqual(Err.invalid_arg, z.zoom_tile_src_init(&ts, @ptrCast(&cache), 1, 0, k_t_img_h, @intCast(k_t_tile), @intCast(k_t_tile)));
    try std.testing.expectEqual(Err.invalid_arg, z.zoom_tile_src_init(&ts, @ptrCast(&cache), 1, k_t_img_w, 0, @intCast(k_t_tile), @intCast(k_t_tile)));
    try std.testing.expectEqual(Err.invalid_arg, z.zoom_tile_src_init(&ts, @ptrCast(&cache), 1, k_t_img_w, k_t_img_h, 0, @intCast(k_t_tile)));
    try std.testing.expectEqual(Err.invalid_arg, z.zoom_tile_src_init(&ts, @ptrCast(&cache), 1, k_t_img_w, k_t_img_h, @intCast(k_t_tile), 0));

    try std.testing.expectEqual(Err.ok, z.zoom_tile_src_init(&ts, @ptrCast(&cache), 1, k_t_img_w, k_t_img_h, 1, 1));
    try std.testing.expectEqual(Err.invalid_size, z.zoom_tile_src_init(&ts, @ptrCast(&cache), 1, k_t_grid_over, k_t_img_h, 1, 1));
    try std.testing.expectEqual(Err.invalid_size, z.zoom_tile_src_init(&ts, @ptrCast(&cache), 1, k_t_img_w, k_t_grid_over, 1, 1));

    try tTilesOpen(&cache, &ts);
    var src = std.mem.zeroes(fw_zoom.Source);
    try std.testing.expectEqual(Err.null_ptr, z.zoom_tile_src_bind(null, &src));
    try std.testing.expectEqual(Err.null_ptr, z.zoom_tile_src_bind(&ts, null));
    var unbound = std.mem.zeroes(fw_zoom.TileSrc);
    try std.testing.expectEqual(Err.null_ptr, z.zoom_tile_src_bind(&unbound, &src));
    try std.testing.expectEqual(Err.ok, z.zoom_tile_src_bind(&ts, &src));
    try std.testing.expectEqual(k_t_img_w, src.width);
    try std.testing.expect(src.ctx == @as(?*anyopaque, @ptrCast(&ts)));
}

test "tile_read_assembles_and_bounds_residency" {
    var cache = std.mem.zeroes(fw_mem.Tiles);
    var ts = std.mem.zeroes(fw_zoom.TileSrc);
    try tTilesOpen(&cache, &ts);

    try std.testing.expectEqual(Err.null_ptr, z.zoom_tile_read(null, 0, 0, 4, 4, &s_out, k_t_out_w));
    try std.testing.expectEqual(Err.null_ptr, z.zoom_tile_read(&ts, 0, 0, 4, 4, null, k_t_out_w));
    var unbound = std.mem.zeroes(fw_zoom.TileSrc);
    try std.testing.expectEqual(Err.null_ptr, z.zoom_tile_read(&unbound, 0, 0, 4, 4, &s_out, k_t_out_w));

    try std.testing.expectEqual(Err.invalid_arg, z.zoom_tile_read(&ts, 0, 0, 0, 20, &s_out, k_t_out_w));
    try std.testing.expectEqual(Err.invalid_arg, z.zoom_tile_read(&ts, 0, 0, 40, 0, &s_out, k_t_out_w));
    try std.testing.expectEqual(Err.invalid_arg, z.zoom_tile_read(&ts, 0, 0, 40, 20, &s_out, 8));
    try std.testing.expectEqual(Err.out_of_range, z.zoom_tile_read(&ts, 90, 0, 40, 20, &s_out, k_t_out_w));
    try std.testing.expectEqual(Err.out_of_range, z.zoom_tile_read(&ts, 0, 60, 40, 20, &s_out, k_t_out_w));

    @memset(&s_out, k_t_poison_a);
    s_decodes = 0;
    try std.testing.expectEqual(
        Err.ok,
        z.zoom_tile_read(&ts, k_t_rect_x, k_t_rect_y, k_t_rect_w, k_t_rect_h, &s_out, k_t_out_w),
    );
    for (0..k_t_rect_h) |r| {
        for (0..k_t_rect_w) |col| {
            try std.testing.expectEqual(
                tImgSample(k_t_rect_x + @as(u32, @intCast(col)), k_t_rect_y + @as(u32, @intCast(r))),
                s_out[r * k_t_out_w + col],
            );
        }
    }
    try std.testing.expectEqual(@as(u32, 4), s_decodes);

    s_decodes = 0;
    try std.testing.expectEqual(
        Err.ok,
        z.zoom_tile_read(&ts, k_t_rect_x, k_t_rect_y, k_t_rect_w, k_t_rect_h, &s_out, k_t_out_w),
    );
    try std.testing.expectEqual(@as(u32, 0), s_decodes);

    @memset(&s_out, k_t_poison_b);
    try std.testing.expectEqual(
        Err.ok,
        z.zoom_tile_read(&ts, k_t_edge_x, k_t_edge_y, k_t_edge_w, k_t_edge_h, &s_out, k_t_out_w),
    );
    for (0..k_t_edge_h) |r| {
        for (0..k_t_edge_w) |col| {
            try std.testing.expectEqual(
                tImgSample(k_t_edge_x + @as(u32, @intCast(col)), k_t_edge_y + @as(u32, @intCast(r))),
                s_out[r * k_t_out_w + col],
            );
        }
    }

    var hits: u32 = 0;
    var misses: u32 = 0;
    var evictions: u32 = 0;
    try std.testing.expectEqual(Err.ok, z.zoom_tile_read(&ts, 0, 0, k_t_img_w, 8, &s_out, k_t_img_w));
    try std.testing.expectEqual(Err.ok, errFromInt(fw_mem.Tiles.stats(&cache, &hits, &misses, &evictions).code()));
    try std.testing.expect(misses <= @as(u32, k_t_cols) * @as(u32, k_t_rows));

    try tTilesOpen(&cache, &ts);
    s_bad_width = true;
    try std.testing.expectEqual(Err.invalid_size, z.zoom_tile_read(&ts, 0, 0, 8, 8, &s_out, k_t_out_w));
    s_bad_width = false;

    try tTilesOpen(&cache, &ts);
    s_bad_height = true;
    try std.testing.expectEqual(Err.invalid_size, z.zoom_tile_read(&ts, 0, 0, 8, 8, &s_out, k_t_out_w));
    s_bad_height = false;
}

test "tiles_prefetch_warms_lead_edge" {
    var cache = std.mem.zeroes(fw_mem.Tiles);
    var ts = std.mem.zeroes(fw_zoom.TileSrc);
    try tTilesOpen(&cache, &ts);
    var src = std.mem.zeroes(fw_zoom.Source);
    try std.testing.expectEqual(Err.ok, z.zoom_tile_src_bind(&ts, &src));

    var s_pf_row: [k_t_img_w]u8 = @splat(0);
    var s_pf_strip: [k_t_img_w * k_t_pf_rows]u8 = @splat(0);
    var s_pf_packed: [k_t_img_w]u8 = @splat(0);
    var v = std.mem.zeroes(fw_zoom.View);
    var cfg = std.mem.zeroes(fw_zoom.Cfg);
    cfg.src = src;
    cfg.scratch = .{
        .row = &s_pf_row,
        .row_cap = s_pf_row.len,
        .strip = &s_pf_strip,
        .strip_cap = s_pf_strip.len,
        .packed_buf = &s_pf_packed,
        .packed_cap = s_pf_packed.len,
    };
    cfg.dst = .{ .x = 0, .y = 0, .w = @intCast(k_t_pf_view_w), .h = @intCast(k_t_pf_view_h) };
    cfg.scale = 1;
    cfg.scale_max = 4;
    cfg.policy = .responsive;
    try std.testing.expectEqual(Err.ok, z.zoom_view_open(&v, &cfg));

    var warmed: u16 = 0;
    try std.testing.expectEqual(Err.null_ptr, z.zoom_tiles_prefetch(null, &v, .right, 4, &warmed));
    try std.testing.expectEqual(Err.null_ptr, z.zoom_tiles_prefetch(&ts, null, .right, 4, &warmed));
    var unbound = std.mem.zeroes(fw_zoom.TileSrc);
    try std.testing.expectEqual(Err.null_ptr, z.zoom_tiles_prefetch(&unbound, &v, .right, 4, &warmed));

    s_decodes = 0;
    try std.testing.expectEqual(Err.ok, z.zoom_tiles_prefetch(&ts, &v, .none, 4, &warmed));
    try std.testing.expectEqual(@as(u16, 0), warmed);
    try std.testing.expectEqual(Err.ok, z.zoom_tiles_prefetch(&ts, &v, .right, 4, &warmed));
    try std.testing.expect(warmed > 0);
    try std.testing.expect(warmed <= 4);
    try std.testing.expectEqual(@as(u32, warmed), s_decodes);
}

const k_b_g4_w: u16 = 5;
const k_b_g4_h: u16 = 3;
const k_b_g4_bytes: u32 = 8;
const k_b_g8_w: u16 = 12;
const k_b_g8_h: u16 = 4;
const k_b_g8_off: u32 = 8;
const k_b_g8_bytes: u32 = 48;
const k_b_pool_cap: u32 = 128;
const k_b_str_cap: u32 = 16;
const k_b_out_cap: u32 = 64;
const k_b_nib_sh: u3 = 4;
const k_b_nib_mask: u8 = 0x0F;
const k_b_nib_hi: u8 = 0xF0;
const k_b_g8_mul: u32 = 37;
const k_b_g8_bias: u32 = 5;
const k_b_svg_idx: u32 = 2;

const k_b_crc_init: u32 = 0xFFFFFFFF;
const k_b_crc_poly: u32 = 0xEDB88320;

const TBook = extern struct {
    hdr: fw_book.BookHeader,
    chapters: [1]fw_book.BookChapter,
    nodes: [1]fw_book.BookNode,
    images: [3]fw_book.BookImage,
    strings: [k_b_str_cap]u8,
    pool: [k_b_pool_cap]u8,
};

var s_book: TBook = std.mem.zeroes(TBook);

fn tBookCrc32(data: []const u8) u32 {
    var crc: u32 = k_b_crc_init;
    for (data) |byte| {
        crc ^= byte;
        for (0..8) |_| {
            const mask: u32 = if ((crc & 1) != 0) std.math.maxInt(u32) else 0;
            crc = (crc >> 1) ^ (k_b_crc_poly & mask);
        }
    }
    return crc ^ k_b_crc_init;
}

fn tBookNib(px: u32, py: u32) u8 {
    return @intCast(((py * k_b_g4_w) + px) & k_b_nib_mask);
}

fn tBookG8(px: u32, py: u32) u8 {
    return @truncate((((py * k_b_g8_w) + px) * k_b_g8_mul) + k_b_g8_bias);
}

fn tBookPackPool() void {
    for (0..k_b_g4_h) |py| {
        for (0..k_b_g4_w) |px| {
            const flat: u32 = @intCast(py * k_b_g4_w + px);
            const nib = tBookNib(@intCast(px), @intCast(py));
            const b = &s_book.pool[flat >> 1];
            if ((flat & 1) == 0) {
                b.* = (b.* & k_b_nib_mask) | (nib << k_b_nib_sh);
            } else {
                b.* = (b.* & k_b_nib_hi) | nib;
            }
        }
    }
    for (0..k_b_g8_h) |py| {
        for (0..k_b_g8_w) |px| {
            s_book.pool[k_b_g8_off + py * k_b_g8_w + px] = tBookG8(@intCast(px), @intCast(py));
        }
    }
}

fn tBookSetup() void {
    s_book = std.mem.zeroes(TBook);
    @memcpy(&s_book.hdr.magic, "RABOOK1\x00");
    s_book.hdr.format_version = fw_book.k_book_format_version;
    s_book.hdr.total_size = @sizeOf(TBook);
    s_book.hdr.chapter_count = 1;
    s_book.hdr.chapter_off = @offsetOf(TBook, "chapters");
    s_book.hdr.node_count = 1;
    s_book.hdr.node_off = @offsetOf(TBook, "nodes");
    s_book.hdr.attr_off = @offsetOf(TBook, "strings");
    s_book.hdr.stylesheet_off = @offsetOf(TBook, "strings");
    s_book.hdr.image_count = 3;
    s_book.hdr.image_off = @offsetOf(TBook, "images");
    s_book.hdr.string_off = @offsetOf(TBook, "strings");
    s_book.hdr.string_size = s_book.strings.len;
    s_book.hdr.image_pool_off = @offsetOf(TBook, "pool");
    s_book.hdr.image_pool_size = s_book.pool.len;
    s_book.hdr.cover_image_index = fw_book.k_book_nil;

    s_book.chapters[0].root_node = 0;
    s_book.nodes[0] = std.mem.zeroes(fw_book.BookNode);
    s_book.nodes[0].kind = fw_book.k_book_node_text;
    s_book.nodes[0].text_off = 0;
    s_book.nodes[0].first_child = fw_book.k_book_nil;
    s_book.nodes[0].next_sibling = fw_book.k_book_nil;

    s_book.images[0] = std.mem.zeroes(fw_book.BookImage);
    s_book.images[0].width = k_b_g4_w;
    s_book.images[0].height = k_b_g4_h;
    s_book.images[0].format = @intCast(fw_book.k_book_image_gray4);
    s_book.images[0].pixel_format = @intCast(fw_book.k_book_pixfmt_gray4);
    s_book.images[0].data_off = 0;
    s_book.images[0].data_size = k_b_g4_bytes;
    s_book.images[0].raw_size = k_b_g4_bytes;

    s_book.images[1] = std.mem.zeroes(fw_book.BookImage);
    s_book.images[1].width = k_b_g8_w;
    s_book.images[1].height = k_b_g8_h;
    s_book.images[1].format = @intCast(fw_book.k_book_image_gray4);
    s_book.images[1].pixel_format = @intCast(fw_book.k_book_pixfmt_gray8);
    s_book.images[1].data_off = k_b_g8_off;
    s_book.images[1].data_size = k_b_g8_bytes;
    s_book.images[1].raw_size = k_b_g8_bytes;

    s_book.images[2] = std.mem.zeroes(fw_book.BookImage);
    s_book.images[2].width = 4;
    s_book.images[2].height = 4;
    s_book.images[2].format = @intCast(fw_book.k_book_image_svg);
    s_book.images[2].data_off = k_b_g8_off + k_b_g8_bytes;
    s_book.images[2].data_size = 1;
    s_book.images[2].raw_size = 1;

    tBookPackPool();

    const bytes = std.mem.asBytes(&s_book);
    s_book.hdr.crc32_val = tBookCrc32(bytes[@sizeOf(fw_book.BookHeader)..]);
}

test "book_src_binds_both_depths" {
    tBookSetup();
    var src = std.mem.zeroes(fw_book.BookSrc);
    try std.testing.expectEqual(Err.ok, errFromInt(fw_book.book_src_resident(&src, &s_book, @sizeOf(TBook))));

    var bs = std.mem.zeroes(fw_zoom.BookSrc);
    var zsrc = std.mem.zeroes(fw_zoom.Source);

    try std.testing.expectEqual(Err.null_ptr, z.zoom_book_src_init(null, &src, 0));
    try std.testing.expectEqual(Err.null_ptr, z.zoom_book_src_init(&bs, null, 0));
    try std.testing.expectEqual(Err.not_supported, z.zoom_book_src_init(&bs, &src, k_b_svg_idx));

    try std.testing.expectEqual(Err.ok, z.zoom_book_src_init(&bs, &src, 0));
    try std.testing.expectEqual(Err.null_ptr, z.zoom_book_src_bind(null, &zsrc));
    try std.testing.expectEqual(Err.null_ptr, z.zoom_book_src_bind(&bs, null));
    var unbound = std.mem.zeroes(fw_zoom.BookSrc);
    try std.testing.expectEqual(Err.null_ptr, z.zoom_book_src_bind(&unbound, &zsrc));
    try std.testing.expectEqual(Err.ok, z.zoom_book_src_bind(&bs, &zsrc));
    try std.testing.expectEqual(@as(u32, k_b_g4_w), zsrc.width);

    var s_guard_buf: [k_b_out_cap]u8 = @splat(0);
    try std.testing.expectEqual(Err.null_ptr, z.zoom_book_read(null, 0, 0, 1, 1, &s_guard_buf, 1));
    try std.testing.expectEqual(Err.null_ptr, z.zoom_book_read(&bs, 0, 0, 1, 1, null, 1));
    try std.testing.expectEqual(Err.null_ptr, z.zoom_book_read(&unbound, 0, 0, 1, 1, &s_guard_buf, 1));

    var s_via_adapter: [k_b_out_cap]u8 = @splat(0);
    var s_via_library: [k_b_out_cap]u8 = @splat(0);
    try std.testing.expectEqual(Err.ok, zsrc.read.?(zsrc.ctx, 0, 0, k_b_g4_w, k_b_g4_h, &s_via_adapter, k_b_g4_w));
    try std.testing.expectEqual(
        Err.ok,
        errFromInt(fw_book.book_src_image_rect(&src, &bs.img, 0, 0, k_b_g4_w, k_b_g4_h, &s_via_library, k_b_g4_w)),
    );
    const len = @as(usize, k_b_g4_w) * @as(usize, k_b_g4_h);
    try std.testing.expectEqualSlices(u8, s_via_library[0..len], s_via_adapter[0..len]);
    for (0..k_b_g4_h) |py| {
        for (0..k_b_g4_w) |px| {
            const nib = tBookNib(@intCast(px), @intCast(py));
            try std.testing.expectEqual((nib << k_b_nib_sh) | nib, s_via_adapter[py * k_b_g4_w + px]);
        }
    }

    try std.testing.expectEqual(Err.ok, z.zoom_book_src_init(&bs, &src, 1));
    try std.testing.expectEqual(Err.ok, z.zoom_book_src_bind(&bs, &zsrc));
    try std.testing.expectEqual(@as(u32, k_b_g8_w), zsrc.width);
    try std.testing.expectEqual(Err.ok, zsrc.read.?(zsrc.ctx, 2, 1, 4, 2, &s_via_adapter, k_b_g8_w));
    for (0..2) |py| {
        for (0..4) |px| {
            try std.testing.expectEqual(tBookG8(2 + @as(u32, @intCast(px)), 1 + @as(u32, @intCast(py))), s_via_adapter[py * k_b_g8_w + px]);
        }
    }
    try std.testing.expectEqual(Err.out_of_range, zsrc.read.?(zsrc.ctx, 0, 0, k_b_g8_w + 1, 1, &s_via_adapter, k_b_out_cap));

    s_book.images[0].width = 0;
    try std.testing.expectEqual(Err.invalid_arg, z.zoom_book_src_init(&bs, &src, 0));
    s_book.images[0].width = k_b_g4_w;
    s_book.images[0].height = 0;
    try std.testing.expectEqual(Err.invalid_arg, z.zoom_book_src_init(&bs, &src, 0));
    s_book.images[0].height = k_b_g4_h;
}
