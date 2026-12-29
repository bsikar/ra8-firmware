//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Exported ABI of `ra8_io_blockdev_usbmsc` (RA8FW-717): a USB host mass-storage
//! logical unit as an ra8_io block device. read/write forward to the
//! ra8_usb_hmsc READ(10)/WRITE(10) commands for the bound LUN, get_caps reads
//! READ CAPACITY(10).

const io_hooks = @import("io_hooks.zig");
const io_err = @import("err.zig");
const io_log = @import("log.zig");
const std = @import("std");

const tag = "ra8_io_blockdev_usbmsc";

/// ra8_err_t values this unit returns (ra8_err).
pub const ok: u16 = io_err.ok;
pub const err_not_supported: u16 = io_err.not_supported;
pub const err_out_of_range: u16 = io_err.out_of_range;
pub const err_null_ptr: u16 = io_err.null_ptr;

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

fn stateOf(ctx: ?*const anyopaque) ?*const State {
    return @ptrCast(ctx);
}

fn rangeWraps(lba: u32, count: u32) bool {
    return count > 0 and lba > std.math.maxInt(u32) - (count - 1);
}

fn read(ctx: ?*anyopaque, lba: u32, count: u32, buf: ?[*]u8) u16 {
    const st = stateOf(ctx) orelse return io_log.nullPtr(tag, "ctx must not be nullptr");
    if (buf == null) return io_log.nullPtr(tag, "buf must not be nullptr");
    if (count > max_transfer_blocks or rangeWraps(lba, count)) return err_out_of_range;
    return ra8_usb_hmsc_read10(st.lun, lba, @intCast(count), buf);
}

fn write(ctx: ?*anyopaque, lba: u32, count: u32, buf: ?[*]const u8) u16 {
    const st = stateOf(ctx) orelse return io_log.nullPtr(tag, "ctx must not be nullptr");
    if (buf == null) return io_log.nullPtr(tag, "buf must not be nullptr");
    if (count > max_transfer_blocks or rangeWraps(lba, count)) return err_out_of_range;
    return ra8_usb_hmsc_write10(st.lun, lba, @intCast(count), buf);
}

fn getCaps(ctx: ?*const anyopaque, out: ?*Caps) u16 {
    const st = stateOf(ctx) orelse return io_log.nullPtr(tag, "ctx must not be nullptr");
    const o = out orelse return io_log.nullPtr(tag, "out must not be nullptr");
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
    const b = bd orelse return io_log.nullPtr(tag, "bd must not be nullptr");
    const s = state orelse return io_log.nullPtr(tag, "state must not be nullptr");
    if (lun > max_lun) return err_out_of_range;
    s.lun = lun;
    b.iface = &iface;
    b.ctx = s;
    return ok;
}

test {
    _ = unit_tests;
}

