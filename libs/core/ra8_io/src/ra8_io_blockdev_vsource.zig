//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Exported ABI of `ra8_io_blockdev_vsource` (RA8FW-1083): binds a block device
//! into a caller-owned one-sector bounce-buffer context and services a
//! byte-offset read over it as an unaligned head, a whole-sector middle and an
//! unaligned tail.

const io_hooks = @import("io_hooks.zig");
const std = @import("std");
const io_blockdev = @import("ra8_io_blockdev.zig");
const blockdev = @import("ra8_io_blockdev.zig");

const tag = "ra8_io_blockdev_vsource";

/// ra8_err_t values this unit returns (ra8_err).
pub const ok = blockdev.ok;
pub const err_out_of_range: u16 = 0x208;
pub const err_null_ptr = blockdev.err_null_ptr;

pub const Device = blockdev.Device;

/// Mirror of ra8_io_block_size_bytes (ra8_io_blockdev).
pub const block_bytes: usize = 512;

/// Mirror of ra8_io_blockdev_vsource_ctx_t: the bound device plus the
/// one-sector bounce buffer.
pub const Ctx = extern struct {
    bd: ?*const Device,
    scratch: [block_bytes]u8,
};

comptime {
    if (@offsetOf(Ctx, "scratch") != @sizeOf(usize)) @compileError("vsource ctx layout drifted");
    if (@sizeOf(Ctx) != @sizeOf(usize) + block_bytes) @compileError("vsource ctx layout drifted");
}

fn ra8_log_emit_error(t: [*:0]const u8, m: [*:0]const u8) void {
    io_hooks.log.emit_error(t, m);
}

fn nullPtr(message: [*:0]const u8) u16 {
    ra8_log_emit_error(tag, message);
    return err_null_ptr;
}

/// Mutable walk state shared by the head/middle/tail read segments: the
/// absolute device byte offset of the next unread byte, the next unwritten
/// byte of the caller buffer, and the bytes still owed to the caller.
const Cursor = struct {
    cur: u64,
    out: [*]u8,
    remain: u32,
};

/// Read one sector at `lba` into the context bounce buffer.
fn readSector(ctx: *Ctx, lba: u32) u16 {
    return io_blockdev.ra8_io_blockdev_read(ctx.bd, lba, 1, &ctx.scratch);
}

/// Read the sector at `lba` into the bounce buffer, then copy `n` bytes
/// starting at `in_block` of that sector into `dst`.
fn copySlice(ctx: *Ctx, lba: u32, in_block: u32, dst: []u8) u16 {
    const err = readSector(ctx, lba);
    if (err != ok) return err;
    const from = ctx.scratch[in_block .. in_block + dst.len];
    @memcpy(dst, from);
    return ok;
}

/// Service the unaligned head sector: when the request does not start on a
/// sector boundary, copy the partial leading sector through the bounce buffer
/// and advance the cursor past it, clamped so a sub-sector request never
/// copies past `cur.remain`.
fn readHead(ctx: *Ctx, cur: *Cursor) u16 {
    const head_in_block: u32 = @intCast(cur.cur % block_bytes);
    if (head_in_block == 0) return ok;
    var head_n: u32 = @intCast(block_bytes - @as(u64, head_in_block));
    if (head_n > cur.remain) head_n = cur.remain;
    const err = copySlice(ctx, @intCast(cur.cur / block_bytes), head_in_block, cur.out[0..head_n]);
    if (err != ok) return err;
    cur.cur += head_n;
    cur.out += head_n;
    cur.remain -= head_n;
    return ok;
}

