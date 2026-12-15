// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/core/src/test_ra8_boot_region.c`.

const std = @import("std");
const fw_core = @import("fw_core");

const k_brt_buf_bytes: usize = 16;
const k_brt_dirty: u8 = 0xA5;
const k_brt_guard: u8 = 0x5A;
const k_brt_span_first: usize = 4;
const k_brt_span_last: usize = 12;

fn brtDirtyFill(buf: []u8) void {
    @memset(buf, k_brt_dirty);
}

test "zero_region clears the half-open span only" {
    var buf: [k_brt_buf_bytes]u8 = undefined;
    brtDirtyFill(&buf);

    const err = fw_core.boot_region.zeroRegion(&buf[k_brt_span_first], &buf[k_brt_span_last]);
    try std.testing.expectEqual(@as(u16, fw_core.err.ok), err);

    for (0..k_brt_span_first) |i| {
        try std.testing.expectEqual(k_brt_dirty, buf[i]);
    }
    for (k_brt_span_first..k_brt_span_last) |i| {
        try std.testing.expectEqual(@as(u8, 0), buf[i]);
    }
    for (k_brt_span_last..k_brt_buf_bytes) |i| {
        try std.testing.expectEqual(k_brt_dirty, buf[i]);
    }
}

test "zero_region accepts an empty span and writes nothing" {
    var buf: [k_brt_buf_bytes]u8 = undefined;
    brtDirtyFill(&buf);

    const err = fw_core.boot_region.zeroRegion(&buf[k_brt_span_first], &buf[k_brt_span_first]);
    try std.testing.expectEqual(@as(u16, fw_core.err.ok), err);
    for (0..k_brt_buf_bytes) |i| {
        try std.testing.expectEqual(k_brt_dirty, buf[i]);
    }
}

test "zero_region rejects nullptr and a reversed span" {
    var buf: [k_brt_buf_bytes]u8 = @splat(k_brt_guard);

    try std.testing.expectEqual(
        @as(u16, fw_core.err.null_ptr),
        fw_core.boot_region.zeroRegion(null, &buf[k_brt_span_last]),
    );
    try std.testing.expectEqual(
        @as(u16, fw_core.err.null_ptr),
        fw_core.boot_region.zeroRegion(&buf[0], null),
    );
    try std.testing.expectEqual(
        @as(u16, fw_core.err.invalid_arg),
        fw_core.boot_region.zeroRegion(&buf[k_brt_span_last], &buf[k_brt_span_first]),
    );

    for (0..k_brt_buf_bytes) |i| {
        try std.testing.expectEqual(k_brt_guard, buf[i]);
    }
}

test "zero_sdram_bss clears the whole .sdram_data window" {
    var bytes: usize = 0;
    const window = fw_core.boot_region.testSdramWindow(&bytes);
    try std.testing.expect(window != null);
    try std.testing.expect(bytes > 0);

    const slice = @as([*]u8, @ptrCast(window))[0..bytes];
    brtDirtyFill(slice);
    try std.testing.expectEqual(@as(u16, fw_core.err.ok), fw_core.boot_region.zeroSdramBss());
    for (slice) |b| {
        try std.testing.expectEqual(@as(u8, 0), b);
    }
}
