//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Exported ABI of `ra8_io_blockdev_usbmsc` (RA8FW-717): a USB host mass-storage
//! logical unit as an ra8_io block device. read/write forward to the
//! ra8_usb_hmsc READ(10)/WRITE(10) commands for the bound LUN, get_caps reads
//! READ CAPACITY(10).

const io_hooks = @import("io_hooks.zig");
const std = @import("std");

const tag = "ra8_io_blockdev_usbmsc";

/// ra8_err_t values this unit returns (ra8_err).
pub const ok: u16 = 0;
pub const err_not_supported: u16 = 0x107;
pub const err_out_of_range: u16 = 0x208;
pub const err_null_ptr: u16 = 0x504;

/// ra8_io_blockdev: ra8_io_block_size_bytes, ra8_io_erase_value_zero.
pub const block_bytes: u32 = 512;
pub const erase_value_zero: u8 = 0x00;
/// One logical block per erase unit.
pub const erase_unit_blocks: u32 = 1;
/// ra8_io_usbmsc_max_transfer_blocks: the READ(10)/WRITE(10) ceiling.
pub const max_transfer_blocks: u32 = 65535;
/// ra8_usb_hmsc: ra8_hmsc_max_lun.
pub const max_lun: u8 = 4;

const bd_if = @import("ra8_io_types.zig").blockdev;

pub const Caps = bd_if.Caps;
pub const Iface = bd_if.Iface;
pub const Bd = bd_if.Device;

/// ra8_io_blockdev_usbmsc_state_t (ra8_io_blockdev_usbmsc).
pub const State = extern struct {
    lun: u8,
};

comptime {
    if (@sizeOf(Caps) != 20 or @offsetOf(Caps, "read_only") != 16) @compileError("Caps must match ra8_io_blockdev_caps_t");
    if (@sizeOf(Iface) != 5 * @sizeOf(usize)) @compileError("Iface must be five pointers");
    if (@sizeOf(Bd) != 2 * @sizeOf(usize)) @compileError("Bd must be two pointers");
    if (@sizeOf(State) != 1) @compileError("State must be one byte");
}

fn ra8_usb_hmsc_read10(lun: u8, lba: u32, count: u16, out: ?[*]u8) u16 {
    return io_hooks.usbmsc.read10(lun, lba, count, out);
}
fn ra8_usb_hmsc_write10(lun: u8, lba: u32, count: u16, inp: ?[*]const u8) u16 {
    return io_hooks.usbmsc.write10(lun, lba, count, inp);
}
fn ra8_usb_hmsc_read_capacity(lun: u8, bc: *u32, bs: *u32) u16 {
    return io_hooks.usbmsc.read_capacity(lun, bc, bs);
}
fn ra8_log_emit_error(t: [*:0]const u8, m: [*:0]const u8) void {
    io_hooks.log.emit_error(t, m);
}

fn nullPtr(message: [*:0]const u8) u16 {
    ra8_log_emit_error(tag, message);
    return err_null_ptr;
}

fn stateOf(ctx: ?*const anyopaque) ?*const State {
    return @ptrCast(ctx);
}

fn rangeWraps(lba: u32, count: u32) bool {
    return count > 0 and lba > std.math.maxInt(u32) - (count - 1);
}

fn read(ctx: ?*anyopaque, lba: u32, count: u32, buf: ?[*]u8) callconv(.c) u16 {
    const st = stateOf(ctx) orelse return nullPtr("ctx must not be nullptr");
    if (buf == null) return nullPtr("buf must not be nullptr");
    if (count > max_transfer_blocks or rangeWraps(lba, count)) return err_out_of_range;
    return ra8_usb_hmsc_read10(st.lun, lba, @intCast(count), buf);
}

fn write(ctx: ?*anyopaque, lba: u32, count: u32, buf: ?[*]const u8) callconv(.c) u16 {
    const st = stateOf(ctx) orelse return nullPtr("ctx must not be nullptr");
    if (buf == null) return nullPtr("buf must not be nullptr");
    if (count > max_transfer_blocks or rangeWraps(lba, count)) return err_out_of_range;
    return ra8_usb_hmsc_write10(st.lun, lba, @intCast(count), buf);
}

fn getCaps(ctx: ?*const anyopaque, out: ?*Caps) callconv(.c) u16 {
    const st = stateOf(ctx) orelse return nullPtr("ctx must not be nullptr");
    const o = out orelse return nullPtr("out must not be nullptr");
    var blocks: u32 = 0;
    var block_size: u32 = 0;
    const rc = ra8_usb_hmsc_read_capacity(st.lun, &blocks, &block_size);
    if (rc != ok) return rc;
    if (block_size != block_bytes) return err_not_supported;
    o.* = .{
        .block_count = blocks,
        .erase_unit_blocks = erase_unit_blocks,
        .program_size_bytes = block_bytes,
        .logical_block_bytes = @intCast(block_bytes),
        .erase_value = erase_value_zero,
        .must_erase_before_write = false,
        .read_only = false,
    };
    return ok;
}

pub const iface = Iface{ .read = &read, .write = &write, .erase = null, .get_caps = &getCaps, .sync = null };

pub fn ra8_io_blockdev_usbmsc_init(bd: ?*Bd, state: ?*State, lun: u8) u16 {
    const b = bd orelse return nullPtr("bd must not be nullptr");
    const s = state orelse return nullPtr("state must not be nullptr");
    if (lun > max_lun) return err_out_of_range;
    s.lun = lun;
    b.iface = &iface;
    b.ctx = s;
    return ok;
}
