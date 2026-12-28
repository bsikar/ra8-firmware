//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! DMA, async, and MC/DC tests for the SCI_B driver (ra8_sci.c).

const std = @import("std");
const c = @import("hal_part2_api");
const fake_dma = @import("fake_dma.zig").forC(c);

const k_t_dma_ch_unset: u8 = 0xFF;
const k_t_rdr_byte: u8 = 0x42;
const k_t_tx_base: u8 = 0x40;
const k_t_rx_base: u8 = 0x80;
const k_t_baud_nominal: u32 = 115200;
const k_t_pct_scale: u32 = 100;
const k_test_async_len: usize = 16;

const k_mcdc_sci_ch_ok: u8 = 0;
const k_mcdc_sci_ch_bad: u8 = 99;
const k_mcdc_sci_baud_zero: u32 = 0;
const k_mcdc_sci_baud_ok: u32 = 115200;
const k_mcdc_sci_pclk_zero: u32 = 0;
const k_mcdc_sci_pclk_ok: u32 = 60000000;
const k_mcdc_sci_len_zero: u32 = 0;
const k_mcdc_sci_len_one: u32 = 1;
const k_mcdc_sci_baud_large: u32 = 134217728;
const k_mcdc_sci_brr_sentinel: u16 = 0xA55A;
const k_mcdc_sci_div_sentinel: u8 = 0xA5;

fn prep() void {
    c.ra8_fake_mmap_reset();
    c.ra8_fake_mmio_reset();
    _ = c.ra8_mstp_init();
}

const k_cfg: c.Ra8SciCfg = .{
    .baud = 115200,
    .data_bits = c.k_ra8_sci_data_8,
    .parity = c.k_ra8_sci_parity_none,
    .stop_bits = c.k_ra8_sci_stop_1,
    .pclk_hz = 60000000,
};

var s_dma_complete_count: i32 = 0;
var s_async_tx_cb_count: i32 = 0;

fn stubDmaDone(ctx: ?*anyopaque) callconv(.c) void {
    _ = ctx;
    s_dma_complete_count += 1;
}

fn stubAsyncTxVisibility(ctx: ?*anyopaque, byte: ?*u8) callconv(.c) bool {
    _ = ctx;
    _ = byte;
    s_async_tx_cb_count += 1;
    return true;
}

test "ra8_sci_write_dma: buffer streams into TDR via DMA" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_dma_init());
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sci_init(0, &k_cfg));

    const src = [_]u8{ 0xAA, 0xBB, 0xCC, 0xDD };
    var dma_ch: u8 = k_t_dma_ch_unset;
    s_dma_complete_count = 0;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_sci_write_dma(0, &src, src.len, stubDmaDone, null, &dma_ch),
    );
    try std.testing.expect(dma_ch < 8);

    try std.testing.expectEqual(c.k_ra8_ok, fake_dma.ra8_fake_dma_memcpy(dma_ch));
    try std.testing.expectEqual(@as(u32, 0xDD), c.ra8_sci(0).?.*.TDR & 0xFF);

    try std.testing.expectEqual(c.k_ra8_ok, fake_dma.ra8_fake_dma_complete(dma_ch));
    try std.testing.expectEqual(@as(i32, 1), s_dma_complete_count);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_dma_release(dma_ch));
}

test "ra8_sci_read_dma: RDR streams into buffer via DMA" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_dma_init());
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sci_init(0, &k_cfg));

    c.ra8_sci(0).?.*.RDR = k_t_rdr_byte;

    var out: [3]u8 = @splat(0);
    var dma_ch: u8 = k_t_dma_ch_unset;
    s_dma_complete_count = 0;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_sci_read_dma(0, &out, out.len, stubDmaDone, null, &dma_ch),
    );
    try std.testing.expect(dma_ch < 8);

    try std.testing.expectEqual(c.k_ra8_ok, fake_dma.ra8_fake_dma_memcpy(dma_ch));
    try std.testing.expectEqual(@as(u8, 0x42), out[0]);
    try std.testing.expectEqual(@as(u8, 0x42), out[1]);
    try std.testing.expectEqual(@as(u8, 0x42), out[2]);

    try std.testing.expectEqual(c.k_ra8_ok, fake_dma.ra8_fake_dma_complete(dma_ch));
    try std.testing.expectEqual(@as(i32, 1), s_dma_complete_count);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_dma_release(dma_ch));
}

