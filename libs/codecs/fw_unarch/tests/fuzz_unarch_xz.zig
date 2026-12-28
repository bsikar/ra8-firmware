//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Fuzz test for the bounded XZ decoder wrapper (`fuzz_unarch_xz.c`).

const std = @import("std");
const fw_core = @import("fw_core");
const unarch = @import("fw_unarch");
const ua = unarch.c_abi;

const unarch_xz_u_20: u5 = 20;
const cap_val: usize = @as(usize, 1) << unarch_xz_u_20;
const unarch_xz_u_1024: usize = 1024;
const unarch_xz_scratch_kib: usize = 320;

var s_input: [cap_val]u8 = undefined;
var s_arena: [cap_val]u8 = undefined;
var s_scratch: [unarch_xz_scratch_kib * unarch_xz_u_1024]u8 align(16) = undefined;

fn fuzzOne(_: void, smith: *std.testing.Smith) !void {
    const size: usize = smith.slice(&s_input);
    if (size == 0 or size > cap_val) return;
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
