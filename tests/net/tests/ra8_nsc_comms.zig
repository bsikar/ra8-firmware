//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for libs/security/ra8_nsc/src/ra8_nsc_comms.zig.
//! Exercises SCI, I2C, SPI, and USB forwarding and validation through the
//! secure communications veneers using host register fakes.

const std = @import("std");
const fw_core = @import("fw_core");
const ra8_regs = @import("ra8_regs");
const hal = @import("ra8_hal");
const ra8_nsc = @import("ra8_nsc");
const mocks = @import("ra8_test_mocks");
const fw_err = fw_core.err;

const I3cCfg = extern struct {
    mode: u8 = 0,
    bus_hz: u32 = 0,
    pclka_hz: u32 = 0,
};

inline fn spiChBw(channel: u8, bit_width: u8) u32 {
    return (@as(u32, channel) & 0xFF) | (@as(u32, bit_width) << 8);
}

const t_iic_addr_7b: u8 = 0x50;
const t_baud_hz: u32 = 1000000;
const t_pclka_hz: u32 = 60000000;

const sci_cfg: hal.sci.Cfg = .{
    .baud = 115200,
    .data_bits = @as(u8, 8),
    .parity = @as(u8, 0),
    .stop_bits = @as(u8, 0),
    .pclk_hz = 60000000,
};

const iic_cfg: I3cCfg = .{
    .mode = @as(u8, 1),
    .bus_hz = 100000,
    .pclka_hz = 60000000,
};

fn prep() void {
    mocks.ra8_fake_mmap_reset();
    _ = hal.mstp.init();
}

test "ra8_nsc_sci_init forwards to ra8_sci_init" {
    prep();
    try std.testing.expectEqual(fw_err.ok, ra8_nsc.ra8_nsc_sci_init(0, @ptrCast(&sci_cfg)));
}

test "ra8_nsc_sci_init: NULL cfg rejected" {
    prep();
    try std.testing.expectEqual(fw_err.null_ptr, ra8_nsc.ra8_nsc_sci_init(0, null));
}

test "ra8_nsc_sci_{putc,getc} round trip" {
    prep();
    try std.testing.expectEqual(fw_err.ok, ra8_nsc.ra8_nsc_sci_init(0, @ptrCast(&sci_cfg)));
    const reg: *volatile ra8_regs.sci.RSciRegs = @ptrCast(ra8_regs.sci.ra8_sci(0));
    reg.CSR = (@as(u32, 1) << @intCast(ra8_regs.sci.ra8_sci_csr_bit_tdre)) |
        (@as(u32, 1) << @intCast(ra8_regs.sci.ra8_sci_csr_bit_rdrf));
    try std.testing.expectEqual(fw_err.ok, ra8_nsc.ra8_nsc_sci_putc(0, 0xA5));
    var b: u8 = 0;
    try std.testing.expectEqual(fw_err.ok, ra8_nsc.ra8_nsc_sci_getc(0, &b));
    try std.testing.expectEqual(fw_err.null_ptr, ra8_nsc.ra8_nsc_sci_getc(0, null));
}

test "ra8_nsc_iic_init forwards" {
    prep();
    try std.testing.expectEqual(fw_err.ok, ra8_nsc.ra8_nsc_iic_init(0, @ptrCast(&iic_cfg)));
    try std.testing.expectEqual(fw_err.null_ptr, ra8_nsc.ra8_nsc_iic_init(0, null));
}

test "ra8_nsc_iic_{write,read}: NULL rejected" {
    prep();
    try std.testing.expectEqual(fw_err.ok, ra8_nsc.ra8_nsc_iic_init(0, @ptrCast(&iic_cfg)));
    try std.testing.expectEqual(fw_err.null_ptr, ra8_nsc.ra8_nsc_iic_write(0, 0x50, null, 0));
    var buf: [1]u8 = @splat(0);
    try std.testing.expectEqual(fw_err.null_ptr, ra8_nsc.ra8_nsc_iic_read(0, 0x50, null, 1));
    _ = ra8_nsc.ra8_nsc_iic_write(0, t_iic_addr_7b, &buf, 0);
}

test "ra8_nsc_iic_read: valid buffer forwards to ra8_i3c_read" {
    prep();
    try std.testing.expectEqual(fw_err.ok, ra8_nsc.ra8_nsc_iic_init(0, @ptrCast(&iic_cfg)));
    var buf: [1]u8 = @splat(0);
    try std.testing.expectEqual(fw_err.invalid_arg, ra8_nsc.ra8_nsc_iic_read(0, 0x50, &buf, 0));
}

