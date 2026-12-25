//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Tests for the clean-room streaming tar walker (`test_unarch_tar.c`).

const std = @import("std");
const testing = std.testing;
const fw_core = @import("fw_core");
const unarch = @import("fw_unarch");
const ua = unarch.c_abi;

const k_t_b256_positive: u8 = 0x80;
const k_t_b256_negative: u8 = 0xC0;
const k_t_b256_payload: u8 = 0x81;
const k_t_corrupt_mask: u8 = 0xFF;
const k_t_num_overlong: u16 = 24;
const k_t_b256_hi_byte: u16 = 10;
const k_t_b256_lo_byte: u16 = 11;
const k_t_nonzero_off: u16 = 300;
const k_t_pax_flood: u32 = 5;
const k_t_pax_oversize: u32 = 4096;
const k_t_member_len: u32 = 600;
const k_t_truncate_by: u32 = 700;
const k_t_size_lie: u32 = 100000;
const k_unarch_tar_tb_octal_0644: u16 = 0o644;
const k_tt_tar_block: u16 = 512;
const k_tt_end_marker_bytes: u16 = 1024;
const k_tt_off_name: u16 = 0;
const k_tt_len_name: u16 = 100;
const k_tt_off_mode: u16 = 100;
const k_tt_off_uid: u16 = 108;
const k_tt_off_gid: u16 = 116;
const k_tt_len_id: u16 = 8;
const k_tt_off_size: u16 = 124;
const k_tt_len_size: u16 = 12;
const k_tt_off_mtime: u16 = 136;
const k_tt_off_chksum: u16 = 148;
const k_tt_len_chksum: u16 = 8;
const k_tt_chksum_digits: u16 = 7;
const k_tt_off_chksum_pad: u16 = 155;
const k_tt_off_type: u16 = 156;
const k_tt_off_magic: u16 = 257;
const k_tt_off_magic_nul: u16 = 262;
const k_tt_off_version: u16 = 263;
const k_tt_off_prefix: u16 = 345;
const k_tt_len_prefix: u16 = 155;
const k_tt_arc_cap: u32 = 64 * 1024;
const k_tt_name_cap: u32 = 128;
const k_tt_out_cap: u32 = 4096;

var s_arc: [k_tt_arc_cap]u8 = @splat(0);
var s_arc_len: usize = 0;
var s_out: [k_tt_out_cap]u8 = @splat(0);
var s_name: [k_tt_name_cap]u8 = @splat(0);

fn internalTbOctal(f: [*]u8, len: usize, v: u64) void {
    @memset(f[0..len], 0);
    var remaining = v;
    var i: usize = len - 2;
    f[i + 1] = 0;
    while (true) {
        f[i] = @intCast('0' + (remaining % 8));
        remaining /= 8;
        if (i == 0) break;
        i -= 1;
    }
}

fn internal_tb_finish(block: [*]u8) void {
    @memset(block[k_tt_off_chksum..][0..k_tt_len_chksum], ' ');
    var sum: u32 = 0;
    for (0..k_tt_tar_block) |i| sum += block[i];
    internalTbOctal(block + k_tt_off_chksum, k_tt_chksum_digits, sum);
    block[k_tt_off_chksum_pad] = ' ';
}

fn internalTbCopyCStr(dst: []u8, src: [*:0]const u8) void {
    const s = std.mem.span(src);
    const n = @min(s.len, dst.len);
    @memcpy(dst[0..n], s[0..n]);
}

fn internal_tb_header(block: [*]u8, name: [*:0]const u8, prefix: ?[*:0]const u8, typ: u8, dsize: u64) void {
    @memset(block[0..k_tt_tar_block], 0);
    internalTbCopyCStr(block[k_tt_off_name..][0..k_tt_len_name], name);
    internalTbOctal(block + k_tt_off_mode, k_tt_len_id, k_unarch_tar_tb_octal_0644);
    internalTbOctal(block + k_tt_off_uid, k_tt_len_id, 0);
    internalTbOctal(block + k_tt_off_gid, k_tt_len_id, 0);
    internalTbOctal(block + k_tt_off_size, k_tt_len_size, dsize);
    internalTbOctal(block + k_tt_off_mtime, k_tt_len_size, 0);
    block[k_tt_off_type] = typ;
    @memcpy(block[k_tt_off_magic..][0..5], "ustar");
    block[k_tt_off_magic_nul] = 0;
    @memcpy(block[k_tt_off_version..][0..2], "00");
    if (prefix) |pfx| {
        internalTbCopyCStr(block[k_tt_off_prefix..][0..k_tt_len_prefix], pfx);
    }
    internal_tb_finish(block);
}

