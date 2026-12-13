//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Tests for the clean-room streaming tar walker (`test_unarch_tar.c`).

const std = @import("std");
const testing = std.testing;
const c = @import("c");

fn charsEqual(left: [*]const u8, right: []const u8) bool {
    return std.mem.eql(u8, left[0..right.len], right);
}

fn bytesEqualText(bytes: [*]const u8, text: []const u8) bool {
    return std.mem.eql(u8, bytes[0..text.len], text);
}

test "tar: numeric field parser" {
    var v: u64 = 0;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.priv_unarch_tar_num(null, 8, &v));
    const f_ok = "00000000644\x00";
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.priv_unarch_tar_num(f_ok, f_ok.len, null));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_validation_failed), c.priv_unarch_tar_num(f_ok, 0, &v));

    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.priv_unarch_tar_num(f_ok, f_ok.len, &v));
    try testing.expectEqual(@as(u64, 0o644), v);
    const f_full = [3]u8{ '6', '4', '4' };
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.priv_unarch_tar_num(&f_full, f_full.len, &v));
    try testing.expectEqual(@as(u64, 0o644), v);
    const f_sp = "     644   \x00";
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.priv_unarch_tar_num(f_sp, f_sp.len, &v));
    try testing.expectEqual(@as(u64, 0o644), v);
    const f_empty = "        \x00";
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_validation_failed), c.priv_unarch_tar_num(f_empty, 8, &v));
    const f_bad8 = "00000000648\x00";
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_validation_failed), c.priv_unarch_tar_num(f_bad8, f_bad8.len, &v));
    const f_alpha = "0000000064a\x00";
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_validation_failed), c.priv_unarch_tar_num(f_alpha, f_alpha.len, &v));
    var f_over: [c.k_t_num_overlong]u8 = @splat('7');
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_validation_failed), c.priv_unarch_tar_num(&f_over, f_over.len, &v));

    var f_b256: [c.k_tt_len_size]u8 = @splat(0);
    f_b256[0] = c.k_t_b256_positive;
    f_b256[c.k_t_b256_hi_byte] = 0x01;
    f_b256[c.k_t_b256_lo_byte] = 0x02;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.priv_unarch_tar_num(&f_b256, f_b256.len, &v));
    try testing.expectEqual(@as(u64, 0x0102), v);
    var f_neg: [c.k_tt_len_size]u8 = @splat(0);
    f_neg[0] = c.k_t_b256_negative;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_validation_failed), c.priv_unarch_tar_num(&f_neg, f_neg.len, &v));
    var f_pay: [c.k_tt_len_size]u8 = @splat(0);
    f_pay[0] = c.k_t_b256_payload;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_validation_failed), c.priv_unarch_tar_num(&f_pay, f_pay.len, &v));
    var f_high: [c.k_tt_len_size]u8 = @splat(0);
    f_high[0] = c.k_t_b256_positive;
    f_high[2] = 0x01;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_validation_failed), c.priv_unarch_tar_num(&f_high, f_high.len, &v));
}

test "tar: block primitives" {
    var block: [c.k_tt_tar_block]u8 = @splat(0);
    try testing.expect(c.priv_unarch_tar_block_zero(&block));
    block[c.k_t_nonzero_off] = 1;
    try testing.expect(!c.priv_unarch_tar_block_zero(&block));

    c.internal_tb_header(&block, "a.png", null, '0', 4);
    try testing.expect(c.priv_unarch_tar_checksum_ok(&block));
    try testing.expect(c.priv_unarch_tar_magic_ok(&block));
    block[0] ^= c.k_t_corrupt_mask;
    try testing.expect(!c.priv_unarch_tar_checksum_ok(&block));
    block[0] ^= c.k_t_corrupt_mask;
    @memset(block[c.k_tt_off_chksum..][0..c.k_tt_len_chksum], 0);
    try testing.expect(!c.priv_unarch_tar_checksum_ok(&block));

    c.internal_tb_header(&block, "a.png", null, '0', 4);
    block[c.k_tt_off_magic_nul] = ' ';
    try testing.expect(c.priv_unarch_tar_magic_ok(&block));
    block[c.k_tt_off_magic_nul] = 'X';
    try testing.expect(!c.priv_unarch_tar_magic_ok(&block));
    block[c.k_tt_off_magic] = 'v';
    try testing.expect(!c.priv_unarch_tar_magic_ok(&block));

    try testing.expectEqual(c.k_ra8_tar_type_file, c.priv_unarch_tar_classify('0'));
    try testing.expectEqual(c.k_ra8_tar_type_file, c.priv_unarch_tar_classify(0));
    try testing.expectEqual(c.k_ra8_tar_type_dir, c.priv_unarch_tar_classify('5'));
    try testing.expectEqual(c.k_ra8_tar_type_pax, c.priv_unarch_tar_classify('x'));
    try testing.expectEqual(c.k_ra8_tar_type_meta, c.priv_unarch_tar_classify('g'));
    try testing.expectEqual(c.k_ra8_tar_type_meta, c.priv_unarch_tar_classify('K'));
    try testing.expectEqual(c.k_ra8_tar_type_longname, c.priv_unarch_tar_classify('L'));
    try testing.expectEqual(c.k_ra8_tar_type_other, c.priv_unarch_tar_classify('2'));
}

