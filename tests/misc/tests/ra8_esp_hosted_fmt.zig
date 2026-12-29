// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Unit tests for `ra8_esp_hosted_fmt`.
//! Drives `ep.fmt.fmtParse`, `ep.fmt.fmtUtoa`, and
//! `ep.fmt.fmtFormat` across all MC/DC vectors.

const std = @import("std");
const ep = @import("ra8_c6proto").esp_port;

const t_fmt_digits_cap: usize = 32;
const t_fmt_line_cap: usize = 256;
const t_fmt_long_str: usize = 100;
const t_fmt_u64_dec_width: u8 = 20;

const t_fmt_u32_max: u32 = 4294967295;
const t_fmt_hex_sample: u32 = 0xDEADBEEF;
const t_fmt_size_sample: usize = 99;

const t_fmt_int_sample: i32 = 42;
const t_fmt_small_int_sample: i32 = 7;
const t_fmt_wide_sample: i32 = 1234;

const t_fmt_u64_above_u32: u64 = 4294967296;
const t_fmt_i64_below_neg_u32: i64 = -4294967296;

fn assertText(want: []const u8, got: []const u8, written: u32) !void {
    try std.testing.expectEqualStrings(want, std.mem.sliceTo(got, 0));
    try std.testing.expectEqual(@as(u32, @intCast(want.len)), written);
}

test "fmt utoa guards" {
    var digits: [t_fmt_digits_cap]u8 = @splat(0);

    try std.testing.expectEqual(@as(u8, 0), ep.fmt.fmtUtoa(null, 42, 10, false));
    try std.testing.expectEqual(@as(u8, 0), ep.fmt.fmtUtoa(&digits, 42, 1, false));
    try std.testing.expectEqual(@as(u8, 0), ep.fmt.fmtUtoa(&digits, 42, 17, false));

    try std.testing.expectEqual(@as(u8, 2), ep.fmt.fmtUtoa(&digits, 42, 10, false));
    try assertText("42", &digits, 2);

    // The two admissible bounds themselves are accepted, not merely interior bases.
    try std.testing.expectEqual(@as(u8, 6), ep.fmt.fmtUtoa(&digits, 42, 2, false));
    try assertText("101010", &digits, 6);
    try std.testing.expectEqual(@as(u8, 2), ep.fmt.fmtUtoa(&digits, 42, 16, false));
    try assertText("2a", &digits, 2);
}

test "fmt utoa rendering" {
    var digits: [t_fmt_digits_cap]u8 = @splat(0);

    try std.testing.expectEqual(@as(u8, 1), ep.fmt.fmtUtoa(&digits, 0, 10, false));
    try assertText("0", &digits, 1);

    try std.testing.expectEqual(@as(u8, 4), ep.fmt.fmtUtoa(&digits, 1234, 10, false));
    try assertText("1234", &digits, 4);

    try std.testing.expectEqual(@as(u8, 2), ep.fmt.fmtUtoa(&digits, 255, 16, false));
    try assertText("ff", &digits, 2);
    try std.testing.expectEqual(@as(u8, 2), ep.fmt.fmtUtoa(&digits, 255, 16, true));
    try assertText("FF", &digits, 2);

    const u64_max: u64 = std.math.maxInt(u64);
    try std.testing.expectEqual(
        t_fmt_u64_dec_width,
        ep.fmt.fmtUtoa(&digits, u64_max, 10, false),
    );
    try assertText("18446744073709551615", &digits, t_fmt_u64_dec_width);
    try std.testing.expectEqual(@as(u8, 16), ep.fmt.fmtUtoa(&digits, u64_max, 16, true));
    try assertText("FFFFFFFFFFFFFFFF", &digits, 16);
}

test "fmt parse guards and flags" {
    var spec: ep.types.FmtSpec = .{};

    try std.testing.expect(!ep.fmt.fmtParse(null, &spec));
    try std.testing.expect(!ep.fmt.fmtParse("d", null));
    try std.testing.expect(!ep.fmt.fmtParse(null, null));

    try std.testing.expect(ep.fmt.fmtParse("d", &spec));
    try std.testing.expect(!spec.zero_pad);
    try std.testing.expect(!spec.left_justify);
    try std.testing.expectEqual(@as(u8, 'd'), spec.conv);
    try std.testing.expectEqual(@as(u8, 1), spec.consumed);

    try std.testing.expect(ep.fmt.fmtParse("0d", &spec));
    try std.testing.expect(spec.zero_pad);
    try std.testing.expect(!spec.left_justify);
    try std.testing.expectEqual(@as(u8, 2), spec.consumed);

    try std.testing.expect(ep.fmt.fmtParse("-d", &spec));
    try std.testing.expect(!spec.zero_pad);
    try std.testing.expect(spec.left_justify);
    try std.testing.expectEqual(@as(u8, 2), spec.consumed);

    try std.testing.expect(ep.fmt.fmtParse("0-d", &spec));
    try std.testing.expect(spec.zero_pad);
    try std.testing.expect(spec.left_justify);
    try std.testing.expectEqual(@as(u8, 3), spec.consumed);
}