fn internal_tb_add(off: usize, name: [*:0]const u8, prefix: ?[*:0]const u8, typ: u8, data: ?[*]const u8, dsize: usize) usize {
    var cursor = off;
    internal_tb_header(s_arc[cursor..].ptr, name, prefix, typ, dsize);
    cursor += k_tt_tar_block;
    if (dsize > 0) {
        @memcpy(s_arc[cursor..][0..dsize], data.?[0..dsize]);
        const padded = ((dsize + 511) / 512) * 512;
        @memset(s_arc[cursor + dsize ..][0 .. padded - dsize], 0);
        cursor += padded;
    }
    return cursor;
}

fn internal_tb_end(off: usize) usize {
    @memset(s_arc[off..][0..k_tt_end_marker_bytes], 0);
    return off + k_tt_end_marker_bytes;
}

fn internal_tt_open(t: *unarch.Tar, mem: *unarch.Mem, lim: ?*const fw_core.decomp.Limits) u16 {
    mem.base = &s_arc;
    mem.len = s_arc_len;
    return ua.unarch_tar_open(t, ua.unarch_mem_read, mem, @intCast(s_arc_len), lim);
}

fn charsEqual(left: [*]const u8, right: []const u8) bool {
    return std.mem.eql(u8, left[0..right.len], right);
}

fn bytesEqualText(bytes: [*]const u8, text: []const u8) bool {
    return std.mem.eql(u8, bytes[0..text.len], text);
}

test "tar: numeric field parser" {
    var v: u64 = 0;
    try testing.expectEqual(@as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_err_null_ptr), ua.priv_unarch_tar_num(null, 8, &v));
    const f_ok = "00000000644\x00";
    try testing.expectEqual(@as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_err_null_ptr), ua.priv_unarch_tar_num(f_ok, f_ok.len, null));
    try testing.expectEqual(@as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_err_validation_failed), ua.priv_unarch_tar_num(f_ok, 0, &v));

    try testing.expectEqual(@as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_ok), ua.priv_unarch_tar_num(f_ok, f_ok.len, &v));
    try testing.expectEqual(@as(u64, 0o644), v);
    const f_full = [3]u8{ '6', '4', '4' };
    try testing.expectEqual(@as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_ok), ua.priv_unarch_tar_num(&f_full, f_full.len, &v));
    try testing.expectEqual(@as(u64, 0o644), v);
    const f_sp = "     644   \x00";
    try testing.expectEqual(@as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_ok), ua.priv_unarch_tar_num(f_sp, f_sp.len, &v));
    try testing.expectEqual(@as(u64, 0o644), v);
    const f_empty = "        \x00";
    try testing.expectEqual(@as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_err_validation_failed), ua.priv_unarch_tar_num(f_empty, 8, &v));
    const f_bad8 = "00000000648\x00";
    try testing.expectEqual(@as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_err_validation_failed), ua.priv_unarch_tar_num(f_bad8, f_bad8.len, &v));
    const f_alpha = "0000000064a\x00";
    try testing.expectEqual(@as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_err_validation_failed), ua.priv_unarch_tar_num(f_alpha, f_alpha.len, &v));
    var f_over: [k_t_num_overlong]u8 = @splat('7');
    try testing.expectEqual(@as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_err_validation_failed), ua.priv_unarch_tar_num(&f_over, f_over.len, &v));

    var f_b256: [k_tt_len_size]u8 = @splat(0);
    f_b256[0] = k_t_b256_positive;
    f_b256[k_t_b256_hi_byte] = 0x01;
    f_b256[k_t_b256_lo_byte] = 0x02;
    try testing.expectEqual(@as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_ok), ua.priv_unarch_tar_num(&f_b256, f_b256.len, &v));
    try testing.expectEqual(@as(u64, 0x0102), v);
    var f_neg: [k_tt_len_size]u8 = @splat(0);
    f_neg[0] = k_t_b256_negative;
    try testing.expectEqual(@as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_err_validation_failed), ua.priv_unarch_tar_num(&f_neg, f_neg.len, &v));
    var f_pay: [k_tt_len_size]u8 = @splat(0);
    f_pay[0] = k_t_b256_payload;
    try testing.expectEqual(@as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_err_validation_failed), ua.priv_unarch_tar_num(&f_pay, f_pay.len, &v));
    var f_high: [k_tt_len_size]u8 = @splat(0);
    f_high[0] = k_t_b256_positive;
    f_high[2] = 0x01;
    try testing.expectEqual(@as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_err_validation_failed), ua.priv_unarch_tar_num(&f_high, f_high.len, &v));
}

