// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Unit tests for `ra8_board_ek_ra8d2_console_stream`.
//!
//! Ordering is load-bearing: the "console is down" test must run before the
//! bind test, because the console readiness flag is module state that only ever
//! goes from false to true.

const std = @import("std");
const c = @import("misc_part1_api");
const board = @import("ra8_board_ek_ra8d2");
const fw_core = @import("fw_core");
const soc = @import("ra8_regs");

const cs_oscsf_all_ready: u8 = 0xFF;
const cs_csr_all_set: u32 = 0xFFFFFFFF;
const cs_console_baud: u32 = 115200;
const cs_tdr_data_mask: u32 = 0xFF;
const cs_payload = "ok";
const cs_payload_last_byte: u32 = 'k';

fn resetState() void {
    c.ra8_fake_mmap_reset();
    c.ra8_fake_mmio_reset();
    fw_core.pin_validator.reset();
}

fn bringConsoleUp() !void {
    soc.system.ra8_sys_oscsf().* = cs_oscsf_all_ready;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_cgc_init());
    try std.testing.expectEqual(c.k_ra8_ok, board.abi.ra8_board_uart_console_init(cs_console_baud));
}

test "board_console_stream: null handle rejected" {
    resetState();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, board.console_stream.open(null));
}

test "board_console_stream: refuses to bind a console that is down" {
    resetState();
    var stream: c.Ra8IoStream = .{};
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, board.console_stream.open(@ptrCast(&stream)));
    try std.testing.expect(stream.iface == null);
}

test "board_console_stream: bound sink reaches the console channel" {
    resetState();
    try bringConsoleUp();

    var stream: c.Ra8IoStream = .{};
    try std.testing.expectEqual(c.k_ra8_ok, board.console_stream.open(@ptrCast(&stream)));
    try std.testing.expect(stream.iface != null);

    const console = soc.sci.ra8_sci(c.k_ra8_board_uart_console_sci_channel).?;
    console.*.CSR = cs_csr_all_set;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_stream_puts(&stream, cs_payload));
    try std.testing.expectEqual(cs_payload_last_byte, console.*.TDR & cs_tdr_data_mask);
}
