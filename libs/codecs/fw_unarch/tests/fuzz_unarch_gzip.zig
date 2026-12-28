//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Fuzz test for the clean-room gzip member decoder (`fuzz_unarch_gzip.c`).

const std = @import("std");
const fw_core = @import("fw_core");
const unarch = @import("fw_unarch");
const ua = unarch.c_abi;

const unarch_gzip_u_20: u5 = 20;
const cap_val: usize = @as(usize, 1) << unarch_gzip_u_20;

var s_input: [cap_val]u8 = undefined;
var s_arena: [cap_val]u8 = undefined;

fn fuzzOne(_: void, smith: *std.testing.Smith) !void {
    const size: usize = smith.slice(&s_input);
    if (size == 0 or size > cap_val) return;
    var mem: unarch.Mem = .{
        .base = &s_input,
        .len = size,
    };
    var got: usize = 0;
    _ = ua.unarch_gzip_unwrap(
        ua.unarch_mem_read,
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