test "tar: full-width name field MC/DC" {
    var full_name: [c.k_tt_len_name + 1]u8 = @splat('n');
    full_name[c.k_tt_len_name] = 0;
    const member_end = c.internal_tb_add(0, &full_name, null, '0', null, 0);
    c.s_arc_len = c.internal_tb_end(member_end);
    var t: c.unarch_tar_t = undefined;
    var mem: c.unarch_mem_t = undefined;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.internal_tt_open(&t, &mem, null));
    var entry: c.unarch_tar_entry_t = undefined;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.unarch_tar_next(&t, 0, &c.s_name, c.s_name.len, &entry));
    try testing.expectEqual(@as(u16, c.k_tt_len_name), entry.name_len);
}

fn tpxExpectBad(d: []const u8) !void {
    var nlen: u16 = 0;
    var hpath = false;
    var sz: u64 = 0;
    var hsize = false;
    var nb: [32]u8 = @splat(0);
    try testing.expectEqual(
        @as(c.ra8_err_t, c.k_ra8_err_validation_failed),
        c.priv_unarch_tar_pax_parse(d.ptr, d.len, &nb, 32, &nlen, &hpath, &sz, &hsize),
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
        @as(c.ra8_err_t, c.k_ra8_err_null_ptr),
        c.priv_unarch_tar_pax_parse(null, 4, &nb, 32, &nlen, &hpath, &sz, &hsize),
    );
    const d_ok = "16 path=x/y.png\n13 size=1234\n15 abcd=ignore\n16 mtime=123456\n";
    try testing.expectEqual(
        @as(c.ra8_err_t, c.k_ra8_err_null_ptr),
        c.priv_unarch_tar_pax_parse(d_ok, d_ok.len, null, 32, &nlen, &hpath, &sz, &hsize),
    );
    try testing.expectEqual(
        @as(c.ra8_err_t, c.k_ra8_ok),
        c.priv_unarch_tar_pax_parse(d_ok, d_ok.len, &nb, 32, &nlen, &hpath, &sz, &hsize),
    );
    try testing.expect(hpath);
    try testing.expectEqual(@as(u16, 7), nlen);
    try testing.expect(charsEqual(&nb, "x/y.png"));
    try testing.expect(hsize);
    try testing.expectEqual(@as(u64, 1234), sz);

    nlen = 0;
    hpath = false;
    try testing.expectEqual(
        @as(c.ra8_err_t, c.k_ra8_ok),
        c.priv_unarch_tar_pax_parse(d_ok, d_ok.len, &nb, 3, &nlen, &hpath, &sz, &hsize),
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
    off = c.internal_tb_add(off, "dir/", null, '5', null, 0);
    off = c.internal_tb_add(off, "b.png", "vol1/ch1", '0', s_honest_d1.ptr, s_honest_d1.len);
    off = c.internal_tb_add(off, "ignored", null, 'L', s_honest_lname.ptr, s_honest_lname.len + 1);
    off = c.internal_tb_add(off, "short", null, '0', s_honest_d2.ptr, s_honest_d2.len);
    off = c.internal_tb_add(off, "ignored2", null, 'x', honest_pax.ptr, honest_pax.len);
    off = c.internal_tb_add(off, "hdrname", null, '0', s_honest_d3.ptr, s_honest_d3.len);
    off = c.internal_tb_add(off, "link", null, '2', null, 0);
    off = c.internal_tb_end(off);
    c.s_arc_len = off;
}

fn tarWalkTail(t: *c.unarch_tar_t, e: *c.unarch_tar_entry_t, d3: []const u8) !void {
    var got: usize = 0;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.unarch_tar_next(t, e.next_off, &c.s_name, c.s_name.len, e));
    try testing.expectEqual(@as(u8, 1), e.is_file);
    try testing.expect(charsEqual(&c.s_name, "pax/page2.png"));
    try testing.expectEqual(@as(u64, d3.len), e.size);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.unarch_tar_read(t, e, &c.s_out, c.s_out.len, &got));
    try testing.expect(bytesEqualText(&c.s_out, d3[0..got]));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.unarch_tar_next(t, e.next_off, &c.s_name, c.s_name.len, e));
    try testing.expectEqual(@as(u8, 0), e.is_file);
    try testing.expectEqual(@as(u8, 0), e.is_dir);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_not_found), c.unarch_tar_next(t, e.next_off, &c.s_name, c.s_name.len, e));
}

