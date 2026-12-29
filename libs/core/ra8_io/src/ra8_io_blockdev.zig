//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Exported ABI of `ra8_io_blockdev` (RA8FW-723): the block-device front end
//! that validates a bound device and dispatches to its backend vtable, plus
//! ra8_io_blockdev_as_fs_backend, which adapts a device to ra8_fs_backend_t.

const io_err = @import("err.zig");
const io_log = @import("log.zig");

const sdhi = @import("ra8_io_types.zig").blockdev;

const tag = "ra8_io_blockdev";

/// ra8_err_t values this unit returns (ra8_err).
pub const ok = sdhi.ok;
pub const err_not_supported: u16 = io_err.not_supported;
pub const err_not_initialized: u16 = io_err.not_initialized;
pub const err_out_of_range: u16 = io_err.out_of_range;
pub const err_null_ptr = sdhi.err_null_ptr;

pub const Caps = sdhi.Caps;
pub const Iface = sdhi.Iface;
pub const Device = sdhi.Device;

/// Mirror of ra8_fs_backend_t (ra8_fs_types).
pub const FsBackend = extern struct {
    read_block: ?*const fn (?*anyopaque, u64, u32, ?[*]u8) u16,
    write_block: ?*const fn (?*anyopaque, u64, u32, ?[*]const u8) u16,
    get_capacity: ?*const fn (?*anyopaque, ?*u64, ?*u32) u16,
    erase_blocks: ?*const fn (?*anyopaque, u64, u64) u16,
    ctx: ?*anyopaque,
};

comptime {
    if (@sizeOf(FsBackend) != 5 * @sizeOf(usize)) @compileError("fs backend is five pointers");
}

/// A null device or one with no bound vtable; neither is logged.
fn validate(bd: ?*const Device) ?u16 {
    const device = bd orelse return err_null_ptr;
    if (device.iface == null) return err_not_initialized;
    return null;
}

pub fn ra8_io_blockdev_read(bd: ?*const Device, lba: u32, count: u32, buf: ?[*]u8) u16 {
    if (validate(bd)) |rc| return rc;
    const dst = buf orelse return io_log.nullPtr(tag, "buf must not be nullptr");
    const op = bd.?.iface.?.read orelse return io_log.nullPtr(tag, "backend read op missing");
    return op(bd.?.ctx, lba, count, dst);
}

pub fn ra8_io_blockdev_write(bd: ?*const Device, lba: u32, count: u32, buf: ?[*]const u8) u16 {
    if (validate(bd)) |rc| return rc;
    const src = buf orelse return io_log.nullPtr(tag, "buf must not be nullptr");
    const op = bd.?.iface.?.write orelse return io_log.nullPtr(tag, "backend write op missing");
    return op(bd.?.ctx, lba, count, src);
}

pub fn ra8_io_blockdev_erase(bd: ?*const Device, lba: u32, count: u32) u16 {
    if (validate(bd)) |rc| return rc;
    const op = bd.?.iface.?.erase orelse return err_not_supported;
    return op(bd.?.ctx, lba, count);
}

pub fn ra8_io_blockdev_get_caps(bd: ?*const Device, out: ?*Caps) u16 {
    if (validate(bd)) |rc| return rc;
    const caps = out orelse return io_log.nullPtr(tag, "out must not be nullptr");
    const op = bd.?.iface.?.get_caps orelse return io_log.nullPtr(tag, "backend get_caps op missing");
    return op(bd.?.ctx, caps);
}

pub fn ra8_io_blockdev_sync(bd: ?*const Device) u16 {
    if (validate(bd)) |rc| return rc;
    const op = bd.?.iface.?.sync orelse return ok;
    return op(bd.?.ctx);
}

const ctx_null = "ctx (blockdev) must not be nullptr";
const u32_max: u64 = 0xFFFF_FFFF;

fn rangeOverflowsU32(lba: u64, count: u64) bool {
    if (lba > u32_max or count > u32_max) return true;
    return count > 0 and lba > u32_max - (count - 1);
}

fn fsRead(ctx: ?*anyopaque, lba: u64, count: u32, buf: ?[*]u8) u16 {
    const raw = ctx orelse return io_log.nullPtr(tag, ctx_null);
    const dst = buf orelse return io_log.nullPtr(tag, "buf must not be nullptr");
    // The io fabric addresses 32-bit LBAs; every backend it fronts does too.
    if (rangeOverflowsU32(lba, count)) return err_out_of_range;
    return ra8_io_blockdev_read(@ptrCast(@alignCast(raw)), @intCast(lba), count, dst);
}

