// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Cross-target Zig port of `libs/fw_fmt/tests/fw_fmt_smoke.c`.
//! Exercises `inc/fw_fmt_io.h` via translate-c and pins the ABI contract shapes.

const std = @import("std");
const c = @import("c");

comptime {
    if (@sizeOf(c.fw_fmt_source_t) < @sizeOf(c.fw_fmt_pread_fn) + @sizeOf(u64)) {
        @compileError("source shape lost its positioned read or its size");
    }
    if (@sizeOf(c.fw_fmt_sink_t) < @sizeOf(c.fw_fmt_sink_write_fn)) {
        @compileError("sink shape lost its append callback");
    }
    if (@sizeOf(c.fw_fmt_spool_t) < @sizeOf(c.fw_fmt_pread_fn)) {
        @compileError("spool shape lost its post-seal reader");
    }
    if (@sizeOf(c.fw_fmt_transaction_t) < @sizeOf(?*anyopaque)) {
        @compileError("transaction shape lost its ops pointer");
    }
    const ExpectedPread = ?*const fn (?*anyopaque, u64, [*c]u8, usize, [*c]usize) callconv(.c) c.ra8_err_t;
    if (c.fw_fmt_pread_fn != ExpectedPread) {
        @compileError("fw_fmt_pread_fn drifted from documented read-at shape");
    }
}

test "fw_fmt_io contract shapes compile cleanly" {
    try std.testing.expect(@sizeOf(c.fw_fmt_source_t) >= @sizeOf(c.fw_fmt_pread_fn) + @sizeOf(u64));
    try std.testing.expect(@sizeOf(c.fw_fmt_sink_t) >= @sizeOf(c.fw_fmt_sink_write_fn));
    try std.testing.expect(@sizeOf(c.fw_fmt_spool_t) >= @sizeOf(c.fw_fmt_pread_fn));
    try std.testing.expect(@sizeOf(c.fw_fmt_transaction_t) >= @sizeOf(?*anyopaque));
}
