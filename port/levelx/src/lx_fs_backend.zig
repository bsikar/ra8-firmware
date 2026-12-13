//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! `ra8_fs` block-device trampolines onto LevelX wear-levelled NOR storage
//! (`port/levelx/inc/lx_fs_backend.h`).

const std = @import("std");
const c = @import("c");

const tag: [*:0]const u8 = "lx_fs_be";

const k_lx_fsbe_sector_bytes: u32 = 512;
const k_lx_fsbe_erased_byte: u8 = 0xFF;

comptime {
    std.debug.assert(@as(u32, c.LX_NOR_SECTOR_SIZE) * @as(u32, @sizeOf(c.ULONG)) == k_lx_fsbe_sector_bytes);
}

/// One-sector `ULONG`-aligned bounce buffer for LevelX transfers.
/// Serialised by `ra8_fs` itself.
var s_lx_fsbe_bounce: [c.LX_NOR_SECTOR_SIZE]c.ULONG = @splat(0);

fn internalUsableSectors(nor_flash: *const c.LX_NOR_FLASH) u64 {
    const phys_per_block: u64 = @intCast(nor_flash.lx_nor_flash_physical_sectors_per_block);
    if (phys_per_block <= 1) return 0;
    const total_blocks: u64 = @intCast(nor_flash.lx_nor_flash_total_blocks);
    return total_blocks * (phys_per_block - 1);
}

fn checkNullPtr(ptr: anytype, name: [*:0]const u8) bool {
    if (ptr == null) {
        c.ra8_log_emit_error(tag, name);
        return false;
    }
    return true;
}

fn internalReadBlock(
    ctx_opt: ?*anyopaque,
    lba: u64,
    count: u32,
    buf_opt: [*c]u8,
) callconv(.c) c.ra8_err_t {
    if (!checkNullPtr(ctx_opt, "ctx")) return c.k_ra8_err_null_ptr;
    if (!checkNullPtr(buf_opt, "buf")) return c.k_ra8_err_null_ptr;

    const nor_flash: *c.LX_NOR_FLASH = @ptrCast(@alignCast(ctx_opt.?));
    const buf: [*]u8 = @ptrCast(buf_opt);
    if ((lba + @as(u64, count)) > internalUsableSectors(nor_flash)) {
        return c.k_ra8_err_out_of_range;
    }

    const sector_bytes: usize = k_lx_fsbe_sector_bytes;
    var i: u32 = 0;
    while (i < count) : (i += 1) {
        const dst = buf + @as(usize, i) * sector_bytes;
        const rc = c.lx_nor_flash_sector_read(
            nor_flash,
            @as(c.ULONG, @intCast(lba + @as(u64, i))),
            &s_lx_fsbe_bounce[0],
        );
        if (rc == @as(c.UINT, c.LX_SECTOR_NOT_FOUND)) {
            @memset(dst[0..sector_bytes], k_lx_fsbe_erased_byte);
        } else if (rc != @as(c.UINT, c.LX_SUCCESS)) {
            return c.k_ra8_err_hw_init_failed;
        } else {
            const src_bytes: [*]const u8 = @ptrCast(&s_lx_fsbe_bounce[0]);
            @memcpy(dst[0..sector_bytes], src_bytes[0..sector_bytes]);
        }
    }
    return c.k_ra8_ok;
}

fn internalWriteBlock(
    ctx_opt: ?*anyopaque,
    lba: u64,
    count: u32,
    buf_opt: [*c]const u8,
) callconv(.c) c.ra8_err_t {
    if (!checkNullPtr(ctx_opt, "ctx")) return c.k_ra8_err_null_ptr;
    if (!checkNullPtr(buf_opt, "buf")) return c.k_ra8_err_null_ptr;

    const nor_flash: *c.LX_NOR_FLASH = @ptrCast(@alignCast(ctx_opt.?));
    const buf: [*]const u8 = @ptrCast(buf_opt);
    if ((lba + @as(u64, count)) > internalUsableSectors(nor_flash)) {
        return c.k_ra8_err_out_of_range;
    }

    const sector_bytes: usize = k_lx_fsbe_sector_bytes;
    var i: u32 = 0;
    while (i < count) : (i += 1) {
        const src = buf + @as(usize, i) * sector_bytes;
        const dst_bytes: [*]u8 = @ptrCast(&s_lx_fsbe_bounce[0]);
        @memcpy(dst_bytes[0..sector_bytes], src[0..sector_bytes]);
        const rc = c.lx_nor_flash_sector_write(
            nor_flash,
            @as(c.ULONG, @intCast(lba + @as(u64, i))),
            &s_lx_fsbe_bounce[0],
        );
        if (rc != @as(c.UINT, c.LX_SUCCESS)) {
            return c.k_ra8_err_hw_init_failed;
        }
    }
    return c.k_ra8_ok;
}

fn internalGetCapacity(
    ctx_opt: ?*anyopaque,
    block_count_opt: [*c]u64,
    block_size_opt: [*c]u32,
) callconv(.c) c.ra8_err_t {
    if (!checkNullPtr(ctx_opt, "ctx")) return c.k_ra8_err_null_ptr;
    if (!checkNullPtr(block_count_opt, "block_count")) return c.k_ra8_err_null_ptr;
    if (!checkNullPtr(block_size_opt, "block_size")) return c.k_ra8_err_null_ptr;

    const nor_flash: *const c.LX_NOR_FLASH = @ptrCast(@alignCast(ctx_opt.?));
    const usable = internalUsableSectors(nor_flash);
    if (usable == 0) {
        return c.k_ra8_err_not_initialized;
    }
    block_count_opt[0] = usable;
    block_size_opt[0] = k_lx_fsbe_sector_bytes;
    return c.k_ra8_ok;
}

/// Expose an open LevelX NOR flash as an `ra8_fs` block-device backend.
pub export fn lx_fs_backend_bind(
    nor_flash: ?*c.LX_NOR_FLASH,
    out: ?*c.ra8_fs_backend_t,
) callconv(.c) c.ra8_err_t {
    if (!checkNullPtr(nor_flash, "nor_flash")) return c.k_ra8_err_null_ptr;
    if (!checkNullPtr(out, "out")) return c.k_ra8_err_null_ptr;

    const flash = nor_flash.?;
    const backend = out.?;
    if (internalUsableSectors(flash) == 0) {
        return c.k_ra8_err_not_initialized;
    }
    backend.read_block = internalReadBlock;
    backend.write_block = internalWriteBlock;
    backend.get_capacity = internalGetCapacity;
    backend.erase_blocks = null;
    backend.ctx = flash;
    return c.k_ra8_ok;
}
