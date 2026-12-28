//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! DMA, async, and MC/DC tests for the SCI_B driver (ra8_sci).

const std = @import("std");
const fw_core = @import("fw_core");
const soc = @import("ra8_regs");
const mocks = @import("ra8_test_mocks");
const ht = @import("hal_test_types.zig");
const hal = @import("ra8_hal");

const t_dma_ch_unset: u8 = 0xFF;
const t_rdr_byte: u8 = 0x42;
const t_tx_base: u8 = 0x40;
const t_rx_base: u8 = 0x80;
const t_baud_nominal: u32 = 115200;
const t_pct_scale: u32 = 100;
const test_async_len: usize = 16;

const mcdc_sci_ch_ok: u8 = 0;
const mcdc_sci_ch_bad: u8 = 99;
const mcdc_sci_baud_zero: u32 = 0;
const mcdc_sci_baud_ok: u32 = 115200;
const mcdc_sci_pclk_zero: u32 = 0;
const mcdc_sci_pclk_ok: u32 = 60000000;
const mcdc_sci_len_zero: u32 = 0;
const mcdc_sci_len_one: u32 = 1;
const mcdc_sci_baud_large: u32 = 134217728;
const mcdc_sci_brr_sentinel: u16 = 0xA55A;
const mcdc_sci_div_sentinel: u8 = 0xA5;

fn prep() void {
    mocks.ra8_fake_mmap_reset();
    mocks.ra8_fake_mmio_reset();
    _ = hal.abi.ra8_mstp_init();
}

const cfg: ht.Ra8SciCfg = .{
    .baud = 115200,
    .data_bits = ht.ra8_sci_data_8,
    .parity = ht.ra8_sci_parity_none,
    .stop_bits = ht.ra8_sci_stop_1,
    .pclk_hz = 60000000,
};

var dma_complete_count: i32 = 0;
var async_tx_cb_count: i32 = 0;

fn stubDmaDone(ctx: ?*anyopaque) callconv(.c) void {
    _ = ctx;
    dma_complete_count += 1;
}

fn stubAsyncTxVisibility(ctx: ?*anyopaque, byte: ?*u8) callconv(.c) bool {
    _ = ctx;
    _ = byte;
    async_tx_cb_count += 1;
    return true;
}

test "ra8_sci_write_dma: buffer streams into TDR via DMA" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_dma_init());
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sci_init(0, &cfg));

    const src = [_]u8{ 0xAA, 0xBB, 0xCC, 0xDD };
    var dma_ch: u8 = t_dma_ch_unset;
    dma_complete_count = 0;
    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_sci_write_dma(0, &src, src.len, stubDmaDone, null, &dma_ch),
    );
    try std.testing.expect(dma_ch < 8);

    try std.testing.expectEqual(fw_core.err.ok, mocks.ra8_fake_dma_memcpy(dma_ch));
    try std.testing.expectEqual(@as(u32, 0xDD), soc.sci.ra8_sci(0).?.*.TDR & 0xFF);

    try std.testing.expectEqual(fw_core.err.ok, mocks.ra8_fake_dma_complete(dma_ch));
    try std.testing.expectEqual(@as(i32, 1), dma_complete_count);
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_dma_release(dma_ch));
}

test "ra8_sci_read_dma: RDR streams into buffer via DMA" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_dma_init());
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sci_init(0, &cfg));

    soc.sci.ra8_sci(0).?.*.RDR = t_rdr_byte;

    var out: [3]u8 = @splat(0);
    var dma_ch: u8 = t_dma_ch_unset;
    dma_complete_count = 0;
    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_sci_read_dma(0, &out, out.len, stubDmaDone, null, &dma_ch),
    );
    try std.testing.expect(dma_ch < 8);

    try std.testing.expectEqual(fw_core.err.ok, mocks.ra8_fake_dma_memcpy(dma_ch));
    try std.testing.expectEqual(@as(u8, 0x42), out[0]);
    try std.testing.expectEqual(@as(u8, 0x42), out[1]);
    try std.testing.expectEqual(@as(u8, 0x42), out[2]);

    try std.testing.expectEqual(fw_core.err.ok, mocks.ra8_fake_dma_complete(dma_ch));
    try std.testing.expectEqual(@as(i32, 1), dma_complete_count);
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_dma_release(dma_ch));
}

test "ra8_sci_{write,read}_dma: arg validation" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_dma_init());
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sci_init(0, &cfg));

    var dma_ch: u8 = 0;
    const src = [_]u8{0x01};
    var dst: [1]u8 = @splat(0);

    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_sci_write_dma(0, null, 1, null, null, &dma_ch));
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_sci_write_dma(0, &src, 1, null, null, null));
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_sci_read_dma(0, null, 1, null, null, &dma_ch));
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_sci_read_dma(0, &dst, 1, null, null, null));

    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_sci_write_dma(99, &src, 1, null, null, &dma_ch));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_sci_read_dma(99, &dst, 1, null, null, &dma_ch));

    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_sci_write_dma(0, &src, 0, null, null, &dma_ch));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_sci_read_dma(0, &dst, 0, null, null, &dma_ch));
}

