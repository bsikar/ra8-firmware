//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for the UTF-8 <-> UTF-16LE codec and exFAT up-case folding.

const std = @import("std");
const c = @import("storage_api");

const k_ut_units: usize = 32;
const k_ut_bytes: usize = 128;
const k_ut_cp_1: u16 = 0x41;
const k_ut_cp_2: u16 = 0x00E9;
const k_ut_cp_3: u16 = 0x4F60;
const k_ut_unit_above_lo: u16 = 0xE001;
const k_ut_sur_hi_of_4: u16 = 0xD83D;
const k_ut_sur_lo_of_4: u16 = 0xDE00;
const k_ut_up_lower_e: u16 = 0x00E9;
const k_ut_up_upper_e: u16 = 0x00C9;
const k_ut_up_alpha: u16 = 0x03B1;
const k_ut_up_capalpha: u16 = 0x0391;
const k_ut_up_cyr_a: u16 = 0x0430;
const k_ut_up_cyr_cap: u16 = 0x0410;
const k_ut_up_fw_a: u16 = 0xFF41;
const k_ut_up_fw_cap: u16 = 0xFF21;
const k_ut_up_sharp_s: u16 = 0x00DF;
const k_ut_up_last: u16 = 0xFFFF;
const k_ut_ascii_count: u32 = 128;
const k_ut_case_delta: u32 = 32;
const k_ut_chunk_mapped: u16 = 0x0100;
const k_ut_chunk_lowbyte: u16 = 0x0041;
const k_ut_poison: u32 = 7;
const k_ut_mixed_units: u32 = 14;

fn decodeOk(in: [*:0]const u8, want_units: u32, out: []u16) !void {
    var n: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.priv_utf8_to_utf16(in, out.ptr, @intCast(out.len), &n));
    try std.testing.expectEqual(want_units, n);
}

fn decodeRejects(in: [*:0]const u8) !void {
    var units: [k_ut_units]u16 = @splat(0);
    var n: u32 = k_ut_poison;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.priv_utf8_to_utf16(in, &units, k_ut_units, &n));
    try std.testing.expectEqual(@as(u32, 0), n);
}

test "fw_fs utf: one vector per UTF-8 sequence length" {
    var units: [k_ut_units]u16 = @splat(0);
    var back: [k_ut_bytes]u8 = @splat(0);

    const one = [_:0]u8{'A'};
    const two = [_:0]u8{ 0xC3, 0xA9 };
    const three = [_:0]u8{ 0xE4, 0xBD, 0xA0 };
    const four = [_:0]u8{ 0xF0, 0x9F, 0x98, 0x80 };

    try decodeOk(&one, 1, &units);
    try std.testing.expectEqual(k_ut_cp_1, units[0]);
    try std.testing.expectEqual(c.k_ra8_ok, c.priv_utf16_to_utf8(&units, 1, &back, k_ut_bytes));
    try std.testing.expectEqualStrings(&one, std.mem.sliceTo(&back, 0));

    try decodeOk(&two, 1, &units);
    try std.testing.expectEqual(k_ut_cp_2, units[0]);
    try std.testing.expectEqual(c.k_ra8_ok, c.priv_utf16_to_utf8(&units, 1, &back, k_ut_bytes));
    try std.testing.expectEqualStrings(&two, std.mem.sliceTo(&back, 0));

    try decodeOk(&three, 1, &units);
    try std.testing.expectEqual(k_ut_cp_3, units[0]);
    try std.testing.expectEqual(c.k_ra8_ok, c.priv_utf16_to_utf8(&units, 1, &back, k_ut_bytes));
    try std.testing.expectEqualStrings(&three, std.mem.sliceTo(&back, 0));

    try decodeOk(&four, 2, &units);
    try std.testing.expectEqual(k_ut_sur_hi_of_4, units[0]);
    try std.testing.expectEqual(k_ut_sur_lo_of_4, units[1]);
    try std.testing.expectEqual(c.k_ra8_ok, c.priv_utf16_to_utf8(&units, 2, &back, k_ut_bytes));
    try std.testing.expectEqualStrings(&four, std.mem.sliceTo(&back, 0));
}

test "fw_fs utf: a mixed-script name survives both directions" {
    const name = [_:0]u8{
        'C',  'a',  'f',  0xC3, 0xA9, ' ',
        0xE4, 0xBD, 0xA0, 0xE5, 0xA5, 0xBD,
        ' ',  0xF0, 0x9F, 0x98, 0x80, '.',
        't',  'x',  't',
    };
    var units: [k_ut_units]u16 = @splat(0);
    var back: [k_ut_bytes]u8 = @splat(0);
    try decodeOk(&name, k_ut_mixed_units, &units);
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.priv_utf16_to_utf8(&units, k_ut_mixed_units, &back, k_ut_bytes),
    );
    try std.testing.expectEqualStrings(&name, std.mem.sliceTo(&back, 0));
}

