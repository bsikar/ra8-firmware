// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/misc/src/test_ra8_esp_hosted_fmt.c`.
//! Drives `priv_ra8_esp_hosted_fmt_parse`, `priv_ra8_esp_hosted_fmt_utoa`, and
//! `priv_ra8_esp_hosted_fmt_vformat` across all MC/DC vectors.

const std = @import("std");
const c = @import("misc_part2_esp_compat");

const k_t_fmt_digits_cap: usize = 32;
const k_t_fmt_line_cap: usize = 256;
const k_t_fmt_long_str: usize = 100;
const k_t_fmt_u64_dec_width: u8 = 20;

const k_t_fmt_u32_max: u32 = 4294967295;
const k_t_fmt_hex_sample: u32 = 0xDEADBEEF;
const k_t_fmt_size_sample: usize = 99;

const k_t_fmt_int_sample: c_int = 42;
const k_t_fmt_small_int_sample: c_int = 7;
const k_t_fmt_wide_sample: c_int = 1234;

const k_t_fmt_i64_above_u32: c_ulong = 4294967296;
const k_t_fmt_i64_below_neg_u32: c_longlong = -4294967296;

fn vaArgFor(comptime Fn: type, comptime idx: usize, ap: *std.builtin.VaList) @typeInfo(Fn).@"fn".param_types[idx].? {
    const Target = @typeInfo(Fn).@"fn".param_types[idx].?;
    return switch (@typeInfo(Target)) {
        .pointer => if (@typeInfo(std.builtin.VaList) == .pointer) @ptrCast(ap.*) else @ptrCast(ap),
        else => @bitCast(ap.*),
    };
}

fn internalFormat(out: [*c]u8, cap: u32, fmt: [*c]const u8, ...) callconv(.c) u32 {
    var ap = @cVaStart();
    defer @cVaEnd(&ap);
    return c.priv_ra8_esp_hosted_fmt_vformat(
        out,
        cap,
        fmt,
        vaArgFor(@TypeOf(c.priv_ra8_esp_hosted_fmt_vformat), 3, &ap),
    );
}

fn internalAssertText(want: []const u8, got: []const u8, written: u32) !void {
    const got_z: [*:0]const u8 = @ptrCast(got.ptr);
    try std.testing.expectEqualStrings(want, std.mem.span(got_z));
    try std.testing.expectEqual(@as(u32, @intCast(want.len)), written);
}

test "fmt utoa guards" {
    var digits: [k_t_fmt_digits_cap]u8 = @splat(0);

    try std.testing.expectEqual(@as(u8, 0), c.priv_ra8_esp_hosted_fmt_utoa(null, 42, 10, false));
    try std.testing.expectEqual(@as(u8, 0), c.priv_ra8_esp_hosted_fmt_utoa(&digits, 42, 1, false));
    try std.testing.expectEqual(@as(u8, 0), c.priv_ra8_esp_hosted_fmt_utoa(&digits, 42, 17, false));

    try std.testing.expectEqual(@as(u8, 2), c.priv_ra8_esp_hosted_fmt_utoa(&digits, 42, 10, false));
    try internalAssertText("42", &digits, 2);

    // The two admissible bounds themselves are accepted, not merely interior bases.
    try std.testing.expectEqual(@as(u8, 6), c.priv_ra8_esp_hosted_fmt_utoa(&digits, 42, 2, false));
    try internalAssertText("101010", &digits, 6);
    try std.testing.expectEqual(@as(u8, 2), c.priv_ra8_esp_hosted_fmt_utoa(&digits, 42, 16, false));
    try internalAssertText("2a", &digits, 2);
}

