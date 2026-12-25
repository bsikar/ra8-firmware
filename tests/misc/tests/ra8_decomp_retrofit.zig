// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/misc/src/test_ra8_decomp_retrofit.c`.

const std = @import("std");
const c = @import("misc_part1_api");

extern fn priv_epub_zip_guard_archive(zip: ?*anyopaque) callconv(.c) c.ra8_err_t;
extern fn priv_epub_zip_guard_entry(st: ?*const anyopaque) callconv(.c) c.ra8_err_t;

const k_td_off_high_pos_av: usize = 7;
const k_td_len_high_pos_av: usize = 6;

const k_zip_cdir_off_comp_size: usize = 20;
const k_zip_cdir_off_uncomp_size: usize = 24;
const k_zip_cdir_hdr_bytes: usize = 46;

const k_rar_off_head_size: usize = 5;
const k_rar_off_pack_size: usize = 7;
const k_rar_off_unp_size: usize = 11;
const k_rar_off_host_os: usize = 15;
const k_rar_off_ftime: usize = 20;
const k_rar_off_unp_ver: usize = 24;
const k_rar_off_method: usize = 25;
const k_rar_off_name_size: usize = 26;
const k_rar_off_attr: usize = 28;
const k_rar_head_type_main: u8 = 0x73;
const k_rar_head_type_file: u8 = 0x74;
const k_rar_method_store: u8 = 0x30;
const k_rar_unp_ver_2_0: u8 = 20;
const k_rar_main_hdr_bytes: u16 = 13;

const k_rar_flag_long: u16 = 0x8000;
const k_stat_comp_size: u64 = 100;
const k_stat_uncomp_size: u64 = 300;

const k_td_arc_cap: usize = 1024 * 1024;
const k_td_flood: u32 = 4097;
const k_td_page_cap: u32 = 8;
const k_td_name_cap: usize = 512;
const k_td_lying_size: u32 = 256 * 1024 * 1024;
const k_td_ratio_size: u32 = 8 * 1024 * 1024;

var s_arc: [k_td_arc_cap]u8 = @splat(0);
var s_arc_len: usize = 0;
var s_pages: [k_td_page_cap]c.comic_page_t = @splat(std.mem.zeroes(c.comic_page_t));
var s_names: [k_td_name_cap]u8 = @splat(0);
var s_book: c.epub_book_t = std.mem.zeroes(c.epub_book_t);

fn internalRead(ctx: ?*anyopaque, off: u64, buf: ?*anyopaque, len: usize) callconv(.c) usize {
    _ = ctx;
    if (off >= s_arc_len or buf == null) {
        return 0;
    }
    const avail: usize = s_arc_len - @as(usize, @intCast(off));
    const n: usize = @min(len, avail);
    const dst: [*]u8 = @ptrCast(buf.?);
    @memcpy(dst[0..n], s_arc[@intCast(off)..][0..n]);
    return n;
}

fn internalComicOpen(comic: *c.comic_t) c.ra8_err_t {
    return c.comic_open(
        comic,
        internalRead,
        null,
        s_arc_len,
        &s_pages,
        k_td_page_cap,
        &s_names,
        @intCast(s_names.len),
    );
}

fn internalBuildZip(n: u32, prefix: u8, suffix: ?[]const u8) !void {
    var zip = std.mem.zeroes(c.mz_zip_archive);
    try std.testing.expectEqual(c.MZ_TRUE, c.fw_zip_writer_init_heap(&zip, 0, 0));
    var name: [32]u8 = @splat(0);
    for (0..n) |idx| {
        const i: u32 = @intCast(idx);
        try std.testing.expect(i <= 9999);
        name[0] = prefix;
        name[1] = '0' + @as(u8, @intCast((i / 1000) % 10));
        name[2] = '0' + @as(u8, @intCast((i / 100) % 10));
        name[3] = '0' + @as(u8, @intCast((i / 10) % 10));
        name[4] = '0' + @as(u8, @intCast(i % 10));
        name[5] = 0;
        if (suffix) |sfx| {
            try std.testing.expect((5 + sfx.len) < name.len);
            @memcpy(name[5..][0..sfx.len], sfx);
            name[5 + sfx.len] = 0;
        }
        try std.testing.expectEqual(
            c.MZ_TRUE,
            c.fw_zip_writer_add_mem(&zip, &name, "x", 1, c.MZ_NO_COMPRESSION),
        );
    }
    var buf: ?*anyopaque = null;
    var blen: usize = 0;
    try std.testing.expectEqual(c.MZ_TRUE, c.fw_zip_writer_finalize_heap_archive(&zip, &buf, &blen));
    try std.testing.expect(blen <= s_arc.len);
    const src: [*]const u8 = @ptrCast(buf.?);
    @memcpy(s_arc[0..blen], src[0..blen]);
    s_arc_len = blen;
    c.fw_deflate_free(buf);
    _ = c.fw_zip_writer_end(&zip);
}

