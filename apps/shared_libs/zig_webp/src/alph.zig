//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! WebP ALPH chunk decoder (RFC 9649):
//! - Compression methods: 0 (raw uncompressed), 1 (VP8L lossless green channel)
//! - Filtering methods:   0 (none), 1 (horizontal), 2 (vertical), 3 (gradient)

const std = @import("std");
const arena_mod = @import("arena.zig");
const vp8l_mod = @import("vp8l.zig");

const ScratchArena = arena_mod.ScratchArena;

pub const AlphError = error{
    InvalidAlphaChunk,
    Truncated,
    ScratchExhausted,
} || vp8l_mod.Vp8lError;

pub const FilterMethod = enum(u2) {
    none = 0,
    horizontal = 1,
    vertical = 2,
    gradient = 3,
};

pub const CompressionMethod = enum(u2) {
    none = 0,
    lossless = 1,
    reserved2 = 2,
    reserved3 = 3,
};

pub fn decodeAlphaPlane(
    chunk: []const u8,
    width: u32,
    height: u32,
    arena: *ScratchArena,
) AlphError![]u8 {
    if (chunk.len < 1) return error.Truncated;
    const header = chunk[0];
    if ((header & 0xC0) != 0) return error.InvalidAlphaChunk;

    const compression: CompressionMethod = @fromBackingInt(@intCast(@as(u2, @truncate(header & 0x03))));
    const filter: FilterMethod = @fromBackingInt(@intCast(@as(u2, @truncate((header >> 2) & 0x03))));
    const payload = chunk[1..];

    const total = std.math.mul(usize, width, height) catch return error.ScratchExhausted;
    const out = try arena.alloc(u8, total);

    switch (compression) {
        .none => {
            if (payload.len < total) return error.Truncated;
            @memcpy(out, payload[0..total]);
        },
        .lossless => {
            const mark = arena.mark();
            defer arena.rewind(mark);
            const argb = try vp8l_mod.decodeRawStream(payload, width, height, arena);
            for (argb, 0..) |px, i| {
                out[i] = @truncate((px >> 8) & 0xff);
            }
        },
        .reserved2, .reserved3 => return error.InvalidAlphaChunk,
    }

    unfilter(out, width, height, filter);
    return out;
}

pub fn unfilter(plane: []u8, width: u32, height: u32, filter: FilterMethod) void {
    const w: usize = width;
    const h: usize = height;
    if (w == 0 or h == 0) return;

    switch (filter) {
        .none => {},
        .horizontal => {
            for (0..h) |y| {
                const row = y * w;
                if (y > 0) {
                    plane[row] +%= plane[row - w];
                }
                for (1..w) |x| {
                    plane[row + x] +%= plane[row + x - 1];
                }
            }
        },
        .vertical => {
            for (1..w) |x| {
                plane[x] +%= plane[x - 1];
            }
            for (1..h) |y| {
                const row = y * w;
                const prev = (y - 1) * w;
                for (0..w) |x| {
                    plane[row + x] +%= plane[prev + x];
                }
            }
        },
        .gradient => {
            for (1..w) |x| {
                plane[x] +%= plane[x - 1];
            }
            for (1..h) |y| {
                const row = y * w;
                const prev = (y - 1) * w;
                plane[row] +%= plane[prev];
                for (1..w) |x| {
                    const a: i32 = plane[row + x - 1];
                    const b: i32 = plane[prev + x];
                    const c: i32 = plane[prev + x - 1];
                    const pred_raw = a + b - c;
                    const pred: u8 = if (pred_raw < 0)
                        0
                    else if (pred_raw > 255)
                        255
                    else
                        @intCast(pred_raw);
                    plane[row + x] +%= pred;
                }
            }
        },
    }
}
