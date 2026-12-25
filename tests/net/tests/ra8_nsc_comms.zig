//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for libs/security/ra8_nsc/src/ra8_nsc_comms.c.
//! Exercises SCI, I2C, SPI, and USB forwarding and validation through the
//! secure communications veneers using host register fakes.

const std = @import("std");
const c = @import("net_api");

const k_t_iic_addr_7b: u8 = 0x50;
const k_t_baud_hz: u32 = 1000000;
const k_t_pclka_hz: u32 = 60000000;

const s_sci_cfg: c.ra8_sci_cfg_t = .{
    .baud = 115200,
    .data_bits = c.k_ra8_sci_data_8,
    .parity = c.k_ra8_sci_parity_none,
    .stop_bits = c.k_ra8_sci_stop_1,
    .pclk_hz = 60000000,
};

const s_iic_cfg: c.ra8_i3c_cfg_t = .{
    .mode = c.k_ra8_i3c_mode_i2c,
    .bus_hz = 100000,
    .pclka_hz = 60000000,
};

fn prep() void {
    c.ra8_fake_mmap_reset();
    _ = c.ra8_mstp_init();
}

test "ra8_nsc_sci_init forwards to ra8_sci_init" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_nsc_sci_init(0, &s_sci_cfg));
}

test "ra8_nsc_sci_init: NULL cfg rejected" {
    prep();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_nsc_sci_init(0, null));
}

test "ra8_nsc_sci_{putc,getc} round trip" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_nsc_sci_init(0, &s_sci_cfg));
    const reg: *volatile c.r_sci_regs_t = @ptrCast(c.ra8_sci(0));
    reg.CSR = (@as(u32, 1) << @intCast(c.k_ra8_sci_csr_bit_tdre)) |
        (@as(u32, 1) << @intCast(c.k_ra8_sci_csr_bit_rdrf));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_nsc_sci_putc(0, 0xA5));
    var b: u8 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_nsc_sci_getc(0, &b));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_nsc_sci_getc(0, null));
}

test "ra8_nsc_iic_init forwards" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_nsc_iic_init(0, &s_iic_cfg));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_nsc_iic_init(0, null));
}

test "ra8_nsc_iic_{write,read}: NULL rejected" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_nsc_iic_init(0, &s_iic_cfg));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_nsc_iic_write(0, 0x50, null, 0));
    var buf: [1]u8 = @splat(0);
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_nsc_iic_read(0, 0x50, null, 1));
    _ = c.ra8_nsc_iic_write(0, k_t_iic_addr_7b, &buf, 0);
}

test "ra8_nsc_iic_read: valid buffer forwards to ra8_i3c_read" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_nsc_iic_init(0, &s_iic_cfg));
    var buf: [1]u8 = @splat(0);
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_nsc_iic_read(0, 0x50, &buf, 0));
}

test "ra8_nsc_spi_init + xfer8" {
    prep();
    var cfg = std.mem.zeroes(c.ra8_spi_cfg_t);
    cfg.mode = c.k_ra8_spi_mode_0;
    cfg.baud_hz = k_t_baud_hz;
    cfg.pclka_hz = k_t_pclka_hz;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_nsc_spi_init(0, &cfg));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_nsc_spi_init(0, null));

    const sreg: *volatile c.r_spi_regs_t = @ptrCast(c.ra8_spi(0));
    sreg.SPSR = c.k_ra8_spsr_mask_sptef | c.k_ra8_spsr_mask_sprf;
    var rx: u8 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_nsc_spi_xfer8(0, 0xCA, &rx));
    sreg.SPSR = c.k_ra8_spsr_mask_sptef | c.k_ra8_spsr_mask_sprf;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_nsc_spi_xfer8(0, 0xCA, null));
}

