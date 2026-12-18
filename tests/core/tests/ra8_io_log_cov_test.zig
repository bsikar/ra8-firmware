// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/core/src/test_ra8_io_log_cov.c`.

const std = @import("std");
const c = @import("core_if_test_compat");

const k_t_log_cap: u32 = 128;

fn internalDiscardLogByte(context: ?*anyopaque, byte: u8) callconv(.c) void {
    _ = context;
    _ = byte;
}

test "attach rejects invalid" {
    c.ra8_log_set_byte_sink(internalDiscardLogByte, null);
    defer c.ra8_log_set_byte_sink(null, null);

    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.ra8_io_log_attach(null));

    var unbound: c.ra8_io_stream_t = .{}; // iface == null: never bound to a sink.
    try std.testing.expectEqual(
        @as(c.ra8_err_t, c.k_ra8_err_not_initialized),
        c.ra8_io_log_attach(&unbound),
    );
}

test "attach emit detach" {
    c.ra8_log_set_byte_sink(internalDiscardLogByte, null);
    defer c.ra8_log_set_byte_sink(null, null);

    var buf: [k_t_log_cap]u8 = @splat(0);
    var st: c.ra8_io_stream_ram_state_t = .{};
    var s: c.ra8_io_stream_t = .{};
    try std.testing.expectEqual(
        @as(c.ra8_err_t, c.k_ra8_ok),
        c.ra8_io_stream_ram_init(&s, &st, &buf, k_t_log_cap - 1),
    );

    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_io_log_attach(&s));
    c.ra8_log_init();
    c.ra8_log_error("IOL", "line");
    c.ra8_io_log_detach();

    var used: u32 = 0;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_io_stream_ram_used(&st, &used));
    try std.testing.expect(used > 0);
    const slice = buf[0..used];
    try std.testing.expect(std.mem.indexOf(u8, slice, "IOL") != null);
    try std.testing.expect(std.mem.indexOf(u8, slice, "line") != null);
}
