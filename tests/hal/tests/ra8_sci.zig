//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for the SCI_B driver (polling, IRQ dispatch, configuration).

const std = @import("std");
const c = @import("hal_part2_api");

const k_t_channel: u8 = 5;
const k_t_channel_bad: u8 = 99;
const k_t_rdr_byte_a: u8 = 0xA5;
const k_t_rdr_byte_b: u8 = 0x77;
const k_t_ref_poison: u8 = 0xFF;

var s_rx_count: i32 = 0;
var s_rx_last: i32 = 0;
var s_tx_count: i32 = 0;
var s_tx_seq_idx: usize = 0;

const s_tx_payload = [_]u8{ 0x10, 0x20, 0x30 };

fn stubRx(ctx: ?*anyopaque, byte: u8) callconv(.c) void {
    _ = ctx;
    s_rx_count += 1;
    s_rx_last = @as(i32, byte);
}

fn stubTx(ctx: ?*anyopaque, byte: ?*u8) callconv(.c) bool {
    _ = ctx;
    if (s_tx_seq_idx >= s_tx_payload.len) {
        return false;
    }
    byte.?.* = s_tx_payload[s_tx_seq_idx];
    s_tx_seq_idx += 1;
    s_tx_count += 1;
    return true;
}

fn prep() void {
    c.ra8_fake_mmap_reset();
    c.ra8_fake_mmio_reset();
    _ = c.ra8_mstp_init();
    s_rx_count = 0;
    s_rx_last = 0;
    s_tx_count = 0;
    s_tx_seq_idx = 0;
}

const k_cfg: c.Ra8SciCfg = .{
    .baud = 115200,
    .data_bits = c.k_ra8_sci_data_8,
    .parity = c.k_ra8_sci_parity_none,
    .stop_bits = c.k_ra8_sci_stop_1,
    .pclk_hz = 60000000,
};

test "ra8_sci_init: CCR0 enables TE + RE" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sci_init(0, &k_cfg));
    const ccr0 = c.ra8_sci(0).?.*.CCR0;
    try std.testing.expect((ccr0 & (@as(u32, 1) << @intCast(c.k_ra8_sci_ccr0_bit_te))) != 0);
    try std.testing.expect((ccr0 & (@as(u32, 1) << @intCast(c.k_ra8_sci_ccr0_bit_re))) != 0);
}

test "ra8_sci_init: bad channel rejected" {
    prep();
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_sci_init(99, &k_cfg));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_sci_init(0, null));
}

test "ra8_sci polling tx/rx round trip" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sci_init(1, &k_cfg));

    const reg = c.ra8_sci(1);
    reg.?.*.CSR = @as(u32, 1) << @intCast(c.k_ra8_sci_csr_bit_tdre);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sci_putc_polling(1, 0x5A));
    try std.testing.expectEqual(@as(u32, 0x5A), reg.?.*.TDR & 0xFF);

    reg.?.*.CSR = reg.?.*.CSR | (@as(u32, 1) << @intCast(c.k_ra8_sci_csr_bit_rdrf));
    reg.?.*.RDR = k_t_rdr_byte_a;
    var got: u8 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sci_getc_polling(1, &got));
    try std.testing.expectEqual(@as(u8, 0xA5), got);
}

test "ra8_sci polling tx timeout" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sci_init(0, &k_cfg));

    c.ra8_sci(0).?.*.CSR = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_fail_wait(&c.ra8_sci(0).?.*.CSR));
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, c.ra8_sci_putc_polling(0, 0x00));
}

test "ra8_sci write polling null buffer rejected" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sci_init(0, &k_cfg));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_sci_write_polling(0, null, 1));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sci_write_polling(0, null, 0));
}

test "ra8_sci_attach_rx_handler sets CCR0.RIE" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sci_init(2, &k_cfg));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sci_attach_rx_handler(2, stubRx, null));
    const reg = c.ra8_sci(2);
    try std.testing.expect((reg.?.*.CCR0 & (@as(u32, 1) << @intCast(c.k_ra8_sci_ccr0_bit_rie))) != 0);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sci_attach_rx_handler(2, null, null));
    try std.testing.expectEqual(@as(u32, 0), reg.?.*.CCR0 & (@as(u32, 1) << @intCast(c.k_ra8_sci_ccr0_bit_rie)));
}