test "ra8_nsc_spi bulk transfers" {
    prep();
    var cfg = std.mem.zeroes(c.ra8_spi_cfg_t);
    cfg.mode = c.k_ra8_spi_mode_0;
    cfg.baud_hz = k_t_baud_hz;
    cfg.pclka_hz = k_t_pclka_hz;
    _ = c.ra8_nsc_spi_init(0, &cfg);

    const tx: [4]u8 = .{ 1, 2, 3, 4 };
    var rx: [4]u8 = @splat(0);

    const sreg: *volatile c.r_spi_regs_t = @ptrCast(c.ra8_spi(0));
    sreg.SPSR = c.k_ra8_spsr_mask_sptef | c.k_ra8_spsr_mask_sprf;

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_nsc_spi_write(0, &tx, 4, c.k_ra8_spi_width_8));
    sreg.SPSR = c.k_ra8_spsr_mask_sptef | c.k_ra8_spsr_mask_sprf;
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_nsc_spi_write(0, null, 4, c.k_ra8_spi_width_8));

    sreg.SPSR = c.k_ra8_spsr_mask_sptef | c.k_ra8_spsr_mask_sprf;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_nsc_spi_read(0, &rx, 4, c.k_ra8_spi_width_8));
    sreg.SPSR = c.k_ra8_spsr_mask_sptef | c.k_ra8_spsr_mask_sprf;
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_nsc_spi_read(0, null, 4, c.k_ra8_spi_width_8));

    sreg.SPSR = c.k_ra8_spsr_mask_sptef | c.k_ra8_spsr_mask_sprf;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_nsc_spi_write_read(c.ra8_nsc_spi_ch_bw(0, c.k_ra8_spi_width_8), &tx, &rx, 4),
    );
    sreg.SPSR = c.k_ra8_spsr_mask_sptef | c.k_ra8_spsr_mask_sprf;
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.ra8_nsc_spi_write_read(c.ra8_nsc_spi_ch_bw(0, c.k_ra8_spi_width_8), null, &rx, 4),
    );
    sreg.SPSR = c.k_ra8_spsr_mask_sptef | c.k_ra8_spsr_mask_sprf;
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.ra8_nsc_spi_write_read(c.ra8_nsc_spi_ch_bw(0, c.k_ra8_spi_width_8), &tx, null, 4),
    );
}

test "ra8_nsc_spi 16/32-bit widths forward" {
    prep();
    var cfg = std.mem.zeroes(c.ra8_spi_cfg_t);
    cfg.mode = c.k_ra8_spi_mode_0;
    cfg.baud_hz = k_t_baud_hz;
    cfg.pclka_hz = k_t_pclka_hz;
    _ = c.ra8_nsc_spi_init(0, &cfg);

    const tx: [4]u8 = .{ 1, 2, 3, 4 };
    var rx: [4]u8 = @splat(0);

    const sreg: *volatile c.r_spi_regs_t = @ptrCast(c.ra8_spi(0));
    sreg.SPSR = c.k_ra8_spsr_mask_sptef | c.k_ra8_spsr_mask_sprf;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_nsc_spi_write(0, &tx, 2, c.k_ra8_spi_width_16));
    sreg.SPSR = c.k_ra8_spsr_mask_sptef | c.k_ra8_spsr_mask_sprf;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_nsc_spi_read(0, &rx, 1, c.k_ra8_spi_width_32));
}

test "ra8_nsc_spi unsupported width rejected" {
    prep();
    var cfg = std.mem.zeroes(c.ra8_spi_cfg_t);
    cfg.mode = c.k_ra8_spi_mode_0;
    cfg.baud_hz = k_t_baud_hz;
    cfg.pclka_hz = k_t_pclka_hz;
    _ = c.ra8_nsc_spi_init(0, &cfg);

    const tx: [4]u8 = .{ 1, 2, 3, 4 };
    var rx: [4]u8 = @splat(0);
    const bad_width: c.ra8_spi_bit_width_t = 0;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_nsc_spi_write(0, &tx, 4, bad_width));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_nsc_spi_read(0, &rx, 4, bad_width));
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_nsc_spi_write_read(c.ra8_nsc_spi_ch_bw(0, bad_width), &tx, &rx, 4),
    );
}

test "ra8_nsc_spi rejects a frame count whose byte span overflows uint32" {
    prep();
    var cfg = std.mem.zeroes(c.ra8_spi_cfg_t);
    cfg.mode = c.k_ra8_spi_mode_0;
    cfg.baud_hz = k_t_baud_hz;
    cfg.pclka_hz = k_t_pclka_hz;
    _ = c.ra8_nsc_spi_init(0, &cfg);

    const tx: [4]u8 = .{ 1, 2, 3, 4 };
    var rx: [4]u8 = @splat(0);
    const ovf_len: u32 = 0x40000000;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_nsc_spi_write(0, &tx, ovf_len, c.k_ra8_spi_width_32));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_nsc_spi_read(0, &rx, ovf_len, c.k_ra8_spi_width_32));
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_nsc_spi_write_read(c.ra8_nsc_spi_ch_bw(0, c.k_ra8_spi_width_32), &tx, &rx, ovf_len),
    );
}

test "ra8_nsc_usb_{init,attach} forwards" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_nsc_usb_init(c.k_ra8_usb_speed_fs));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_nsc_usb_attach(c.k_ra8_usb_speed_fs, true));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_nsc_usb_attach(c.k_ra8_usb_speed_fs, false));
}
