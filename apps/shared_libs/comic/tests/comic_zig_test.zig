//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Native Zig unit tests for `apps/shared_libs/comic` (`comic`, `comic_cbr`,
//! `comic_cbt`, `comic_cbz`, `comic_wrapped`, `comic_tiles`, `ra8_rar`,
//! `ra8_rar5`, `ra8_rar5_tables`).

const std = @import("std");
const t = @import("comic_types");

export fn ra8_log_emit_error(_: [*:0]const u8, _: [*:0]const u8) callconv(.c) void {}

export fn ra8_decomp_limits_default() callconv(.c) t.Ra8DecompLimits {
    return .{
        .max_output_bytes = 64 * 1024 * 1024,
        .max_ratio = 1024,
        .ratio_grace_bytes = 64 * 1024,
        .max_entries = 4096,
        .max_iterations = 1048576,
        .max_depth = 2,
    };
}

export fn ra8_decomp_budget_init(_: ?*anyopaque, _: ?*const anyopaque) callconv(.c) c_int {
    return 0;
}

export fn ra8_decomp_budget_charge_entry(_: ?*t.Ra8DecompBudget) callconv(.c) t.ra8_err_t {
    return t.k_ra8_ok;
}

export fn ra8_decomp_budget_charge_iter(_: ?*anyopaque) callconv(.c) c_int {
    return 0;
}

export fn ra8_decomp_check_declared(_: ?*const t.Ra8DecompLimits, _: u64, _: u64) callconv(.c) t.ra8_err_t {
    return t.k_ra8_ok;
}

export fn ra8_decomp_zip_entry_preflight(_: ?t.Ra8DecompReadFn, _: ?*anyopaque, _: u64) callconv(.c) t.ra8_err_t {
    return t.k_ra8_ok;
}

export fn unarch_gzip_magic(_: ?[*]const u8, _: usize) callconv(.c) bool {
    return false;
}

export fn unarch_gzip_unwrap(
    _: ?t.UnarchReadFn,
    _: ?*anyopaque,
    _: u64,
    _: ?[*]u8,
    _: usize,
    _: ?*const t.Ra8DecompLimits,
    _: ?*usize,
) callconv(.c) t.ra8_err_t {
    return t.k_ra8_err_not_supported;
}

export fn unarch_xz_magic(_: ?[*]const u8, _: usize) callconv(.c) bool {
    return false;
}

export fn unarch_xz_unwrap(
    _: ?t.UnarchReadFn,
    _: ?*anyopaque,
    _: u64,
    _: ?[*]u8,
    _: usize,
    _: ?*anyopaque,
    _: u32,
    _: ?*const t.Ra8DecompLimits,
    _: ?*usize,
) callconv(.c) t.ra8_err_t {
    return t.k_ra8_err_not_supported;
}

export fn ra8_imgdec_dims(_: ?[*]const u8, _: u32, _: ?*t.Ra8ImgdecGeom) callconv(.c) t.ra8_err_t {
    return t.k_ra8_err_not_supported;
}

export fn jof_memstore_sink(_: ?*anyopaque, _: ?[*]const u8, _: usize) callconv(.c) t.ra8_err_t {
    return t.k_ra8_err_not_supported;
}

export fn jof_memstore_pread(_: ?*anyopaque, _: u64, _: ?[*]u8, _: usize, _: ?*usize) callconv(.c) t.ra8_err_t {
    return t.k_ra8_err_not_supported;
}

export fn jof_produce(_: ?*const t.JofProduceCfg, _: ?*t.JofInfo) callconv(.c) t.ra8_err_t {
    return t.k_ra8_err_not_supported;
}

export fn jof_parse(_: ?t.JofPreadFn, _: ?*anyopaque, _: u64, _: ?*t.JofInfo) callconv(.c) t.ra8_err_t {
    return t.k_ra8_err_not_supported;
}

