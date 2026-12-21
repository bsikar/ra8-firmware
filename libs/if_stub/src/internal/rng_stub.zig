//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Host-only deterministic stub RNG profile (never cryptographic entropy).

var fill_count: usize = 0;

/// Fills `out` with `(i + fill_count) mod 256`; empty fills leave state unchanged.
pub fn fill(out: []u8) void {
    if (out.len == 0) return;

    for (out, 0..) |*byte, i| {
        byte.* = @truncate(i +% fill_count);
    }

    fill_count +%= 1;
}

pub fn ready() bool {
    return true;
}

pub fn fills() usize {
    return fill_count;
}

pub fn reset() void {
    fill_count = 0;
}
