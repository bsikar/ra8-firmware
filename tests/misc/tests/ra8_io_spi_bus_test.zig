// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/misc/src/test_ra8_io_spi_bus.c`.

const std = @import("std");
const c = @import("c");
const ra8_io = @import("ra8_io");
const soc = @import("soc_ra8");

const k_test_spi_b_ch: u8 = 0;
const k_test_spi_b_ch_oor: u8 = 2;
const k_test_sci_ch: u8 = 0;
const k_test_sci_ch_oor: u8 = 10;
const k_test_baud_hz: u32 = 1_000_000;
const k_test_pclk_hz: u32 = 100_000_000;
const k_test_tx_byte: u8 = 0xA5;
const k_test_rx_byte: u8 = 0x5A;
const k_test_multi_len: usize = 3;

fn internalPrep() void {
    c.ra8_fake_mmap_reset();
    _ = c.ra8_mstp_init();
}

fn internalBringUpSpiB() !void {
    const cfg: c.ra8_spi_cfg_t = .{
        .baud_hz = k_test_baud_hz,
        .pclka_hz = k_test_pclk_hz,
        .mode = c.k_ra8_spi_mode_0,
        .lsb_first = false,
    };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_spi_init(k_test_spi_b_ch, &cfg));
    soc.spi.ra8_spi(k_test_spi_b_ch).?.SPSR = soc.spi.k_ra8_spsr_mask_sptef | soc.spi.k_ra8_spsr_mask_sprf;
}

fn internalBringUpSciSpi() !void {
    const cfg: c.ra8_sci_spi_cfg_t = .{
        .baud_hz = k_test_baud_hz,
        .pclk_hz = k_test_pclk_hz,
        .mode = c.k_ra8_spi_mode_0,
        .lsb_first = false,
    };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sci_spi_init(k_test_sci_ch, &cfg));
    const reg = soc.sci.ra8_sci(k_test_sci_ch).?;
    reg.*.CSR = (@as(u32, 1) << @intCast(soc.sci.k_ra8_sci_csr_bit_tdre)) |
        (@as(u32, 1) << @intCast(soc.sci.k_ra8_sci_csr_bit_rdrf));
    reg.*.RDR = k_test_rx_byte;
}

test "ra8_io_spi_bus: NULL handle + never-bound handle rejected" {
    internalPrep();

    var rx: u8 = 0;
    var ops: c.ra8_spi_bus_ops_t = .{};
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_io_spi_bus_xfer8(null, k_test_tx_byte, &rx));
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.ra8_io_spi_bus_write_read(null, &rx, &rx, 1, c.k_ra8_spi_width_8),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.ra8_io_spi_bus_set_clock(null, k_test_baud_hz, k_test_pclk_hz),
    );
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_io_spi_bus_as_ops(null, &ops));

    const unbound: c.ra8_io_spi_bus_t = .{};
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, c.ra8_io_spi_bus_xfer8(&unbound, k_test_tx_byte, &rx));
    try std.testing.expectEqual(
        c.k_ra8_err_not_initialized,
        c.ra8_io_spi_bus_write_read(&unbound, &rx, &rx, 1, c.k_ra8_spi_width_8),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_not_initialized,
        c.ra8_io_spi_bus_set_clock(&unbound, k_test_baud_hz, k_test_pclk_hz),
    );
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, c.ra8_io_spi_bus_as_ops(&unbound, &ops));
}

test "ra8_io_spi_bus: binder NULL / channel-range rejection" {
    internalPrep();

    var bus: c.ra8_io_spi_bus_t = .{};
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, ra8_io.spi_bus_spi_b.ra8_io_spi_bus_bind_spi_b(null, k_test_spi_b_ch));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_io_spi_bus_bind_sci_spi(null, k_test_sci_ch));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, ra8_io.spi_bus_spi_b.ra8_io_spi_bus_bind_spi_b(@ptrCast(&bus), k_test_spi_b_ch_oor));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_io_spi_bus_bind_sci_spi(&bus, k_test_sci_ch_oor));

    var rx: u8 = 0;
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, c.ra8_io_spi_bus_xfer8(&bus, k_test_tx_byte, &rx));

    try std.testing.expectEqual(c.k_ra8_ok, ra8_io.spi_bus_spi_b.ra8_io_spi_bus_bind_spi_b(@ptrCast(&bus), k_test_spi_b_ch));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_spi_bus_bind_sci_spi(&bus, k_test_sci_ch));
}

