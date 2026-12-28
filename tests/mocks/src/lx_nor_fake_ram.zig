// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! RAM-backed LevelX NOR driver for host tests.
//!
//! W5C boundary: the four internal driver callbacks (`internalRead`,
//! `internalWrite`, `internalBlockErase`, `internalBlockErasedVerify`) keep
//! `callconv(.c)` to match `lx_abi_types.LX_NOR_FLASH` callback pointer types.

const lx = @import("ra8_wear_level").lx_abi_types;

const total_blocks: lx.ULONG = 64;
const words_per_block: lx.ULONG = 1024;
const total_words: usize = 64 * 1024;
const erased_word: lx.ULONG = ~@as(lx.ULONG, 0);

var s_fake_backing: [total_words]lx.ULONG = @splat(0);
var s_fake_sector_buf: [lx.lx_nor_sector_size]lx.ULONG = @splat(0);
var s_fake_fail_writes: u32 = 0;

fn internalRead(flash_address: ?*lx.ULONG, destination: ?*lx.ULONG, words: lx.ULONG) callconv(.c) lx.UINT {
    const src_ptr: [*]lx.ULONG = @ptrCast(flash_address orelse return lx.lx_error);
    const dst_ptr: [*]lx.ULONG = @ptrCast(destination orelse return lx.lx_error);
    var i: usize = 0;
    while (i < words) : (i += 1) {
        dst_ptr[i] = src_ptr[i];
    }
    return lx.lx_success;
}

fn internalWrite(flash_address: ?*lx.ULONG, source: ?*lx.ULONG, words: lx.ULONG) callconv(.c) lx.UINT {
    const dst_ptr: [*]lx.ULONG = @ptrCast(flash_address orelse return lx.lx_error);
    const src_ptr: [*]lx.ULONG = @ptrCast(source orelse return lx.lx_error);
    if (s_fake_fail_writes != 0) {
        s_fake_fail_writes -= 1;
        return lx.lx_error;
    }
    var i: usize = 0;
    while (i < words) : (i += 1) {
        dst_ptr[i] = src_ptr[i];
    }
    return lx.lx_success;
}

fn internalBlockErase(block: lx.ULONG, erase_count: lx.ULONG) callconv(.c) lx.UINT {
    _ = erase_count;
    if (block >= total_blocks) {
        return lx.lx_error;
    }
    const base: usize = @intCast(block * words_per_block);
    var i: usize = 0;
    while (i < words_per_block) : (i += 1) {
        s_fake_backing[base + i] = erased_word;
    }
    return lx.lx_success;
}

fn internalBlockErasedVerify(block: lx.ULONG) callconv(.c) lx.UINT {
    if (block >= total_blocks) {
        return lx.lx_error;
    }
    const base: usize = @intCast(block * words_per_block);
    var i: usize = 0;
    while (i < words_per_block) : (i += 1) {
        if (s_fake_backing[base + i] != erased_word) {
            return lx.lx_error;
        }
    }
    return lx.lx_success;
}

pub fn init(nor_flash: ?*lx.LX_NOR_FLASH) lx.UINT {
    const nf = nor_flash orelse return lx.lx_error;
    nf.lx_nor_flash_base_address = &s_fake_backing;
    nf.lx_nor_flash_total_blocks = total_blocks;
    nf.lx_nor_flash_words_per_block = words_per_block;
    nf.lx_nor_flash_driver_read = &internalRead;
    nf.lx_nor_flash_driver_write = &internalWrite;
    nf.lx_nor_flash_driver_block_erase = &internalBlockErase;
    nf.lx_nor_flash_driver_block_erased_verify = &internalBlockErasedVerify;
    nf.lx_nor_flash_sector_buffer = &s_fake_sector_buf;
    return lx.lx_success;
}

pub fn wipe() void {
    s_fake_fail_writes = 0;
    for (&s_fake_backing) |*w| {
        w.* = erased_word;
    }
}

pub fn failWrites(count: lx.UINT) void {
    s_fake_fail_writes = count;
}

pub const lx_nor_fake_ram_init = init;
pub const lx_nor_fake_ram_wipe = wipe;
pub const lx_nor_fake_ram_fail_writes = failWrites;