test "fw_fs utf: every malformed class is refused, not patched" {
    const cont_only = [_:0]u8{0x80};
    const five_byte = [_:0]u8{ 0xF8, 0x88, 0x80, 0x80, 0x80 };
    const trunc2 = [_:0]u8{0xC3};
    const trunc3 = [_:0]u8{ 0xE4, 0xBD };
    const bad_cont = [_:0]u8{ 0xC3, 'A' };
    const overlong2 = [_:0]u8{ 0xC0, 0x80 };
    const overlong3 = [_:0]u8{ 0xE0, 0x80, 0x80 };
    const surrogate = [_:0]u8{ 0xED, 0xA0, 0x80 };
    const overlong4 = [_:0]u8{ 0xF0, 0x80, 0x80, 0x80 };
    const past_max = [_:0]u8{ 0xF4, 0x90, 0x80, 0x80 };

    try decodeRejects(&cont_only);
    try decodeRejects(&five_byte);
    try decodeRejects(&trunc2);
    try decodeRejects(&trunc3);
    try decodeRejects(&bad_cont);
    try decodeRejects(&overlong2);
    try decodeRejects(&overlong3);
    try decodeRejects(&surrogate);
    try decodeRejects(&overlong4);
    try decodeRejects(&past_max);

    const max_ok = [_:0]u8{ 0xF4, 0x8F, 0xBF, 0xBF };
    var units: [k_ut_units]u16 = @splat(0);
    try decodeOk(&max_ok, 2, &units);
}

test "fw_fs utf: an unpaired surrogate is reported, not replaced" {
    var out: [k_ut_bytes]u8 = @splat(0);
    const lone_low = [_]u16{k_ut_sur_lo_of_4};
    const lone_high = [_]u16{k_ut_sur_hi_of_4};
    const high_then_a = [_]u16{ k_ut_sur_hi_of_4, 'A' };
    const high_then_hi = [_]u16{ k_ut_sur_hi_of_4, k_ut_unit_above_lo };
    const proper_pair = [_]u16{ k_ut_sur_hi_of_4, k_ut_sur_lo_of_4 };

    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.priv_utf16_to_utf8(&lone_low, 1, &out, k_ut_bytes));
    try std.testing.expectEqual(@as(u8, 0), out[0]);
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.priv_utf16_to_utf8(&lone_high, 1, &out, k_ut_bytes));
    try std.testing.expectEqual(@as(u8, 0), out[0]);
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.priv_utf16_to_utf8(&high_then_a, 2, &out, k_ut_bytes));
    try std.testing.expectEqual(@as(u8, 0), out[0]);
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.priv_utf16_to_utf8(&high_then_hi, 2, &out, k_ut_bytes));
    try std.testing.expectEqual(@as(u8, 0), out[0]);
    try std.testing.expectEqual(c.k_ra8_ok, c.priv_utf16_to_utf8(&proper_pair, 2, &out, k_ut_bytes));
    try std.testing.expectEqual(@as(usize, 4), std.mem.sliceTo(&out, 0).len);
}

test "fw_fs utf: capacity is tested per whole character" {
    var one_unit: [1]u16 = @splat(0);
    var n: u32 = 0;
    const bmp = [_:0]u8{ 0xC3, 0xA9 };
    const four = [_:0]u8{ 0xF0, 0x9F, 0x98, 0x80 };

    try std.testing.expectEqual(c.k_ra8_ok, c.priv_utf8_to_utf16(&bmp, &one_unit, 1, &n));
    try std.testing.expectEqual(@as(u32, 1), n);
    try std.testing.expectEqual(c.k_ra8_err_no_mem, c.priv_utf8_to_utf16(&four, &one_unit, 1, &n));
    try std.testing.expectEqual(@as(u32, 0), n);

    const units = [_]u16{k_ut_cp_2};
    var out: [4]u8 = @splat(0);
    try std.testing.expectEqual(c.k_ra8_ok, c.priv_utf16_to_utf8(&units, 1, &out, 3));
    try std.testing.expectEqual(@as(usize, 2), std.mem.sliceTo(&out, 0).len);
    try std.testing.expectEqual(c.k_ra8_err_no_mem, c.priv_utf16_to_utf8(&units, 1, &out, 2));
    try std.testing.expectEqual(@as(u8, 0), out[0]);
}

test "fw_fs utf: NULL argument guards" {
    var units: [k_ut_units]u16 = @splat(0);
    var n: u32 = 0;
    var out: [k_ut_bytes]u8 = @splat(0);

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.priv_utf8_to_utf16(null, &units, k_ut_units, &n));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.priv_utf8_to_utf16("A", null, k_ut_units, &n));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.priv_utf8_to_utf16("A", &units, k_ut_units, null));

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.priv_utf16_to_utf8(null, 1, &out, k_ut_bytes));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.priv_utf16_to_utf8(&units, 1, null, k_ut_bytes));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.priv_utf16_to_utf8(&units, 1, &out, 0));
}

