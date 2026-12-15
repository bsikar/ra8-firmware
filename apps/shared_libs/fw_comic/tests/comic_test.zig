//! Tests for the CBZ (ZIP-of-images) comic reader, ported from
//! `apps/shared_libs/fw_comic/tests/src/test_comic.c`.

const std = @import("std");
const c = @import("c");
const cf = @import("comic_fixture.zig");

const MzZipArchive = extern struct {
    raw: [112]u8 align(8) = @splat(0),
};

extern fn mz_zip_writer_init_heap(pZip: *MzZipArchive, size_to_reserve_at_beginning: usize, initial_allocation_size: usize) callconv(.c) c_int;
extern fn mz_zip_writer_add_mem(pZip: *MzZipArchive, pArchive_name: [*c]const u8, pBuf: ?*const anyopaque, buf_size: usize, level_and_flags: c_uint) callconv(.c) c_int;
extern fn mz_zip_writer_finalize_heap_archive(pZip: *MzZipArchive, ppBuf: *?*anyopaque, pSize: *usize) callconv(.c) c_int;
extern fn mz_zip_writer_end(pZip: *MzZipArchive) callconv(.c) c_int;
extern fn mz_free(p: ?*anyopaque) callconv(.c) void;

const MZ_TRUE: c_int = 1;
const MZ_NO_COMPRESSION: c_uint = 0;
const MZ_DEFAULT_COMPRESSION: c_uint = @bitCast(@as(c_int, -1));

const tc_eocd_bytes: usize = 22;
const comic_filler_stride: usize = 31;
const comic_truncated_arc_bytes: usize = 22;
const comic_page_side_px: u16 = 5;

const tc_img_count: usize = 4;
const tc_page_cap: u32 = 16;
const tc_name_cap: u32 = 1024;
const tc_filler: usize = 200 * 1024;
const tc_arc_cap: usize = 512 * 1024;
const tc_name_buf: usize = 64;

const TcImg = struct {
    name: []const u8 = "",
    w: u16 = 0,
    h: u16 = 0,
    seed: u8 = 0,
    png: [cf.cf_png_max]u8 = @splat(0),
    plen: usize = 0,
};

var s_imgs: [tc_img_count]TcImg = @splat(.{});
var s_arc: [tc_arc_cap]u8 = @splat(0);
var s_arc_size: usize = 0;
var s_fetched: u64 = 0;

fn internalTcRead(ctx: ?*anyopaque, off: u64, buf: ?*anyopaque, len: usize) callconv(.c) usize {
    _ = ctx;
    if (off >= @as(u64, s_arc_size)) return 0;
    const avail: u64 = @as(u64, s_arc_size) - off;
    const n: usize = if (len > avail) @intCast(avail) else len;
    const dst: [*]u8 = @ptrCast(buf.?);
    const start: usize = @intCast(off);
    @memcpy(dst[0..n], s_arc[start..][0..n]);
    s_fetched += n;
    return n;
}

fn internalTcFind(name: []const u8) ?*const TcImg {
    for (&s_imgs) |*im| {
        if (std.mem.eql(u8, im.name, name)) {
            return im;
        }
    }
    return null;
}

fn internalTcAddImg(zip: *MzZipArchive, im: *const TcImg, level: c_uint) !void {
    const cname: [*:0]const u8 = @ptrCast(im.name.ptr);
    try std.testing.expectEqual(
        MZ_TRUE,
        mz_zip_writer_add_mem(zip, cname, &im.png[0], im.plen, level),
    );
}

var s_filler: [tc_filler]u8 = @splat(0);