test "ra8_sci_write: 16-byte async TX drains via TXI" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sci_init(0, &cfg));

    async_tx_cb_count = 0;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sci_attach_tx_handler(0, stubAsyncTxVisibility, null));

    var payload: [test_async_len]u8 = undefined;
    for (&payload, 0..) |*b, i| {
        b.* = t_tx_base + @as(u8, @intCast(i));
    }
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sci_write(0, &payload, test_async_len));

    const reg = soc.sci.ra8_sci(0);
    try std.testing.expect((reg.?.*.CCR0 & (@as(u32, 1) << @intCast(soc.sci.ra8_sci_ccr0_bit_tie))) != 0);

    for (payload) |expected| {
        hal.direct.ra8_sci_dispatch_txi(0);
        try std.testing.expectEqual(@as(u32, expected), reg.?.*.TDR & 0xFF);
    }
    try std.testing.expectEqual(@as(u32, 0), reg.?.*.CCR0 & (@as(u32, 1) << @intCast(soc.sci.ra8_sci_ccr0_bit_tie)));
    try std.testing.expectEqual(@as(i32, @intCast(test_async_len)), async_tx_cb_count);

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sci_write(0, &payload, test_async_len));
}

test "ra8_sci_read: 16-byte async RX captures via RXI" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sci_init(1, &cfg));

    var buf: [test_async_len]u8 = @splat(0);
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sci_read(1, &buf, test_async_len));

    const reg = soc.sci.ra8_sci(1);
    try std.testing.expect((reg.?.*.CCR0 & (@as(u32, 1) << @intCast(soc.sci.ra8_sci_ccr0_bit_rie))) != 0);

    for (0..test_async_len) |i| {
        reg.?.*.RDR = @as(u32, t_rx_base) + @as(u32, @intCast(i));
        hal.direct.ra8_sci_dispatch_rxi(1);
    }
    try std.testing.expectEqual(@as(u32, 0), reg.?.*.CCR0 & (@as(u32, 1) << @intCast(soc.sci.ra8_sci_ccr0_bit_rie)));
    for (buf, 0..) |got, i| {
        try std.testing.expectEqual(@as(u8, 0x80) + @as(u8, @intCast(i)), got);
    }
}

test "ra8_sci_abort: TX direction disarms TIE mid-stream" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sci_init(2, &cfg));

    var payload: [test_async_len]u8 = undefined;
    for (&payload, 0..) |*b, i| {
        b.* = @intCast(i);
    }
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sci_write(2, &payload, test_async_len));

    for (0..8) |_| {
        hal.direct.ra8_sci_dispatch_txi(2);
    }
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sci_abort(2, ht.ra8_sci_dir_tx));

    try std.testing.expectEqual(
        @as(u32, 0),
        soc.sci.ra8_sci(2).?.*.CCR0 & (@as(u32, 1) << @intCast(soc.sci.ra8_sci_ccr0_bit_tie)),
    );
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sci_write(2, &payload, test_async_len));
}

test "ra8_sci_read_stop: returns bytes still pending" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sci_init(3, &cfg));

    var buf: [test_async_len]u8 = @splat(0);
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sci_read(3, &buf, test_async_len));

    const reg = soc.sci.ra8_sci(3);
    for (0..4) |i| {
        reg.?.*.RDR = @intCast(i);
        hal.direct.ra8_sci_dispatch_rxi(3);
    }

    var remaining: u32 = 0;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sci_read_stop(3, &remaining));
    try std.testing.expectEqual(@as(u32, test_async_len - 4), remaining);
    try std.testing.expectEqual(@as(u32, 0), reg.?.*.CCR0 & (@as(u32, 1) << @intCast(soc.sci.ra8_sci_ccr0_bit_rie)));

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sci_read_stop(3, &remaining));
    try std.testing.expectEqual(@as(u32, 0), remaining);
}

