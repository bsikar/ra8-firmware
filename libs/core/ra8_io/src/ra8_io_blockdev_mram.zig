//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Exported ABI of `ra8_io_blockdev_mram`: a block device over a fenced window
//! inside the upper 512 KiB of RA8D2 Code MRAM (HUM Ch 59.1 p 3543, Ch 59.4.2
//! Figure 59.4 p 3548). Reads are memory-mapped copies; writes and erases go
//! through ra8_flash_write_block in 32-byte units over the Secure MRCPC1 gate
//! with interrupts masked and payloads staged on the SRAM stack.

const io_hooks = @import("io_hooks.zig");
const io_err = @import("err.zig");
const io_log = @import("log.zig");
const builtin = @import("builtin");
const sdhi = @import("ra8_io_types.zig").blockdev;

const tag = "ra8_io_blockdev_mram";

/// ra8_err_t values this unit returns (ra8_err).
pub const ok = sdhi.ok;
pub const err_invalid_arg: u16 = io_err.invalid_arg;
pub const err_not_supported: u16 = io_err.not_supported;
pub const err_out_of_range: u16 = io_err.out_of_range;
pub const err_null_ptr = sdhi.err_null_ptr;

pub const Caps = sdhi.Caps;
pub const Iface = sdhi.Iface;
pub const Device = sdhi.Device;

/// ra8_mram_write_size_bytes and ra8_mram_block_size_bytes (ra8_flash_regs).
pub const program_bytes: u32 = 32;
pub const erase_block_bytes: u32 = 32;
/// ra8_flash_code_start / ra8_flash_code_size (ra8_flash_regs, HUM Ch 59.1 p 3543).
pub const code_start: usize = 0x0200_0000;
pub const code_size: usize = 0x0010_0000;
/// Upper 512 KiB of Code MRAM reserved for rewritable scratch windows; the
/// lower 512 KiB holds the firmware image (.vectors/.text/.rodata).
pub const scratch_start: usize = code_start + (code_size / 2);
pub const scratch_size: usize = code_size / 2;
/// ra8_flash_world_s (ra8_flash_types): MRCPC1 secure program gate.
pub const world_secure: u8 = 1;
/// ra8_io_erase_value_ones (ra8_io_blockdev).
pub const erase_value_ones: u8 = 0xFF;
const block_bytes: usize = sdhi.block_bytes;

/// Mirror of ra8_io_blockdev_mram_state_t.
pub const State = struct {
    base: usize = 0,
    block_count: u32 = 0,
    read_only: bool = false,
};

fn ra8_flash_write_block(addr: u32, src: [*]const u8, len: u32, world: u8) u16 {
    return io_hooks.mram.write_block(addr, src, len, world);
}

fn maskInterrupts() u32 {
    if (builtin.target.cpu.arch != .thumb) return 0;
    const primask = asm volatile ("mrs %[out], primask"
        : [out] "=r" (-> u32),
    );
    asm volatile ("cpsid i" ::: .{ .memory = true });
    return primask;
}

fn restoreInterrupts(saved: u32) void {
    if (builtin.target.cpu.arch != .thumb) return;
    asm volatile ("msr primask, %[in]"
        :
        : [in] "r" (saved),
        : .{ .memory = true });
}

fn bounds(st: *const State, lba: u32, count: u32) u16 {
    if (count > st.block_count) return err_out_of_range;
    if (lba > st.block_count - count) return err_out_of_range;
    return ok;
}

/// The window must be non-empty, erase-block aligned, and lie wholly inside
/// the fenced upper Code-MRAM scratch region (`[scratch_start, scratch_start + scratch_size)`).
pub fn windowOk(base: usize, block_count: u32) u16 {
    const scratch_end = scratch_start + scratch_size;
    if (block_count == 0) return err_invalid_arg;
    const max_blocks: u32 = @intCast(scratch_size / block_bytes);
    if (block_count > max_blocks) return err_invalid_arg;
    const span = @as(usize, block_count) * block_bytes;
    if (base % erase_block_bytes != 0) return err_invalid_arg;
    if (span % erase_block_bytes != 0) return err_invalid_arg;
    if (base < scratch_start or base >= scratch_end) return err_invalid_arg;
    if (span > scratch_end - base) return err_invalid_arg;
    return ok;
}

