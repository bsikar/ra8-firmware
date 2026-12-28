const Ulong = usize;

const lx_success: u32 = 0;
const lx_error: u32 = 1;
const lx_nor_ram_total_blocks: usize = 64;
const lx_nor_ram_words_per_block: usize = 512;
const lx_nor_ram_total_words: usize = lx_nor_ram_total_blocks * lx_nor_ram_words_per_block;
const lx_nor_ram_erased: Ulong = ~@as(Ulong, 0);
const lx_nor_sector_size: usize = 512 / @sizeOf(Ulong);

pub const ReadFn = *const fn (?[*]Ulong, ?[*]Ulong, Ulong) callconv(.c) u32;
pub const WriteFn = *const fn (?[*]Ulong, ?[*]Ulong, Ulong) callconv(.c) u32;
pub const EraseFn = *const fn (Ulong, Ulong) callconv(.c) u32;
pub const VerifyFn = *const fn (Ulong) callconv(.c) u32;
pub const SysErrFn = *const fn (u32) callconv(.c) u32;

pub const LxNorFlash = extern struct {
    lx_nor_flash_state: Ulong = 0,
    lx_nor_flash_total_blocks: Ulong = 0,
    lx_nor_flash_words_per_block: Ulong = 0,
    lx_nor_flash_total_physical_sectors: Ulong = 0,
    lx_nor_flash_physical_sectors_per_block: Ulong = 0,
    lx_nor_flash_base_address: ?[*]Ulong = null,
    _counters: [31]Ulong = @splat(0),
    lx_nor_flash_driver_read: ?ReadFn = null,
    lx_nor_flash_driver_write: ?WriteFn = null,
    lx_nor_flash_driver_block_erase: ?EraseFn = null,
    lx_nor_flash_driver_block_erased_verify: ?VerifyFn = null,
    lx_nor_flash_driver_system_error: ?SysErrFn = null,
    lx_nor_flash_sector_buffer: ?[*]Ulong = null,
    _tail: [64]u64 = @splat(0),
};

var ram_backing: [lx_nor_ram_total_words]Ulong = @splat(0);
var ram_sector_buf: [lx_nor_sector_size]Ulong = @splat(0);

fn ramRead(flash_address: ?[*]Ulong, destination: ?[*]Ulong, words: Ulong) callconv(.c) u32 {
    const src = flash_address orelse return lx_error;
    const dst = destination orelse return lx_error;
    for (0..words) |i| {
        dst[i] = src[i];
    }
    return lx_success;
}

fn ramWrite(flash_address: ?[*]Ulong, source: ?[*]Ulong, words: Ulong) callconv(.c) u32 {
    const dst = flash_address orelse return lx_error;
    const src = source orelse return lx_error;
    for (0..words) |i| {
        dst[i] = src[i];
    }
    return lx_success;
}

fn ramBlockErase(block: Ulong, _: Ulong) callconv(.c) u32 {
    if (block >= lx_nor_ram_total_blocks) return lx_error;
    const base: usize = @as(usize, block) * lx_nor_ram_words_per_block;
    for (0..lx_nor_ram_words_per_block) |i| {
        ram_backing[base + i] = lx_nor_ram_erased;
    }
    return lx_success;
}

fn ramBlockErasedVerify(block: Ulong) callconv(.c) u32 {
    if (block >= lx_nor_ram_total_blocks) return lx_error;
    const base: usize = @as(usize, block) * lx_nor_ram_words_per_block;
    for (0..lx_nor_ram_words_per_block) |i| {
        if (ram_backing[base + i] != lx_nor_ram_erased) return lx_error;
    }
    return lx_success;
}

pub export fn lx_nor_ram_init(nor_flash: ?*LxNorFlash) callconv(.c) u32 {
    const nf = nor_flash orelse return lx_error;
    nf.lx_nor_flash_base_address = &ram_backing;
    nf.lx_nor_flash_total_blocks = lx_nor_ram_total_blocks;
    nf.lx_nor_flash_words_per_block = lx_nor_ram_words_per_block;
    nf.lx_nor_flash_driver_read = ramRead;
    nf.lx_nor_flash_driver_write = ramWrite;
    nf.lx_nor_flash_driver_block_erase = ramBlockErase;
    nf.lx_nor_flash_driver_block_erased_verify = ramBlockErasedVerify;
    nf.lx_nor_flash_sector_buffer = &ram_sector_buf;
    return lx_success;
}

pub export fn lx_nor_ram_wipe() callconv(.c) void {
    ram_backing = @splat(lx_nor_ram_erased);
}
