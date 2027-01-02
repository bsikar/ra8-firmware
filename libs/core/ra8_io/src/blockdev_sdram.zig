//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Exported ABI of `ra8_io_blockdev_sdram` (RA8FW-697): the 64 MiB SDRAM window
//! as a ramdisk. Validates the block count, brings the controller up, then
//! hands the window to the RAM backend, which owns the vtable and state.
//! `bd` and `state`
//! stay opaque here; only ra8_io_blockdev_ram reads their layout.

const io_hooks = @import("io_hooks.zig");
const io_err = @import("err.zig");
const io_log = @import("log.zig");
const io_blockdev_ram = @import("ra8_io_blockdev_ram.zig");

const tag = "ra8_io_blockdev_sdram";

/// ra8_err_t values this unit returns (ra8_err).
pub const ok: u16 = io_err.ok;
pub const err_invalid_size: u16 = io_err.invalid_size;
pub const err_null_ptr: u16 = io_err.null_ptr;

/// ra8_sdramc_regs: ra8_sdram_base_addr, ra8_sdram_size_bytes.
pub const window_base: usize = 0x68000000;
pub const window_bytes: u32 = 0x04000000;
/// ra8_io_blockdev: ra8_io_block_size_bytes.
pub const block_bytes: u32 = 512;

pub const min_blocks: u32 = 1;
pub const max_blocks: u32 = window_bytes / block_bytes;

comptime {
    if (window_bytes % block_bytes != 0) @compileError("window is not whole blocks");
    if (max_blocks != 131072) @compileError("64 MiB / 512 must be 131072");
}

fn ra8_sdramc_init() u16 {
    return io_hooks.sdram.init();
}

pub fn ra8_io_blockdev_sdram_init(bd: ?*anyopaque, state: ?*anyopaque, block_count: u32) u16 {
    const device = bd orelse {
        io_log.emitError(tag, "bd must not be nullptr");
        return err_null_ptr;
    };
    const ram_state = state orelse {
        io_log.emitError(tag, "state must not be nullptr");
        return err_null_ptr;
    };
    if (block_count < min_blocks) return err_invalid_size;
    if (block_count > max_blocks) return err_invalid_size;
    const rc = ra8_sdramc_init();
    if (rc != ok) {
        io_log.emitError(tag, "sdram bring-up");
        io_log.emitErrorVal(tag, "Error", @as(u32, rc));
        return rc;
    }
    const window: [*]u8 = @ptrFromInt(window_base);
    return io_blockdev_ram.ra8_io_blockdev_ram_init(@ptrCast(@alignCast(device)), @ptrCast(@alignCast(ram_state)), window, block_count, false);
}

test {
    _ = unit_tests;
}

const unit_tests = struct {
    //
    // ra8_io_blockdev_sdram_init against fake ra8_sdramc and ra8_log entry
    // points (RA8FW-697), observed through the real Zig RAM backend
    // (RA8FW-722). The window pointer is only compared, never dereferenced.

    const std = @import("std");
    const io = @import("test_root.zig");
    const sdram = io.blockdev_sdram;
    const log = io.log;
    const ram = io.blockdev_ram;

    const err_io: u16 = io_err.no_data;

    var sdramc_calls: u32 = 0;
    var sdramc_status: u16 = sdram.ok;
    var errors_logged: u32 = 0;
    var error_value: u32 = 0;

    fn ut_ra8_sdramc_init() u16 {
        sdramc_calls += 1;
        return sdramc_status;
    }

    fn ut_ra8_log_emit_error(_: []const u8, _: []const u8) void {
        errors_logged += 1;
    }

    fn ut_ra8_log_emit_error_val(_: []const u8, _: []const u8, value: u32) void {
        error_value = value;
    }

    // The archive root also emits the log unit; satisfy its imports.
    fn ra8_log_set_byte_sink(_: ?log.ByteSink, _: ?*anyopaque) void {}

    const ut_ra8_io_blockdev_sdram_init = io.blockdev_sdram.ra8_io_blockdev_sdram_init;

    var device: ram.Device = .{ .iface = null, .ctx = null };
    var state: ram.State = .{ .storage = null, .block_count = 0, .read_only = true };

    fn reset() void {
        sdramc_calls = 0;
        sdramc_status = sdram.ok;
        device = .{ .iface = null, .ctx = null };
        state = .{ .storage = null, .block_count = 0, .read_only = true };
        errors_logged = 0;
        error_value = 0;
    }

    fn expectRejectedEarly(expected: u16, rc: u16, logged: u32) !void {
        try std.testing.expectEqual(expected, rc);
        try std.testing.expectEqual(logged, errors_logged);
        try std.testing.expectEqual(@as(u32, 0), sdramc_calls);
        try std.testing.expect(device.iface == null);
    }

    test "null bd logs and returns null_ptr before touching the controller" {
        installTestHooks();
        reset();
        try expectRejectedEarly(sdram.err_null_ptr, ut_ra8_io_blockdev_sdram_init(null, &state, 64), 1);
    }

    test "null state logs and returns null_ptr" {
        installTestHooks();
        reset();
        try expectRejectedEarly(sdram.err_null_ptr, ut_ra8_io_blockdev_sdram_init(&device, null, 64), 1);
    }

    test "zero blocks is invalid_size" {
        installTestHooks();
        reset();
        try expectRejectedEarly(sdram.err_invalid_size, ut_ra8_io_blockdev_sdram_init(&device, &state, 0), 0);
    }

    test "one block past the window is invalid_size" {
        installTestHooks();
        reset();
        const rc = ut_ra8_io_blockdev_sdram_init(&device, &state, sdram.max_blocks + 1);
        try expectRejectedEarly(sdram.err_invalid_size, rc, 0);
    }

    test "the whole window is accepted" {
        installTestHooks();
        reset();
        try std.testing.expectEqual(sdram.ok, ut_ra8_io_blockdev_sdram_init(&device, &state, 131072));
        try std.testing.expectEqual(@as(u32, 131072), state.block_count);
    }

    test "controller failure is logged and returned, RAM backend untouched" {
        installTestHooks();
        reset();
        sdramc_status = err_io;
        try std.testing.expectEqual(err_io, ut_ra8_io_blockdev_sdram_init(&device, &state, 64));
        try std.testing.expectEqual(@as(u32, 1), errors_logged);
        try std.testing.expectEqual(@as(u32, 0x10A), error_value);
        try std.testing.expect(device.iface == null);
    }

    test "success binds the window as a writable RAM device" {
        installTestHooks();
        reset();
        try std.testing.expectEqual(sdram.ok, ut_ra8_io_blockdev_sdram_init(&device, &state, 64));
        try std.testing.expectEqual(@as(u32, 1), sdramc_calls);
        try std.testing.expect(device.iface == &ram.iface);
        try std.testing.expect(device.ctx == @as(?*anyopaque, @ptrCast(&state)));
        try std.testing.expectEqual(@as(usize, 0x68000000), @intFromPtr(state.storage.?));
        try std.testing.expectEqual(@as(u32, 64), state.block_count);
        try std.testing.expect(!state.read_only);
        try std.testing.expectEqual(@as(u32, 0), errors_logged);
    }

    fn installTestHooks() void {
        io.hooks.sdram.init = ut_ra8_sdramc_init;
        io.hooks.log.emit_error = ut_ra8_log_emit_error;
        io.hooks.log.emit_error_val = ut_ra8_log_emit_error_val;
        io.hooks.log.set_byte_sink = ra8_log_set_byte_sink;
    }
};

pub const init = ra8_io_blockdev_sdram_init;