fn internalLieSizes(name: []const u8, comp: u32, uncomp: u32) !void {
    var i: usize = 0;
    while (i + k_zip_cdir_hdr_bytes + name.len <= s_arc_len) : (i += 1) {
        const sig = s_arc[i] == 0x50 and s_arc[i + 1] == 0x4B and s_arc[i + 2] == 0x01 and s_arc[i + 3] == 0x02;
        if (!sig) continue;
        if (!std.mem.eql(u8, s_arc[i + k_zip_cdir_hdr_bytes ..][0..name.len], name)) continue;
        std.mem.writeInt(u32, s_arc[i + k_zip_cdir_off_comp_size ..][0..4], comp, .little);
        std.mem.writeInt(u32, s_arc[i + k_zip_cdir_off_uncomp_size ..][0..4], uncomp, .little);
        return;
    }
    try std.testing.expect(false);
}

fn internalRar4File(out: []u8, name: []const u8, data: []const u8, unp: u32) usize {
    const head: usize = 32 + name.len;
    std.mem.writeInt(u16, out[0..2], 0, .little);
    out[2] = k_rar_head_type_file;
    std.mem.writeInt(u16, out[3..5], k_rar_flag_long, .little);
    std.mem.writeInt(u16, out[k_rar_off_head_size..][0..2], @intCast(head), .little);
    std.mem.writeInt(u32, out[k_rar_off_pack_size..][0..4], @intCast(data.len), .little);
    std.mem.writeInt(u32, out[k_rar_off_unp_size..][0..4], unp, .little);
    out[k_rar_off_host_os] = 0;
    std.mem.writeInt(u32, out[16..20], 0, .little);
    std.mem.writeInt(u32, out[k_rar_off_ftime..][0..4], 0, .little);
    out[k_rar_off_unp_ver] = k_rar_unp_ver_2_0;
    out[k_rar_off_method] = k_rar_method_store;
    std.mem.writeInt(u16, out[k_rar_off_name_size..][0..2], @intCast(name.len), .little);
    std.mem.writeInt(u32, out[k_rar_off_attr..][0..4], 0, .little);
    @memcpy(out[32..][0..name.len], name);
    if (data.len > 0) {
        @memcpy(out[head..][0..data.len], data);
    }
    return head + data.len;
}

fn internalBuildRar4(nfiles: u32, name: []const u8, unp_override: u32) void {
    const k_sig = [_]u8{ 0x52, 0x61, 0x72, 0x21, 0x1A, 0x07, 0x00 };
    var p: usize = 0;
    @memcpy(s_arc[p..][0..k_sig.len], &k_sig);
    p += k_sig.len;
    std.mem.writeInt(u16, s_arc[p..][0..2], 0, .little);
    s_arc[p + 2] = k_rar_head_type_main;
    std.mem.writeInt(u16, s_arc[p + 3 ..][0..2], 0, .little);
    std.mem.writeInt(u16, s_arc[p + k_rar_off_head_size ..][0..2], k_rar_main_hdr_bytes, .little);
    @memset(s_arc[p + k_td_off_high_pos_av ..][0..k_td_len_high_pos_av], 0);
    p += k_rar_main_hdr_bytes;
    const data = [_]u8{ 1, 2, 3, 4 };
    for (0..nfiles) |_| {
        const unp: u32 = if (unp_override != 0) unp_override else @intCast(data.len);
        p += internalRar4File(s_arc[p..], name, &data, unp);
    }
    s_arc_len = p;
}

