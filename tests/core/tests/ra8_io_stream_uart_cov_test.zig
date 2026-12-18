// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/core/src/test_ra8_io_stream_uart_cov.c`.

const std = @import("std");
const c = @import("core_if_test_compat");
const soc = @import("soc_ra8");

const k_io_poison_written: u32 = 0xFFFFFFFF;
const k_uart_cov_channel: u8 = 0;
const k_uart_cov_test_byte: u8 = 0x41;

fn internalFixtureSeedTdre() void {
    c.ra8_fake_mmap_reset();
    const reg = soc.sci.ra8_sci(k_uart_cov_channel).?;
    reg.*.CSR = @as(u32, 1) << @as(u5, @intCast(soc.sci.k_ra8_sci_csr_bit_tdre));
}

test "uart write success: out_written supplied" {
    c.ra8_fake_mmap_reset();

    var s: c.ra8_io_stream_t = .{};
    var state: c.ra8_io_stream_uart_state_t = .{};
    try std.testing.expectEqual(
        @as(c.ra8_err_t, c.k_ra8_ok),
        c.ra8_io_stream_uart_init(&s, &state, k_uart_cov_channel),
    );

    const buf = [_]u8{k_uart_cov_test_byte};
    var written: u32 = k_io_poison_written;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_io_stream_write(&s, &buf, 0, &written));
    try std.testing.expectEqual(@as(u32, 0), written);
}

test "uart write success: out_written nullptr" {
    c.ra8_fake_mmap_reset();

    var s: c.ra8_io_stream_t = .{};
    var state: c.ra8_io_stream_uart_state_t = .{};
    try std.testing.expectEqual(
        @as(c.ra8_err_t, c.k_ra8_ok),
        c.ra8_io_stream_uart_init(&s, &state, k_uart_cov_channel),
    );

    const buf = [_]u8{k_uart_cov_test_byte};
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_io_stream_write(&s, &buf, 0, null));
}

test "uart write one byte: TDRE pre-seeded, out_written supplied" {
    internalFixtureSeedTdre();

    var s: c.ra8_io_stream_t = .{};
    var state: c.ra8_io_stream_uart_state_t = .{};
    try std.testing.expectEqual(
        @as(c.ra8_err_t, c.k_ra8_ok),
        c.ra8_io_stream_uart_init(&s, &state, k_uart_cov_channel),
    );

    const buf = [_]u8{k_uart_cov_test_byte};
    var written: u32 = 0;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_io_stream_write(&s, &buf, 1, &written));
    try std.testing.expectEqual(@as(u32, 1), written);
}

test "uart flush: returns ok in off-target mode" {
    c.ra8_fake_mmap_reset();

    var s: c.ra8_io_stream_t = .{};
    var state: c.ra8_io_stream_uart_state_t = .{};
    try std.testing.expectEqual(
        @as(c.ra8_err_t, c.k_ra8_ok),
        c.ra8_io_stream_uart_init(&s, &state, k_uart_cov_channel),
    );
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_io_stream_flush(&s));
}
