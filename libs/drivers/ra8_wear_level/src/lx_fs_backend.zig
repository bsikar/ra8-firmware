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
) callconv(.c) fw_fs.Err {
    const raw_ctx = ctx_opt orelse {
        emitErr("ctx");
        return fw_core.err.k_ra8_err_null_ptr;
    };
    const buf = buf_opt orelse {
        emitErr("buf");
        return fw_core.err.k_ra8_err_null_ptr;
    };

    const nor_flash: *lx_types.LX_NOR_FLASH = @ptrCast(@alignCast(raw_ctx));
    const end_lba = std.math.add(u64, lba, @as(u64, count)) catch {
        return fw_core.err.k_ra8_err_out_of_range;
    };
    if (end_lba > internalUsableSectors(nor_flash) or end_lba > std.math.maxInt(lx_types.ULONG)) {
        return fw_core.err.k_ra8_err_out_of_range;
    }

    const sector_bytes: usize = lx_fsbe_sector_bytes;
    if (std.math.mul(usize, @as(usize, count), sector_bytes) == error.Overflow) {
        return fw_core.err.k_ra8_err_out_of_range;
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
            return fw_core.err.k_ra8_err_hw_init_failed;
        } else {
            const src_bytes: [*]const u8 = @ptrCast(&s_lx_fsbe_bounce);
            @memcpy(dst[0..sector_bytes], src_bytes[0..sector_bytes]);
        }
    }
    return fw_core.err.k_ra8_ok;
}

fn internalWriteBlock(
    ctx_opt: ?*anyopaque,
    lba: u64,
    count: u32,
    buf_opt: ?[*]const u8,
) callconv(.c) fw_fs.Err {
    const raw_ctx = ctx_opt orelse {
        emitErr("ctx");
        return fw_core.err.k_ra8_err_null_ptr;
    };
    const buf = buf_opt orelse {
        emitErr("buf");
        return fw_core.err.k_ra8_err_null_ptr;
    };

    const nor_flash: *lx_types.LX_NOR_FLASH = @ptrCast(@alignCast(raw_ctx));
    const end_lba = std.math.add(u64, lba, @as(u64, count)) catch {
        return fw_core.err.k_ra8_err_out_of_range;
    };
    if (end_lba > internalUsableSectors(nor_flash) or end_lba > std.math.maxInt(lx_types.ULONG)) {
        return fw_core.err.k_ra8_err_out_of_range;
    }

    const sector_bytes: usize = lx_fsbe_sector_bytes;
    if (std.math.mul(usize, @as(usize, count), sector_bytes) == error.Overflow) {
        return fw_core.err.k_ra8_err_out_of_range;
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
            return fw_core.err.k_ra8_err_hw_init_failed;
        }
    }
    return fw_core.err.k_ra8_ok;
}

fn internalGetCapacity(
    ctx_opt: ?*anyopaque,
    block_count_opt: ?*u64,
    block_size_opt: ?*u32,
) callconv(.c) fw_fs.Err {
    const raw_ctx = ctx_opt orelse {
        emitErr("ctx");
        return fw_core.err.k_ra8_err_null_ptr;
    };
    const block_count = block_count_opt orelse {
        emitErr("block_count");
        return fw_core.err.k_ra8_err_null_ptr;
    };
    const block_size = block_size_opt orelse {
        emitErr("block_size");
        return fw_core.err.k_ra8_err_null_ptr;
    };

    const nor_flash: *const lx_types.LX_NOR_FLASH = @ptrCast(@alignCast(raw_ctx));
    const usable = internalUsableSectors(nor_flash);
    if (usable == 0) {
        return fw_core.err.k_ra8_err_not_initialized;
    }
    block_count.* = usable;
    block_size.* = lx_fsbe_sector_bytes;
    return fw_core.err.k_ra8_ok;
}

/// Expose an open LevelX NOR flash as an `fw_fs` block-device backend.
pub fn lx_fs_backend_bind(
    nor_flash: ?*lx_types.LX_NOR_FLASH,
    out: ?*fw_fs.Backend,
) fw_fs.Err {
    const flash = nor_flash orelse {
        emitErr("nor_flash");
        return fw_core.err.k_ra8_err_null_ptr;
    };
    const backend = out orelse {
        emitErr("out");
        return fw_core.err.k_ra8_err_null_ptr;
    };
    if (internalUsableSectors(flash) == 0) {
        return fw_core.err.k_ra8_err_not_initialized;
    }
    backend.read_block = @ptrCast(&internalReadBlock);
    backend.write_block = @ptrCast(&internalWriteBlock);
    backend.get_capacity = @ptrCast(&internalGetCapacity);
    backend.erase_blocks = null;
    backend.ctx = flash;
    return fw_core.err.k_ra8_ok;
}
