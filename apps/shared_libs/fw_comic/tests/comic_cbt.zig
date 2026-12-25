//! Tests for the CBT (tar) comic backend and the wrapped (gz/xz) open, ported from
//! `apps/shared_libs/fw_comic/tests/src/test_comic_cbt.c`.

const std = @import("std");
const c = @import("fw_comic");

extern fn unarch_xz_fx_cbt(out_len: *usize) callconv(.c) [*]const u8;
extern fn unarch_xz_fx_crc32(out_len: *usize) callconv(.c) [*]const u8;

const MzZipArchive = extern struct {
    raw: [112]u8 align(8) = @splat(0),
};

extern fn fw_deflate_mem(
    pOut_buf: ?*anyopaque,
    out_buf_len: usize,
    pSrc_buf: ?*const anyopaque,
    src_buf_len: usize,
    flags: c_int,
) callconv(.c) usize;
extern fn fw_deflate_crc32(crc: c_ulong, ptr: [*c]const u8, buf_len: usize) callconv(.c) c_ulong;
extern fn fw_zip_writer_init_heap(pZip: *MzZipArchive, size_to_reserve_at_beginning: usize, initial_allocation_size: usize) callconv(.c) c_int;
extern fn fw_zip_writer_add_mem(pZip: *MzZipArchive, pArchive_name: [*c]const u8, pBuf: ?*const anyopaque, buf_size: usize, level_and_flags: c_uint) callconv(.c) c_int;
extern fn fw_zip_writer_finalize_heap_archive(pZip: *MzZipArchive, ppBuf: *?*anyopaque, pSize: *usize) callconv(.c) c_int;
extern fn fw_zip_writer_end(pZip: *MzZipArchive) callconv(.c) c_int;
extern fn fw_deflate_free(p: ?*anyopaque) callconv(.c) void;

const TDEFL_DEFAULT_MAX_PROBES: c_int = 128;
const MZ_CRC32_INIT: c_ulong = 0;
const MZ_TRUE: c_int = 1;
const MZ_NO_COMPRESSION: c_uint = 0;

const gzip_magic_b0: u8 = 0x1F;
const gzip_magic_b1: u8 = 0x8B;
const tcb_payload_len: usize = 7;
const tcb_name_cap: usize = 64;
const byte_mask: u32 = 0xFF;

const tcb_non_archive_bytes: usize = 600;
const comic_cbt_tcb_octal_0644: u64 = 0o644;

const tcb_arc_cap: usize = 64 * 1024;
const tcb_arena: usize = 64 * 1024;
const tcb_scratch: u32 = 192 * 1024;
const tcb_page_cap: u32 = 8;
const tcb_out_cap: usize = 4096;
const tcb_fill_non_archive: u8 = 0xA5;

const tcb_tar_block: usize = 512;
const tcb_end_marker_bytes: usize = 1024;
const tcb_off_name: usize = 0;
const tcb_len_name: usize = 100;
const tcb_off_mode: usize = 100;
const tcb_off_uid: usize = 108;
const tcb_off_gid: usize = 116;
const tcb_len_id: usize = 8;
const tcb_off_size: usize = 124;
const tcb_len_size: usize = 12;
const tcb_off_mtime: usize = 136;
const tcb_off_chksum: usize = 148;
const tcb_len_chksum: usize = 8;
const tcb_chksum_digits: usize = 7;
const tcb_off_chksum_pad: usize = 155;
const tcb_off_type: usize = 156;
const tcb_off_magic: usize = 257;
const tcb_off_version: usize = 263;

var s_arc: [tcb_arc_cap]u8 = @splat(0);
var s_arc_len: usize = 0;
var s_arena: [tcb_arena]u8 align(8) = @splat(0);
var s_scratch: [tcb_scratch]u8 align(16) = @splat(0);
var s_pages: [tcb_page_cap]c.comic_page_t = @splat(.{});
var s_names: [tcb_name_cap]u8 = @splat(0);
var s_out: [tcb_out_cap]u8 = @splat(0);
var s_inner: [tcb_arc_cap]u8 = @splat(0);

