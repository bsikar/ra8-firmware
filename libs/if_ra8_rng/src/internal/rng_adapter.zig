//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure adapter logic behind `fw_if_rng_ra8.h`.
//!
//! Queries `ra8_rsip_get_backend(k_ra8_rsip_op_trng)` and delegates word-sized
//! draws to `ra8_rsip_trng_read`. Fails closed with `not_supported` without
//! mutating the caller's buffer whenever the hardware TRNG backend is absent.

const std = @import("std");
const Err = @import("err").Err;

pub const rsip_op_trng: u8 = 0;
pub const rsip_backend_unsupported: u8 = 0;
pub const rsip_backend_software: u8 = 1;
pub const rsip_backend_hardware: u8 = 2;
pub const trng_word_bytes: usize = 4;
const max_word_chunk: usize = std.math.maxInt(u32) & ~@as(usize, trng_word_bytes - 1);

fn scrub(buf: []u8) void {
    const vbuf: []volatile u8 = buf;
    for (vbuf) |*b| b.* = 0;
}

pub fn ready(ops: anytype, out_ready: ?*bool) u16 {
    const out = out_ready orelse return Err.invalid_arg;
    out.* = ops.getBackend(rsip_op_trng) == rsip_backend_hardware;
    return Err.ok;
}

pub fn fill(ops: anytype, out: ?[*]u8, len: usize) u16 {
    if (len == 0) return Err.ok;
    const dst = out orelse return Err.invalid_arg;

    // Never touch `dst` unless a real hardware TRNG backend is active.
    if (ops.getBackend(rsip_op_trng) != rsip_backend_hardware) {
        return Err.not_supported;
    }

    const tail_len = len % trng_word_bytes;
    const full_len = len - tail_len;

    // Draw any trailing partial word into a private stack word first so an
    // immediate TRNG failure leaves `dst` completely untouched.
    var tail_word: [trng_word_bytes]u8 = @splat(0);
    defer scrub(&tail_word);
    if (tail_len != 0) {
        const tail_rc = ops.trngRead(&tail_word, trng_word_bytes);
        if (tail_rc != Err.ok) return tail_rc;
    }

    var offset: usize = 0;
    while (offset < full_len) {
        const remaining = full_len - offset;
        const chunk: u32 = @intCast(@min(remaining, max_word_chunk));
        const rc = ops.trngRead(dst + offset, chunk);
        if (rc != Err.ok) return rc;
        offset += chunk;
    }

    if (tail_len != 0) {
        @memcpy(dst[full_len .. full_len + tail_len], tail_word[0..tail_len]);
    }
    return Err.ok;
}