/// Service the aligned middle: read every whole sector that fits in the
/// remaining length straight into the caller buffer with no intermediate
/// copy, then advance the cursor past them.
fn readMiddle(ctx: *Ctx, cur: *Cursor) u16 {
    const mid_blocks: u32 = @intCast(@as(u64, cur.remain) / block_bytes);
    if (mid_blocks == 0) return ok;
    const err = io_blockdev.ra8_io_blockdev_read(ctx.bd, @intCast(cur.cur / block_bytes), mid_blocks, cur.out);
    if (err != ok) return err;
    const mid_bytes: u32 = @intCast(@as(u64, mid_blocks) * block_bytes);
    cur.cur += mid_bytes;
    cur.out += mid_bytes;
    cur.remain -= mid_bytes;
    return ok;
}

/// Service the unaligned tail: copy any sub-sector remainder left after the
/// aligned middle through the bounce buffer. The tail always starts on a
/// sector boundary, so the in-block offset is zero.
fn readTail(ctx: *Ctx, cur: *Cursor) u16 {
    if (cur.remain == 0) return ok;
    return copySlice(ctx, @intCast(cur.cur / block_bytes), 0, cur.out[0..cur.remain]);
}

pub fn ra8_io_blockdev_vsource_init(ctx: ?*Ctx, bd: ?*const Device) u16 {
    const c = ctx orelse return nullPtr("ctx must not be nullptr");
    const dev = bd orelse return nullPtr("bd must not be nullptr");
    c.bd = dev;
    @memset(&c.scratch, 0);
    return ok;
}

pub fn ra8_io_blockdev_vsource_read(ctx_v: ?*anyopaque, offset: u64, buf: ?[*]u8, len: u32) u16 {
    const raw = ctx_v orelse return nullPtr("ctx must not be nullptr");
    if (len == 0) return ok;
    const dst = buf orelse return nullPtr("buf must not be nullptr");
    const ctx: *Ctx = @ptrCast(@alignCast(raw));
    if (offset > std.math.maxInt(u64) - @as(u64, len)) return err_out_of_range;
    const last_lba = (offset + @as(u64, len) - 1) / block_bytes;
    if (last_lba > std.math.maxInt(u32)) return err_out_of_range;

    var cur = Cursor{ .cur = offset, .out = dst, .remain = len };
    const head_err = readHead(ctx, &cur);
    if (head_err != ok) return head_err;
    const mid_err = readMiddle(ctx, &cur);
    if (mid_err != ok) return mid_err;
    return readTail(ctx, &cur);
}

test {
    _ = unit_tests;
}

