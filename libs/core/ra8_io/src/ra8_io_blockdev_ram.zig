//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Exported ABI of `ra8_io_blockdev_ram` (RA8FW-722): a caller-owned RAM buffer
//! as a block device. Read, write and erase are bounds-checked memcpy and
//! memset over 512-byte blocks; a read-only device rejects write and erase.
//! There is no write buffering, so sync stays null. Replaces
//! ra8_io_blockdev_ram, which is deleted.
const io_hooks = @import("io_hooks.zig");
const std = @import("std");

const sdhi = @import("ra8_io_types.zig").blockdev;

const tag = "ra8_io_blockdev_ram";

/// ra8_err_t values this unit returns (ra8_err).
pub const ok = sdhi.ok;
pub const err_invalid_size: u16 = 0x105;
pub const err_not_supported: u16 = 0x107;
pub const err_out_of_range: u16 = 0x208;
pub const err_null_ptr = sdhi.err_null_ptr;

pub const Caps = sdhi.Caps;
pub const Iface = sdhi.Iface;
pub const Device = sdhi.Device;

pub const block_bytes: usize = sdhi.block_bytes;
/// Smallest legal device size, in blocks.
pub const min_blocks: u32 = 1;

/// Mirror of ra8_io_blockdev_ram_state_t.
pub const State = extern struct {
    storage: ?[*]u8,
    block_count: u32,
    read_only: bool,
};

comptime {
    if (@offsetOf(State, "block_count") != @sizeOf(usize)) @compileError("ram state layout drifted");
    if (@offsetOf(State, "read_only") != @sizeOf(usize) + 4) @compileError("ram state layout drifted");
}

fn ra8_log_emit_error(t: [*:0]const u8, m: [*:0]const u8) void {
    io_hooks.log.emit_error(t, m);
}

fn nullPtr(message: [*:0]const u8) u16 {
    ra8_log_emit_error(tag, message);
    return err_null_ptr;
}

fn bounds(st: *const State, lba: u32, count: u32) u16 {
    if (st.storage == null) return nullPtr("storage must not be nullptr");
    if (count > st.block_count) return err_out_of_range;
    if (lba > st.block_count - count) return err_out_of_range;
    const off = std.math.mul(usize, lba, block_bytes) catch return err_out_of_range;
    const n = std.math.mul(usize, count, block_bytes) catch return err_out_of_range;
    _ = std.math.add(usize, off, n) catch return err_out_of_range;
    return ok;
}

fn span(st: *const State, lba: u32, count: u32) []u8 {
    const off = @as(usize, lba) * block_bytes;
    const n = @as(usize, count) * block_bytes;
    return st.storage.?[off .. off + n];
}

fn read(ctx: ?*anyopaque, lba: u32, count: u32, buf: ?[*]u8) u16 {
    const raw = ctx orelse return nullPtr("ctx must not be nullptr");
    const dst = buf orelse return nullPtr("buf must not be nullptr");
    const st: *const State = @ptrCast(@alignCast(raw));
    const b = bounds(st, lba, count);
    if (b != ok) return b;
    const src = span(st, lba, count);
    @memcpy(dst[0..src.len], src);
    return ok;
}

fn write(ctx: ?*anyopaque, lba: u32, count: u32, buf: ?[*]const u8) u16 {
    const raw = ctx orelse return nullPtr("ctx must not be nullptr");
    const src = buf orelse return nullPtr("buf must not be nullptr");
    const st: *const State = @ptrCast(@alignCast(raw));
    if (st.read_only) return err_not_supported;
    const b = bounds(st, lba, count);
    if (b != ok) return b;
    const dst = span(st, lba, count);
    @memcpy(dst, src[0..dst.len]);
    return ok;
}

fn erase(ctx: ?*anyopaque, lba: u32, count: u32) u16 {
    const raw = ctx orelse return nullPtr("ctx must not be nullptr");
    const st: *const State = @ptrCast(@alignCast(raw));
    if (st.read_only) return err_not_supported;
    const b = bounds(st, lba, count);
    if (b != ok) return b;
    @memset(span(st, lba, count), sdhi.erase_value_zero);
    return ok;
}

