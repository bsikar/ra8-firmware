//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! FAT16 read-only volume image synthesizer for the MSC MRAM demo.

const std = @import("std");

pub const k_demo_block_size: usize = 512;
pub const k_fat_total_sectors: u32 = 4146;

const fat_reserved_sectors: u16 = 1;
const fat_num_fats: u8 = 1;
const fat_fat_sectors: u16 = 17;
const fat_root_entries: u16 = 512;
const fat_fat_lba: u32 = 1;
const fat_root_lba: u32 = 18;
const fat_data_lba: u32 = 50;
const fat_first_cluster: u32 = 2;
const fat_last_mram_clus: u32 = 2049;
const fat_entries_per_sec: u32 = 256;
const fat_eoc: u16 = 0xFFFF;
const fat_entry0: u16 = 0xFFF8;

const mram_base_addr: usize = 0x0200_0000;
const mram_bytes: u32 = 0x0010_0000;

const fat_oem_name = "RA8D2FW ".*;
const fat_volume_label = "RA8D2 MRAM ".*;
const fat_fs_type = "FAT16   ".*;
const fat_file_name = "MRAM    BIN".*;

fn put16(dst: []u8, value: u16) void {
    std.mem.writeInt(u16, dst[0..2], value, .little);
}

fn put32(dst: []u8, value: u32) void {
    std.mem.writeInt(u32, dst[0..4], value, .little);
}

fn fillBoot(out: []u8) void {
    out[0] = 0xEB;
    out[1] = 0x3C;
    out[2] = 0x90;
    @memcpy(out[3..11], &fat_oem_name);
    put16(out[11..13], @intCast(k_demo_block_size));
    out[13] = 1;
    put16(out[14..16], fat_reserved_sectors);
    out[16] = fat_num_fats;
    put16(out[17..19], fat_root_entries);
    put16(out[19..21], @intCast(k_fat_total_sectors));
    out[21] = 0xF8;
    put16(out[22..24], fat_fat_sectors);
    put16(out[24..26], 32);
    put16(out[26..28], 16);
    out[36] = 0x80;
    out[38] = 0x29;
    put32(out[39..43], 0x52A8_D200);
    @memcpy(out[43..54], &fat_volume_label);
    @memcpy(out[54..62], &fat_fs_type);
    out[510] = 0x55;
    out[511] = 0xAA;
}

fn fillFat(fat_sector: u32, out: []u8) void {
    const first_entry: u32 = fat_sector * fat_entries_per_sec;
    for (0..fat_entries_per_sec) |j| {
        const entry: u32 = first_entry + @as(u32, @intCast(j));
        const value: u16 = if (entry == 0)
            fat_entry0
        else if (entry == 1)
            fat_eoc
        else if (entry < fat_last_mram_clus)
            @intCast(entry + 1)
        else if (entry == fat_last_mram_clus)
            fat_eoc
        else
            0;
        put16(out[j * 2 ..][0..2], value);
    }
}

fn fillRoot(root_sector: u32, out: []u8) void {
    if (root_sector != 0) return;
    @memcpy(out[0..11], &fat_volume_label);
    out[11] = 0x08;
    const entry = out[32..64];
    @memcpy(entry[0..11], &fat_file_name);
    entry[11] = 0x01;
    put16(entry[26..28], @intCast(fat_first_cluster));
    put32(entry[28..32], mram_bytes);
}

pub fn demoFatFillSector(lba: u32, out: *[k_demo_block_size]u8) void {
    @memset(out, 0);
    if (lba == 0) {
        fillBoot(out);
        return;
    }
    if (lba < fat_root_lba) {
        fillFat(lba - fat_fat_lba, out);
        return;
    }
    if (lba < fat_data_lba) {
        fillRoot(lba - fat_root_lba, out);
        return;
    }
    const cluster: u32 = (lba - fat_data_lba) + fat_first_cluster;
    if (cluster <= fat_last_mram_clus) {
        const offset: usize = @as(usize, cluster - fat_first_cluster) * k_demo_block_size;
        const mram: [*]const u8 = @ptrFromInt(mram_base_addr + offset);
        @memcpy(out, mram[0..k_demo_block_size]);
    }
}
