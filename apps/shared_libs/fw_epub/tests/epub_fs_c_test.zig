//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! End-to-end host test for the fw_fs -> epub bridge (`test_epub_fs.c`).

const std = @import("std");
const testing = std.testing;
const c = @import("epub_test_compat");
const epub = @import("fw_epub");

const k_bpb_sig_lo: u8 = 0x55;
const k_bpb_sig_hi: u8 = 0xAA;
const k_bpb_off_bytes_per_sec: u32 = 11;
const k_bpb_off_rsvd_sec_cnt: u32 = 14;
const k_bpb_off_root_ent_cnt: u32 = 17;
const k_bpb_off_tot_sec16: u32 = 19;
const k_bpb_off_fat_sz16: u32 = 22;
const k_byte_mask: u16 = 0xFF;
const k_bpb_off_sec_per_clus: u32 = 13;

const k_epub_chapter_buf_bytes: usize = 2048;
const k_bpb_off_sig_lo: u32 = 510;
const k_bpb_off_sig_hi: u32 = 511;

const k_disk_block_size: u32 = 512;
const k_disk_blocks: u32 = 8 * 1024;

const k_epub_cap: usize = 8 * 1024;
const k_read_cap: usize = 8 * 1024;

const k_fat16_fat0_lba: u32 = 1;
const k_fat16_fat1_lba: u32 = 33;
const k_fat16_clus2_ent_byte: u32 = 4;
const k_fat16_offdisk_clus: u16 = 0xF000;

const MemDisk = struct {
    bytes: [*]u8,
    block_count: u32,
    byte_count: u32,
};

var s_disk_bytes: [k_disk_blocks * k_disk_block_size]u8 = undefined;
var s_disk: MemDisk = .{ .bytes = &s_disk_bytes, .block_count = 0, .byte_count = 0 };

fn memRead(ctx: ?*anyopaque, lba: u64, count: u32, buf: [*c]u8) callconv(.c) c.ra8_err_t {
    const d: *MemDisk = @ptrCast(@alignCast(ctx.?));
    if (lba > d.block_count or @as(u64, count) > (@as(u64, d.block_count) - lba)) {
        return c.k_ra8_err_out_of_range;
    }
    const start: usize = @as(usize, @intCast(lba)) * k_disk_block_size;
    const len: usize = @as(usize, count) * k_disk_block_size;
    @memcpy(buf[0..len], d.bytes[start..][0..len]);
    return c.k_ra8_ok;
}

fn memWrite(ctx: ?*anyopaque, lba: u64, count: u32, buf: [*c]const u8) callconv(.c) c.ra8_err_t {
    const d: *MemDisk = @ptrCast(@alignCast(ctx.?));
    if (lba > d.block_count or @as(u64, count) > (@as(u64, d.block_count) - lba)) {
        return c.k_ra8_err_out_of_range;
    }
    const start: usize = @as(usize, @intCast(lba)) * k_disk_block_size;
    const len: usize = @as(usize, count) * k_disk_block_size;
    @memcpy(d.bytes[start..][0..len], buf[0..len]);
    return c.k_ra8_ok;
}

fn memCapacity(ctx: ?*anyopaque, block_count: [*c]u64, block_size: [*c]u32) callconv(.c) c.ra8_err_t {
    const d: *MemDisk = @ptrCast(@alignCast(ctx.?));
    block_count.* = d.block_count;
    block_size.* = k_disk_block_size;
    return c.k_ra8_ok;
}

const s_backend: c.ra8_fs_backend_t = .{
    .read_block = memRead,
    .write_block = memWrite,
    .get_capacity = memCapacity,
    .erase_blocks = null,
    .ctx = &s_disk,
};

fn put16(p: [*]u8, off: u32, v: u16) void {
    p[off] = @truncate(v & k_byte_mask);
    p[off + 1] = @truncate((v >> 8) & k_byte_mask);
}