test "tar: block primitives" {
    var block: [k_tt_tar_block]u8 = @splat(0);
    try testing.expect(ua.priv_unarch_tar_block_zero(&block));
    block[k_t_nonzero_off] = 1;
    try testing.expect(!ua.priv_unarch_tar_block_zero(&block));

    internal_tb_header(&block, "a.png", null, '0', 4);
    try testing.expect(ua.priv_unarch_tar_checksum_ok(&block));
    try testing.expect(ua.priv_unarch_tar_magic_ok(&block));
    block[0] ^= k_t_corrupt_mask;
    try testing.expect(!ua.priv_unarch_tar_checksum_ok(&block));
    block[0] ^= k_t_corrupt_mask;
    @memset(block[k_tt_off_chksum..][0..k_tt_len_chksum], 0);
    try testing.expect(!ua.priv_unarch_tar_checksum_ok(&block));

    internal_tb_header(&block, "a.png", null, '0', 4);
    block[k_tt_off_magic_nul] = ' ';
    try testing.expect(ua.priv_unarch_tar_magic_ok(&block));
    block[k_tt_off_magic_nul] = 'X';
    try testing.expect(!ua.priv_unarch_tar_magic_ok(&block));
    block[k_tt_off_magic] = 'v';
    try testing.expect(!ua.priv_unarch_tar_magic_ok(&block));

    try testing.expectEqual(unarch.k_ra8_tar_type_file, ua.priv_unarch_tar_classify('0'));
    try testing.expectEqual(unarch.k_ra8_tar_type_file, ua.priv_unarch_tar_classify(0));
    try testing.expectEqual(unarch.k_ra8_tar_type_dir, ua.priv_unarch_tar_classify('5'));
    try testing.expectEqual(unarch.k_ra8_tar_type_pax, ua.priv_unarch_tar_classify('x'));
    try testing.expectEqual(unarch.k_ra8_tar_type_meta, ua.priv_unarch_tar_classify('g'));
    try testing.expectEqual(unarch.k_ra8_tar_type_meta, ua.priv_unarch_tar_classify('K'));
    try testing.expectEqual(unarch.k_ra8_tar_type_longname, ua.priv_unarch_tar_classify('L'));
    try testing.expectEqual(unarch.k_ra8_tar_type_other, ua.priv_unarch_tar_classify('2'));
}

test "tar: full-width name field MC/DC" {
    var full_name: [k_tt_len_name + 1]u8 = @splat('n');
    full_name[k_tt_len_name] = 0;
    const member_end = internal_tb_add(0, @ptrCast(&full_name), null, '0', null, 0);
    s_arc_len = internal_tb_end(member_end);
    var t: unarch.Tar = undefined;
    var mem: unarch.Mem = undefined;
    try testing.expectEqual(@as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_ok), internal_tt_open(&t, &mem, null));
    var entry: unarch.TarEntry = undefined;
    try testing.expectEqual(@as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_ok), ua.unarch_tar_next(&t, 0, &s_name, s_name.len, &entry));
    try testing.expectEqual(@as(u16, k_tt_len_name), entry.name_len);
}

fn tpxExpectBad(d: []const u8) !void {
    var nlen: u16 = 0;
    var hpath = false;
    var sz: u64 = 0;
    var hsize = false;
    var nb: [32]u8 = @splat(0);
    try testing.expectEqual(
        @as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_err_validation_failed),
        ua.priv_unarch_tar_pax_parse(d.ptr, d.len, &nb, 32, &nlen, &hpath, &sz, &hsize),
    );
}