fn state(ctx: ?*anyopaque) ?*const State {
    return @ptrCast(@alignCast(ctx orelse return null));
}

fn read(ctx: ?*anyopaque, lba: u32, count: u32, buf: ?[*]u8) u16 {
    const st = state(ctx) orelse return io_log.nullPtr(tag, "ctx must not be nullptr");
    const dst = buf orelse return io_log.nullPtr(tag, "buf must not be nullptr");
    const b = bounds(st, lba, count);
    if (b != ok) return b;
    const n = @as(usize, count) * block_bytes;
    const src: [*]const u8 = @ptrFromInt(st.base + @as(usize, lba) * block_bytes);
    @memcpy(dst[0..n], src[0..n]);
    return ok;
}

fn writable(st: *const State, lba: u32, count: u32) u16 {
    if (st.read_only) return err_not_supported;
    return bounds(st, lba, count);
}

fn write(ctx: ?*anyopaque, lba: u32, count: u32, buf: ?[*]const u8) u16 {
    const st = state(ctx) orelse return io_log.nullPtr(tag, "ctx must not be nullptr");
    const src = buf orelse return io_log.nullPtr(tag, "buf must not be nullptr");
    const b = writable(st, lba, count);
    if (b != ok) return b;
    const off = @as(usize, lba) * block_bytes;
    const span = @as(usize, count) * block_bytes;
    var page: [program_bytes]u8 = undefined;
    var done: usize = 0;
    while (done < span) : (done += program_bytes) {
        @memcpy(&page, src[done..][0..program_bytes]);
        const addr: u32 = @truncate(st.base + off + done);
        const saved = maskInterrupts();
        const rc = ra8_flash_write_block(addr, &page, program_bytes, world_secure);
        restoreInterrupts(saved);
        if (rc != ok) return rc;
    }
    return ok;
}

fn erase(ctx: ?*anyopaque, lba: u32, count: u32) u16 {
    const st = state(ctx) orelse return io_log.nullPtr(tag, "ctx must not be nullptr");
    const b = writable(st, lba, count);
    if (b != ok) return b;
    const off = @as(usize, lba) * block_bytes;
    const span = @as(usize, count) * block_bytes;
    var erased: [erase_block_bytes]u8 = @splat(erase_value_ones);
    var done: usize = 0;
    while (done < span) : (done += erase_block_bytes) {
        const addr: u32 = @truncate(st.base + off + done);
        const saved = maskInterrupts();
        const rc = ra8_flash_write_block(addr, &erased, erase_block_bytes, world_secure);
        restoreInterrupts(saved);
        if (rc != ok) return rc;
    }
    return ok;
}

fn getCaps(ctx: ?*const anyopaque, out: ?*Caps) u16 {
    const raw = ctx orelse return io_log.nullPtr(tag, "ctx must not be nullptr");
    const caps = out orelse return io_log.nullPtr(tag, "out must not be nullptr");
    const st: *const State = @ptrCast(@alignCast(raw));
    caps.* = .{
        .block_count = st.block_count,
        .erase_unit_blocks = 1,
        .program_size_bytes = program_bytes,
        .logical_block_bytes = sdhi.block_bytes,
        .erase_value = erase_value_ones,
        .must_erase_before_write = true,
        .read_only = st.read_only,
    };
    return ok;
}

/// The MRAM vtable; sync is null because each program commits inline.
pub const iface: Iface = .{
    .read = read,
    .write = write,
    .erase = erase,
    .get_caps = getCaps,
    .sync = null,
};