test "fmt parse width and length" {
    var spec: ep.types.FmtSpec = .{};

    try std.testing.expect(ep.fmt.fmtParse("d", &spec));
    try std.testing.expectEqual(@as(u16, 0), spec.width);
    try std.testing.expectEqual(ep.types.FmtLen.int, spec.len);

    try std.testing.expect(ep.fmt.fmtParse("8d", &spec));
    try std.testing.expectEqual(@as(u16, 8), spec.width);
    try std.testing.expectEqual(@as(u8, 2), spec.consumed);

    try std.testing.expect(ep.fmt.fmtParse("999d", &spec));
    try std.testing.expectEqual(ep.types.ra8_esp_hosted_fmt_width_max, spec.width);
    try std.testing.expectEqual(@as(u8, 4), spec.consumed);

    // '.' < '0' stops the width scan and makes the conversion unsupported.
    try std.testing.expect(!ep.fmt.fmtParse(".5d", &spec));

    try std.testing.expect(ep.fmt.fmtParse("ld", &spec));
    try std.testing.expectEqual(ep.types.FmtLen.long, spec.len);
    try std.testing.expectEqual(@as(u8, 2), spec.consumed);

    try std.testing.expect(ep.fmt.fmtParse("lld", &spec));
    try std.testing.expectEqual(ep.types.FmtLen.llong, spec.len);
    try std.testing.expectEqual(@as(u8, 3), spec.consumed);

    try std.testing.expect(ep.fmt.fmtParse("zu", &spec));
    try std.testing.expectEqual(ep.types.FmtLen.size, spec.len);
    try std.testing.expectEqual(@as(u8, 2), spec.consumed);

    // 13 flag chars: flag scanner stops at 12, width scanner reads 13th '0' as width 0.
    try std.testing.expect(ep.fmt.fmtParse("0000000000000d", &spec));
    try std.testing.expect(spec.zero_pad);
    try std.testing.expectEqual(@as(u16, 0), spec.width);
    try std.testing.expectEqual(@as(u8, 14), spec.consumed);
}

test "fmt parse conversion set" {
    var spec: ep.types.FmtSpec = .{};
    const supported = [_][*:0]const u8{ "d", "i", "u", "x", "X", "c", "s", "p", "%" };

    for (supported) |fmt| {
        try std.testing.expect(ep.fmt.fmtParse(fmt, &spec));
        try std.testing.expectEqual(fmt[0], spec.conv);
        try std.testing.expectEqual(@as(u8, 1), spec.consumed);
    }

    try std.testing.expect(!ep.fmt.fmtParse("f", &spec));
    try std.testing.expectEqual(@as(u8, 0), spec.conv);
    try std.testing.expectEqual(@as(u8, 0), spec.consumed);
    try std.testing.expect(!ep.fmt.fmtParse("n", &spec));

    try std.testing.expect(!ep.fmt.fmtParse("", &spec));
    try std.testing.expect(!ep.fmt.fmtParse("08", &spec));
}

test "fmt format guards" {
    var line: [t_fmt_line_cap]u8 = @splat(0);

    try std.testing.expectEqual(@as(u32, 1), ep.fmt.fmtFormat(&line, line.len, "x", .{}));
    try assertText("x", &line, 1);

    try std.testing.expectEqual(@as(u32, 0), ep.fmt.fmtFormat(null, line.len, "x", .{}));

    // Zero capacity must leave the buffer untouched.
    line[0] = 'Z';
    try std.testing.expectEqual(@as(u32, 0), ep.fmt.fmtFormat(&line, 0, "x", .{}));
    try std.testing.expectEqual(@as(u8, 'Z'), line[0]);

    // Null format still NUL-terminates when cap > 0.
    line[0] = 'Z';
    try std.testing.expectEqual(@as(u32, 0), ep.fmt.fmtFormat(&line, line.len, null, .{}));
    try std.testing.expectEqual(@as(u8, 0), line[0]);
}

