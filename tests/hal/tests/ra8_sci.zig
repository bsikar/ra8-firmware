//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for the SCI_B driver (polling, IRQ dispatch, configuration).

const std = @import("std");
const fw_core = @import("fw_core");
const soc = @import("ra8_regs");
const mocks = @import("ra8_test_mocks");
const ht = @import("hal_test_types.zig");
const hal = @import("ra8_hal");

const t_channel: u8 = 5;
const t_channel_bad: u8 = 99;
const t_rdr_byte_a: u8 = 0xA5;
const t_rdr_byte_b: u8 = 0x77;
const t_ref_poison: u8 = 0xFF;

var rx_count: i32 = 0;
var rx_last: i32 = 0;
var tx_count: i32 = 0;
var tx_seq_idx: usize = 0;

const tx_payload = [_]u8{ 0x10, 0x20, 0x30 };

fn stubRx(ctx: ?*anyopaque, byte: u8) void {
    _ = ctx;
    rx_count += 1;
    rx_last = @as(i32, byte);
}

fn stubTx(ctx: ?*anyopaque, byte: ?*u8) bool {
    _ = ctx;
    if (tx_seq_idx >= tx_payload.len) {
        return false;
    }
    byte.?.* = tx_payload[tx_seq_idx];
    tx_seq_idx += 1;
    tx_count += 1;
    return true;
}

fn prep() void {
    mocks.ra8_fake_mmap_reset();
    mocks.ra8_fake_mmio_reset();
    _ = hal.mstp.init();
    rx_count = 0;
    rx_last = 0;
    tx_count = 0;
    tx_seq_idx = 0;
}

const cfg: ht.Ra8SciCfg = .{
    .baud = 115200,
    .data_bits = ht.ra8_sci_data_8,
    .parity = ht.ra8_sci_parity_none,
    .stop_bits = ht.ra8_sci_stop_1,
    .pclk_hz = 60000000,
};

test "ra8_sci_init: CCR0 enables TE + RE" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.sci.init(0, &cfg));
    const ccr0 = soc.sci.ra8_sci(0).?.*.CCR0;
    try std.testing.expect((ccr0 & (@as(u32, 1) << @intCast(soc.sci.ra8_sci_ccr0_bit_te))) != 0);
    try std.testing.expect((ccr0 & (@as(u32, 1) << @intCast(soc.sci.ra8_sci_ccr0_bit_re))) != 0);
}

test "ra8_sci_init: bad channel rejected" {
    prep();
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.sci.init(99, &cfg));
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.sci.init(0, null));
}

test "ra8_sci polling tx/rx round trip" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.sci.init(1, &cfg));

    const reg = soc.sci.ra8_sci(1);
    reg.?.*.CSR = @as(u32, 1) << @intCast(soc.sci.ra8_sci_csr_bit_tdre);

    try std.testing.expectEqual(fw_core.err.ok, hal.sci.putcPolling(1, 0x5A));
    try std.testing.expectEqual(@as(u32, 0x5A), reg.?.*.TDR & 0xFF);

    reg.?.*.CSR = reg.?.*.CSR | (@as(u32, 1) << @intCast(soc.sci.ra8_sci_csr_bit_rdrf));
    reg.?.*.RDR = t_rdr_byte_a;
    var got: u8 = 0;
    try std.testing.expectEqual(fw_core.err.ok, hal.sci.getcPolling(1, &got));
    try std.testing.expectEqual(@as(u8, 0xA5), got);
}

test "ra8_sci polling tx timeout" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.sci.init(0, &cfg));

    soc.sci.ra8_sci(0).?.*.CSR = 0;
    try std.testing.expectEqual(fw_core.err.ok, mocks.ra8_fake_mmio_fail_wait(&soc.sci.ra8_sci(0).?.*.CSR));
    try std.testing.expectEqual(fw_core.err.hw_timeout, hal.sci.putcPolling(0, 0x00));
}

test "ra8_sci write polling null buffer rejected" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.sci.init(0, &cfg));
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.sci.writePolling(0, null, 1));
    try std.testing.expectEqual(fw_core.err.ok, hal.sci.writePolling(0, null, 0));
}

test "ra8_sci_attach_rx_handler sets CCR0.RIE" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.sci.init(2, &cfg));

    try std.testing.expectEqual(fw_core.err.ok, hal.sci.attachRxHandler(2, stubRx, null));
    const reg = soc.sci.ra8_sci(2);
    try std.testing.expect((reg.?.*.CCR0 & (@as(u32, 1) << @intCast(soc.sci.ra8_sci_ccr0_bit_rie))) != 0);

    try std.testing.expectEqual(fw_core.err.ok, hal.sci.attachRxHandler(2, null, null));
    try std.testing.expectEqual(@as(u32, 0), reg.?.*.CCR0 & (@as(u32, 1) << @intCast(soc.sci.ra8_sci_ccr0_bit_rie)));
}