pub fn ra8_io_blockdev_mram_init(
    bd: ?*Device,
    st: ?*State,
    base_addr: usize,
    block_count: u32,
    read_only: bool,
) u16 {
    const device = bd orelse return io_log.nullPtr(tag, "bd must not be nullptr");
    const s = st orelse return io_log.nullPtr(tag, "state must not be nullptr");
    if (block_count < 1) return err_invalid_arg;
    const w = windowOk(base_addr, block_count);
    if (w != ok) return w;
    s.* = .{ .base = base_addr, .block_count = block_count, .read_only = read_only };
    device.* = .{ .iface = &iface, .ctx = s };
    return ok;
}

test {
    _ = unit_tests;
}

const unit_tests = struct {
    //
    // The MRAM block device: init's window checks against the fenced upper
    // Code-MRAM scratch region (rejecting lower Code MRAM and write-once
    // Extra-MRAM OTP), and the vtable over a host buffer standing in for MRAM
    // with ra8_flash_write_block calls captured and applied to the buffer.

    const std = @import("std");
    const io = @import("test_root.zig");
    const mram = io.blockdev_mram;
    const log = io.log;

    const err_io: u16 = io_err.comm_error;

    var errors_logged: u32 = 0;
    var programs: u32 = 0;
    var last_addr: u32 = 0;
    var last_len: u32 = 0;
    var last_world: u8 = 0;
    var last_all_ff: bool = false;
    var fail_on: u32 = 0;
    var commit_to_backing: bool = false;

    fn ut_ra8_log_emit_error(_: []const u8, _: []const u8) void {
        errors_logged += 1;
    }
    fn ut_ra8_flash_write_block(addr: u32, src: [*]const u8, len: u32, world: u8) u16 {
        programs += 1;
        last_addr = addr;
        last_len = len;
        last_world = world;
        last_all_ff = true;
        for (src[0..len]) |b| {
            if (b != 0xFF) {
                last_all_ff = false;
                break;
            }
        }
        if (programs == fail_on) return err_io;
        if (commit_to_backing) {
            const base: u32 = @truncate(@intFromPtr(&backing));
            const off: usize = addr - base;
            @memcpy(backing[off..][0..len], src[0..len]);
        }
        return 0;
    }

    fn reset() void {
        errors_logged = 0;
        programs = 0;
        last_addr = 0;
        last_len = 0;
        last_world = 0;
        last_all_ff = false;
        fail_on = 0;
        commit_to_backing = false;
    }

    const blocks: u32 = 4;
    var backing: [blocks * 512]u8 align(32) = undefined;
    var sector: [1024]u8 = undefined;

    /// A hand-built state over host memory; init only accepts the fenced Code-MRAM scratch window.
    fn hostState(read_only: bool) mram.State {
        return .{ .base = @intFromPtr(&backing), .block_count = blocks, .read_only = read_only };
    }

    test "state matches the C layout" {
        installTestHooks();
        try std.testing.expectEqual(@as(usize, 0), @offsetOf(mram.State, "base"));
        try std.testing.expectEqual(@sizeOf(usize), @offsetOf(mram.State, "block_count"));
        try std.testing.expectEqual(@sizeOf(usize) + 4, @offsetOf(mram.State, "read_only"));
    }

    test "init logs null bd and state and rejects zero blocks" {
        installTestHooks();
        reset();
        var bd: mram.Device = .{ .iface = null, .ctx = null };
        var st: mram.State = undefined;
        try std.testing.expectEqual(mram.err_null_ptr, mram.ra8_io_blockdev_mram_init(null, &st, mram.scratch_start, 1, false));
        try std.testing.expectEqual(mram.err_null_ptr, mram.ra8_io_blockdev_mram_init(&bd, null, mram.scratch_start, 1, false));
        try std.testing.expectEqual(@as(u32, 2), errors_logged);
        try std.testing.expectEqual(mram.err_invalid_arg, mram.ra8_io_blockdev_mram_init(&bd, &st, mram.scratch_start, 0, false));
        try std.testing.expectEqual(@as(u32, 2), errors_logged);
    }

    test "init enforces alignment and the fenced upper Code-MRAM scratch window" {
        installTestHooks();
        const start = mram.scratch_start;
        const end = start + mram.scratch_size;
        // Misaligned base
        try std.testing.expectEqual(mram.err_invalid_arg, mram.windowOk(start + 16, 1));
        // Lower Code MRAM (firmware .vectors/.text/.rodata) rejected
        try std.testing.expectEqual(mram.err_invalid_arg, mram.windowOk(mram.code_start, 1));
        try std.testing.expectEqual(mram.err_invalid_arg, mram.windowOk(start - 32, 1));
        // Write-once Extra-MRAM OTP (0x02E0_7600) rejected
        try std.testing.expectEqual(mram.err_invalid_arg, mram.windowOk(0x02E0_7600, 1));
        // At or past end of Code MRAM rejected
        try std.testing.expectEqual(mram.err_invalid_arg, mram.windowOk(end, 1));
        try std.testing.expectEqual(mram.err_invalid_arg, mram.windowOk(end - 256, 1));
        // Zero or oversize block counts rejected
        try std.testing.expectEqual(mram.err_invalid_arg, mram.windowOk(start, 0));
        try std.testing.expectEqual(mram.err_invalid_arg, mram.windowOk(start, @intCast(mram.scratch_size / 512 + 1)));
        // Valid windows inside upper Code-MRAM scratch region
        try std.testing.expectEqual(mram.ok, mram.windowOk(end - 512, 1));
        try std.testing.expectEqual(mram.ok, mram.windowOk(0x020F_C000, 32));
        try std.testing.expectEqual(mram.ok, mram.windowOk(start, @intCast(mram.scratch_size / 512)));
    }

    test "init binds the vtable and fills the state" {
        installTestHooks();
        reset();
        var bd: mram.Device = .{ .iface = null, .ctx = null };
        var st: mram.State = undefined;
        try std.testing.expectEqual(mram.ok, mram.ra8_io_blockdev_mram_init(&bd, &st, mram.scratch_start + 512, 3, true));
        try std.testing.expect(bd.iface == &mram.iface);
        try std.testing.expect(bd.ctx == @as(?*anyopaque, @ptrCast(&st)));
        try std.testing.expectEqual(mram.scratch_start + 512, st.base);
        try std.testing.expectEqual(@as(u32, 3), st.block_count);
        try std.testing.expect(st.read_only);
        try std.testing.expect(mram.iface.sync == null);
    }

    test "read copies memory-mapped blocks and checks bounds" {
        installTestHooks();
        reset();
        var st = hostState(false);
        for (&backing, 0..) |*b, i| b.* = @truncate(i);
        try std.testing.expectEqual(mram.ok, mram.iface.read.?(&st, 1, 2, &sector));
        try std.testing.expectEqualSlices(u8, backing[512..1536], sector[0..1024]);
        try std.testing.expectEqual(mram.err_out_of_range, mram.iface.read.?(&st, 3, 2, &sector));
        try std.testing.expectEqual(mram.err_out_of_range, mram.iface.read.?(&st, 0, blocks + 1, &sector));
    }

    test "write programs 32-byte units over the secure Code-MRAM gate" {
        installTestHooks();
        reset();
        var st = hostState(false);
        try std.testing.expectEqual(mram.ok, mram.iface.write.?(&st, 2, 1, &sector));
        try std.testing.expectEqual(@as(u32, 16), programs);
        try std.testing.expectEqual(@as(u32, 32), last_len);
        try std.testing.expectEqual(mram.world_secure, last_world);
        const expect: u32 = @truncate(st.base + 2 * 512 + 480);
        try std.testing.expectEqual(expect, last_addr);
    }

    test "erase fills 32-byte blocks with 0xFF and round-trips with write and read" {
        installTestHooks();
        reset();
        commit_to_backing = true;
        @memset(&backing, 0x33);
        var st = hostState(false);
        try std.testing.expectEqual(mram.ok, mram.iface.erase.?(&st, 0, 2));
        try std.testing.expectEqual(@as(u32, 32), programs);
        try std.testing.expectEqual(mram.world_secure, last_world);
        try std.testing.expect(last_all_ff);

        // Verify erased blocks read back all 0xFF while untouched block 2 remains 0x33.
        try std.testing.expectEqual(mram.ok, mram.iface.read.?(&st, 0, 2, &sector));
        for (sector[0..1024]) |b| try std.testing.expectEqual(@as(u8, 0xFF), b);
        try std.testing.expectEqual(@as(u8, 0x33), backing[1024]);

        // Program a deterministic pattern into block 1 and verify read-back.
        var pattern: [512]u8 = undefined;
        for (&pattern, 0..) |*b, i| b.* = @truncate(i * 5 + 3);
        try std.testing.expectEqual(mram.ok, mram.iface.write.?(&st, 1, 1, &pattern));
        var got: [512]u8 = undefined;
        try std.testing.expectEqual(mram.ok, mram.iface.read.?(&st, 1, 1, &got));
        try std.testing.expectEqualSlices(u8, &pattern, &got);

        // Stop at first HAL error on both erase and write.
        reset();
        fail_on = 3;
        try std.testing.expectEqual(err_io, mram.iface.erase.?(&st, 0, 1));
        try std.testing.expectEqual(@as(u32, 3), programs);
        reset();
        fail_on = 2;
        try std.testing.expectEqual(err_io, mram.iface.write.?(&st, 0, 1, &sector));
        try std.testing.expectEqual(@as(u32, 2), programs);
    }

    test "read-only rejects write and erase before touching flash" {
        installTestHooks();
        reset();
        var st = hostState(true);
        try std.testing.expectEqual(mram.err_not_supported, mram.iface.write.?(&st, 0, 1, &sector));
        try std.testing.expectEqual(mram.err_not_supported, mram.iface.erase.?(&st, 0, 1));
        try std.testing.expectEqual(mram.err_out_of_range, mram.iface.write.?(&hostStateRw, blocks, 1, &sector));
        try std.testing.expectEqual(@as(u32, 0), programs);
    }
    var hostStateRw: mram.State = .{ .base = 0, .block_count = blocks, .read_only = false };

    test "null arguments log and caps describe a 0xFF erase-before-write device" {
        installTestHooks();
        reset();
        var st = hostState(true);
        try std.testing.expectEqual(mram.err_null_ptr, mram.iface.read.?(null, 0, 1, &sector));
        try std.testing.expectEqual(mram.err_null_ptr, mram.iface.write.?(&st, 0, 1, null));
        try std.testing.expectEqual(mram.err_null_ptr, mram.iface.erase.?(null, 0, 1));
        try std.testing.expectEqual(mram.err_null_ptr, mram.iface.get_caps.?(&st, null));
        try std.testing.expectEqual(@as(u32, 4), errors_logged);
        var caps: mram.Caps = undefined;
        try std.testing.expectEqual(mram.ok, mram.iface.get_caps.?(&st, &caps));
        try std.testing.expectEqual(blocks, caps.block_count);
        try std.testing.expectEqual(@as(u32, 1), caps.erase_unit_blocks);
        try std.testing.expectEqual(@as(u32, 32), caps.program_size_bytes);
        try std.testing.expectEqual(@as(u16, 512), caps.logical_block_bytes);
        try std.testing.expectEqual(@as(u8, 0xFF), caps.erase_value);
        try std.testing.expect(caps.must_erase_before_write);
        try std.testing.expect(caps.read_only);
    }

    // The archive root also emits the log unit; satisfy its imports.
    fn ra8_log_set_byte_sink(_: ?log.ByteSink, _: ?*anyopaque) void {}

    fn installTestHooks() void {
        io.hooks.log.emit_error = ut_ra8_log_emit_error;
        io.hooks.mram.write_block = ut_ra8_flash_write_block;
        io.hooks.log.set_byte_sink = ra8_log_set_byte_sink;
    }
};

pub const init = ra8_io_blockdev_mram_init;