export fn jof_read_tile(
    _: ?t.JofPreadFn,
    _: ?*anyopaque,
    _: ?*const t.JofInfo,
    _: u16,
    _: u16,
    _: ?[*]u8,
    _: u32,
    _: ?[*]u8,
    _: usize,
    _: ?*u16,
    _: ?*u16,
) callconv(.c) t.ra8_err_t {
    return t.k_ra8_err_not_supported;
}

export fn ra8_tile_cache_init(_: ?*t.Ra8TileCache, _: ?*const t.Ra8TileCacheCfg) callconv(.c) t.ra8_err_t {
    return t.k_ra8_err_not_supported;
}

export fn ra8_tile_cache_get(_: ?*t.Ra8TileCache, _: ?*const t.Ra8TileKey, _: ?*t.Ra8Tile) callconv(.c) t.ra8_err_t {
    return t.k_ra8_err_not_supported;
}

export fn ra8_tile_cache_put(_: ?*t.Ra8TileCache, _: ?[*]const u8) callconv(.c) t.ra8_err_t {
    return t.k_ra8_err_not_supported;
}

const MemBuf = struct {
    data: []const u8,
};

fn memRead(ctx: ?*anyopaque, offset: u64, buf: ?*anyopaque, len: usize) callconv(.c) usize {
    const mb: *const MemBuf = @ptrCast(@alignCast(ctx orelse return 0));
    const dst: [*]u8 = @ptrCast(buf orelse return 0);
    if (offset >= mb.data.len) return 0;
    const avail = mb.data.len - @as(usize, @intCast(offset));
    const n = @min(avail, len);
    @memcpy(dst[0..n], mb.data[@intCast(offset)..][0..n]);
    return n;
}

extern fn comic_page_info(
    c: ?*const t.Comic,
    page: u32,
    name_buf: ?[*]u8,
    name_cap: u16,
    out_name_len: ?*u16,
    out_raw_size: ?*u64,
    out_extractable: ?*u8,
) callconv(.c) t.ra8_err_t;
extern fn comic_page_read(
    c: ?*t.Comic,
    page: u32,
    buf: ?[*]u8,
    cap: usize,
    got: ?*usize,
) callconv(.c) t.ra8_err_t;
extern fn comic_open_wrapped(
    c: ?*t.Comic,
    read: ?t.ComicReadFn,
    ctx: ?*anyopaque,
    size: u64,
    pages: ?[*]t.ComicPage,
    page_cap: u32,
    names: ?[*]u8,
    names_cap: u32,
    arena: ?[*]u8,
    arena_cap: usize,
    xz_scratch: ?*anyopaque,
    xz_scratch_len: u32,
) callconv(.c) t.ra8_err_t;
extern fn comic_tiles_over_budget(decoded_bytes: u64, budget_bytes: u64) callconv(.c) bool;
extern fn comic_tiles_footprint(
    enc: ?[*]const u8,
    len: usize,
    out_w: ?*u16,
    out_h: ?*u16,
    out_decoded_bytes: ?*u64,
) callconv(.c) t.ra8_err_t;
extern fn comic_tiles_info(r: ?*const t.ComicTileReader, out_info: ?*t.JofInfo) callconv(.c) t.ra8_err_t;
extern fn comic_tiles_tile(
    r: ?*t.ComicTileReader,
    tile_x: u16,
    tile_y: u16,
    out_tile: ?*t.Ra8Tile,
) callconv(.c) t.ra8_err_t;
extern fn comic_tiles_release(r: ?*t.ComicTileReader, pixels: ?[*]const u8) callconv(.c) t.ra8_err_t;

test "priv_comic_is_page_name filters extensions and hidden entries" {
    try std.testing.expect(t.priv_comic_is_page_name("01.png", 6));
    try std.testing.expect(t.priv_comic_is_page_name("dir/02.JPG", 10));
    try std.testing.expect(t.priv_comic_is_page_name("sub\\03.jpeg", 11));
    try std.testing.expect(t.priv_comic_is_page_name("p.Gif", 5));
    try std.testing.expect(t.priv_comic_is_page_name("p.bmp", 5));
    try std.testing.expect(!t.priv_comic_is_page_name("readme.txt", 10));
    try std.testing.expect(!t.priv_comic_is_page_name(".hidden.png", 11));
    try std.testing.expect(!t.priv_comic_is_page_name("__MACOSX/._01.png", 17));
    try std.testing.expect(!t.priv_comic_is_page_name("a.png", 0));
    try std.testing.expect(!t.priv_comic_is_page_name(null, 5));
}