test "tar: honest archive walk + extract" {
    tbBuildHonestArchive();

    var t: c.unarch_tar_t = std.mem.zeroes(c.unarch_tar_t);
    var mem: c.unarch_mem_t = std.mem.zeroes(c.unarch_mem_t);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.internal_tt_open(&t, &mem, null));

    var e: c.unarch_tar_entry_t = std.mem.zeroes(c.unarch_tar_entry_t);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.unarch_tar_next(&t, 0, &c.s_name, c.s_name.len, &e));
    try testing.expectEqual(@as(u8, 1), e.is_dir);
    try testing.expectEqual(@as(u8, 0), e.is_file);
    try testing.expectEqual(@as(u16, 4), e.name_len);
    try testing.expect(charsEqual(&c.s_name, "dir/"));

    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.unarch_tar_next(&t, e.next_off, &c.s_name, c.s_name.len, &e));
    try testing.expectEqual(@as(u8, 1), e.is_file);
    try testing.expect(charsEqual(&c.s_name, "vol1/ch1/b.png"));
    try testing.expectEqual(@as(u64, s_honest_d1.len), e.size);
    var got: usize = 0;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.unarch_tar_read(&t, &e, &c.s_out, c.s_out.len, &got));
    try testing.expectEqual(s_honest_d1.len, got);
    try testing.expect(bytesEqualText(&c.s_out, s_honest_d1[0..got]));

    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.unarch_tar_next(&t, e.next_off, &c.s_name, c.s_name.len, &e));
    try testing.expectEqual(@as(u8, 1), e.is_file);
    try testing.expectEqual(@as(u16, s_honest_lname.len), e.name_len);
    try testing.expect(charsEqual(&c.s_name, s_honest_lname[0..e.name_len]));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.unarch_tar_read(&t, &e, &c.s_out, c.s_out.len, &got));
    try testing.expect(bytesEqualText(&c.s_out, s_honest_d2[0..got]));
    try tarWalkTail(&t, &e, s_honest_d3);
}

test "tar: probe + open guards" {
    c.s_arc_len = c.internal_tb_end(0);
    try testing.expect(!c.unarch_tar_probe(null, 512));
    try testing.expect(!c.unarch_tar_probe(&c.s_arc, 511));
    try testing.expect(!c.unarch_tar_probe(&c.s_arc, 512));
    var good: [c.k_tt_tar_block]u8 = @splat(0);
    c.internal_tb_header(&good, "x.png", null, '0', 0);
    try testing.expect(c.unarch_tar_probe(&good, good.len));
    good[c.k_tt_off_magic_nul] = 'X';
    try testing.expect(!c.unarch_tar_probe(&good, good.len));

    var t: c.unarch_tar_t = std.mem.zeroes(c.unarch_tar_t);
    var mem: c.unarch_mem_t = .{ .base = &c.s_arc, .len = c.s_arc_len };
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.unarch_tar_open(null, c.unarch_mem_read, &mem, 1024, null));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.unarch_tar_open(&t, null, &mem, 1024, null));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_size), c.unarch_tar_open(&t, c.unarch_mem_read, &mem, 511, null));
    var bad = c.ra8_decomp_limits_default();
    bad.max_entries = 0;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_arg), c.unarch_tar_open(&t, c.unarch_mem_read, &mem, 1024, &bad));
    try testing.expectEqual(
        @as(c.ra8_err_t, c.k_ra8_err_not_supported),
        c.unarch_tar_open(&t, c.unarch_mem_read, &mem, @intCast(c.s_arc_len), null),
    );
    mem.len = c.k_tt_len_name;
    try testing.expectEqual(
        @as(c.ra8_err_t, c.k_ra8_err_invalid_size),
        c.unarch_tar_open(&t, c.unarch_mem_read, &mem, 1024, null),
    );

    var e: c.unarch_tar_entry_t = std.mem.zeroes(c.unarch_tar_entry_t);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_state), c.unarch_tar_next(&t, 0, &c.s_name, c.s_name.len, &e));
    var got: usize = 0;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_state), c.unarch_tar_read(&t, &e, &c.s_out, c.s_out.len, &got));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.unarch_tar_next(null, 0, &c.s_name, c.s_name.len, &e));
}

