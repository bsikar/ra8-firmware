//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! `fw_fs` block-device backend bound to LevelX wear-levelled NOR storage.

const builtin = @import("builtin");
const std = @import("std");
const fw_core = @import("fw_core");
const fw_fs = @import("fw_fs");
pub const lx_types = @import("ra8_wear_level").lx_abi_types;
const nor_api = @import("ra8_wear_level_nor");

pub const SectorReadFn = *const fn (?*lx_types.LX_NOR_FLASH, lx_types.ULONG, [*]lx_types.ULONG) lx_types.UINT;
pub const SectorWriteFn = *const fn (?*lx_types.LX_NOR_FLASH, lx_types.ULONG, [*]lx_types.ULONG) lx_types.UINT;

pub const SectorHooks = struct {
    read: SectorReadFn = defaultSectorRead,
    write: SectorWriteFn = defaultSectorWrite,
};

fn defaultSectorRead(nf: ?*lx_types.LX_NOR_FLASH, sec: lx_types.ULONG, buf: [*]lx_types.ULONG) lx_types.UINT {
    return nor_api.fw_wl_nor_sector_read(nf, sec, @ptrCast(buf));
}

fn defaultSectorWrite(nf: ?*lx_types.LX_NOR_FLASH, sec: lx_types.ULONG, buf: [*]lx_types.ULONG) lx_types.UINT {
    return nor_api.fw_wl_nor_sector_write(nf, sec, @ptrCast(buf));
}

var sector_hooks: SectorHooks = .{};

pub fn setSectorHooks(next: SectorHooks) void {
    sector_hooks = next;
}

fn emitErr(msg: [:0]const u8) void {
    if (!builtin.is_test) fw_core.log.emitError(tag, msg.ptr);
}
const tag = "lx_fs_be";

const lx_fsbe_sector_bytes: u32 = 512;
const lx_fsbe_erased_byte: u8 = 0xFF;

comptime {
    std.debug.assert(@as(u32, lx_types.lx_nor_sector_size) * @as(u32, @sizeOf(lx_types.ULONG)) == lx_fsbe_sector_bytes);
}

/// One-sector `ULONG`-aligned bounce buffer for LevelX transfers.
/// Serialised by `fw_fs` itself.
var s_lx_fsbe_bounce: [lx_types.lx_nor_sector_size]lx_types.ULONG = @splat(0);

