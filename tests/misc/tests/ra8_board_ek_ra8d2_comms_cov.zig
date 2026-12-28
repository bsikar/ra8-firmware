// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Unit tests for `ra8_board_ek_ra8d2_comms_cov`.
//!
//! Test ordering is significant:
//! - uart_console_{write,read}_not_initialized must precede any successful uart_console_init.
//! - uart_console_init_pclka_below_minimum must precede cgc_init_with_oscsf_preseed.
//! - uart_console_read_no_byte_available initializes the console for uart_console_read_byte_available.

const std = @import("std");
const c = @import("misc_part1_api");
const board = @import("ra8_board_ek_ra8d2");
const fw_core = @import("fw_core");
const soc = @import("ra8_regs");

const board_poison_len: u8 = 0xAA;
const sys_oscsf_all_ready: u8 = 0xFF;

fn resetState() void {
    c.ra8_fake_mmap_reset();
    c.ra8_fake_mmio_reset();
    fw_core.pin_validator.reset();
}

fn cgcInitWithOscsfPreseed() void {
    soc.system.ra8_sys_oscsf().* = sys_oscsf_all_ready;
    _ = c.ra8_cgc_init();
}

test "mipi_dsi_init: phy ok -> dsi ok -> hs_clock times out (lines 154,155,167)" {
    resetState();
    soc.mipi_phy.ra8_mipi_phy_reg32(soc.mipi_phy.k_ra8_mipi_phy_off_sfr).* = soc.mipi_phy.k_ra8_mipi_phy_sfr_ready_mask;
    const err = c.ra8_board_mipi_dsi_init();
    try std.testing.expect(err != c.k_ra8_ok);
}

test "mipi_dsi_init: MSTP timeout propagates" {
    resetState();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_mstp_init());
    soc.mipi_phy.ra8_mipi_phy_reg32(soc.mipi_phy.k_ra8_mipi_phy_off_sfr).* = soc.mipi_phy.k_ra8_mipi_phy_sfr_ready_mask;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_fail_wait(&soc.mstp.ra8_mstp().*.MSTPCRC));
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, c.ra8_board_mipi_dsi_init());
    c.ra8_fake_mmio_reset();
}

test "uart_console_write: not-initialized returns error (line 270)" {
    const payload = "ping";
    const err = board.abi.ra8_board_uart_console_write(payload.ptr, payload.len);
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, err);
}

test "uart_console_read: not-initialized returns error (lines 287,288)" {
    var buf: [4]u8 = @splat(0);
    var out_len: usize = 0;
    const err = board.abi.ra8_board_uart_console_read(&buf, buf.len, &out_len);
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, err);
}

test "uart_console_init: pclka below min returns not_initialized (line 225)" {
    resetState();
    const err = board.abi.ra8_board_uart_console_init(115200);
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, err);
}

test "board_clocks_init: null output rejected" {
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, board.abi.ra8_board_clocks_init(null));
}

test "board_clocks_init: CGC failure propagated" {
    resetState();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_fail_wait(soc.system.ra8_sys_oscsf()));
    var rates: c.Ra8BoardClockRates = .{ .cpuclk0_hz = 1, .pclka_hz = 2 };
    try std.testing.expect(board.abi.ra8_board_clocks_init(&rates) != c.k_ra8_ok);
    try std.testing.expectEqual(@as(u32, 1), rates.cpuclk0_hz);
    try std.testing.expectEqual(@as(u32, 2), rates.pclka_hz);
}

test "board_clocks_init: qualified rates published" {
    resetState();
    soc.system.ra8_sys_oscsf().* = sys_oscsf_all_ready;
    var rates: c.Ra8BoardClockRates = .{};
    try std.testing.expectEqual(c.k_ra8_ok, board.abi.ra8_board_clocks_init(&rates));
    try std.testing.expectEqual(@as(u32, c.k_ra8_cpuclk0_hz), rates.cpuclk0_hz);
    try std.testing.expectEqual(@as(u32, c.k_ra8_pclka_hz), rates.pclka_hz);
}

test "uart_console_init: TXD pin conflict propagated (line 236)" {
    resetState();
    cgcInitWithOscsfPreseed();
    const txd_pin: c.Ra8PortPin = c.k_ra8_board_uart_console_pin_txd;
    try std.testing.expectEqual(c.k_ra8_ok, fw_core.pin_validator.claim(txd_pin, "test.txd.conflict"));
    const err = board.abi.ra8_board_uart_console_init(115200);
    try std.testing.expectEqual(c.k_ra8_err_gpio_conflict, err);
}

test "uart_console_init: RXD pin conflict propagated (line 243)" {
    resetState();
    cgcInitWithOscsfPreseed();
    const rxd_pin: c.Ra8PortPin = c.k_ra8_board_uart_console_pin_rxd;
    try std.testing.expectEqual(c.k_ra8_ok, fw_core.pin_validator.claim(rxd_pin, "test.rxd.conflict"));
    const err = board.abi.ra8_board_uart_console_init(115200);
    try std.testing.expectEqual(c.k_ra8_err_gpio_conflict, err);
}

test "uart_console_init: MSTP timeout propagates" {
    resetState();
    cgcInitWithOscsfPreseed();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_mstp_init());
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_fail_wait(&soc.mstp.ra8_mstp().*.MSTPCRB));
    try std.testing.expectEqual(c.k_ra8_err_hw_init_failed, board.abi.ra8_board_uart_console_init(115200));
    var ref: u8 = board_poison_len;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_mstp_get_refcount(soc.mstp.k_ra8_mstp_sci8, &ref));
    try std.testing.expectEqual(@as(u8, 0), ref);
    c.ra8_fake_mmio_reset();
}

test "uart_console_read: no byte available returns ok (lines 294-299)" {
    resetState();
    cgcInitWithOscsfPreseed();
    try std.testing.expectEqual(c.k_ra8_ok, board.abi.ra8_board_uart_console_init(115200));
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_fake_mmio_fail_wait(&soc.sci.ra8_sci(c.k_ra8_board_uart_console_sci_channel).?.CSR),
    );

    var buf: [4]u8 = @splat(0);
    var out_len: usize = board_poison_len;
    const err = board.abi.ra8_board_uart_console_read(&buf, 1, &out_len);
    try std.testing.expectEqual(c.k_ra8_ok, err);
    try std.testing.expectEqual(@as(usize, 0), out_len);
}

test "uart_console_read: byte available copies byte (lines 301-304)" {
    c.ra8_fake_mmio_reset();
    const sci_reg = soc.sci.ra8_sci(c.k_ra8_board_uart_console_sci_channel).?;
    sci_reg.*.CSR = @as(u32, 1) << @intCast(soc.sci.k_ra8_sci_csr_bit_rdrf);

    var buf = [_]u8{ sys_oscsf_all_ready, sys_oscsf_all_ready };
    var out_len: usize = 0;
    const err = board.abi.ra8_board_uart_console_read(&buf, 1, &out_len);
    try std.testing.expectEqual(c.k_ra8_ok, err);
    try std.testing.expectEqual(@as(u8, 0), buf[0]);
    try std.testing.expectEqual(@as(usize, 1), out_len);
}
