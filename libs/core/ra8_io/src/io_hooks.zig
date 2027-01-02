//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zig DI hook tables for `ra8_io`: replaces every link-time `extern fn`
//! across logging, filesystem, HAL buses, storage drivers, network drivers,
//! and VFS compression with injectable Zig function pointers. Defaults bind
//! directly to the real Zig platform modules (`fw_core`, `fw_fs`,
//! `ra8_hal`, `ra8_sdmmc_spi`, `ra8_usb_pal`, `ra8_net_pal`)
//! when built in the workspace (`io_options.has_io_platform == true`).

const builtin = @import("builtin");
const std = @import("std");
const io_options = @import("io_options");
const io_err = @import("err.zig");
const has_platform = io_options.has_io_platform;

/// Compile-time guard invoked by `ra8_io` entry points (`root.zig`, `ra8_io.zig`)
/// so freestanding builds without platform bindings fail loudly rather than
/// silently compiling 50+ `err_not_supported` stub fallbacks.
pub fn assertPlatformReady() void {
    if (comptime builtin.os.tag == .freestanding and !has_platform) {
        @compileError(
            "ra8_io built for a freestanding target without platform bindings " ++
                "(io_options.has_io_platform == false); bind via the workspace build " ++
                "to prevent silent err_not_supported hook fallthrough",
        );
    }
}

comptime {
    assertPlatformReady();
}

pub const err_not_supported: u16 = io_err.not_supported;
pub const err_ok: u16 = io_err.ok;

/// Explicit host-only fallback used when `ra8_io` unit tests run in standalone
/// host mode (`has_io_platform == false`). Freestanding builds are rejected at
/// compile time above so production firmware can never silently hit this path.
inline fn unboundHostFallback() u16 {
    if (comptime builtin.os.tag == .freestanding) {
        @compileError("ra8_io freestanding target cannot use unbound host fallback hooks");
    }
    return err_not_supported;
}

pub const ByteSink = *const fn (ctx: ?*anyopaque, byte: u8) void;

fn copyZ(buf: *[128]u8, s: []const u8) [:0]const u8 {
    const n = @min(s.len, buf.len - 1);
    @memcpy(buf[0..n], s[0..n]);
    buf[n] = 0;
    return buf[0..n :0];
}

pub const LogHooks = struct {
    emit_error: *const fn ([]const u8, []const u8) void = defaultEmitError,
    emit_error_val: *const fn ([]const u8, []const u8, u32) void = defaultEmitErrorVal,
    set_byte_sink: *const fn (?ByteSink, ?*anyopaque) void = defaultSetByteSink,

    fn defaultEmitError(tag: []const u8, msg: []const u8) void {
        if (comptime has_platform) {
            var tb: [128]u8 = undefined;
            var mb: [128]u8 = undefined;
            @import("fw_core").log.emitError(copyZ(&tb, tag).ptr, copyZ(&mb, msg).ptr);
        }
    }
    fn defaultEmitErrorVal(tag: []const u8, msg: []const u8, val: u32) void {
        if (comptime has_platform) {
            var tb: [128]u8 = undefined;
            var mb: [128]u8 = undefined;
            @import("fw_core").log.emitErrorVal(copyZ(&tb, tag).ptr, copyZ(&mb, msg).ptr, val);
        }
    }
    fn defaultSetByteSink(sink: ?ByteSink, ctx: ?*anyopaque) void {
        if (comptime has_platform) @import("fw_core").log.setByteSink(sink, ctx);
    }
};

