// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/fuzz/src/fuzz_ra8_stb_image.c`.

const std = @import("std");
const c = @import("fuzz_bench_test_compat");
const fuzz_common = @import("fuzz_common.zig");

const max_input: usize = 1 << 20;
const max_pixels: u64 = 512 * 512;
const scratch_bytes: usize = 16 * 1024 * 1024;
const req_rgb: c_int = 3;

var s_in_buf: [max_input]u8 = undefined;
var s_scratch: [scratch_bytes]u8 align(16) = undefined;

fn fuzzOne(data: []const u8) void {
    fuzz_common.installLogSink();
    if (data.len == 0 or data.len > max_input) return;

    var x: c_int = 0;
    var y: c_int = 0;
    var comp: c_int = 0;
    if (c.stbi_info_from_memory(data.ptr, @intCast(data.len), &x, &y, &comp) == 0) return;
    if (x <= 0 or y <= 0 or (@as(u64, @intCast(x)) * @as(u64, @intCast(y))) > max_pixels) return;

    var arena: c.ra8_img_arena_t = .{
        .base = &s_scratch,
        .cap = s_scratch.len,
        .offset = 0,
        .live = 0,
    };
    c.ra8_img_arena_bind(&arena);
    defer c.ra8_img_arena_unbind();

    var sx: c_int = 0;
    var sy: c_int = 0;
    var sc: c_int = 0;
    const pixels = c.stbi_load_from_memory(data.ptr, @intCast(data.len), &sx, &sy, &sc, req_rgb);
    if (pixels != null) {
        c.stbi_image_free(pixels);
    }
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