fn tarHostilePaxFloods(
    t: *c.unarch_tar_t,
    mem: *c.unarch_mem_t,
    e: *c.unarch_tar_entry_t,
    data: []const u8,
) !void {
    const paxr = "11 size=5\n";
    var off: usize = 0;
    for (0..c.k_t_pax_flood) |_| {
        off = c.internal_tb_add(off, "x", null, 'x', paxr.ptr, paxr.len);
    }
    off = c.internal_tb_add(off, "a.png", null, '0', data.ptr, data.len);
    c.s_arc_len = c.internal_tb_end(off);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.internal_tt_open(t, mem, null));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_validation_failed), c.unarch_tar_next(t, 0, &c.s_name, c.s_name.len, e));

    var big: [c.k_t_pax_oversize]u8 = @splat('a');
    off = c.internal_tb_add(0, "x", null, 'x', &big, big.len);
    off = c.internal_tb_add(off, "a.png", null, '0', data.ptr, data.len);
    c.s_arc_len = c.internal_tb_end(off);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.internal_tt_open(t, mem, null));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_validation_failed), c.unarch_tar_next(t, 0, &c.s_name, c.s_name.len, e));

    const paxbad = "99 path=x\n";
    off = c.internal_tb_add(0, "x", null, 'x', paxbad.ptr, paxbad.len);
    off = c.internal_tb_add(off, "a.png", null, '0', data.ptr, data.len);
    c.s_arc_len = c.internal_tb_end(off);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.internal_tt_open(t, mem, null));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_validation_failed), c.unarch_tar_next(t, 0, &c.s_name, c.s_name.len, e));

    c.s_arc_len = c.internal_tb_add(0, "a.png", null, '0', data.ptr, data.len);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.internal_tt_open(t, mem, null));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.unarch_tar_next(t, 0, &c.s_name, c.s_name.len, e));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_not_found), c.unarch_tar_next(t, e.next_off, &c.s_name, c.s_name.len, e));
}

test "tar: hostile headers rejected" {
    const data = "0123456789";
    var t: c.unarch_tar_t = std.mem.zeroes(c.unarch_tar_t);
    var mem: c.unarch_mem_t = std.mem.zeroes(c.unarch_mem_t);
    var e: c.unarch_tar_entry_t = std.mem.zeroes(c.unarch_tar_entry_t);

    var off = c.internal_tb_add(0, "a.png", null, '0', data.ptr, data.len);
    const second = off;
    off = c.internal_tb_add(off, "b.png", null, '0', data.ptr, data.len);
    c.s_arc_len = c.internal_tb_end(off);
    c.s_arc[second] ^= c.k_t_corrupt_mask;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.internal_tt_open(&t, &mem, null));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.unarch_tar_next(&t, 0, &c.s_name, c.s_name.len, &e));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_validation_failed), c.unarch_tar_next(&t, e.next_off, &c.s_name, c.s_name.len, &e));

    c.s_arc_len = c.internal_tb_add(0, "a.png", null, '0', data.ptr, data.len);
    c.internal_tb_header(&c.s_arc[0], "a.png", null, '0', c.k_t_size_lie);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.internal_tt_open(&t, &mem, null));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_validation_failed), c.unarch_tar_next(&t, 0, &c.s_name, c.s_name.len, &e));

    var big_member: [c.k_t_member_len]u8 = @splat('m');
    c.s_arc_len = c.internal_tb_add(0, "a.png", null, '0', &big_member, big_member.len);
    c.s_arc_len -= c.k_t_truncate_by;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.internal_tt_open(&t, &mem, null));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_validation_failed), c.unarch_tar_next(&t, 0, &c.s_name, c.s_name.len, &e));

    try tarHostilePaxFloods(&t, &mem, &e, data);
}

