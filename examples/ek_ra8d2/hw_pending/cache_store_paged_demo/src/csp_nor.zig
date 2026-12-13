//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! RAM-backed LevelX NOR driver for cache_store_paged_demo.

pub const k_csp_nor_blocks: u32 = 64;
pub const k_csp_nor_words_per_blk: u32 = 512;
pub const k_csp_nor_total_words: usize = @as(usize, k_csp_nor_blocks) * @as(usize, k_csp_nor_words_per_blk);
pub const k_csp_nor_erased: u32 = 0xFFFF_FFFF;
pub const k_lx_nor_sector_size: usize = 128;
pub const k_lx_success: c_uint = 0;
pub const k_lx_error: c_uint = 1;

// Verified cortex-m85 ABI: sizeof(LX_NOR_FLASH) == 488, align == 4.
pub const LxNorFlash = extern struct {
    raw: [488]u8 align(4),
};

const k_off_total_blocks: usize = 4;
const k_off_words_per_block: usize = 8;
const k_off_base_address: usize = 20;
const k_off_driver_read: usize = 148;
const k_off_driver_write: usize = 152;
const k_off_driver_block_erase: usize = 156;
const k_off_driver_block_erased_verify: usize = 160;
const k_off_sector_buffer: usize = 168;

var s_nor_backing: [k_csp_nor_total_words]u32 = undefined;
var s_nor_sector_buf: [k_lx_nor_sector_size]u32 = undefined;

fn writeField(comptime T: type, nor: *LxNorFlash, off: usize, val: T) void {
    const ptr: *align(4) T = @ptrCast(@alignCast(&nor.raw[off]));
    ptr.* = val;
}

fn norRead(flash_address: ?[*]u32, destination: ?[*]u32, words: u32) callconv(.c) c_uint {
    const src = flash_address orelse return k_lx_error;
    const dst = destination orelse return k_lx_error;
    for (0..words) |i| {
        dst[i] = src[i];
    }
    return k_lx_success;
}

fn norWrite(flash_address: ?[*]u32, source: ?[*]u32, words: u32) callconv(.c) c_uint {
    const dst = flash_address orelse return k_lx_error;
    const src = source orelse return k_lx_error;
    for (0..words) |i| {
        dst[i] = src[i];
    }
    return k_lx_success;
}

fn norBlockErase(block: u32, erase_count: u32) callconv(.c) c_uint {
    _ = erase_count;
    if (block >= k_csp_nor_blocks) return k_lx_error;
    const base: usize = @as(usize, block) * @as(usize, k_csp_nor_words_per_blk);
    for (0..k_csp_nor_words_per_blk) |i| {
        s_nor_backing[base + i] = k_csp_nor_erased;
    }
    return k_lx_success;
}

fn norBlockErasedVerify(block: u32) callconv(.c) c_uint {
    if (block >= k_csp_nor_blocks) return k_lx_error;
    const base: usize = @as(usize, block) * @as(usize, k_csp_nor_words_per_blk);
    for (0..k_csp_nor_words_per_blk) |i| {
        if (s_nor_backing[base + i] != k_csp_nor_erased) return k_lx_error;
    }
    return k_lx_success;
}

pub export fn csp_nor_init(nor_flash: ?*LxNorFlash) callconv(.c) c_uint {
    const nor = nor_flash orelse return k_lx_error;
    writeField([*]u32, nor, k_off_base_address, &s_nor_backing);
    writeField(u32, nor, k_off_total_blocks, k_csp_nor_blocks);
    writeField(u32, nor, k_off_words_per_block, k_csp_nor_words_per_blk);
    writeField(*const anyopaque, nor, k_off_driver_read, &norRead);
    writeField(*const anyopaque, nor, k_off_driver_write, &norWrite);
    writeField(*const anyopaque, nor, k_off_driver_block_erase, &norBlockErase);
    writeField(*const anyopaque, nor, k_off_driver_block_erased_verify, &norBlockErasedVerify);
    writeField([*]u32, nor, k_off_sector_buffer, &s_nor_sector_buf);
    return k_lx_success;
}

pub export fn csp_nor_wipe() callconv(.c) void {
    @memset(&s_nor_backing, k_csp_nor_erased);
}