pub const FsHooks = struct {
    probe: *const fn (*const anyopaque, *i32) u16 = defaultProbe,
    mount: *const fn (*const anyopaque, *?*anyopaque) u16 = defaultMount,
    unmount: *const fn (?*anyopaque) u16 = defaultUnmount,
    open: *const fn (?*anyopaque, []const u8, i32, *?*anyopaque) u16 = defaultOpen,
    close: *const fn (?*anyopaque) u16 = defaultClose,
    read: *const fn (?*anyopaque, *anyopaque, u32, *u32) u16 = defaultRead,
    write: *const fn (?*anyopaque, *const anyopaque, u32) u16 = defaultWrite,
    seek: *const fn (?*anyopaque, u64) u16 = defaultSeek,
    tell: *const fn (?*const anyopaque, *u64) u16 = defaultTell,
    size: *const fn (?*const anyopaque, *u64) u16 = defaultSize,
    stat: *const fn (?*anyopaque, []const u8, *anyopaque) u16 = defaultStat,
    dir_open: *const fn (?*anyopaque, []const u8, *anyopaque) u16 = defaultDirOpen,
    dir_next: *const fn (*anyopaque, *anyopaque, *bool) u16 = defaultDirNext,
    dir_close: *const fn (*anyopaque) u16 = defaultDirClose,
    unlink: *const fn (?*anyopaque, []const u8) u16 = defaultUnlink,
    rename: *const fn (?*anyopaque, []const u8, []const u8) u16 = defaultRename,
    mkdir: *const fn (?*anyopaque, []const u8) u16 = defaultMkdir,
    rmdir: *const fn (?*anyopaque, []const u8) u16 = defaultRmdir,
    free_space: *const fn (?*anyopaque, *anyopaque) u16 = defaultFreeSpace,

    fn defaultProbe(backend: *const anyopaque, out_type: *i32) u16 {
        if (comptime has_platform) {
            const fw_fs = @import("fw_fs");
            var t: fw_fs.FsType = .unknown;
            const rc = fw_fs.probe(@ptrCast(@alignCast(backend)), &t);
            out_type.* = @backingInt(t);
            return rc;
        }
        return unboundHostFallback();
    }
    fn defaultMount(backend: *const anyopaque, out_handle: *?*anyopaque) u16 {
        if (comptime has_platform) {
            const fw_fs = @import("fw_fs");
            var h: ?*fw_fs.Mount = null;
            const rc = fw_fs.mount(@ptrCast(@alignCast(backend)), &h);
            out_handle.* = if (h) |p| @ptrCast(p) else null;
            return rc;
        }
        return unboundHostFallback();
    }
    fn defaultUnmount(handle: ?*anyopaque) u16 {
        if (comptime has_platform) {
            return @import("fw_fs").fat_mount.ra8_fs_unmount(@ptrCast(@alignCast(handle)));
        }
        return unboundHostFallback();
    }
    fn defaultOpen(handle: ?*anyopaque, path: []const u8, mode: i32, out_file: *?*anyopaque) u16 {
        if (comptime has_platform) {
            const fw_fs = @import("fw_fs");
            var f: ?*fw_fs.File = null;
            const rc = fw_fs.file.ra8_fs_open(@ptrCast(@alignCast(handle)), path, @fromBackingInt(@as(u8, @intCast(mode))), &f);
            out_file.* = if (f) |p| @ptrCast(p) else null;
            return rc;
        }
        return unboundHostFallback();
    }
    fn defaultClose(file: ?*anyopaque) u16 {
        if (comptime has_platform) return @import("fw_fs").file.ra8_fs_close(@ptrCast(@alignCast(file)));
        return unboundHostFallback();
    }
    fn defaultRead(file: ?*anyopaque, buf: *anyopaque, bytes: u32, out_read: *u32) u16 {
        if (comptime has_platform) return @import("fw_fs").fat_fileio.ra8_fs_read(@ptrCast(@alignCast(file)), @ptrCast(buf), bytes, out_read);
        return unboundHostFallback();
    }
    fn defaultWrite(file: ?*anyopaque, buf: *const anyopaque, bytes: u32) u16 {
        if (comptime has_platform) return @import("fw_fs").fat_fileio.ra8_fs_write(@ptrCast(@alignCast(file)), @ptrCast(buf), bytes);
        return unboundHostFallback();
    }
    fn defaultSeek(file: ?*anyopaque, offset: u64) u16 {
        if (comptime has_platform) return @import("fw_fs").fat_fileio.ra8_fs_seek(@ptrCast(@alignCast(file)), offset);
        return unboundHostFallback();
    }
    fn defaultTell(file: ?*const anyopaque, out_offset: *u64) u16 {
        if (comptime has_platform) return @import("fw_fs").fat_fileio.ra8_fs_tell(@ptrCast(@alignCast(file)), out_offset);
        return unboundHostFallback();
    }
    fn defaultSize(file: ?*const anyopaque, out_bytes: *u64) u16 {
        if (comptime has_platform) return @import("fw_fs").fat_fileio.ra8_fs_size(@ptrCast(@alignCast(file)), out_bytes);
        return unboundHostFallback();
    }
    fn defaultStat(handle: ?*anyopaque, path: []const u8, out: *anyopaque) u16 {
        if (comptime has_platform) return @import("fw_fs").stat_mod.ra8_fs_stat(@ptrCast(@alignCast(handle)), path, @ptrCast(@alignCast(out)));
        return unboundHostFallback();
    }
    fn defaultDirOpen(handle: ?*anyopaque, path: []const u8, dir: *anyopaque) u16 {
        if (comptime has_platform) return @import("fw_fs").fat_dir.ra8_fs_dir_open(@ptrCast(@alignCast(handle)), path, @ptrCast(@alignCast(dir)));
        return unboundHostFallback();
    }
    fn defaultDirNext(dir: *anyopaque, out: *anyopaque, out_entry: *bool) u16 {
        if (comptime has_platform) return @import("fw_fs").fat_dir.ra8_fs_dir_next(@ptrCast(@alignCast(dir)), @ptrCast(@alignCast(out)), out_entry);
        return unboundHostFallback();
    }
    fn defaultDirClose(dir: *anyopaque) u16 {
        if (comptime has_platform) return @import("fw_fs").fat_dir.ra8_fs_dir_close(@ptrCast(@alignCast(dir)));
        return unboundHostFallback();
    }
    fn defaultUnlink(handle: ?*anyopaque, path: []const u8) u16 {
        if (comptime has_platform) return @import("fw_fs").fat_dir.ra8_fs_unlink(@ptrCast(@alignCast(handle)), path);
        return unboundHostFallback();
    }
    fn defaultRename(handle: ?*anyopaque, old_path: []const u8, new_path: []const u8) u16 {
        if (comptime has_platform) return @import("fw_fs").fat_dir.ra8_fs_rename(@ptrCast(@alignCast(handle)), old_path, new_path);
        return unboundHostFallback();
    }
    fn defaultMkdir(handle: ?*anyopaque, path: []const u8) u16 {
        if (comptime has_platform) return @import("fw_fs").dirmk.ra8_fs_mkdir(@ptrCast(@alignCast(handle)), path);
        return unboundHostFallback();
    }
    fn defaultRmdir(handle: ?*anyopaque, path: []const u8) u16 {
        if (comptime has_platform) return @import("fw_fs").dirmk.ra8_fs_rmdir(@ptrCast(@alignCast(handle)), path);
        return unboundHostFallback();
    }
    fn defaultFreeSpace(handle: ?*anyopaque, out: *anyopaque) u16 {
        if (comptime has_platform) return @import("fw_fs").space.ra8_fs_free_space(@ptrCast(@alignCast(handle)), @ptrCast(@alignCast(out)));
        return unboundHostFallback();
    }
};

