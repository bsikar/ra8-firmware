//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig DI hook tables for `ra8_io`: replaces every link-time `extern fn`
//! across logging, filesystem, HAL buses, storage drivers, network drivers,
//! and VFS compression with injectable Zig function pointers. Defaults bind
//! directly to the real pure-Zig platform modules (`fw_core`, `fw_fs`,
//! `ra8_hal`, `ra8_sdmmc_spi`, `ra8_usb_pal`, `ra8_net_pal`)
//! when built in the workspace (`io_options.has_io_platform == true`).

const io_options = @import("io_options");
const io_err = @import("err.zig");
const has_platform = io_options.has_io_platform;

pub const err_not_supported: u16 = io_err.not_supported;
pub const err_ok: u16 = io_err.ok;

pub const ByteSink = *const fn (ctx: ?*anyopaque, byte: u8) void;

pub const LogHooks = struct {
    emit_error: *const fn ([*:0]const u8, [*:0]const u8) void = defaultEmitError,
    emit_error_val: *const fn ([*:0]const u8, [*:0]const u8, u32) void = defaultEmitErrorVal,
    set_byte_sink: *const fn (?ByteSink, ?*anyopaque) void = defaultSetByteSink,

    fn defaultEmitError(tag: [*:0]const u8, msg: [*:0]const u8) void {
        if (comptime has_platform) @import("fw_core").log.emitError(tag, msg);
    }
    fn defaultEmitErrorVal(tag: [*:0]const u8, msg: [*:0]const u8, val: u32) void {
        if (comptime has_platform) @import("fw_core").log.emitErrorVal(tag, msg, val);
    }
    fn defaultSetByteSink(sink: ?ByteSink, ctx: ?*anyopaque) void {
        if (comptime has_platform) @import("fw_core").log.setByteSink(sink, ctx);
    }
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
    unlink: *const fn (?*anyopaque, [*:0]const u8) u16 = defaultUnlink,
    rename: *const fn (?*anyopaque, [*:0]const u8, [*:0]const u8) u16 = defaultRename,
    mkdir: *const fn (?*anyopaque, [*:0]const u8) u16 = defaultMkdir,
    rmdir: *const fn (?*anyopaque, [*:0]const u8) u16 = defaultRmdir,
    free_space: *const fn (?*anyopaque, *anyopaque) u16 = defaultFreeSpace,

    fn defaultProbe(backend: *const anyopaque, out_type: *i32) u16 {
        if (comptime has_platform) {
            const fw_fs = @import("fw_fs");
            var t: u8 = 0;
            const rc = fw_fs.fat_mount.ra8_fs_probe(@ptrCast(@alignCast(backend)), @ptrCast(&t));
            out_type.* = t;
            return rc;
        }
        return err_not_supported;
    }
    fn defaultMount(backend: *const anyopaque, out_handle: *?*anyopaque) u16 {
        if (comptime has_platform) {
            const fw_fs = @import("fw_fs");
            return fw_fs.abi.ra8_fs_mount(@ptrCast(@alignCast(backend)), @ptrCast(@alignCast(out_handle)));
        }
        return err_not_supported;
    }
    fn defaultUnmount(handle: ?*anyopaque) u16 {
        if (comptime has_platform) return @import("fw_fs").abi.ra8_fs_unmount(handle);
        return err_not_supported;
    }
    fn defaultOpen(handle: ?*anyopaque, path: [*:0]const u8, mode: i32, out_file: *?*anyopaque) u16 {
        if (comptime has_platform) {
            return @import("fw_fs").abi.ra8_fs_open(handle, path, @intCast(mode), @ptrCast(out_file));
        }
        return err_not_supported;
    }
    fn defaultClose(file: ?*anyopaque) u16 {
        if (comptime has_platform) return @import("fw_fs").abi.ra8_fs_close(@ptrCast(@alignCast(file)));
        return err_not_supported;
    }
    fn defaultRead(file: ?*anyopaque, buf: *anyopaque, bytes: u32, out_read: *u32) u16 {
        if (comptime has_platform) return @import("fw_fs").abi.ra8_fs_read(@ptrCast(@alignCast(file)), @ptrCast(buf), bytes, out_read);
        return err_not_supported;
    }
    fn defaultWrite(file: ?*anyopaque, buf: *const anyopaque, bytes: u32) u16 {
        if (comptime has_platform) return @import("fw_fs").abi.ra8_fs_write(@ptrCast(@alignCast(file)), @ptrCast(buf), bytes);
        return err_not_supported;
    }
    fn defaultSeek(file: ?*anyopaque, offset: u64) u16 {
        if (comptime has_platform) return @import("fw_fs").abi.ra8_fs_seek(@ptrCast(@alignCast(file)), offset);
        return err_not_supported;
    }
    fn defaultTell(file: ?*const anyopaque, out_offset: *u64) u16 {
        if (comptime has_platform) return @import("fw_fs").abi.ra8_fs_tell(@ptrCast(@alignCast(file)), out_offset);
        return err_not_supported;
    }
    fn defaultSize(file: ?*const anyopaque, out_bytes: *u64) u16 {
        if (comptime has_platform) return @import("fw_fs").abi.ra8_fs_size(@ptrCast(@alignCast(file)), out_bytes);
        return err_not_supported;
    }
    fn defaultStat(handle: ?*anyopaque, path: [*:0]const u8, out: *anyopaque) u16 {
        if (comptime has_platform) return @import("fw_fs").abi.ra8_fs_stat(handle, path, @ptrCast(@alignCast(out)));
        return err_not_supported;
    }
    fn defaultDirOpen(handle: ?*anyopaque, path: [*:0]const u8, dir: *anyopaque) u16 {
        if (comptime has_platform) return @import("fw_fs").abi.ra8_fs_dir_open(handle, path, @ptrCast(@alignCast(dir)));
        return err_not_supported;
    }
    fn defaultDirNext(dir: *anyopaque, out: *anyopaque, out_entry: *bool) u16 {
        if (comptime has_platform) return @import("fw_fs").abi.ra8_fs_dir_next(@ptrCast(@alignCast(dir)), @ptrCast(@alignCast(out)), out_entry);
        return err_not_supported;
    }
    fn defaultDirClose(dir: *anyopaque) u16 {
        if (comptime has_platform) return @import("fw_fs").abi.ra8_fs_dir_close(@ptrCast(@alignCast(dir)));
        return err_not_supported;
    }
    fn defaultUnlink(handle: ?*anyopaque, path: [*:0]const u8) u16 {
        if (comptime has_platform) return @import("fw_fs").abi.ra8_fs_unlink(handle, path);
        return err_not_supported;
    }
    fn defaultRename(handle: ?*anyopaque, old_path: [*:0]const u8, new_path: [*:0]const u8) u16 {
        if (comptime has_platform) return @import("fw_fs").abi.ra8_fs_rename(handle, old_path, new_path);
        return err_not_supported;
    }
    fn defaultMkdir(handle: ?*anyopaque, path: [*:0]const u8) u16 {
        if (comptime has_platform) return @import("fw_fs").abi.ra8_fs_mkdir(handle, path);
        return err_not_supported;
    }
    fn defaultRmdir(handle: ?*anyopaque, path: [*:0]const u8) u16 {
        if (comptime has_platform) return @import("fw_fs").abi.ra8_fs_rmdir(handle, path);
        return err_not_supported;
    }
    fn defaultFreeSpace(handle: ?*anyopaque, out: *anyopaque) u16 {
        if (comptime has_platform) return @import("fw_fs").abi.ra8_fs_free_space(handle, @ptrCast(@alignCast(out)));
        return err_not_supported;
    }
};