test "fmt format conversions" {
    var line: [t_fmt_line_cap]u8 = @splat(0);
    var digits: [t_fmt_digits_cap]u8 = @splat(0);

    try assertText("hello", &line, ep.fmt.fmtFormat(&line, line.len, "hello", .{}));
    try assertText("42", &line, ep.fmt.fmtFormat(&line, line.len, "{d}", .{t_fmt_int_sample}));
    try assertText("-7", &line, ep.fmt.fmtFormat(&line, line.len, "{d}", .{-t_fmt_small_int_sample}));
    try assertText("4294967295", &line, ep.fmt.fmtFormat(&line, line.len, "{d}", .{t_fmt_u32_max}));
    try assertText("deadbeef", &line, ep.fmt.fmtFormat(&line, line.len, "{x}", .{t_fmt_hex_sample}));
    try assertText("DEADBEEF", &line, ep.fmt.fmtFormat(&line, line.len, "{X}", .{t_fmt_hex_sample}));
    try assertText("Z", &line, ep.fmt.fmtFormat(&line, line.len, "{c}", .{@as(u8, 'Z')}));
    try assertText("abc", &line, ep.fmt.fmtFormat(&line, line.len, "{s}", .{"abc"}));
    try assertText("%", &line, ep.fmt.fmtFormat(&line, line.len, "%", .{}));

    try assertText(
        "4294967296",
        &line,
        ep.fmt.fmtFormat(&line, line.len, "{d}", .{t_fmt_u64_above_u32}),
    );
    try assertText(
        "-4294967296",
        &line,
        ep.fmt.fmtFormat(&line, line.len, "{d}", .{t_fmt_i64_below_neg_u32}),
    );
    try assertText(
        "99",
        &line,
        ep.fmt.fmtFormat(&line, line.len, "{d}", .{t_fmt_size_sample}),
    );

    const address: u64 = @intFromPtr(&line);
    const n = ep.fmt.fmtUtoa(&digits, address, 16, false);
    try std.testing.expect(n > 0);
    try assertText(
        std.mem.sliceTo(&digits, 0),
        &line,
        ep.fmt.fmtFormat(&line, line.len, "{x}", .{address}),
    );
}

test "fmt format negative extremes" {
    var line: [t_fmt_line_cap]u8 = @splat(0);

    try assertText(
        "-2147483648",
        &line,
        ep.fmt.fmtFormat(&line, line.len, "{d}", .{std.math.minInt(i32)}),
    );
    try assertText(
        "2147483647",
        &line,
        ep.fmt.fmtFormat(&line, line.len, "{d}", .{std.math.maxInt(i32)}),
    );
    try assertText("-1", &line, ep.fmt.fmtFormat(&line, line.len, "{d}", .{@as(i32, -1)}));
    try assertText("0", &line, ep.fmt.fmtFormat(&line, line.len, "{d}", .{@as(i32, 0)}));
}

test "fmt format padding" {
    var line: [t_fmt_line_cap]u8 = @splat(0);
    const u_sample: u32 = @intCast(t_fmt_int_sample);
    const u_wide: u32 = @intCast(t_fmt_wide_sample);

    try assertText("   42", &line, ep.fmt.fmtFormat(&line, line.len, "{d: >5}", .{u_sample}));
    try assertText("00042", &line, ep.fmt.fmtFormat(&line, line.len, "{d:0>5}", .{u_sample}));
    try assertText("42   ", &line, ep.fmt.fmtFormat(&line, line.len, "{d: <5}", .{u_sample}));
    try assertText("   -7", &line, ep.fmt.fmtFormat(&line, line.len, "{d: >5}", .{-t_fmt_small_int_sample}));

    try assertText("1234", &line, ep.fmt.fmtFormat(&line, line.len, "{d: >1}", .{u_wide}));

    try assertText("      ab", &line, ep.fmt.fmtFormat(&line, line.len, "{s: >8}", .{"ab"}));
    try assertText("ab      ", &line, ep.fmt.fmtFormat(&line, line.len, "{s: <8}", .{"ab"}));
    try assertText("   Z", &line, ep.fmt.fmtFormat(&line, line.len, "{c: >4}", .{@as(u8, 'Z')}));
}

test "fmt format truncation" {
    const cap: u32 = 4;
    var small: [cap]u8 = @splat(0);

    const written = ep.fmt.fmtFormat(&small, cap, "abcdef", .{});
    try std.testing.expectEqual(cap - 1, written);
    try std.testing.expectEqual(@as(u8, 0), small[cap - 1]);
    try assertText("abc", &small, written);

    const n = ep.fmt.fmtFormat(&small, cap, "{d}", .{@as(i32, 123456)});
    try std.testing.expectEqual(cap - 1, n);
    try assertText("123", &small, n);

    small[0] = 'Z';
    try std.testing.expectEqual(@as(u32, 0), ep.fmt.fmtFormat(&small, 1, "abc", .{}));
    try std.testing.expectEqual(@as(u8, 0), small[0]);
}

test "fmt format bounded string" {
    var line: [ep.types.ra8_esp_hosted_fmt_width_max + 1]u8 = @splat(0);
    var long_text: [t_fmt_long_str]u8 = @splat('a');

    const written = ep.fmt.fmtFormat(&line, line.len, "{s}", .{&long_text});
    try std.testing.expectEqual(@as(u32, ep.types.ra8_esp_hosted_fmt_width_max), written);
    try std.testing.expectEqual(@as(usize, ep.types.ra8_esp_hosted_fmt_width_max), std.mem.sliceTo(&line, 0).len);
    try std.testing.expectEqual(@as(u8, 'a'), line[0]);
}
