//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Fuzz test for the clean-room gzip member decoder (`fuzz_unarch_gzip.c`).

const std = @import("std");
const c = @import("c");

const k_unarch_gzip_u_20: u5 = 20;
const k_cap: usize = @as(usize, 1) << k_unarch_gzip_u_20;

var s_input: [k_cap]u8 = undefined;
var s_arena: [k_cap]u8 = undefined;

fn fuzzOne(_: void, smith: *std.testing.Smith) !void {
    const size: usize = smith.slice(&s_input);
    if (size == 0 or size > k_cap) return;
    var mem: c.unarch_mem_t = .{
        .base = &s_input,
        .len = size,
    };
    var got: usize = 0;
    _ = c.unarch_gzip_unwrap(
        c.unarch_mem_read,
        &mem,
        @intCast(size),
        &s_arena,
        s_arena.len,
        null,
        &got,
    );
}

test "fuzz unarch_gzip_unwrap" {
    try std.testing.fuzz({}, fuzzOne, .{});
}