fn tpxMalformed() !void {
    try tpxExpectBad(" path=x\n");
    try tpxExpectBad("15path=x/y.png\n");
    try tpxExpectBad("123456");
    try tpxExpectBad("12345678 a=b\n");
    try tpxExpectBad("2 a=b\n");
    try tpxExpectBad("99 path=x\n");
    try tpxExpectBad("9 path=xy");
    try tpxExpectBad("8 pathx\n");
    try tpxExpectBad("12 size=12x\n");
    try tpxExpectBad("8 size=\n");
    try tpxExpectBad("29 size=99999999999999999999\n");
}

test "tar: pax record parser" {
    var nlen: u16 = 0;
    var hpath = false;
    var sz: u64 = 0;
    var hsize = false;
    var nb: [32]u8 = @splat(0);

    try testing.expectEqual(
        @as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_err_null_ptr),
        ua.priv_unarch_tar_pax_parse(null, 4, &nb, 32, &nlen, &hpath, &sz, &hsize),
    );
    const d_ok = "16 path=x/y.png\n13 size=1234\n15 abcd=ignore\n16 mtime=123456\n";
    try testing.expectEqual(
        @as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_err_null_ptr),
        ua.priv_unarch_tar_pax_parse(d_ok, d_ok.len, null, 32, &nlen, &hpath, &sz, &hsize),
    );
    try testing.expectEqual(
        @as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_ok),
        ua.priv_unarch_tar_pax_parse(d_ok, d_ok.len, &nb, 32, &nlen, &hpath, &sz, &hsize),
    );
    try testing.expect(hpath);
    try testing.expectEqual(@as(u16, 7), nlen);
    try testing.expect(charsEqual(&nb, "x/y.png"));
    try testing.expect(hsize);
    try testing.expectEqual(@as(u64, 1234), sz);

    nlen = 0;
    hpath = false;
    try testing.expectEqual(
        @as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_ok),
        ua.priv_unarch_tar_pax_parse(d_ok, d_ok.len, &nb, 3, &nlen, &hpath, &sz, &hsize),
    );
    try testing.expectEqual(@as(u16, 3), nlen);

    try tpxMalformed();
}

const s_honest_d1 = "PAGE-ONE-BYTES";
const s_honest_d2 = "page two content, longer than one";
const s_honest_d3 = "pax-sized";
const s_honest_lname = "a-very/long/nested/path/page0001.png";

fn tbBuildHonestArchive() void {
    const honest_pax = "22 path=pax/page2.png\n10 size=9\n";
    var off: usize = 0;
    off = internal_tb_add(off, "dir/", null, '5', null, 0);
    off = internal_tb_add(off, "b.png", "vol1/ch1", '0', s_honest_d1.ptr, s_honest_d1.len);
    off = internal_tb_add(off, "ignored", null, 'L', s_honest_lname.ptr, s_honest_lname.len + 1);
    off = internal_tb_add(off, "short", null, '0', s_honest_d2.ptr, s_honest_d2.len);
    off = internal_tb_add(off, "ignored2", null, 'x', honest_pax.ptr, honest_pax.len);
    off = internal_tb_add(off, "hdrname", null, '0', s_honest_d3.ptr, s_honest_d3.len);
    off = internal_tb_add(off, "link", null, '2', null, 0);
    off = internal_tb_end(off);
    s_arc_len = off;
}

fn tarWalkTail(t: *unarch.Tar, e: *unarch.TarEntry, d3: []const u8) !void {
    var got: usize = 0;
    try testing.expectEqual(@as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_ok), ua.unarch_tar_next(t, e.next_off, &s_name, s_name.len, e));
    try testing.expectEqual(@as(u8, 1), e.is_file);
    try testing.expect(charsEqual(&s_name, "pax/page2.png"));
    try testing.expectEqual(@as(u64, d3.len), e.size);
    try testing.expectEqual(@as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_ok), ua.unarch_tar_read(t, e, &s_out, s_out.len, &got));
    try testing.expect(bytesEqualText(&s_out, d3[0..got]));
    try testing.expectEqual(@as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_ok), ua.unarch_tar_next(t, e.next_off, &s_name, s_name.len, e));
    try testing.expectEqual(@as(u8, 0), e.is_file);
    try testing.expectEqual(@as(u8, 0), e.is_dir);
    try testing.expectEqual(@as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_err_not_found), ua.unarch_tar_next(t, e.next_off, &s_name, s_name.len, e));
}

