//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig DI hook tables for `ra8_io`: replaces every link-time `extern fn`
//! across logging, filesystem, HAL buses, storage drivers, network drivers,
//! and VFS compression with injectable Zig function pointers.

pub const err_not_supported: u16 = 0x107;
pub const err_ok: u16 = 0;

pub const ByteSink = *const fn (ctx: ?*anyopaque, byte: u8) callconv(.c) void;

pub const LogHooks = struct {
    emit_error: *const fn ([*:0]const u8, [*:0]const u8) void = defaultEmitError,
    emit_error_val: *const fn ([*:0]const u8, [*:0]const u8, u32) void = defaultEmitErrorVal,
    set_byte_sink: *const fn (?ByteSink, ?*anyopaque) void = defaultSetByteSink,

    fn defaultEmitError(_: [*:0]const u8, _: [*:0]const u8) void {}
    fn defaultEmitErrorVal(_: [*:0]const u8, _: [*:0]const u8, _: u32) void {}
    fn defaultSetByteSink(_: ?ByteSink, _: ?*anyopaque) void {}
};

pub const FsHooks = struct {
    probe: *const fn (*const anyopaque, *i32) u16 = defaultProbe,
    mount: *const fn (*const anyopaque, *?*anyopaque) u16 = defaultMount,
    unmount: *const fn (?*anyopaque) u16 = defaultUnmount,
    open: *const fn (?*anyopaque, [*:0]const u8, i32, *?*anyopaque) u16 = defaultOpen,
    close: *const fn (?*anyopaque) u16 = defaultClose,
    read: *const fn (?*anyopaque, *anyopaque, u32, *u32) u16 = defaultRead,
    write: *const fn (?*anyopaque, *const anyopaque, u32) u16 = defaultWrite,
    seek: *const fn (?*anyopaque, u64) u16 = defaultSeek,
    tell: *const fn (?*const anyopaque, *u64) u16 = defaultTell,
    size: *const fn (?*const anyopaque, *u64) u16 = defaultSize,
    stat: *const fn (?*anyopaque, [*:0]const u8, *anyopaque) u16 = defaultStat,
    dir_open: *const fn (?*anyopaque, [*:0]const u8, *anyopaque) u16 = defaultDirOpen,
    dir_next: *const fn (*anyopaque, *anyopaque, *bool) u16 = defaultDirNext,
    dir_close: *const fn (*anyopaque) u16 = defaultDirClose,
    unlink: *const fn (?*anyopaque, [*:0]const u8) u16 = defaultPathOp,
    rename: *const fn (?*anyopaque, [*:0]const u8, [*:0]const u8) u16 = defaultRename,
    mkdir: *const fn (?*anyopaque, [*:0]const u8) u16 = defaultPathOp,
    rmdir: *const fn (?*anyopaque, [*:0]const u8) u16 = defaultPathOp,
    free_space: *const fn (?*anyopaque, *anyopaque) u16 = defaultFreeSpace,

    fn defaultProbe(_: *const anyopaque, _: *i32) u16 {
        return err_not_supported;
    }
    fn defaultMount(_: *const anyopaque, _: *?*anyopaque) u16 {
        return err_not_supported;
    }
    fn defaultUnmount(_: ?*anyopaque) u16 {
        return err_not_supported;
    }
    fn defaultOpen(_: ?*anyopaque, _: [*:0]const u8, _: i32, _: *?*anyopaque) u16 {
        return err_not_supported;
    }
    fn defaultClose(_: ?*anyopaque) u16 {
        return err_not_supported;
    }
    fn defaultRead(_: ?*anyopaque, _: *anyopaque, _: u32, _: *u32) u16 {
        return err_not_supported;
    }
    fn defaultWrite(_: ?*anyopaque, _: *const anyopaque, _: u32) u16 {
        return err_not_supported;
    }
    fn defaultSeek(_: ?*anyopaque, _: u64) u16 {
        return err_not_supported;
    }
    fn defaultTell(_: ?*const anyopaque, _: *u64) u16 {
        return err_not_supported;
    }
    fn defaultSize(_: ?*const anyopaque, _: *u64) u16 {
        return err_not_supported;
    }
    fn defaultStat(_: ?*anyopaque, _: [*:0]const u8, _: *anyopaque) u16 {
        return err_not_supported;
    }
    fn defaultDirOpen(_: ?*anyopaque, _: [*:0]const u8, _: *anyopaque) u16 {
        return err_not_supported;
    }
    fn defaultDirNext(_: *anyopaque, _: *anyopaque, _: *bool) u16 {
        return err_not_supported;
    }
    fn defaultDirClose(_: *anyopaque) u16 {
        return err_not_supported;
    }
    fn defaultPathOp(_: ?*anyopaque, _: [*:0]const u8) u16 {
        return err_not_supported;
    }
    fn defaultRename(_: ?*anyopaque, _: [*:0]const u8, _: [*:0]const u8) u16 {
        return err_not_supported;
    }
    fn defaultFreeSpace(_: ?*anyopaque, _: *anyopaque) u16 {
        return err_not_supported;
    }
};

