//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Portable LBA block-device seam: native Zig `BlockDevice` vtable DI seam
//! plus C-ABI compat structs (`Device`, `Iface`, `Caps`) for external callers.

const std = @import("std");
const self_mod = @This();

pub const Error = error{
    NoMem,
    InvalidArg,
    InvalidState,
    InvalidSize,
    NotFound,
    NotSupported,
    Busy,
    Exists,
    NotInitialized,
    NotEmpty,
    AccessDenied,
    HwError,
    OutOfRange,
    ProtocolError,
    ValidationFailed,
    NullPtr,
    Unknown,
};

fn fromCode(code: u16) Error!void {
    return switch (code) {
        0 => {},
        0x102 => error.NoMem,
        0x103 => error.InvalidArg,
        0x104 => error.InvalidState,
        0x105 => error.InvalidSize,
        0x106 => error.NotFound,
        0x107 => error.NotSupported,
        0x109 => error.Busy,
        0x10C => error.Exists,
        0x10F => error.NotInitialized,
        0x111 => error.NotEmpty,
        0x112 => error.AccessDenied,
        0x204 => error.HwError,
        0x208 => error.OutOfRange,
        0x406 => error.ProtocolError,
        0x501 => error.ValidationFailed,
        0x504 => error.NullPtr,
        else => error.Unknown,
    };
}

pub const block_bytes: u16 = 512;
pub const erase_value_zero: u8 = 0x00;
pub const erase_value_ones: u8 = 0xFF;

pub const err_ok: u16 = 0;
pub const err_not_supported: u16 = 0x107;
pub const err_not_initialized: u16 = 0x10F;
pub const err_null_ptr: u16 = 0x504;

/// Block device geometry and capability descriptor.
pub const Caps = extern struct {
    block_count: u32 = 0,
    erase_unit_blocks: u32 = 0,
    program_size_bytes: u32 = 0,
    logical_block_bytes: u16 = 0,
    erase_value: u8 = 0,
    must_erase_before_write: bool = false,
    read_only: bool = false,
};

/// Idiomatic Zig vtable DI seam for LBA block devices.
pub const BlockDevice = struct {
    ptr: *anyopaque,
    vtable: *const VTable,

    pub const VTable = struct {
        read: *const fn (ctx: *anyopaque, lba: u32, count: u32, dst: []u8) Error!void,
        write: *const fn (ctx: *anyopaque, lba: u32, count: u32, src: []const u8) Error!void,
        erase: ?*const fn (ctx: *anyopaque, lba: u32, count: u32) Error!void = null,
        getCaps: *const fn (ctx: *anyopaque) Error!Caps,
        sync: ?*const fn (ctx: *anyopaque) Error!void = null,
    };

    /// Bind any pointer `*T` implementing `read`, `write`, `getCaps` (and
    /// optional `erase`, `sync`) to a `BlockDevice` vtable at comptime.
    pub fn init(pointer: anytype) BlockDevice {
        const Ptr = @TypeOf(pointer);
        const info = @typeInfo(Ptr);
        if (info != .pointer or info.pointer.size != .one) {
            @compileError("BlockDevice.init expects a single-item pointer");
        }
        const T = info.pointer.child;
        const Impl = struct {
            fn readFn(ctx: *anyopaque, lba: u32, count: u32, dst: []u8) Error!void {
                const self: Ptr = @ptrCast(@alignCast(ctx));
                return self.read(lba, count, dst);
            }
            fn writeFn(ctx: *anyopaque, lba: u32, count: u32, src: []const u8) Error!void {
                const self: Ptr = @ptrCast(@alignCast(ctx));
                return self.write(lba, count, src);
            }
            fn eraseFn(ctx: *anyopaque, lba: u32, count: u32) Error!void {
                const self: Ptr = @ptrCast(@alignCast(ctx));
                return self.erase(lba, count);
            }
            fn getCapsFn(ctx: *anyopaque) Error!Caps {
                const self: Ptr = @ptrCast(@alignCast(ctx));
                return self.getCaps();
            }
            fn syncFn(ctx: *anyopaque) Error!void {
                const self: Ptr = @ptrCast(@alignCast(ctx));
                return self.sync();
            }
            const vtable: VTable = .{
                .read = readFn,
                .write = writeFn,
                .erase = if (@hasDecl(T, "erase")) eraseFn else null,
                .getCaps = getCapsFn,
                .sync = if (@hasDecl(T, "sync")) syncFn else null,
            };
        };
        return .{
            .ptr = @ptrCast(@constCast(pointer)),
            .vtable = &Impl.vtable,
        };
    }

    /// Adapt a legacy C-ABI `Device` handle into a native Zig `BlockDevice`.
    pub fn fromAbi(dev: *const Device) Error!BlockDevice {
        if (dev.iface == null) return error.NotInitialized;
        const Bridge = struct {
            fn readFn(ctx: *anyopaque, lba: u32, count: u32, dst: []u8) Error!void {
                const d: *const Device = @ptrCast(@alignCast(ctx));
                return fromCode(read(d, lba, count, dst.ptr));
            }
            fn writeFn(ctx: *anyopaque, lba: u32, count: u32, src: []const u8) Error!void {
                const d: *const Device = @ptrCast(@alignCast(ctx));
                return fromCode(write(d, lba, count, src.ptr));
            }
            fn eraseFn(ctx: *anyopaque, lba: u32, count: u32) Error!void {
                const d: *const Device = @ptrCast(@alignCast(ctx));
                return fromCode(erase(d, lba, count));
            }
            fn getCapsFn(ctx: *anyopaque) Error!Caps {
                const d: *const Device = @ptrCast(@alignCast(ctx));
                var caps: Caps = .{};
                try fromCode(self_mod.getCaps(d, &caps));
                return caps;
            }
            fn syncFn(ctx: *anyopaque) Error!void {
                const d: *const Device = @ptrCast(@alignCast(ctx));
                return fromCode(sync(d));
            }
            const vtable: VTable = .{
                .read = readFn,
                .write = writeFn,
                .erase = eraseFn,
                .getCaps = getCapsFn,
                .sync = syncFn,
            };
        };
        return .{
            .ptr = @ptrCast(@constCast(dev)),
            .vtable = &Bridge.vtable,
        };
    }

    pub fn readBlocks(self: BlockDevice, lba: u32, count: u32, dst: []u8) Error!void {
        return self.vtable.read(self.ptr, lba, count, dst);
    }

    pub fn writeBlocks(self: BlockDevice, lba: u32, count: u32, src: []const u8) Error!void {
        return self.vtable.write(self.ptr, lba, count, src);
    }

    pub fn eraseBlocks(self: BlockDevice, lba: u32, count: u32) Error!void {
        const op = self.vtable.erase orelse return error.NotSupported;
        return op(self.ptr, lba, count);
    }

    pub fn getCaps(self: BlockDevice) Error!Caps {
        return self.vtable.getCaps(self.ptr);
    }

    pub fn syncDevice(self: BlockDevice) Error!void {
        const op = self.vtable.sync orelse return;
        return op(self.ptr);
    }
};