test "tar: policy bounds fire" {
    const data = "0123456789";
    var off: usize = 0;
    for (0..4) |_| {
        off = c.internal_tb_add(off, "p.png", null, '0', data.ptr, data.len);
    }
    c.s_arc_len = c.internal_tb_end(off);

    var t: c.unarch_tar_t = std.mem.zeroes(c.unarch_tar_t);
    var mem: c.unarch_mem_t = std.mem.zeroes(c.unarch_mem_t);
    var e: c.unarch_tar_entry_t = std.mem.zeroes(c.unarch_tar_entry_t);

    var lim = c.ra8_decomp_limits_default();
    lim.max_entries = 2;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.internal_tt_open(&t, &mem, &lim));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.unarch_tar_next(&t, 0, &c.s_name, c.s_name.len, &e));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.unarch_tar_next(&t, e.next_off, &c.s_name, c.s_name.len, &e));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_decomp_entries), c.unarch_tar_next(&t, e.next_off, &c.s_name, c.s_name.len, &e));

    lim = c.ra8_decomp_limits_default();
    lim.max_iterations = 2;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.internal_tt_open(&t, &mem, &lim));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.unarch_tar_next(&t, 0, &c.s_name, c.s_name.len, &e));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.unarch_tar_next(&t, e.next_off, &c.s_name, c.s_name.len, &e));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_decomp_iterations), c.unarch_tar_next(&t, e.next_off, &c.s_name, c.s_name.len, &e));

    lim = c.ra8_decomp_limits_default();
    lim.max_output_bytes = 4;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.internal_tt_open(&t, &mem, &lim));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_decomp_output_cap), c.unarch_tar_next(&t, 0, &c.s_name, c.s_name.len, &e));
}

test "tar: extractor guards" {
    const data = "0123456789";
    var off = c.internal_tb_add(0, "dir/", null, '5', null, 0);
    off = c.internal_tb_add(off, "a.png", null, '0', data.ptr, data.len);
    off = c.internal_tb_add(off, "empty.png", null, '0', null, 0);
    c.s_arc_len = c.internal_tb_end(off);

    var t: c.unarch_tar_t = std.mem.zeroes(c.unarch_tar_t);
    var mem: c.unarch_mem_t = std.mem.zeroes(c.unarch_mem_t);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.internal_tt_open(&t, &mem, null));
    var dir: c.unarch_tar_entry_t = std.mem.zeroes(c.unarch_tar_entry_t);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.unarch_tar_next(&t, 0, &c.s_name, c.s_name.len, &dir));
    var file: c.unarch_tar_entry_t = std.mem.zeroes(c.unarch_tar_entry_t);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.unarch_tar_next(&t, dir.next_off, &c.s_name, c.s_name.len, &file));
    var empty: c.unarch_tar_entry_t = std.mem.zeroes(c.unarch_tar_entry_t);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.unarch_tar_next(&t, file.next_off, &c.s_name, c.s_name.len, &empty));

    var got: usize = 1;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.unarch_tar_read(null, &file, &c.s_out, c.s_out.len, &got));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.unarch_tar_read(&t, null, &c.s_out, c.s_out.len, &got));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.unarch_tar_read(&t, &file, null, c.s_out.len, &got));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.unarch_tar_read(&t, &file, &c.s_out, c.s_out.len, null));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_not_supported), c.unarch_tar_read(&t, &dir, &c.s_out, c.s_out.len, &got));
    try testing.expectEqual(@as(usize, 0), got);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_no_mem), c.unarch_tar_read(&t, &file, &c.s_out, 4, &got));

    var forged = file;
    forged.data_off = @as(u64, c.s_arc_len) + c.k_tt_tar_block;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_size), c.unarch_tar_read(&t, &forged, &c.s_out, c.s_out.len, &got));
    forged = file;
    forged.size = @intCast(c.s_arc_len);
    try testing.expectEqual(
        @as(c.ra8_err_t, c.k_ra8_err_invalid_size),
        c.unarch_tar_read(&t, &forged, &c.s_out, @as(usize, @intCast(forged.size)) + 1, &got),
    );

    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.unarch_tar_read(&t, &empty, &c.s_out, c.s_out.len, &got));
    try testing.expectEqual(@as(usize, 0), got);

    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.unarch_tar_read(&t, &file, &c.s_out, c.s_out.len, &got));
    try testing.expectEqual(data.len, got);
    try testing.expect(bytesEqualText(&c.s_out, data[0..got]));

    mem.len = @as(usize, @intCast(file.data_off)) + 2;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_size), c.unarch_tar_read(&t, &file, &c.s_out, c.s_out.len, &got));
    try testing.expectEqual(@as(usize, 0), got);
}

