// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/fuzz/src/fuzz_ra8_jpeg_sw.c`.

const std = @import("std");
const c = @import("fuzz_bench_test_compat");
const fuzz_common = @import("fuzz_common.zig");

const max_input: usize = 1 << 20;
const max_pixels: u32 = 256 * 256;
const out_bytes: usize = max_pixels * 3;

var s_in_buf: [max_input]u8 = undefined;
var s_out_buf: [out_bytes]u8 = undefined;

fn fuzzOne(data: []const u8) void {
    fuzz_common.installLogSink();
    if (data.len == 0 or data.len > max_input) return;

    var w: u16 = 0;
    var h: u16 = 0;
    _ = c.fw_jpeg_sw_get_dimensions(data.ptr, @intCast(data.len), &w, &h);
    if (w == 0 or h == 0 or (@as(u32, w) * @as(u32, h)) > max_pixels) return;

    var out_w: u16 = 0;
    var out_h: u16 = 0;
    _ = c.fw_jpeg_sw_decode(data.ptr, @intCast(data.len), &s_out_buf, s_out_buf.len, &out_w, &out_h);
}

const seed_empty = [_]u8{};
const seed_soi = [_]u8{ 0xFF, 0xD8, 0xFF, 0xD9 };
const seed_huge_sof = [_]u8{
    0xFF, 0xD8, 0xFF, 0xC0, 0x00, 0x0B, 0x08, 0x20, 0x00, 0x20, 0x00, 0x01, 0x01, 0x11, 0x00,
};
const seed_small_sof = [_]u8{
    0xFF, 0xD8, 0xFF, 0xC0, 0x00, 0x0B, 0x08, 0x00, 0x08, 0x00, 0x08, 0x01, 0x01, 0x11, 0x00,
};
const corpus = [_][]const u8{ &seed_empty, &seed_soi, &seed_huge_sof, &seed_small_sof };

test "jpeg_sw handles empty, truncated, and oversized headers safely" {
    for (corpus) |item| fuzzOne(item);
}

test "fuzz: jpeg_sw decoder" {
    const one = struct {
        fn one(_: void, smith: *std.testing.Smith) anyerror!void {
            fuzzOne(fuzz_common.nextInput(smith, &s_in_buf));
        }
    }.one;
    const seeds = comptime fuzz_common.frameAll(&corpus);
    try std.testing.fuzz({}, one, .{ .corpus = &seeds });
}
