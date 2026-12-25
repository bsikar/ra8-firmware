//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Shared LevelX C-ABI compatible constants, control-block layout, and extern
//! declarations (zero `export fn` emissions).

const builtin = @import("builtin");

pub const ULONG = c_ulong;
pub const UINT = u32;

pub const k_lx_false: UINT = 0;
pub const k_lx_true: UINT = 1;
pub const k_lx_success: UINT = 0;
pub const k_lx_error: UINT = 1;
pub const k_lx_no_memory: UINT = 2;
pub const k_lx_sector_not_found: UINT = 3;
pub const k_lx_all_ones: ULONG = 0xFFFF_FFFF;
pub const k_lx_nor_sector_size: usize = 512 / @sizeOf(ULONG);

pub const ReadFn = *const fn (?*ULONG, ?*ULONG, ULONG) callconv(.c) UINT;
pub const WriteFn = *const fn (?*ULONG, ?*ULONG, ULONG) callconv(.c) UINT;
pub const EraseFn = *const fn (ULONG, ULONG) callconv(.c) UINT;
pub const VerifyFn = *const fn (ULONG) callconv(.c) UINT;
pub const SysErrFn = *const fn (UINT) callconv(.c) UINT;
pub const InitFn = *const fn (*LX_NOR_FLASH) callconv(.c) UINT;

pub const LX_NOR_FLASH = extern struct {
    lx_nor_flash_state: ULONG = 0,
    lx_nor_flash_total_blocks: ULONG = 0,
    lx_nor_flash_words_per_block: ULONG = 0,
    lx_nor_flash_total_physical_sectors: ULONG = 0,
    lx_nor_flash_physical_sectors_per_block: ULONG = 0,
    lx_nor_flash_base_address: ?[*]ULONG = null,

    lx_nor_flash_words_per_sector: ULONG = 0,
    lx_nor_flash_mapped_block_sectors: ULONG = 0,
    lx_nor_flash_obsolete_block_sectors: ULONG = 0,
    lx_nor_flash_free_block_sectors: ULONG = 0,
    lx_nor_flash_sector_mapping_cache_enabled: ULONG = 0,
    lx_nor_flash_free_physical_sectors: ULONG = 0,
    lx_nor_flash_mapped_physical_sectors: ULONG = 0,
    lx_nor_flash_obsolete_physical_sectors: ULONG = 0,
    lx_nor_flash_minimum_erase_count: ULONG = 0,
    lx_nor_flash_minimum_erased_blocks: ULONG = 0,
    lx_nor_flash_maximum_erase_count: ULONG = 0,
    lx_nor_flash_maximum_erased_blocks: ULONG = 0,
    _lx_reserved_counter_12: ULONG = 0,
    _lx_reserved_counter_13: ULONG = 0,
    lx_nor_flash_diagnostic_sector_writes: ULONG = 0,
    lx_nor_flash_diagnostic_sector_reads: ULONG = 0,
    lx_nor_flash_diagnostic_sector_cache_hits: ULONG = 0,
    lx_nor_flash_diagnostic_sector_cache_misses: ULONG = 0,
    lx_nor_flash_diagnostic_physical_block_allocates: ULONG = 0,
    _lx_reserved_counters: [12]ULONG = @splat(0),

    lx_nor_flash_driver_read: ?ReadFn = null,
    lx_nor_flash_driver_write: ?WriteFn = null,
    lx_nor_flash_driver_block_erase: ?EraseFn = null,
    lx_nor_flash_driver_block_erased_verify: ?VerifyFn = null,
    lx_nor_flash_driver_system_error: ?SysErrFn = null,
    lx_nor_flash_sector_buffer: ?[*]ULONG = null,

    _tail: if (@sizeOf(ULONG) == 8) [64]u64 else [79]u32 = @splat(0),
};

comptime {
    if (builtin.target.ptrBitWidth() == 32) {
        if (@sizeOf(LX_NOR_FLASH) != 488) {
            @compileError("32-bit LX_NOR_FLASH size mismatch");
        }
        if (@offsetOf(LX_NOR_FLASH, "lx_nor_flash_free_physical_sectors") != 44) @compileError("offset 44 mismatch");
        if (@offsetOf(LX_NOR_FLASH, "lx_nor_flash_driver_read") != 148) @compileError("offset 148 mismatch");
        if (@offsetOf(LX_NOR_FLASH, "lx_nor_flash_sector_buffer") != 168) @compileError("offset 168 mismatch");
    }
}

pub extern fn fw_wl_nor_sector_read(nor_flash: ?*LX_NOR_FLASH, logical_sector: ULONG, buffer: [*]ULONG) callconv(.c) UINT;
pub extern fn fw_wl_nor_sector_write(nor_flash: ?*LX_NOR_FLASH, logical_sector: ULONG, buffer: [*]ULONG) callconv(.c) UINT;

test "lx_abi_types constants and LX_NOR_FLASH defaults match LevelX ABI" {
    const testing = @import("std").testing;
    try testing.expectEqual(@as(UINT, 0), k_lx_success);
    try testing.expectEqual(@as(UINT, 1), k_lx_error);
    try testing.expectEqual(@as(usize, 512 / @sizeOf(ULONG)), k_lx_nor_sector_size);
    const f: LX_NOR_FLASH = .{};
    try testing.expectEqual(@as(ULONG, 0), f.lx_nor_flash_state);
    try testing.expectEqual(@as(?[*]ULONG, null), f.lx_nor_flash_base_address);
}
