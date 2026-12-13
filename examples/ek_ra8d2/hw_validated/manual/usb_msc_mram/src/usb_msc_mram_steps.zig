//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! FAT16 read-only volume image synthesizer for the MSC MRAM demo.

const std = @import("std");

pub const k_demo_block_size: usize = 512;
pub const k_fat_total_sectors: u32 = 4146;

const k_fat_reserved_sectors: u16 = 1;
const k_fat_num_fats: u8 = 1;
const k_fat_fat_sectors: u16 = 17;
const k_fat_root_entries: u16 = 512;
const k_fat_fat_lba: u32 = 1;
const k_fat_root_lba: u32 = 18;
const k_fat_data_lba: u32 = 50;
const k_fat_first_cluster: u32 = 2;
const k_fat_last_mram_clus: u32 = 2049;
const k_fat_entries_per_sec: u32 = 256;
const k_fat_eoc: u16 = 0xFFFF;
const k_fat_entry0: u16 = 0xFFF8;

const k_mram_base_addr: usize = 0x0200_0000;
const k_mram_bytes: u32 = 0x0010_0000;

const s_fat_oem_name = "RA8D2FW ".*;
const s_fat_volume_label = "RA8D2 MRAM ".*;
const s_fat_fs_type = "FAT16   ".*;
const s_fat_file_name = "MRAM    BIN".*;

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
    @memcpy(out[3..11], &s_fat_oem_name);
    put16(out[11..13], @intCast(k_demo_block_size));
    out[13] = 1;
    put16(out[14..16], k_fat_reserved_sectors);
    out[16] = k_fat_num_fats;
    put16(out[17..19], k_fat_root_entries);
    put16(out[19..21], @intCast(k_fat_total_sectors));
    out[21] = 0xF8;
    put16(out[22..24], k_fat_fat_sectors);
    put16(out[24..26], 32);
    put16(out[26..28], 16);
    out[36] = 0x80;
    out[38] = 0x29;
    put32(out[39..43], 0x52A8_D200);
    @memcpy(out[43..54], &s_fat_volume_label);
    @memcpy(out[54..62], &s_fat_fs_type);
    out[510] = 0x55;
    out[511] = 0xAA;
}

fn fillFat(fat_sector: u32, out: []u8) void {
    const first_entry: u32 = fat_sector * k_fat_entries_per_sec;
    for (0..k_fat_entries_per_sec) |j| {
        const entry: u32 = first_entry + @as(u32, @intCast(j));
        const value: u16 = if (entry == 0)
            k_fat_entry0
        else if (entry == 1)
            k_fat_eoc
        else if (entry < k_fat_last_mram_clus)
            @intCast(entry + 1)
        else if (entry == k_fat_last_mram_clus)
            k_fat_eoc
        else
            0;
        put16(out[j * 2 ..][0..2], value);
    }
}

fn fillRoot(root_sector: u32, out: []u8) void {
    if (root_sector != 0) return;
    @memcpy(out[0..11], &s_fat_volume_label);
    out[11] = 0x08;
    const entry = out[32..64];
    @memcpy(entry[0..11], &s_fat_file_name);
    entry[11] = 0x01;
    put16(entry[26..28], @intCast(k_fat_first_cluster));
    put32(entry[28..32], k_mram_bytes);
}

pub fn demoFatFillSector(lba: u32, out: *[k_demo_block_size]u8) void {
    @memset(out, 0);
    if (lba == 0) {
        fillBoot(out);
        return;
    }
    if (lba < k_fat_root_lba) {
        fillFat(lba - k_fat_fat_lba, out);
        return;
    }
    if (lba < k_fat_data_lba) {
        fillRoot(lba - k_fat_root_lba, out);
        return;
    }
    const cluster: u32 = (lba - k_fat_data_lba) + k_fat_first_cluster;
    if (cluster <= k_fat_last_mram_clus) {
        const offset: usize = @as(usize, cluster - k_fat_first_cluster) * k_demo_block_size;
        const mram: [*]const u8 = @ptrFromInt(k_mram_base_addr + offset);
        @memcpy(out, mram[0..k_demo_block_size]);
    }
}