fn buildFat16Volume() void {
    s_disk.byte_count = k_disk_blocks * k_disk_block_size;
    s_disk.bytes = &s_disk_bytes;
    s_disk.block_count = k_disk_blocks;
    @memset(s_disk_bytes[0..s_disk.byte_count], 0);
    const bpb = s_disk.bytes;
    put16(bpb, k_bpb_off_bytes_per_sec, @intCast(k_disk_block_size));
    bpb[k_bpb_off_sec_per_clus] = 1;
    put16(bpb, k_bpb_off_rsvd_sec_cnt, 1);
    bpb[16] = 2;
    put16(bpb, k_bpb_off_root_ent_cnt, 16);
    put16(bpb, k_bpb_off_tot_sec16, @intCast(k_disk_blocks));
    put16(bpb, k_bpb_off_fat_sz16, 32);
    bpb[k_bpb_off_sig_lo] = k_bpb_sig_lo;
    bpb[k_bpb_off_sig_hi] = k_bpb_sig_hi;
}

const s_mimetype = "application/epub+zip";
const s_container =
    "<?xml version=\"1.0\"?><container version=\"1.0\" " ++
    "xmlns=\"urn:oasis:names:tc:opendocument:xmlns:container\"><rootfiles>" ++
    "<rootfile full-path=\"OEBPS/content.opf\" " ++
    "media-type=\"application/oebps-package+xml\"/></rootfiles></container>";
const s_opf =
    "<?xml version=\"1.0\"?><package xmlns=\"http://www.idpf.org/2007/opf\" version=\"3.0\" " ++
    "unique-identifier=\"id\"><metadata xmlns:dc=\"http://purl.org/dc/elements/1.1/\">" ++
    "<dc:title>Frankenstein</dc:title><dc:creator>Mary Shelley</dc:creator>" ++
    "<dc:language>en</dc:language><dc:identifier id=\"id\">urn:gutenberg:84</dc:identifier>" ++
    "</metadata><manifest>" ++
    "<item id=\"c1\" href=\"c1.xhtml\" media-type=\"application/xhtml+xml\"/>" ++
    "<item id=\"c2\" href=\"c2.xhtml\" media-type=\"application/xhtml+xml\"/></manifest>" ++
    "<spine><itemref idref=\"c1\"/><itemref idref=\"c2\"/></spine></package>";
const s_chapter_one =
    "<?xml version=\"1.0\"?><html><body><h1>Letter 1</h1>" ++
    "<p>You will rejoice to hear that no disaster has accompanied the " ++
    "commencement of an enterprise which you have regarded with such evil " ++
    "forebodings.</p></body></html>";
const s_chapter_two =
    "<?xml version=\"1.0\"?><html><body><h1>Chapter 1</h1>" ++
    "<p>I am by birth a Genevese, and my family is one of the most " ++
    "distinguished of that republic.</p></body></html>";

var s_epub_buf: [k_epub_cap]u8 = undefined;
var s_epub_len: usize = 0;
var s_read_buf: [k_read_cap]u8 = undefined;

fn buildEpub() !void {
    var zip: c.mz_zip_archive = std.mem.zeroes(c.mz_zip_archive);
    try testing.expectEqual(@as(c.mz_bool, c.MZ_TRUE), c.fw_zip_writer_init_heap(&zip, 0, k_epub_cap));
    const entries = [_]struct { path: [:0]const u8, data: []const u8, flags: c.mz_uint }{
        .{ .path = "mimetype", .data = s_mimetype, .flags = @intCast(c.MZ_NO_COMPRESSION) },
        .{ .path = "META-INF/container.xml", .data = s_container, .flags = @bitCast(@as(c_int, c.MZ_DEFAULT_COMPRESSION)) },
        .{ .path = "OEBPS/content.opf", .data = s_opf, .flags = @bitCast(@as(c_int, c.MZ_DEFAULT_COMPRESSION)) },
        .{ .path = "OEBPS/c1.xhtml", .data = s_chapter_one, .flags = @bitCast(@as(c_int, c.MZ_DEFAULT_COMPRESSION)) },
        .{ .path = "OEBPS/c2.xhtml", .data = s_chapter_two, .flags = @bitCast(@as(c_int, c.MZ_DEFAULT_COMPRESSION)) },
    };
    for (entries) |e| {
        try testing.expectEqual(
            @as(c.mz_bool, c.MZ_TRUE),
            c.fw_zip_writer_add_mem(&zip, e.path.ptr, e.data.ptr, e.data.len, e.flags),
        );
    }
    var heap: ?*anyopaque = null;
    var hsz: usize = 0;
    try testing.expectEqual(@as(c.mz_bool, c.MZ_TRUE), c.fw_zip_writer_finalize_heap_archive(&zip, &heap, &hsz));
    try testing.expect(heap != null and hsz > 0 and hsz <= s_epub_buf.len);
    const heap_bytes: [*]const u8 = @ptrCast(heap.?);
    @memcpy(s_epub_buf[0..hsz], heap_bytes[0..hsz]);
    s_epub_len = hsz;
    c.fw_deflate_free(heap);
    _ = c.fw_zip_writer_end(&zip);
}

