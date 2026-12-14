// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Shared fixture for `test_ra8_fs_fat_exfat_write_{bmp,dir}_cov`.

const std = @import("std");

pub fn forC(comptime C: type) type {
    return struct {
        pub const k_wc_block_size: u32 = 512;
        pub const k_wc_blocks_exfat: u32 = 131072;
        pub const k_wc_entry_bytes: u32 = 32;
        pub const k_wc_per_cluster: u32 = 128;
        pub const k_wc_entry_inuse: u32 = 0xC1;
        pub const k_wc_entry_eod: u32 = 0x00;
        pub const k_wc_fat_eoc: u32 = 0xFFFFFFFF;
        pub const k_wc_patch_start: u32 = 3;
        pub const k_wc_chain_offset: u32 = 100;
        pub const k_wc_shift_byte8: u32 = 8;
        pub const k_wc_shift_byte16: u32 = 16;
        pub const k_wc_shift_byte24: u32 = 24;
        pub const k_wc_mask_byte: u32 = 0xFF;
        pub const k_wc_name_too_long: u32 = 65;
        pub const k_wc_fill_byte: u32 = 0xA5;

        pub const k_wc_rd_never: i32 = -1;
        pub const k_wc_rd_at_r1: i32 = 0;
        pub const k_wc_rd_at_r2: i32 = 1;
        pub const k_wc_rd_at_r3: i32 = 2;
        pub const k_wc_rd_at_r4: i32 = 3;
        pub const k_wc_rd_at_r10: i32 = 9;
        pub const k_wc_rd_fat_get: i32 = 131;

        pub const k_wc_wr_never: i32 = -1;
        pub const k_wc_wr_at_w1: i32 = 0;
        pub const k_wc_wr_at_w3: i32 = 2;

        pub const wc_disk_t = extern struct {
            bytes: [*c]u8 = null,
            block_count: u32 = 0,
        };

        pub var s_disk: wc_disk_t = .{};
        pub var s_rd_remaining: i32 = k_wc_rd_never;
        pub var s_wr_remaining: i32 = k_wc_wr_never;

        pub fn internal_wc_read(ctx: ?*anyopaque, lba: u64, count: u32, buf: ?[*]u8) callconv(.c) C.ra8_err_t {
            if (s_rd_remaining == 0) return C.k_ra8_err_out_of_range;
            if (s_rd_remaining > 0) s_rd_remaining -= 1;
            const d: *const wc_disk_t = @ptrCast(@alignCast(ctx orelse return C.k_ra8_err_invalid_arg));
            if (lba + count > d.block_count) return C.k_ra8_err_out_of_range;
            const n: usize = @as(usize, count) * k_wc_block_size;
            const off: usize = @as(usize, @intCast(lba)) * k_wc_block_size;
            @memcpy((buf orelse return C.k_ra8_err_null_ptr)[0..n], d.bytes[off..][0..n]);
            return C.k_ra8_ok;
        }

        pub fn internal_wc_write(ctx: ?*anyopaque, lba: u64, count: u32, buf: ?[*]const u8) callconv(.c) C.ra8_err_t {
            if (s_wr_remaining == 0) return C.k_ra8_err_out_of_range;
            if (s_wr_remaining > 0) s_wr_remaining -= 1;
            const d: *wc_disk_t = @ptrCast(@alignCast(ctx orelse return C.k_ra8_err_invalid_arg));
            if (lba + count > d.block_count) return C.k_ra8_err_out_of_range;
            const n: usize = @as(usize, count) * k_wc_block_size;
            const off: usize = @as(usize, @intCast(lba)) * k_wc_block_size;
            @memcpy(d.bytes[off..][0..n], (buf orelse return C.k_ra8_err_null_ptr)[0..n]);
            return C.k_ra8_ok;
        }

        pub fn internal_wc_capacity(ctx: ?*anyopaque, block_count: ?*u64, block_size: ?*u32) callconv(.c) C.ra8_err_t {
            const d: *const wc_disk_t = @ptrCast(@alignCast(ctx orelse return C.k_ra8_err_invalid_arg));
            block_count.?.* = d.block_count;
            block_size.?.* = k_wc_block_size;
            return C.k_ra8_ok;
        }

        pub const s_ctrl_backend: C.ra8_fs_backend_t = .{
            .read_block = @ptrCast(&internal_wc_read),
            .write_block = @ptrCast(&internal_wc_write),
            .get_capacity = @ptrCast(&internal_wc_capacity),
            .ctx = &s_disk,
        };

        pub fn internal_free_volume() void {
            if (s_disk.bytes != null) {
                std.c.free(s_disk.bytes);
                s_disk.bytes = null;
            }
        }

        pub fn internal_build_exfat_volume() void {
            internal_free_volume();
            s_rd_remaining = k_wc_rd_never;
            s_wr_remaining = k_wc_wr_never;
            const total: usize = @as(usize, k_wc_blocks_exfat) * k_wc_block_size;
            s_disk.bytes = @ptrCast(std.c.malloc(total) orelse @panic("malloc failed"));
            s_disk.block_count = k_wc_blocks_exfat;
            @memset(s_disk.bytes[0..total], @intCast(k_wc_fill_byte));
            var opts: C.ra8_fs_format_opts_t = .{};
            opts.type = C.k_ra8_fs_type_exfat;
            if (C.ra8_fs_format(&s_ctrl_backend, &opts) != C.k_ra8_ok) @panic("format failed");
        }

        pub fn internal_root_entry_off(h_in: ?*const C.ra8_fs_mount_t, idx: u32) u32 {
            const h = h_in.?;
            const root_lba: u32 = @as(u32, @intCast(h.partition_base_lba + h.first_data_lba)) +
                @as(u32, @intCast(@as(u64, h.root_cluster - 2) * h.sectors_per_cluster));
            return (root_lba * k_wc_block_size) + (idx * k_wc_entry_bytes);
        }

        pub fn internal_fat_entry_off(h_in: ?*const C.ra8_fs_mount_t, clus: u32) u32 {
            const h = h_in.?;
            return @as(u32, @intCast((h.partition_base_lba + h.first_fat_lba) * k_wc_block_size)) +
                @as(u32, @intCast(@as(u64, clus) * 4));
        }

        pub fn internal_disk_set_u32le(off: u32, val: u32) void {
            s_disk.bytes[off] = @intCast(val & k_wc_mask_byte);
            s_disk.bytes[off + 1] = @intCast((val >> @intCast(k_wc_shift_byte8)) & k_wc_mask_byte);
            s_disk.bytes[off + 2] = @intCast((val >> @intCast(k_wc_shift_byte16)) & k_wc_mask_byte);
            s_disk.bytes[off + 3] = @intCast((val >> @intCast(k_wc_shift_byte24)) & k_wc_mask_byte);
        }

        pub fn internal_patch_root_full(h: ?*const C.ra8_fs_mount_t, start: u32) void {
            var i: u32 = start;
            while (i < k_wc_per_cluster) : (i += 1) {
                s_disk.bytes[internal_root_entry_off(h, i)] = @intCast(k_wc_entry_inuse);
            }
        }
    };
}