fn internalTcBuild() !void {
    s_imgs[0] = .{ .name = "nested/page003.png", .w = 8, .h = 6, .seed = 3 };
    s_imgs[1] = .{ .name = "page000.png", .w = 4, .h = 4, .seed = 0 };
    s_imgs[2] = .{ .name = "page001.png", .w = 6, .h = 8, .seed = 1 };
    s_imgs[3] = .{ .name = "page002.png", .w = comic_page_side_px, .h = comic_page_side_px, .seed = 2 };
    for (&s_imgs) |*im| {
        im.plen = cf.cfMakePng(im.w, im.h, im.seed, &im.png);
        try std.testing.expect(im.plen > 0);
    }

    var zip: MzZipArchive = .{};
    try std.testing.expectEqual(MZ_TRUE, mz_zip_writer_init_heap(&zip, 0, tc_arc_cap));

    try internalTcAddImg(&zip, &s_imgs[2], MZ_NO_COMPRESSION);
    try internalTcAddImg(&zip, &s_imgs[0], MZ_NO_COMPRESSION);
    try internalTcAddImg(&zip, &s_imgs[3], MZ_DEFAULT_COMPRESSION);
    try internalTcAddImg(&zip, &s_imgs[1], MZ_DEFAULT_COMPRESSION);

    const k_txt = "not an image";
    try std.testing.expectEqual(
        MZ_TRUE,
        mz_zip_writer_add_mem(&zip, "readme.txt", k_txt.ptr, k_txt.len, MZ_DEFAULT_COMPRESSION),
    );
    try std.testing.expectEqual(
        MZ_TRUE,
        mz_zip_writer_add_mem(&zip, "__MACOSX/._page000.png", k_txt.ptr, k_txt.len, MZ_DEFAULT_COMPRESSION),
    );

    for (0..s_filler.len) |i| {
        s_filler[i] = @truncate((i * comic_filler_stride) + (i >> 3));
    }
    try std.testing.expectEqual(
        MZ_TRUE,
        mz_zip_writer_add_mem(&zip, "big_filler.bin", &s_filler[0], s_filler.len, MZ_NO_COMPRESSION),
    );

    var heap: ?*anyopaque = null;
    var hsz: usize = 0;
    try std.testing.expectEqual(MZ_TRUE, mz_zip_writer_finalize_heap_archive(&zip, &heap, &hsz));
    try std.testing.expect(heap != null and hsz <= tc_arc_cap);
    const src_bytes: [*]const u8 = @ptrCast(heap.?);
    @memcpy(s_arc[0..hsz], src_bytes[0..hsz]);
    s_arc_size = hsz;
    mz_free(heap);
    _ = mz_zip_writer_end(&zip);
}

fn internalTcOpenStd(comic: *c.comic_t, pages: []c.comic_page_t, names: []u8, size: u64) c.ra8_err_t {
    return c.comic_open(comic, internalTcRead, null, size, pages.ptr, tc_page_cap, names.ptr, tc_name_cap);
}

test "comic cbz: sorted pages extract + decode" {
    try internalTcBuild();

    var comic: c.comic_t = .{};
    var pages: [tc_page_cap]c.comic_page_t = @splat(.{});
    var names: [tc_name_cap]u8 = @splat(0);
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.comic_open(&comic, internalTcRead, null, s_arc_size, &pages[0], tc_page_cap, &names[0], names.len),
    );
    try std.testing.expectEqual(c.k_comic_kind_cbz, c.comic_kind(&comic));
    try std.testing.expectEqual(@as(u32, tc_img_count), c.comic_page_count(&comic));

    const k_sorted = [tc_img_count][]const u8{
        "nested/page003.png",
        "page000.png",
        "page001.png",
        "page002.png",
    };
    for (k_sorted, 0..) |expected_name, i| {
        var nb: [tc_name_buf]u8 = @splat(0);
        var nl: u16 = 0;
        var raw: u64 = 0;
        var ex: u8 = 0;
        try std.testing.expectEqual(
            c.k_ra8_ok,
            c.comic_page_info(&comic, @intCast(i), &nb[0], nb.len, &nl, &raw, &ex),
        );
        try std.testing.expectEqualStrings(expected_name, nb[0..nl]);
        try std.testing.expectEqual(@as(u8, 1), ex);

        const src = internalTcFind(expected_name).?;
        try std.testing.expectEqual(@as(u64, src.plen), raw);

        var buf: [cf.cf_png_max]u8 = @splat(0);
        var got: usize = 0;
        try std.testing.expectEqual(c.k_ra8_ok, c.comic_page_read(&comic, @intCast(i), &buf[0], buf.len, &got));
        try std.testing.expectEqual(src.plen, got);
        try std.testing.expectEqualSlices(u8, src.png[0..got], buf[0..got]);
        try std.testing.expect(cf.cfDecodeOk(buf[0..got], @intCast(src.w), @intCast(src.h)));
    }

    try std.testing.expectEqual(c.k_ra8_ok, c.comic_close(&comic));
}

test "comic cbz: bounded-RAM open (whole archive never read)" {
    try internalTcBuild();
    s_fetched = 0;

    var comic: c.comic_t = .{};
    var pages: [tc_page_cap]c.comic_page_t = @splat(.{});
    var names: [tc_name_cap]u8 = @splat(0);
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.comic_open(&comic, internalTcRead, null, s_arc_size, &pages[0], tc_page_cap, &names[0], names.len),
    );
    try std.testing.expect(s_fetched < tc_filler);
    try std.testing.expect(tc_filler < s_arc_size);
    try std.testing.expectEqual(c.k_ra8_ok, c.comic_close(&comic));
}

