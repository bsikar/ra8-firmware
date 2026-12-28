//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Concurrency-race regression tests for the SCI_B driver.

const std = @import("std");
const c = @import("hal_part2_api");

const k_t_tx_b0: u8 = 0x11;
const k_t_tx_b1: u8 = 0x22;
const k_t_tx_b2: u8 = 0x33;
const k_t_tx_b3: u8 = 0x44;
const k_t_rx_byte: u8 = 0xA5;

const k_sci_race_ch_baud: u8 = 7;
const k_sci_race_ch_deinit: u8 = 9;
const k_sci_race_ch_bad: u8 = 99;
const k_sci_race_len: usize = 4;

const k_sci_race_ccr2_seed: u32 = 0xFF0055AA;
const k_sci_race_baud_target: u32 = 9600;
const k_sci_race_pclk_hz: u32 = 60000000;
const k_sci_race_baud_zero: u32 = 0;

const k_race_cfg: c.Ra8SciCfg = .{
    .baud = 115200,
    .data_bits = c.k_ra8_sci_data_8,
    .parity = c.k_ra8_sci_parity_none,
    .stop_bits = c.k_ra8_sci_stop_1,
    .pclk_hz = 60000000,
};

fn prepRace() void {
    c.ra8_fake_mmap_reset();
    _ = c.ra8_mstp_init();
}

test "ra8_sci_set_baud: guarded RMW updates BRR, preserves CCR2/CCR0" {
    prepRace();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sci_init(k_sci_race_ch_baud, &k_race_cfg));

    const reg = c.ra8_sci(k_sci_race_ch_baud);
    try std.testing.expect(reg != null);
    reg.?.*.CCR2 = k_sci_race_ccr2_seed;
    const ccr0_before = reg.?.*.CCR0;

    var expect_brr: u16 = 0;
    var clk_div: u8 = 0;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_sci_baud_calculate(k_sci_race_baud_target, k_sci_race_pclk_hz, &expect_brr, &clk_div),
    );
    try std.testing.expectEqual(@as(u8, 0), clk_div);

    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_sci_set_baud(k_sci_race_ch_baud, k_sci_race_baud_target, k_sci_race_pclk_hz),
    );

    const brr_mask: u32 = @as(u32, c.k_ra8_sci_ccr2_mask_brr_field);
    const ccr2_after = reg.?.*.CCR2;
    try std.testing.expectEqual(
        @as(u32, expect_brr) << @intCast(c.k_ra8_sci_ccr2_shift_brr),
        ccr2_after & brr_mask,
    );
    try std.testing.expectEqual(k_sci_race_ccr2_seed & ~brr_mask, ccr2_after & ~brr_mask);
    try std.testing.expectEqual(ccr0_before, reg.?.*.CCR0);
}

test "ra8_sci_set_baud: bad channel + zero baud rejected" {
    prepRace();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sci_init(k_sci_race_ch_baud, &k_race_cfg));
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_sci_set_baud(k_sci_race_ch_bad, k_sci_race_baud_target, k_sci_race_pclk_hz),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_sci_set_baud(k_sci_race_ch_baud, k_sci_race_baud_zero, k_sci_race_pclk_hz),
    );
}

test "ra8_sci_deinit: guarded teardown clears CCR0 + async state" {
    prepRace();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sci_init(k_sci_race_ch_deinit, &k_race_cfg));

    var rx_buf: [k_sci_race_len]u8 = @splat(0);
    const tx_buf = [k_sci_race_len]u8{ k_t_tx_b0, k_t_tx_b1, k_t_tx_b2, k_t_tx_b3 };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sci_read(k_sci_race_ch_deinit, &rx_buf, k_sci_race_len));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sci_write(k_sci_race_ch_deinit, &tx_buf, k_sci_race_len));

    const reg = c.ra8_sci(k_sci_race_ch_deinit);
    try std.testing.expect((reg.?.*.CCR0 & (@as(u32, 1) << @intCast(c.k_ra8_sci_ccr0_bit_rie))) != 0);
    try std.testing.expect((reg.?.*.CCR0 & (@as(u32, 1) << @intCast(c.k_ra8_sci_ccr0_bit_tie))) != 0);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sci_deinit(k_sci_race_ch_deinit));
    try std.testing.expectEqual(@as(u32, 0), reg.?.*.CCR0);

    var stopped: bool = false;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_mstp_is_stopped(c.k_ra8_mstp_sci9, &stopped));
    try std.testing.expect(stopped);

    reg.?.*.RDR = k_t_rx_byte;
    c.ra8_sci_dispatch_rxi(k_sci_race_ch_deinit);
    c.ra8_sci_dispatch_txi(k_sci_race_ch_deinit);
    try std.testing.expectEqual(@as(u32, 0), reg.?.*.CCR0);
    try std.testing.expectEqual(@as(u8, 0), rx_buf[0]);

    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_sci_read(k_sci_race_ch_deinit, &rx_buf, k_sci_race_len));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_sci_write(k_sci_race_ch_deinit, &tx_buf, k_sci_race_len));
}

test "ra8_sci_deinit: bad channel rejected" {
    prepRace();
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_sci_deinit(k_sci_race_ch_bad));
}