test "tar: honest archive walk + extract" {
    tbBuildHonestArchive();

    var t: unarch.Tar = std.mem.zeroes(unarch.Tar);
    var mem: unarch.Mem = std.mem.zeroes(unarch.Mem);
    try testing.expectEqual(@as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_ok), internal_tt_open(&t, &mem, null));

    var e: unarch.TarEntry = std.mem.zeroes(unarch.TarEntry);
    try testing.expectEqual(@as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_ok), ua.unarch_tar_next(&t, 0, &s_name, s_name.len, &e));
    try testing.expectEqual(@as(u8, 1), e.is_dir);
    try testing.expectEqual(@as(u8, 0), e.is_file);
    try testing.expectEqual(@as(u16, 4), e.name_len);
    try testing.expect(charsEqual(&s_name, "dir/"));

    try testing.expectEqual(@as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_ok), ua.unarch_tar_next(&t, e.next_off, &s_name, s_name.len, &e));
    try testing.expectEqual(@as(u8, 1), e.is_file);
    try testing.expect(charsEqual(&s_name, "vol1/ch1/b.png"));
    try testing.expectEqual(@as(u64, s_honest_d1.len), e.size);
    var got: usize = 0;
    try testing.expectEqual(@as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_ok), ua.unarch_tar_read(&t, &e, &s_out, s_out.len, &got));
    try testing.expectEqual(s_honest_d1.len, got);
    try testing.expect(bytesEqualText(&s_out, s_honest_d1[0..got]));

    try testing.expectEqual(@as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_ok), ua.unarch_tar_next(&t, e.next_off, &s_name, s_name.len, &e));
    try testing.expectEqual(@as(u8, 1), e.is_file);
    try testing.expectEqual(@as(u16, s_honest_lname.len), e.name_len);
    try testing.expect(charsEqual(&s_name, s_honest_lname[0..e.name_len]));
    try testing.expectEqual(@as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_ok), ua.unarch_tar_read(&t, &e, &s_out, s_out.len, &got));
    try testing.expect(bytesEqualText(&s_out, s_honest_d2[0..got]));
    try tarWalkTail(&t, &e, s_honest_d3);
}

test "tar: probe + open guards" {
    s_arc_len = internal_tb_end(0);
    try testing.expect(!ua.unarch_tar_probe(null, 512));
    try testing.expect(!ua.unarch_tar_probe(&s_arc, 511));
    try testing.expect(!ua.unarch_tar_probe(&s_arc, 512));
    var good: [k_tt_tar_block]u8 = @splat(0);
    internal_tb_header(&good, "x.png", null, '0', 0);
    try testing.expect(ua.unarch_tar_probe(&good, good.len));
    good[k_tt_off_magic_nul] = 'X';
    try testing.expect(!ua.unarch_tar_probe(&good, good.len));

    var t: unarch.Tar = std.mem.zeroes(unarch.Tar);
    var mem: unarch.Mem = .{ .base = &s_arc, .len = s_arc_len };
    try testing.expectEqual(@as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_err_null_ptr), ua.unarch_tar_open(null, ua.unarch_mem_read, &mem, 1024, null));
    try testing.expectEqual(@as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_err_null_ptr), ua.unarch_tar_open(&t, null, &mem, 1024, null));
    try testing.expectEqual(@as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_err_invalid_size), ua.unarch_tar_open(&t, ua.unarch_mem_read, &mem, 511, null));
    var bad = fw_core.decomp.defaultLimits();
    bad.max_entries = 0;
    try testing.expectEqual(@as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_err_invalid_arg), ua.unarch_tar_open(&t, ua.unarch_mem_read, &mem, 1024, &bad));
    try testing.expectEqual(
        @as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_err_not_supported),
        ua.unarch_tar_open(&t, ua.unarch_mem_read, &mem, @intCast(s_arc_len), null),
    );
    mem.len = k_tt_len_name;
    try testing.expectEqual(
        @as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_err_invalid_size),
        ua.unarch_tar_open(&t, ua.unarch_mem_read, &mem, 1024, null),
    );

    var e: unarch.TarEntry = std.mem.zeroes(unarch.TarEntry);
    try testing.expectEqual(@as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_err_invalid_state), ua.unarch_tar_next(&t, 0, &s_name, s_name.len, &e));
    var got: usize = 0;
    try testing.expectEqual(@as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_err_invalid_state), ua.unarch_tar_read(&t, &e, &s_out, s_out.len, &got));
    try testing.expectEqual(@as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_err_null_ptr), ua.unarch_tar_next(null, 0, &s_name, s_name.len, &e));
}

