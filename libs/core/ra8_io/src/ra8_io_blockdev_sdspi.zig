//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Exported ABI of `ra8_io_blockdev_sdspi` (RA8FW-718): an SD card in SPI mode
//! as a block device. The vtable forwards read, write, erase and capacity
//! to ra8_sdmmc_spi_*; there is no write buffering, so sync stays null.
//! The caps/iface/device mirrors are the SDHI unit's (RA8FW-715). Replaces
//! ra8_io_blockdev_sdspi, which is deleted.

const io_hooks = @import("io_hooks.zig");
const sdhi = @import("ra8_io_types.zig").blockdev;

const tag = "ra8_io_blockdev_sdspi";

pub const ok = sdhi.ok;
pub const err_null_ptr = sdhi.err_null_ptr;
pub const Caps = sdhi.Caps;
pub const Iface = sdhi.Iface;
pub const Device = sdhi.Device;

fn ra8_sdmmc_spi_read_blocks(lba: u32, buf: [*]u8, count: u32) u16 {
    return io_hooks.sdspi.read_blocks(lba, buf, count);
}
fn ra8_sdmmc_spi_write_blocks(lba: u32, buf: [*]const u8, count: u32) u16 {
    return io_hooks.sdspi.write_blocks(lba, buf, count);
}
fn ra8_sdmmc_spi_erase_blocks(lba: u32, count: u32) u16 {
    return io_hooks.sdspi.erase_blocks(lba, count);
}
fn ra8_sdmmc_spi_get_capacity(out_blocks: *u32) u16 {
    return io_hooks.sdspi.get_capacity(out_blocks);
}
fn ra8_log_emit_error(t: [*:0]const u8, m: [*:0]const u8) void {
    io_hooks.log.emit_error(t, m);
}
fn ra8_log_emit_error_val(t: [*:0]const u8, m: [*:0]const u8, v: u32) void {
    io_hooks.log.emit_error_val(t, m, v);
}

fn read(_: ?*anyopaque, lba: u32, count: u32, buf: ?[*]u8) u16 {
    const dst = buf orelse {
        ra8_log_emit_error(tag, "buf must not be nullptr");
        return err_null_ptr;
    };
    return ra8_sdmmc_spi_read_blocks(lba, dst, count);
}

fn write(_: ?*anyopaque, lba: u32, count: u32, buf: ?[*]const u8) u16 {
    const src = buf orelse {
        ra8_log_emit_error(tag, "buf must not be nullptr");
        return err_null_ptr;
    };
    return ra8_sdmmc_spi_write_blocks(lba, src, count);
}

fn erase(_: ?*anyopaque, lba: u32, count: u32) u16 {
    return ra8_sdmmc_spi_erase_blocks(lba, count);
}