// C-ABI compat surface for external callers until final integration.

pub const ReadFn = *const fn (ctx: ?*anyopaque, lba: u32, count: u32, buf: ?[*]u8) callconv(.c) u16;
pub const WriteFn = *const fn (ctx: ?*anyopaque, lba: u32, count: u32, buf: ?[*]const u8) callconv(.c) u16;
pub const EraseFn = *const fn (ctx: ?*anyopaque, lba: u32, count: u32) callconv(.c) u16;
pub const GetCapsFn = *const fn (ctx: ?*const anyopaque, out: ?*Caps) callconv(.c) u16;
pub const SyncFn = *const fn (ctx: ?*anyopaque) callconv(.c) u16;

pub const Iface = extern struct {
    read: ?ReadFn = null,
    write: ?WriteFn = null,
    erase: ?EraseFn = null,
    get_caps: ?GetCapsFn = null,
    sync: ?SyncFn = null,
};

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

test "BlockDevice comptime vtable DI seam" {
    const testing = std.testing;
    const RamDisk = struct {
        storage: [2 * block_bytes]u8 = @splat(0),

        pub fn read(self: *@This(), lba: u32, count: u32, dst: []u8) Error!void {
            if (lba + count > 2) return error.OutOfRange;
            const start = @as(usize, lba) * block_bytes;
            const len = @as(usize, count) * block_bytes;
            if (dst.len < len) return error.InvalidSize;
            @memcpy(dst[0..len], self.storage[start .. start + len]);
        }

        pub fn write(self: *@This(), lba: u32, count: u32, src: []const u8) Error!void {
            if (lba + count > 2) return error.OutOfRange;
            const start = @as(usize, lba) * block_bytes;
            const len = @as(usize, count) * block_bytes;
            if (src.len < len) return error.InvalidSize;
            @memcpy(self.storage[start .. start + len], src[0..len]);
        }

        pub fn getCaps(_: *@This()) Error!Caps {
            return .{
                .block_count = 2,
                .erase_unit_blocks = 1,
                .program_size_bytes = block_bytes,
                .logical_block_bytes = block_bytes,
            };
        }
    };

    var ram: RamDisk = .{};
    const bd = BlockDevice.init(&ram);
    var src: [block_bytes]u8 = @splat(0x5A);
    var dst: [block_bytes]u8 = @splat(0);
    try bd.writeBlocks(1, 1, &src);
    try bd.readBlocks(1, 1, &dst);
    try testing.expectEqualSlices(u8, &src, &dst);
    try testing.expectError(error.NotSupported, bd.eraseBlocks(0, 1));
    try bd.syncDevice();
    const caps = try bd.getCaps();
    try testing.expectEqual(@as(u32, 2), caps.block_count);
}