fn tarHostilePaxFloods(
    t: *unarch.Tar,
    mem: *unarch.Mem,
    e: *unarch.TarEntry,
    data: []const u8,
) !void {
    const paxr = "11 size=5\n";
    var off: usize = 0;
    for (0..k_t_pax_flood) |_| {
        off = internal_tb_add(off, "x", null, 'x', paxr.ptr, paxr.len);
    }
    off = internal_tb_add(off, "a.png", null, '0', data.ptr, data.len);
    s_arc_len = internal_tb_end(off);
    try testing.expectEqual(@as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_ok), internal_tt_open(t, mem, null));
    try testing.expectEqual(@as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_err_validation_failed), ua.unarch_tar_next(t, 0, &s_name, s_name.len, e));

    var big: [k_t_pax_oversize]u8 = @splat('a');
    off = internal_tb_add(0, "x", null, 'x', &big, big.len);
    off = internal_tb_add(off, "a.png", null, '0', data.ptr, data.len);
    s_arc_len = internal_tb_end(off);
    try testing.expectEqual(@as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_ok), internal_tt_open(t, mem, null));
    try testing.expectEqual(@as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_err_validation_failed), ua.unarch_tar_next(t, 0, &s_name, s_name.len, e));

    const paxbad = "99 path=x\n";
    off = internal_tb_add(0, "x", null, 'x', paxbad.ptr, paxbad.len);
    off = internal_tb_add(off, "a.png", null, '0', data.ptr, data.len);
    s_arc_len = internal_tb_end(off);
    try testing.expectEqual(@as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_ok), internal_tt_open(t, mem, null));
    try testing.expectEqual(@as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_err_validation_failed), ua.unarch_tar_next(t, 0, &s_name, s_name.len, e));

    s_arc_len = internal_tb_add(0, "a.png", null, '0', data.ptr, data.len);
    try testing.expectEqual(@as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_ok), internal_tt_open(t, mem, null));
    try testing.expectEqual(@as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_ok), ua.unarch_tar_next(t, 0, &s_name, s_name.len, e));
    try testing.expectEqual(@as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_err_not_found), ua.unarch_tar_next(t, e.next_off, &s_name, s_name.len, e));
}

test "tar: hostile headers rejected" {
    const data = "0123456789";
    var t: unarch.Tar = std.mem.zeroes(unarch.Tar);
    var mem: unarch.Mem = std.mem.zeroes(unarch.Mem);
    var e: unarch.TarEntry = std.mem.zeroes(unarch.TarEntry);

    var off = internal_tb_add(0, "a.png", null, '0', data.ptr, data.len);
    const second = off;
    off = internal_tb_add(off, "b.png", null, '0', data.ptr, data.len);
    s_arc_len = internal_tb_end(off);
    s_arc[second] ^= k_t_corrupt_mask;
    try testing.expectEqual(@as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_ok), internal_tt_open(&t, &mem, null));
    try testing.expectEqual(@as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_ok), ua.unarch_tar_next(&t, 0, &s_name, s_name.len, &e));
    try testing.expectEqual(@as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_err_validation_failed), ua.unarch_tar_next(&t, e.next_off, &s_name, s_name.len, &e));

    s_arc_len = internal_tb_add(0, "a.png", null, '0', data.ptr, data.len);
    internal_tb_header(&s_arc, "a.png", null, '0', k_t_size_lie);
    try testing.expectEqual(@as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_ok), internal_tt_open(&t, &mem, null));
    try testing.expectEqual(@as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_err_validation_failed), ua.unarch_tar_next(&t, 0, &s_name, s_name.len, &e));

    var big_member: [k_t_member_len]u8 = @splat('m');
    s_arc_len = internal_tb_add(0, "a.png", null, '0', &big_member, big_member.len);
    s_arc_len -= k_t_truncate_by;
    try testing.expectEqual(@as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_ok), internal_tt_open(&t, &mem, null));
    try testing.expectEqual(@as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_err_validation_failed), ua.unarch_tar_next(&t, 0, &s_name, s_name.len, &e));

    try tarHostilePaxFloods(&t, &mem, &e, data);
}