const unit_tests = struct {
    //
    // ra8_io_blockdev_vsource_init/read (RA8FW-1083) over a static
    // ra8_io_blockdev_ram device: argument checks, the offset+len overflow
    // guard, aligned whole-sector reads, unaligned head and tail service,
    // sub-sector reads and error propagation from the device.

    const io = @import("test_root.zig");
    const ram = io.blockdev_ram;
    const vsource = io.blockdev_vsource;
    const log = io.log;

    var errors_logged: u32 = 0;

    fn ut_ra8_log_emit_error(_: [*:0]const u8, _: [*:0]const u8) void {
        errors_logged += 1;
    }
    const ra8_io_blockdev_ram_init = io.blockdev_ram.ra8_io_blockdev_ram_init;

    const ut_ra8_io_blockdev_vsource_init = io.blockdev_vsource.ra8_io_blockdev_vsource_init;
    const ut_ra8_io_blockdev_vsource_read = io.blockdev_vsource.ra8_io_blockdev_vsource_read;

    const blocks: u32 = 8;
    var disk: [blocks * 512]u8 = undefined;
    var device: ram.Device = .{ .iface = null, .ctx = null };
    var state: ram.State = .{ .storage = null, .block_count = 0, .read_only = false };
    var ctx: vsource.Ctx = .{ .bd = null, .scratch = undefined };

    fn setup() !*const ram.Iface {
        errors_logged = 0;
        @memset(&disk, 0);
        for (&disk, 0..) |*b, i| b.* = @truncate(i *% 7 +% 1);
        try std.testing.expectEqual(ram.ok, ra8_io_blockdev_ram_init(&device, &state, &disk, blocks, false));
        return device.iface.?;
    }

    fn bind() !void {
        try std.testing.expectEqual(vsource.ok, ut_ra8_io_blockdev_vsource_init(&ctx, &device));
        try std.testing.expect(ctx.bd == @as(?*const vsource.Device, &device));
        for (ctx.scratch) |b| try std.testing.expectEqual(@as(u8, 0), b);
    }

    test "init rejects null arguments with a log line each" {
        installTestHooks();
        _ = try setup();
        errors_logged = 0;
        try std.testing.expectEqual(vsource.err_null_ptr, ut_ra8_io_blockdev_vsource_init(null, &device));
        try std.testing.expectEqual(vsource.err_null_ptr, ut_ra8_io_blockdev_vsource_init(&ctx, null));
        try std.testing.expectEqual(@as(u32, 2), errors_logged);
    }

    test "init binds the device and zeroes the bounce buffer" {
        installTestHooks();
        _ = try setup();
        try bind();
    }

    test "null ctx and null buf are refused with a log line each" {
        installTestHooks();
        _ = try setup();
        try bind();
        var buf: [512]u8 = undefined;
        errors_logged = 0;
        try std.testing.expectEqual(vsource.err_null_ptr, ut_ra8_io_blockdev_vsource_read(null, 0, &buf, 4));
        try std.testing.expectEqual(vsource.err_null_ptr, ut_ra8_io_blockdev_vsource_read(&ctx, 0, null, 4));
        try std.testing.expectEqual(@as(u32, 2), errors_logged);
    }

    test "offset plus len past u64 is out of range" {
        installTestHooks();
        _ = try setup();
        try bind();
        var buf: [16]u8 = undefined;
        const big: u64 = std.math.maxInt(u64);
        try std.testing.expectEqual(vsource.err_out_of_range, ut_ra8_io_blockdev_vsource_read(&ctx, big, &buf, 1));
    }

    test "aligned whole-sector read is byte-identical" {
        installTestHooks();
        _ = try setup();
        try bind();
        var buf: [1024]u8 = undefined;
        try std.testing.expectEqual(vsource.ok, ut_ra8_io_blockdev_vsource_read(&ctx, 2 * 512, &buf, 1024));
        try std.testing.expectEqualSlices(u8, disk[2 * 512 .. 4 * 512], &buf);
    }

    test "unaligned head and tail span three sectors" {
        installTestHooks();
        _ = try setup();
        try bind();
        var buf: [1000]u8 = undefined;
        try std.testing.expectEqual(vsource.ok, ut_ra8_io_blockdev_vsource_read(&ctx, 100, &buf, 1000));
        try std.testing.expectEqualSlices(u8, disk[100..1100], &buf);
    }

    test "sub-sector read inside one sector reads only that sector" {
        installTestHooks();
        _ = try setup();
        try bind();
        var buf: [5]u8 = undefined;
        try std.testing.expectEqual(vsource.ok, ut_ra8_io_blockdev_vsource_read(&ctx, 513, &buf, 5));
        try std.testing.expectEqualSlices(u8, disk[513..518], &buf);
    }

    test "zero-length read is a no-op ok" {
        installTestHooks();
        _ = try setup();
        try bind();
        try std.testing.expectEqual(vsource.ok, ut_ra8_io_blockdev_vsource_read(&ctx, 123, @as([*]u8, undefined), 0));
    }

    test "device errors propagate unchanged" {
        installTestHooks();
        _ = try setup();
        try bind();
        var buf: [512]u8 = undefined;
        // lba 8 is one past the eight-block device: the RAM backend bounds it.
        try std.testing.expectEqual(vsource.err_out_of_range, ut_ra8_io_blockdev_vsource_read(&ctx, 8 * 512, &buf, 512));
    }

    fn installTestHooks() void {
        io.hooks.log.emit_error = ut_ra8_log_emit_error;
    }
};
