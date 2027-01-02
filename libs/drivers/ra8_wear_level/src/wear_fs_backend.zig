//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! `fw_fs` block-device backend bound to wear-levelled NOR storage (`NorPartition`).

const builtin = @import("builtin");
const std = @import("std");
const fw_core = @import("fw_core");
const fw_fs = @import("fw_fs");
const wl = @import("ra8_wear_level");
const wl_nor = @import("ra8_wear_level_nor");

pub const sector_bytes: u32 = wl_nor.sector_bytes;
pub const erased_byte: u8 = 0xFF;

pub const SectorReadFn = *const fn (*wl_nor.NorPartition, u32, *[sector_bytes]u8) wl.Error!void;
pub const SectorWriteFn = *const fn (*wl_nor.NorPartition, u32, *const [sector_bytes]u8) wl.Error!void;

pub const SectorHooks = struct {
    read: SectorReadFn = defaultSectorRead,
    write: SectorWriteFn = defaultSectorWrite,
};

fn defaultSectorRead(part: *wl_nor.NorPartition, sec: u32, buf: *[sector_bytes]u8) wl.Error!void {
    return part.readSector(sec, buf);
}

fn defaultSectorWrite(part: *wl_nor.NorPartition, sec: u32, buf: *const [sector_bytes]u8) wl.Error!void {
    return part.writeSector(sec, buf);
}

var sector_hooks: SectorHooks = .{};

pub fn setSectorHooks(next: SectorHooks) void {
    sector_hooks = next;
}

pub fn resetSectorHooks() void {
    sector_hooks = .{};
}

fn emitErr(msg: [:0]const u8) void {
    if (!builtin.is_test) fw_core.log.emitError(tag, msg.ptr);
}
const tag = "wear_fs_be";

fn internalReadBlock(
    ctx_opt: ?*anyopaque,
    lba: u64,
    count: u32,
    buf_opt: ?[*]u8,
) fw_fs.Err {
    const raw_ctx = ctx_opt orelse {
        emitErr("ctx");
        return fw_core.err.null_ptr;
    };
    const buf = buf_opt orelse {
        emitErr("buf");
        return fw_core.err.null_ptr;
    };

    const part: *wl_nor.NorPartition = @ptrCast(@alignCast(raw_ctx));
    const end_lba = std.math.add(u64, lba, @as(u64, count)) catch {
        return fw_core.err.out_of_range;
    };
    if (end_lba > part.usableSectors() or end_lba > std.math.maxInt(u32)) {
        return fw_core.err.out_of_range;
    }

    const sec_sz: usize = sector_bytes;
    if (std.math.mul(usize, @as(usize, count), sec_sz) == error.Overflow) {
        return fw_core.err.out_of_range;
    }
    var i: u32 = 0;
    while (i < count) : (i += 1) {
        const dst: *[sector_bytes]u8 = @ptrCast(buf + @as(usize, i) * sec_sz);
        sector_hooks.read(part, @intCast(lba + @as(u64, i)), dst) catch |err| {
            if (err == wl.Error.SectorNotFound) {
                @memset(dst, erased_byte);
            } else {
                return fw_core.err.hw_init_failed;
            }
        };
    }
    return fw_core.err.ok;
}

fn internalWriteBlock(
    ctx_opt: ?*anyopaque,
    lba: u64,
    count: u32,
    buf_opt: ?[*]const u8,
) fw_fs.Err {
    const raw_ctx = ctx_opt orelse {
        emitErr("ctx");
        return fw_core.err.null_ptr;
    };
    const buf = buf_opt orelse {
        emitErr("buf");
        return fw_core.err.null_ptr;
    };

    const part: *wl_nor.NorPartition = @ptrCast(@alignCast(raw_ctx));
    const end_lba = std.math.add(u64, lba, @as(u64, count)) catch {
        return fw_core.err.out_of_range;
    };
    if (end_lba > part.usableSectors() or end_lba > std.math.maxInt(u32)) {
        return fw_core.err.out_of_range;
    }

    const sec_sz: usize = sector_bytes;
    if (std.math.mul(usize, @as(usize, count), sec_sz) == error.Overflow) {
        return fw_core.err.out_of_range;
    }
    var i: u32 = 0;
    while (i < count) : (i += 1) {
        const src: *const [sector_bytes]u8 = @ptrCast(buf + @as(usize, i) * sec_sz);
        sector_hooks.write(part, @intCast(lba + @as(u64, i)), src) catch {
            return fw_core.err.hw_init_failed;
        };
    }
    return fw_core.err.ok;
}