fn getCaps(ctx: ?*const anyopaque, out: ?*Caps) u16 {
    const raw = ctx orelse return nullPtr("ctx must not be nullptr");
    const caps = out orelse return nullPtr("out must not be nullptr");
    const st: *const State = @ptrCast(@alignCast(raw));
    caps.* = .{
        .block_count = st.block_count,
        .erase_unit_blocks = sdhi.erase_unit_blocks,
        .program_size_bytes = sdhi.block_bytes,
        .logical_block_bytes = sdhi.block_bytes,
        .erase_value = sdhi.erase_value_zero,
        .must_erase_before_write = false,
        .read_only = st.read_only,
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

pub fn ra8_io_blockdev_ram_init(
    bd: ?*Device,
    state: ?*State,
    storage: ?[*]u8,
    block_count: u32,
    read_only: bool,
) u16 {
    const device = bd orelse return nullPtr("bd must not be nullptr");
    const st = state orelse return nullPtr("state must not be nullptr");
    const bytes = storage orelse return nullPtr("storage must not be nullptr");
    if (block_count < min_blocks) return err_invalid_size;
    if (block_count > std.math.maxInt(usize) / block_bytes) return err_invalid_size;
    st.* = .{ .storage = bytes, .block_count = block_count, .read_only = read_only };
    device.* = .{ .iface = &iface, .ctx = st };
    return ok;
}

test {
    _ = unit_tests;
}

const unit_tests = struct {
    //
    // ra8_io_blockdev_ram_init and its vtable (RA8FW-722) over a static
    // eight-block buffer: argument checks, bounds, read-only rejection, erase
    // value and the reported caps.

    const io = @import("test_root.zig");
    const ram = io.blockdev_ram;
    const log = io.log;

    var errors_logged: u32 = 0;

    fn ut_ra8_log_emit_error(_: [*:0]const u8, _: [*:0]const u8) void {
        errors_logged += 1;
    }
    const ut_ra8_io_blockdev_ram_init = io.blockdev_ram.ra8_io_blockdev_ram_init;

    const blocks: u32 = 8;
    var disk: [blocks * 512]u8 = undefined;
    var device: ram.Device = .{ .iface = null, .ctx = null };
    var state: ram.State = .{ .storage = null, .block_count = 0, .read_only = false };

    fn setup(read_only: bool) !*const ram.Iface {
        errors_logged = 0;
        @memset(&disk, 0xA5);
        try std.testing.expectEqual(ram.ok, ut_ra8_io_blockdev_ram_init(&device, &state, &disk, blocks, read_only));
        return device.iface.?;
    }

    test "init rejects null arguments with a log line each" {
        installTestHooks();
        errors_logged = 0;
        try std.testing.expectEqual(ram.err_null_ptr, ut_ra8_io_blockdev_ram_init(null, &state, &disk, blocks, false));
        try std.testing.expectEqual(ram.err_null_ptr, ut_ra8_io_blockdev_ram_init(&device, null, &disk, blocks, false));
        try std.testing.expectEqual(ram.err_null_ptr, ut_ra8_io_blockdev_ram_init(&device, &state, null, blocks, false));
        try std.testing.expectEqual(@as(u32, 3), errors_logged);
    }

    test "init rejects zero blocks without logging" {
        installTestHooks();
        errors_logged = 0;
        try std.testing.expectEqual(ram.err_invalid_size, ut_ra8_io_blockdev_ram_init(&device, &state, &disk, 0, false));
        try std.testing.expectEqual(@as(u32, 0), errors_logged);
    }

    test "init binds the shared vtable and fills the state" {
        installTestHooks();
        const bd_iface = try setup(true);
        try std.testing.expect(bd_iface == &ram.iface);
        try std.testing.expect(device.ctx == @as(?*anyopaque, @ptrCast(&state)));
        try std.testing.expectEqual(@intFromPtr(&disk), @intFromPtr(state.storage.?));
        try std.testing.expectEqual(blocks, state.block_count);
        try std.testing.expect(state.read_only);
        try std.testing.expect(bd_iface.sync == null);
    }

    test "write then read round-trips one block" {
        installTestHooks();
        const bd_iface = try setup(false);
        var src: [512]u8 = undefined;
        for (&src, 0..) |*b, i| b.* = @truncate(i);
        try std.testing.expectEqual(ram.ok, bd_iface.write.?(device.ctx, 3, 1, &src));
        try std.testing.expectEqualSlices(u8, &src, disk[3 * 512 .. 4 * 512]);
        var dst: [512]u8 = undefined;
        try std.testing.expectEqual(ram.ok, bd_iface.read.?(device.ctx, 3, 1, &dst));
        try std.testing.expectEqualSlices(u8, &src, &dst);
    }

    test "bounds reject count past the device and lba past the end" {
        installTestHooks();
        const bd_iface = try setup(false);
        var buf: [512]u8 = undefined;
        try std.testing.expectEqual(ram.err_out_of_range, bd_iface.read.?(device.ctx, 0, blocks + 1, &buf));
        try std.testing.expectEqual(ram.err_out_of_range, bd_iface.read.?(device.ctx, blocks, 1, &buf));
        try std.testing.expectEqual(ram.err_out_of_range, bd_iface.erase.?(device.ctx, 7, 2));
        try std.testing.expectEqual(ram.ok, bd_iface.read.?(device.ctx, 7, 1, &buf));
    }

    test "erase fills with zero and leaves neighbours alone" {
        installTestHooks();
        const bd_iface = try setup(false);
        try std.testing.expectEqual(ram.ok, bd_iface.erase.?(device.ctx, 2, 2));
        for (disk[2 * 512 .. 4 * 512]) |b| try std.testing.expectEqual(@as(u8, 0), b);
        try std.testing.expectEqual(@as(u8, 0xA5), disk[2 * 512 - 1]);
        try std.testing.expectEqual(@as(u8, 0xA5), disk[4 * 512]);
    }

    test "read-only device rejects write and erase but still reads" {
        installTestHooks();
        const bd_iface = try setup(true);
        var buf: [512]u8 = undefined;
        try std.testing.expectEqual(ram.err_not_supported, bd_iface.write.?(device.ctx, 0, 1, &buf));
        try std.testing.expectEqual(ram.err_not_supported, bd_iface.erase.?(device.ctx, 0, 1));
        try std.testing.expectEqual(ram.ok, bd_iface.read.?(device.ctx, 0, 1, &buf));
        try std.testing.expectEqual(@as(u8, 0xA5), disk[0]);
    }

    test "null ctx, buffer and caps out log and return null_ptr" {
        installTestHooks();
        const bd_iface = try setup(false);
        var buf: [512]u8 = undefined;
        try std.testing.expectEqual(ram.err_null_ptr, bd_iface.read.?(null, 0, 1, &buf));
        try std.testing.expectEqual(ram.err_null_ptr, bd_iface.read.?(device.ctx, 0, 1, null));
        try std.testing.expectEqual(ram.err_null_ptr, bd_iface.write.?(device.ctx, 0, 1, null));
        try std.testing.expectEqual(ram.err_null_ptr, bd_iface.erase.?(null, 0, 1));
        try std.testing.expectEqual(ram.err_null_ptr, bd_iface.get_caps.?(device.ctx, null));
        try std.testing.expectEqual(@as(u32, 5), errors_logged);
    }

    test "caps describe a zero-erase, 512-byte, no-erase-before-write device" {
        installTestHooks();
        const bd_iface = try setup(true);
        var caps: ram.Caps = undefined;
        try std.testing.expectEqual(ram.ok, bd_iface.get_caps.?(device.ctx, &caps));
        try std.testing.expectEqual(blocks, caps.block_count);
        try std.testing.expectEqual(@as(u32, 1), caps.erase_unit_blocks);
        try std.testing.expectEqual(@as(u32, 512), caps.program_size_bytes);
        try std.testing.expectEqual(@as(u16, 512), caps.logical_block_bytes);
        try std.testing.expectEqual(@as(u8, 0), caps.erase_value);
        try std.testing.expect(!caps.must_erase_before_write);
        try std.testing.expect(caps.read_only);
    }

    // The archive root also emits the log unit; satisfy its imports.
    fn ra8_log_set_byte_sink(_: ?log.ByteSink, _: ?*anyopaque) void {}

    fn installTestHooks() void {
        io.hooks.log.emit_error = ut_ra8_log_emit_error;
        io.hooks.log.set_byte_sink = ra8_log_set_byte_sink;
    }
};