test "ra8_io_spi_bus: SPI_B xfer8 / write_read / set_clock forward" {
    internalPrep();
    try internalBringUpSpiB();

    var bus: c.ra8_io_spi_bus_t = .{};
    try std.testing.expectEqual(c.k_ra8_ok, ra8_io.spi_bus_spi_b.ra8_io_spi_bus_bind_spi_b(@ptrCast(&bus), k_test_spi_b_ch));

    var rx: u8 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_spi_bus_xfer8(&bus, k_test_tx_byte, &rx));
    try std.testing.expectEqual(k_test_tx_byte, rx);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_spi_bus_xfer8(&bus, k_test_tx_byte, null));

    soc.spi.ra8_spi(k_test_spi_b_ch).?.SPSR = soc.spi.k_ra8_spsr_mask_sptef | soc.spi.k_ra8_spsr_mask_sprf;
    const tx_buf = [k_test_multi_len]u8{ 0x11, 0x22, 0x33 };
    var rx_buf: [k_test_multi_len]u8 = @splat(0);
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_io_spi_bus_write_read(&bus, &tx_buf, &rx_buf, @intCast(k_test_multi_len), c.k_ra8_spi_width_8),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.ra8_io_spi_bus_write_read(&bus, null, null, 1, c.k_ra8_spi_width_8),
    );

    soc.spi.ra8_spi(k_test_spi_b_ch).?.SPCR3 = 0;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_io_spi_bus_set_clock(&bus, k_test_baud_hz, k_test_pclk_hz),
    );
    try std.testing.expect((soc.spi.ra8_spi(k_test_spi_b_ch).?.SPCR3 & soc.spi.k_ra8_spcr3_mask_spbr) != 0);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_spi_deinit(k_test_spi_b_ch));
}

test "ra8_io_spi_bus: SCI xfer8 / write_read / set_clock forward" {
    internalPrep();
    try internalBringUpSciSpi();

    var bus: c.ra8_io_spi_bus_t = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_spi_bus_bind_sci_spi(&bus, k_test_sci_ch));

    const reg = soc.sci.ra8_sci(k_test_sci_ch).?;
    var rx: u8 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_spi_bus_xfer8(&bus, k_test_tx_byte, &rx));
    try std.testing.expectEqual(@as(u32, k_test_tx_byte), reg.*.TDR & 0xFF);
    try std.testing.expectEqual(k_test_rx_byte, rx);

    reg.*.CSR = (@as(u32, 1) << @intCast(soc.sci.k_ra8_sci_csr_bit_tdre)) |
        (@as(u32, 1) << @intCast(soc.sci.k_ra8_sci_csr_bit_rdrf));
    reg.*.RDR = k_test_rx_byte;
    const tx_buf = [k_test_multi_len]u8{ 0x44, 0x55, 0x66 };
    var rx_buf: [k_test_multi_len]u8 = @splat(0);
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_io_spi_bus_write_read(&bus, &tx_buf, &rx_buf, @intCast(k_test_multi_len), c.k_ra8_spi_width_8),
    );
    try std.testing.expectEqual(@as(u32, 0x66), reg.*.TDR & 0xFF);
    try std.testing.expectEqual(k_test_rx_byte, rx_buf[0]);

    reg.*.CCR2 = 0;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_io_spi_bus_set_clock(&bus, k_test_baud_hz, k_test_pclk_hz),
    );
    try std.testing.expect(reg.*.CCR2 != 0);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sci_spi_deinit(k_test_sci_ch));
}

test "ra8_io_spi_bus: SCI backend rejects non-8-bit widths" {
    internalPrep();
    try internalBringUpSciSpi();

    var bus: c.ra8_io_spi_bus_t = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_spi_bus_bind_sci_spi(&bus, k_test_sci_ch));

    var buf: [k_test_multi_len]u8 = @splat(0);
    try std.testing.expectEqual(
        c.k_ra8_err_not_supported,
        c.ra8_io_spi_bus_write_read(&bus, &buf, &buf, 1, c.k_ra8_spi_width_16),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_not_supported,
        c.ra8_io_spi_bus_write_read(&bus, &buf, &buf, 1, c.k_ra8_spi_width_32),
    );
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_io_spi_bus_write_read(&bus, &buf, &buf, 1, c.k_ra8_spi_width_8),
    );
}

test "ra8_io_spi_bus_as_ops: seam trampoline forwards + guards" {
    internalPrep();
    try internalBringUpSpiB();

    var bus: c.ra8_io_spi_bus_t = .{};
    try std.testing.expectEqual(c.k_ra8_ok, ra8_io.spi_bus_spi_b.ra8_io_spi_bus_bind_spi_b(@ptrCast(&bus), k_test_spi_b_ch));

    var ops: c.ra8_spi_bus_ops_t = .{};
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_io_spi_bus_as_ops(&bus, null));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_spi_bus_as_ops(&bus, &ops));
    try std.testing.expect(ops.xfer8 != null);
    try std.testing.expectEqual(@as(?*anyopaque, @ptrCast(&bus)), ops.ctx);

    var rx: u8 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, ops.xfer8.?(ops.ctx, k_test_tx_byte, &rx));
    try std.testing.expectEqual(k_test_tx_byte, rx);

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, ops.xfer8.?(null, k_test_tx_byte, &rx));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_spi_deinit(k_test_spi_b_ch));
}