pub const I2cHooks = struct {
    write: *const fn (u8, u8, ?[*]const u8, u32, bool) u16 = defaultWrite,
    read: *const fn (u8, u8, ?[*]u8, u32) u16 = defaultRead,
    transfer: *const fn (u8, u8, ?[*]const u8, u32, ?[*]u8, u32) u16 = defaultTransfer,

    fn defaultWrite(ch: u8, addr: u8, data: ?[*]const u8, len: u32, send_stop: bool) u16 {
        if (comptime has_platform) return @import("ra8_hal").abi.ra8_i2c_write(ch, addr, data, len, send_stop);
        return err_not_supported;
    }
    fn defaultRead(ch: u8, addr: u8, data: ?[*]u8, len: u32) u16 {
        if (comptime has_platform) return @import("ra8_hal").abi.ra8_i2c_read(ch, addr, data, len);
        return err_not_supported;
    }
    fn defaultTransfer(ch: u8, addr: u8, tx: ?[*]const u8, tx_len: u32, rx: ?[*]u8, rx_len: u32) u16 {
        if (comptime has_platform) return @import("ra8_hal").abi.ra8_i2c_transfer(ch, addr, @ptrCast(tx), tx_len, @ptrCast(rx), rx_len);
        return err_not_supported;
    }
};