pub const I2cHooks = struct {
    write: *const fn (u8, u8, ?[*]const u8, u32, bool) u16 = defaultWrite,
    read: *const fn (u8, u8, ?[*]u8, u32) u16 = defaultRead,
    transfer: *const fn (u8, u8, ?[*]const u8, u32, ?[*]u8, u32) u16 = defaultTransfer,

    fn defaultWrite(ch: u8, addr: u8, data: ?[*]const u8, len: u32, send_stop: bool) u16 {
        if (comptime has_platform) return @import("ra8_hal").i2c.write(ch, addr, data, len, send_stop);
        return unboundHostFallback();
    }
    fn defaultRead(ch: u8, addr: u8, data: ?[*]u8, len: u32) u16 {
        if (comptime has_platform) return @import("ra8_hal").i2c.read(ch, addr, data, len);
        return unboundHostFallback();
    }
    fn defaultTransfer(ch: u8, addr: u8, tx: ?[*]const u8, tx_len: u32, rx: ?[*]u8, rx_len: u32) u16 {
        if (comptime has_platform) return @import("ra8_hal").i2c.transfer(ch, addr, @ptrCast(tx), tx_len, @ptrCast(rx), rx_len);
        return unboundHostFallback();
    }
};

pub const I3cHooks = struct {
    write: *const fn (u8, u8, ?[*]const u8, u32, bool) u16 = defaultWrite,
    read: *const fn (u8, u8, ?[*]u8, u32, bool) u16 = defaultRead,
    transfer: *const fn (u8, u8, ?[*]const u8, u32, ?[*]u8, u32) u16 = defaultTransfer,

    fn defaultWrite(ch: u8, addr: u8, data: ?[*]const u8, len: u32, restart: bool) u16 {
        if (comptime has_platform) return @import("ra8_hal").i3c.writeRaw(ch, addr, data, len, restart);
        return unboundHostFallback();
    }
    fn defaultRead(ch: u8, addr: u8, data: ?[*]u8, len: u32, restart: bool) u16 {
        if (comptime has_platform) return @import("ra8_hal").i3c.readRaw(ch, addr, data, len, restart);
        return unboundHostFallback();
    }
    fn defaultTransfer(ch: u8, addr: u8, tx: ?[*]const u8, tx_len: u32, rx: ?[*]u8, rx_len: u32) u16 {
        if (comptime has_platform) return @import("ra8_hal").i3c.transferRaw(ch, addr, @ptrCast(tx), tx_len, @ptrCast(rx), rx_len);
        return unboundHostFallback();
    }
};