fn internalUsableSectors(nor_flash: *const lx_types.LX_NOR_FLASH) u64 {
    const phys_per_block: u64 = @intCast(nor_flash.lx_nor_flash_physical_sectors_per_block);
    if (phys_per_block <= 1) return 0;
    const total_blocks: u64 = @intCast(nor_flash.lx_nor_flash_total_blocks);
    return total_blocks *| (phys_per_block - 1);
}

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

    const nor_flash: *lx_types.LX_NOR_FLASH = @ptrCast(@alignCast(raw_ctx));
    const end_lba = std.math.add(u64, lba, @as(u64, count)) catch {
        return fw_core.err.out_of_range;
    };
    if (end_lba > internalUsableSectors(nor_flash) or end_lba > std.math.maxInt(lx_types.ULONG)) {
        return fw_core.err.out_of_range;
    }

    const sector_bytes: usize = lx_fsbe_sector_bytes;
    if (std.math.mul(usize, @as(usize, count), sector_bytes) == error.Overflow) {
        return fw_core.err.out_of_range;
    }
    var i: u32 = 0;
    while (i < count) : (i += 1) {
        const dst = buf + @as(usize, i) * sector_bytes;
        const rc = sector_hooks.read(
            nor_flash,
            @as(lx_types.ULONG, @intCast(lba + @as(u64, i))),
            &s_lx_fsbe_bounce,
        );
        if (rc == lx_types.lx_sector_not_found) {
            @memset(dst[0..sector_bytes], lx_fsbe_erased_byte);
        } else if (rc != lx_types.lx_success) {
            return fw_core.err.hw_init_failed;
        } else {
            const src_bytes: [*]const u8 = @ptrCast(&s_lx_fsbe_bounce);
            @memcpy(dst[0..sector_bytes], src_bytes[0..sector_bytes]);
        }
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

    const nor_flash: *lx_types.LX_NOR_FLASH = @ptrCast(@alignCast(raw_ctx));
    const end_lba = std.math.add(u64, lba, @as(u64, count)) catch {
        return fw_core.err.out_of_range;
    };
    if (end_lba > internalUsableSectors(nor_flash) or end_lba > std.math.maxInt(lx_types.ULONG)) {
        return fw_core.err.out_of_range;
    }

    const sector_bytes: usize = lx_fsbe_sector_bytes;
    if (std.math.mul(usize, @as(usize, count), sector_bytes) == error.Overflow) {
        return fw_core.err.out_of_range;
    }
    var i: u32 = 0;
    while (i < count) : (i += 1) {
        const src = buf + @as(usize, i) * sector_bytes;
        const dst_bytes: [*]u8 = @ptrCast(&s_lx_fsbe_bounce);
        @memcpy(dst_bytes[0..sector_bytes], src[0..sector_bytes]);
        const rc = sector_hooks.write(
            nor_flash,
            @as(lx_types.ULONG, @intCast(lba + @as(u64, i))),
            &s_lx_fsbe_bounce,
        );
        if (rc != lx_types.lx_success) {
            return fw_core.err.hw_init_failed;
        }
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

    const nor_flash: *const lx_types.LX_NOR_FLASH = @ptrCast(@alignCast(raw_ctx));
    const usable = internalUsableSectors(nor_flash);
    if (usable == 0) {
        return fw_core.err.not_initialized;
    }
    block_count.* = usable;
    block_size.* = lx_fsbe_sector_bytes;
    return fw_core.err.ok;
}

/// Expose an open LevelX NOR flash as an `fw_fs` block-device backend.
pub fn lx_fs_backend_bind(
    nor_flash: ?*lx_types.LX_NOR_FLASH,
    out: ?*fw_fs.Backend,
) fw_fs.Err {
    const flash = nor_flash orelse {
        emitErr("nor_flash");
        return fw_core.err.null_ptr;
    };
    const backend = out orelse {
        emitErr("out");
        return fw_core.err.null_ptr;
    };
    if (internalUsableSectors(flash) == 0) {
        return fw_core.err.not_initialized;
    }
    backend.read_block = @ptrCast(&internalReadBlock);
    backend.write_block = @ptrCast(&internalWriteBlock);
    backend.get_capacity = @ptrCast(&internalGetCapacity);
    backend.erase_blocks = null;
    backend.ctx = flash;
    return fw_core.err.ok;
}

test {
    _ = levelx_port_tests;
}

const levelx_port_tests = struct {
    const backend = @import("lx_fs_backend.zig");

    var stub_read_rc: lx_types.UINT = lx_types.lx_success;
    var stub_write_rc: lx_types.UINT = lx_types.lx_success;
    var stub_sector_data: [512]u8 = @splat(0);

    fn stubSectorRead(
        _: ?*lx_types.LX_NOR_FLASH,
        _: lx_types.ULONG,
        buffer: [*]lx_types.ULONG,
    ) lx_types.UINT {
        if (stub_read_rc == lx_types.lx_success) {
            const dst: [*]u8 = @ptrCast(buffer);
            @memcpy(dst[0..512], &stub_sector_data);
        }
        return stub_read_rc;
    }

    fn stubSectorWrite(
        _: ?*lx_types.LX_NOR_FLASH,
        _: lx_types.ULONG,
        buffer: [*]lx_types.ULONG,
    ) lx_types.UINT {
        if (stub_write_rc == lx_types.lx_success) {
            const src: [*]const u8 = @ptrCast(buffer);
            @memcpy(&stub_sector_data, src[0..512]);
        }
        return stub_write_rc;
    }

    test "lx_fs_backend_bind validates pointers and geometry" {
        backend.setSectorHooks(.{ .read = stubSectorRead, .write = stubSectorWrite });
        var flash: lx_types.LX_NOR_FLASH = .{};
        var be: fw_fs.Backend = .{};

        try std.testing.expectEqual(fw_core.err.null_ptr, backend.lx_fs_backend_bind(null, &be));
        try std.testing.expectEqual(fw_core.err.null_ptr, backend.lx_fs_backend_bind(&flash, null));
        try std.testing.expectEqual(fw_core.err.not_initialized, backend.lx_fs_backend_bind(&flash, &be));

        flash.lx_nor_flash_total_blocks = 8;
        flash.lx_nor_flash_physical_sectors_per_block = 7;
        try std.testing.expectEqual(fw_core.err.ok, backend.lx_fs_backend_bind(&flash, &be));
        try std.testing.expect(be.erase_blocks == null);

        var blocks: u64 = 0;
        var blk_size: u32 = 0;
        try std.testing.expectEqual(fw_core.err.ok, be.get_capacity.?(be.ctx, &blocks, &blk_size));
        try std.testing.expectEqual(@as(u64, 48), blocks);
        try std.testing.expectEqual(@as(u32, 512), blk_size);
    }

    test "lx_fs_backend read/write handles unmapped, valid, and out-of-range sectors" {
        backend.setSectorHooks(.{ .read = stubSectorRead, .write = stubSectorWrite });
        var flash: lx_types.LX_NOR_FLASH = .{};
        flash.lx_nor_flash_total_blocks = 4;
        flash.lx_nor_flash_physical_sectors_per_block = 3;
        var be: fw_fs.Backend = .{};
        try std.testing.expectEqual(fw_core.err.ok, backend.lx_fs_backend_bind(&flash, &be));

        var buf: [512]u8 = @splat(0x11);
        stub_read_rc = lx_types.lx_sector_not_found;
        try std.testing.expectEqual(fw_core.err.ok, be.read_block.?(be.ctx, 0, 1, &buf));
        try std.testing.expectEqual(@as(u8, 0xFF), buf[0]);
        try std.testing.expectEqual(@as(u8, 0xFF), buf[511]);

        var src: [512]u8 = @splat(0xA5);
        stub_write_rc = lx_types.lx_success;
        try std.testing.expectEqual(fw_core.err.ok, be.write_block.?(be.ctx, 1, 1, &src));
        backend.setSectorHooks(.{ .read = stubSectorRead, .write = stubSectorWrite });
        stub_read_rc = lx_types.lx_success;
        try std.testing.expectEqual(fw_core.err.ok, be.read_block.?(be.ctx, 1, 1, &buf));
        try std.testing.expectEqual(@as(u8, 0xA5), buf[0]);

        try std.testing.expectEqual(fw_core.err.out_of_range, be.read_block.?(be.ctx, 8, 1, &buf));
        try std.testing.expectEqual(fw_core.err.out_of_range, be.write_block.?(be.ctx, 8, 1, &src));
    }
};