test "tar: policy bounds fire" {
    const data = "0123456789";
    var off: usize = 0;
    for (0..4) |_| {
        off = internal_tb_add(off, "p.png", null, '0', data.ptr, data.len);
    }
    s_arc_len = internal_tb_end(off);

    var t: unarch.Tar = std.mem.zeroes(unarch.Tar);
    var mem: unarch.Mem = std.mem.zeroes(unarch.Mem);
    var e: unarch.TarEntry = std.mem.zeroes(unarch.TarEntry);

    var lim = fw_core.decomp.defaultLimits();
    lim.max_entries = 2;
    try testing.expectEqual(@as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_ok), internal_tt_open(&t, &mem, &lim));
    try testing.expectEqual(@as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_ok), ua.unarch_tar_next(&t, 0, &s_name, s_name.len, &e));
    try testing.expectEqual(@as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_ok), ua.unarch_tar_next(&t, e.next_off, &s_name, s_name.len, &e));
    try testing.expectEqual(@as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_err_decomp_entries), ua.unarch_tar_next(&t, e.next_off, &s_name, s_name.len, &e));

    lim = fw_core.decomp.defaultLimits();
    lim.max_iterations = 2;
    try testing.expectEqual(@as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_ok), internal_tt_open(&t, &mem, &lim));
    try testing.expectEqual(@as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_ok), ua.unarch_tar_next(&t, 0, &s_name, s_name.len, &e));
    try testing.expectEqual(@as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_ok), ua.unarch_tar_next(&t, e.next_off, &s_name, s_name.len, &e));
    try testing.expectEqual(@as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_err_decomp_iterations), ua.unarch_tar_next(&t, e.next_off, &s_name, s_name.len, &e));

    lim = fw_core.decomp.defaultLimits();
    lim.max_output_bytes = 4;
    try testing.expectEqual(@as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_ok), internal_tt_open(&t, &mem, &lim));
    try testing.expectEqual(@as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_err_decomp_output_cap), ua.unarch_tar_next(&t, 0, &s_name, s_name.len, &e));
}

test "tar: extractor guards" {
    const data = "0123456789";
    var off = internal_tb_add(0, "dir/", null, '5', null, 0);
    off = internal_tb_add(off, "a.png", null, '0', data.ptr, data.len);
    off = internal_tb_add(off, "empty.png", null, '0', null, 0);
    s_arc_len = internal_tb_end(off);

    var t: unarch.Tar = std.mem.zeroes(unarch.Tar);
    var mem: unarch.Mem = std.mem.zeroes(unarch.Mem);
    try testing.expectEqual(@as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_ok), internal_tt_open(&t, &mem, null));
    var dir: unarch.TarEntry = std.mem.zeroes(unarch.TarEntry);
    try testing.expectEqual(@as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_ok), ua.unarch_tar_next(&t, 0, &s_name, s_name.len, &dir));
    var file: unarch.TarEntry = std.mem.zeroes(unarch.TarEntry);
    try testing.expectEqual(@as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_ok), ua.unarch_tar_next(&t, dir.next_off, &s_name, s_name.len, &file));
    var empty: unarch.TarEntry = std.mem.zeroes(unarch.TarEntry);
    try testing.expectEqual(@as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_ok), ua.unarch_tar_next(&t, file.next_off, &s_name, s_name.len, &empty));

    var got: usize = 1;
    try testing.expectEqual(@as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_err_null_ptr), ua.unarch_tar_read(null, &file, &s_out, s_out.len, &got));
    try testing.expectEqual(@as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_err_null_ptr), ua.unarch_tar_read(&t, null, &s_out, s_out.len, &got));
    try testing.expectEqual(@as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_err_null_ptr), ua.unarch_tar_read(&t, &file, null, s_out.len, &got));
    try testing.expectEqual(@as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_err_null_ptr), ua.unarch_tar_read(&t, &file, &s_out, s_out.len, null));
    try testing.expectEqual(@as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_err_not_supported), ua.unarch_tar_read(&t, &dir, &s_out, s_out.len, &got));
    try testing.expectEqual(@as(usize, 0), got);
    try testing.expectEqual(@as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_err_no_mem), ua.unarch_tar_read(&t, &file, &s_out, 4, &got));

    var forged = file;
    forged.data_off = @as(u64, s_arc_len) + k_tt_tar_block;
    try testing.expectEqual(@as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_err_invalid_size), ua.unarch_tar_read(&t, &forged, &s_out, s_out.len, &got));
    forged = file;
    forged.size = @intCast(s_arc_len);
    try testing.expectEqual(
        @as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_err_invalid_size),
        ua.unarch_tar_read(&t, &forged, &s_out, @as(usize, @intCast(forged.size)) + 1, &got),
    );

    try testing.expectEqual(@as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_ok), ua.unarch_tar_read(&t, &empty, &s_out, s_out.len, &got));
    try testing.expectEqual(@as(usize, 0), got);

    try testing.expectEqual(@as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_ok), ua.unarch_tar_read(&t, &file, &s_out, s_out.len, &got));
    try testing.expectEqual(data.len, got);
    try testing.expect(bytesEqualText(&s_out, data[0..got]));

    mem.len = @as(usize, @intCast(file.data_off)) + 2;
    try testing.expectEqual(@as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_err_invalid_size), ua.unarch_tar_read(&t, &file, &s_out, s_out.len, &got));
    try testing.expectEqual(@as(usize, 0), got);
}