fn internalTcbRead(ctx: ?*anyopaque, off: u64, buf: ?*anyopaque, len: usize) callconv(.c) usize {
    _ = ctx;
    if (off >= @as(u64, s_arc_len)) return 0;
    const avail: u64 = @as(u64, s_arc_len) - off;
    const n: usize = if (len > avail) @intCast(avail) else len;
    const dst: [*]u8 = @ptrCast(buf.?);
    const start: usize = @intCast(off);
    @memcpy(dst[0..n], s_arc[start..][0..n]);
    return n;
}

fn internalTcbOctal(f: []u8, v: u64) void {
    @memset(f, 0);
    var i: usize = f.len - 2;
    var value = v;
    while (true) {
        f[i] = @as(u8, '0') + @as(u8, @intCast(value % 8));
        value /= 8;
        if (i == 0) break;
        i -= 1;
    }
}

fn internalTcbTarAdd(
    dst: []u8,
    off: usize,
    name: []const u8,
    ftype: u8,
    data: ?[]const u8,
) usize {
    var cursor = off;
    const b = dst[cursor..][0..tcb_tar_block];
    @memset(b, 0);
    const ncopy = @min(name.len, tcb_len_name);
    @memcpy(b[tcb_off_name..][0..ncopy], name[0..ncopy]);
    internalTcbOctal(b[tcb_off_mode..][0..tcb_len_id], comic_cbt_tcb_octal_0644);
    internalTcbOctal(b[tcb_off_uid..][0..tcb_len_id], 0);
    internalTcbOctal(b[tcb_off_gid..][0..tcb_len_id], 0);
    const n: usize = if (data) |d| d.len else 0;
    internalTcbOctal(b[tcb_off_size..][0..tcb_len_size], n);
    internalTcbOctal(b[tcb_off_mtime..][0..tcb_len_size], 0);
    b[tcb_off_type] = ftype;
    @memcpy(b[tcb_off_magic..][0..5], "ustar");
    @memcpy(b[tcb_off_version..][0..2], "00");
    @memset(b[tcb_off_chksum..][0..tcb_len_chksum], ' ');
    var sum: u32 = 0;
    for (b) |byte| {
        sum += byte;
    }
    internalTcbOctal(b[tcb_off_chksum..][0..tcb_chksum_digits], sum);
    b[tcb_off_chksum_pad] = ' ';
    cursor += tcb_tar_block;
    if (data) |d| {
        if (d.len > 0) {
            @memcpy(dst[cursor..][0..d.len], d);
            const padded = ((d.len + 511) / 512) * 512;
            @memset(dst[cursor + d.len ..][0 .. padded - d.len], 0);
            cursor += padded;
        }
    }
    return cursor;
}

fn internalTcbBuildTar(dst: []u8) usize {
    var off: usize = 0;
    off = internalTcbTarAdd(dst, off, "dir/", '5', null);
    off = internalTcbTarAdd(dst, off, "page2.png", '0', "PAGE-TWO");
    off = internalTcbTarAdd(dst, off, "notes.txt", '0', "skip me"[0..tcb_payload_len]);
    off = internalTcbTarAdd(dst, off, "page1.png", '0', "PAGE-ONE");
    @memset(dst[off..][0..tcb_end_marker_bytes], 0);
    return off + tcb_end_marker_bytes;
}

fn internalTcbGzipWrap(payload: []const u8) !void {
    var off: usize = 0;
    s_arc[off] = gzip_magic_b0;
    off += 1;
    s_arc[off] = gzip_magic_b1;
    off += 1;
    s_arc[off] = 8;
    off += 1;
    s_arc[off] = 0;
    off += 1;
    @memset(s_arc[off..][0..6], 0);
    off += 6;
    const comp = fw_deflate_mem(
        &s_arc[off],
        s_arc.len - off - 8,
        payload.ptr,
        payload.len,
        TDEFL_DEFAULT_MAX_PROBES,
    );
    try std.testing.expect(comp > 0);
    off += comp;
    const crc: u32 = @truncate(fw_deflate_crc32(MZ_CRC32_INIT, payload.ptr, payload.len));
    const n32: u32 = @truncate(payload.len);
    for (0..4) |i| {
        const sh: u5 = @intCast(8 * i);
        s_arc[off + i] = @truncate((crc >> sh) & byte_mask);
        s_arc[off + 4 + i] = @truncate((n32 >> sh) & byte_mask);
    }
    s_arc_len = off + 8;
}

