//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! MC/DC vectors for the compound decisions in ra8_fs_fat_name / utf/lfn.

const std = @import("std");
const c = @import("fs_test_bridge.zig");
const fs_int = @import("fw_fs_internal.zig");

const name_packed_len: usize = 11;
const name_str_cap: usize = 13;
const char_below_a: u8 = '0';
const char_in_range: u8 = 'm';
const char_upper_m: u8 = 'M';
const char_above_z: u8 = '{';

test "fw_fs name MC/DC: to_upper ASCII range" {
    try std.testing.expectEqual(@as(u8, char_upper_m), @as(u8, @bitCast(fs_int.toUpper(@bitCast(char_in_range)))));
    try std.testing.expectEqual(@as(u8, char_below_a), @as(u8, @bitCast(fs_int.toUpper(@bitCast(char_below_a)))));
    try std.testing.expectEqual(@as(u8, char_above_z), @as(u8, @bitCast(fs_int.toUpper(@bitCast(char_above_z)))));
}

test "fw_fs name MC/DC: pack_base scan" {
    var out_dotless: [name_packed_len]u8 = @splat(0);
    var out_dotted: [name_packed_len]u8 = @splat(0);

    try std.testing.expectEqual(@as(u8, 1), fs_int.pathTo83("FILE", &out_dotless));
    try std.testing.expectEqual(@as(u8, 1), fs_int.pathTo83("FILE.TXT", &out_dotted));

    const base_len: usize = @intCast(c.filename_base_len);
    try std.testing.expectEqualSlices(u8, out_dotless[0..base_len], out_dotted[0..base_len]);
    try std.testing.expectEqual(@as(u8, 'F'), out_dotless[0]);
    try std.testing.expectEqual(@as(u8, 'E'), out_dotless[3]);
}

test "fw_fs name MC/DC: path_to_83 null guard" {
    var out11: [name_packed_len]u8 = @splat(0);
    try std.testing.expectEqual(@as(u8, 1), fs_int.pathTo83("FILE.TXT", &out11));
    try std.testing.expectEqual(@as(u8, 0), fs_int.pathTo83(null, &out11));
    try std.testing.expectEqual(@as(u8, 0), fs_int.pathTo83("FILE.TXT", null));
}

test "fw_fs name: 83_to_str kanji escape" {
    var out12: [name_str_cap]u8 = @splat(0);

    const in_kanji = [name_packed_len]u8{
        @intCast(c.dir_marker_kanji_e5),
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
    fs_int.sfn83ToStr(&in_kanji, 0, &out12);
    try std.testing.expectEqual(@as(u8, @intCast(c.dir_marker_free_used)), out12[0]);

    @memset(&out12, 0);
    const in_plain = [name_packed_len]u8{ 'F', 'I', 'L', 'E', ' ', ' ', ' ', ' ', ' ', ' ', ' ' };
    fs_int.sfn83ToStr(&in_plain, 0, &out12);
    try std.testing.expectEqual(@as(u8, 'F'), out12[0]);
}