test "retrofit: epub ZIP guard units" {
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, priv_epub_zip_guard_archive(null));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, priv_epub_zip_guard_entry(null));

    var st = std.mem.zeroes(c.mz_zip_archive_file_stat);
    st.m_comp_size = k_stat_comp_size;
    st.m_uncomp_size = k_stat_uncomp_size;
    try std.testing.expectEqual(c.k_ra8_ok, priv_epub_zip_guard_entry(&st));

    st.m_uncomp_size = k_td_lying_size;
    try std.testing.expectEqual(c.k_ra8_err_decomp_output_cap, priv_epub_zip_guard_entry(&st));

    st.m_comp_size = 16;
    st.m_uncomp_size = k_td_ratio_size;
    try std.testing.expectEqual(c.k_ra8_err_decomp_ratio, priv_epub_zip_guard_entry(&st));

    try internalBuildZip(4, 'e', null);
    var zip = std.mem.zeroes(c.mz_zip_archive);
    try std.testing.expectEqual(c.MZ_TRUE, c.fw_zip_reader_init_mem(&zip, &s_arc, s_arc_len, 0));
    try std.testing.expectEqual(c.k_ra8_ok, priv_epub_zip_guard_archive(&zip));
    _ = c.fw_zip_reader_end(&zip);
}

test "retrofit: epub open rejects entry flood" {
    try internalBuildZip(k_td_flood, 'e', null);
    s_book = std.mem.zeroes(c.epub_book_t);
    const mem: c.epub_mem_media_t = .{ .data = &s_arc, .size = s_arc_len };
    try std.testing.expectEqual(c.k_ra8_err_decomp_entries, c.epub_open(&mem, null, &s_book));
}

test "retrofit: CBZ flood + lying sizes rejected" {
    var comic = std.mem.zeroes(c.comic_t);

    try internalBuildZip(k_td_flood, 'e', null);
    try std.testing.expectEqual(c.k_ra8_err_decomp_entries, internalComicOpen(&comic));
    try std.testing.expectEqual(c.k_comic_kind_none, c.comic_kind(&comic));

    try internalBuildZip(3, 'p', ".png");
    try internalLieSizes("p0001.png", 1, k_td_lying_size);
    try std.testing.expectEqual(c.k_ra8_err_decomp_output_cap, internalComicOpen(&comic));

    try internalBuildZip(3, 'p', ".png");
    try internalLieSizes("p0002.png", 16, k_td_ratio_size);
    try std.testing.expectEqual(c.k_ra8_err_decomp_ratio, internalComicOpen(&comic));

    try internalBuildZip(3, 'p', ".png");
    try std.testing.expectEqual(c.k_ra8_ok, internalComicOpen(&comic));
    try std.testing.expectEqual(@as(u32, 3), c.comic_page_count(&comic));
    try std.testing.expectEqual(c.k_ra8_ok, c.comic_close(&comic));
}

test "retrofit: CBR flood + lying sizes rejected" {
    var comic = std.mem.zeroes(c.comic_t);

    internalBuildRar4(k_td_flood, "x.bin", 0);
    try std.testing.expectEqual(c.k_ra8_err_decomp_entries, internalComicOpen(&comic));

    internalBuildRar4(1, "x.png", k_td_lying_size);
    try std.testing.expectEqual(c.k_ra8_err_decomp_output_cap, internalComicOpen(&comic));

    internalBuildRar4(1, "x.png", k_td_ratio_size);
    try std.testing.expectEqual(c.k_ra8_err_decomp_ratio, internalComicOpen(&comic));

    internalBuildRar4(2, "x.png", 0);
    try std.testing.expectEqual(c.k_ra8_ok, internalComicOpen(&comic));
    try std.testing.expectEqual(@as(u32, 2), c.comic_page_count(&comic));
    try std.testing.expectEqual(c.k_ra8_ok, c.comic_close(&comic));
}
