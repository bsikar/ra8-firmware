// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Cross-target pure-Zig smoke test for `libs/fw_fmt`.
//! Pins the streaming I/O ABI contract shapes exported by `fw_fmt`.

const std = @import("std");
const fw_fmt = @import("fw_fmt");

comptime {
    if (@sizeOf(fw_fmt.Source) < @sizeOf(?fw_fmt.PreadFn) + @sizeOf(u64)) {
        @compileError("source shape lost its positioned read or its size");
    }
    if (@sizeOf(fw_fmt.Sink) < @sizeOf(?fw_fmt.SinkWriteFn)) {
        @compileError("sink shape lost its append callback");
    }
    if (@sizeOf(fw_fmt.Spool) < @sizeOf(?fw_fmt.PreadFn)) {
        @compileError("spool shape lost its post-seal reader");
    }
    if (@sizeOf(fw_fmt.Transaction) < @sizeOf(?*anyopaque)) {
        @compileError("transaction shape lost its ops pointer");
    }
    const ExpectedPread = *const fn (?*anyopaque, u64, ?[*]u8, usize, ?*usize) callconv(.c) fw_fmt.Ra8Err;
    if (fw_fmt.PreadFn != ExpectedPread) {
        @compileError("fw_fmt.PreadFn drifted from documented read-at shape");
    }
}

test "fw_fmt_io contract shapes compile cleanly" {
    try std.testing.expect(@sizeOf(fw_fmt.Source) >= @sizeOf(?fw_fmt.PreadFn) + @sizeOf(u64));
    try std.testing.expect(@sizeOf(fw_fmt.Sink) >= @sizeOf(?fw_fmt.SinkWriteFn));
    try std.testing.expect(@sizeOf(fw_fmt.Spool) >= @sizeOf(?fw_fmt.PreadFn));
    try std.testing.expect(@sizeOf(fw_fmt.Transaction) >= @sizeOf(?*anyopaque));
}
