// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Shared fixture for `test_ra8_fs_fat_mount_cov` and `test_ra8_fs_mount_partition`.

const common = @import("fs_fat_common_test_util.zig");

pub fn forC(comptime C: type) type {
    const cu = common.forC(C);
    const md = cu.md;
    return struct {
        pub const bpb_off_bytes_per_sec = common.bpb_off_bytes_per_sec;
        pub const bpb_off_sec_per_clus = common.bpb_off_sec_per_clus;
        pub const bpb_off_rsvd_sec_cnt = common.bpb_off_rsvd_sec_cnt;
        pub const bpb_off_num_fats = common.bpb_off_num_fats;
        pub const bpb_off_root_ent_cnt = common.bpb_off_root_ent_cnt;
        pub const bpb_off_tot_sec16 = common.bpb_off_tot_sec16;
        pub const bpb_off_fat_sz16 = common.bpb_off_fat_sz16;
        pub const mbr_off_part_type: u16 = 0x1C2;
        pub const mbr_off_part_lba: u16 = 0x1C6;
        pub const bpb_off_sig0 = common.bpb_off_sig0;
        pub const bpb_off_sig1 = common.bpb_off_sig1;

        pub const gpt_off_entry_lba: u8 = 0x48;
        pub const gpt_off_entry_lba_hi: u8 = 0x4C;
        pub const gpt_off_entry_count: u8 = 0x50;
        pub const gpt_off_entry_size: u8 = 0x54;

        pub const bpb_sig0_val = common.bpb_sig0_val;
        pub const bpb_sig1_val = common.bpb_sig1_val;
        pub const mbr_type_gpt: u8 = 0xEE;
        pub const byte_mask = common.byte_mask;
        pub const shift_byte_2: u8 = 16;
        pub const shift_byte_3: u8 = 24;

        pub const mc_blk = common.block_size;
        pub const mc_fat16 = common.blocks_fat16_spc1;

        pub const McDisk = common.MemDisk;
        pub var disk: McDisk = .{};
        pub const mcRead = md.read;
        pub const mcWrite = md.write;
        pub const mcCapacity = md.capacity;
        pub const backend: C.Ra8FsBackend = md.backend(&disk);

        pub fn alwaysFailRead(ctx: ?*anyopaque, lba: u64, count: u32, buf: ?[*]u8) C.Ra8Err {
            _ = ctx;
            _ = lba;
            _ = count;
            _ = buf;
            return C.hw_error;
        }

        pub fn dummyWrite(ctx: ?*anyopaque, lba: u64, count: u32, buf: ?[*]const u8) C.Ra8Err {
            _ = ctx;
            _ = lba;
            _ = count;
            _ = buf;
            return C.ok;
        }

        pub fn dummyCapacityOk(ctx: ?*anyopaque, block_count: ?*u64, block_size: ?*u32) C.Ra8Err {
            _ = ctx;
            block_count.?.* = mc_fat16;
            block_size.?.* = mc_blk;
            return C.ok;
        }

        pub fn failCapacity(ctx: ?*anyopaque, block_count: ?*u64, block_size: ?*u32) C.Ra8Err {
            _ = ctx;
            _ = block_count;
            _ = block_size;
            return C.hw_error;
        }

        pub fn zeroCountCapacity(ctx: ?*anyopaque, block_count: ?*u64, block_size: ?*u32) C.Ra8Err {
            _ = ctx;
            block_count.?.* = 0;
            block_size.?.* = mc_blk;
            return C.ok;
        }

        pub const put16 = common.put16;
        pub const put32 = common.put32;

        pub fn allocDisk(sectors: u32) void {
            _ = disk.alloc(sectors, mc_blk) catch @panic("alloc failed");
        }

        pub fn freeDisk() void {
            disk.free();
        }

        pub fn buildFat16Volume() void {
            common.buildFat16(&disk, mc_fat16, 1);
        }

        pub fn writeProtectiveMbr(buf: ?[*]u8, part_lba: u32) void {
            buf.?[bpb_off_sig0] = bpb_sig0_val;
            buf.?[bpb_off_sig1] = bpb_sig1_val;
            buf.?[mbr_off_part_type] = mbr_type_gpt;
            put32(buf.?, mbr_off_part_lba, part_lba);
        }

        pub fn writeGptHeader(buf: ?[*]u8, entry_lba: u32, entry_lba_hi: u32, count: u32, size: u32) void {
            const efi = [8]u8{ 0x45, 0x46, 0x49, 0x20, 0x50, 0x41, 0x52, 0x54 };
            @memcpy(buf.?[0..8], &efi);
            put32(buf.?, gpt_off_entry_lba, entry_lba);
            put32(buf.?, gpt_off_entry_lba_hi, entry_lba_hi);
            put32(buf.?, gpt_off_entry_count, count);
            put32(buf.?, gpt_off_entry_size, size);
        }
    };
}
