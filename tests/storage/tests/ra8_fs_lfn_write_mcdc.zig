const std = @import("std");
const c = @import("storage_api");

const k_lwm_ntres_base: u8 = 0x08;
const k_lwm_ntres_ext: u8 = 0x10;
const k_lwm_ntres_both: u8 = 0x18;
const k_lwm_seq_last: u8 = 0x40;
const k_lwm_pad: u16 = 0xFFFF;
const k_lwm_per_group: u32 = 13;
const k_lwm_tail_1d: u32 = 9;
const k_lwm_tail_2d_lo: u32 = 10;
const k_lwm_tail_2d_hi: u32 = 99;
const k_lwm_tail_3d: u32 = 100;
const k_lwm_tail_4d: u32 = 1000;
const k_lwm_tail_5d: u32 = 10000;
const k_lwm_tail_6d: u32 = 100000;
const k_lwm_tail_max: u32 = 999999;
const k_lwm_short_len: u32 = 5;
const k_lwm_two_groups: u32 = 26;
const k_lwm_csum_a: u8 = 0xAB;
const k_lwm_csum_b: u8 = 0x5A;
const k_lwm_name1_0: usize = 1;
const k_lwm_name2_0: usize = 14;
const k_lwm_name2_1: usize = 16;
const k_lwm_name3_1: usize = 30;
const k_lwm_u8_lead2: u8 = 0xC3;
const k_lwm_u8_cont_e9: u8 = 0xA9;

fn kindOf(leaf: [*:0]const u8) c.Ra8FsNameKind {
    var units: [c.k_lfn_write_max]u16 = @splat(0);
    var nunits: u32 = 0;
    var name83: [c.k_max_8_3_name]u8 = @splat(0);
    var ntres: u8 = 0;
    return c.priv_name_classify(leaf, &units, &nunits, &name83, &ntres);
}

fn ntresOf(leaf: [*:0]const u8) u8 {
    var units: [c.k_lfn_write_max]u16 = @splat(0);
    var nunits: u32 = 0;
    var name83: [c.k_max_8_3_name]u8 = @splat(0);
    var ntres: u8 = 0;
    _ = c.priv_name_classify(leaf, &units, &nunits, &name83, &ntres);
    return ntres;
}

fn expectAlias(leaf: [*:0]const u8, tail: u32, want: []const u8) !void {
    var got: [c.k_max_8_3_name]u8 = @splat(0);
    var units: [c.k_lfn_write_max]u16 = @splat(0);
    var nunits: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.priv_utf8_to_utf16(leaf, &units, c.k_lfn_write_max, &nunits));
    c.priv_lfn_alias_basis(&units, nunits, tail, &got);
    try std.testing.expectEqualSlices(u8, want, &got);
}

test "lfn classify MC/DC: length bounds (n==0 || n>max)" {
    var buf: [c.k_lfn_utf8_cap + 8]u8 = @splat(0);

    try std.testing.expectEqual(c.k_name_kind_short, kindOf("OK.TXT"));
    try std.testing.expectEqual(c.k_name_kind_invalid, kindOf(""));

    @memset(buf[0 .. c.k_lfn_write_max + 1], 'x');
    buf[c.k_lfn_write_max + 1] = 0;
    try std.testing.expectEqual(c.k_name_kind_invalid, kindOf(buf[0 .. c.k_lfn_write_max + 1 :0].ptr));

    buf[c.k_lfn_write_max] = 0;
    try std.testing.expectEqual(c.k_name_kind_long, kindOf(buf[0..c.k_lfn_write_max :0].ptr));

    var w: usize = 0;
    for (0..c.k_lfn_write_max) |_| {
        buf[w] = k_lwm_u8_lead2;
        buf[w + 1] = k_lwm_u8_cont_e9;
        w += 2;
    }
    buf[w] = 0;
    try std.testing.expectEqual(c.k_name_kind_long, kindOf(buf[0..w :0].ptr));

    buf[w] = k_lwm_u8_lead2;
    buf[w + 1] = k_lwm_u8_cont_e9;
    w += 2;
    buf[w] = 0;
    try std.testing.expectEqual(c.k_name_kind_invalid, kindOf(buf[0..w :0].ptr));
}

test "lfn classify MC/DC: illegal characters" {
    try std.testing.expectEqual(c.k_name_kind_long, kindOf("Ordinary Name.txt"));
    try std.testing.expectEqual(c.k_name_kind_long, kindOf("caf\xc3\xa9.txt"));

    const s_bad = [_][*:0]const u8{
        "who?.txt",
        "star*.txt",
        "pipe|.txt",
        "colon:.txt",
        "lt<.txt",
        "gt>.txt",
        "quote\".txt",
        "back\\slash.txt",
        "tab\there.txt",
        "del\x7f.txt",
    };
    for (s_bad) |name| {
        try std.testing.expectEqual(c.k_name_kind_invalid, kindOf(name));
    }
}

