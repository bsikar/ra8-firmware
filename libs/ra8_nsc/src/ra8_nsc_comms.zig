//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! NSC veneers for communications drivers (`sci`, `iic`, `spi`, `usb`).

const std = @import("std");
const abi = @import("internal/abi.zig");
const cmse = @import("internal/cmse.zig");

const s_tag: [*:0]const u8 = "NSCCOM";
const k_ra8_i3c_mode_i2c: u8 = 1;
const k_ra8_spi_width_8: u8 = 7;
const k_ra8_spi_width_16: u8 = 15;
const k_ra8_spi_width_32: u8 = 31;
const k_ra8_nsc_spi_byte_msk: u32 = 0xff;
const k_ra8_nsc_spi_bw_shift: u5 = 8;

extern fn ra8_sci_init(channel: u8, cfg: *const abi.SciCfg) callconv(.c) abi.Err;
extern fn ra8_sci_putc_polling(channel: u8, byte: u8) callconv(.c) abi.Err;
extern fn ra8_sci_getc_polling(channel: u8, out_byte: *u8) callconv(.c) abi.Err;
extern fn ra8_i3c_init(channel: u8, cfg: *const abi.I3cCfg) callconv(.c) abi.Err;
extern fn ra8_i3c_write(channel: u8, target_7b: u8, data: [*]const u8, len: u32, repeated_start: bool) callconv(.c) abi.Err;
extern fn ra8_i3c_read(channel: u8, target_7b: u8, out_buf: [*]u8, len: u32, repeated_start: bool) callconv(.c) abi.Err;
extern fn ra8_spi_init(channel: u8, cfg: *const abi.SpiCfg) callconv(.c) abi.Err;
extern fn ra8_spi_xfer8(channel: u8, tx: u8, rx: ?*u8) callconv(.c) abi.Err;
extern fn ra8_spi_write(channel: u8, tx: ?*const anyopaque, len: u32, bit_width: u8) callconv(.c) abi.Err;
extern fn ra8_spi_read(channel: u8, rx: ?*anyopaque, len: u32, bit_width: u8) callconv(.c) abi.Err;
extern fn ra8_spi_write_read(channel: u8, tx: ?*const anyopaque, rx: ?*anyopaque, len: u32, bit_width: u8) callconv(.c) abi.Err;
extern fn ra8_usb_device_init(speed: u8) callconv(.c) abi.Err;
extern fn ra8_usb_device_attach(speed: u8, attached: bool) callconv(.c) abi.Err;

fn sciInit(channel: u8, cfg: ?*const abi.SciCfg) callconv(.c) abi.Err {
    if (abi.checkNullPtr(cfg, s_tag, "sci_init: cfg")) |err| return err;
    if (!cmse.nsRangeR(cfg, @sizeOf(abi.SciCfg))) return abi.k_ra8_err_invalid_arg;
    return ra8_sci_init(channel, cfg.?);
}

fn sciPutc(channel: u8, byte: u8) callconv(.c) abi.Err {
    return ra8_sci_putc_polling(channel, byte);
}

fn sciGetc(channel: u8, out_byte: ?*u8) callconv(.c) abi.Err {
    if (abi.checkNullPtr(out_byte, s_tag, "sci_getc: out_byte")) |err| return err;
    if (!cmse.nsRangeRW(out_byte, @sizeOf(u8))) return abi.k_ra8_err_invalid_arg;
    return ra8_sci_getc_polling(channel, out_byte.?);
}

fn iicInit(channel: u8, cfg: ?*const abi.I3cCfg) callconv(.c) abi.Err {
    if (abi.checkNullPtr(cfg, s_tag, "iic_init: cfg")) |err| return err;
    if (!cmse.nsRangeR(cfg, @sizeOf(abi.I3cCfg))) return abi.k_ra8_err_invalid_arg;
    var local = cfg.?.*;
    local.mode = k_ra8_i3c_mode_i2c;
    return ra8_i3c_init(channel, &local);
}

fn iicWrite(channel: u8, target_7b: u8, data: ?[*]const u8, len: u32) callconv(.c) abi.Err {
    if (abi.checkNullPtr(data, s_tag, "iic_write: data")) |err| return err;
    if (!cmse.nsRangeR(data, len)) return abi.k_ra8_err_invalid_arg;
    return ra8_i3c_write(channel, target_7b, data.?, len, false);
}

fn iicRead(channel: u8, target_7b: u8, out_buf: ?[*]u8, len: u32) callconv(.c) abi.Err {
    if (abi.checkNullPtr(out_buf, s_tag, "iic_read: out_buf")) |err| return err;
    if (!cmse.nsRangeRW(out_buf, len)) return abi.k_ra8_err_invalid_arg;
    return ra8_i3c_read(channel, target_7b, out_buf.?, len, false);
}

fn spiInit(channel: u8, cfg: ?*const abi.SpiCfg) callconv(.c) abi.Err {
    if (abi.checkNullPtr(cfg, s_tag, "spi_init: cfg")) |err| return err;
    if (!cmse.nsRangeR(cfg, @sizeOf(abi.SpiCfg))) return abi.k_ra8_err_invalid_arg;
    return ra8_spi_init(channel, cfg.?);
}