pub const SpiBHooks = struct {
    xfer8: *const fn (u8, u8, ?*u8) u16 = defaultXfer8,
    write_read: *const fn (u8, ?*const anyopaque, ?*anyopaque, u32, u8) u16 = defaultWriteRead,
    set_clock: *const fn (u8, u32, u32) u16 = defaultSetClock,

    fn defaultXfer8(ch: u8, tx: u8, rx: ?*u8) u16 {
        if (comptime has_platform) return @import("ra8_hal").spi.xfer8(ch, tx, rx);
        return unboundHostFallback();
    }
    fn defaultWriteRead(ch: u8, tx: ?*const anyopaque, rx: ?*anyopaque, len: u32, bit_width: u8) u16 {
        if (comptime has_platform) return @import("ra8_hal").spi.writeRead(ch, @ptrCast(tx), @ptrCast(rx), len, bit_width);
        return unboundHostFallback();
    }
    fn defaultSetClock(ch: u8, baud_hz: u32, pclka_hz: u32) u16 {
        if (comptime has_platform) return @import("ra8_hal").spi.setClock(ch, baud_hz, pclka_hz);
        return unboundHostFallback();
    }
};

pub const SciSpiHooks = struct {
    xfer8: *const fn (u8, u8, ?*u8) u16 = defaultXfer8,
    xfer: *const fn (u8, ?[*]const u8, ?[*]u8, u32) u16 = defaultXfer,
    set_clock: *const fn (u8, u32, u32) u16 = defaultSetClock,

    fn defaultXfer8(ch: u8, tx: u8, rx: ?*u8) u16 {
        if (comptime has_platform) return @import("ra8_hal").sci_spi.xfer8(ch, tx, rx);
        return unboundHostFallback();
    }
    fn defaultXfer(ch: u8, tx: ?[*]const u8, rx: ?[*]u8, len: u32) u16 {
        if (comptime has_platform) return @import("ra8_hal").sci_spi.xfer(ch, tx, rx, len);
        return unboundHostFallback();
    }
    fn defaultSetClock(ch: u8, baud_hz: u32, pclk_hz: u32) u16 {
        if (comptime has_platform) return @import("ra8_hal").sci_spi.setClock(ch, baud_hz, pclk_hz);
        return unboundHostFallback();
    }
};