test "lfn classify MC/DC: 8.3 shape rules" {
    try std.testing.expectEqual(c.k_name_kind_short, kindOf("BASE.TXT"));
    try std.testing.expectEqual(c.k_name_kind_long, kindOf(".profile"));
    try std.testing.expectEqual(c.k_name_kind_long, kindOf("NINECHARS.TX"));
    try std.testing.expectEqual(c.k_name_kind_long, kindOf("REPORT."));
    try std.testing.expectEqual(c.k_name_kind_long, kindOf("A.FOUR"));
    try std.testing.expectEqual(c.k_name_kind_long, kindOf("a.b.c"));
    try std.testing.expectEqual(c.k_name_kind_long, kindOf("my file.txt"));
    try std.testing.expectEqual(c.k_name_kind_long, kindOf("a+b.txt"));
    try std.testing.expectEqual(c.k_name_kind_short, kindOf("NOEXT"));
    try std.testing.expectEqual(c.k_name_kind_short, kindOf("EIGHTCHR.EXT"));
}

test "lfn classify MC/DC: NTRes case flags" {
    try std.testing.expectEqual(c.k_name_kind_short, kindOf("data.log"));
    try std.testing.expectEqual(c.k_name_kind_long, kindOf("Data.log"));
    try std.testing.expectEqual(c.k_name_kind_long, kindOf("data.Log"));

    try std.testing.expectEqual(k_lwm_ntres_both, ntresOf("data.log"));
    try std.testing.expectEqual(k_lwm_ntres_base, ntresOf("data.LOG"));
    try std.testing.expectEqual(@as(u8, 0), ntresOf("DATA.LOG"));
    try std.testing.expectEqual(k_lwm_ntres_ext, ntresOf("DATA.log"));
    try std.testing.expectEqual(k_lwm_ntres_ext, ntresOf("0123.log"));
    try std.testing.expectEqual(@as(u8, 0), ntresOf("0123.LOG"));
    try std.testing.expectEqual(k_lwm_ntres_base, ntresOf("lower"));
}

test "lfn classify MC/DC: NULL argument triple" {
    var name83: [c.k_max_8_3_name]u8 = @splat(0);
    var ntres: u8 = 0;
    var units: [c.k_lfn_write_max]u16 = @splat(0);
    var nunits: u32 = 0;
    try std.testing.expectEqual(c.k_name_kind_invalid, c.priv_name_classify(null, &units, &nunits, &name83, &ntres));
    try std.testing.expectEqual(c.k_name_kind_invalid, c.priv_name_classify("A.TXT", null, &nunits, &name83, &ntres));
    try std.testing.expectEqual(c.k_name_kind_invalid, c.priv_name_classify("A.TXT", &units, null, &name83, &ntres));
    try std.testing.expectEqual(c.k_name_kind_invalid, c.priv_name_classify("A.TXT", &units, &nunits, null, &ntres));
    try std.testing.expectEqual(c.k_name_kind_invalid, c.priv_name_classify("A.TXT", &units, &nunits, &name83, null));
    try std.testing.expectEqual(c.k_name_kind_short, c.priv_name_classify("A.TXT", &units, &nunits, &name83, &ntres));
}

test "lfn alias MC/DC: basis-name generation" {
    try expectAlias("My Report.txt", 1, "MYREPO~1TXT");
    try expectAlias("a.b.c", 1, "AB~1    C  ");
    try expectAlias("...", 1, "_~1        ");
    try expectAlias("ab cd.txt", 1, "ABCD~1  TXT");
    try expectAlias("Design (final).ext", 1, "DESIGN~1EXT");
    try expectAlias(".profile", 1, "PROFIL~1   ");
    try expectAlias("has+plus.and,comma", 1, "HAS_PL~1AND");
}

test "lfn alias MC/DC: numeric tail widths 1..6" {
    try expectAlias("Long Document Name.txt", 1, "LONGDO~1TXT");
    try expectAlias("Long Document Name.txt", k_lwm_tail_1d, "LONGDO~9TXT");
    try expectAlias("Long Document Name.txt", k_lwm_tail_2d_lo, "LONGD~10TXT");
    try expectAlias("Long Document Name.txt", k_lwm_tail_2d_hi, "LONGD~99TXT");
    try expectAlias("Long Document Name.txt", k_lwm_tail_3d, "LONG~100TXT");
    try expectAlias("Long Document Name.txt", k_lwm_tail_4d, "LON~1000TXT");
    try expectAlias("Long Document Name.txt", k_lwm_tail_5d, "LO~10000TXT");
    try expectAlias("Long Document Name.txt", k_lwm_tail_6d, "L~100000TXT");
    try expectAlias("Long Document Name.txt", k_lwm_tail_max, "L~999999TXT");
}

