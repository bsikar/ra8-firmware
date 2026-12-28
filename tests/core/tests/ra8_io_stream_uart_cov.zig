// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

const std = @import("std");
const fw_core = @import("fw_core");
const ra8_io = @import("ra8_io");
const mocks = @import("ra8_test_mocks");
const soc = @import("ra8_regs");

const io_poison_written: u32 = 0xFFFFFFFF;
const uart_cov_channel: u8 = 0;
const uart_cov_test_byte: u8 = 0x41;

fn fixtureSeedTdre() void {
    mocks.ra8_fake_mmap_reset();
    const reg = soc.sci.ra8_sci(uart_cov_channel).?;
    reg.*.CSR = @as(u32, 1) << @as(u5, @intCast(soc.sci.ra8_sci_csr_bit_tdre));
}

test "uart write success: out_written supplied" {
    mocks.ra8_fake_mmap_reset();

    var s: ra8_io.stream.Stream = .{};
    var state: ra8_io.stream_uart.State = undefined;
    try std.testing.expectEqual(
        @as(fw_core.err.Err, fw_core.err.ok),
        ra8_io.stream_uart.ra8_io_stream_uart_init(&s, &state, uart_cov_channel),
    );

    const buf = [_]u8{uart_cov_test_byte};
    var written: u32 = io_poison_written;
    try std.testing.expectEqual(@as(fw_core.err.Err, fw_core.err.ok), ra8_io.stream.ra8_io_stream_write(&s, &buf, 0, &written));
    try std.testing.expectEqual(@as(u32, 0), written);
}

test "uart write success: out_written nullptr" {
    mocks.ra8_fake_mmap_reset();

    var s: ra8_io.stream.Stream = .{};
    var state: ra8_io.stream_uart.State = undefined;
    try std.testing.expectEqual(
        @as(fw_core.err.Err, fw_core.err.ok),
        ra8_io.stream_uart.ra8_io_stream_uart_init(&s, &state, uart_cov_channel),
    );

    const buf = [_]u8{uart_cov_test_byte};
    try std.testing.expectEqual(@as(fw_core.err.Err, fw_core.err.ok), ra8_io.stream.ra8_io_stream_write(&s, &buf, 0, null));
}

test "uart write one byte: TDRE pre-seeded, out_written supplied" {
    fixtureSeedTdre();

    var s: ra8_io.stream.Stream = .{};
    var state: ra8_io.stream_uart.State = undefined;
    try std.testing.expectEqual(
        @as(fw_core.err.Err, fw_core.err.ok),
        ra8_io.stream_uart.ra8_io_stream_uart_init(&s, &state, uart_cov_channel),
    );

    const buf = [_]u8{uart_cov_test_byte};
    var written: u32 = 0;
    try std.testing.expectEqual(@as(fw_core.err.Err, fw_core.err.ok), ra8_io.stream.ra8_io_stream_write(&s, &buf, 1, &written));
    try std.testing.expectEqual(@as(u32, 1), written);
}

test "uart flush: returns ok in off-target mode" {
    mocks.ra8_fake_mmap_reset();

    var s: ra8_io.stream.Stream = .{};
    var state: ra8_io.stream_uart.State = undefined;
    try std.testing.expectEqual(
        @as(fw_core.err.Err, fw_core.err.ok),
        ra8_io.stream_uart.ra8_io_stream_uart_init(&s, &state, uart_cov_channel),
    );
    try std.testing.expectEqual(@as(fw_core.err.Err, fw_core.err.ok), ra8_io.stream.ra8_io_stream_flush(&s));
}