fn writeEpub(mount: *c.ra8_fs_mount_t, path: [:0]const u8) !void {
    var f: ?*c.ra8_fs_file_t = null;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_open(mount, path.ptr, @intCast(c.k_ra8_fs_mode_write), &f));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_write(f, &s_epub_buf, @intCast(s_epub_len)));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_close(f));
}

fn checkFsByteRoundtrip(mount: *c.ra8_fs_mount_t) !void {
    var rf: ?*c.ra8_fs_file_t = null;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_open(mount, "BOOK.EPB", @intCast(c.k_ra8_fs_mode_read), &rf));
    var sz: u64 = 0;
    var gt: u32 = 0;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_size(rf, &sz));
    try testing.expectEqual(@as(u64, s_epub_len), sz);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_read(rf, &s_read_buf, @intCast(sz), &gt));
    try testing.expectEqual(sz, @as(u64, gt));
    try testing.expectEqualSlices(u8, s_epub_buf[0..@intCast(sz)], s_read_buf[0..@intCast(sz)]);
    _ = c.ra8_fs_close(rf);
}

test "epub_fs MC/DC: stream callback context/file/buffer OR" {
    buildFat16Volume();
    try buildEpub();
    var mount: ?*c.ra8_fs_mount_t = null;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&s_backend, &mount));
    try writeEpub(mount.?, "BOOK.EPB");

    var file: ?*c.ra8_fs_file_t = null;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_open(mount, "BOOK.EPB", @intCast(c.k_ra8_fs_mode_read), &file));
    var valid: epub.EpubStreamFsCtx = .{ .file = file };
    var no_file: epub.EpubStreamFsCtx = .{ .file = null };
    var byte: u8 = 0;
    var got: u32 = 0;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), epub.priv_epub_fs_stream_read(&valid, 0, &byte, 1, &got));
    try testing.expectEqual(@as(u32, 1), got);
    try testing.expectEqual(@as(u8, 'P'), byte);
    got = 1;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), epub.priv_epub_fs_stream_read(null, 0, &byte, 1, &got));
    try testing.expectEqual(@as(u32, 0), got);
    got = 1;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), epub.priv_epub_fs_stream_read(&no_file, 0, &byte, 1, &got));
    try testing.expectEqual(@as(u32, 0), got);
    got = 1;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), epub.priv_epub_fs_stream_read(&valid, 0, null, 1, &got));
    try testing.expectEqual(@as(u32, 0), got);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), epub.priv_epub_fs_stream_read(&valid, 0, &byte, 1, null));

    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_close(file));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_unmount(mount));
}

