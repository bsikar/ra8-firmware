// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Unit tests for `ra8_io_spi_bus`.

const std = @import("std");
const err = @import("fw_core").err;
const hal = @import("ra8_hal");
const ra8_io = @import("ra8_io");
const mocks = @import("ra8_test_mocks");
const p = @import("periph_test_helpers.zig");
const soc = @import("ra8_regs");

const test_spi_b_ch: u8 = 0;
const test_spi_b_ch_oor: u8 = 2;
const test_sci_ch: u8 = 0;
const test_sci_ch_oor: u8 = 10;
const test_baud_hz: u32 = 1_000_000;
const test_pclk_hz: u32 = 100_000_000;
const test_tx_byte: u8 = 0xA5;
const test_rx_byte: u8 = 0x5A;
const test_multi_len: usize = 3;

fn prep() void {
    mocks.ra8_fake_mmap_reset();
    _ = hal.abi.ra8_mstp_init();
}

fn bringUpSpiB() !void {
    const cfg: p.Ra8SpiCfg = .{
        .baud_hz = test_baud_hz,
        .pclka_hz = test_pclk_hz,
        .mode = p.ra8_spi_mode_0,
        .lsb_first = false,
    };
    try std.testing.expectEqual(err.ok, hal.abi.ra8_spi_init(test_spi_b_ch, &cfg));
    soc.spi.ra8_spi(test_spi_b_ch).?.SPSR = soc.spi.ra8_spsr_mask_sptef | soc.spi.ra8_spsr_mask_sprf;
}

fn bringUpSciSpi() !void {
    const cfg: p.Ra8SciSpiCfg = .{
        .baud_hz = test_baud_hz,
        .pclk_hz = test_pclk_hz,
        .mode = p.ra8_spi_mode_0,
        .lsb_first = false,
    };
    try std.testing.expectEqual(err.ok, hal.abi.ra8_sci_spi_init(test_sci_ch, &cfg));
    const reg = soc.sci.ra8_sci(test_sci_ch).?;
    reg.*.CSR = (@as(u32, 1) << @intCast(soc.sci.ra8_sci_csr_bit_tdre)) |
        (@as(u32, 1) << @intCast(soc.sci.ra8_sci_csr_bit_rdrf));
    reg.*.RDR = test_rx_byte;
}

test "ra8_io_spi_bus: NULL handle + never-bound handle rejected" {
    prep();

    var rx: u8 = 0;
    var ops: p.Ra8SpiBusOps = .{};
    try std.testing.expectEqual(err.null_ptr, ra8_io.spi_bus_mod.ra8_io_spi_bus_xfer8(null, test_tx_byte, &rx));
    try std.testing.expectEqual(
        err.null_ptr,
        ra8_io.spi_bus_mod.ra8_io_spi_bus_write_read(null, &rx, &rx, 1, p.ra8_spi_width_8),
    );
    try std.testing.expectEqual(
        err.null_ptr,
        ra8_io.spi_bus_mod.ra8_io_spi_bus_set_clock(null, test_baud_hz, test_pclk_hz),
    );
    try std.testing.expectEqual(err.null_ptr, ra8_io.abi.ra8_io_spi_bus_as_ops(null, &ops));

    const unbound: p.Ra8IoSpiBus = .{};
    try std.testing.expectEqual(err.not_initialized, ra8_io.spi_bus_mod.ra8_io_spi_bus_xfer8(&unbound, test_tx_byte, &rx));
    try std.testing.expectEqual(
        err.not_initialized,
        ra8_io.spi_bus_mod.ra8_io_spi_bus_write_read(&unbound, &rx, &rx, 1, p.ra8_spi_width_8),
    );
    try std.testing.expectEqual(
        err.not_initialized,
        ra8_io.spi_bus_mod.ra8_io_spi_bus_set_clock(&unbound, test_baud_hz, test_pclk_hz),
    );
    try std.testing.expectEqual(err.not_initialized, ra8_io.abi.ra8_io_spi_bus_as_ops(&unbound, &ops));
}

