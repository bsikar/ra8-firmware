// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/misc/src/test_ra8_board_ek_ra8d2_console_stream.c`.
//!
//! Ordering is load-bearing: the "console is down" test must run before the
//! bind test, because the console readiness flag is module state that only ever
//! goes from false to true.

const std = @import("std");
const c = @import("misc_part1_test_compat");
const board = @import("ra8_board_ek_ra8d2");
const fw_core = @import("fw_core");
const soc = @import("soc_ra8");

const k_cs_oscsf_all_ready: u8 = 0xFF;
const k_cs_csr_all_set: u32 = 0xFFFFFFFF;
const k_cs_console_baud: u32 = 115200;
const k_cs_tdr_data_mask: u32 = 0xFF;
const s_cs_payload = "ok";
const k_cs_payload_last_byte: u32 = 'k';

fn resetState() void {
    c.ra8_fake_mmap_reset();
    c.ra8_fake_mmio_reset();
    fw_core.pin_validator.reset();
}

fn bringConsoleUp() !void {
    soc.system.ra8_sys_oscsf().* = k_cs_oscsf_all_ready;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_cgc_init());
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_board_uart_console_init(k_cs_console_baud));
}

test "board_console_stream: null handle rejected" {
    resetState();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, board.console_stream.open(null));
}

test "board_console_stream: refuses to bind a console that is down" {
    resetState();
    var stream = std.mem.zeroes(c.ra8_io_stream_t);
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, board.console_stream.open(@ptrCast(&stream)));
    try std.testing.expect(stream.iface == null);
}

test "board_console_stream: bound sink reaches the console channel" {
    resetState();
    try bringConsoleUp();

    var stream = std.mem.zeroes(c.ra8_io_stream_t);
    try std.testing.expectEqual(c.k_ra8_ok, board.console_stream.open(@ptrCast(&stream)));
    try std.testing.expect(stream.iface != null);

    const console = soc.sci.ra8_sci(c.k_ra8_board_uart_console_sci_channel).?;
    console.*.CSR = k_cs_csr_all_set;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_stream_puts(&stream, s_cs_payload));
    try std.testing.expectEqual(k_cs_payload_last_byte, console.*.TDR & k_cs_tdr_data_mask);
}