pub const I3cHooks = struct {
    write: *const fn (u8, u8, ?[*]const u8, u32, bool) u16 = defaultWrite,
    read: *const fn (u8, u8, ?[*]u8, u32, bool) u16 = defaultRead,
    transfer: *const fn (u8, u8, ?[*]const u8, u32, ?[*]u8, u32) u16 = defaultTransfer,

    fn defaultWrite(ch: u8, addr: u8, data: ?[*]const u8, len: u32, restart: bool) u16 {
        if (comptime has_platform) return @import("ra8_hal").abi.ra8_i3c_write(ch, addr, data, len, restart);
        return err_not_supported;
    }
    fn defaultRead(ch: u8, addr: u8, data: ?[*]u8, len: u32, restart: bool) u16 {
        if (comptime has_platform) return @import("ra8_hal").abi.ra8_i3c_read(ch, addr, data, len, restart);
        return err_not_supported;
    }
    fn defaultTransfer(ch: u8, addr: u8, tx: ?[*]const u8, tx_len: u32, rx: ?[*]u8, rx_len: u32) u16 {
        if (comptime has_platform) return @import("ra8_hal").abi.ra8_i3c_transfer(ch, addr, @ptrCast(tx), tx_len, @ptrCast(rx), rx_len);
        return err_not_supported;
    }
};

pub const SpiBHooks = struct {
    xfer8: *const fn (u8, u8, ?*u8) u16 = defaultXfer8,
    write_read: *const fn (u8, ?*const anyopaque, ?*anyopaque, u32, u8) u16 = defaultWriteRead,
    set_clock: *const fn (u8, u32, u32) u16 = defaultSetClock,

    fn defaultXfer8(ch: u8, tx: u8, rx: ?*u8) u16 {
        if (comptime has_platform) return @import("ra8_hal").abi.ra8_spi_xfer8(ch, tx, rx);
        return err_not_supported;
    }
    fn defaultWriteRead(ch: u8, tx: ?*const anyopaque, rx: ?*anyopaque, len: u32, bit_width: u8) u16 {
        if (comptime has_platform) return @import("ra8_hal").abi.ra8_spi_write_read(ch, tx, rx, len, bit_width);
        return err_not_supported;
    }
    fn defaultSetClock(ch: u8, baud_hz: u32, pclka_hz: u32) u16 {
        if (comptime has_platform) return @import("ra8_hal").abi.ra8_spi_set_clock(ch, baud_hz, pclka_hz);
        return err_not_supported;
    }
};

pub const SciSpiHooks = struct {
    xfer8: *const fn (u8, u8, ?*u8) u16 = defaultXfer8,
    xfer: *const fn (u8, ?[*]const u8, ?[*]u8, u32) u16 = defaultXfer,
    set_clock: *const fn (u8, u32, u32) u16 = defaultSetClock,

    fn defaultXfer8(ch: u8, tx: u8, rx: ?*u8) u16 {
        if (comptime has_platform) return @import("ra8_hal").abi.ra8_sci_spi_xfer8(ch, tx, rx);
        return err_not_supported;
    }
    fn defaultXfer(ch: u8, tx: ?[*]const u8, rx: ?[*]u8, len: u32) u16 {
        if (comptime has_platform) return @import("ra8_hal").abi.ra8_sci_spi_xfer(ch, tx, rx, len);
        return err_not_supported;
    }
    fn defaultSetClock(ch: u8, baud_hz: u32, pclk_hz: u32) u16 {
        if (comptime has_platform) return @import("ra8_hal").abi.ra8_sci_spi_set_clock(ch, baud_hz, pclk_hz);
        return err_not_supported;
    }
};

pub const UartHooks = struct {
    write_polling: *const fn (u8, [*]const u8, u32) u16 = defaultWrite,
    flush: *const fn (u8) u16 = defaultFlush,

    fn defaultWrite(ch: u8, data: [*]const u8, len: u32) u16 {
        if (comptime has_platform) return @import("ra8_hal").abi.ra8_sci_write_polling(ch, data, len);
        return err_not_supported;
    }
    fn defaultFlush(ch: u8) u16 {
        if (comptime has_platform) return @import("ra8_hal").abi.ra8_sci_flush(ch);
        return err_not_supported;
    }
};