test "tar: base-256 size + old-GNU magic" {
    const data = "binary-size-member";
    const off = c.internal_tb_add(0, "b256.png", null, '0', data.ptr, data.len);
    @memset(c.s_arc[c.k_tt_off_size..][0..c.k_tt_len_size], 0);
    c.s_arc[c.k_tt_off_size] = c.k_t_b256_positive;
    c.s_arc[c.k_tt_off_size + c.k_tt_len_size - 1] = @intCast(data.len);
    c.s_arc[c.k_tt_off_magic_nul] = ' ';
    c.s_arc[c.k_tt_off_version] = ' ';
    c.s_arc[c.k_tt_off_version + 1] = 0;
    c.internal_tb_finish(&c.s_arc[0]);
    c.s_arc_len = c.internal_tb_end(off);

    var t: c.unarch_tar_t = std.mem.zeroes(c.unarch_tar_t);
    var mem: c.unarch_mem_t = std.mem.zeroes(c.unarch_mem_t);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.internal_tt_open(&t, &mem, null));
    var e: c.unarch_tar_entry_t = std.mem.zeroes(c.unarch_tar_entry_t);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.unarch_tar_next(&t, 0, &c.s_name, c.s_name.len, &e));
    try testing.expectEqual(@as(u64, data.len), e.size);
    var got: usize = 0;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.unarch_tar_read(&t, &e, &c.s_out, c.s_out.len, &got));
    try testing.expect(bytesEqualText(&c.s_out, data[0..got]));
}

test "tar: untrusted member names are returned unjudged" {
    const hostile = [_][:0]const u8{
        "../../etc/passwd",
        "/absolute/evil.png",
        "sub/dir/page.png",
    };
    const data = "x";
    for (hostile) |h| {
        const end = c.internal_tb_add(0, h.ptr, null, '0', data.ptr, data.len);
        c.s_arc_len = c.internal_tb_end(end);

        var t: c.unarch_tar_t = std.mem.zeroes(c.unarch_tar_t);
        var mem: c.unarch_mem_t = std.mem.zeroes(c.unarch_mem_t);
        try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.internal_tt_open(&t, &mem, null));
        var e: c.unarch_tar_entry_t = std.mem.zeroes(c.unarch_tar_entry_t);
        @memset(&c.s_name, 0);
        try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.unarch_tar_next(&t, 0, &c.s_name, c.s_name.len, &e));
        try testing.expectEqual(@as(u8, 1), e.is_file);
        try testing.expectEqual(@as(u16, @intCast(h.len)), e.name_len);
        try testing.expect(charsEqual(&c.s_name, h));
    }

    const end = c.internal_tb_add(0, "../passwd", "..", '0', data.ptr, data.len);
    c.s_arc_len = c.internal_tb_end(end);
    var t: c.unarch_tar_t = std.mem.zeroes(c.unarch_tar_t);
    var mem: c.unarch_mem_t = std.mem.zeroes(c.unarch_mem_t);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.internal_tt_open(&t, &mem, null));
    var e: c.unarch_tar_entry_t = std.mem.zeroes(c.unarch_tar_entry_t);
    @memset(&c.s_name, 0);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.unarch_tar_next(&t, 0, &c.s_name, c.s_name.len, &e));
    try testing.expect(charsEqual(&c.s_name, "../../passwd"));
    try testing.expectEqual(@as(u16, "../../passwd".len), e.name_len);
}