test "fmt utoa rendering" {
    var digits: [k_t_fmt_digits_cap]u8 = @splat(0);

    try std.testing.expectEqual(@as(u8, 1), c.priv_ra8_esp_hosted_fmt_utoa(&digits, 0, 10, false));
    try internalAssertText("0", &digits, 1);

    try std.testing.expectEqual(@as(u8, 4), c.priv_ra8_esp_hosted_fmt_utoa(&digits, 1234, 10, false));
    try internalAssertText("1234", &digits, 4);

    try std.testing.expectEqual(@as(u8, 2), c.priv_ra8_esp_hosted_fmt_utoa(&digits, 255, 16, false));
    try internalAssertText("ff", &digits, 2);
    try std.testing.expectEqual(@as(u8, 2), c.priv_ra8_esp_hosted_fmt_utoa(&digits, 255, 16, true));
    try internalAssertText("FF", &digits, 2);

    const u64_max: u64 = std.math.maxInt(u64);
    try std.testing.expectEqual(
        k_t_fmt_u64_dec_width,
        c.priv_ra8_esp_hosted_fmt_utoa(&digits, u64_max, 10, false),
    );
    try internalAssertText("18446744073709551615", &digits, k_t_fmt_u64_dec_width);
    try std.testing.expectEqual(@as(u8, 16), c.priv_ra8_esp_hosted_fmt_utoa(&digits, u64_max, 16, true));
    try internalAssertText("FFFFFFFFFFFFFFFF", &digits, 16);
}

test "fmt parse guards and flags" {
    var spec = std.mem.zeroes(c.ra8_esp_hosted_fmt_spec_t);

    try std.testing.expect(!c.priv_ra8_esp_hosted_fmt_parse(null, &spec));
    try std.testing.expect(!c.priv_ra8_esp_hosted_fmt_parse("d", null));
    try std.testing.expect(!c.priv_ra8_esp_hosted_fmt_parse(null, null));

    try std.testing.expect(c.priv_ra8_esp_hosted_fmt_parse("d", &spec));
    try std.testing.expect(!spec.zero_pad);
    try std.testing.expect(!spec.left_justify);
    try std.testing.expectEqual(@as(u8, 'd'), spec.conv);
    try std.testing.expectEqual(@as(u8, 1), spec.consumed);

    try std.testing.expect(c.priv_ra8_esp_hosted_fmt_parse("0d", &spec));
    try std.testing.expect(spec.zero_pad);
    try std.testing.expect(!spec.left_justify);
    try std.testing.expectEqual(@as(u8, 2), spec.consumed);

    try std.testing.expect(c.priv_ra8_esp_hosted_fmt_parse("-d", &spec));
    try std.testing.expect(!spec.zero_pad);
    try std.testing.expect(spec.left_justify);
    try std.testing.expectEqual(@as(u8, 2), spec.consumed);

    try std.testing.expect(c.priv_ra8_esp_hosted_fmt_parse("0-d", &spec));
    try std.testing.expect(spec.zero_pad);
    try std.testing.expect(spec.left_justify);
    try std.testing.expectEqual(@as(u8, 3), spec.consumed);
}

test "fmt parse width and length" {
    var spec = std.mem.zeroes(c.ra8_esp_hosted_fmt_spec_t);

    try std.testing.expect(c.priv_ra8_esp_hosted_fmt_parse("d", &spec));
    try std.testing.expectEqual(@as(u16, 0), spec.width);
    try std.testing.expectEqual(c.k_ra8_esp_hosted_fmt_len_int, spec.len);

    try std.testing.expect(c.priv_ra8_esp_hosted_fmt_parse("8d", &spec));
    try std.testing.expectEqual(@as(u16, 8), spec.width);
    try std.testing.expectEqual(@as(u8, 2), spec.consumed);

    try std.testing.expect(c.priv_ra8_esp_hosted_fmt_parse("999d", &spec));
    try std.testing.expectEqual(c.k_ra8_esp_hosted_fmt_width_max, spec.width);
    try std.testing.expectEqual(@as(u8, 4), spec.consumed);

    // '.' < '0' stops the width scan and makes the conversion unsupported.
    try std.testing.expect(!c.priv_ra8_esp_hosted_fmt_parse(".5d", &spec));

    try std.testing.expect(c.priv_ra8_esp_hosted_fmt_parse("ld", &spec));
    try std.testing.expectEqual(c.k_ra8_esp_hosted_fmt_len_long, spec.len);
    try std.testing.expectEqual(@as(u8, 2), spec.consumed);

    try std.testing.expect(c.priv_ra8_esp_hosted_fmt_parse("lld", &spec));
    try std.testing.expectEqual(c.k_ra8_esp_hosted_fmt_len_llong, spec.len);
    try std.testing.expectEqual(@as(u8, 3), spec.consumed);

    try std.testing.expect(c.priv_ra8_esp_hosted_fmt_parse("zu", &spec));
    try std.testing.expectEqual(c.k_ra8_esp_hosted_fmt_len_size, spec.len);
    try std.testing.expectEqual(@as(u8, 2), spec.consumed);

    // 13 flag chars: flag scanner stops at 12, width scanner reads 13th '0' as width 0.
    try std.testing.expect(c.priv_ra8_esp_hosted_fmt_parse("0000000000000d", &spec));
    try std.testing.expect(spec.zero_pad);
    try std.testing.expectEqual(@as(u16, 0), spec.width);
    try std.testing.expectEqual(@as(u8, 14), spec.consumed);
}

