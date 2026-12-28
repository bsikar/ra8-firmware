//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Concurrency-race regression tests for the SCI_B driver.

const std = @import("std");
const fw_core = @import("fw_core");
const soc = @import("ra8_regs");
const mocks = @import("ra8_test_mocks");
const ht = @import("hal_test_types.zig");
const hal = @import("ra8_hal");

const t_tx_b0: u8 = 0x11;
const t_tx_b1: u8 = 0x22;
const t_tx_b2: u8 = 0x33;
const t_tx_b3: u8 = 0x44;
const t_rx_byte: u8 = 0xA5;

const sci_race_ch_baud: u8 = 7;
const sci_race_ch_deinit: u8 = 9;
const sci_race_ch_bad: u8 = 99;
const sci_race_len: usize = 4;

const sci_race_ccr2_seed: u32 = 0xFF0055AA;
const sci_race_baud_target: u32 = 9600;
const sci_race_pclk_hz: u32 = 60000000;
const sci_race_baud_zero: u32 = 0;

const race_cfg: ht.Ra8SciCfg = .{
    .baud = 115200,
    .data_bits = ht.ra8_sci_data_8,
    .parity = ht.ra8_sci_parity_none,
    .stop_bits = ht.ra8_sci_stop_1,
    .pclk_hz = 60000000,
};

fn prepRace() void {
    mocks.ra8_fake_mmap_reset();
    _ = hal.abi.ra8_mstp_init();
}

test "ra8_sci_set_baud: guarded RMW updates BRR, preserves CCR2/CCR0" {
    prepRace();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sci_init(sci_race_ch_baud, &race_cfg));

    const reg = soc.sci.ra8_sci(sci_race_ch_baud);
    try std.testing.expect(reg != null);
    reg.?.*.CCR2 = sci_race_ccr2_seed;
    const ccr0_before = reg.?.*.CCR0;

    var expect_brr: u16 = 0;
    var clk_div: u8 = 0;
    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_sci_baud_calculate(sci_race_baud_target, sci_race_pclk_hz, &expect_brr, &clk_div),
    );
    try std.testing.expectEqual(@as(u8, 0), clk_div);

    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_sci_set_baud(sci_race_ch_baud, sci_race_baud_target, sci_race_pclk_hz),
    );

    const brr_mask: u32 = @as(u32, soc.sci.ra8_sci_ccr2_mask_brr_field);
    const ccr2_after = reg.?.*.CCR2;
    try std.testing.expectEqual(
        @as(u32, expect_brr) << @intCast(soc.sci.ra8_sci_ccr2_shift_brr),
        ccr2_after & brr_mask,
    );
    try std.testing.expectEqual(sci_race_ccr2_seed & ~brr_mask, ccr2_after & ~brr_mask);
    try std.testing.expectEqual(ccr0_before, reg.?.*.CCR0);
}

test "ra8_sci_set_baud: bad channel + zero baud rejected" {
    prepRace();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sci_init(sci_race_ch_baud, &race_cfg));
    try std.testing.expectEqual(
        fw_core.err.invalid_arg,
        hal.direct.ra8_sci_set_baud(sci_race_ch_bad, sci_race_baud_target, sci_race_pclk_hz),
    );
    try std.testing.expectEqual(
        fw_core.err.invalid_arg,
        hal.direct.ra8_sci_set_baud(sci_race_ch_baud, sci_race_baud_zero, sci_race_pclk_hz),
    );
}

test "ra8_sci_deinit: guarded teardown clears CCR0 + async state" {
    prepRace();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sci_init(sci_race_ch_deinit, &race_cfg));

    var rx_buf: [sci_race_len]u8 = @splat(0);
    const tx_buf = [sci_race_len]u8{ t_tx_b0, t_tx_b1, t_tx_b2, t_tx_b3 };
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sci_read(sci_race_ch_deinit, &rx_buf, sci_race_len));
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sci_write(sci_race_ch_deinit, &tx_buf, sci_race_len));

    const reg = soc.sci.ra8_sci(sci_race_ch_deinit);
    try std.testing.expect((reg.?.*.CCR0 & (@as(u32, 1) << @intCast(soc.sci.ra8_sci_ccr0_bit_rie))) != 0);
    try std.testing.expect((reg.?.*.CCR0 & (@as(u32, 1) << @intCast(soc.sci.ra8_sci_ccr0_bit_tie))) != 0);

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sci_deinit(sci_race_ch_deinit));
    try std.testing.expectEqual(@as(u32, 0), reg.?.*.CCR0);

    var stopped: bool = false;
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_mstp_is_stopped(soc.mstp.ra8_mstp_sci9, &stopped));
    try std.testing.expect(stopped);

    reg.?.*.RDR = t_rx_byte;
    hal.direct.ra8_sci_dispatch_rxi(sci_race_ch_deinit);
    hal.direct.ra8_sci_dispatch_txi(sci_race_ch_deinit);
    try std.testing.expectEqual(@as(u32, 0), reg.?.*.CCR0);
    try std.testing.expectEqual(@as(u8, 0), rx_buf[0]);

    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_sci_read(sci_race_ch_deinit, &rx_buf, sci_race_len));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_sci_write(sci_race_ch_deinit, &tx_buf, sci_race_len));
}

test "ra8_sci_deinit: bad channel rejected" {
    prepRace();
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_sci_deinit(sci_race_ch_bad));
}
