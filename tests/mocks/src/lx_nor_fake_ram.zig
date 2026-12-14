// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! RAM-backed LevelX NOR driver for host tests.

const c = @import("c");

const total_blocks: c.ULONG = 64;
const words_per_block: c.ULONG = 1024;
const total_words: usize = 64 * 1024;
const erased_word: c.ULONG = ~@as(c.ULONG, 0);

var s_fake_backing: [total_words]c.ULONG = @splat(0);
var s_fake_sector_buf: [c.LX_NOR_SECTOR_SIZE]c.ULONG = @splat(0);
var s_fake_fail_writes: c_uint = 0;

fn internalRead(flash_address: [*c]c.ULONG, destination: [*c]c.ULONG, words: c.ULONG) callconv(.c) c.UINT {
    if (flash_address == null or destination == null) {
        return c.LX_ERROR;
    }
    var i: usize = 0;
    while (i < words) : (i += 1) {
        destination[i] = flash_address[i];
    }
    return c.LX_SUCCESS;
}

fn internalWrite(flash_address: [*c]c.ULONG, source: [*c]c.ULONG, words: c.ULONG) callconv(.c) c.UINT {
    if (flash_address == null or source == null) {
        return c.LX_ERROR;
    }
    if (s_fake_fail_writes != 0) {
        s_fake_fail_writes -= 1;
        return c.LX_ERROR;
    }
    var i: usize = 0;
    while (i < words) : (i += 1) {
        flash_address[i] = source[i];
    }
    return c.LX_SUCCESS;
}

fn internalBlockErase(block: c.ULONG, erase_count: c.ULONG) callconv(.c) c.UINT {
    _ = erase_count;
    if (block >= total_blocks) {
        return c.LX_ERROR;
    }
    const base: usize = @intCast(block * words_per_block);
    var i: usize = 0;
    while (i < words_per_block) : (i += 1) {
        s_fake_backing[base + i] = erased_word;
    }
    return c.LX_SUCCESS;
}

fn internalBlockErasedVerify(block: c.ULONG) callconv(.c) c.UINT {
    if (block >= total_blocks) {
        return c.LX_ERROR;
    }
    const base: usize = @intCast(block * words_per_block);
    var i: usize = 0;
    while (i < words_per_block) : (i += 1) {
        if (s_fake_backing[base + i] != erased_word) {
            return c.LX_ERROR;
        }
    }
    return c.LX_SUCCESS;
}

export fn lx_nor_fake_ram_init(nor_flash: ?*c.LX_NOR_FLASH) callconv(.c) c_uint {
    const nf = nor_flash orelse return c.LX_ERROR;
    nf.lx_nor_flash_base_address = &s_fake_backing[0];
    nf.lx_nor_flash_total_blocks = total_blocks;
    nf.lx_nor_flash_words_per_block = words_per_block;
    nf.lx_nor_flash_driver_read = &internalRead;
    nf.lx_nor_flash_driver_write = &internalWrite;
    nf.lx_nor_flash_driver_block_erase = &internalBlockErase;
    nf.lx_nor_flash_driver_block_erased_verify = &internalBlockErasedVerify;
    nf.lx_nor_flash_sector_buffer = &s_fake_sector_buf[0];
    return c.LX_SUCCESS;
}

export fn lx_nor_fake_ram_wipe() callconv(.c) void {
    s_fake_fail_writes = 0;
    for (&s_fake_backing) |*w| {
        w.* = erased_word;
    }
}

export fn lx_nor_fake_ram_fail_writes(count: c_uint) callconv(.c) void {
    s_fake_fail_writes = count;
}