test "comic cbz: two live arenas isolate + reopen" {
    try internalTcBuild();
    var first: c.comic_t = .{};
    var second: c.comic_t = .{};
    var first_pages: [tc_page_cap]c.comic_page_t = @splat(.{});
    var second_pages: [tc_page_cap]c.comic_page_t = @splat(.{});
    var first_names: [tc_name_cap]u8 = @splat(0);
    var second_names: [tc_name_cap]u8 = @splat(0);
    try std.testing.expectEqual(c.k_ra8_ok, internalTcOpenStd(&first, &first_pages, &first_names, s_arc_size));
    try std.testing.expectEqual(c.k_ra8_ok, internalTcOpenStd(&second, &second_pages, &second_names, s_arc_size));
    try std.testing.expect(first.miniz_arena.base == @as([*c]u8, @ptrCast(&first.miniz_workspace.bytes[0])));
    try std.testing.expect(second.miniz_arena.base == @as([*c]u8, @ptrCast(&second.miniz_workspace.bytes[0])));
    try std.testing.expect(first.miniz_arena.base != second.miniz_arena.base);

    var page: [cf.cf_png_max]u8 = @splat(0);
    var got: usize = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.comic_page_read(&first, 0, &page[0], page.len, &got));
    try std.testing.expect(got > 0);
    try std.testing.expectEqual(c.k_ra8_ok, c.comic_close(&first));
    try std.testing.expect(first.miniz_arena.base == null);
    try std.testing.expectEqual(c.k_ra8_ok, c.comic_page_read(&second, 1, &page[0], page.len, &got));
    try std.testing.expect(got > 0);

    try std.testing.expectEqual(c.k_ra8_ok, internalTcOpenStd(&first, &first_pages, &first_names, s_arc_size));
    try std.testing.expectEqual(c.k_ra8_ok, c.comic_close(&first));
    try std.testing.expectEqual(c.k_ra8_ok, c.comic_page_read(&second, 2, &page[0], page.len, &got));
    try std.testing.expect(got > 0);
    try std.testing.expectEqual(c.k_ra8_ok, c.comic_close(&second));
}

test "comic: open argument guards" {
    try internalTcBuild();
    var comic: c.comic_t = .{};
    var pages: [tc_page_cap]c.comic_page_t = @splat(.{});
    var names: [tc_name_cap]u8 = @splat(0);

    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.comic_open(null, internalTcRead, null, 1, &pages[0], 1, &names[0], 1),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.comic_open(&comic, null, null, 1, &pages[0], 1, &names[0], 1),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.comic_open(&comic, internalTcRead, null, 1, null, 1, &names[0], 1),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.comic_open(&comic, internalTcRead, null, 1, &pages[0], 1, null, 1),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_size,
        c.comic_open(&comic, internalTcRead, null, 0, &pages[0], 1, &names[0], 1),
    );

    const junk = "definitely not a zip or rar archive header here";
    s_arc_size = junk.len + 1;
    @memcpy(s_arc[0..junk.len], junk);
    s_arc[junk.len] = 0;
    try std.testing.expectEqual(
        c.k_ra8_err_not_supported,
        c.comic_open(&comic, internalTcRead, null, s_arc_size, &pages[0], tc_page_cap, &names[0], names.len),
    );
    try std.testing.expectEqual(c.k_comic_kind_none, c.comic_kind(&comic));
}

test "comic: page read/info guards" {
    try internalTcBuild();
    var comic: c.comic_t = .{};
    var pages: [tc_page_cap]c.comic_page_t = @splat(.{});
    var names: [tc_name_cap]u8 = @splat(0);
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.comic_open(&comic, internalTcRead, null, s_arc_size, &pages[0], tc_page_cap, &names[0], names.len),
    );

    var buf: [cf.cf_png_max]u8 = @splat(0);
    var got: usize = 0;
    try std.testing.expectEqual(c.k_ra8_err_out_of_range, c.comic_page_read(&comic, 99, &buf[0], buf.len, &got));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.comic_page_read(&comic, 0, null, buf.len, &got));
    try std.testing.expectEqual(c.k_ra8_err_no_mem, c.comic_page_read(&comic, 0, &buf[0], 1, &got));
    try std.testing.expectEqual(@as(usize, 0), got);
    try std.testing.expectEqual(
        c.k_ra8_err_out_of_range,
        c.comic_page_info(&comic, 99, null, 0, null, null, null),
    );

    try std.testing.expectEqual(c.k_ra8_ok, c.comic_close(&comic));
    try std.testing.expectEqual(@as(u32, 0), c.comic_page_count(&comic));
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.comic_page_read(&comic, 0, &buf[0], buf.len, &got));
}

