// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Shared fixture for `test_ra8_fs_fat_mount_cov` and `test_ra8_fs_mount_partition`.

const std = @import("std");

pub fn forC(comptime C: type) type {
    return struct {
        pub const bpb_off_bytes_per_sec: u16 = 11;
        pub const bpb_off_sec_per_clus: u16 = 13;
        pub const bpb_off_rsvd_sec_cnt: u16 = 14;
        pub const bpb_off_num_fats: u16 = 16;
        pub const bpb_off_root_ent_cnt: u16 = 17;
        pub const bpb_off_tot_sec16: u16 = 19;
        pub const bpb_off_fat_sz16: u16 = 22;
        pub const mbr_off_part_type: u16 = 0x1C2;
        pub const mbr_off_part_lba: u16 = 0x1C6;
        pub const bpb_off_sig0: u16 = 510;
        pub const bpb_off_sig1: u16 = 511;

        pub const gpt_off_entry_lba: u8 = 0x48;
        pub const gpt_off_entry_lba_hi: u8 = 0x4C;
        pub const gpt_off_entry_count: u8 = 0x50;
        pub const gpt_off_entry_size: u8 = 0x54;

        pub const bpb_sig0_val: u8 = 0x55;
        pub const bpb_sig1_val: u8 = 0xAA;
        pub const mbr_type_gpt: u8 = 0xEE;
        pub const byte_mask: u8 = 0xFF;
        pub const shift_byte_2: u8 = 16;
        pub const shift_byte_3: u8 = 24;

        pub const mc_blk: u32 = 512;
        pub const mc_fat16: u32 = 8 * 1024;

        pub const McDisk = struct {
            bytes: []u8 = &.{},
            block_count: u32 = 0,
        };

        pub var disk: McDisk = .{};

        pub fn mcRead(ctx: ?*anyopaque, lba: u64, count: u32, buf: ?[*]u8) callconv(.c) C.Ra8Err {
            const d: *const McDisk = @ptrCast(@alignCast(ctx orelse return C.k_ra8_err_invalid_arg));
            if (lba + count > d.block_count) return C.k_ra8_err_out_of_range;
            const n: usize = @as(usize, count) * mc_blk;
            const off: usize = @as(usize, @intCast(lba)) * mc_blk;
            @memcpy((buf orelse return C.k_ra8_err_null_ptr)[0..n], d.bytes[off..][0..n]);
            return C.k_ra8_ok;
        }

        pub fn mcWrite(ctx: ?*anyopaque, lba: u64, count: u32, buf: ?[*]const u8) callconv(.c) C.Ra8Err {
            const d: *McDisk = @ptrCast(@alignCast(ctx orelse return C.k_ra8_err_invalid_arg));
            if (lba + count > d.block_count) return C.k_ra8_err_out_of_range;
            const n: usize = @as(usize, count) * mc_blk;
            const off: usize = @as(usize, @intCast(lba)) * mc_blk;
            @memcpy(d.bytes[off..][0..n], (buf orelse return C.k_ra8_err_null_ptr)[0..n]);
            return C.k_ra8_ok;
        }

        pub fn mcCapacity(ctx: ?*anyopaque, block_count: ?*u64, block_size: ?*u32) callconv(.c) C.Ra8Err {
            const d: *const McDisk = @ptrCast(@alignCast(ctx orelse return C.k_ra8_err_invalid_arg));
            block_count.?.* = d.block_count;
            block_size.?.* = mc_blk;
            return C.k_ra8_ok;
        }

        pub const backend: C.Ra8FsBackend = .{
            .read_block = @ptrCast(&mcRead),
            .write_block = @ptrCast(&mcWrite),
            .get_capacity = @ptrCast(&mcCapacity),
            .ctx = &disk,
        };

        pub fn alwaysFailRead(ctx: ?*anyopaque, lba: u64, count: u32, buf: ?[*]u8) callconv(.c) C.Ra8Err {
            _ = ctx;
            _ = lba;
            _ = count;
            _ = buf;
            return C.k_ra8_err_hw_error;
        }

        pub fn dummyWrite(ctx: ?*anyopaque, lba: u64, count: u32, buf: ?[*]const u8) callconv(.c) C.Ra8Err {
            _ = ctx;
            _ = lba;
            _ = count;
            _ = buf;
            return C.k_ra8_ok;
        }

        pub fn dummyCapacityOk(ctx: ?*anyopaque, block_count: ?*u64, block_size: ?*u32) callconv(.c) C.Ra8Err {
            _ = ctx;
            block_count.?.* = mc_fat16;
            block_size.?.* = mc_blk;
            return C.k_ra8_ok;
        }

        pub fn failCapacity(ctx: ?*anyopaque, block_count: ?*u64, block_size: ?*u32) callconv(.c) C.Ra8Err {
            _ = ctx;
            _ = block_count;
            _ = block_size;
            return C.k_ra8_err_hw_error;
        }

        pub fn zeroCountCapacity(ctx: ?*anyopaque, block_count: ?*u64, block_size: ?*u32) callconv(.c) C.Ra8Err {
            _ = ctx;
            block_count.?.* = 0;
            block_size.?.* = mc_blk;
            return C.k_ra8_ok;
        }

        pub fn put16(p: [*]u8, off: u32, v: u16) void {
            p[off] = @intCast(v & byte_mask);
            p[off + 1] = @intCast((v >> 8) & byte_mask);
        }

        pub fn put32(p: [*]u8, off: u32, v: u32) void {
            p[off] = @intCast(v & byte_mask);
            p[off + 1] = @intCast((v >> 8) & byte_mask);
            p[off + 2] = @intCast((v >> shift_byte_2) & byte_mask);
            p[off + 3] = @intCast((v >> shift_byte_3) & byte_mask);
        }

        pub fn allocDisk(sectors: u32) void {
            freeDisk();
            disk.block_count = sectors;
            disk.bytes = std.testing.allocator.alloc(u8, @as(usize, sectors) * mc_blk) catch @panic("alloc failed");
            @memset(disk.bytes, 0);
        }

        pub fn freeDisk() void {
            if (disk.bytes.len > 0) {
                std.testing.allocator.free(disk.bytes);
                disk.bytes = &.{};
            }
        }

        pub fn buildFat16Volume() void {
            allocDisk(mc_fat16);
            const bpb: [*]u8 = disk.bytes.ptr;
            put16(bpb, bpb_off_bytes_per_sec, @intCast(mc_blk));
            bpb[bpb_off_sec_per_clus] = 1;
            put16(bpb, bpb_off_rsvd_sec_cnt, 1);
            bpb[bpb_off_num_fats] = 2;
            put16(bpb, bpb_off_root_ent_cnt, 16);
            put16(bpb, bpb_off_tot_sec16, @intCast(mc_fat16));
            put16(bpb, bpb_off_fat_sz16, 32);
            bpb[bpb_off_sig0] = bpb_sig0_val;
            bpb[bpb_off_sig1] = bpb_sig1_val;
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
