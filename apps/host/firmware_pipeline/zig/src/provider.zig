//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure Zig allocation-free deterministic firmware image analysis stage.

const std = @import("std");

/// FNV-1a 64-bit offset basis.
pub const fnv_offset_basis: u64 = 0xcbf2_9ce4_8422_2325;
/// FNV-1a 64-bit prime.
pub const fnv_prime: u64 = 0x0000_0100_0000_01b3;

/// Fixed-layout summary computed over a complete non-empty firmware image.
pub const Summary = extern struct {
    /// Complete input length in bytes.
    byte_count: u64,
    /// Bytes equal to zero.
    zero_count: u64,
    /// Bytes equal to erased flash (`0xff`).
    erased_count: u64,
    /// FNV-1a 64-bit change-detection digest.
    fnv1a64: u64,
};

comptime {
    if (@sizeOf(Summary) != 32) @compileError("Summary ABI size mismatch");
    if (@alignOf(Summary) != 8) @compileError("Summary ABI alignment mismatch");
    if (@offsetOf(Summary, "fnv1a64") != 24) @compileError("Summary digest offset mismatch");
}

/// Analyze one non-empty firmware image.
///
/// Returns `null` for an empty image so ABI and CLI tests can prove empty-image
/// rejection preserves caller output unchanged.
pub fn analyze(image: []const u8) ?Summary {
    if (image.len == 0) return null;
    var result = Summary{
        .byte_count = image.len,
        .zero_count = 0,
        .erased_count = 0,
        .fnv1a64 = fnv_offset_basis,
    };
    for (image) |byte| {
        if (byte == 0) result.zero_count += 1;
        if (byte == 0xff) result.erased_count += 1;
        result.fnv1a64 ^= @as(u64, byte);
        result.fnv1a64 *%= fnv_prime;
    }
    return result;
}