pub const UartHooks = struct {
    write_polling: *const fn (u8, [*]const u8, u32) u16 = defaultWrite,
    flush: *const fn (u8) u16 = defaultFlush,

    fn defaultWrite(ch: u8, data: [*]const u8, len: u32) u16 {
        if (comptime has_platform) return @import("ra8_hal").sci.writePolling(ch, data, len);
        return unboundHostFallback();
    }
    fn defaultFlush(ch: u8) u16 {
        if (comptime has_platform) return @import("ra8_hal").sci.flush(ch);
        return unboundHostFallback();
    }
};

pub const UsbCdcHooks = struct {
    ep_send: *const fn (u8, [*]const u8, u16) u16 = defaultSend,

    fn defaultSend(ep: u8, data: [*]const u8, len: u16) u16 {
        if (comptime has_platform) return @import("ra8_usb_pal").abi.ra8_usb_pal_ep_send(ep, data, len);
        return unboundHostFallback();
    }
};

pub const NetPalHooks = struct {
    send_frame: *const fn (?[*]const u8, u16) u16 = defaultSend,
    recv_frame: *const fn (?[*]u8, ?*u16) u16 = defaultRecv,

    fn defaultSend(frame: ?[*]const u8, len: u16) u16 {
        if (comptime has_platform) return @import("ra8_net_pal").abi.ra8_net_pal_send_frame(frame, len);
        return unboundHostFallback();
    }
    fn defaultRecv(buf: ?[*]u8, inout_len: ?*u16) u16 {
        if (comptime has_platform) return @import("ra8_net_pal").abi.ra8_net_pal_recv_frame(buf, inout_len);
        return unboundHostFallback();
    }
};

pub const SdSpiHooks = struct {
    read_blocks: *const fn (u32, [*]u8, u32) u16 = defaultRead,
    write_blocks: *const fn (u32, [*]const u8, u32) u16 = defaultWrite,
    erase_blocks: *const fn (u32, u32) u16 = defaultErase,
    get_capacity: *const fn (*u32) u16 = defaultCap,

    fn defaultRead(lba: u32, buf: [*]u8, count: u32) u16 {
        if (comptime has_platform) return @import("ra8_sdmmc_spi").abi.ra8_sdmmc_spi_read_blocks(lba, buf, count);
        return unboundHostFallback();
    }
    fn defaultWrite(lba: u32, buf: [*]const u8, count: u32) u16 {
        if (comptime has_platform) return @import("ra8_sdmmc_spi").abi.ra8_sdmmc_spi_write_blocks(lba, buf, count);
        return unboundHostFallback();
    }
    fn defaultErase(lba: u32, count: u32) u16 {
        if (comptime has_platform) return @import("ra8_sdmmc_spi").abi.ra8_sdmmc_spi_erase_blocks(lba, count);
        return unboundHostFallback();
    }
    fn defaultCap(out: *u32) u16 {
        if (comptime has_platform) return @import("ra8_sdmmc_spi").abi.ra8_sdmmc_spi_get_capacity(out);
        return unboundHostFallback();
    }
};

pub const SdhiHooks = struct {
    read_blocks: *const fn (u32, [*]u8, u32) u16 = defaultRead,
    write_blocks: *const fn (u32, [*]const u8, u32) u16 = defaultWrite,
    get_capacity: *const fn (*u32) u16 = defaultCap,

    fn defaultRead(lba: u32, buf: [*]u8, count: u32) u16 {
        if (comptime has_platform) return @import("ra8_ext_ic").abi.ra8_sdcard_read_blocks(lba, buf, count);
        return unboundHostFallback();
    }
    fn defaultWrite(lba: u32, buf: [*]const u8, count: u32) u16 {
        if (comptime has_platform) return @import("ra8_ext_ic").abi.ra8_sdcard_write_blocks(lba, buf, count);
        return unboundHostFallback();
    }
    fn defaultCap(out: *u32) u16 {
        if (comptime has_platform) return @import("ra8_ext_ic").abi.ra8_sdcard_get_capacity(out);
        return unboundHostFallback();
    }
};