test "fmt parse conversion set" {
    var spec = std.mem.zeroes(c.ra8_esp_hosted_fmt_spec_t);
    const supported = [_][*:0]const u8{ "d", "i", "u", "x", "X", "c", "s", "p", "%" };

    for (supported) |fmt| {
        try std.testing.expect(c.priv_ra8_esp_hosted_fmt_parse(fmt, &spec));
        try std.testing.expectEqual(fmt[0], spec.conv);
        try std.testing.expectEqual(@as(u8, 1), spec.consumed);
    }

    try std.testing.expect(!c.priv_ra8_esp_hosted_fmt_parse("f", &spec));
    try std.testing.expectEqual(@as(u8, 0), spec.conv);
    try std.testing.expectEqual(@as(u8, 0), spec.consumed);
    try std.testing.expect(!c.priv_ra8_esp_hosted_fmt_parse("n", &spec));

    try std.testing.expect(!c.priv_ra8_esp_hosted_fmt_parse("", &spec));
    try std.testing.expect(!c.priv_ra8_esp_hosted_fmt_parse("08", &spec));
}

test "fmt vformat guards" {
    var line: [k_t_fmt_line_cap]u8 = @splat(0);

    try std.testing.expectEqual(@as(u32, 1), internalFormat(&line, line.len, "x"));
    try internalAssertText("x", &line, 1);

    try std.testing.expectEqual(@as(u32, 0), internalFormat(null, line.len, "x"));

    // Zero capacity must leave the buffer untouched.
    line[0] = 'Z';
    try std.testing.expectEqual(@as(u32, 0), internalFormat(&line, 0, "x"));
    try std.testing.expectEqual(@as(u8, 'Z'), line[0]);

    // Null format still NUL-terminates when cap > 0.
    line[0] = 'Z';
    try std.testing.expectEqual(@as(u32, 0), internalFormat(&line, line.len, null));
    try std.testing.expectEqual(@as(u8, 0), line[0]);
}

test "fmt vformat conversions" {
    var line: [k_t_fmt_line_cap]u8 = @splat(0);
    var digits: [k_t_fmt_digits_cap]u8 = @splat(0);

    try internalAssertText("hello", &line, internalFormat(&line, line.len, "hello"));
    try internalAssertText("42", &line, internalFormat(&line, line.len, "%d", k_t_fmt_int_sample));
    try internalAssertText("-7", &line, internalFormat(&line, line.len, "%i", -k_t_fmt_small_int_sample));
    try internalAssertText("4294967295", &line, internalFormat(&line, line.len, "%u", k_t_fmt_u32_max));
    try internalAssertText("deadbeef", &line, internalFormat(&line, line.len, "%x", k_t_fmt_hex_sample));
    try internalAssertText("DEADBEEF", &line, internalFormat(&line, line.len, "%X", k_t_fmt_hex_sample));
    try internalAssertText("Z", &line, internalFormat(&line, line.len, "%c", @as(c_int, 'Z')));
    try internalAssertText("abc", &line, internalFormat(&line, line.len, "%s", @as([*c]const u8, "abc")));
    try internalAssertText("(null)", &line, internalFormat(&line, line.len, "%s", @as([*c]const u8, null)));
    try internalAssertText("%", &line, internalFormat(&line, line.len, "%%"));

    try internalAssertText(
        "4294967296",
        &line,
        internalFormat(&line, line.len, "%lu", k_t_fmt_i64_above_u32),
    );
    try internalAssertText(
        "-4294967296",
        &line,
        internalFormat(&line, line.len, "%lld", k_t_fmt_i64_below_neg_u32),
    );
    try internalAssertText(
        "99",
        &line,
        internalFormat(&line, line.len, "%zu", k_t_fmt_size_sample),
    );

    const address: u64 = @intFromPtr(&line);
    const n = c.priv_ra8_esp_hosted_fmt_utoa(&digits, address, 16, false);
    try std.testing.expect(n > 0);
    const digits_z: [*:0]const u8 = @ptrCast(&digits);
    try internalAssertText(
        std.mem.span(digits_z),
        &line,
        internalFormat(&line, line.len, "%p", @as(?*anyopaque, @ptrCast(&line))),
    );
}