test "comic: page-name filter" {
    try std.testing.expect(c.priv_comic_is_page_name("a.png", 5));
    try std.testing.expect(c.priv_comic_is_page_name("a.JPG", 5));
    try std.testing.expect(c.priv_comic_is_page_name("a.jpeg", 6));
    try std.testing.expect(c.priv_comic_is_page_name("a.Gif", 5));
    try std.testing.expect(c.priv_comic_is_page_name("dir/sub/p.BMP", 13));
    try std.testing.expect(c.priv_comic_is_page_name("sub\\p.png", 9));
    try std.testing.expect(!c.priv_comic_is_page_name("a.txt", 5));
    try std.testing.expect(!c.priv_comic_is_page_name("j", 1));
    try std.testing.expect(!c.priv_comic_is_page_name("noext", 5));
    try std.testing.expect(!c.priv_comic_is_page_name(".hidden.png", 11));
    try std.testing.expect(!c.priv_comic_is_page_name("__MACOSX/._a.png", 16));
    try std.testing.expect(!c.priv_comic_is_page_name("a.png", 0));
    try std.testing.expect(!c.priv_comic_is_page_name(null, 5));
}

fn internalLogSink(ctx: ?*anyopaque, byte: u8) callconv(.c) void {
    _ = ctx;
    _ = byte;
}

test "comic: facade guards + magic discrimination" {
    c.ra8_log_set_byte_sink(internalLogSink, null);
    defer c.ra8_log_set_byte_sink(null, null);

    const sig_zip_lfh = [_]u8{ 'P', 'K', 0x03, 0x04, 'x', 'x', 'x', 'x' };
    const sig_short = [_]u8{ 'P', 'K' };
    const sig_not_pk = [_]u8{ 'P', 'X', 0x03, 0x04, 'j', 'u', 'n', 'k' };
    const sig_pk_other = [_]u8{ 'P', 'K', 0x01, 0x02, 'j', 'u', 'n', 'k' };
    const sig_eocd = [_]u8{ 'P', 'K', 0x05, 0x06 };

    var comic: c.comic_t = .{};
    var pages: [tc_page_cap]c.comic_page_t = @splat(.{});
    var names: [tc_name_cap]u8 = @splat(0);

    try std.testing.expectEqual(@as(u32, 0), c.comic_page_count(null));
    try std.testing.expectEqual(c.k_comic_kind_none, c.comic_kind(null));

    var nl: u16 = 0;
    var raw: u64 = 0;
    var ex: u8 = 0;
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.comic_page_info(&comic, 0, null, 0, &nl, &raw, &ex));

    @memcpy(s_arc[0..sig_zip_lfh.len], &sig_zip_lfh);
    s_arc_size = 8;
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_size,
        c.comic_open(&comic, internalTcRead, null, 8, &pages[0], 0, &names[0], names.len),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_size,
        c.comic_open(&comic, internalTcRead, null, 8, &pages[0], tc_page_cap, &names[0], 0),
    );

    @memcpy(s_arc[0..sig_short.len], &sig_short);
    s_arc_size = 2;
    try std.testing.expectEqual(c.k_ra8_err_invalid_size, internalTcOpenStd(&comic, &pages, &names, 2));

    @memcpy(s_arc[0..sig_not_pk.len], &sig_not_pk);
    s_arc_size = 8;
    try std.testing.expectEqual(c.k_ra8_err_not_supported, internalTcOpenStd(&comic, &pages, &names, 8));

    @memcpy(s_arc[0..sig_pk_other.len], &sig_pk_other);
    s_arc_size = 8;
    try std.testing.expectEqual(c.k_ra8_err_not_supported, internalTcOpenStd(&comic, &pages, &names, 8));

    @memset(s_arc[0..tc_eocd_bytes], 0);
    @memcpy(s_arc[0..sig_eocd.len], &sig_eocd);
    s_arc_size = comic_truncated_arc_bytes;
    const eocd = internalTcOpenStd(&comic, &pages, &names, 22);
    try std.testing.expect(eocd != c.k_ra8_ok);
    try std.testing.expectEqual(c.k_comic_kind_none, c.comic_kind(&comic));
}

test "comic: page index / name arena overflow guards" {
    var pg: [1]c.comic_page_t = @splat(.{});
    var nm: [4]u8 = @splat(0);
    var comic: c.comic_t = .{
        .pages = &pg[0],
        .page_cap = 1,
        .page_count = 1,
        .names = &nm[0],
        .names_cap = 4,
        .names_len = 0,
    };

    try std.testing.expectEqual(c.k_ra8_err_invalid_size, c.priv_comic_page_add(&comic, "x", 1, 0, 1, 0, 0, 0, 0));

    comic.page_count = 0;
    comic.names_len = 3;
    try std.testing.expectEqual(c.k_ra8_err_invalid_size, c.priv_comic_page_add(&comic, "xy", 2, 0, 1, 0, 0, 0, 0));
}