test "epub_fs: streamed open roundtrip (no whole-file residency)" {
    buildFat16Volume();
    try buildEpub();
    var mount: ?*c.ra8_fs_mount_t = null;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&s_backend, &mount));
    try writeEpub(mount.?, "BOOK.EPB");

    try checkFsByteRoundtrip(mount.?);

    var io: epub.EpubStreamFsCtx = std.mem.zeroes(epub.EpubStreamFsCtx);
    var book: c.epub_book_t = std.mem.zeroes(c.epub_book_t);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), epub.epub_open_streamed_fs(mount, "BOOK.EPB", &io, &book));
    try testing.expect(io.file != null);
    try testing.expectEqual(@as(u8, 1), book.in_use);
    try testing.expect(book.zip_bytes == null);

    var chapters: u16 = 0;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_get_chapter_count(&book, &chapters));
    try testing.expectEqual(@as(u16, 2), chapters);

    var chbuf: [k_epub_chapter_buf_bytes]u8 = @splat(0);
    var got: usize = 0;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_load_chapter(&book, 0, &chbuf, chbuf.len - 1, &got));
    try testing.expect(got > 0);
    try testing.expect(std.mem.indexOf(u8, chbuf[0..got], "rejoice") != null);

    var got2: usize = 0;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_load_chapter(&book, 1, &chbuf, chbuf.len - 1, &got2));
    try testing.expect(got2 > 0);
    try testing.expect(std.mem.indexOf(u8, chbuf[0..got2], "Genevese") != null);

    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), epub.epub_close_streamed_fs(&io, &book));
    try testing.expect(io.file == null);
    try testing.expectEqual(@as(u8, 0), book.in_use);

    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_unmount(mount));
}

test "epub_fs: streamed open guards" {
    buildFat16Volume();
    try buildEpub();
    var mount: ?*c.ra8_fs_mount_t = null;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&s_backend, &mount));
    try writeEpub(mount.?, "BOOK.EPB");

    {
        const garbage = "not a zip archive at all, just text";
        var gf: ?*c.ra8_fs_file_t = null;
        try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_open(mount, "BAD.EPB", @intCast(c.k_ra8_fs_mode_write), &gf));
        try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_write(gf, garbage.ptr, @intCast(garbage.len)));
        try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_close(gf));
    }

    var io: epub.EpubStreamFsCtx = std.mem.zeroes(epub.EpubStreamFsCtx);
    var book: c.epub_book_t = std.mem.zeroes(c.epub_book_t);

    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), epub.epub_open_streamed_fs(null, "BOOK.EPB", &io, &book));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), epub.epub_open_streamed_fs(mount, null, &io, &book));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), epub.epub_open_streamed_fs(mount, "BOOK.EPB", null, &book));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), epub.epub_open_streamed_fs(mount, "BOOK.EPB", &io, null));

    try testing.expect(epub.epub_open_streamed_fs(mount, "NOPE.EPB", &io, &book) != c.k_ra8_ok);
    try testing.expect(io.file == null);

    try testing.expect(epub.epub_open_streamed_fs(mount, "BAD.EPB", &io, &book) != c.k_ra8_ok);
    try testing.expect(io.file == null);

    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), epub.epub_close_streamed_fs(null, &book));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), epub.epub_close_streamed_fs(&io, null));
    try testing.expect(epub.epub_close_streamed_fs(&io, &book) != c.k_ra8_ok);
    try testing.expect(io.file == null);

    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_unmount(mount));
}

test "epub_fs: corrupt FAT chain -> streamed open fails, file closed" {
    buildFat16Volume();
    try buildEpub();
    var mount: ?*c.ra8_fs_mount_t = null;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&s_backend, &mount));
    try writeEpub(mount.?, "BOOK.EPB");
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_unmount(mount));
    mount = null;

    put16(s_disk.bytes, (k_fat16_fat0_lba * k_disk_block_size) + k_fat16_clus2_ent_byte, k_fat16_offdisk_clus);
    put16(s_disk.bytes, (k_fat16_fat1_lba * k_disk_block_size) + k_fat16_clus2_ent_byte, k_fat16_offdisk_clus);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&s_backend, &mount));

    var io: epub.EpubStreamFsCtx = std.mem.zeroes(epub.EpubStreamFsCtx);
    var book: c.epub_book_t = std.mem.zeroes(c.epub_book_t);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_validation_failed), epub.epub_open_streamed_fs(mount, "BOOK.EPB", &io, &book));
    try testing.expect(io.file == null);
    try testing.expectEqual(@as(u8, 0), book.in_use);

    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_unmount(mount));
}
