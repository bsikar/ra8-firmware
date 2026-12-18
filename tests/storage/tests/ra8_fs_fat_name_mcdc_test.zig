//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! MC/DC vectors for the compound decisions in ra8_fs_fat_name.c / utf/lfn.

const std = @import("std");
const c = @import("storage_test_compat");

const k_name_packed_len: usize = 11;
const k_name_str_cap: usize = 13;
const k_char_below_a: u8 = '0';
const k_char_in_range: u8 = 'm';
const k_char_upper_m: u8 = 'M';
const k_char_above_z: u8 = '{';

test "fw_fs name MC/DC: priv_to_upper ASCII range" {
    try std.testing.expectEqual(@as(u8, k_char_upper_m), @as(u8, @bitCast(c.priv_to_upper(@bitCast(k_char_in_range)))));
    try std.testing.expectEqual(@as(u8, k_char_below_a), @as(u8, @bitCast(c.priv_to_upper(@bitCast(k_char_below_a)))));
    try std.testing.expectEqual(@as(u8, k_char_above_z), @as(u8, @bitCast(c.priv_to_upper(@bitCast(k_char_above_z)))));
}

test "fw_fs name MC/DC: priv_pack_base scan" {
    var out_dotless: [k_name_packed_len]u8 = @splat(0);
    var out_dotted: [k_name_packed_len]u8 = @splat(0);

    try std.testing.expectEqual(@as(u8, 1), c.priv_path_to_83("FILE", &out_dotless));
    try std.testing.expectEqual(@as(u8, 1), c.priv_path_to_83("FILE.TXT", &out_dotted));

    const base_len: usize = @intCast(c.k_filename_base_len);
    try std.testing.expectEqualSlices(u8, out_dotless[0..base_len], out_dotted[0..base_len]);
    try std.testing.expectEqual(@as(u8, 'F'), out_dotless[0]);
    try std.testing.expectEqual(@as(u8, 'E'), out_dotless[3]);
}

test "fw_fs name MC/DC: priv_path_to_83 null guard" {
    var out11: [k_name_packed_len]u8 = @splat(0);
    try std.testing.expectEqual(@as(u8, 1), c.priv_path_to_83("FILE.TXT", &out11));
    try std.testing.expectEqual(@as(u8, 0), c.priv_path_to_83(null, &out11));
    try std.testing.expectEqual(@as(u8, 0), c.priv_path_to_83("FILE.TXT", null));
}

test "fw_fs name: priv_83_to_str kanji escape" {
    var out12: [k_name_str_cap]u8 = @splat(0);

    const in_kanji = [k_name_packed_len]u8{
        @intCast(c.k_dir_marker_kanji_e5),
        'A',
        'M',
        'E',
        ' ',
        ' ',
        ' ',
        ' ',
        ' ',
        ' ',
        ' ',
    };
    c.priv_83_to_str(&in_kanji, 0, &out12);
    try std.testing.expectEqual(@as(u8, @intCast(c.k_dir_marker_free_used)), out12[0]);

    @memset(&out12, 0);
    const in_plain = [k_name_packed_len]u8{ 'F', 'I', 'L', 'E', ' ', ' ', ' ', ' ', ' ', ' ', ' ' };
    c.priv_83_to_str(&in_plain, 0, &out12);
    try std.testing.expectEqual(@as(u8, 'F'), out12[0]);
}
