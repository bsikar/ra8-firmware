//! Device-side FAT16 synthesis + USBX storage media callbacks.

const abi = @import("example_helpers").usb_selftest;

const fat_oem = "RA8D2FW ".*;
const fat_vol = "RA8D2 MRAM ".*;
const fat_fst = "FAT16   ".*;
const fat_fil = "MRAM    BIN".*;

var dbg_read_calls: u32 = 0;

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
    @memcpy(out[3..11], &fat_oem);
    put16(out.ptr + 11, @intCast(abi.block_size_val));
    out[13] = 1;
    put16(out.ptr + 14, abi.fat_reserved_sectors_val);
    out[16] = abi.fat_num_fats_val;
    put16(out.ptr + 17, abi.fat_root_entries_val);
    put16(out.ptr + 19, abi.fat_total_sectors);
    out[21] = 0xF8;
    put16(out.ptr + 22, abi.fat_fat_sectors_val);
    put16(out.ptr + 24, 32);
    put16(out.ptr + 26, 16);
    out[36] = 0x80;
    out[38] = 0x29;
    put32(out.ptr + 39, 0x52A8D20A);
    @memcpy(out[43..54], &fat_vol);
    @memcpy(out[54..62], &fat_fst);
    out[510] = 0x55;
    out[511] = 0xAA;
}

fn fillFat(fat_sector: u32, out: []u8) void {
    const first = fat_sector * 256;
    for (0..256) |j| {
        const entry = first + @as(u32, @intCast(j));
        const val: u16 = if (entry < abi.fat_first_cluster_val)
            (if (entry == 0) 0xFFF8 else 0xFFFF)
        else if (entry < abi.fat_last_mram_clus_val)
            @intCast(entry + 1)
        else if (entry == abi.fat_last_mram_clus_val)
            0xFFFF
        else
            0;
        put16(out.ptr + j * 2, val);
    }
}

fn fillRoot(root_sector: u32, out: []u8) void {
    if (root_sector != 0) return;
    @memcpy(out[0..11], &fat_vol);
    out[11] = 0x08;
    const ent = out[32..];
    @memcpy(ent[0..11], &fat_fil);
    ent[11] = 0x01;
    put16(ent.ptr + 26, abi.fat_first_cluster_val);
    put32(ent.ptr + 28, abi.mram_bytes_val);
}

fn fillSector(lba: u32, out: []u8) void {
    @memset(out[0..abi.block_size_val], 0);
    if (lba == 0) return fillBoot(out);
    if (lba < abi.fat_root_lba_val) return fillFat(lba - 1, out);
    if (lba < abi.fat_data_lba_val) return fillRoot(lba - abi.fat_root_lba_val, out);
    const cluster = (lba - abi.fat_data_lba_val) + abi.fat_first_cluster_val;
    if (cluster <= abi.fat_last_mram_clus_val) {
        const off = (cluster - abi.fat_first_cluster_val) * abi.block_size_val;
        const mram: [*]const u8 = @ptrFromInt(abi.mram_base_addr_val + off);
        @memcpy(out[0..abi.block_size_val], mram[0..abi.block_size_val]);
    }
}

pub fn mscRead(_: ?*anyopaque, _: u32, data: [*]u8, blocks: u32, lba: u32, media_status: *u32) callconv(.c) u32 {
    const calls_ptr: *volatile u32 = &dbg_read_calls;
    calls_ptr.* += 1;
    if (lba + blocks > abi.fat_total_sectors) {
        media_status.* = 0x05 | (0x21 << 8);
        return abi.ux_error;
    }
    for (0..blocks) |i| {
        const dst = (data + i * abi.block_size_val)[0..abi.block_size_val];
        fillSector(lba + @as(u32, @intCast(i)), dst);
    }
    media_status.* = 0;
    _ = abi.ra8_board_led_toggle(abi.ra8_board_led1);
    return abi.ux_success;
}

pub fn mscWrite(_: ?*anyopaque, _: u32, _: [*]u8, _: u32, _: u32, media_status: *u32) callconv(.c) u32 {
    media_status.* = 0x07 | (0x27 << 8);
    return abi.ux_error;
}

pub fn mscStatus(_: ?*anyopaque, _: u32, _: u32, media_status: *u32) callconv(.c) u32 {
    media_status.* = 0;
    return abi.ux_success;
}