test "fmt vformat negative extremes" {
    var line: [k_t_fmt_line_cap]u8 = @splat(0);

    try internalAssertText(
        "-2147483648",
        &line,
        internalFormat(&line, line.len, "%d", @as(c_int, std.math.minInt(i32))),
    );
    try internalAssertText(
        "2147483647",
        &line,
        internalFormat(&line, line.len, "%d", @as(c_int, std.math.maxInt(i32))),
    );
    try internalAssertText("-1", &line, internalFormat(&line, line.len, "%d", @as(c_int, -1)));
    try internalAssertText("0", &line, internalFormat(&line, line.len, "%d", @as(c_int, 0)));
}

test "fmt vformat padding" {
    var line: [k_t_fmt_line_cap]u8 = @splat(0);

    try internalAssertText("   42", &line, internalFormat(&line, line.len, "%5d", k_t_fmt_int_sample));
    try internalAssertText("00042", &line, internalFormat(&line, line.len, "%05d", k_t_fmt_int_sample));
    try internalAssertText("42   ", &line, internalFormat(&line, line.len, "%-5d", k_t_fmt_int_sample));
    try internalAssertText("42   ", &line, internalFormat(&line, line.len, "%-05d", k_t_fmt_int_sample));

    try internalAssertText("1234", &line, internalFormat(&line, line.len, "%1d", k_t_fmt_wide_sample));

    try internalAssertText("      ab", &line, internalFormat(&line, line.len, "%8s", @as([*c]const u8, "ab")));
    try internalAssertText("ab      ", &line, internalFormat(&line, line.len, "%-8s", @as([*c]const u8, "ab")));
    try internalAssertText("   Z", &line, internalFormat(&line, line.len, "%4c", @as(c_int, 'Z')));
}

test "fmt vformat truncation" {
    const cap: u32 = 4;
    var small: [cap]u8 = @splat(0);

    const written = internalFormat(&small, cap, "abcdef");
    try std.testing.expectEqual(cap - 1, written);
    try std.testing.expectEqual(@as(u8, 0), small[cap - 1]);
    try internalAssertText("abc", &small, written);

    const n = internalFormat(&small, cap, "%d", @as(c_int, 123456));
    try std.testing.expectEqual(cap - 1, n);
    try internalAssertText("123", &small, n);

    small[0] = 'Z';
    try std.testing.expectEqual(@as(u32, 0), internalFormat(&small, 1, "abc"));
    try std.testing.expectEqual(@as(u8, 0), small[0]);
}

test "fmt vformat unsupported conversion" {
    var line: [k_t_fmt_line_cap]u8 = @splat(0);

    try internalAssertText(
        "%f|42",
        &line,
        internalFormat(&line, line.len, "%f|%d", k_t_fmt_int_sample),
    );
    try internalAssertText(
        "%n|7",
        &line,
        internalFormat(&line, line.len, "%n|%d", k_t_fmt_small_int_sample),
    );
    try internalAssertText("end%", &line, internalFormat(&line, line.len, "end%"));
}

test "fmt vformat bounded string" {
    var line: [k_t_fmt_line_cap]u8 = @splat(0);
    var long_text: [k_t_fmt_long_str + 1]u8 = @splat(0);
    @memset(long_text[0..k_t_fmt_long_str], 'a');

    const written = internalFormat(&line, line.len, "%s", @as([*c]const u8, &long_text));
    try std.testing.expectEqual(@as(u32, c.k_ra8_esp_hosted_fmt_width_max), written);
    const line_z: [*:0]const u8 = @ptrCast(&line);
    try std.testing.expectEqual(@as(usize, c.k_ra8_esp_hosted_fmt_width_max), std.mem.span(line_z).len);
    try std.testing.expectEqual(@as(u8, 'a'), line[0]);
}