fn internalTcbOpenWrapped(comic: *c.comic_t) c.ra8_err_t {
    return c.comic_open_wrapped(
        comic,
        internalTcbRead,
        null,
        s_arc_len,
        &s_pages,
        tcb_page_cap,
        &s_names,
        s_names.len,
        &s_arena,
        s_arena.len,
        &s_scratch,
        s_scratch.len,
    );
}

fn internalTcbAssertTwoPages(comic: *c.comic_t, kind: c.comic_kind_t) !void {
    try std.testing.expectEqual(kind, c.comic_kind(comic));
    try std.testing.expectEqual(@as(u32, 2), c.comic_page_count(comic));
    var nb: [tcb_name_cap]u8 = @splat(0);
    var nl: u16 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.comic_page_info(comic, 0, &nb, nb.len, &nl, null, null));
    try std.testing.expectEqualStrings("page1.png", nb[0..9]);
    var got: usize = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.comic_page_read(comic, 0, &s_out, s_out.len, &got));
    try std.testing.expectEqual(@as(usize, 8), got);
    try std.testing.expectEqualStrings("PAGE-ONE", s_out[0..8]);
    try std.testing.expectEqual(c.k_ra8_ok, c.comic_page_read(comic, 1, &s_out, s_out.len, &got));
    try std.testing.expectEqual(@as(usize, 8), got);
    try std.testing.expectEqualStrings("PAGE-TWO", s_out[0..8]);
    try std.testing.expectEqual(c.k_ra8_ok, c.comic_close(comic));
}

test "cbt: bare tar comic opens + extracts" {
    s_arc_len = internalTcbBuildTar(&s_arc);
    var comic: c.comic_t = .{};
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.comic_open(&comic, internalTcbRead, null, s_arc_len, &s_pages, tcb_page_cap, &s_names, s_names.len),
    );
    try internalTcbAssertTwoPages(&comic, c.k_comic_kind_cbt);

    @memset(s_arc[0..tcb_non_archive_bytes], tcb_fill_non_archive);
    s_arc_len = tcb_non_archive_bytes;
    try std.testing.expectEqual(
        c.k_ra8_err_not_supported,
        c.comic_open(&comic, internalTcbRead, null, s_arc_len, &s_pages, tcb_page_cap, &s_names, s_names.len),
    );
}

test "cbt: gzip- and xz-wrapped comics open" {
    var comic: c.comic_t = .{};

    const tar_len = internalTcbBuildTar(&s_inner);
    try internalTcbGzipWrap(s_inner[0..tar_len]);
    try std.testing.expectEqual(c.k_ra8_ok, internalTcbOpenWrapped(&comic));
    try internalTcbAssertTwoPages(&comic, c.k_comic_kind_cbt);

    var cbt_len: usize = 0;
    const cbt_ptr = unarch_xz_fx_cbt(&cbt_len);
    @memcpy(s_arc[0..cbt_len], cbt_ptr[0..cbt_len]);
    s_arc_len = cbt_len;
    try std.testing.expectEqual(c.k_ra8_ok, internalTcbOpenWrapped(&comic));
    try internalTcbAssertTwoPages(&comic, c.k_comic_kind_cbt);

    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.comic_open_wrapped(&comic, internalTcbRead, null, s_arc_len, &s_pages, tcb_page_cap, &s_names, s_names.len, &s_arena, s_arena.len, null, 0),
    );

    var zip: MzZipArchive = .{};
    try std.testing.expectEqual(MZ_TRUE, fw_zip_writer_init_heap(&zip, 0, 0));
    try std.testing.expectEqual(MZ_TRUE, fw_zip_writer_add_mem(&zip, "page1.png", "PAGE-ONE", 8, MZ_NO_COMPRESSION));
    var zbuf: ?*anyopaque = null;
    var zlen: usize = 0;
    try std.testing.expectEqual(MZ_TRUE, fw_zip_writer_finalize_heap_archive(&zip, &zbuf, &zlen));
    const zsrc: [*]const u8 = @ptrCast(zbuf.?);
    @memcpy(s_arc[0..zlen], zsrc[0..zlen]);
    s_arc_len = zlen;
    fw_deflate_free(zbuf);
    _ = fw_zip_writer_end(&zip);
    try std.testing.expectEqual(c.k_ra8_ok, internalTcbOpenWrapped(&comic));
    try std.testing.expectEqual(c.k_comic_kind_cbz, c.comic_kind(&comic));
    try std.testing.expectEqual(c.k_ra8_ok, c.comic_close(&comic));
}

