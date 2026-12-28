//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Exported ABI of `ra8_io_blockdev_sdspi` (RA8FW-718): an SD card in SPI mode
//! as a block device. The vtable forwards read, write, erase and capacity
//! to ra8_sdmmc_spi_*; there is no write buffering, so sync stays null.
//! The caps/iface/device mirrors are the SDHI unit's (RA8FW-715). Replaces
//! ra8_io_blockdev_sdspi, which is deleted.

const builtin = @import("builtin");
const sdmmc = @import("ra8_sdmmc_spi");
const sdhi = @import("ra8_io_types.zig").blockdev;

const tag = "ra8_io_blockdev_sdspi";

pub const ok = sdhi.ok;
pub const err_null_ptr = sdhi.err_null_ptr;
pub const Caps = sdhi.Caps;
pub const Iface = sdhi.Iface;
pub const Device = sdhi.Device;

const test_sdmmc_stubs = struct {
    extern fn ra8_sdmmc_spi_read_blocks(lba: u32, buf: [*]u8, count: u32) u16;
    extern fn ra8_sdmmc_spi_write_blocks(lba: u32, buf: [*]const u8, count: u32) u16;
    extern fn ra8_sdmmc_spi_erase_blocks(lba: u32, count: u32) u16;
    extern fn ra8_sdmmc_spi_get_capacity(out_blocks: *u32) u16;
};
const ra8_sdmmc_spi_read_blocks = if (builtin.is_test) test_sdmmc_stubs.ra8_sdmmc_spi_read_blocks else sdmmc.readBlocks;
const ra8_sdmmc_spi_write_blocks = if (builtin.is_test) test_sdmmc_stubs.ra8_sdmmc_spi_write_blocks else sdmmc.writeBlocks;
const ra8_sdmmc_spi_erase_blocks = if (builtin.is_test) test_sdmmc_stubs.ra8_sdmmc_spi_erase_blocks else sdmmc.eraseBlocks;
const ra8_sdmmc_spi_get_capacity = if (builtin.is_test) test_sdmmc_stubs.ra8_sdmmc_spi_get_capacity else sdmmc.getCapacity;
extern fn ra8_log_emit_error(tag: [*:0]const u8, message: [*:0]const u8) void;
extern fn ra8_log_emit_error_val(tag: [*:0]const u8, message: [*:0]const u8, value: u32) void;

fn read(_: ?*anyopaque, lba: u32, count: u32, buf: ?[*]u8) callconv(.c) u16 {
    const dst = buf orelse {
        ra8_log_emit_error(tag, "buf must not be nullptr");
        return err_null_ptr;
    };
    return ra8_sdmmc_spi_read_blocks(lba, dst, count);
}

fn write(_: ?*anyopaque, lba: u32, count: u32, buf: ?[*]const u8) callconv(.c) u16 {
    const src = buf orelse {
        ra8_log_emit_error(tag, "buf must not be nullptr");
        return err_null_ptr;
    };
    return ra8_sdmmc_spi_write_blocks(lba, src, count);
}

fn erase(_: ?*anyopaque, lba: u32, count: u32) callconv(.c) u16 {
    return ra8_sdmmc_spi_erase_blocks(lba, count);
}

fn getCaps(_: ?*const anyopaque, out: ?*Caps) callconv(.c) u16 {
    const caps = out orelse {
        ra8_log_emit_error(tag, "out must not be nullptr");
        return err_null_ptr;
    };
    var blocks: u32 = 0;
    const rc = ra8_sdmmc_spi_get_capacity(&blocks);
    if (rc != ok) {
        ra8_log_emit_error(tag, "sd capacity");
        ra8_log_emit_error_val(tag, "Error", @as(u32, rc));
        return rc;
    }
    caps.* = .{
        .block_count = blocks,
        .erase_unit_blocks = sdhi.erase_unit_blocks,
        .program_size_bytes = sdhi.block_bytes,
        .logical_block_bytes = sdhi.block_bytes,
        .erase_value = sdhi.erase_value_zero,
        .must_erase_before_write = false,
        .read_only = false,
    };
    return ok;
}

pub const iface: Iface = .{
    .read = read,
    .write = write,
    .erase = erase,
    .get_caps = getCaps,
    .sync = null,
};

pub export fn ra8_io_blockdev_sdspi_init(bd: ?*Device) u16 {
    const device = bd orelse {
        ra8_log_emit_error(tag, "bd must not be nullptr");
        return err_null_ptr;
    };
    device.* = .{ .iface = &iface, .ctx = null };
    return ok;
}