pub const UsbCdcHooks = struct {
    ep_send: *const fn (u8, [*]const u8, u16) u16 = defaultSend,

    fn defaultSend(ep: u8, data: [*]const u8, len: u16) u16 {
        if (comptime has_platform) return @import("ra8_usb_pal").abi.ra8_usb_pal_ep_send(ep, data, len);
        return err_not_supported;
    }
};

pub const NetPalHooks = struct {
    send_frame: *const fn (?[*]const u8, u16) u16 = defaultSend,
    recv_frame: *const fn (?[*]u8, ?*u16) u16 = defaultRecv,

    fn defaultSend(frame: ?[*]const u8, len: u16) u16 {
        if (comptime has_platform) return @import("ra8_net_pal").abi.ra8_net_pal_send_frame(frame, len);
        return err_not_supported;
    }
    fn defaultRecv(buf: ?[*]u8, inout_len: ?*u16) u16 {
        if (comptime has_platform) return @import("ra8_net_pal").abi.ra8_net_pal_recv_frame(buf, inout_len);
        return err_not_supported;
    }
};

pub const SdSpiHooks = struct {
    read_blocks: *const fn (u32, [*]u8, u32) u16 = defaultRead,
    write_blocks: *const fn (u32, [*]const u8, u32) u16 = defaultWrite,
    erase_blocks: *const fn (u32, u32) u16 = defaultErase,
    get_capacity: *const fn (*u32) u16 = defaultCap,

    fn defaultRead(lba: u32, buf: [*]u8, count: u32) u16 {
        if (comptime has_platform) return @import("ra8_sdmmc_spi").abi.ra8_sdmmc_spi_read_blocks(lba, buf, count);
        return err_not_supported;
    }
    fn defaultWrite(lba: u32, buf: [*]const u8, count: u32) u16 {
        if (comptime has_platform) return @import("ra8_sdmmc_spi").abi.ra8_sdmmc_spi_write_blocks(lba, buf, count);
        return err_not_supported;
    }
    fn defaultErase(lba: u32, count: u32) u16 {
        if (comptime has_platform) return @import("ra8_sdmmc_spi").abi.ra8_sdmmc_spi_erase_blocks(lba, count);
        return err_not_supported;
    }
    fn defaultCap(out: *u32) u16 {
        if (comptime has_platform) return @import("ra8_sdmmc_spi").abi.ra8_sdmmc_spi_get_capacity(out);
        return err_not_supported;
    }
};

pub const SdhiHooks = struct {
    read_blocks: *const fn (u32, [*]u8, u32) u16 = defaultRead,
    write_blocks: *const fn (u32, [*]const u8, u32) u16 = defaultWrite,
    get_capacity: *const fn (*u32) u16 = defaultCap,

    fn defaultRead(lba: u32, buf: [*]u8, count: u32) u16 {
        if (comptime has_platform) return @import("ra8_hal").abi.ra8_sdcard_read_blocks(lba, buf, count);
        return err_not_supported;
    }
    fn defaultWrite(lba: u32, buf: [*]const u8, count: u32) u16 {
        if (comptime has_platform) return @import("ra8_hal").abi.ra8_sdcard_write_blocks(lba, buf, count);
        return err_not_supported;
    }
    fn defaultCap(out: *u32) u16 {
        if (comptime has_platform) return @import("ra8_hal").abi.ra8_sdcard_get_capacity(out);
        return err_not_supported;
    }
};

pub const XspiHooks = struct {
    read: *const fn (u8, u32, ?[*]u8, u32) u16 = defaultRead,
    program: *const fn (u8, u32, ?[*]const u8, u32) u16 = defaultProgram,
    erase_sector: *const fn (u8, u32) u16 = defaultErase,

    fn defaultRead(inst: u8, off: u32, dst: ?[*]u8, len: u32) u16 {
        if (comptime has_platform) return @import("ra8_hal").abi.ra8_xspi_flash_read(inst, off, dst, len);
        return err_not_supported;
    }
    fn defaultProgram(inst: u8, off: u32, data: ?[*]const u8, len: u32) u16 {
        if (comptime has_platform) return @import("ra8_hal").abi.ra8_xspi_flash_program(inst, off, data, len);
        return err_not_supported;
    }
    fn defaultErase(inst: u8, off: u32) u16 {
        if (comptime has_platform) return @import("ra8_hal").abi.ra8_xspi_flash_erase_sector(inst, off);
        return err_not_supported;
    }
};

