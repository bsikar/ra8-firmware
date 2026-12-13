// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Cross-target Zig port of `libs/ra8_fmt/tests/ra8_fmt_smoke.c`.
//! Exercises `inc/ra8_fmt_io.h` via translate-c and pins the ABI contract shapes.

const std = @import("std");
const c = @import("c");

comptime {
    if (@sizeOf(c.ra8_fmt_source_t) < @sizeOf(c.ra8_fmt_pread_fn) + @sizeOf(u64)) {
        @compileError("source shape lost its positioned read or its size");
    }
    if (@sizeOf(c.ra8_fmt_sink_t) < @sizeOf(c.ra8_fmt_sink_write_fn)) {
        @compileError("sink shape lost its append callback");
    }
    if (@sizeOf(c.ra8_fmt_spool_t) < @sizeOf(c.ra8_fmt_pread_fn)) {
        @compileError("spool shape lost its post-seal reader");
    }
    if (@sizeOf(c.ra8_fmt_transaction_t) < @sizeOf(?*anyopaque)) {
        @compileError("transaction shape lost its ops pointer");
    }
    const ExpectedPread = ?*const fn (?*anyopaque, u64, [*c]u8, usize, [*c]usize) callconv(.c) c.ra8_err_t;
    if (c.ra8_fmt_pread_fn != ExpectedPread) {
        @compileError("ra8_fmt_pread_fn drifted from documented read-at shape");
    }
}

test "ra8_fmt_io contract shapes compile cleanly" {
    try std.testing.expect(@sizeOf(c.ra8_fmt_source_t) >= @sizeOf(c.ra8_fmt_pread_fn) + @sizeOf(u64));
    try std.testing.expect(@sizeOf(c.ra8_fmt_sink_t) >= @sizeOf(c.ra8_fmt_sink_write_fn));
    try std.testing.expect(@sizeOf(c.ra8_fmt_spool_t) >= @sizeOf(c.ra8_fmt_pread_fn));
    try std.testing.expect(@sizeOf(c.ra8_fmt_transaction_t) >= @sizeOf(?*anyopaque));
}