test "ra8_sci_baud_calculate: 115200 @ 60 MHz within 2 percent" {
    prep();

    var brr: u16 = 0;
    var clk_div: u8 = 0;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sci_baud_calculate(115200, 60000000, &brr, &clk_div));
    try std.testing.expectEqual(@as(u16, 15), brr);
    try std.testing.expectEqual(@as(u8, 0), clk_div);

    const divisor: u32 = 32 * (@as(u32, 1) << @intCast(2 * clk_div));
    const effective: u32 = 60000000 / (divisor * (@as(u32, brr) + 1));
    const diff: u32 = if (effective > t_baud_nominal) effective - t_baud_nominal else t_baud_nominal - effective;
    const err_x_100: u32 = (diff * t_pct_scale) / t_baud_nominal;
    try std.testing.expect(err_x_100 < 2);

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sci_baud_calculate(1200, 60000000, &brr, &clk_div));
    try std.testing.expect(clk_div > 0);

    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_sci_baud_calculate(0xFFFFFFFF, 1000, &brr, &clk_div));
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_sci_baud_calculate(115200, 60000000, null, &clk_div));
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_sci_baud_calculate(115200, 60000000, &brr, null));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_sci_baud_calculate(0, 60000000, &brr, &clk_div));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_sci_baud_calculate(115200, 0, &brr, &clk_div));
}

test "ra8_sci_receive_suspend / resume toggles CCR0.RE" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sci_init(4, &cfg));

    const reg = soc.sci.ra8_sci(4);
    try std.testing.expect((reg.?.*.CCR0 & (@as(u32, 1) << @intCast(soc.sci.ra8_sci_ccr0_bit_re))) != 0);

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sci_receive_suspend(4));
    try std.testing.expectEqual(@as(u32, 0), reg.?.*.CCR0 & (@as(u32, 1) << @intCast(soc.sci.ra8_sci_ccr0_bit_re)));

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sci_receive_resume(4));
    try std.testing.expect((reg.?.*.CCR0 & (@as(u32, 1) << @intCast(soc.sci.ra8_sci_ccr0_bit_re))) != 0);

    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_sci_receive_suspend(99));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_sci_receive_resume(99));
}

test "ra8_sci async API: NULL + bad-channel rejection" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sci_init(5, &cfg));

    var buf = [_]u8{0};
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_sci_write(5, null, 1));
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_sci_read(5, null, 1));

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sci_write(5, null, 0));
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sci_read(5, null, 0));

    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_sci_write(99, &buf, 1));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_sci_read(99, &buf, 1));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_sci_abort(99, ht.ra8_sci_dir_both));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_sci_abort(5, @as(ht.Ra8SciDir, 0xFF)));

    var remaining: u32 = 0;
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_sci_read_stop(5, null));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_sci_read_stop(99, &remaining));

    var pl: [test_async_len]u8 = @splat(0);
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sci_write(5, &pl, test_async_len));
    try std.testing.expectEqual(fw_core.err.busy, hal.direct.ra8_sci_write(5, &pl, test_async_len));
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sci_abort(5, ht.ra8_sci_dir_tx));

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sci_read(5, &buf, 1));
    try std.testing.expectEqual(fw_core.err.busy, hal.direct.ra8_sci_read(5, &buf, 1));
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sci_abort(5, ht.ra8_sci_dir_rx));

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sci_deinit(5));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_sci_write(5, &pl, 1));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_sci_read(5, &buf, 1));
}

test "mcdc: internal_brr (baud|pclk == 0) decision" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sci_init(mcdc_sci_ch_ok, &cfg));
    try std.testing.expect(soc.sci.ra8_sci(mcdc_sci_ch_ok).?.*.CCR2 != 0);

    prep();
    const cfg_v2: ht.Ra8SciCfg = .{
        .baud = mcdc_sci_baud_zero,
        .data_bits = ht.ra8_sci_data_8,
        .parity = ht.ra8_sci_parity_none,
        .stop_bits = ht.ra8_sci_stop_1,
        .pclk_hz = mcdc_sci_pclk_ok,
    };
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sci_init(mcdc_sci_ch_ok, &cfg_v2));

    prep();
    const cfg_v3: ht.Ra8SciCfg = .{
        .baud = mcdc_sci_baud_ok,
        .data_bits = ht.ra8_sci_data_8,
        .parity = ht.ra8_sci_parity_none,
        .stop_bits = ht.ra8_sci_stop_1,
        .pclk_hz = mcdc_sci_pclk_zero,
    };
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sci_init(mcdc_sci_ch_ok, &cfg_v3));
}

test "mcdc: write_polling (data&&len) decision" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sci_init(mcdc_sci_ch_ok, &cfg));

    const buf = [_]u8{0xA5};
    soc.sci.ra8_sci(mcdc_sci_ch_ok).?.*.CSR = @as(u32, 1) << @intCast(soc.sci.ra8_sci_csr_bit_tdre);
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sci_write_polling(mcdc_sci_ch_ok, &buf, mcdc_sci_len_one));
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sci_write_polling(mcdc_sci_ch_ok, null, mcdc_sci_len_zero));
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_sci_write_polling(mcdc_sci_ch_ok, null, mcdc_sci_len_one));
}