pub const UsbMscHooks = struct {
    read10: *const fn (u8, u32, u16, ?[*]u8) u16 = defaultRead10,
    write10: *const fn (u8, u32, u16, ?[*]const u8) u16 = defaultWrite10,
    read_capacity: *const fn (u8, *u32, *u32) u16 = defaultCap,

    fn defaultRead10(lun: u8, lba: u32, blocks: u16, buf: ?[*]u8) u16 {
        if (comptime has_platform) return @import("ra8_hal").abi.ra8_usb_hmsc_read10(lun, lba, blocks, @ptrCast(buf));
        return err_not_supported;
    }
    fn defaultWrite10(lun: u8, lba: u32, blocks: u16, buf: ?[*]const u8) u16 {
        if (comptime has_platform) return @import("ra8_hal").abi.ra8_usb_hmsc_write10(lun, lba, blocks, @ptrCast(buf));
        return err_not_supported;
    }
    fn defaultCap(lun: u8, out_blocks: *u32, out_bs: *u32) u16 {
        if (comptime has_platform) return @import("ra8_hal").abi.ra8_usb_hmsc_read_capacity(lun, @ptrCast(out_blocks), @ptrCast(out_bs));
        return err_not_supported;
    }
};

pub const MramHooks = struct {
    write_block: *const fn (u32, [*]const u8, u32, u8) u16 = defaultWrite,

    fn defaultWrite(addr: u32, data: [*]const u8, len: u32, flags: u8) u16 {
        if (comptime has_platform) return @import("ra8_hal").abi.ra8_flash_write_block(addr, data, len, flags);
        return err_not_supported;
    }
};

pub const SdramHooks = struct {
    init: *const fn () u16 = defaultInit,

    fn defaultInit() u16 {
        if (comptime has_platform) return @import("ra8_hal").abi.ra8_sdramc_init();
        return err_not_supported;
    }
};

pub const VfsCompressHooks = struct {
    write: *const fn (?[*:0]const u8, ?[*]const u8, u32, ?*anyopaque, u32, ?[*]u8, u32, ?*u32) u16 = defaultWrite,
    read: *const fn (?[*:0]const u8, ?[*]u8, u32, ?[*]u8, u32, ?*u32) u16 = defaultRead,

    fn defaultWrite(
        path: ?[*:0]const u8,
        src: ?[*]const u8,
        src_len: u32,
        scratch: ?*anyopaque,
        scratch_len: u32,
        blob_buf: ?[*]u8,
        blob_cap: u32,
        out_blob_len: ?*u32,
    ) u16 {
        if (comptime has_platform) {
            return @import("ra8_vfs_compress.zig").ra8_vfs_compress_write(
                path,
                src,
                src_len,
                scratch,
                scratch_len,
                blob_buf,
                blob_cap,
                out_blob_len,
            );
        }
        return err_not_supported;
    }
    fn defaultRead(
        path: ?[*:0]const u8,
        blob_buf: ?[*]u8,
        blob_cap: u32,
        out: ?[*]u8,
        out_cap: u32,
        out_len: ?*u32,
    ) u16 {
        if (comptime has_platform) {
            return @import("ra8_vfs_compress.zig").ra8_vfs_compress_read(
                path,
                blob_buf,
                blob_cap,
                out,
                out_cap,
                out_len,
            );
        }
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
pub var sdspi: SdSpiHooks = .{};
pub var sdhi: SdhiHooks = .{};
pub var xspi: XspiHooks = .{};
pub var usbmsc: UsbMscHooks = .{};
pub var mram: MramHooks = .{};
pub var sdram: SdramHooks = .{};
pub var vfs_compress: VfsCompressHooks = .{};

pub var net_pal_bound: bool = false;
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
    sdspi = .{};
    sdhi = .{};
    xspi = .{};
    usbmsc = .{};
    mram = .{};
    sdram = .{};
    vfs_compress = .{};
    net_pal_bound = false;
    usbcdc_bound = false;
    sdspi_bound = false;
}