test "fw_fs utf: up-case matches Unicode's simple mapping" {
    try std.testing.expectEqual(k_ut_up_upper_e, c.priv_exfat_upcase_unit(k_ut_up_lower_e));
    try std.testing.expectEqual(k_ut_up_capalpha, c.priv_exfat_upcase_unit(k_ut_up_alpha));
    try std.testing.expectEqual(k_ut_up_cyr_cap, c.priv_exfat_upcase_unit(k_ut_up_cyr_a));
    try std.testing.expectEqual(k_ut_up_fw_cap, c.priv_exfat_upcase_unit(k_ut_up_fw_a));
    try std.testing.expectEqual(k_ut_up_upper_e, c.priv_exfat_upcase_unit(k_ut_up_upper_e));
    try std.testing.expectEqual(k_ut_up_sharp_s, c.priv_exfat_upcase_unit(k_ut_up_sharp_s));
    try std.testing.expectEqual(k_ut_cp_3, c.priv_exfat_upcase_unit(k_ut_cp_3));
    try std.testing.expectEqual(k_ut_up_last, c.priv_exfat_upcase_unit(k_ut_up_last));
}

test "fw_fs utf: the ASCII fast path agrees with the table" {
    for (0..k_ut_ascii_count) |u_usize| {
        const u: u32 = @intCast(u_usize);
        var want: u16 = @intCast(u);
        if (u >= 'a' and u <= 'z') {
            want = @intCast(u - k_ut_case_delta);
        }
        try std.testing.expectEqual(want, c.priv_exfat_upcase_unit(@intCast(u)));
    }
    try std.testing.expectEqual(@as(u16, 0x7F), c.priv_exfat_upcase_unit(0x7F));
    try std.testing.expectEqual(@as(u16, 0x80), c.priv_exfat_upcase_unit(0x80));
}

test "fw_fs utf: case-insensitive comparison across the BMP" {
    const lower = [_]u16{ k_ut_up_lower_e, 'b', k_ut_up_alpha };
    const upper = [_]u16{ k_ut_up_upper_e, 'B', k_ut_up_capalpha };
    const other = [_]u16{ k_ut_up_upper_e, 'B', k_ut_up_cyr_cap };

    try std.testing.expectEqual(@as(u8, 1), c.priv_utf16_ieq(&lower, 3, &upper, 3));
    try std.testing.expectEqual(@as(u8, 0), c.priv_utf16_ieq(&lower, 3, &upper, 2));
    try std.testing.expectEqual(@as(u8, 0), c.priv_utf16_ieq(&lower, 3, &other, 3));

    const emoji_a = [_]u16{ k_ut_sur_hi_of_4, k_ut_sur_lo_of_4 };
    const emoji_b = [_]u16{ k_ut_sur_hi_of_4, k_ut_sur_lo_of_4 };
    try std.testing.expectEqual(@as(u8, 1), c.priv_utf16_ieq(&emoji_a, 2, &emoji_b, 2));
}

test "fw_fs utf: the ASCII-only predicate" {
    const ascii = [_]u16{ 'A', 0x7F, 'z' };
    const nonascii = [_]u16{ 'A', 0x80, 'z' };
    try std.testing.expectEqual(@as(u8, 1), c.priv_utf16_all_ascii(&ascii, 3));
    try std.testing.expectEqual(@as(u8, 0), c.priv_utf16_all_ascii(&nonascii, 3));
    try std.testing.expectEqual(@as(u8, 1), c.priv_utf16_all_ascii(&ascii, 0));
}

test "fw_fs utf: an exFAT name slice folds a non-ASCII unit" {
    var entry: [c.k_exfat_entry_bytes]u8 = @splat(0);
    c.priv_wr16(@ptrCast(&entry[c.k_exfat_name_off]), k_ut_chunk_mapped);
    const same = [_]u16{k_ut_chunk_mapped};
    const lowbyte = [_]u16{k_ut_chunk_lowbyte};
    try std.testing.expectEqual(@as(u8, 1), c.priv_exfat_name_chunk_eq(&entry, &same, 0, 1));
    try std.testing.expectEqual(@as(u8, 0), c.priv_exfat_name_chunk_eq(&entry, &lowbyte, 0, 1));

    c.priv_wr16(@ptrCast(&entry[c.k_exfat_name_off]), k_ut_up_lower_e);
    const upper = [_]u16{k_ut_up_upper_e};
    try std.testing.expectEqual(@as(u8, 1), c.priv_exfat_name_chunk_eq(&entry, &upper, 0, 1));
}