test "lfn slot MC/DC: fixed fields, terminator and padding" {
    var ent: [c.k_ra8_fs_dir_entry_bytes]u8 = @splat(0);

    const hello = [_]u16{ 'H', 'E', 'L', 'L', 'O' };
    c.priv_lfn_fill_slot(&ent, &hello, k_lwm_short_len, 1, 1, k_lwm_csum_a);
    try std.testing.expectEqual(@as(u8, k_lwm_seq_last | 1), ent[c.k_lfn_off_seq]);
    try std.testing.expectEqual(@as(u8, c.k_ra8_fs_attr_lfn), ent[c.k_dir_off_attr]);
    try std.testing.expectEqual(@as(u8, 0), ent[c.k_lfn_off_type]);
    try std.testing.expectEqual(k_lwm_csum_a, ent[c.k_lfn_off_checksum]);
    try std.testing.expectEqual(@as(u16, 0), c.priv_rd16(@ptrCast(&ent[c.k_lfn_off_clus_lo])));
    try std.testing.expectEqual(@as(u16, 'H'), c.priv_rd16(@ptrCast(&ent[k_lwm_name1_0])));
    try std.testing.expectEqual(@as(u16, 0), c.priv_rd16(@ptrCast(&ent[k_lwm_name2_0])));
    try std.testing.expectEqual(k_lwm_pad, c.priv_rd16(@ptrCast(&ent[k_lwm_name2_1])));

    const thirteen = [_]u16{ 'T', 'H', 'I', 'R', 'T', 'E', 'E', 'N', 'C', 'H', 'A', 'R', 'S' };
    c.priv_lfn_fill_slot(&ent, &thirteen, k_lwm_per_group, 1, 1, 0);
    try std.testing.expectEqual(@as(u16, 'S'), c.priv_rd16(@ptrCast(&ent[k_lwm_name3_1])));

    const twentysix = [_]u16{
        'T', 'W', 'E', 'N', 'T', 'Y', 'S', 'I', 'X',
        'C', 'H', 'A', 'R', 'A', 'C', 'T', 'E', 'R',
        'S', 'E', 'X', 'A', 'C', 'T', 'L', 'Y',
    };
    c.priv_lfn_fill_slot(&ent, &twentysix, k_lwm_two_groups, 1, 0, k_lwm_csum_b);
    try std.testing.expectEqual(@as(u8, 1), ent[c.k_lfn_off_seq]);
    try std.testing.expectEqual(@as(u16, 'T'), c.priv_rd16(@ptrCast(&ent[k_lwm_name1_0])));

    const accented = [_]u16{ 0x00E9, 'x' };
    c.priv_lfn_fill_slot(&ent, &accented, 2, 1, 1, 0);
    try std.testing.expectEqual(@as(u16, 0x00E9), c.priv_rd16(@ptrCast(&ent[k_lwm_name1_0])));
}

test "lfn slot MC/DC: writer output survives the reader" {
    const names = [_][:0]const u8{
        "A Perfectly Ordinary Name.txt",
        "TwentySixCharsHere.picture",
        "x",
        "caf\xc3\xa9.txt",
        "\xe4\xbd\xa0\xe5\xa5\xbd.txt",
    };
    const alias = [c.k_max_8_3_name]u8{ 'A', 'L', 'I', 'A', 'S', '~', '1', ' ', 'T', 'X', 'T' };
    const other = [c.k_max_8_3_name]u8{ 'O', 'T', 'H', 'E', 'R', '~', '1', ' ', 'T', 'X', 'T' };
    const csum = c.priv_sfn_checksum(&alias);

    for (names) |name| {
        var units: [c.k_lfn_write_max]u16 = @splat(0);
        var nlen: u32 = 0;
        try std.testing.expectEqual(c.k_ra8_ok, c.priv_utf8_to_utf16(name.ptr, &units, c.k_lfn_write_max, &nlen));
        const groups: u32 = (nlen + k_lwm_per_group - 1) / k_lwm_per_group;
        var st: c.LfnState = std.mem.zeroes(c.LfnState);
        c.priv_lfn_reset(&st);
        for (0..groups) |i_usize| {
            const i: u32 = @intCast(i_usize);
            var ent: [c.k_ra8_fs_dir_entry_bytes]u8 = @splat(0);
            c.priv_lfn_fill_slot(&ent, &units, nlen, groups - i, if (i == 0) 1 else 0, csum);
            c.priv_lfn_add(&st, &ent);
        }
        var got_units: u32 = 0;
        const got = c.priv_lfn_units_for(&st, &alias, &got_units);
        try std.testing.expect(got != null);
        try std.testing.expectEqual(nlen, got_units);

        var back: [c.k_lfn_utf8_cap]u8 = @splat(0);
        try std.testing.expectEqual(c.k_ra8_ok, c.priv_utf16_to_utf8(got, got_units, &back, c.k_lfn_utf8_cap));
        const back_len = std.mem.indexOfScalar(u8, &back, 0) orelse back.len;
        try std.testing.expectEqualStrings(name, back[0..back_len]);

        var reject: u32 = 0;
        try std.testing.expect(c.priv_lfn_units_for(&st, &other, &reject) == null);
    }
}