test "ra8_sci_{write,read}_dma: arg validation" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_dma_init());
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sci_init(0, &k_cfg));

    var dma_ch: u8 = 0;
    const src = [_]u8{0x01};
    var dst: [1]u8 = @splat(0);

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_sci_write_dma(0, null, 1, null, null, &dma_ch));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_sci_write_dma(0, &src, 1, null, null, null));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_sci_read_dma(0, null, 1, null, null, &dma_ch));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_sci_read_dma(0, &dst, 1, null, null, null));

    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_sci_write_dma(99, &src, 1, null, null, &dma_ch));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_sci_read_dma(99, &dst, 1, null, null, &dma_ch));

    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_sci_write_dma(0, &src, 0, null, null, &dma_ch));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_sci_read_dma(0, &dst, 0, null, null, &dma_ch));
}

test "ra8_sci_write: 16-byte async TX drains via TXI" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sci_init(0, &k_cfg));

    s_async_tx_cb_count = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sci_attach_tx_handler(0, stubAsyncTxVisibility, null));

    var payload: [k_test_async_len]u8 = undefined;
    for (&payload, 0..) |*b, i| {
        b.* = k_t_tx_base + @as(u8, @intCast(i));
    }
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sci_write(0, &payload, k_test_async_len));

    const reg = c.ra8_sci(0);
    try std.testing.expect((reg.?.*.CCR0 & (@as(u32, 1) << @intCast(c.k_ra8_sci_ccr0_bit_tie))) != 0);

    for (payload) |expected| {
        c.ra8_sci_dispatch_txi(0);
        try std.testing.expectEqual(@as(u32, expected), reg.?.*.TDR & 0xFF);
    }
    try std.testing.expectEqual(@as(u32, 0), reg.?.*.CCR0 & (@as(u32, 1) << @intCast(c.k_ra8_sci_ccr0_bit_tie)));
    try std.testing.expectEqual(@as(i32, @intCast(k_test_async_len)), s_async_tx_cb_count);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sci_write(0, &payload, k_test_async_len));
}

test "ra8_sci_read: 16-byte async RX captures via RXI" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sci_init(1, &k_cfg));

    var buf: [k_test_async_len]u8 = @splat(0);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sci_read(1, &buf, k_test_async_len));

    const reg = c.ra8_sci(1);
    try std.testing.expect((reg.?.*.CCR0 & (@as(u32, 1) << @intCast(c.k_ra8_sci_ccr0_bit_rie))) != 0);

    for (0..k_test_async_len) |i| {
        reg.?.*.RDR = @as(u32, k_t_rx_base) + @as(u32, @intCast(i));
        c.ra8_sci_dispatch_rxi(1);
    }
    try std.testing.expectEqual(@as(u32, 0), reg.?.*.CCR0 & (@as(u32, 1) << @intCast(c.k_ra8_sci_ccr0_bit_rie)));
    for (buf, 0..) |got, i| {
        try std.testing.expectEqual(@as(u8, 0x80) + @as(u8, @intCast(i)), got);
    }
}

test "ra8_sci_abort: TX direction disarms TIE mid-stream" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sci_init(2, &k_cfg));

    var payload: [k_test_async_len]u8 = undefined;
    for (&payload, 0..) |*b, i| {
        b.* = @intCast(i);
    }
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sci_write(2, &payload, k_test_async_len));

    for (0..8) |_| {
        c.ra8_sci_dispatch_txi(2);
    }
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sci_abort(2, c.k_ra8_sci_dir_tx));

    try std.testing.expectEqual(
        @as(u32, 0),
        c.ra8_sci(2).?.*.CCR0 & (@as(u32, 1) << @intCast(c.k_ra8_sci_ccr0_bit_tie)),
    );
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sci_write(2, &payload, k_test_async_len));
}

test "ra8_sci_read_stop: returns bytes still pending" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sci_init(3, &k_cfg));

    var buf: [k_test_async_len]u8 = @splat(0);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sci_read(3, &buf, k_test_async_len));

    const reg = c.ra8_sci(3);
    for (0..4) |i| {
        reg.?.*.RDR = @intCast(i);
        c.ra8_sci_dispatch_rxi(3);
    }

    var remaining: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sci_read_stop(3, &remaining));
    try std.testing.expectEqual(@as(u32, k_test_async_len - 4), remaining);
    try std.testing.expectEqual(@as(u32, 0), reg.?.*.CCR0 & (@as(u32, 1) << @intCast(c.k_ra8_sci_ccr0_bit_rie)));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sci_read_stop(3, &remaining));
    try std.testing.expectEqual(@as(u32, 0), remaining);
}

