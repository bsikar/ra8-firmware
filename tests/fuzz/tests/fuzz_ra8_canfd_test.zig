// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/fuzz/src/fuzz_ra8_canfd.c`.

const std = @import("std");
const c = @import("fuzz_bench_test_compat");
const soc = @import("soc_ra8");
const fuzz_common = @import("fuzz_common.zig");

const max_input: usize = 1024;
const header_bytes: usize = 12;
const channel: u8 = 0;

fn fuzzOne(data: []const u8) void {
    fuzz_common.installLogSink();
    if (data.len < header_bytes or data.len > max_input) return;

    c.ra8_fake_mmap_reset();
    if (c.ra8_canfd_init(channel) != c.k_ra8_ok) return;

    const id_word = std.mem.readInt(u32, data[0..4], .little);
    const ptr_word = std.mem.readInt(u32, data[4..8], .little);
    const fdsts_word = std.mem.readInt(u32, data[8..12], .little);
    const payload = data[header_bytes..];

    const reg = soc.canfd.ra8_canfd(channel) orelse return;
    reg.*.CFDRF[0].ID = id_word;
    reg.*.CFDRF[0].PTR = ptr_word;
    reg.*.CFDRF[0].FDSTS = fdsts_word;

    const copy_len = @min(payload.len, soc.canfd.k_ra8_canfd_data_bytes_max);
    for (payload[0..copy_len], 0..) |b, idx| {
        reg.*.CFDRF[0].DF[idx] = b;
    }
    reg.*.CFDRFSTS[0] &= ~@as(u32, soc.canfd.k_ra8_rfsts_bit_empty);

    var out: c.ra8_canfd_frame_t = .{};
    _ = c.ra8_canfd_receive(channel, &out);
}

const seed_classic = [_]u8{
    0x23, 0x01, 0x00, 0x00, // ID
    0x00, 0x00, 0x00, 0x80, // PTR (DLC=8)
    0x00, 0x00, 0x00, 0x00, // FDSTS
    1,    2,    3,    4,
    5,    6,    7,    8,
};
const seed_bad_dlc = [_]u8{
    0xFF, 0xFF, 0xFF, 0xFF,
    0x00, 0x00, 0x00, 0xF0,
    0xFF, 0x00, 0x00, 0x00,
    0xAA, 0xBB,
};
const corpus = [_][]const u8{ &seed_classic, &seed_bad_dlc };

test "canfd receive handles arbitrary RX FIFO frames safely" {
    for (corpus) |item| fuzzOne(item);
}

test "fuzz: canfd rx decode" {
    const one = struct {
        fn one(_: void, smith: *std.testing.Smith) anyerror!void {
            var buf: [max_input]u8 = undefined;
            fuzzOne(fuzz_common.nextInput(smith, &buf));
        }
    }.one;
    const seeds = comptime fuzz_common.frameAll(&corpus);
    try std.testing.fuzz({}, one, .{ .corpus = &seeds });
}