pub const I2cHooks = struct {
    write: *const fn (u8, u8, ?[*]const u8, u32, bool) u16 = defaultWrite,
    read: *const fn (u8, u8, ?[*]u8, u32) u16 = defaultRead,
    transfer: *const fn (u8, u8, ?[*]const u8, u32, ?[*]u8, u32) u16 = defaultTransfer,

    fn defaultWrite(_: u8, _: u8, _: ?[*]const u8, _: u32, _: bool) u16 {
        return err_not_supported;
    }
    fn defaultRead(_: u8, _: u8, _: ?[*]u8, _: u32) u16 {
        return err_not_supported;
    }
    fn defaultTransfer(_: u8, _: u8, _: ?[*]const u8, _: u32, _: ?[*]u8, _: u32) u16 {
        return err_not_supported;
    }
};

pub const I3cHooks = struct {
    write: *const fn (u8, u8, ?[*]const u8, u32, bool) u16 = defaultWrite,
    read: *const fn (u8, u8, ?[*]u8, u32, bool) u16 = defaultRead,
    transfer: *const fn (u8, u8, ?[*]const u8, u32, ?[*]u8, u32) u16 = defaultTransfer,

    fn defaultWrite(_: u8, _: u8, _: ?[*]const u8, _: u32, _: bool) u16 {
        return err_not_supported;
    }
    fn defaultRead(_: u8, _: u8, _: ?[*]u8, _: u32, _: bool) u16 {
        return err_not_supported;
    }
    fn defaultTransfer(_: u8, _: u8, _: ?[*]const u8, _: u32, _: ?[*]u8, _: u32) u16 {
        return err_not_supported;
    }
};

pub const SpiBHooks = struct {
    xfer8: *const fn (u8, u8, ?*u8) u16 = defaultXfer8,
    write_read: *const fn (u8, ?*const anyopaque, ?*anyopaque, u32, u8) u16 = defaultWriteRead,
    set_clock: *const fn (u8, u32, u32) u16 = defaultSetClock,

    fn defaultXfer8(_: u8, _: u8, _: ?*u8) u16 {
        return err_not_supported;
    }
    fn defaultWriteRead(_: u8, _: ?*const anyopaque, _: ?*anyopaque, _: u32, _: u8) u16 {
        return err_not_supported;
    }
    fn defaultSetClock(_: u8, _: u32, _: u32) u16 {
        return err_not_supported;
    }
};

pub const SciSpiHooks = struct {
    xfer8: *const fn (u8, u8, ?*u8) u16 = defaultXfer8,
    xfer: *const fn (u8, ?[*]const u8, ?[*]u8, u32) u16 = defaultXfer,
    set_clock: *const fn (u8, u32, u32) u16 = defaultSetClock,

    fn defaultXfer8(_: u8, _: u8, _: ?*u8) u16 {
        return err_not_supported;
    }
    fn defaultXfer(_: u8, _: ?[*]const u8, _: ?[*]u8, _: u32) u16 {
        return err_not_supported;
    }
    fn defaultSetClock(_: u8, _: u32, _: u32) u16 {
        return err_not_supported;
    }
};

pub const UartHooks = struct {
    write_polling: *const fn (u8, [*]const u8, u32) u16 = defaultWrite,
    flush: *const fn (u8) u16 = defaultFlush,

    fn defaultWrite(_: u8, _: [*]const u8, _: u32) u16 {
        return err_not_supported;
    }
    fn defaultFlush(_: u8) u16 {
        return err_not_supported;
    }
};

pub const UsbCdcHooks = struct {
    ep_send: *const fn (u8, [*]const u8, u16) u16 = defaultSend,

    fn defaultSend(_: u8, _: [*]const u8, _: u16) u16 {
        return err_not_supported;
    }
};

pub const NetPalHooks = struct {
    send_frame: *const fn (?[*]const u8, u16) u16 = defaultSend,
    recv_frame: *const fn (?[*]u8, ?*u16) u16 = defaultRecv,

    fn defaultSend(_: ?[*]const u8, _: u16) u16 {
        return err_not_supported;
    }
    fn defaultRecv(_: ?[*]u8, _: ?*u16) u16 {
        return err_not_supported;
    }
};

pub const C6LinkHooks = struct {
    eth_send: *const fn (?*anyopaque, ?[*]const u8, u16) u16 = defaultSend,
    poll: *const fn (?*anyopaque, u16, ?*anyopaque) u16 = defaultPoll,

    fn defaultSend(_: ?*anyopaque, _: ?[*]const u8, _: u16) u16 {
        return err_not_supported;
    }
    fn defaultPoll(_: ?*anyopaque, _: u16, _: ?*anyopaque) u16 {
        return err_not_supported;
    }
};

pub const SdSpiHooks = struct {
    read_blocks: *const fn (u32, [*]u8, u32) u16 = defaultRead,
    write_blocks: *const fn (u32, [*]const u8, u32) u16 = defaultWrite,
    erase_blocks: *const fn (u32, u32) u16 = defaultErase,
    get_capacity: *const fn (*u32) u16 = defaultCap,

    fn defaultRead(_: u32, _: [*]u8, _: u32) u16 {
        return err_not_supported;
    }
    fn defaultWrite(_: u32, _: [*]const u8, _: u32) u16 {
        return err_not_supported;
    }
    fn defaultErase(_: u32, _: u32) u16 {
        return err_not_supported;
    }
    fn defaultCap(_: *u32) u16 {
        return err_not_supported;
    }
};