pub const XspiHooks = struct {
    read: *const fn (u8, u32, ?[*]u8, u32) u16 = defaultRead,
    program: *const fn (u8, u32, ?[*]const u8, u32) u16 = defaultProgram,
    erase_sector: *const fn (u8, u32) u16 = defaultErase,

    fn defaultRead(inst: u8, off: u32, dst: ?[*]u8, len: u32) u16 {
        if (comptime has_platform) return @import("ra8_hal").ospi.flashRead(inst, off, dst, len);
        return unboundHostFallback();
    }
    fn defaultProgram(inst: u8, off: u32, data: ?[*]const u8, len: u32) u16 {
        if (comptime has_platform) return @import("ra8_hal").ospi.flashProgram(inst, off, data, len);
        return unboundHostFallback();
    }
    fn defaultErase(inst: u8, off: u32) u16 {
        if (comptime has_platform) return @import("ra8_hal").ospi.flashEraseSector(inst, off);
        return unboundHostFallback();
    }
};

pub const UsbMscHooks = struct {
    read10: *const fn (u8, u32, u16, ?[*]u8) u16 = defaultRead10,
    write10: *const fn (u8, u32, u16, ?[*]const u8) u16 = defaultWrite10,
    read_capacity: *const fn (u8, *u32, *u32) u16 = defaultCap,

    fn defaultRead10(lun: u8, lba: u32, blocks: u16, buf: ?[*]u8) u16 {
        if (comptime has_platform) return @import("ra8_hal").usb.hmscRead10(lun, lba, blocks, @ptrCast(buf));
        return unboundHostFallback();
    }
    fn defaultWrite10(lun: u8, lba: u32, blocks: u16, buf: ?[*]const u8) u16 {
        if (comptime has_platform) return @import("ra8_hal").usb.hmscWrite10(lun, lba, blocks, @ptrCast(buf));
        return unboundHostFallback();
    }
    fn defaultCap(lun: u8, out_blocks: *u32, out_bs: *u32) u16 {
        if (comptime has_platform) return @import("ra8_hal").usb.hmscReadCapacity(lun, @ptrCast(out_blocks), @ptrCast(out_bs));
        return unboundHostFallback();
    }
};

pub const MramHooks = struct {
    write_block: *const fn (u32, [*]const u8, u32, u8) u16 = defaultWrite,

    fn defaultWrite(addr: u32, data: [*]const u8, len: u32, flags: u8) u16 {
        if (comptime has_platform) return @import("ra8_hal").flash.writeBlock(addr, data, len, flags);
        return unboundHostFallback();
    }
};

pub const SdramHooks = struct {
    init: *const fn () u16 = defaultInit,

    fn defaultInit() u16 {
        if (comptime has_platform) return @import("ra8_hal").sdramc.init();
        return unboundHostFallback();
    }
};

pub const VfsCompressHooks = struct {
    write: *const fn (?[]const u8, ?[*]const u8, u32, ?*anyopaque, u32, ?[*]u8, u32, ?*u32) u16 = defaultWrite,
    read: *const fn (?[]const u8, ?[*]u8, u32, ?[*]u8, u32, ?*u32) u16 = defaultRead,

    fn defaultWrite(
        path: ?[]const u8,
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
        return unboundHostFallback();
    }
    fn defaultRead(
        path: ?[]const u8,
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
        return unboundHostFallback();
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

test "io_hooks host standalone defaults and resetAll" {
    resetAll();
    try std.testing.expect(!net_pal_bound);
    try std.testing.expect(!usbcdc_bound);
    try std.testing.expect(!sdspi_bound);
    if (comptime !has_platform) {
        var cap: u32 = 0;
        try std.testing.expectEqual(err_not_supported, sdspi.get_capacity(&cap));
        try std.testing.expectEqual(err_not_supported, sdhi.get_capacity(&cap));
        try std.testing.expectEqual(err_not_supported, sdram.init());
        try std.testing.expectEqual(err_not_supported, uart.flush(0));
    }
    net_pal_bound = true;
    usbcdc_bound = true;
    sdspi_bound = true;
    resetAll();
    try std.testing.expect(!net_pal_bound);
    try std.testing.expect(!usbcdc_bound);
    try std.testing.expect(!sdspi_bound);
}