fn fsWrite(ctx: ?*anyopaque, lba: u64, count: u32, buf: ?[*]const u8) u16 {
    const raw = ctx orelse return io_log.nullPtr(tag, ctx_null);
    const src = buf orelse return io_log.nullPtr(tag, "buf must not be nullptr");
    if (rangeOverflowsU32(lba, count)) return err_out_of_range;
    return ra8_io_blockdev_write(@ptrCast(@alignCast(raw)), @intCast(lba), count, src);
}

fn fsGetCapacity(ctx: ?*anyopaque, block_count: ?*u64, block_size: ?*u32) u16 {
    const raw = ctx orelse return io_log.nullPtr(tag, ctx_null);
    const n = block_count orelse return io_log.nullPtr(tag, "block_count must not be nullptr");
    const size = block_size orelse return io_log.nullPtr(tag, "block_size must not be nullptr");
    var caps = zeroCaps();
    const rc = ra8_io_blockdev_get_caps(@ptrCast(@alignCast(raw)), &caps);
    if (rc != ok) return rc;
    n.* = caps.block_count;
    size.* = caps.logical_block_bytes;
    return ok;
}

fn fsErase(ctx: ?*anyopaque, lba: u64, count: u64) u16 {
    const raw = ctx orelse return io_log.nullPtr(tag, ctx_null);
    const bd: *const Device = @ptrCast(@alignCast(raw));
    var caps = zeroCaps();
    const rc = ra8_io_blockdev_get_caps(bd, &caps);
    if (rc != ok) return rc;
    if (caps.erase_value != sdhi.erase_value_zero) return err_not_supported;
    if (rangeOverflowsU32(lba, count)) return err_out_of_range;
    return ra8_io_blockdev_erase(bd, @intCast(lba), @intCast(count));
}

fn zeroCaps() Caps {
    return .{
        .block_count = 0,
        .erase_unit_blocks = 0,
        .program_size_bytes = 0,
        .logical_block_bytes = 0,
        .erase_value = 0,
        .must_erase_before_write = false,
        .read_only = false,
    };
}

pub fn ra8_io_blockdev_as_fs_backend(bd: ?*const Device, out: ?*FsBackend) u16 {
    if (validate(bd)) |rc| return rc;
    const backend = out orelse return io_log.nullPtr(tag, "out must not be nullptr");
    backend.* = .{
        .read_block = fsRead,
        .write_block = fsWrite,
        .get_capacity = fsGetCapacity,
        .erase_blocks = fsErase,
        .ctx = @constCast(bd.?),
    };
    return ok;
}

test {
    _ = unit_tests;
}