test "ra8_nsc_spi_init + xfer8" {
    prep();
    var cfg: hal.spi.Cfg = std.mem.zeroInit(hal.spi.Cfg, .{});
    cfg.mode = @as(u8, 0);
    cfg.baud_hz = t_baud_hz;
    cfg.pclka_hz = t_pclka_hz;
    try std.testing.expectEqual(fw_err.ok, ra8_nsc.ra8_nsc_spi_init(0, @ptrCast(&cfg)));
    try std.testing.expectEqual(fw_err.null_ptr, ra8_nsc.ra8_nsc_spi_init(0, null));

    const sreg: *volatile ra8_regs.spi.RSpiRegs = @ptrCast(ra8_regs.spi.ra8_spi(0));
    sreg.SPSR = ra8_regs.spi.ra8_spsr_mask_sptef | ra8_regs.spi.ra8_spsr_mask_sprf;
    var rx: u8 = 0;
    try std.testing.expectEqual(fw_err.ok, ra8_nsc.ra8_nsc_spi_xfer8(0, 0xCA, &rx));
    sreg.SPSR = ra8_regs.spi.ra8_spsr_mask_sptef | ra8_regs.spi.ra8_spsr_mask_sprf;
    try std.testing.expectEqual(fw_err.ok, ra8_nsc.ra8_nsc_spi_xfer8(0, 0xCA, null));
}

test "ra8_nsc_spi bulk transfers" {
    prep();
    var cfg: hal.spi.Cfg = std.mem.zeroInit(hal.spi.Cfg, .{});
    cfg.mode = @as(u8, 0);
    cfg.baud_hz = t_baud_hz;
    cfg.pclka_hz = t_pclka_hz;
    _ = ra8_nsc.ra8_nsc_spi_init(0, @ptrCast(&cfg));

    const tx: [4]u8 = .{ 1, 2, 3, 4 };
    var rx: [4]u8 = @splat(0);

    const sreg: *volatile ra8_regs.spi.RSpiRegs = @ptrCast(ra8_regs.spi.ra8_spi(0));
    sreg.SPSR = ra8_regs.spi.ra8_spsr_mask_sptef | ra8_regs.spi.ra8_spsr_mask_sprf;

    try std.testing.expectEqual(fw_err.ok, ra8_nsc.ra8_nsc_spi_write(0, &tx, 4, @as(u8, 7)));
    sreg.SPSR = ra8_regs.spi.ra8_spsr_mask_sptef | ra8_regs.spi.ra8_spsr_mask_sprf;
    try std.testing.expectEqual(fw_err.null_ptr, ra8_nsc.ra8_nsc_spi_write(0, null, 4, @as(u8, 7)));

    sreg.SPSR = ra8_regs.spi.ra8_spsr_mask_sptef | ra8_regs.spi.ra8_spsr_mask_sprf;
    try std.testing.expectEqual(fw_err.ok, ra8_nsc.ra8_nsc_spi_read(0, &rx, 4, @as(u8, 7)));
    sreg.SPSR = ra8_regs.spi.ra8_spsr_mask_sptef | ra8_regs.spi.ra8_spsr_mask_sprf;
    try std.testing.expectEqual(fw_err.null_ptr, ra8_nsc.ra8_nsc_spi_read(0, null, 4, @as(u8, 7)));

    sreg.SPSR = ra8_regs.spi.ra8_spsr_mask_sptef | ra8_regs.spi.ra8_spsr_mask_sprf;
    try std.testing.expectEqual(
        fw_err.ok,
        ra8_nsc.ra8_nsc_spi_write_read(spiChBw(0, @as(u8, 7)), &tx, &rx, 4),
    );
    sreg.SPSR = ra8_regs.spi.ra8_spsr_mask_sptef | ra8_regs.spi.ra8_spsr_mask_sprf;
    try std.testing.expectEqual(
        fw_err.null_ptr,
        ra8_nsc.ra8_nsc_spi_write_read(spiChBw(0, @as(u8, 7)), null, &rx, 4),
    );
    sreg.SPSR = ra8_regs.spi.ra8_spsr_mask_sptef | ra8_regs.spi.ra8_spsr_mask_sprf;
    try std.testing.expectEqual(
        fw_err.null_ptr,
        ra8_nsc.ra8_nsc_spi_write_read(spiChBw(0, @as(u8, 7)), &tx, null, 4),
    );
}

