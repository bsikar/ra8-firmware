// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Integration test: fw_rtos + wear-levelling demo bring-up.

const std = @import("std");
const err = fw_core.err;
const mocks = @import("ra8_test_mocks");
const hal = @import("ra8_hal");
const soc = @import("ra8_regs");
const defs = @import("mock_test_defs.zig");
const board = @import("ra8_board_ek_ra8d2");
const fw_core = @import("fw_core");

const sys_oscsf_all_ready: u8 = 0xFF;
const test_lx_baud: u32 = 115200;
const test_lx_burnin_iters: u8 = 5;

fn resetWorld() void {
    mocks.ra8_fake_mmap_reset();
    mocks.ra8_fake_mmio_reset();
    fw_core.pin_validator.reset();
    soc.system.ra8_sys_oscsf().* = sys_oscsf_all_ready;
}

test "rtos_wear_level_demo: pre-kernel CGC + SysTick" {
    resetWorld();
    try std.testing.expectEqual(err.ok, hal.abi.ra8_cgc_init());
    var hz: u32 = 0;
    try std.testing.expectEqual(err.ok, hal.abi.ra8_cgc_get_clock_hz(defs.ra8_clock_id_cpuclk0, &hz));
    try std.testing.expectEqual(err.ok, fw_core.time.init(hz));
}

// MC/DC: Decision `ra8_board_uart_console_init() != k_ra8_ok` (baud=115200 ok vector).
test "rtos_wear_level_demo: console init at 115200" {
    resetWorld();
    try std.testing.expectEqual(err.ok, hal.abi.ra8_cgc_init());
    try std.testing.expectEqual(err.ok, board.abi.ra8_board_uart_console_init(test_lx_baud));
}

// MC/DC: Decision `ra8_board_uart_console_write != k_ra8_ok` (ok-loop vector).
test "rtos_wear_level_demo: console heartbeat N iterations" {
    resetWorld();
    try std.testing.expectEqual(err.ok, hal.abi.ra8_cgc_init());
    try std.testing.expectEqual(err.ok, board.abi.ra8_board_uart_console_init(test_lx_baud));
    const heartbeat = "[lx] cycle\r\n";
    const sci_reg = soc.sci.ra8_sci(@intCast(defs.ra8_board_uart_console_sci_channel));
    var i: u8 = 0;
    while (i < test_lx_burnin_iters) : (i += 1) {
        sci_reg.?.CSR = @as(u32, 1) << @intCast(soc.sci.ra8_sci_csr_bit_tdre);
        try std.testing.expectEqual(
            err.ok,
            board.abi.ra8_board_uart_console_write(heartbeat.ptr, heartbeat.len),
        );
    }
}

// MC/DC: Decision `ra8_board_uart_console_init() != ok` (baud=0 reject vector).
test "rtos_wear_level_demo: console init rejects baud=0" {
    resetWorld();
    try std.testing.expectEqual(err.ok, hal.abi.ra8_cgc_init());
    try std.testing.expect(board.abi.ra8_board_uart_console_init(0) != err.ok);
}

// MC/DC: Decision `initialized == false` / wait timeout in console_write.
test "rtos_wear_level_demo: console write before init rejected" {
    resetWorld();
    const s = "panic\r\n";
    try std.testing.expectEqual(
        err.ok,
        mocks.ra8_fake_mmio_fail_wait(&soc.sci.ra8_sci(@intCast(defs.ra8_board_uart_console_sci_channel)).?.CSR),
    );
    try std.testing.expect(board.abi.ra8_board_uart_console_write(s.ptr, s.len) != err.ok);
}

test "rtos_wear_level_demo: console flush before init returns cleanly" {
    resetWorld();
    _ = board.abi.ra8_board_uart_console_flush();
}