const unit_tests = struct {
    //
    // The block-device front end (RA8FW-723) against a scripted backend:
    // validation order, logged null arguments, optional erase and sync, and the
    // ra8_fs_backend_t adapters with their 32-bit LBA and zero-erase checks.

    const std = @import("std");
    const io = @import("test_root.zig");
    const bd = io.blockdev;
    const log = io.log;

    const err_io: u16 = io_err.comm_error;

    var errors_logged: u32 = 0;
    var calls: u32 = 0;
    var last_lba: u32 = 0;
    var last_count: u32 = 0;
    var op_status: u16 = bd.ok;
    var caps_erase_value: u8 = 0;

    fn ut_ra8_log_emit_error(_: [*:0]const u8, _: [*:0]const u8) void {
        errors_logged += 1;
    }
    fn record(lba: u32, count: u32) u16 {
        calls += 1;
        last_lba = lba;
        last_count = count;
        return op_status;
    }
    fn opRead(_: ?*anyopaque, lba: u32, count: u32, buf: ?[*]u8) u16 {
        buf.?[0] = 0xA5;
        return record(lba, count);
    }
    fn opWrite(_: ?*anyopaque, lba: u32, count: u32, _: ?[*]const u8) u16 {
        return record(lba, count);
    }
    fn opErase(_: ?*anyopaque, lba: u32, count: u32) u16 {
        return record(lba, count);
    }
    fn opCaps(_: ?*const anyopaque, out: ?*bd.Caps) u16 {
        out.?.* = .{
            .block_count = 64,
            .erase_unit_blocks = 1,
            .program_size_bytes = 512,
            .logical_block_bytes = 512,
            .erase_value = caps_erase_value,
            .must_erase_before_write = false,
            .read_only = false,
        };
        return op_status;
    }
    fn opSync(_: ?*anyopaque) u16 {
        calls += 1;
        return op_status;
    }

    const full: bd.Iface = .{ .read = opRead, .write = opWrite, .erase = opErase, .get_caps = opCaps, .sync = opSync };
    const bare: bd.Iface = .{ .read = null, .write = null, .erase = null, .get_caps = null, .sync = null };

    const ut_ra8_io_blockdev_read = io.blockdev.ra8_io_blockdev_read;
    const ut_ra8_io_blockdev_write = io.blockdev.ra8_io_blockdev_write;
    const ut_ra8_io_blockdev_erase = io.blockdev.ra8_io_blockdev_erase;
    const ut_ra8_io_blockdev_get_caps = io.blockdev.ra8_io_blockdev_get_caps;
    const ut_ra8_io_blockdev_sync = io.blockdev.ra8_io_blockdev_sync;
    const ut_ra8_io_blockdev_as_fs_backend = io.blockdev.ra8_io_blockdev_as_fs_backend;

    fn reset() void {
        errors_logged = 0;
        calls = 0;
        last_lba = 0;
        last_count = 0;
        op_status = bd.ok;
        caps_erase_value = 0;
    }

    var full_dev: bd.Device = .{ .iface = &full, .ctx = null };
    var bare_dev: bd.Device = .{ .iface = &bare, .ctx = null };
    var unbound: bd.Device = .{ .iface = null, .ctx = null };
    var sector: [512]u8 = undefined;

    test "null and unbound devices are rejected without logging" {
        installTestHooks();
        reset();
        try std.testing.expectEqual(bd.err_null_ptr, ut_ra8_io_blockdev_read(null, 0, 1, &sector));
        try std.testing.expectEqual(bd.err_not_initialized, ut_ra8_io_blockdev_write(&unbound, 0, 1, &sector));
        try std.testing.expectEqual(bd.err_not_initialized, ut_ra8_io_blockdev_erase(&unbound, 0, 1));
        try std.testing.expectEqual(bd.err_null_ptr, ut_ra8_io_blockdev_sync(null));
        try std.testing.expectEqual(bd.err_not_initialized, ut_ra8_io_blockdev_as_fs_backend(&unbound, null));
        try std.testing.expectEqual(@as(u32, 0), errors_logged);
    }

    test "read, write and erase dispatch with lba, count and status" {
        installTestHooks();
        reset();
        op_status = err_io;
        try std.testing.expectEqual(err_io, ut_ra8_io_blockdev_read(&full_dev, 7, 2, &sector));
        try std.testing.expectEqual(@as(u8, 0xA5), sector[0]);
        try std.testing.expectEqual(err_io, ut_ra8_io_blockdev_write(&full_dev, 9, 3, &sector));
        try std.testing.expectEqual(err_io, ut_ra8_io_blockdev_erase(&full_dev, 11, 4));
        try std.testing.expectEqual(@as(u32, 3), calls);
        try std.testing.expectEqual(@as(u32, 11), last_lba);
        try std.testing.expectEqual(@as(u32, 4), last_count);
    }

    test "null buffers, caps out and missing ops log and return null_ptr" {
        installTestHooks();
        reset();
        try std.testing.expectEqual(bd.err_null_ptr, ut_ra8_io_blockdev_read(&full_dev, 0, 1, null));
        try std.testing.expectEqual(bd.err_null_ptr, ut_ra8_io_blockdev_write(&full_dev, 0, 1, null));
        try std.testing.expectEqual(bd.err_null_ptr, ut_ra8_io_blockdev_get_caps(&full_dev, null));
        try std.testing.expectEqual(bd.err_null_ptr, ut_ra8_io_blockdev_read(&bare_dev, 0, 1, &sector));
        try std.testing.expectEqual(bd.err_null_ptr, ut_ra8_io_blockdev_write(&bare_dev, 0, 1, &sector));
        var caps: bd.Caps = undefined;
        try std.testing.expectEqual(bd.err_null_ptr, ut_ra8_io_blockdev_get_caps(&bare_dev, &caps));
        try std.testing.expectEqual(@as(u32, 6), errors_logged);
        try std.testing.expectEqual(@as(u32, 0), calls);
    }

    test "missing erase is not_supported and missing sync is ok" {
        installTestHooks();
        reset();
        try std.testing.expectEqual(bd.err_not_supported, ut_ra8_io_blockdev_erase(&bare_dev, 0, 1));
        try std.testing.expectEqual(bd.ok, ut_ra8_io_blockdev_sync(&bare_dev));
        op_status = err_io;
        try std.testing.expectEqual(err_io, ut_ra8_io_blockdev_sync(&full_dev));
        try std.testing.expectEqual(@as(u32, 1), calls);
        try std.testing.expectEqual(@as(u32, 0), errors_logged);
    }

    fn adapter() !bd.FsBackend {
        var fs: bd.FsBackend = undefined;
        try std.testing.expectEqual(bd.ok, ut_ra8_io_blockdev_as_fs_backend(&full_dev, &fs));
        try std.testing.expect(fs.ctx == @as(?*anyopaque, @ptrCast(&full_dev)));
        return fs;
    }

    test "as_fs_backend logs a null out" {
        installTestHooks();
        reset();
        try std.testing.expectEqual(bd.err_null_ptr, ut_ra8_io_blockdev_as_fs_backend(&full_dev, null));
        try std.testing.expectEqual(@as(u32, 1), errors_logged);
    }

    test "fs read and write forward 32-bit lbas and reject larger ones" {
        installTestHooks();
        reset();
        const fs = try adapter();
        try std.testing.expectEqual(bd.ok, fs.read_block.?(fs.ctx, 5, 1, &sector));
        try std.testing.expectEqual(bd.ok, fs.write_block.?(fs.ctx, 0xFFFF_FFFF, 1, &sector));
        try std.testing.expectEqual(@as(u32, 0xFFFF_FFFF), last_lba);
        try std.testing.expectEqual(bd.err_out_of_range, fs.read_block.?(fs.ctx, 1 << 32, 1, &sector));
        try std.testing.expectEqual(bd.err_out_of_range, fs.write_block.?(fs.ctx, 1 << 32, 1, &sector));
        try std.testing.expectEqual(@as(u32, 2), calls);
        try std.testing.expectEqual(bd.err_null_ptr, fs.read_block.?(null, 0, 1, &sector));
        try std.testing.expectEqual(bd.err_null_ptr, fs.write_block.?(fs.ctx, 0, 1, null));
        try std.testing.expectEqual(@as(u32, 2), errors_logged);
    }

    test "fs capacity reports block count and size or the caps error" {
        installTestHooks();
        reset();
        const fs = try adapter();
        var n: u64 = 0;
        var size: u32 = 0;
        try std.testing.expectEqual(bd.ok, fs.get_capacity.?(fs.ctx, &n, &size));
        try std.testing.expectEqual(@as(u64, 64), n);
        try std.testing.expectEqual(@as(u32, 512), size);
        op_status = err_io;
        try std.testing.expectEqual(err_io, fs.get_capacity.?(fs.ctx, &n, &size));
        try std.testing.expectEqual(bd.err_null_ptr, fs.get_capacity.?(fs.ctx, null, &size));
        try std.testing.expectEqual(bd.err_null_ptr, fs.get_capacity.?(fs.ctx, &n, null));
        try std.testing.expectEqual(@as(u32, 2), errors_logged);
    }

    test "fs erase needs a zero-erase device and 32-bit ranges" {
        installTestHooks();
        reset();
        const fs = try adapter();
        try std.testing.expectEqual(bd.ok, fs.erase_blocks.?(fs.ctx, 3, 2));
        try std.testing.expectEqual(@as(u32, 3), last_lba);
        try std.testing.expectEqual(@as(u32, 2), last_count);
        try std.testing.expectEqual(bd.err_out_of_range, fs.erase_blocks.?(fs.ctx, 1 << 32, 1));
        try std.testing.expectEqual(bd.err_out_of_range, fs.erase_blocks.?(fs.ctx, 0, 1 << 32));
        caps_erase_value = 0xFF;
        try std.testing.expectEqual(bd.err_not_supported, fs.erase_blocks.?(fs.ctx, 0, 1));
        try std.testing.expectEqual(@as(u32, 1), calls);
    }

    test "fs adapters reject 32-bit LBA + count wraparound" {
        installTestHooks();
        reset();
        const fs = try adapter();
        try std.testing.expectEqual(bd.err_out_of_range, fs.read_block.?(fs.ctx, 0xFFFF_FFFF, 2, &sector));
        try std.testing.expectEqual(bd.err_out_of_range, fs.write_block.?(fs.ctx, 0xFFFF_FFFF, 2, &sector));
        try std.testing.expectEqual(bd.err_out_of_range, fs.erase_blocks.?(fs.ctx, 0xFFFF_FFFF, 2));
        try std.testing.expectEqual(@as(u32, 0), calls);
    }

    // The archive root also emits the log unit; satisfy its imports.
    fn ra8_log_set_byte_sink(_: ?log.ByteSink, _: ?*anyopaque) void {}

    fn installTestHooks() void {
        io.hooks.log.emit_error = ut_ra8_log_emit_error;
        io.hooks.log.set_byte_sink = ra8_log_set_byte_sink;
    }
};