test "ra8_sci_attach_tx_handler sets CCR0.TIE" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sci_init(3, &k_cfg));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sci_attach_tx_handler(3, stubTx, null));
    const reg = c.ra8_sci(3);
    try std.testing.expect((reg.?.*.CCR0 & (@as(u32, 1) << @intCast(c.k_ra8_sci_ccr0_bit_tie))) != 0);

    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_sci_attach_tx_handler(99, stubTx, null));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_sci_attach_rx_handler(99, stubRx, null));
}

test "ra8_sci_dispatch_rxi: calls handler with RDR byte" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sci_init(4, &k_cfg));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sci_attach_rx_handler(4, stubRx, null));

    c.ra8_sci(4).?.*.RDR = k_t_rdr_byte_b;
    c.ra8_sci_dispatch_rxi(4);
    try std.testing.expectEqual(@as(i32, 1), s_rx_count);
    try std.testing.expectEqual(@as(i32, 0x77), s_rx_last);

    c.ra8_sci_dispatch_rxi(k_t_channel_bad);
    try std.testing.expectEqual(@as(i32, 1), s_rx_count);
}

test "ra8_sci_dispatch_txi: advances TX handler until end" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sci_init(5, &k_cfg));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sci_attach_tx_handler(5, stubTx, null));

    const reg = c.ra8_sci(k_t_channel);
    for (0..s_tx_payload.len) |_| {
        c.ra8_sci_dispatch_txi(k_t_channel);
    }
    c.ra8_sci_dispatch_txi(k_t_channel);
    try std.testing.expectEqual(@as(u32, 0), reg.?.*.CCR0 & (@as(u32, 1) << @intCast(c.k_ra8_sci_ccr0_bit_tie)));
    try std.testing.expectEqual(@as(i32, @intCast(s_tx_payload.len)), s_tx_count);

    c.ra8_sci_dispatch_txi(k_t_channel_bad);
}

test "ra8_sci_get_errors + clear_errors" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sci_init(6, &k_cfg));

    const reg = c.ra8_sci(6);
    reg.?.*.CSR = (@as(u32, 1) << @intCast(c.k_ra8_sci_csr_bit_orer)) |
        (@as(u32, 1) << @intCast(c.k_ra8_sci_csr_bit_fer)) |
        (@as(u32, 1) << @intCast(c.k_ra8_sci_csr_bit_per));

    var mask: u8 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sci_get_errors(6, &mask));
    try std.testing.expectEqual(
        @as(u8, c.k_ra8_sci_err_overrun) | @as(u8, c.k_ra8_sci_err_framing) | @as(u8, c.k_ra8_sci_err_parity),
        mask,
    );

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sci_clear_errors(6));
    reg.?.*.CSR = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sci_get_errors(6, &mask));
    try std.testing.expectEqual(@as(u8, c.k_ra8_sci_err_none), mask);

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_sci_get_errors(6, null));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_sci_get_errors(99, &mask));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_sci_clear_errors(99));
}

test "ra8_sci_set_baud: BRR recomputed" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sci_init(7, &k_cfg));

    const ccr2_before = c.ra8_sci(7).?.*.CCR2;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sci_set_baud(7, 9600, 60000000));
    const ccr2_after = c.ra8_sci(7).?.*.CCR2;
    try std.testing.expect(ccr2_after != ccr2_before);

    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_sci_set_baud(7, 0, 60000000));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_sci_set_baud(99, 115200, 60000000));
}

test "ra8_sci_enter_stop / exit_stop" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sci_init(8, &k_cfg));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sci_enter_stop(8));
    var stopped: bool = false;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_mstp_is_stopped(c.k_ra8_mstp_sci8, &stopped));
    try std.testing.expect(stopped);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sci_exit_stop(8));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_mstp_is_stopped(c.k_ra8_mstp_sci8, &stopped));
    try std.testing.expect(!stopped);

    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_sci_enter_stop(99));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_sci_exit_stop(99));
}

test "ra8_sci_deinit releases MSTP" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sci_init(9, &k_cfg));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sci_deinit(9));
    var stopped: bool = false;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_mstp_is_stopped(c.k_ra8_mstp_sci9, &stopped));
    try std.testing.expect(stopped);

    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_sci_deinit(99));
}