test "ra8_sci_baud_calculate: 115200 @ 60 MHz within 2 percent" {
    prep();

    var brr: u16 = 0;
    var clk_div: u8 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sci_baud_calculate(115200, 60000000, &brr, &clk_div));
    try std.testing.expectEqual(@as(u16, 15), brr);
    try std.testing.expectEqual(@as(u8, 0), clk_div);

    const divisor: u32 = 32 * (@as(u32, 1) << @intCast(2 * clk_div));
    const effective: u32 = 60000000 / (divisor * (@as(u32, brr) + 1));
    const diff: u32 = if (effective > k_t_baud_nominal) effective - k_t_baud_nominal else k_t_baud_nominal - effective;
    const err_x_100: u32 = (diff * k_t_pct_scale) / k_t_baud_nominal;
    try std.testing.expect(err_x_100 < 2);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sci_baud_calculate(1200, 60000000, &brr, &clk_div));
    try std.testing.expect(clk_div > 0);

    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_sci_baud_calculate(0xFFFFFFFF, 1000, &brr, &clk_div));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_sci_baud_calculate(115200, 60000000, null, &clk_div));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_sci_baud_calculate(115200, 60000000, &brr, null));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_sci_baud_calculate(0, 60000000, &brr, &clk_div));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_sci_baud_calculate(115200, 0, &brr, &clk_div));
}

test "ra8_sci_receive_suspend / resume toggles CCR0.RE" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sci_init(4, &k_cfg));

    const reg = c.ra8_sci(4);
    try std.testing.expect((reg.?.*.CCR0 & (@as(u32, 1) << @intCast(c.k_ra8_sci_ccr0_bit_re))) != 0);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sci_receive_suspend(4));
    try std.testing.expectEqual(@as(u32, 0), reg.?.*.CCR0 & (@as(u32, 1) << @intCast(c.k_ra8_sci_ccr0_bit_re)));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sci_receive_resume(4));
    try std.testing.expect((reg.?.*.CCR0 & (@as(u32, 1) << @intCast(c.k_ra8_sci_ccr0_bit_re))) != 0);

    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_sci_receive_suspend(99));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_sci_receive_resume(99));
}

test "ra8_sci async API: NULL + bad-channel rejection" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sci_init(5, &k_cfg));

    var buf = [_]u8{0};
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_sci_write(5, null, 1));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_sci_read(5, null, 1));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sci_write(5, null, 0));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sci_read(5, null, 0));

    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_sci_write(99, &buf, 1));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_sci_read(99, &buf, 1));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_sci_abort(99, c.k_ra8_sci_dir_both));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_sci_abort(5, @as(c.Ra8SciDir, 0xFF)));

    var remaining: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_sci_read_stop(5, null));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_sci_read_stop(99, &remaining));

    var pl: [k_test_async_len]u8 = @splat(0);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sci_write(5, &pl, k_test_async_len));
    try std.testing.expectEqual(c.k_ra8_err_busy, c.ra8_sci_write(5, &pl, k_test_async_len));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sci_abort(5, c.k_ra8_sci_dir_tx));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sci_read(5, &buf, 1));
    try std.testing.expectEqual(c.k_ra8_err_busy, c.ra8_sci_read(5, &buf, 1));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sci_abort(5, c.k_ra8_sci_dir_rx));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sci_deinit(5));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_sci_write(5, &pl, 1));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_sci_read(5, &buf, 1));
}

test "mcdc: internal_brr (baud|pclk == 0) decision" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sci_init(k_mcdc_sci_ch_ok, &k_cfg));
    try std.testing.expect(c.ra8_sci(k_mcdc_sci_ch_ok).?.*.CCR2 != 0);

    prep();
    const cfg_v2: c.Ra8SciCfg = .{
        .baud = k_mcdc_sci_baud_zero,
        .data_bits = c.k_ra8_sci_data_8,
        .parity = c.k_ra8_sci_parity_none,
        .stop_bits = c.k_ra8_sci_stop_1,
        .pclk_hz = k_mcdc_sci_pclk_ok,
    };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sci_init(k_mcdc_sci_ch_ok, &cfg_v2));

    prep();
    const cfg_v3: c.Ra8SciCfg = .{
        .baud = k_mcdc_sci_baud_ok,
        .data_bits = c.k_ra8_sci_data_8,
        .parity = c.k_ra8_sci_parity_none,
        .stop_bits = c.k_ra8_sci_stop_1,
        .pclk_hz = k_mcdc_sci_pclk_zero,
    };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sci_init(k_mcdc_sci_ch_ok, &cfg_v3));
}

test "mcdc: write_polling (data&&len) decision" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sci_init(k_mcdc_sci_ch_ok, &k_cfg));

    const buf = [_]u8{0xA5};
    c.ra8_sci(k_mcdc_sci_ch_ok).?.*.CSR = @as(u32, 1) << @intCast(c.k_ra8_sci_csr_bit_tdre);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sci_write_polling(k_mcdc_sci_ch_ok, &buf, k_mcdc_sci_len_one));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sci_write_polling(k_mcdc_sci_ch_ok, null, k_mcdc_sci_len_zero));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_sci_write_polling(k_mcdc_sci_ch_ok, null, k_mcdc_sci_len_one));
}

