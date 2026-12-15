// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Shared fixture for `test_ra8_fs_fat_mount_cov` and `test_ra8_fs_mount_partition`.

const std = @import("std");

pub fn forC(comptime C: type) type {
    return struct {
        pub const k_bpb_off_bytes_per_sec: u16 = 11;
        pub const k_bpb_off_sec_per_clus: u16 = 13;
        pub const k_bpb_off_rsvd_sec_cnt: u16 = 14;
        pub const k_bpb_off_num_fats: u16 = 16;
        pub const k_bpb_off_root_ent_cnt: u16 = 17;
        pub const k_bpb_off_tot_sec16: u16 = 19;
        pub const k_bpb_off_fat_sz16: u16 = 22;
        pub const k_mbr_off_part_type: u16 = 0x1C2;
        pub const k_mbr_off_part_lba: u16 = 0x1C6;
        pub const k_bpb_off_sig0: u16 = 510;
        pub const k_bpb_off_sig1: u16 = 511;

        pub const k_gpt_off_entry_lba: u8 = 0x48;
        pub const k_gpt_off_entry_lba_hi: u8 = 0x4C;
        pub const k_gpt_off_entry_count: u8 = 0x50;
        pub const k_gpt_off_entry_size: u8 = 0x54;

        pub const k_bpb_sig0_val: u8 = 0x55;
        pub const k_bpb_sig1_val: u8 = 0xAA;
        pub const k_mbr_type_gpt: u8 = 0xEE;
        pub const k_byte_mask: u8 = 0xFF;
        pub const k_shift_byte_2: u8 = 16;
        pub const k_shift_byte_3: u8 = 24;

        pub const k_mc_blk: u32 = 512;
        pub const k_mc_fat16: u32 = 8 * 1024;

        pub const mc_disk_t = extern struct {
            bytes: [*c]u8 = null,
            block_count: u32 = 0,
        };

        pub var s_disk: mc_disk_t = .{};

        pub fn internal_mc_read(ctx: ?*anyopaque, lba: u64, count: u32, buf: ?[*]u8) callconv(.c) C.ra8_err_t {
            const d: *const mc_disk_t = @ptrCast(@alignCast(ctx orelse return C.k_ra8_err_invalid_arg));
            if (lba + count > d.block_count) return C.k_ra8_err_out_of_range;
            const n: usize = @as(usize, count) * k_mc_blk;
            const off: usize = @as(usize, @intCast(lba)) * k_mc_blk;
            @memcpy((buf orelse return C.k_ra8_err_null_ptr)[0..n], d.bytes[off..][0..n]);
            return C.k_ra8_ok;
        }

        pub fn internal_mc_write(ctx: ?*anyopaque, lba: u64, count: u32, buf: ?[*]const u8) callconv(.c) C.ra8_err_t {
            const d: *mc_disk_t = @ptrCast(@alignCast(ctx orelse return C.k_ra8_err_invalid_arg));
            if (lba + count > d.block_count) return C.k_ra8_err_out_of_range;
            const n: usize = @as(usize, count) * k_mc_blk;
            const off: usize = @as(usize, @intCast(lba)) * k_mc_blk;
            @memcpy(d.bytes[off..][0..n], (buf orelse return C.k_ra8_err_null_ptr)[0..n]);
            return C.k_ra8_ok;
        }

        pub fn internal_mc_capacity(ctx: ?*anyopaque, block_count: ?*u64, block_size: ?*u32) callconv(.c) C.ra8_err_t {
            const d: *const mc_disk_t = @ptrCast(@alignCast(ctx orelse return C.k_ra8_err_invalid_arg));
            block_count.?.* = d.block_count;
            block_size.?.* = k_mc_blk;
            return C.k_ra8_ok;
        }

        pub const s_backend: C.ra8_fs_backend_t = .{
            .read_block = @ptrCast(&internal_mc_read),
            .write_block = @ptrCast(&internal_mc_write),
            .get_capacity = @ptrCast(&internal_mc_capacity),
            .ctx = &s_disk,
        };

        pub fn internal_always_fail_read(ctx: ?*anyopaque, lba: u64, count: u32, buf: ?[*]u8) callconv(.c) C.ra8_err_t {
            _ = ctx;
            _ = lba;
            _ = count;
            _ = buf;
            return C.k_ra8_err_hw_error;
        }

        pub fn internal_dummy_write(ctx: ?*anyopaque, lba: u64, count: u32, buf: ?[*]const u8) callconv(.c) C.ra8_err_t {
            _ = ctx;
            _ = lba;
            _ = count;
            _ = buf;
            return C.k_ra8_ok;
        }

        pub fn internal_dummy_capacity_ok(ctx: ?*anyopaque, block_count: ?*u64, block_size: ?*u32) callconv(.c) C.ra8_err_t {
            _ = ctx;
            block_count.?.* = k_mc_fat16;
            block_size.?.* = k_mc_blk;
            return C.k_ra8_ok;
        }

        pub fn internal_fail_capacity(ctx: ?*anyopaque, block_count: ?*u64, block_size: ?*u32) callconv(.c) C.ra8_err_t {
            _ = ctx;
            _ = block_count;
            _ = block_size;
            return C.k_ra8_err_hw_error;
        }

        pub fn internal_zero_count_capacity(ctx: ?*anyopaque, block_count: ?*u64, block_size: ?*u32) callconv(.c) C.ra8_err_t {
            _ = ctx;
            block_count.?.* = 0;
            block_size.?.* = k_mc_blk;
            return C.k_ra8_ok;
        }

        pub fn internal_put16(p: [*]u8, off: u32, v: u16) void {
            p[off] = @intCast(v & k_byte_mask);
            p[off + 1] = @intCast((v >> 8) & k_byte_mask);
        }

        pub fn internal_put32(p: [*]u8, off: u32, v: u32) void {
            p[off] = @intCast(v & k_byte_mask);
            p[off + 1] = @intCast((v >> 8) & k_byte_mask);
            p[off + 2] = @intCast((v >> k_shift_byte_2) & k_byte_mask);
            p[off + 3] = @intCast((v >> k_shift_byte_3) & k_byte_mask);
        }

        pub fn internal_alloc_disk(sectors: u32) void {
            if (s_disk.bytes != null) {
                std.c.free(s_disk.bytes);
                s_disk.bytes = null;
            }
            s_disk.block_count = sectors;
            const raw = std.c.calloc(1, @as(usize, sectors) * k_mc_blk) orelse @panic("calloc failed");
            s_disk.bytes = @ptrCast(raw);
        }

        pub fn internal_free_disk() void {
            if (s_disk.bytes != null) {
                std.c.free(s_disk.bytes);
                s_disk.bytes = null;
            }
        }

        pub fn internal_build_fat16_volume() void {
            internal_alloc_disk(k_mc_fat16);
            const bpb: [*]u8 = @ptrCast(s_disk.bytes);
            internal_put16(bpb, k_bpb_off_bytes_per_sec, @intCast(k_mc_blk));
            bpb[k_bpb_off_sec_per_clus] = 1;
            internal_put16(bpb, k_bpb_off_rsvd_sec_cnt, 1);
            bpb[k_bpb_off_num_fats] = 2;
            internal_put16(bpb, k_bpb_off_root_ent_cnt, 16);
            internal_put16(bpb, k_bpb_off_tot_sec16, @intCast(k_mc_fat16));
            internal_put16(bpb, k_bpb_off_fat_sz16, 32);
            bpb[k_bpb_off_sig0] = k_bpb_sig0_val;
            bpb[k_bpb_off_sig1] = k_bpb_sig1_val;
        }

        pub fn internal_write_protective_mbr(buf: [*c]u8, part_lba: u32) void {
            buf[k_bpb_off_sig0] = k_bpb_sig0_val;
            buf[k_bpb_off_sig1] = k_bpb_sig1_val;
            buf[k_mbr_off_part_type] = k_mbr_type_gpt;
            internal_put32(buf, k_mbr_off_part_lba, part_lba);
        }

        pub fn internal_write_gpt_header(buf: [*c]u8, entry_lba: u32, entry_lba_hi: u32, count: u32, size: u32) void {
            const k_efi = [8]u8{ 0x45, 0x46, 0x49, 0x20, 0x50, 0x41, 0x52, 0x54 };
            @memcpy(buf[0..8], &k_efi);
            internal_put32(buf, k_gpt_off_entry_lba, entry_lba);
            internal_put32(buf, k_gpt_off_entry_lba_hi, entry_lba_hi);
            internal_put32(buf, k_gpt_off_entry_count, count);
            internal_put32(buf, k_gpt_off_entry_size, size);
        }
    };
}