pub const SdhiHooks = struct {
    read_blocks: *const fn (u32, [*]u8, u32) u16 = defaultRead,
    write_blocks: *const fn (u32, [*]const u8, u32) u16 = defaultWrite,
    get_capacity: *const fn (*u32) u16 = defaultCap,

    fn defaultRead(_: u32, _: [*]u8, _: u32) u16 {
        return err_not_supported;
    }
    fn defaultWrite(_: u32, _: [*]const u8, _: u32) u16 {
        return err_not_supported;
    }
    fn defaultCap(_: *u32) u16 {
        return err_not_supported;
    }
};

pub const XspiHooks = struct {
    read: *const fn (u8, u32, ?[*]u8, u32) u16 = defaultRead,
    program: *const fn (u8, u32, ?[*]const u8, u32) u16 = defaultProgram,
    erase_sector: *const fn (u8, u32) u16 = defaultErase,

    fn defaultRead(_: u8, _: u32, _: ?[*]u8, _: u32) u16 {
        return err_not_supported;
    }
    fn defaultProgram(_: u8, _: u32, _: ?[*]const u8, _: u32) u16 {
        return err_not_supported;
    }
    fn defaultErase(_: u8, _: u32) u16 {
        return err_not_supported;
    }
};

pub const UsbMscHooks = struct {
    read10: *const fn (u8, u32, u16, ?[*]u8) u16 = defaultRead10,
    write10: *const fn (u8, u32, u16, ?[*]const u8) u16 = defaultWrite10,
    read_capacity: *const fn (u8, *u32, *u32) u16 = defaultCap,

    fn defaultRead10(_: u8, _: u32, _: u16, _: ?[*]u8) u16 {
        return err_not_supported;
    }
    fn defaultWrite10(_: u8, _: u32, _: u16, _: ?[*]const u8) u16 {
        return err_not_supported;
    }
    fn defaultCap(_: u8, _: *u32, _: *u32) u16 {
        return err_not_supported;
    }
};

pub const MramHooks = struct {
    write_block: *const fn (u32, [*]const u8, u32, u8) u16 = defaultWrite,

    fn defaultWrite(_: u32, _: [*]const u8, _: u32, _: u8) u16 {
        return err_not_supported;
    }
};

pub const SdramHooks = struct {
    init: *const fn () u16 = defaultInit,

    fn defaultInit() u16 {
        return err_not_supported;
    }
};

pub const VfsCompressHooks = struct {
    write: *const fn (?[*:0]const u8, ?[*]const u8, u32, ?*anyopaque, u32, ?[*]u8, u32, ?*u32) u16 = defaultWrite,
    read: *const fn (?[*:0]const u8, ?[*]u8, u32, ?[*]u8, u32, ?*u32) u16 = defaultRead,

    fn defaultWrite(_: ?[*:0]const u8, _: ?[*]const u8, _: u32, _: ?*anyopaque, _: u32, _: ?[*]u8, _: u32, _: ?*u32) u16 {
        return err_not_supported;
    }
    fn defaultRead(_: ?[*:0]const u8, _: ?[*]u8, _: u32, _: ?[*]u8, _: u32, _: ?*u32) u16 {
        return err_not_supported;
    }
};

pub var log: LogHooks = .{};
pub var fs: FsHooks = .{};
pub var i2c: I2cHooks = .{};
pub var i3c: I3cHooks = .{};
pub var spi_b: SpiBHooks = .{};
pub var sci_spi: SciSpiHooks = .{};
pub var uart: UartHooks = .{};
pub var usbcdc: UsbCdcHooks = .{};
pub var net_pal: NetPalHooks = .{};
pub var c6link: C6LinkHooks = .{};
pub var sdspi: SdSpiHooks = .{};
pub var sdhi: SdhiHooks = .{};
pub var xspi: XspiHooks = .{};
pub var usbmsc: UsbMscHooks = .{};
pub var mram: MramHooks = .{};
pub var sdram: SdramHooks = .{};
pub var vfs_compress: VfsCompressHooks = .{};

pub var net_pal_bound: bool = false;
pub var c6link_bound: bool = false;
pub var usbcdc_bound: bool = false;
pub var sdspi_bound: bool = false;

pub fn resetAll() void {
    log = .{};
    fs = .{};
    i2c = .{};
    i3c = .{};
    spi_b = .{};
    sci_spi = .{};
    uart = .{};
    usbcdc = .{};
    net_pal = .{};
    c6link = .{};
    sdspi = .{};
    sdhi = .{};
    xspi = .{};
    usbmsc = .{};
    mram = .{};
    sdram = .{};
    vfs_compress = .{};
    net_pal_bound = false;
    c6link_bound = false;
    usbcdc_bound = false;
    sdspi_bound = false;
}
