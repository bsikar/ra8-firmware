//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Fuzz test for the bounded XZ decoder wrapper (`fuzz_unarch_xz.c`).

const std = @import("std");
const fw_core = @import("fw_core");
const unarch = @import("fw_unarch");
const ua = unarch.c_abi;

const k_unarch_xz_u_20: u5 = 20;
const k_cap: usize = @as(usize, 1) << k_unarch_xz_u_20;
const k_unarch_xz_u_1024: usize = 1024;
const k_unarch_xz_scratch_kib: usize = 320;

var s_input: [k_cap]u8 = undefined;
var s_arena: [k_cap]u8 = undefined;
var s_scratch: [k_unarch_xz_scratch_kib * k_unarch_xz_u_1024]u8 align(16) = undefined;

fn fuzzOne(_: void, smith: *std.testing.Smith) !void {
    const size: usize = smith.slice(&s_input);
    if (size == 0 or size > k_cap) return;
    var mem: unarch.Mem = .{
        .base = &s_input,
        .len = size,
    };
    var got: usize = 0;
    _ = ua.unarch_xz_unwrap(
        ua.unarch_mem_read,
        &mem,
        @intCast(size),
        &s_arena,
        s_arena.len,
        &s_scratch,
        @intCast(s_scratch.len),
        null,
        &got,
    );
}

test "fuzz unarch_xz_unwrap" {
    try std.testing.fuzz({}, fuzzOne, .{});
}