test "ra8_sci_attach_tx_handler sets CCR0.TIE" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.sci.init(3, &cfg));
    try std.testing.expectEqual(fw_core.err.ok, hal.sci.attachTxHandler(3, stubTx, null));
    const reg = soc.sci.ra8_sci(3);
    try std.testing.expect((reg.?.*.CCR0 & (@as(u32, 1) << @intCast(soc.sci.ra8_sci_ccr0_bit_tie))) != 0);

    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.sci.attachTxHandler(99, stubTx, null));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.sci.attachRxHandler(99, stubRx, null));
}

test "ra8_sci_dispatch_rxi: calls handler with RDR byte" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.sci.init(4, &cfg));
    try std.testing.expectEqual(fw_core.err.ok, hal.sci.attachRxHandler(4, stubRx, null));

    soc.sci.ra8_sci(4).?.*.RDR = t_rdr_byte_b;
    hal.sci.dispatchRxi(4);
    try std.testing.expectEqual(@as(i32, 1), rx_count);
    try std.testing.expectEqual(@as(i32, 0x77), rx_last);

    hal.sci.dispatchRxi(t_channel_bad);
    try std.testing.expectEqual(@as(i32, 1), rx_count);
}

test "ra8_sci_dispatch_txi: advances TX handler until end" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.sci.init(5, &cfg));
    try std.testing.expectEqual(fw_core.err.ok, hal.sci.attachTxHandler(5, stubTx, null));

    const reg = soc.sci.ra8_sci(t_channel);
    for (0..tx_payload.len) |_| {
        hal.sci.dispatchTxi(t_channel);
    }
    hal.sci.dispatchTxi(t_channel);
    try std.testing.expectEqual(@as(u32, 0), reg.?.*.CCR0 & (@as(u32, 1) << @intCast(soc.sci.ra8_sci_ccr0_bit_tie)));
    try std.testing.expectEqual(@as(i32, @intCast(tx_payload.len)), tx_count);

    hal.sci.dispatchTxi(t_channel_bad);
}

test "ra8_sci_get_errors + clear_errors" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.sci.init(6, &cfg));

    const reg = soc.sci.ra8_sci(6);
    reg.?.*.CSR = (@as(u32, 1) << @intCast(soc.sci.ra8_sci_csr_bit_orer)) |
        (@as(u32, 1) << @intCast(soc.sci.ra8_sci_csr_bit_fer)) |
        (@as(u32, 1) << @intCast(soc.sci.ra8_sci_csr_bit_per));

    var mask: u8 = 0;
    try std.testing.expectEqual(fw_core.err.ok, hal.sci.getErrors(6, &mask));
    try std.testing.expectEqual(
        @as(u8, ht.ra8_sci_err_overrun) | @as(u8, ht.ra8_sci_err_framing) | @as(u8, ht.ra8_sci_err_parity),
        mask,
    );

    try std.testing.expectEqual(fw_core.err.ok, hal.sci.clearErrors(6));
    reg.?.*.CSR = 0;
    try std.testing.expectEqual(fw_core.err.ok, hal.sci.getErrors(6, &mask));
    try std.testing.expectEqual(@as(u8, ht.ra8_sci_err_none), mask);

    try std.testing.expectEqual(fw_core.err.null_ptr, hal.sci.getErrors(6, null));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.sci.getErrors(99, &mask));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.sci.clearErrors(99));
}

test "ra8_sci_set_baud: BRR recomputed" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.sci.init(7, &cfg));

    const ccr2_before = soc.sci.ra8_sci(7).?.*.CCR2;
    try std.testing.expectEqual(fw_core.err.ok, hal.sci.setBaud(7, 9600, 60000000));
    const ccr2_after = soc.sci.ra8_sci(7).?.*.CCR2;
    try std.testing.expect(ccr2_after != ccr2_before);

    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.sci.setBaud(7, 0, 60000000));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.sci.setBaud(99, 115200, 60000000));
}

test "ra8_sci_enter_stop / exit_stop" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.sci.init(8, &cfg));

    try std.testing.expectEqual(fw_core.err.ok, hal.sci.enterStop(8));
    var stopped: bool = false;
    try std.testing.expectEqual(fw_core.err.ok, hal.mstp.isStopped(soc.mstp.ra8_mstp_sci8, &stopped));
    try std.testing.expect(stopped);

    try std.testing.expectEqual(fw_core.err.ok, hal.sci.exitStop(8));
    try std.testing.expectEqual(fw_core.err.ok, hal.mstp.isStopped(soc.mstp.ra8_mstp_sci8, &stopped));
    try std.testing.expect(!stopped);

    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.sci.enterStop(99));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.sci.exitStop(99));
}

test "ra8_sci_deinit releases MSTP" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.sci.init(9, &cfg));
    try std.testing.expectEqual(fw_core.err.ok, hal.sci.deinit(9));
    var stopped: bool = false;
    try std.testing.expectEqual(fw_core.err.ok, hal.mstp.isStopped(soc.mstp.ra8_mstp_sci9, &stopped));
    try std.testing.expect(stopped);

    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.sci.deinit(99));
}

