//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Exported ABI of `ra8_io_blockdev_sdhi` (RA8FW-715): the SD card behind the
//! SDHI driver as a block device. The vtable forwards read, write and
//! capacity to ra8_sdcard_*; there is no erase and no write buffering, so
//! both slots stay null.

const io_hooks = @import("io_hooks.zig");
const tag = "ra8_io_blockdev_sdhi";

/// ra8_err_t values this unit returns (ra8_err).
pub const ok: u16 = 0;
pub const err_null_ptr: u16 = 0x504;

/// ra8_io_blockdev: ra8_io_block_size_bytes, ra8_io_erase_value_zero.
pub const block_bytes: u16 = 512;
pub const erase_value_zero: u8 = 0x00;
/// One logical block per erase unit.
pub const erase_unit_blocks: u32 = 1;

const bd_if = @import("ra8_io_types.zig").blockdev;

pub const Caps = bd_if.Caps;
pub const Iface = bd_if.Iface;
pub const Device = bd_if.Device;

comptime {
    if (@sizeOf(Caps) != 20) @compileError("ra8_io_blockdev_caps_t is 20 bytes");
    if (@offsetOf(Caps, "logical_block_bytes") != 12) @compileError("caps layout drifted");
    if (@offsetOf(Caps, "read_only") != 16) @compileError("caps layout drifted");
    if (@sizeOf(Iface) != 5 * @sizeOf(usize)) @compileError("iface is five pointers");
    if (@sizeOf(Device) != 2 * @sizeOf(usize)) @compileError("blockdev is two pointers");
}

fn ra8_sdcard_read_blocks(lba: u32, buf: [*]u8, count: u32) u16 {
    return io_hooks.sdhi.read_blocks(lba, buf, count);
}
fn ra8_sdcard_write_blocks(lba: u32, buf: [*]const u8, count: u32) u16 {
    return io_hooks.sdhi.write_blocks(lba, buf, count);
}
fn ra8_sdcard_get_capacity(out_blocks: *u32) u16 {
    return io_hooks.sdhi.get_capacity(out_blocks);
}
fn ra8_log_emit_error(t: [*:0]const u8, m: [*:0]const u8) void {
    io_hooks.log.emit_error(t, m);
}

fn read(_: ?*anyopaque, lba: u32, count: u32, buf: ?[*]u8) callconv(.c) u16 {
    const dst = buf orelse {
        ra8_log_emit_error(tag, "buf must not be nullptr");
        return err_null_ptr;
    };
    return ra8_sdcard_read_blocks(lba, dst, count);
}

fn write(_: ?*anyopaque, lba: u32, count: u32, buf: ?[*]const u8) callconv(.c) u16 {
    const src = buf orelse {
        ra8_log_emit_error(tag, "buf must not be nullptr");
        return err_null_ptr;
    };
    return ra8_sdcard_write_blocks(lba, src, count);
}

fn getCaps(_: ?*const anyopaque, out: ?*Caps) callconv(.c) u16 {
    const caps = out orelse {
        ra8_log_emit_error(tag, "out must not be nullptr");
        return err_null_ptr;
    };
    var blocks: u32 = 0;
    const rc = ra8_sdcard_get_capacity(&blocks);
    if (rc != ok) return rc;
    caps.* = .{
        .block_count = blocks,
        .erase_unit_blocks = erase_unit_blocks,
        .program_size_bytes = block_bytes,
        .logical_block_bytes = block_bytes,
        .erase_value = erase_value_zero,
        .must_erase_before_write = false,
        .read_only = false,
    };
    return ok;
}

pub const iface: Iface = .{
    .read = read,
    .write = write,
    .erase = null,
    .get_caps = getCaps,
    .sync = null,
};

pub fn ra8_io_blockdev_sdhi_init(bd: ?*Device) u16 {
    const device = bd orelse {
        ra8_log_emit_error(tag, "bd must not be nullptr");
        return err_null_ptr;
    };
    device.* = .{ .iface = &iface, .ctx = null };
    return ok;
}
