// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

const std = @import("std");
const c = @import("core_if_api");
const soc = @import("ra8_regs");

const io_poison_written: u32 = 0xFFFFFFFF;
const uart_cov_channel: u8 = 0;
const uart_cov_test_byte: u8 = 0x41;

fn fixtureSeedTdre() void {
    c.ra8_fake_mmap_reset();
    const reg = soc.sci.ra8_sci(uart_cov_channel).?;
    reg.*.CSR = @as(u32, 1) << @as(u5, @intCast(soc.sci.k_ra8_sci_csr_bit_tdre));
}

test "uart write success: out_written supplied" {
    c.ra8_fake_mmap_reset();

    var s: c.Ra8IoStream = .{};
    var state: c.Ra8IoStreamUartState = .{};
    try std.testing.expectEqual(
        @as(c.Ra8Err, c.k_ra8_ok),
        c.ra8_io_stream_uart_init(&s, &state, uart_cov_channel),
    );

    const buf = [_]u8{uart_cov_test_byte};
    var written: u32 = io_poison_written;
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_io_stream_write(&s, &buf, 0, &written));
    try std.testing.expectEqual(@as(u32, 0), written);
}

test "uart write success: out_written nullptr" {
    c.ra8_fake_mmap_reset();

    var s: c.Ra8IoStream = .{};
    var state: c.Ra8IoStreamUartState = .{};
    try std.testing.expectEqual(
        @as(c.Ra8Err, c.k_ra8_ok),
        c.ra8_io_stream_uart_init(&s, &state, uart_cov_channel),
    );

    const buf = [_]u8{uart_cov_test_byte};
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_io_stream_write(&s, &buf, 0, null));
}

test "uart write one byte: TDRE pre-seeded, out_written supplied" {
    fixtureSeedTdre();

    var s: c.Ra8IoStream = .{};
    var state: c.Ra8IoStreamUartState = .{};
    try std.testing.expectEqual(
        @as(c.Ra8Err, c.k_ra8_ok),
        c.ra8_io_stream_uart_init(&s, &state, uart_cov_channel),
    );

    const buf = [_]u8{uart_cov_test_byte};
    var written: u32 = 0;
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_io_stream_write(&s, &buf, 1, &written));
    try std.testing.expectEqual(@as(u32, 1), written);
}

test "uart flush: returns ok in off-target mode" {
    c.ra8_fake_mmap_reset();

    var s: c.Ra8IoStream = .{};
    var state: c.Ra8IoStreamUartState = .{};
    try std.testing.expectEqual(
        @as(c.Ra8Err, c.k_ra8_ok),
        c.ra8_io_stream_uart_init(&s, &state, uart_cov_channel),
    );
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_io_stream_flush(&s));
}