test "ra8_sci_init: all cfg variants reach BRR/CCR3 branches" {
    prep();

    const cfg_a: ht.Ra8SciCfg = .{
        .baud = 9600,
        .data_bits = ht.ra8_sci_data_7,
        .parity = ht.ra8_sci_parity_odd,
        .stop_bits = ht.ra8_sci_stop_2,
        .pclk_hz = 60000000,
    };
    try std.testing.expectEqual(fw_core.err.ok, hal.sci.init(0, &cfg_a));

    const cfg_b: ht.Ra8SciCfg = .{
        .baud = 115200,
        .data_bits = ht.ra8_sci_data_8,
        .parity = ht.ra8_sci_parity_even,
        .stop_bits = ht.ra8_sci_stop_1,
        .pclk_hz = 60000000,
    };
    try std.testing.expectEqual(fw_core.err.ok, hal.sci.init(1, &cfg_b));

    const cfg_c: ht.Ra8SciCfg = .{
        .baud = 0,
        .data_bits = ht.ra8_sci_data_8,
        .parity = ht.ra8_sci_parity_none,
        .stop_bits = ht.ra8_sci_stop_1,
        .pclk_hz = 60000000,
    };
    try std.testing.expectEqual(fw_core.err.ok, hal.sci.init(2, &cfg_c));

    const cfg_d: ht.Ra8SciCfg = .{
        .baud = 0xFFFFFFFF,
        .data_bits = ht.ra8_sci_data_8,
        .parity = ht.ra8_sci_parity_none,
        .stop_bits = ht.ra8_sci_stop_1,
        .pclk_hz = 60000000,
    };
    try std.testing.expectEqual(fw_core.err.ok, hal.sci.init(3, &cfg_d));
}

test "ra8_sci_getc_polling: null + bad channel" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.sci.init(0, &cfg));
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.sci.getcPolling(0, null));

    var got: u8 = 0;
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.sci.getcPolling(99, &got));

    soc.sci.ra8_sci(0).?.*.CSR = 0;
    try std.testing.expectEqual(fw_core.err.ok, mocks.ra8_fake_mmio_fail_wait(&soc.sci.ra8_sci(0).?.*.CSR));
    try std.testing.expectEqual(fw_core.err.hw_timeout, hal.sci.getcPolling(0, &got));
}

test "ra8_sci_putc_polling: bad channel rejected" {
    prep();
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.sci.putcPolling(99, 0));
}

test "ra8_sci_dispatch_txi: no-handler clears TIE" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.sci.init(0, &cfg));
    const reg = soc.sci.ra8_sci(0);
    reg.?.*.CCR0 = reg.?.*.CCR0 | (@as(u32, 1) << @intCast(soc.sci.ra8_sci_ccr0_bit_tie));
    hal.sci.dispatchTxi(0);
    try std.testing.expectEqual(@as(u32, 0), reg.?.*.CCR0 & (@as(u32, 1) << @intCast(soc.sci.ra8_sci_ccr0_bit_tie)));
}

test "ra8_sci_dispatch_rxi: no-handler is no-op" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.sci.init(0, &cfg));
    hal.sci.dispatchRxi(0);
}

test "ra8_sci_dispatch_eri clears CSR flags" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.sci.init(0, &cfg));
    const reg = soc.sci.ra8_sci(0);
    reg.?.*.CSR = reg.?.*.CSR | (@as(u32, 1) << @intCast(soc.sci.ra8_sci_csr_bit_orer));

    hal.sci.dispatchEri(0);
    reg.?.*.CSR = 0;
    var mask: u8 = 0;
    try std.testing.expectEqual(fw_core.err.ok, hal.sci.getErrors(0, &mask));
    try std.testing.expectEqual(@as(u8, ht.ra8_sci_err_none), mask);

    hal.sci.dispatchEri(t_channel_bad);
}

test "ra8_sci_init: MSTP enable read-back timeout" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, mocks.ra8_fake_mmio_fail_wait(&soc.mstp.ra8_mstp().*.MSTPCRB));
    try std.testing.expectEqual(fw_core.err.hw_init_failed, hal.sci.init(t_channel, &cfg));

    var ref: u8 = t_ref_poison;
    try std.testing.expectEqual(fw_core.err.ok, hal.mstp.getRefcount(soc.mstp.ra8_mstp_sci5, &ref));
    try std.testing.expectEqual(@as(u8, 0), ref);

    mocks.ra8_fake_mmio_reset();
    try std.testing.expectEqual(fw_core.err.ok, hal.sci.init(t_channel, &cfg));
    try std.testing.expectEqual(fw_core.err.ok, hal.mstp.getRefcount(soc.mstp.ra8_mstp_sci5, &ref));
    try std.testing.expectEqual(@as(u8, 1), ref);
}
