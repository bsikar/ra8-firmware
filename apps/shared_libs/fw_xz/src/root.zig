//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Public Zig API for the freestanding bounded-memory XZ/LZMA2 decoder.
//! Zero dynamic allocation; caller provides both the decoder state (or scratch
//! buffer) and the dictionary sliding-window buffer.

const std = @import("std");

pub const crc = @import("crc.zig");
pub const vli = @import("vli.zig");
pub const bcj = @import("bcj.zig");
pub const lzma = @import("lzma.zig");
pub const lzma2 = @import("lzma2.zig");
pub const budget = @import("budget.zig");
pub const stream = @import("stream.zig");

pub const Decoder = stream.Decoder;
pub const Config = stream.Config;
pub const CheckType = stream.CheckType;
pub const Error = stream.Error;
pub const StepResult = stream.StepResult;
pub const StepStatus = stream.StepStatus;
pub const Limits = budget.Limits;
pub const ChargeHook = budget.ChargeHook;
pub const magic = stream.magic;

pub const k_state_reserve: usize = 64 * 1024;
pub const k_read_chunk: usize = 512;
pub const k_out_window: usize = 4096;

comptime {
    if (@sizeOf(Decoder) > 48 * 1024) {
        @compileError("fw_xz.Decoder exceeds 48 KiB state reserve budget");
    }
}

/// Positioned byte-reader callback (matches `unarch_read_fn` semantics).
pub const ReadFn = *const fn (ctx: ?*anyopaque, offset: u64, dst: []u8) usize;

/// Decode a complete XZ stream from a contiguous slice `in` into `out` using
/// caller-supplied `dict_buf` and `dec` state. Rejects trailing bytes when
/// `config.allow_concatenated == false`.
pub fn decodeSlice(
    dec: *Decoder,
    in: []const u8,
    out: []u8,
    dict_buf: []u8,
    config: Config,
) Error!usize {
    try dec.initInPlace(dict_buf, config);

    var in_pos: usize = 0;
    var out_pos: usize = 0;

    while (true) {
        const res = try dec.step(in[in_pos..], out[out_pos..]);
        in_pos += res.in_used;
        out_pos += res.out_used;

        if (res.status == .stream_end) {
            if (!config.allow_concatenated and in_pos < in.len) {
                return error.TrailingData;
            }
            return out_pos;
        }

        if (res.in_used == 0 and res.out_used == 0) {
            if (in_pos == in.len and config.allow_concatenated) {
                try dec.finishConcatenated();
                return out_pos;
            }
            if (out_pos == out.len) {
                return error.OutputBufferTooSmall;
            }
            return error.TruncatedInput;
        }
    }
}

/// Stream-unwrap an XZ stream from a positioned `ReadFn` backing of `size`
/// bytes into `out` using fixed 512-byte input refills and 4096-byte output
/// windows (matching `unarch_xz_unwrap` semantics and budget charging).
pub fn unwrap(
    dec: *Decoder,
    read_fn: ReadFn,
    ctx: ?*anyopaque,
    size: u64,
    out: []u8,
    dict_buf: []u8,
    config: Config,
) Error!usize {
    if (size == 0 or out.len == 0) return error.TruncatedInput;
    try dec.initInPlace(dict_buf, config);

    var in_off: u64 = 0;
    var out_pos: usize = 0;
    var chunk: [k_read_chunk]u8 = undefined;

    while (true) {
        const remain = size - in_off;
        var want: usize = @intCast(@min(remain, @as(u64, k_read_chunk)));
        if (want > 0) {
            var got = read_fn(ctx, in_off, chunk[0..want]);
            if (got > want) got = want; // clamp hostile over-reporting reader
            if (got == 0) return error.TruncatedInput;
            want = got;
        }

        const space = out.len - out_pos;
        const owin = @min(space, k_out_window);
        const res = try dec.step(chunk[0..want], out[out_pos .. out_pos + owin]);
        in_off += res.in_used;
        out_pos += res.out_used;

        if (res.status == .stream_end) {
            if (!config.allow_concatenated and in_off < size) {
                return error.TrailingData;
            }
            return out_pos;
        }

        if (res.in_used == 0 and res.out_used == 0) {
            if (in_off == size and config.allow_concatenated) {
                try dec.finishConcatenated();
                return out_pos;
            }
            if (out_pos == out.len) {
                return error.OutputBufferTooSmall;
            }
            return error.TruncatedInput;
        }
    }
}

test {
    _ = crc;
    _ = vli;
    _ = bcj;
    _ = lzma;
    _ = lzma2;
    _ = budget;
    _ = stream;
}
