// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/fuzz/src/fuzz_ra8_decomp_limits.c`.

const std = @import("std");
const c = @import("fuzz_bench_test_compat");
const fuzz_common = @import("fuzz_common.zig");

const input_cap: usize = 256;

fn fzU64(data: []const u8, idx: usize) u64 {
    var v: u64 = 0;
    const off = idx * 8;
    var i: usize = 0;
    while (i < 8) : (i += 1) {
        const at = off + i;
        if (at >= data.len) break;
        v |= @as(u64, data[at]) << @intCast(8 * i);
    }
    return v;
}

fn fuzzOne(data: []const u8) !void {
    fuzz_common.installLogSink();
    if (data.len == 0 or data.len > input_cap) return;

    var lim: c.ra8_decomp_limits_t = .{};
    lim.max_output_bytes = fzU64(data, 0);
    lim.max_ratio = @truncate(fzU64(data, 1));
    lim.ratio_grace_bytes = @truncate(fzU64(data, 2));
    lim.max_entries = @truncate(fzU64(data, 3));
    lim.max_iterations = @truncate(fzU64(data, 4));
    lim.max_depth = @truncate(fzU64(data, 5));

    const comp = fzU64(data, 6);
    const outb = fzU64(data, 7);

    var b: c.ra8_decomp_budget_t = .{};
    if (c.ra8_decomp_budget_init(&b, &lim) != c.k_ra8_ok) {
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_decomp_budget_init(&b, null));
    }
    _ = c.ra8_decomp_check_declared(&b.limits, comp, outb);
    _ = c.ra8_decomp_budget_charge_output(&b, comp, outb);
    _ = c.ra8_decomp_budget_charge_output(&b, comp, outb);
    _ = c.ra8_decomp_budget_charge_entry(&b);
    _ = c.ra8_decomp_budget_charge_iter(&b);
    if (c.ra8_decomp_budget_enter(&b) == c.k_ra8_ok) {
        c.ra8_decomp_budget_leave(&b);
    }
    c.ra8_decomp_budget_leave(&b);
}

const seed_zeros: [64]u8 = @splat(0);
const seed_max: [64]u8 = @splat(0xFF);
const seed_valid = [_]u8{
    0x00, 0x10, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
    0x10, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
    0x00, 0x04, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
    0x08, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
    0x64, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
    0x04, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
    0x20, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
    0x00, 0x02, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
};
const corpus = [_][]const u8{ &seed_zeros, &seed_max, &seed_valid };

test "decomp_limits budget invariants hold under arbitrary inputs" {
    for (corpus) |item| try fuzzOne(item);
}

test "fuzz: decomp_limits budget accounting" {
    const one = struct {
        fn one(_: void, smith: *std.testing.Smith) anyerror!void {
            var buf: [input_cap]u8 = undefined;
            try fuzzOne(fuzz_common.nextInput(smith, &buf));
        }
    }.one;
    const seeds = comptime fuzz_common.frameAll(&corpus);
    try std.testing.fuzz({}, one, .{ .corpus = &seeds });
}