test "ra8_io_spi_bus: binder NULL / channel-range rejection" {
    prep();

    var bus: p.Ra8IoSpiBus = .{};
    try std.testing.expectEqual(err.null_ptr, ra8_io.abi.ra8_io_spi_bus_bind_spi_b(null, test_spi_b_ch));
    try std.testing.expectEqual(err.null_ptr, ra8_io.spi_bus_sci_spi_mod.ra8_io_spi_bus_bind_sci_spi(null, test_sci_ch));
    try std.testing.expectEqual(err.invalid_arg, ra8_io.abi.ra8_io_spi_bus_bind_spi_b(&bus, test_spi_b_ch_oor));
    try std.testing.expectEqual(err.invalid_arg, ra8_io.spi_bus_sci_spi_mod.ra8_io_spi_bus_bind_sci_spi(&bus, test_sci_ch_oor));

    var rx: u8 = 0;
    try std.testing.expectEqual(err.not_initialized, ra8_io.spi_bus_mod.ra8_io_spi_bus_xfer8(&bus, test_tx_byte, &rx));

    try std.testing.expectEqual(err.ok, ra8_io.abi.ra8_io_spi_bus_bind_spi_b(&bus, test_spi_b_ch));
    try std.testing.expectEqual(err.ok, ra8_io.spi_bus_sci_spi_mod.ra8_io_spi_bus_bind_sci_spi(&bus, test_sci_ch));
}

test "ra8_io_spi_bus: SPI_B xfer8 / write_read / set_clock forward" {
    prep();
    try bringUpSpiB();

    var bus: p.Ra8IoSpiBus = .{};
    try std.testing.expectEqual(err.ok, ra8_io.abi.ra8_io_spi_bus_bind_spi_b(&bus, test_spi_b_ch));

    var rx: u8 = 0;
    try std.testing.expectEqual(err.ok, ra8_io.spi_bus_mod.ra8_io_spi_bus_xfer8(&bus, test_tx_byte, &rx));
    try std.testing.expectEqual(test_tx_byte, rx);
    try std.testing.expectEqual(err.ok, ra8_io.spi_bus_mod.ra8_io_spi_bus_xfer8(&bus, test_tx_byte, null));

    soc.spi.ra8_spi(test_spi_b_ch).?.SPSR = soc.spi.ra8_spsr_mask_sptef | soc.spi.ra8_spsr_mask_sprf;
    const tx_buf = [test_multi_len]u8{ 0x11, 0x22, 0x33 };
    var rx_buf: [test_multi_len]u8 = @splat(0);
    try std.testing.expectEqual(
        err.ok,
        ra8_io.spi_bus_mod.ra8_io_spi_bus_write_read(&bus, &tx_buf, &rx_buf, @intCast(test_multi_len), p.ra8_spi_width_8),
    );
    try std.testing.expectEqual(
        err.null_ptr,
        ra8_io.spi_bus_mod.ra8_io_spi_bus_write_read(&bus, null, null, 1, p.ra8_spi_width_8),
    );

    soc.spi.ra8_spi(test_spi_b_ch).?.SPCR3 = 0;
    try std.testing.expectEqual(
        err.ok,
        ra8_io.spi_bus_mod.ra8_io_spi_bus_set_clock(&bus, test_baud_hz, test_pclk_hz),
    );
    try std.testing.expect((soc.spi.ra8_spi(test_spi_b_ch).?.SPCR3 & soc.spi.ra8_spcr3_mask_spbr) != 0);

    try std.testing.expectEqual(err.ok, hal.abi.ra8_spi_deinit(test_spi_b_ch));
}

