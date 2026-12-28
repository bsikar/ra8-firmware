//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Composition root for the `libs/core/if` facade surface: the four peripheral
//! facades in one module, so a consumer that wants clock, rng, gpio and uart
//! in one compilation gets them without four claims on `internal/root.zig`.
//! The fs and path facades stay out on purpose: they carry the `fw_os`
//! translation the library root already wires, and no proof or image in this
//! tree needs them freestanding.
//!
//! The installed `if` archive is unchanged; this file is a module root for
//! consumers that compose the facades in Zig, not a new artifact.

pub const clock = @import("fw_if_clock.zig");
pub const rng = @import("fw_if_rng.zig");
pub const gpio = @import("fw_if_gpio.zig");
pub const uart = @import("fw_if_uart.zig");
pub const i2c_bus_ops = @import("i2c_bus_ops.zig");
pub const spi_bus_ops = @import("spi_bus_ops.zig");
pub const blockdev = @import("blockdev.zig");
const api = @import("fw_if_api");
pub const err_mod = api.err_mod;
pub const Error = api.Error;
pub const stream = @import("stream.zig");
pub const vfs = api.vfs;
pub const BlockDevice = blockdev.BlockDevice;
pub const ByteStream = stream.ByteStream;
pub const Vfs = api.Vfs;

test {
    _ = err_mod;
    _ = blockdev;
    _ = stream;
    _ = vfs;
    _ = unit_tests;
}

const unit_tests = struct {
    const std = @import("std");
    const fw_if = @import("facade.zig");

    test "bus_ops structs match expected C pointer layouts" {
        try std.testing.expectEqual(4 * @sizeOf(usize), @sizeOf(fw_if.i2c_bus_ops.BusOps));
        try std.testing.expectEqual(2 * @sizeOf(usize), @sizeOf(fw_if.spi_bus_ops.BusOps));
        const i2c_default: fw_if.i2c_bus_ops.BusOps = .{};
        try std.testing.expect(i2c_default.write == null);
        try std.testing.expect(i2c_default.ctx == null);
        const spi_default: fw_if.spi_bus_ops.BusOps = .{};
        try std.testing.expect(spi_default.xfer8 == null);
        try std.testing.expect(spi_default.ctx == null);
    }

    test "blockdev dispatch guards null/unbound handles and optional erase/sync" {
        const bd_mod = fw_if.blockdev;
        var cap_out: bd_mod.Caps = .{};
        var buf = [_]u8{ 0, 0, 0, 0 };
        try std.testing.expectEqual(bd_mod.err_null_ptr, bd_mod.read(null, 0, 1, &buf));
        try std.testing.expectEqual(bd_mod.err_null_ptr, bd_mod.getCaps(null, &cap_out));

        const unbound: bd_mod.Device = .{};
        try std.testing.expectEqual(bd_mod.err_not_initialized, bd_mod.read(&unbound, 0, 1, &buf));
        try std.testing.expectEqual(bd_mod.err_not_initialized, bd_mod.write(&unbound, 0, 1, &buf));
        try std.testing.expectEqual(bd_mod.err_not_initialized, bd_mod.erase(&unbound, 0, 1));
        try std.testing.expectEqual(bd_mod.err_not_initialized, bd_mod.getCaps(&unbound, &cap_out));
        try std.testing.expectEqual(bd_mod.err_not_initialized, bd_mod.sync(&unbound));

        const H = struct {
            fn read(_: ?*anyopaque, _: u32, _: u32, _: ?[*]u8) callconv(.c) u16 {
                return bd_mod.err_ok;
            }
            fn write(_: ?*anyopaque, _: u32, _: u32, _: ?[*]const u8) callconv(.c) u16 {
                return bd_mod.err_ok;
            }
            fn getCaps(_: ?*const anyopaque, out: ?*bd_mod.Caps) callconv(.c) u16 {
                out.?.* = .{
                    .block_count = 4,
                    .erase_unit_blocks = 1,
                    .program_size_bytes = bd_mod.block_bytes,
                    .logical_block_bytes = bd_mod.block_bytes,
                    .erase_value = bd_mod.erase_value_zero,
                };
                return bd_mod.err_ok;
            }
        };
        const iface: bd_mod.Iface = .{ .read = H.read, .write = H.write, .get_caps = H.getCaps };
        const bound: bd_mod.Device = .{ .iface = &iface, .ctx = null };
        try std.testing.expectEqual(bd_mod.err_not_supported, bd_mod.erase(&bound, 0, 1));
        try std.testing.expectEqual(bd_mod.err_ok, bd_mod.sync(&bound));
        try std.testing.expectEqual(bd_mod.err_ok, bd_mod.getCaps(&bound, &cap_out));
        try std.testing.expectEqual(@as(u32, 4), cap_out.block_count);
    }

    test "stream dispatch guards null/unbound handles and optional flush" {
        const st_mod = fw_if.stream;
        var written: u32 = 0;
        const data = [_]u8{ 1, 2, 3 };
        try std.testing.expectEqual(st_mod.err_null_ptr, st_mod.dispatchWrite(null, &data, data.len, &written));
        try std.testing.expectEqual(st_mod.err_null_ptr, st_mod.dispatchFlush(null));

        const unbound: st_mod.Stream = .{};
        try std.testing.expectEqual(st_mod.err_not_initialized, st_mod.dispatchWrite(&unbound, &data, data.len, &written));
        try std.testing.expectEqual(st_mod.err_not_initialized, st_mod.dispatchFlush(&unbound));

        const H = struct {
            fn write(_: ?*anyopaque, _: ?[*]const u8, len: u32, out_w: ?*u32) callconv(.c) u16 {
                if (out_w) |slot| slot.* = len;
                return st_mod.err_ok;
            }
        };
        const iface: st_mod.Iface = .{ .write = H.write };
        const bound: st_mod.Stream = .{ .iface = &iface, .ctx = null };
        try std.testing.expectEqual(st_mod.err_ok, st_mod.dispatchWrite(&bound, &data, data.len, &written));
        try std.testing.expectEqual(@as(u32, 3), written);
        try std.testing.expectEqual(st_mod.err_ok, st_mod.dispatchFlush(&bound));
    }
};