test "mcdc: baud_calculate (baud|pclk == 0) decision" {
    prep();

    var brr: u16 = 0;
    var clk_div: u8 = 0;
    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_sci_baud_calculate(mcdc_sci_baud_ok, mcdc_sci_pclk_ok, &brr, &clk_div),
    );
    try std.testing.expectEqual(
        fw_core.err.invalid_arg,
        hal.direct.ra8_sci_baud_calculate(mcdc_sci_baud_zero, mcdc_sci_pclk_ok, &brr, &clk_div),
    );
    try std.testing.expectEqual(
        fw_core.err.invalid_arg,
        hal.direct.ra8_sci_baud_calculate(mcdc_sci_baud_ok, mcdc_sci_pclk_zero, &brr, &clk_div),
    );
}

test "ra8_sci_baud_calculate: 64-bit denominator rejects unreachable large baud" {
    prep();

    var brr: u16 = mcdc_sci_brr_sentinel;
    var clk_div: u8 = mcdc_sci_div_sentinel;
    try std.testing.expectEqual(
        fw_core.err.invalid_arg,
        hal.direct.ra8_sci_baud_calculate(mcdc_sci_baud_large, mcdc_sci_pclk_ok, &brr, &clk_div),
    );
    try std.testing.expectEqual(mcdc_sci_brr_sentinel, brr);
    try std.testing.expectEqual(mcdc_sci_div_sentinel, clk_div);
}

test "mcdc: ra8_sci_write (data&&len) decision" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sci_init(mcdc_sci_ch_ok, &cfg));

    const buf = [_]u8{0x5A};
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sci_write(mcdc_sci_ch_ok, &buf, mcdc_sci_len_one));
    _ = hal.direct.ra8_sci_abort(mcdc_sci_ch_ok, ht.ra8_sci_dir_tx);

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sci_write(mcdc_sci_ch_ok, null, mcdc_sci_len_zero));
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_sci_write(mcdc_sci_ch_ok, null, mcdc_sci_len_one));
}

test "mcdc: ra8_sci_read (buf&&len) decision" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sci_init(mcdc_sci_ch_ok, &cfg));

    var buf = [_]u8{0};
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sci_read(mcdc_sci_ch_ok, &buf, mcdc_sci_len_one));
    _ = hal.direct.ra8_sci_abort(mcdc_sci_ch_ok, ht.ra8_sci_dir_rx);

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sci_read(mcdc_sci_ch_ok, null, mcdc_sci_len_zero));
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_sci_read(mcdc_sci_ch_ok, null, mcdc_sci_len_one));
}

test "mcdc: ra8_sci_abort 3-condition direction decision" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sci_init(mcdc_sci_ch_ok, &cfg));

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sci_abort(mcdc_sci_ch_ok, ht.ra8_sci_dir_tx));
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sci_abort(mcdc_sci_ch_ok, ht.ra8_sci_dir_rx));
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sci_abort(mcdc_sci_ch_ok, ht.ra8_sci_dir_both));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_sci_abort(mcdc_sci_ch_ok, @as(ht.Ra8SciDir, 0xFF)));
}

test "write_dma sequential reg and len guards" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_dma_init());
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sci_init(mcdc_sci_ch_ok, &cfg));

    const src = [_]u8{0x77};
    var dma_ch: u8 = t_dma_ch_unset;
    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_sci_write_dma(mcdc_sci_ch_ok, &src, @intCast(mcdc_sci_len_one), null, null, &dma_ch),
    );
    try std.testing.expectEqual(
        fw_core.err.invalid_arg,
        hal.direct.ra8_sci_write_dma(mcdc_sci_ch_bad, &src, @intCast(mcdc_sci_len_one), null, null, &dma_ch),
    );
    try std.testing.expectEqual(
        fw_core.err.invalid_arg,
        hal.direct.ra8_sci_write_dma(mcdc_sci_ch_ok, &src, @intCast(mcdc_sci_len_zero), null, null, &dma_ch),
    );
}

test "read_dma sequential reg and len guards" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_dma_init());
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sci_init(mcdc_sci_ch_ok, &cfg));

    var dst = [_]u8{0};
    var dma_ch: u8 = t_dma_ch_unset;
    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_sci_read_dma(mcdc_sci_ch_ok, &dst, @intCast(mcdc_sci_len_one), null, null, &dma_ch),
    );
    try std.testing.expectEqual(
        fw_core.err.invalid_arg,
        hal.direct.ra8_sci_read_dma(mcdc_sci_ch_bad, &dst, @intCast(mcdc_sci_len_one), null, null, &dma_ch),
    );
    try std.testing.expectEqual(
        fw_core.err.invalid_arg,
        hal.direct.ra8_sci_read_dma(mcdc_sci_ch_ok, &dst, @intCast(mcdc_sci_len_zero), null, null, &dma_ch),
    );
}