const unit_tests = struct {
    //
    // The USB MSC block device (RA8FW-717) against a fake ra8_usb_hmsc driver:
    // init validation, the transfer ceiling, LUN routing, and READ CAPACITY.

    const io = @import("test_root.zig");
    const usbmsc = io.blockdev_usbmsc;
    const ut_Bd = usbmsc.Bd;
    const ut_Caps = usbmsc.Caps;
    const ut_State = usbmsc.State;

    const err_timeout: u16 = io_err.no_data;

    var errors_logged: u32 = 0;
    var calls: u32 = 0;
    var last_lun: u8 = 0xFF;
    var last_lba: u32 = 0;
    var last_count: u16 = 0;
    var result: u16 = 0;
    var capacity_blocks: u32 = 0;
    var capacity_block_size: u32 = 512;

    fn ut_ra8_log_emit_error(_: [*:0]const u8, _: [*:0]const u8) void {
        errors_logged += 1;
    }

    fn ut_ra8_usb_hmsc_read10(lun: u8, lba: u32, count: u16, _: ?[*]u8) u16 {
        calls += 1;
        last_lun = lun;
        last_lba = lba;
        last_count = count;
        return result;
    }

    fn ut_ra8_usb_hmsc_write10(lun: u8, lba: u32, count: u16, _: ?[*]const u8) u16 {
        calls += 1;
        last_lun = lun;
        last_lba = lba;
        last_count = count;
        return result;
    }

    fn ut_ra8_usb_hmsc_read_capacity(lun: u8, block_count: *u32, block_size: *u32) u16 {
        calls += 1;
        last_lun = lun;
        if (result != 0) return result;
        block_count.* = capacity_blocks;
        block_size.* = capacity_block_size;
        return 0;
    }

    // The other units in the same archive need these to link; unused here.
    fn ra8_log_set_byte_sink(_: ?io.log.ByteSink, _: ?*anyopaque) void {}
    const ut_ra8_io_blockdev_usbmsc_init = io.blockdev_usbmsc.ra8_io_blockdev_usbmsc_init;

    fn reset() void {
        errors_logged = 0;
        calls = 0;
        last_lun = 0xFF;
        result = 0;
        capacity_blocks = 0;
        capacity_block_size = 512;
    }

    fn bound(bd: *ut_Bd, st: *ut_State, lun: u8) !void {
        try std.testing.expectEqual(usbmsc.ok, ut_ra8_io_blockdev_usbmsc_init(bd, st, lun));
    }

    test "init rejects a null handle or state, logging each" {
        installTestHooks();
        reset();
        var bd: ut_Bd = .{ .iface = null, .ctx = null };
        var st: ut_State = .{ .lun = 0 };
        try std.testing.expectEqual(usbmsc.err_null_ptr, ut_ra8_io_blockdev_usbmsc_init(null, &st, 0));
        try std.testing.expectEqual(usbmsc.err_null_ptr, ut_ra8_io_blockdev_usbmsc_init(&bd, null, 0));
        try std.testing.expectEqual(@as(u32, 2), errors_logged);
        try std.testing.expect(bd.iface == null);
    }

    test "init accepts LUN 0 through max_lun and rejects the next" {
        installTestHooks();
        reset();
        var bd: ut_Bd = .{ .iface = null, .ctx = null };
        var st: ut_State = .{ .lun = 0 };
        try std.testing.expectEqual(usbmsc.err_out_of_range, ut_ra8_io_blockdev_usbmsc_init(&bd, &st, usbmsc.max_lun + 1));
        try std.testing.expect(bd.iface == null);
        try bound(&bd, &st, usbmsc.max_lun);
        try std.testing.expectEqual(usbmsc.max_lun, st.lun);
        try std.testing.expect(bd.iface == &usbmsc.iface);
        try std.testing.expect(bd.ctx == @as(?*anyopaque, &st));
        try std.testing.expect(usbmsc.iface.erase == null);
        try std.testing.expect(usbmsc.iface.sync == null);
    }

    test "read and write go to the bound LUN with the block count" {
        installTestHooks();
        reset();
        var bd: ut_Bd = undefined;
        var st: ut_State = undefined;
        try bound(&bd, &st, 2);
        var buf: [512]u8 = @splat(0);
        try std.testing.expectEqual(usbmsc.ok, bd.iface.?.read.?(bd.ctx, 77, 1, &buf));
        try std.testing.expectEqual(@as(u8, 2), last_lun);
        try std.testing.expectEqual(@as(u32, 77), last_lba);
        try std.testing.expectEqual(@as(u16, 1), last_count);
        try std.testing.expectEqual(usbmsc.ok, bd.iface.?.write.?(bd.ctx, 9, 65535, &buf));
        try std.testing.expectEqual(@as(u16, 65535), last_count);
        try std.testing.expectEqual(@as(u32, 2), calls);
    }

    test "a transfer past the READ(10)/WRITE(10) ceiling is out of range" {
        installTestHooks();
        reset();
        var bd: ut_Bd = undefined;
        var st: ut_State = undefined;
        try bound(&bd, &st, 0);
        var buf: [512]u8 = @splat(0);
        try std.testing.expectEqual(usbmsc.err_out_of_range, bd.iface.?.read.?(bd.ctx, 0, 65536, &buf));
        try std.testing.expectEqual(usbmsc.err_out_of_range, bd.iface.?.write.?(bd.ctx, 0, 65536, &buf));
        try std.testing.expectEqual(@as(u32, 0), calls);
    }

    test "null ctx or buffer is logged and reported before the driver" {
        installTestHooks();
        reset();
        var bd: ut_Bd = undefined;
        var st: ut_State = undefined;
        try bound(&bd, &st, 0);
        var buf: [512]u8 = @splat(0);
        var caps: ut_Caps = undefined;
        try std.testing.expectEqual(usbmsc.err_null_ptr, bd.iface.?.read.?(null, 0, 1, &buf));
        try std.testing.expectEqual(usbmsc.err_null_ptr, bd.iface.?.read.?(bd.ctx, 0, 1, null));
        try std.testing.expectEqual(usbmsc.err_null_ptr, bd.iface.?.write.?(null, 0, 1, &buf));
        try std.testing.expectEqual(usbmsc.err_null_ptr, bd.iface.?.write.?(bd.ctx, 0, 1, null));
        try std.testing.expectEqual(usbmsc.err_null_ptr, bd.iface.?.get_caps.?(null, &caps));
        try std.testing.expectEqual(usbmsc.err_null_ptr, bd.iface.?.get_caps.?(bd.ctx, null));
        try std.testing.expectEqual(@as(u32, 6), errors_logged);
        try std.testing.expectEqual(@as(u32, 0), calls);
    }

    test "a driver error passes straight back" {
        installTestHooks();
        reset();
        var bd: ut_Bd = undefined;
        var st: ut_State = undefined;
        try bound(&bd, &st, 1);
        var buf: [512]u8 = @splat(0);
        var caps: ut_Caps = undefined;
        result = err_timeout;
        try std.testing.expectEqual(err_timeout, bd.iface.?.read.?(bd.ctx, 0, 1, &buf));
        try std.testing.expectEqual(err_timeout, bd.iface.?.write.?(bd.ctx, 0, 1, &buf));
        try std.testing.expectEqual(err_timeout, bd.iface.?.get_caps.?(bd.ctx, &caps));
    }

    test "get_caps reports 512-byte writable blocks and rejects other sizes" {
        installTestHooks();
        reset();
        var bd: ut_Bd = undefined;
        var st: ut_State = undefined;
        try bound(&bd, &st, 3);
        var caps: ut_Caps = undefined;
        capacity_blocks = 7_812_500;
        try std.testing.expectEqual(usbmsc.ok, bd.iface.?.get_caps.?(bd.ctx, &caps));
        try std.testing.expectEqual(@as(u8, 3), last_lun);
        try std.testing.expectEqual(@as(u32, 7_812_500), caps.block_count);
        try std.testing.expectEqual(@as(u32, 1), caps.erase_unit_blocks);
        try std.testing.expectEqual(@as(u32, 512), caps.program_size_bytes);
        try std.testing.expectEqual(@as(u16, 512), caps.logical_block_bytes);
        try std.testing.expectEqual(@as(u8, 0), caps.erase_value);
        try std.testing.expect(!caps.must_erase_before_write);
        try std.testing.expect(!caps.read_only);
        capacity_block_size = 4096;
        try std.testing.expectEqual(usbmsc.err_not_supported, bd.iface.?.get_caps.?(bd.ctx, &caps));
    }

    test "read and write reject 32-bit LBA + count wraparound" {
        installTestHooks();
        reset();
        var bd: ut_Bd = undefined;
        var st: ut_State = undefined;
        try bound(&bd, &st, 0);
        var buf: [512]u8 = @splat(0);
        try std.testing.expectEqual(usbmsc.err_out_of_range, bd.iface.?.read.?(bd.ctx, 0xFFFF_FFFF, 2, &buf));
        try std.testing.expectEqual(usbmsc.err_out_of_range, bd.iface.?.write.?(bd.ctx, 0xFFFF_FFFF, 2, &buf));
        try std.testing.expectEqual(@as(u32, 0), calls);
    }

    fn installTestHooks() void {
        io.hooks.log.emit_error = ut_ra8_log_emit_error;
        io.hooks.usbmsc.read10 = ut_ra8_usb_hmsc_read10;
        io.hooks.usbmsc.write10 = ut_ra8_usb_hmsc_write10;
        io.hooks.usbmsc.read_capacity = ut_ra8_usb_hmsc_read_capacity;
        io.hooks.log.set_byte_sink = ra8_log_set_byte_sink;
    }
};