test "comic_open sorts CBR RAR4 STORE pages and extracts page bytes" {
    // RAR4 signature (7) + file header ("b.jpg", store, 4 bytes) + file header ("a.png", store, 3 bytes)
    var buf: [128]u8 = @splat(0);
    @memcpy(buf[0..7], "Rar!\x1A\x07\x00");
    // Block 1 at offset 7: header_size = 32 + 5 = 37, pack = 4, unp = 4
    var p: usize = 7;
    buf[p + 2] = 0x74;
    std.mem.writeInt(u16, buf[p + 3 ..][0..2], 0x8000, .little);
    std.mem.writeInt(u16, buf[p + 5 ..][0..2], 37, .little);
    std.mem.writeInt(u32, buf[p + 7 ..][0..4], 4, .little);
    std.mem.writeInt(u32, buf[p + 11 ..][0..4], 4, .little);
    buf[p + 25] = 0x30;
    std.mem.writeInt(u16, buf[p + 26 ..][0..2], 5, .little);
    @memcpy(buf[p + 32 ..][0..5], "b.jpg");
    @memcpy(buf[p + 37 ..][0..4], "JFIF");
    p += 37 + 4;
    // Block 2: header_size = 32 + 5 = 37, pack = 3, unp = 3
    buf[p + 2] = 0x74;
    std.mem.writeInt(u16, buf[p + 3 ..][0..2], 0x8000, .little);
    std.mem.writeInt(u16, buf[p + 5 ..][0..2], 37, .little);
    std.mem.writeInt(u32, buf[p + 7 ..][0..4], 3, .little);
    std.mem.writeInt(u32, buf[p + 11 ..][0..4], 3, .little);
    buf[p + 25] = 0x30;
    std.mem.writeInt(u16, buf[p + 26 ..][0..2], 5, .little);
    @memcpy(buf[p + 32 ..][0..5], "a.png");
    @memcpy(buf[p + 37 ..][0..3], "PNG");
    const total = p + 37 + 3;

    var mb: MemBuf = .{ .data = buf[0..total] };
    var comic: t.Comic = .{};
    var pages: [4]t.ComicPage = @splat(.{});
    var names: [64]u8 = @splat(0);

    try std.testing.expectEqual(
        t.k_ra8_ok,
        t.comic_open(&comic, memRead, &mb, total, &pages, pages.len, &names, names.len),
    );
    try std.testing.expectEqual(@as(u8, t.k_comic_kind_cbr), comic.kind);
    try std.testing.expectEqual(@as(u32, 2), comic.page_count);

    var nbuf: [16]u8 = @splat(0);
    var nlen: u16 = 0;
    var rsz: u64 = 0;
    var ext: u8 = 0;
    try std.testing.expectEqual(t.k_ra8_ok, comic_page_info(&comic, 0, &nbuf, nbuf.len, &nlen, &rsz, &ext));
    try std.testing.expectEqualStrings("a.png", nbuf[0..nlen]);
    try std.testing.expectEqual(@as(u64, 3), rsz);
    try std.testing.expectEqual(@as(u8, 1), ext);

    var out: [8]u8 = @splat(0);
    var got: usize = 0;
    try std.testing.expectEqual(t.k_ra8_ok, comic_page_read(&comic, 0, &out, out.len, &got));
    try std.testing.expectEqualStrings("PNG", out[0..got]);
    try std.testing.expectEqual(t.k_ra8_ok, comic_page_read(&comic, 1, &out, out.len, &got));
    try std.testing.expectEqualStrings("JFIF", out[0..got]);
    try std.testing.expectEqual(t.k_ra8_ok, t.comic_close(&comic));
    try std.testing.expectEqual(@as(u8, t.k_comic_kind_none), comic.kind);
}

