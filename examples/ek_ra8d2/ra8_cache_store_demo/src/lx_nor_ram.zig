const k_lx_success: c_uint = 0;
const k_lx_error: c_uint = 1;
const k_lx_nor_ram_total_blocks: usize = 64;
const k_lx_nor_ram_words_per_block: usize = 512;
const k_lx_nor_ram_total_words: usize = k_lx_nor_ram_total_blocks * k_lx_nor_ram_words_per_block;
const k_lx_nor_ram_erased: c_ulong = ~@as(c_ulong, 0);
const k_lx_nor_sector_size: usize = 512 / @sizeOf(c_ulong);

pub const ReadFn = *const fn (?[*]c_ulong, ?[*]c_ulong, c_ulong) callconv(.c) c_uint;
pub const WriteFn = *const fn (?[*]c_ulong, ?[*]c_ulong, c_ulong) callconv(.c) c_uint;
pub const EraseFn = *const fn (c_ulong, c_ulong) callconv(.c) c_uint;
pub const VerifyFn = *const fn (c_ulong) callconv(.c) c_uint;
pub const SysErrFn = *const fn (c_uint) callconv(.c) c_uint;

pub const LxNorFlash = extern struct {
    lx_nor_flash_state: c_ulong = 0,
    lx_nor_flash_total_blocks: c_ulong = 0,
    lx_nor_flash_words_per_block: c_ulong = 0,
    lx_nor_flash_total_physical_sectors: c_ulong = 0,
    lx_nor_flash_physical_sectors_per_block: c_ulong = 0,
    lx_nor_flash_base_address: ?[*]c_ulong = null,
    _counters: [31]c_ulong = @splat(0),
    lx_nor_flash_driver_read: ?ReadFn = null,
    lx_nor_flash_driver_write: ?WriteFn = null,
    lx_nor_flash_driver_block_erase: ?EraseFn = null,
    lx_nor_flash_driver_block_erased_verify: ?VerifyFn = null,
    lx_nor_flash_driver_system_error: ?SysErrFn = null,
    lx_nor_flash_sector_buffer: ?[*]c_ulong = null,
    _tail: [64]u64 = @splat(0),
};

var s_ram_backing: [k_lx_nor_ram_total_words]c_ulong = @splat(0);
var s_ram_sector_buf: [k_lx_nor_sector_size]c_ulong = @splat(0);

fn internalRamRead(flash_address: ?[*]c_ulong, destination: ?[*]c_ulong, words: c_ulong) callconv(.c) c_uint {
    const src = flash_address orelse return k_lx_error;
    const dst = destination orelse return k_lx_error;
    for (0..words) |i| {
        dst[i] = src[i];
    }
    return k_lx_success;
}

fn internalRamWrite(flash_address: ?[*]c_ulong, source: ?[*]c_ulong, words: c_ulong) callconv(.c) c_uint {
    const dst = flash_address orelse return k_lx_error;
    const src = source orelse return k_lx_error;
    for (0..words) |i| {
        dst[i] = src[i];
    }
    return k_lx_success;
}

fn internalRamBlockErase(block: c_ulong, _: c_ulong) callconv(.c) c_uint {
    if (block >= k_lx_nor_ram_total_blocks) return k_lx_error;
    const base: usize = @as(usize, block) * k_lx_nor_ram_words_per_block;
    for (0..k_lx_nor_ram_words_per_block) |i| {
        s_ram_backing[base + i] = k_lx_nor_ram_erased;
    }
    return k_lx_success;
}

fn internalRamBlockErasedVerify(block: c_ulong) callconv(.c) c_uint {
    if (block >= k_lx_nor_ram_total_blocks) return k_lx_error;
    const base: usize = @as(usize, block) * k_lx_nor_ram_words_per_block;
    for (0..k_lx_nor_ram_words_per_block) |i| {
        if (s_ram_backing[base + i] != k_lx_nor_ram_erased) return k_lx_error;
    }
    return k_lx_success;
}

pub export fn lx_nor_ram_init(nor_flash: ?*LxNorFlash) callconv(.c) c_uint {
    const nf = nor_flash orelse return k_lx_error;
    nf.lx_nor_flash_base_address = &s_ram_backing;
    nf.lx_nor_flash_total_blocks = k_lx_nor_ram_total_blocks;
    nf.lx_nor_flash_words_per_block = k_lx_nor_ram_words_per_block;
    nf.lx_nor_flash_driver_read = internalRamRead;
    nf.lx_nor_flash_driver_write = internalRamWrite;
    nf.lx_nor_flash_driver_block_erase = internalRamBlockErase;
    nf.lx_nor_flash_driver_block_erased_verify = internalRamBlockErasedVerify;
    nf.lx_nor_flash_sector_buffer = &s_ram_sector_buf;
    return k_lx_success;
}

pub export fn lx_nor_ram_wipe() callconv(.c) void {
    s_ram_backing = @splat(k_lx_nor_ram_erased);
}