fn internalGetCapacity(
    ctx_opt: ?*anyopaque,
    block_count_opt: ?*u64,
    block_size_opt: ?*u32,
) fw_fs.Err {
    const raw_ctx = ctx_opt orelse {
        emitErr("ctx");
        return fw_core.err.null_ptr;
    };
    const block_count = block_count_opt orelse {
        emitErr("block_count");
        return fw_core.err.null_ptr;
    };
    const block_size = block_size_opt orelse {
        emitErr("block_size");
        return fw_core.err.null_ptr;
    };

    const part: *const wl_nor.NorPartition = @ptrCast(@alignCast(raw_ctx));
    const usable = part.usableSectors();
    if (usable == 0) {
        return fw_core.err.not_initialized;
    }
    block_count.* = usable;
    block_size.* = sector_bytes;
    return fw_core.err.ok;
}

/// Expose an open wear-levelled `NorPartition` as an `fw_fs` block-device backend.
pub fn bind(
    partition: ?*wl_nor.NorPartition,
    out: ?*fw_fs.Backend,
) fw_fs.Err {
    const part = partition orelse {
        emitErr("partition");
        return fw_core.err.null_ptr;
    };
    const backend = out orelse {
        emitErr("out");
        return fw_core.err.null_ptr;
    };
    if (part.usableSectors() == 0) {
        return fw_core.err.not_initialized;
    }
    backend.read_block = @ptrCast(&internalReadBlock);
    backend.write_block = @ptrCast(&internalWriteBlock);
    backend.get_capacity = @ptrCast(&internalGetCapacity);
    backend.erase_blocks = null;
    backend.ctx = part;
    return fw_core.err.ok;
}

test {
    _ = wear_fs_backend_tests;
}

const wear_fs_backend_tests = struct {
    const backend = @import("wear_fs_backend.zig");

    var stub_read_err: ?wl.Error = null;
    var stub_write_err: ?wl.Error = null;
    var stub_sector_data: [sector_bytes]u8 = @splat(0);

    fn stubSectorRead(_: *wl_nor.NorPartition, _: u32, buf: *[sector_bytes]u8) wl.Error!void {
        if (stub_read_err) |e| return e;
        @memcpy(buf, &stub_sector_data);
    }

    fn stubSectorWrite(_: *wl_nor.NorPartition, _: u32, buf: *const [sector_bytes]u8) wl.Error!void {
        if (stub_write_err) |e| return e;
        @memcpy(&stub_sector_data, buf);
    }

    fn fakeOpenPartition(usable: u32) wl_nor.NorPartition {
        var part: wl_nor.NorPartition = .{};
        part.opened = true;
        part.store.usable_sectors = usable;
        return part;
    }

    test "wear_fs_backend.bind validates pointers and open state" {
        backend.setSectorHooks(.{ .read = stubSectorRead, .write = stubSectorWrite });
        defer backend.resetSectorHooks();

        var unopened: wl_nor.NorPartition = .{};
        var be: fw_fs.Backend = .{};

        try std.testing.expectEqual(fw_core.err.null_ptr, backend.bind(null, &be));
        try std.testing.expectEqual(fw_core.err.null_ptr, backend.bind(&unopened, null));
        try std.testing.expectEqual(fw_core.err.not_initialized, backend.bind(&unopened, &be));

        var part = fakeOpenPartition(48);
        try std.testing.expectEqual(fw_core.err.ok, backend.bind(&part, &be));
        try std.testing.expect(be.erase_blocks == null);

        var blocks: u64 = 0;
        var blk_size: u32 = 0;
        try std.testing.expectEqual(fw_core.err.ok, be.get_capacity.?(be.ctx, &blocks, &blk_size));
        try std.testing.expectEqual(@as(u64, 48), blocks);
        try std.testing.expectEqual(@as(u32, 512), blk_size);
    }

    test "wear_fs_backend read/write handles unmapped, valid, and out-of-range sectors" {
        backend.setSectorHooks(.{ .read = stubSectorRead, .write = stubSectorWrite });
        defer backend.resetSectorHooks();

        var part = fakeOpenPartition(8);
        var be: fw_fs.Backend = .{};
        try std.testing.expectEqual(fw_core.err.ok, backend.bind(&part, &be));

        var buf: [512]u8 = @splat(0x11);
        stub_read_err = wl.Error.SectorNotFound;
        try std.testing.expectEqual(fw_core.err.ok, be.read_block.?(be.ctx, 0, 1, &buf));
        try std.testing.expectEqual(@as(u8, 0xFF), buf[0]);
        try std.testing.expectEqual(@as(u8, 0xFF), buf[511]);

        var src: [512]u8 = @splat(0xA5);
        stub_write_err = null;
        try std.testing.expectEqual(fw_core.err.ok, be.write_block.?(be.ctx, 1, 1, &src));
        stub_read_err = null;
        try std.testing.expectEqual(fw_core.err.ok, be.read_block.?(be.ctx, 1, 1, &buf));
        try std.testing.expectEqual(@as(u8, 0xA5), buf[0]);

        try std.testing.expectEqual(fw_core.err.out_of_range, be.read_block.?(be.ctx, 8, 1, &buf));
        try std.testing.expectEqual(fw_core.err.out_of_range, be.write_block.?(be.ctx, 8, 1, &src));
    }
};