fn internalTcbOpenFull(
    comic: ?*c.comic_t,
    read_fn: ?c.comic_read_fn,
    file_len: u64,
    arena: ?[*]u8,
    arena_len: usize,
) c.ra8_err_t {
    return c.comic_open_wrapped(
        comic,
        read_fn,
        null,
        file_len,
        &s_pages,
        tcb_page_cap,
        &s_names,
        s_names.len,
        arena,
        arena_len,
        &s_scratch,
        s_scratch.len,
    );
}

fn internalTcbBombs(comic: *c.comic_t) !void {
    try internalTcbGzipWrap("payload"[0..tcb_payload_len]);
    @memcpy(s_inner[0..s_arc_len], s_arc[0..s_arc_len]);
    try internalTcbGzipWrap(s_inner[0..s_arc_len]);
    try std.testing.expectEqual(c.k_ra8_err_decomp_depth, internalTcbOpenWrapped(comic));
    try std.testing.expectEqual(c.k_comic_kind_none, c.comic_kind(comic));

    var crc_len: usize = 0;
    const crc_ptr = unarch_xz_fx_crc32(&crc_len);
    try internalTcbGzipWrap(crc_ptr[0..crc_len]);
    try std.testing.expectEqual(c.k_ra8_err_decomp_depth, internalTcbOpenWrapped(comic));

    try internalTcbGzipWrap("not an archive at all, promise!!"[0..32]);
    try std.testing.expectEqual(c.k_ra8_err_not_supported, internalTcbOpenWrapped(comic));
}

fn internalTcbArgGuards(comic: *c.comic_t) !void {
    const tar_len = internalTcbBuildTar(&s_inner);
    try internalTcbGzipWrap(s_inner[0..tar_len]);
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        internalTcbOpenFull(null, internalTcbRead, s_arc_len, &s_arena, s_arena.len),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        internalTcbOpenFull(comic, null, s_arc_len, &s_arena, s_arena.len),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        internalTcbOpenFull(comic, internalTcbRead, s_arc_len, null, s_arena.len),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_size,
        internalTcbOpenFull(comic, internalTcbRead, 0, &s_arena, s_arena.len),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_size,
        internalTcbOpenFull(comic, internalTcbRead, s_arc_len, s_arena[1..].ptr, s_arena.len - 1),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_size,
        internalTcbOpenFull(comic, internalTcbRead, s_arc_len, &s_arena, 8),
    );
    try std.testing.expectEqual(
        c.k_ra8_ok,
        internalTcbOpenFull(comic, internalTcbRead, s_arc_len, &s_arena, s_arena.len),
    );
    try std.testing.expectEqual(c.k_ra8_ok, c.comic_close(comic));
}

test "cbt: nesting bombs + wrapped-open guards" {
    var comic: c.comic_t = .{};
    try internalTcbBombs(&comic);
    try internalTcbArgGuards(&comic);
}

test "cbt: open/extract reject a dead tar walker" {
    var comic: c.comic_t = .{};
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.priv_comic_cbt_open(&comic));
    const p: c.comic_page_t = .{};
    var got: usize = 1;
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_state,
        c.priv_comic_cbt_extract(&comic, &p, &s_out, s_out.len, &got),
    );
    try std.testing.expectEqual(@as(usize, 0), got);
}
