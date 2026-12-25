//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! NSC veneers for communications drivers (`sci`, `iic`, `spi`, `usb`).

const std = @import("std");
const abi = @import("internal/types.zig");
const cmse = @import("internal/cmse.zig");

const s_tag: [*:0]const u8 = "NSCCOM";

inline fn nullErr(msg: [*:0]const u8) abi.Err {
    abi.ra8_log_emit_error(s_tag, msg);
    return abi.k_ra8_err_null_ptr;
}
const k_ra8_i3c_mode_i2c: u8 = 1;
const k_ra8_spi_width_8: u8 = 7;
const k_ra8_spi_width_16: u8 = 15;
const k_ra8_spi_width_32: u8 = 31;
const k_ra8_nsc_spi_byte_msk: u32 = 0xff;
const k_ra8_nsc_spi_bw_shift: u5 = 8;

const hal_abi = @import("ra8_hal").abi;
fn ra8_sci_init(channel: u8, cfg: *const abi.SciCfg) abi.Err {
    return hal_abi.ra8_sci_init(channel, @ptrCast(cfg));
}
const ra8_sci_putc_polling = hal_abi.ra8_sci_putc_polling;
fn ra8_sci_getc_polling(channel: u8, out_byte: *u8) abi.Err {
    return hal_abi.ra8_sci_getc_polling(channel, out_byte);
}
fn ra8_i3c_init(channel: u8, cfg: *const abi.I3cCfg) abi.Err {
    return hal_abi.ra8_i3c_init(channel, cfg);
}
const ra8_i3c_write = hal_abi.ra8_i3c_write;
const ra8_i3c_read = hal_abi.ra8_i3c_read;
fn ra8_spi_init(channel: u8, cfg: *const abi.SpiCfg) abi.Err {
    return hal_abi.ra8_spi_init(channel, @ptrCast(cfg));
}
const ra8_spi_xfer8 = hal_abi.ra8_spi_xfer8;
const ra8_spi_write = hal_abi.ra8_spi_write;
const ra8_spi_read = hal_abi.ra8_spi_read;
const ra8_spi_write_read = hal_abi.ra8_spi_write_read;
const ra8_usb_device_init = hal_abi.ra8_usb_device_init;
const ra8_usb_device_attach = hal_abi.ra8_usb_device_attach;

fn sciInit(channel: u8, cfg: ?*const abi.SciCfg) callconv(.c) abi.Err {
    const cfg_ptr = cfg orelse return nullErr("sci_init: cfg");
    if (!cmse.nsRangeR(cfg_ptr, @sizeOf(abi.SciCfg))) return abi.k_ra8_err_invalid_arg;
    const local_cfg = cfg_ptr.*;
    return ra8_sci_init(channel, &local_cfg);
}

fn sciPutc(channel: u8, byte: u8) callconv(.c) abi.Err {
    return ra8_sci_putc_polling(channel, byte);
}

fn sciGetc(channel: u8, out_byte: ?*u8) callconv(.c) abi.Err {
    const out_ptr = out_byte orelse return nullErr("sci_getc: out_byte");
    if (!cmse.nsRangeRW(out_ptr, @sizeOf(u8))) return abi.k_ra8_err_invalid_arg;
    var local_byte: u8 = 0;
    const err = ra8_sci_getc_polling(channel, &local_byte);
    if (err != abi.k_ra8_ok) return err;
    out_ptr.* = local_byte;
    return abi.k_ra8_ok;
}

fn iicInit(channel: u8, cfg: ?*const abi.I3cCfg) callconv(.c) abi.Err {
    const cfg_ptr = cfg orelse return nullErr("iic_init: cfg");
    if (!cmse.nsRangeR(cfg_ptr, @sizeOf(abi.I3cCfg))) return abi.k_ra8_err_invalid_arg;
    var local = cfg_ptr.*;
    local.mode = k_ra8_i3c_mode_i2c;
    return ra8_i3c_init(channel, &local);
}

fn iicWrite(channel: u8, target_7b: u8, data: ?[*]const u8, len: u32) callconv(.c) abi.Err {
    const data_ptr = data orelse return nullErr("iic_write: data");
    if (!cmse.nsRangeR(data_ptr, len)) return abi.k_ra8_err_invalid_arg;
    return ra8_i3c_write(channel, target_7b, data_ptr, len, false);
}

fn iicRead(channel: u8, target_7b: u8, out_buf: ?[*]u8, len: u32) callconv(.c) abi.Err {
    const buf_ptr = out_buf orelse return nullErr("iic_read: out_buf");
    if (!cmse.nsRangeRW(buf_ptr, len)) return abi.k_ra8_err_invalid_arg;
    return ra8_i3c_read(channel, target_7b, buf_ptr, len, false);
}

fn spiInit(channel: u8, cfg: ?*const abi.SpiCfg) callconv(.c) abi.Err {
    const cfg_ptr = cfg orelse return nullErr("spi_init: cfg");
    if (!cmse.nsRangeR(cfg_ptr, @sizeOf(abi.SpiCfg))) return abi.k_ra8_err_invalid_arg;
    const local_cfg = cfg_ptr.*;
    return ra8_spi_init(channel, &local_cfg);
}

fn spiXfer8(channel: u8, tx: u8, rx: ?*u8) callconv(.c) abi.Err {
    if (rx) |rx_ptr| {
        if (!cmse.nsRangeRW(rx_ptr, @sizeOf(u8))) return abi.k_ra8_err_invalid_arg;
        var local_rx: u8 = 0;
        const err = ra8_spi_xfer8(channel, tx, &local_rx);
        if (err != abi.k_ra8_ok) return err;
        rx_ptr.* = local_rx;
        return abi.k_ra8_ok;
    }
    return ra8_spi_xfer8(channel, tx, null);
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
