//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Shared pure-Zig ABI types and constants for `ra8_io` blockdev, stream,
//! I2C, and SPI front-ends and backends (zero `export fn`, zero `extern fn`,
//! zero external module imports).

pub const stream = struct {
    pub const WriteFn = *const fn (
        ctx: ?*anyopaque,
        buf: ?[*]const u8,
        len: u32,
        out_written: ?*u32,
    ) callconv(.c) u16;

    pub const FlushFn = *const fn (ctx: ?*anyopaque) callconv(.c) u16;

    pub const Iface = extern struct {
        write: ?WriteFn = null,
        flush: ?FlushFn = null,
    };

    pub const Stream = extern struct {
        iface: ?*const Iface = null,
        ctx: ?*anyopaque = null,
    };

    comptime {
        if (@sizeOf(Iface) != 2 * @sizeOf(usize)) @compileError("stream Iface is two pointers");
        if (@sizeOf(Stream) != 2 * @sizeOf(usize)) @compileError("stream Stream is two pointers");
    }
};

pub const blockdev = struct {
    pub const ok: u16 = 0;
    pub const err_null_ptr: u16 = 0x504;
    pub const block_bytes: u16 = 512;
    pub const erase_value_zero: u8 = 0x00;
    pub const erase_value_ones: u8 = 0xFF;
    pub const erase_unit_blocks: u32 = 1;

    pub const Caps = extern struct {
        block_count: u32 = 0,
        erase_unit_blocks: u32 = 0,
        program_size_bytes: u32 = 0,
        logical_block_bytes: u16 = 0,
        erase_value: u8 = 0,
        must_erase_before_write: bool = false,
        read_only: bool = false,
    };

    pub const Iface = extern struct {
        read: ?*const fn (?*anyopaque, u32, u32, ?[*]u8) callconv(.c) u16 = null,
        write: ?*const fn (?*anyopaque, u32, u32, ?[*]const u8) callconv(.c) u16 = null,
        erase: ?*const fn (?*anyopaque, u32, u32) callconv(.c) u16 = null,
        get_caps: ?*const fn (?*const anyopaque, ?*Caps) callconv(.c) u16 = null,
        sync: ?*const fn (?*anyopaque) callconv(.c) u16 = null,
    };

    pub const Device = extern struct {
        iface: ?*const Iface = null,
        ctx: ?*anyopaque = null,
    };

    comptime {
        if (@sizeOf(Caps) != 20) @compileError("ra8_io_blockdev_caps_t is 20 bytes");
        if (@offsetOf(Caps, "logical_block_bytes") != 12) @compileError("caps layout drifted");
        if (@offsetOf(Caps, "read_only") != 16) @compileError("caps layout drifted");
        if (@sizeOf(Iface) != 5 * @sizeOf(usize)) @compileError("iface is five pointers");
        if (@sizeOf(Device) != 2 * @sizeOf(usize)) @compileError("blockdev is two pointers");
    }
};

pub const i2c = struct {
    pub const ok: u16 = 0;
    pub const err_invalid_arg: u16 = 0x103;
    pub const err_null_ptr: u16 = 0x504;

    pub const Iface = extern struct {
        write: ?*const fn (ctx: ?*anyopaque, addr: u8, data: ?[*]const u8, len: u32, send_stop: bool) callconv(.c) u16,
        read: ?*const fn (ctx: ?*anyopaque, addr: u8, data: ?[*]u8, len: u32) callconv(.c) u16,
        transfer: ?*const fn (ctx: ?*anyopaque, addr: u8, wr: ?[*]const u8, wr_len: u32, rd: ?[*]u8, rd_len: u32) callconv(.c) u16,
    };

    pub const Bus = extern struct {
        iface: ?*const Iface = null,
        ctx: ?*anyopaque = null,
    };

    pub const BusOps = extern struct {
        write: ?*const fn (?*anyopaque, u8, ?[*]const u8, u32, bool) callconv(.c) u16 = null,
        read: ?*const fn (?*anyopaque, u8, ?[*]u8, u32) callconv(.c) u16 = null,
        transfer: ?*const fn (?*anyopaque, u8, ?[*]const u8, u32, ?[*]u8, u32) callconv(.c) u16 = null,
        ctx: ?*anyopaque = null,
    };

    comptime {
        if (@sizeOf(Iface) != 3 * @sizeOf(usize)) @compileError("Iface must be three pointers");
        if (@sizeOf(Bus) != 2 * @sizeOf(usize)) @compileError("Bus must be two pointers");
        if (@sizeOf(BusOps) != 4 * @sizeOf(usize)) @compileError("BusOps must be four pointers");
    }

    pub fn channelOf(ctx: ?*anyopaque) u8 {
        return @truncate(@intFromPtr(ctx));
    }

    pub fn channelCtx(channel: u8) ?*anyopaque {
        return if (channel == 0) null else @ptrFromInt(@as(usize, channel));
    }
};

pub const spi = struct {
    pub const ok: u16 = 0;
    pub const err_invalid_arg: u16 = 0x103;
    pub const err_null_ptr: u16 = 0x504;

    pub const Iface = extern struct {
        xfer8: ?*const fn (ctx: ?*anyopaque, tx: u8, rx: ?*u8) callconv(.c) u16,
        write_read: ?*const fn (ctx: ?*anyopaque, tx: ?*const anyopaque, rx: ?*anyopaque, len: u32, width: u8) callconv(.c) u16,
        set_clock: ?*const fn (ctx: ?*anyopaque, baud_hz: u32, pclk_hz: u32) callconv(.c) u16,
    };

    pub const Bus = extern struct {
        iface: ?*const Iface = null,
        ctx: ?*anyopaque = null,
    };

    pub const BusOps = extern struct {
        xfer8: ?*const fn (?*anyopaque, u8, ?*u8) callconv(.c) u16 = null,
        ctx: ?*anyopaque = null,
    };

    comptime {
        if (@sizeOf(Iface) != 3 * @sizeOf(usize)) @compileError("Iface must be three pointers");
        if (@sizeOf(Bus) != 2 * @sizeOf(usize)) @compileError("Bus must be two pointers");
        if (@sizeOf(BusOps) != 2 * @sizeOf(usize)) @compileError("BusOps must be two pointers");
    }

    pub fn channelOf(ctx: ?*anyopaque) u8 {
        return @truncate(@intFromPtr(ctx));
    }

    pub fn channelCtx(channel: u8) ?*anyopaque {
        return if (channel == 0) null else @ptrFromInt(@as(usize, channel));
    }
};
