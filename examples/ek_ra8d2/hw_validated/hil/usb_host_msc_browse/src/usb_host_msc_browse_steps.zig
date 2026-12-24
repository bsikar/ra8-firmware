//! Device-side FAT16 synthesis + USBX storage media callbacks.

const abi = @import("example_helpers").usb_api;

const k_fat_oem = "RA8D2FW ".*;
const k_fat_vol = "RA8D2 MRAM ".*;
const k_fat_fst = "FAT16   ".*;
const k_fat_fil = "MRAM    BIN".*;

var s_dbg_read_calls: u32 = 0;

fn put16(dst: [*]u8, value: u16) void {
    dst[0] = @intCast(value & 0xFF);
    dst[1] = @intCast((value >> 8) & 0xFF);
}

fn put32(dst: [*]u8, value: u32) void {
    put16(dst, @intCast(value & 0xFFFF));
    put16(dst + 2, @intCast(value >> 16));
}

fn fillBoot(out: []u8) void {
    out[0] = 0xEB;
    out[1] = 0x3C;
    out[2] = 0x90;
    @memcpy(out[3..11], &k_fat_oem);
    put16(out.ptr + 11, @intCast(abi.k_block_size));
    out[13] = 1;
    put16(out.ptr + 14, abi.k_fat_reserved_sectors);
    out[16] = abi.k_fat_num_fats;
    put16(out.ptr + 17, abi.k_fat_root_entries);
    put16(out.ptr + 19, abi.k_fat_total_sectors);
    out[21] = 0xF8;
    put16(out.ptr + 22, abi.k_fat_fat_sectors);
    put16(out.ptr + 24, 32);
    put16(out.ptr + 26, 16);
    out[36] = 0x80;
    out[38] = 0x29;
    put32(out.ptr + 39, 0x52A8D20A);
    @memcpy(out[43..54], &k_fat_vol);
    @memcpy(out[54..62], &k_fat_fst);
    out[510] = 0x55;
    out[511] = 0xAA;
}

fn fillFat(fat_sector: u32, out: []u8) void {
    const first = fat_sector * 256;
    for (0..256) |j| {
        const entry = first + @as(u32, @intCast(j));
        const val: u16 = if (entry < abi.k_fat_first_cluster)
            (if (entry == 0) 0xFFF8 else 0xFFFF)
        else if (entry < abi.k_fat_last_mram_clus)
            @intCast(entry + 1)
        else if (entry == abi.k_fat_last_mram_clus)
            0xFFFF
        else
            0;
        put16(out.ptr + j * 2, val);
    }
}

fn fillRoot(root_sector: u32, out: []u8) void {
    if (root_sector != 0) return;
    @memcpy(out[0..11], &k_fat_vol);
    out[11] = 0x08;
    const ent = out[32..];
    @memcpy(ent[0..11], &k_fat_fil);
    ent[11] = 0x01;
    put16(ent.ptr + 26, abi.k_fat_first_cluster);
    put32(ent.ptr + 28, abi.k_mram_bytes);
}

fn fillSector(lba: u32, out: []u8) void {
    @memset(out[0..abi.k_block_size], 0);
    if (lba == 0) return fillBoot(out);
    if (lba < abi.k_fat_root_lba) return fillFat(lba - 1, out);
    if (lba < abi.k_fat_data_lba) return fillRoot(lba - abi.k_fat_root_lba, out);
    const cluster = (lba - abi.k_fat_data_lba) + abi.k_fat_first_cluster;
    if (cluster <= abi.k_fat_last_mram_clus) {
        const off = (cluster - abi.k_fat_first_cluster) * abi.k_block_size;
        const mram: [*]const u8 = @ptrFromInt(abi.k_mram_base_addr + off);
        @memcpy(out[0..abi.k_block_size], mram[0..abi.k_block_size]);
    }
}

pub fn mscRead(_: ?*anyopaque, _: u32, data: [*]u8, blocks: u32, lba: u32, media_status: *u32) callconv(.c) u32 {
    const p_calls: *volatile u32 = &s_dbg_read_calls;
    p_calls.* += 1;
    if (lba + blocks > abi.k_fat_total_sectors) {
        media_status.* = 0x05 | (0x21 << 8);
        return abi.k_ux_error;
    }
    for (0..blocks) |i| {
        const dst = (data + i * abi.k_block_size)[0..abi.k_block_size];
        fillSector(lba + @as(u32, @intCast(i)), dst);
    }
    media_status.* = 0;
    _ = abi.ra8_board_led_toggle(abi.k_ra8_board_led1);
    return abi.k_ux_success;
}

pub fn mscWrite(_: ?*anyopaque, _: u32, _: [*]u8, _: u32, _: u32, media_status: *u32) callconv(.c) u32 {
    media_status.* = 0x07 | (0x27 << 8);
    return abi.k_ux_error;
}

pub fn mscStatus(_: ?*anyopaque, _: u32, _: u32, media_status: *u32) callconv(.c) u32 {
    media_status.* = 0;
    return abi.k_ux_success;
}
