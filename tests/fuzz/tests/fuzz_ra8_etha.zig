// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Fuzz tests for `fuzz_ra8_etha`.

const std = @import("std");
const fuzz_common = @import("fuzz_common.zig");

const max_input: usize = 2048;
const eff_mac_bytes: usize = 6;
const eff_hdr_bytes: usize = 14;
const eff_etype_off_high: usize = 12;
const eff_etype_off_low: usize = 13;

fn parseEthHeader(
    frame: []const u8,
    out_dst: *[eff_mac_bytes]u8,
    out_src: *[eff_mac_bytes]u8,
    out_etype: *u16,
) bool {
    if (frame.len < eff_hdr_bytes) return false;
    @memcpy(out_dst, frame[0..eff_mac_bytes]);
    @memcpy(out_src, frame[eff_mac_bytes .. eff_mac_bytes * 2]);
    out_etype.* = (@as(u16, frame[eff_etype_off_high]) << 8) |
        @as(u16, frame[eff_etype_off_low]);
    return true;
}

fn fuzzOne(data: []const u8) void {
    fuzz_common.installLogSink();
    if (data.len == 0 or data.len > max_input) return;

    var dst: [eff_mac_bytes]u8 = @splat(0);
    var src: [eff_mac_bytes]u8 = @splat(0);
    var etype: u16 = 0;
    _ = parseEthHeader(data, &dst, &src, &etype);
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
