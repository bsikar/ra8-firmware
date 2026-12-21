// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Pure-Zig fuzz harness for `fw_imgdec.codec` (replaces legacy `fuzz_ra8_stb_image.c`).

const std = @import("std");
const codec = @import("fw_imgdec_codec");
const fuzz_common = @import("fuzz_common.zig");

const max_input: usize = 1 << 20;
const max_pixels: u64 = 512 * 512;
const scratch_bytes: usize = 16 * 1024 * 1024;
const max_dst_bytes: usize = 512 * 512 * 3;

var s_in_buf: [max_input]u8 = undefined;
var s_scratch: [scratch_bytes]u8 align(16) = undefined;
var s_dst: [max_dst_bytes]u8 = undefined;

fn fuzzOne(data: []const u8) void {
    if (data.len == 0 or data.len > max_input) return;

    const info = codec.probe(data) catch return;
    if (info.width == 0 or info.height == 0) return;
    if (@as(u64, info.width) * @as(u64, info.height) > max_pixels) return;

    var scratch = codec.ScratchArena.init(&s_scratch);
    _ = codec.decode(data, &scratch, &s_dst, .{
        .pixel_format = .rgb888,
        .max_width = 512,
        .max_height = 512,
    }) catch return;
}

const seed_png_hdr = [_]u8{ 0x89, 'P', 'N', 'G', 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D, 'I', 'H', 'D', 'R' };
const seed_bmp_hdr = [_]u8{ 'B', 'M', 0x36, 0x00, 0x00, 0x00 };
const corpus = [_][]const u8{ &seed_png_hdr, &seed_bmp_hdr };

test "stb_image handles truncated headers safely" {
    for (corpus) |item| fuzzOne(item);
}

test "fuzz: stb_image decoder" {
    const one = struct {
        fn one(_: void, smith: *std.testing.Smith) anyerror!void {
            fuzzOne(fuzz_common.nextInput(smith, &s_in_buf));
        }
    }.one;
    const seeds = comptime fuzz_common.frameAll(&corpus);
    try std.testing.fuzz({}, one, .{ .corpus = &seeds });
}
