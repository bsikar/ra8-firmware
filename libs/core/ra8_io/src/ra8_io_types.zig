//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Shared Zig types and constants for `ra8_io` blockdev, stream, I2C, and SPI
//! front-ends and backends.

const io_err = @import("err.zig");
const fw_if = @import("fw_if");

pub const stream = struct {
    pub const WriteFn = fw_if.stream.WriteFn;
    pub const FlushFn = fw_if.stream.FlushFn;
    pub const Iface = fw_if.stream.Iface;
    pub const Stream = fw_if.stream.Stream;
};

pub const blockdev = struct {
    pub const ok: u16 = io_err.ok;
    pub const err_null_ptr: u16 = io_err.null_ptr;
    pub const block_bytes: u16 = fw_if.blockdev.block_bytes;
    pub const erase_value_zero: u8 = fw_if.blockdev.erase_value_zero;
    pub const erase_value_ones: u8 = fw_if.blockdev.erase_value_ones;
    pub const erase_unit_blocks: u32 = 1;

    pub const Caps = fw_if.blockdev.Caps;
    pub const Iface = fw_if.blockdev.Iface;
    pub const Device = fw_if.blockdev.Device;
};

pub const i2c = struct {
    pub const ok: u16 = io_err.ok;
    pub const err_invalid_arg: u16 = io_err.invalid_arg;
    pub const err_null_ptr: u16 = io_err.null_ptr;

    pub const Iface = struct {
        write: ?*const fn (ctx: ?*anyopaque, addr: u8, data: ?[*]const u8, len: u32, send_stop: bool) u16,
        read: ?*const fn (ctx: ?*anyopaque, addr: u8, data: ?[*]u8, len: u32) u16,
        transfer: ?*const fn (ctx: ?*anyopaque, addr: u8, wr: ?[*]const u8, wr_len: u32, rd: ?[*]u8, rd_len: u32) u16,
    };

    pub const Bus = struct {
        iface: ?*const Iface = null,
        ctx: ?*anyopaque = null,
    };

    pub const BusOps = fw_if.i2c_bus_ops.BusOps;

    pub fn channelOf(ctx: ?*anyopaque) u8 {
        return @truncate(@intFromPtr(ctx));
    }

    pub fn channelCtx(channel: u8) ?*anyopaque {
        return if (channel == 0) null else @ptrFromInt(@as(usize, channel));
    }
};

pub const spi = struct {
    pub const ok: u16 = io_err.ok;
    pub const err_invalid_arg: u16 = io_err.invalid_arg;
    pub const err_null_ptr: u16 = io_err.null_ptr;

    pub const Iface = struct {
        xfer8: ?*const fn (ctx: ?*anyopaque, tx: u8, rx: ?*u8) u16,
        write_read: ?*const fn (ctx: ?*anyopaque, tx: ?*const anyopaque, rx: ?*anyopaque, len: u32, width: u8) u16,
        set_clock: ?*const fn (ctx: ?*anyopaque, baud_hz: u32, pclk_hz: u32) u16,
    };

    pub const Bus = struct {
        iface: ?*const Iface = null,
        ctx: ?*anyopaque = null,
    };

    pub const BusOps = fw_if.spi_bus_ops.BusOps;

    pub fn channelOf(ctx: ?*anyopaque) u8 {
        return @truncate(@intFromPtr(ctx));
    }

    pub fn channelCtx(channel: u8) ?*anyopaque {
        return if (channel == 0) null else @ptrFromInt(@as(usize, channel));
    }
};