test "tar: base-256 size + old-GNU magic" {
    const data = "binary-size-member";
    const off = internal_tb_add(0, "b256.png", null, '0', data.ptr, data.len);
    @memset(s_arc[k_tt_off_size..][0..k_tt_len_size], 0);
    s_arc[k_tt_off_size] = k_t_b256_positive;
    s_arc[k_tt_off_size + k_tt_len_size - 1] = @intCast(data.len);
    s_arc[k_tt_off_magic_nul] = ' ';
    s_arc[k_tt_off_version] = ' ';
    s_arc[k_tt_off_version + 1] = 0;
    internal_tb_finish(&s_arc);
    s_arc_len = internal_tb_end(off);

    var t: unarch.Tar = std.mem.zeroes(unarch.Tar);
    var mem: unarch.Mem = std.mem.zeroes(unarch.Mem);
    try testing.expectEqual(@as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_ok), internal_tt_open(&t, &mem, null));
    var e: unarch.TarEntry = std.mem.zeroes(unarch.TarEntry);
    try testing.expectEqual(@as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_ok), ua.unarch_tar_next(&t, 0, &s_name, s_name.len, &e));
    try testing.expectEqual(@as(u64, data.len), e.size);
    var got: usize = 0;
    try testing.expectEqual(@as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_ok), ua.unarch_tar_read(&t, &e, &s_out, s_out.len, &got));
    try testing.expect(bytesEqualText(&s_out, data[0..got]));
}

test "tar: untrusted member names are returned unjudged" {
    const hostile = [_][:0]const u8{
        "../../../../apps/shared_libs/etc/passwd",
        "/absolute/evil.png",
        "sub/dir/page.png",
    };
    const data = "x";
    for (hostile) |h| {
        const end = internal_tb_add(0, h.ptr, null, '0', data.ptr, data.len);
        s_arc_len = internal_tb_end(end);

        var t: unarch.Tar = std.mem.zeroes(unarch.Tar);
        var mem: unarch.Mem = std.mem.zeroes(unarch.Mem);
        try testing.expectEqual(@as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_ok), internal_tt_open(&t, &mem, null));
        var e: unarch.TarEntry = std.mem.zeroes(unarch.TarEntry);
        @memset(&s_name, 0);
        try testing.expectEqual(@as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_ok), ua.unarch_tar_next(&t, 0, &s_name, s_name.len, &e));
        try testing.expectEqual(@as(u8, 1), e.is_file);
        try testing.expectEqual(@as(u16, @intCast(h.len)), e.name_len);
        try testing.expect(charsEqual(&s_name, h));
    }

    const end = internal_tb_add(0, "../passwd", "..", '0', data.ptr, data.len);
    s_arc_len = internal_tb_end(end);
    var t: unarch.Tar = std.mem.zeroes(unarch.Tar);
    var mem: unarch.Mem = std.mem.zeroes(unarch.Mem);
    try testing.expectEqual(@as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_ok), internal_tt_open(&t, &mem, null));
    var e: unarch.TarEntry = std.mem.zeroes(unarch.TarEntry);
    @memset(&s_name, 0);
    try testing.expectEqual(@as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_ok), ua.unarch_tar_next(&t, 0, &s_name, s_name.len, &e));
    try testing.expect(charsEqual(&s_name, "../../../../apps/shared_libs/passwd"));
    try testing.expectEqual(@as(u16, "../../../../apps/shared_libs/passwd".len), e.name_len);
}