test "ra8_io_spi_bus: SCI xfer8 / write_read / set_clock forward" {
    prep();
    try bringUpSciSpi();

    var bus: p.Ra8IoSpiBus = .{};
    try std.testing.expectEqual(err.ok, ra8_io.spi_bus_sci_spi_mod.ra8_io_spi_bus_bind_sci_spi(&bus, test_sci_ch));

    const reg = soc.sci.ra8_sci(test_sci_ch).?;
    var rx: u8 = 0;
    try std.testing.expectEqual(err.ok, ra8_io.spi_bus_mod.ra8_io_spi_bus_xfer8(&bus, test_tx_byte, &rx));
    try std.testing.expectEqual(@as(u32, test_tx_byte), reg.*.TDR & 0xFF);
    try std.testing.expectEqual(test_rx_byte, rx);

    reg.*.CSR = (@as(u32, 1) << @intCast(soc.sci.ra8_sci_csr_bit_tdre)) |
        (@as(u32, 1) << @intCast(soc.sci.ra8_sci_csr_bit_rdrf));
    reg.*.RDR = test_rx_byte;
    const tx_buf = [test_multi_len]u8{ 0x44, 0x55, 0x66 };
    var rx_buf: [test_multi_len]u8 = @splat(0);
    try std.testing.expectEqual(
        err.ok,
        ra8_io.spi_bus_mod.ra8_io_spi_bus_write_read(&bus, &tx_buf, &rx_buf, @intCast(test_multi_len), p.ra8_spi_width_8),
    );
    try std.testing.expectEqual(@as(u32, 0x66), reg.*.TDR & 0xFF);
    try std.testing.expectEqual(test_rx_byte, rx_buf[0]);

    reg.*.CCR2 = 0;
    try std.testing.expectEqual(
        err.ok,
        ra8_io.spi_bus_mod.ra8_io_spi_bus_set_clock(&bus, test_baud_hz, test_pclk_hz),
    );
    try std.testing.expect(reg.*.CCR2 != 0);

    try std.testing.expectEqual(err.ok, hal.direct.ra8_sci_spi_deinit(test_sci_ch));
}

test "ra8_io_spi_bus: SCI backend rejects non-8-bit widths" {
    prep();
    try bringUpSciSpi();

    var bus: p.Ra8IoSpiBus = .{};
    try std.testing.expectEqual(err.ok, ra8_io.spi_bus_sci_spi_mod.ra8_io_spi_bus_bind_sci_spi(&bus, test_sci_ch));

    var buf: [test_multi_len]u8 = @splat(0);
    try std.testing.expectEqual(
        err.not_supported,
        ra8_io.spi_bus_mod.ra8_io_spi_bus_write_read(&bus, &buf, &buf, 1, p.ra8_spi_width_16),
    );
    try std.testing.expectEqual(
        err.not_supported,
        ra8_io.spi_bus_mod.ra8_io_spi_bus_write_read(&bus, &buf, &buf, 1, p.ra8_spi_width_32),
    );
    try std.testing.expectEqual(
        err.ok,
        ra8_io.spi_bus_mod.ra8_io_spi_bus_write_read(&bus, &buf, &buf, 1, p.ra8_spi_width_8),
    );
}

test "ra8_io_spi_bus_as_ops: seam trampoline forwards + guards" {
    prep();
    try bringUpSpiB();

    var bus: p.Ra8IoSpiBus = .{};
    try std.testing.expectEqual(err.ok, ra8_io.abi.ra8_io_spi_bus_bind_spi_b(&bus, test_spi_b_ch));

    var ops: p.Ra8SpiBusOps = .{};
    try std.testing.expectEqual(err.null_ptr, ra8_io.abi.ra8_io_spi_bus_as_ops(&bus, null));
    try std.testing.expectEqual(err.ok, ra8_io.abi.ra8_io_spi_bus_as_ops(&bus, &ops));
    try std.testing.expect(ops.xfer8 != null);
    try std.testing.expectEqual(@as(?*anyopaque, @ptrCast(&bus)), ops.ctx);

    var rx: u8 = 0;
    try std.testing.expectEqual(err.ok, ops.xfer8.?(ops.ctx, test_tx_byte, &rx));
    try std.testing.expectEqual(test_tx_byte, rx);

    try std.testing.expectEqual(err.null_ptr, ops.xfer8.?(null, test_tx_byte, &rx));

    try std.testing.expectEqual(err.ok, hal.abi.ra8_spi_deinit(test_spi_b_ch));
}
