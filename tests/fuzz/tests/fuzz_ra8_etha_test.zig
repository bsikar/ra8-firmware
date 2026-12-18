// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/fuzz/src/fuzz_ra8_etha.c`.

const std = @import("std");
const c = @import("fuzz_bench_test_compat");
const fuzz_common = @import("fuzz_common.zig");

const max_input: usize = 2048;

fn fuzzOne(data: []const u8) void {
    fuzz_common.installLogSink();
    if (data.len == 0 or data.len > max_input) return;

    var dst: [c.k_eff_mac_bytes]u8 = @splat(0);
    var src: [c.k_eff_mac_bytes]u8 = @splat(0);
    var etype: u16 = 0;
    _ = c.eff_parse_eth_header(data.ptr, @intCast(data.len), &dst, &src, &etype);
}

const seed_short = [_]u8{ 0x01, 0x02, 0x03 };
const seed_eth = [_]u8{
    0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF,
    0x00, 0x11, 0x22, 0x33, 0x44, 0x55,
    0x08, 0x00, 0x45, 0x00,
};
const corpus = [_][]const u8{ &seed_short, &seed_eth };

test "etha header parser handles short and valid frames" {
    for (corpus) |item| fuzzOne(item);
}

test "fuzz: etha ethernet frame header parser" {
    const one = struct {
        fn one(_: void, smith: *std.testing.Smith) anyerror!void {
            var buf: [max_input]u8 = undefined;
            fuzzOne(fuzz_common.nextInput(smith, &buf));
        }
    }.one;
    const seeds = comptime fuzz_common.frameAll(&corpus);
    try std.testing.fuzz({}, one, .{ .corpus = &seeds });
}