test "mcdc: baud_calculate (baud|pclk == 0) decision" {
    prep();

    var brr: u16 = 0;
    var clk_div: u8 = 0;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_sci_baud_calculate(k_mcdc_sci_baud_ok, k_mcdc_sci_pclk_ok, &brr, &clk_div),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_sci_baud_calculate(k_mcdc_sci_baud_zero, k_mcdc_sci_pclk_ok, &brr, &clk_div),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_sci_baud_calculate(k_mcdc_sci_baud_ok, k_mcdc_sci_pclk_zero, &brr, &clk_div),
    );
}

test "ra8_sci_baud_calculate: 64-bit denominator rejects unreachable large baud" {
    prep();

    var brr: u16 = k_mcdc_sci_brr_sentinel;
    var clk_div: u8 = k_mcdc_sci_div_sentinel;
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_sci_baud_calculate(k_mcdc_sci_baud_large, k_mcdc_sci_pclk_ok, &brr, &clk_div),
    );
    try std.testing.expectEqual(k_mcdc_sci_brr_sentinel, brr);
    try std.testing.expectEqual(k_mcdc_sci_div_sentinel, clk_div);
}

test "mcdc: ra8_sci_write (data&&len) decision" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sci_init(k_mcdc_sci_ch_ok, &k_cfg));

    const buf = [_]u8{0x5A};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sci_write(k_mcdc_sci_ch_ok, &buf, k_mcdc_sci_len_one));
    _ = c.ra8_sci_abort(k_mcdc_sci_ch_ok, c.k_ra8_sci_dir_tx);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sci_write(k_mcdc_sci_ch_ok, null, k_mcdc_sci_len_zero));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_sci_write(k_mcdc_sci_ch_ok, null, k_mcdc_sci_len_one));
}

test "mcdc: ra8_sci_read (buf&&len) decision" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sci_init(k_mcdc_sci_ch_ok, &k_cfg));

    var buf = [_]u8{0};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sci_read(k_mcdc_sci_ch_ok, &buf, k_mcdc_sci_len_one));
    _ = c.ra8_sci_abort(k_mcdc_sci_ch_ok, c.k_ra8_sci_dir_rx);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sci_read(k_mcdc_sci_ch_ok, null, k_mcdc_sci_len_zero));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_sci_read(k_mcdc_sci_ch_ok, null, k_mcdc_sci_len_one));
}

test "mcdc: ra8_sci_abort 3-condition direction decision" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sci_init(k_mcdc_sci_ch_ok, &k_cfg));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sci_abort(k_mcdc_sci_ch_ok, c.k_ra8_sci_dir_tx));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sci_abort(k_mcdc_sci_ch_ok, c.k_ra8_sci_dir_rx));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sci_abort(k_mcdc_sci_ch_ok, c.k_ra8_sci_dir_both));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_sci_abort(k_mcdc_sci_ch_ok, @as(c.Ra8SciDir, 0xFF)));
}

test "write_dma sequential reg and len guards" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_dma_init());
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sci_init(k_mcdc_sci_ch_ok, &k_cfg));

    const src = [_]u8{0x77};
    var dma_ch: u8 = k_t_dma_ch_unset;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_sci_write_dma(k_mcdc_sci_ch_ok, &src, @intCast(k_mcdc_sci_len_one), null, null, &dma_ch),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_sci_write_dma(k_mcdc_sci_ch_bad, &src, @intCast(k_mcdc_sci_len_one), null, null, &dma_ch),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_sci_write_dma(k_mcdc_sci_ch_ok, &src, @intCast(k_mcdc_sci_len_zero), null, null, &dma_ch),
    );
}

test "read_dma sequential reg and len guards" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_dma_init());
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sci_init(k_mcdc_sci_ch_ok, &k_cfg));

    var dst = [_]u8{0};
    var dma_ch: u8 = k_t_dma_ch_unset;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_sci_read_dma(k_mcdc_sci_ch_ok, &dst, @intCast(k_mcdc_sci_len_one), null, null, &dma_ch),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_sci_read_dma(k_mcdc_sci_ch_bad, &dst, @intCast(k_mcdc_sci_len_one), null, null, &dma_ch),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_sci_read_dma(k_mcdc_sci_ch_ok, &dst, @intCast(k_mcdc_sci_len_zero), null, null, &dma_ch),
    );
}
