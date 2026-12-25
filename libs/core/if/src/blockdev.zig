//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Portable LBA block-device seam (`ra8_io_blockdev_t`, `ra8_io_blockdev_iface`,
//! `ra8_io_blockdev_caps_t`). Centralized here in `libs/core/if` so portable
//! layers such as `fw_ftl` depend only on `libs/core/if`.

const std = @import("std");

pub const block_bytes: u16 = 512;
pub const erase_value_zero: u8 = 0x00;
pub const erase_value_ones: u8 = 0xFF;

pub const err_ok: u16 = 0;
pub const err_not_supported: u16 = 0x107;
pub const err_not_initialized: u16 = 0x10F;
pub const err_null_ptr: u16 = 0x504;

/// ABI layout of `ra8_io_blockdev_caps_t`.
pub const Caps = extern struct {
    block_count: u32 = 0,
    erase_unit_blocks: u32 = 0,
    program_size_bytes: u32 = 0,
    logical_block_bytes: u16 = 0,
    erase_value: u8 = 0,
    must_erase_before_write: bool = false,
    read_only: bool = false,
};

pub const ReadFn = *const fn (ctx: ?*anyopaque, lba: u32, count: u32, buf: ?[*]u8) callconv(.c) u16;
pub const WriteFn = *const fn (ctx: ?*anyopaque, lba: u32, count: u32, buf: ?[*]const u8) callconv(.c) u16;
pub const EraseFn = *const fn (ctx: ?*anyopaque, lba: u32, count: u32) callconv(.c) u16;
pub const GetCapsFn = *const fn (ctx: ?*const anyopaque, out: ?*Caps) callconv(.c) u16;
pub const SyncFn = *const fn (ctx: ?*anyopaque) callconv(.c) u16;

/// ABI layout of `struct ra8_io_blockdev_iface`.
pub const Iface = extern struct {
    read: ?ReadFn = null,
    write: ?WriteFn = null,
    erase: ?EraseFn = null,
    get_caps: ?GetCapsFn = null,
    sync: ?SyncFn = null,
};

/// ABI layout of `ra8_io_blockdev_t`.
pub const Device = extern struct {
    iface: ?*const Iface = null,
    ctx: ?*anyopaque = null,
};

comptime {
    std.debug.assert(@offsetOf(Device, "ctx") == @sizeOf(usize));
    std.debug.assert(@sizeOf(Device) == 2 * @sizeOf(usize));
    std.debug.assert(@sizeOf(Iface) == 5 * @sizeOf(usize));
}

fn boundIface(bd: ?*const Device) union(enum) { iface: *const Iface, err: u16 } {
    const dev = bd orelse return .{ .err = err_null_ptr };
    const vtable = dev.iface orelse return .{ .err = err_not_initialized };
    return .{ .iface = vtable };
}

pub fn read(bd: ?*const Device, lba: u32, count: u32, buf: ?[*]u8) u16 {
    const vtable = switch (boundIface(bd)) {
        .iface => |i| i,
        .err => |e| return e,
    };
    const dst = buf orelse return err_null_ptr;
    const op = vtable.read orelse return err_null_ptr;
    return op(bd.?.ctx, lba, count, dst);
}

pub fn write(bd: ?*const Device, lba: u32, count: u32, buf: ?[*]const u8) u16 {
    const vtable = switch (boundIface(bd)) {
        .iface => |i| i,
        .err => |e| return e,
    };
    const src = buf orelse return err_null_ptr;
    const op = vtable.write orelse return err_null_ptr;
    return op(bd.?.ctx, lba, count, src);
}

pub fn erase(bd: ?*const Device, lba: u32, count: u32) u16 {
    const vtable = switch (boundIface(bd)) {
        .iface => |i| i,
        .err => |e| return e,
    };
    const op = vtable.erase orelse return err_not_supported;
    return op(bd.?.ctx, lba, count);
}

pub fn getCaps(bd: ?*const Device, out: ?*Caps) u16 {
    const vtable = switch (boundIface(bd)) {
        .iface => |i| i,
        .err => |e| return e,
    };
    const caps = out orelse return err_null_ptr;
    const op = vtable.get_caps orelse return err_null_ptr;
    return op(bd.?.ctx, caps);
}

pub fn sync(bd: ?*const Device) u16 {
    const vtable = switch (boundIface(bd)) {
        .iface => |i| i,
        .err => |e| return e,
    };
    const op = vtable.sync orelse return err_ok;
    return op(bd.?.ctx);
}

test "if blockdev ABI constants and default-null vtable layout" {
    const testing = std.testing;
    try testing.expectEqual(@as(u16, 512), block_bytes);
    try testing.expectEqual(@as(u16, 0), err_ok);
    try testing.expectEqual(@as(u16, 0x504), err_null_ptr);
    const iface: Iface = .{};
    try testing.expectEqual(@as(?ReadFn, null), iface.read);
    try testing.expectEqual(@as(?WriteFn, null), iface.write);
    const dev: Device = .{};
    try testing.expectEqual(@as(?*const Iface, null), dev.iface);
}