test "ra8_nsc_spi 16/32-bit widths forward" {
    prep();
    var cfg: hal.spi.Cfg = std.mem.zeroInit(hal.spi.Cfg, .{});
    cfg.mode = @as(u8, 0);
    cfg.baud_hz = t_baud_hz;
    cfg.pclka_hz = t_pclka_hz;
    _ = ra8_nsc.ra8_nsc_spi_init(0, @ptrCast(&cfg));

    const tx: [4]u8 = .{ 1, 2, 3, 4 };
    var rx: [4]u8 = @splat(0);

    const sreg: *volatile ra8_regs.spi.RSpiRegs = @ptrCast(ra8_regs.spi.ra8_spi(0));
    sreg.SPSR = ra8_regs.spi.ra8_spsr_mask_sptef | ra8_regs.spi.ra8_spsr_mask_sprf;
    try std.testing.expectEqual(fw_err.ok, ra8_nsc.ra8_nsc_spi_write(0, &tx, 2, @as(u8, 15)));
    sreg.SPSR = ra8_regs.spi.ra8_spsr_mask_sptef | ra8_regs.spi.ra8_spsr_mask_sprf;
    try std.testing.expectEqual(fw_err.ok, ra8_nsc.ra8_nsc_spi_read(0, &rx, 1, @as(u8, 31)));
}

test "ra8_nsc_spi unsupported width rejected" {
    prep();
    var cfg: hal.spi.Cfg = std.mem.zeroInit(hal.spi.Cfg, .{});
    cfg.mode = @as(u8, 0);
    cfg.baud_hz = t_baud_hz;
    cfg.pclka_hz = t_pclka_hz;
    _ = ra8_nsc.ra8_nsc_spi_init(0, @ptrCast(&cfg));

    const tx: [4]u8 = .{ 1, 2, 3, 4 };
    var rx: [4]u8 = @splat(0);
    const bad_width: u8 = 0;
    try std.testing.expectEqual(fw_err.invalid_arg, ra8_nsc.ra8_nsc_spi_write(0, &tx, 4, bad_width));
    try std.testing.expectEqual(fw_err.invalid_arg, ra8_nsc.ra8_nsc_spi_read(0, &rx, 4, bad_width));
    try std.testing.expectEqual(
        fw_err.invalid_arg,
        ra8_nsc.ra8_nsc_spi_write_read(spiChBw(0, bad_width), &tx, &rx, 4),
    );
}

test "ra8_nsc_spi rejects a frame count whose byte span overflows uint32" {
    prep();
    var cfg: hal.spi.Cfg = std.mem.zeroInit(hal.spi.Cfg, .{});
    cfg.mode = @as(u8, 0);
    cfg.baud_hz = t_baud_hz;
    cfg.pclka_hz = t_pclka_hz;
    _ = ra8_nsc.ra8_nsc_spi_init(0, @ptrCast(&cfg));

    const tx: [4]u8 = .{ 1, 2, 3, 4 };
    var rx: [4]u8 = @splat(0);
    const ovf_len: u32 = 0x40000000;
    try std.testing.expectEqual(fw_err.invalid_arg, ra8_nsc.ra8_nsc_spi_write(0, &tx, ovf_len, @as(u8, 31)));
    try std.testing.expectEqual(fw_err.invalid_arg, ra8_nsc.ra8_nsc_spi_read(0, &rx, ovf_len, @as(u8, 31)));
    try std.testing.expectEqual(
        fw_err.invalid_arg,
        ra8_nsc.ra8_nsc_spi_write_read(spiChBw(0, @as(u8, 31)), &tx, &rx, ovf_len),
    );
}

test "ra8_nsc_usb_{init,attach} forwards" {
    prep();
    try std.testing.expectEqual(fw_err.ok, ra8_nsc.ra8_nsc_usb_init(@as(u8, 0)));
    try std.testing.expectEqual(fw_err.ok, ra8_nsc.ra8_nsc_usb_attach(@as(u8, 0), true));
    try std.testing.expectEqual(fw_err.ok, ra8_nsc.ra8_nsc_usb_attach(@as(u8, 0), false));
}