test "ra8_rar_open and comic_open_wrapped validation paths" {
    var rar: t.Ra8Rar = .{};
    var bad: [8]u8 = @splat(0x41);
    var mb: MemBuf = .{ .data = &bad };
    try std.testing.expectEqual(t.k_ra8_err_null_ptr, t.ra8_rar_open(null, memRead, &mb, 8));
    try std.testing.expectEqual(t.k_ra8_err_invalid_size, t.ra8_rar_open(&rar, memRead, &mb, 4));
    try std.testing.expectEqual(t.k_ra8_err_not_supported, t.ra8_rar_open(&rar, memRead, &mb, 8));

    var comic: t.Comic = .{};
    var pages: [2]t.ComicPage = @splat(.{});
    var names: [32]u8 = @splat(0);
    var arena: [64]u8 align(8) = @splat(0);
    try std.testing.expectEqual(
        t.k_ra8_err_not_supported,
        comic_open_wrapped(&comic, memRead, &mb, bad.len, &pages, 2, &names, 32, &arena, arena.len, null, 0),
    );
}

test "ra8_rar5 MC/DC primitives and decompress guards" {
    var out: [32]u8 = @splat(0);
    out[0] = 'A';
    out[1] = 'B';
    var pos: usize = 2;
    try std.testing.expect(!t.priv_rar5_copy_match(&out, &pos, 32, 2, 0));
    try std.testing.expect(!t.priv_rar5_copy_match(&out, &pos, 32, 2, 10));
    try std.testing.expect(t.priv_rar5_copy_match(&out, &pos, 5, 10, 2));
    try std.testing.expectEqual(@as(usize, 5), pos);
    try std.testing.expectEqualStrings("ABABA", out[0..5]);

    var tbl: [16]u8 = @splat(9);
    try std.testing.expectEqual(@as(u32, 5), t.priv_rar5_fill_zeros(&tbl, 2, 3, 16));
    try std.testing.expectEqual(@as(u8, 0), tbl[2]);
    try std.testing.expectEqual(@as(u8, 0), tbl[4]);
    try std.testing.expectEqual(@as(u8, 9), tbl[5]);

    var st: t.Ra8Rar5State = .{};
    var idx: u32 = 0;
    try std.testing.expectEqual(t.k_ra8_err_validation_failed, t.priv_rar5_apply_run(&st, &tbl, &idx, 16));

    var d: [4]u8 = .{ 10, 20, 30, 40 };
    t.priv_rar5_filter_delta(&st, &d, 4, 0);
    try std.testing.expectEqual(@as(u8, 10), d[0]);

    var rar: t.Ra8Rar = .{};
    var got: usize = 0;
    try std.testing.expectEqual(
        t.k_ra8_err_invalid_state,
        t.ra8_rar5_decompress(&rar, 0, 4, &out, out.len, 4, &st, &got),
    );
}

test "comic_tiles budget and unbound state guards" {
    try std.testing.expect(!comic_tiles_over_budget(4096, 0));
    try std.testing.expect(!comic_tiles_over_budget(4096, 4096));
    try std.testing.expect(comic_tiles_over_budget(4097, 4096));

    var w: u16 = 0;
    var h: u16 = 0;
    var dec: u64 = 0;
    var empty: [1]u8 = .{0};
    try std.testing.expectEqual(t.k_ra8_err_invalid_size, comic_tiles_footprint(&empty, 0, &w, &h, &dec));

    var r: t.ComicTileReader = .{};
    var info: t.JofInfo = .{};
    var tile: t.Ra8Tile = .{};
    try std.testing.expectEqual(t.k_ra8_err_invalid_state, comic_tiles_info(&r, &info));
    try std.testing.expectEqual(t.k_ra8_err_invalid_state, comic_tiles_tile(&r, 0, 0, &tile));
    try std.testing.expectEqual(t.k_ra8_err_null_ptr, comic_tiles_release(&r, null));
}