test "ra8_sci_init: all cfg variants reach BRR/CCR3 branches" {
    prep();

    const cfg_a: c.Ra8SciCfg = .{
        .baud = 9600,
        .data_bits = c.k_ra8_sci_data_7,
        .parity = c.k_ra8_sci_parity_odd,
        .stop_bits = c.k_ra8_sci_stop_2,
        .pclk_hz = 60000000,
    };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sci_init(0, &cfg_a));

    const cfg_b: c.Ra8SciCfg = .{
        .baud = 115200,
        .data_bits = c.k_ra8_sci_data_8,
        .parity = c.k_ra8_sci_parity_even,
        .stop_bits = c.k_ra8_sci_stop_1,
        .pclk_hz = 60000000,
    };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sci_init(1, &cfg_b));

    const cfg_c: c.Ra8SciCfg = .{
        .baud = 0,
        .data_bits = c.k_ra8_sci_data_8,
        .parity = c.k_ra8_sci_parity_none,
        .stop_bits = c.k_ra8_sci_stop_1,
        .pclk_hz = 60000000,
    };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sci_init(2, &cfg_c));

    const cfg_d: c.Ra8SciCfg = .{
        .baud = 0xFFFFFFFF,
        .data_bits = c.k_ra8_sci_data_8,
        .parity = c.k_ra8_sci_parity_none,
        .stop_bits = c.k_ra8_sci_stop_1,
        .pclk_hz = 60000000,
    };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sci_init(3, &cfg_d));
}

test "ra8_sci_getc_polling: null + bad channel" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sci_init(0, &k_cfg));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_sci_getc_polling(0, null));

    var got: u8 = 0;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_sci_getc_polling(99, &got));

    c.ra8_sci(0).?.*.CSR = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_fail_wait(&c.ra8_sci(0).?.*.CSR));
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, c.ra8_sci_getc_polling(0, &got));
}

test "ra8_sci_putc_polling: bad channel rejected" {
    prep();
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_sci_putc_polling(99, 0));
}

test "ra8_sci_dispatch_txi: no-handler clears TIE" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sci_init(0, &k_cfg));
    const reg = c.ra8_sci(0);
    reg.?.*.CCR0 = reg.?.*.CCR0 | (@as(u32, 1) << @intCast(c.k_ra8_sci_ccr0_bit_tie));
    c.ra8_sci_dispatch_txi(0);
    try std.testing.expectEqual(@as(u32, 0), reg.?.*.CCR0 & (@as(u32, 1) << @intCast(c.k_ra8_sci_ccr0_bit_tie)));
}

test "ra8_sci_dispatch_rxi: no-handler is no-op" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sci_init(0, &k_cfg));
    c.ra8_sci_dispatch_rxi(0);
}

test "ra8_sci_dispatch_eri clears CSR flags" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sci_init(0, &k_cfg));
    const reg = c.ra8_sci(0);
    reg.?.*.CSR = reg.?.*.CSR | (@as(u32, 1) << @intCast(c.k_ra8_sci_csr_bit_orer));

    c.ra8_sci_dispatch_eri(0);
    reg.?.*.CSR = 0;
    var mask: u8 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sci_get_errors(0, &mask));
    try std.testing.expectEqual(@as(u8, c.k_ra8_sci_err_none), mask);

    c.ra8_sci_dispatch_eri(k_t_channel_bad);
}

test "ra8_sci_init: MSTP enable read-back timeout" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_fail_wait(&c.ra8_mstp().*.MSTPCRB));
    try std.testing.expectEqual(c.k_ra8_err_hw_init_failed, c.ra8_sci_init(k_t_channel, &k_cfg));

    var ref: u8 = k_t_ref_poison;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_mstp_get_refcount(c.k_ra8_mstp_sci5, &ref));
    try std.testing.expectEqual(@as(u8, 0), ref);

    c.ra8_fake_mmio_reset();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sci_init(k_t_channel, &k_cfg));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_mstp_get_refcount(c.k_ra8_mstp_sci5, &ref));
    try std.testing.expectEqual(@as(u8, 1), ref);
}