fn getCaps(_: ?*const anyopaque, out: ?*Caps) u16 {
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

pub fn ra8_io_blockdev_sdspi_init(bd: ?*Device) u16 {
    const device = bd orelse {
        ra8_log_emit_error(tag, "bd must not be nullptr");
        return err_null_ptr;
    };
    device.* = .{ .iface = &iface, .ctx = null };
    return ok;
}

test {
    _ = unit_tests;
}

const unit_tests = struct {
    //
    // ra8_io_blockdev_sdspi_init and its vtable against fake ra8_sdmmc_spi and
    // ra8_log entry points (RA8FW-718).

    const std = @import("std");
    const io = @import("test_root.zig");
    const sdspi = io.blockdev_sdspi;
    const log = io.log;

    const err_io: u16 = 0x10A;

    var read_calls: u32 = 0;
    var write_calls: u32 = 0;
    var erase_calls: u32 = 0;
    var cap_calls: u32 = 0;
    var last_lba: u32 = 0;
    var last_count: u32 = 0;
    var last_buf: usize = 0;
    var io_status: u16 = sdspi.ok;
    var capacity: u32 = 0;
    var errors_logged: u32 = 0;
    var error_value: u32 = 0;

    fn ut_ra8_sdmmc_spi_read_blocks(lba: u32, buf: [*]u8, count: u32) u16 {
        read_calls += 1;
        last_lba = lba;
        last_count = count;
        last_buf = @intFromPtr(buf);
        return io_status;
    }

    fn ut_ra8_sdmmc_spi_write_blocks(lba: u32, buf: [*]const u8, count: u32) u16 {
        write_calls += 1;
        last_lba = lba;
        last_count = count;
        last_buf = @intFromPtr(buf);
        return io_status;
    }

    fn ut_ra8_sdmmc_spi_erase_blocks(lba: u32, count: u32) u16 {
        erase_calls += 1;
        last_lba = lba;
        last_count = count;
        return io_status;
    }

    fn ut_ra8_sdmmc_spi_get_capacity(out_blocks: *u32) u16 {
        cap_calls += 1;
        if (io_status == sdspi.ok) out_blocks.* = capacity;
        return io_status;
    }

    fn ut_ra8_log_emit_error(_: [*:0]const u8, _: [*:0]const u8) void {
        errors_logged += 1;
    }

    // The archive root also emits the log unit; satisfy its imports.
    fn ra8_log_set_byte_sink(_: ?log.ByteSink, _: ?*anyopaque) void {}

    fn ut_ra8_log_emit_error_val(_: [*:0]const u8, _: [*:0]const u8, value: u32) void {
        error_value = value;
    }

    const ut_ra8_io_blockdev_sdspi_init = io.blockdev_sdspi.ra8_io_blockdev_sdspi_init;

    var block: [512]u8 = undefined;

    fn reset() void {
        read_calls = 0;
        write_calls = 0;
        cap_calls = 0;
        last_lba = 0;
        last_count = 0;
        last_buf = 0;
        io_status = sdspi.ok;
        capacity = 0;
        errors_logged = 0;
        error_value = 0;
        erase_calls = 0;
    }

    fn bound() !*const sdspi.Iface {
        var device: sdspi.Device = .{ .iface = null, .ctx = @ptrFromInt(0x1000) };
        try std.testing.expectEqual(sdspi.ok, ut_ra8_io_blockdev_sdspi_init(&device));
        try std.testing.expectEqual(@as(?*anyopaque, null), device.ctx);
        return device.iface.?;
    }

    test "null bd logs and returns null_ptr" {
        installTestHooks();
        reset();
        try std.testing.expectEqual(sdspi.err_null_ptr, ut_ra8_io_blockdev_sdspi_init(null));
        try std.testing.expectEqual(@as(u32, 1), errors_logged);
    }

    test "init binds read, write, erase and caps with no sync" {
        installTestHooks();
        reset();
        const vt = try bound();
        try std.testing.expect(vt.read != null and vt.write != null and vt.get_caps != null);
        try std.testing.expect(vt.erase != null and vt.sync == null);
        try std.testing.expectEqual(@as(u32, 0), errors_logged);
    }

    test "read forwards lba, buffer and count and passes the status through" {
        installTestHooks();
        reset();
        const vt = try bound();
        try std.testing.expectEqual(sdspi.ok, vt.read.?(null, 7, 3, &block));
        try std.testing.expectEqual(@as(u32, 7), last_lba);
        try std.testing.expectEqual(@as(u32, 3), last_count);
        try std.testing.expectEqual(@intFromPtr(&block), last_buf);
        io_status = err_io;
        try std.testing.expectEqual(err_io, vt.read.?(null, 0, 1, &block));
    }

    test "write forwards lba, buffer and count and passes the status through" {
        installTestHooks();
        reset();
        const vt = try bound();
        try std.testing.expectEqual(sdspi.ok, vt.write.?(null, 9, 2, &block));
        try std.testing.expectEqual(@as(u32, 1), write_calls);
        try std.testing.expectEqual(@as(u32, 9), last_lba);
        try std.testing.expectEqual(@as(u32, 2), last_count);
        io_status = err_io;
        try std.testing.expectEqual(err_io, vt.write.?(null, 0, 1, &block));
    }

    test "null buffers log and never reach the card" {
        installTestHooks();
        reset();
        const vt = try bound();
        try std.testing.expectEqual(sdspi.err_null_ptr, vt.read.?(null, 0, 1, null));
        try std.testing.expectEqual(sdspi.err_null_ptr, vt.write.?(null, 0, 1, null));
        try std.testing.expectEqual(@as(u32, 2), errors_logged);
        try std.testing.expectEqual(@as(u32, 0), read_calls + write_calls);
    }

    test "caps report the card capacity as 512-byte, zero-erase, writable media" {
        installTestHooks();
        reset();
        const vt = try bound();
        capacity = 0x00EE_0000;
        var caps: sdspi.Caps = undefined;
        try std.testing.expectEqual(sdspi.ok, vt.get_caps.?(null, &caps));
        try std.testing.expectEqual(@as(u32, 0x00EE_0000), caps.block_count);
        try std.testing.expectEqual(@as(u32, 1), caps.erase_unit_blocks);
        try std.testing.expectEqual(@as(u32, 512), caps.program_size_bytes);
        try std.testing.expectEqual(@as(u16, 512), caps.logical_block_bytes);
        try std.testing.expectEqual(@as(u8, 0), caps.erase_value);
        try std.testing.expect(!caps.must_erase_before_write and !caps.read_only);
    }

    test "erase forwards lba and count and passes the status through" {
        installTestHooks();
        reset();
        const vt = try bound();
        try std.testing.expectEqual(sdspi.ok, vt.erase.?(null, 11, 4));
        try std.testing.expectEqual(@as(u32, 1), erase_calls);
        try std.testing.expectEqual(@as(u32, 11), last_lba);
        try std.testing.expectEqual(@as(u32, 4), last_count);
        io_status = err_io;
        try std.testing.expectEqual(err_io, vt.erase.?(null, 0, 1));
    }

    test "caps pass a capacity failure through and reject a null out" {
        installTestHooks();
        reset();
        const vt = try bound();
        var caps: sdspi.Caps = sdspi.Caps{};
        io_status = err_io;
        try std.testing.expectEqual(err_io, vt.get_caps.?(null, &caps));
        try std.testing.expectEqual(@as(u32, 0), caps.block_count);
        try std.testing.expectEqual(@as(u32, 1), errors_logged);
        try std.testing.expectEqual(@as(u32, 0x10A), error_value);
        try std.testing.expectEqual(sdspi.err_null_ptr, vt.get_caps.?(null, null));
        try std.testing.expectEqual(@as(u32, 1), cap_calls);
    }

    fn installTestHooks() void {
        io.hooks.sdspi.read_blocks = ut_ra8_sdmmc_spi_read_blocks;
        io.hooks.sdspi.write_blocks = ut_ra8_sdmmc_spi_write_blocks;
        io.hooks.sdspi.erase_blocks = ut_ra8_sdmmc_spi_erase_blocks;
        io.hooks.sdspi.get_capacity = ut_ra8_sdmmc_spi_get_capacity;
        io.hooks.log.emit_error = ut_ra8_log_emit_error;
        io.hooks.log.set_byte_sink = ra8_log_set_byte_sink;
        io.hooks.log.emit_error_val = ut_ra8_log_emit_error_val;
    }
};