fn spiXfer8(channel: u8, tx: u8, rx: ?*u8) callconv(.c) abi.Err {
    if (rx != null) {
        if (!cmse.nsRangeRW(rx, @sizeOf(u8))) return abi.k_ra8_err_invalid_arg;
    }
    return ra8_spi_xfer8(channel, tx, rx);
}

fn spiUnitBytes(bit_width: u8) u8 {
    return switch (bit_width) {
        k_ra8_spi_width_8 => 1,
        k_ra8_spi_width_16 => 2,
        k_ra8_spi_width_32 => 4,
        else => 0,
    };
}

fn spiByteSpan(bytes_per_unit: u8, len: u32) ?u32 {
    const span: u64 = @as(u64, bytes_per_unit) * @as(u64, len);
    if (span > std.math.maxInt(u32)) return null;
    return @truncate(span);
}

fn spiWrite(channel: u8, tx: ?*const anyopaque, len: u32, bit_width: u8) callconv(.c) abi.Err {
    if (len > 0) {
        if (abi.checkNullPtr(tx, s_tag, "spi_write: tx")) |err| return err;
        const bpu = spiUnitBytes(bit_width);
        if (bpu == 0) return abi.k_ra8_err_invalid_arg;
        const span = spiByteSpan(bpu, len) orelse return abi.k_ra8_err_invalid_arg;
        if (!cmse.nsRangeR(tx, span)) return abi.k_ra8_err_invalid_arg;
    }
    return ra8_spi_write(channel, tx, len, bit_width);
}

fn spiRead(channel: u8, rx: ?*anyopaque, len: u32, bit_width: u8) callconv(.c) abi.Err {
    if (len > 0) {
        if (abi.checkNullPtr(rx, s_tag, "spi_read: rx")) |err| return err;
        const bpu = spiUnitBytes(bit_width);
        if (bpu == 0) return abi.k_ra8_err_invalid_arg;
        const span = spiByteSpan(bpu, len) orelse return abi.k_ra8_err_invalid_arg;
        if (!cmse.nsRangeRW(rx, span)) return abi.k_ra8_err_invalid_arg;
    }
    return ra8_spi_read(channel, rx, len, bit_width);
}

fn spiWriteRead(ch_bw: u32, tx: ?*const anyopaque, rx: ?*anyopaque, len: u32) callconv(.c) abi.Err {
    const channel: u8 = @truncate(ch_bw & k_ra8_nsc_spi_byte_msk);
    const bit_width: u8 = @truncate((ch_bw >> k_ra8_nsc_spi_bw_shift) & k_ra8_nsc_spi_byte_msk);
    if (len > 0) {
        if (abi.checkNullPtr(tx, s_tag, "spi_write_read: tx")) |err| return err;
        if (abi.checkNullPtr(rx, s_tag, "spi_write_read: rx")) |err| return err;
        const bpu = spiUnitBytes(bit_width);
        if (bpu == 0) return abi.k_ra8_err_invalid_arg;
        const span = spiByteSpan(bpu, len) orelse return abi.k_ra8_err_invalid_arg;
        if (!cmse.nsRangeR(tx, span)) return abi.k_ra8_err_invalid_arg;
        if (!cmse.nsRangeRW(rx, span)) return abi.k_ra8_err_invalid_arg;
    }
    return ra8_spi_write_read(channel, tx, rx, len, bit_width);
}

fn usbInit(speed: u8) callconv(.c) abi.Err {
    return ra8_usb_device_init(speed);
}

fn usbAttach(speed: u8, attached: bool) callconv(.c) abi.Err {
    return ra8_usb_device_attach(speed, attached);
}

comptime {
    cmse.exportVeneer("ra8_nsc_sci_init", &sciInit, .u16_err);
    cmse.exportVeneer("ra8_nsc_sci_putc", &sciPutc, .u16_err);
    cmse.exportVeneer("ra8_nsc_sci_getc", &sciGetc, .u16_err);
    cmse.exportVeneer("ra8_nsc_iic_init", &iicInit, .u16_err);
    cmse.exportVeneer("ra8_nsc_iic_write", &iicWrite, .u16_err);
    cmse.exportVeneer("ra8_nsc_iic_read", &iicRead, .u16_err);
    cmse.exportVeneer("ra8_nsc_spi_init", &spiInit, .u16_err);
    cmse.exportVeneer("ra8_nsc_spi_xfer8", &spiXfer8, .u16_err);
    cmse.exportVeneer("ra8_nsc_spi_write", &spiWrite, .u16_err);
    cmse.exportVeneer("ra8_nsc_spi_read", &spiRead, .u16_err);
    cmse.exportVeneer("ra8_nsc_spi_write_read", &spiWriteRead, .u16_err);
    cmse.exportVeneer("ra8_nsc_usb_init", &usbInit, .u16_err);
    cmse.exportVeneer("ra8_nsc_usb_attach", &usbAttach, .u16_err);
}
