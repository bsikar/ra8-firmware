// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Shared fixture for the exFAT mutate + `write_file` test executables.

const std = @import("std");

pub fn forC(comptime C: type) type {
    return struct {
        pub const k_mut_block_size: u32 = 512;
        pub const k_mut_blocks_exfat: u32 = 131072;
        pub const k_mut_entry_bytes: u32 = 32;
        pub const k_mut_strm_off_clus: u32 = 0x14;
        pub const k_mut_strm_off_dlen: u32 = 0x18;
        pub const k_mut_strm_off_flags: u32 = 1;
        pub const k_mut_file_secnt_off: u32 = 1;
        pub const k_mut_payload_two_cls: u32 = 5000;
        pub const k_mut_fat_eoc: u32 = 0xFFFFFFFF;
        pub const k_mut_no_fat_bit: u32 = 0x02;
        pub const k_mut_max_secondary: u32 = 19;
        pub const k_mut_root_bitmap_idx: u32 = 0;
        pub const k_mut_root_upcase_idx: u32 = 1;
        pub const k_mut_root_label_idx: u32 = 2;
        pub const k_mut_root_file0_idx: u32 = 3;
        pub const k_mut_root_strm0_idx: u32 = 4;
        pub const k_mut_root_name0_idx: u32 = 5;
        pub const k_mut_root_file1_idx: u32 = 6;
        pub const k_mut_shift_byte8: u32 = 8;
        pub const k_mut_shift_byte16: u32 = 16;
        pub const k_mut_shift_byte24: u32 = 24;
        pub const k_mut_mask_byte: u32 = 0xFF;
        pub const k_mut_type_file: u32 = 0x85;
        pub const k_mut_type_stream: u32 = 0xC0;
        pub const k_mut_type_name: u32 = 0xC1;
        pub const k_mut_type_bogus: u32 = 0x42;
        pub const k_mut_fill_byte: u32 = 0xA5;
        pub const k_mut_file_attr_off: u32 = 4;
        pub const k_mut_attr_directory: u32 = 0x10;
        pub const k_mut_cluster_first: u32 = 2;
        pub const k_mut_bits_per_byte: u32 = 8;

        pub const k_mut_fault_never: i32 = -1;

        pub const mut_disk_t = extern struct {
            bytes: [*c]u8 = null,
            block_count: u32 = 0,
        };

        pub const mut_list_ctx_t = extern struct {
            count: u32 = 0,
        };

        pub var s_disk: mut_disk_t = .{};
        pub var s_mut_rd_fail_in: i32 = k_mut_fault_never;
        pub var s_mut_wr_fail_in: i32 = k_mut_fault_never;

        pub fn internal_mut_read(ctx: ?*anyopaque, lba: u64, count: u32, buf: ?[*]u8) callconv(.c) C.ra8_err_t {
            if (s_mut_rd_fail_in == 0) {
                s_mut_rd_fail_in = k_mut_fault_never;
                return C.k_ra8_err_out_of_range;
            }
            if (s_mut_rd_fail_in > 0) s_mut_rd_fail_in -= 1;
            const d: *const mut_disk_t = @ptrCast(@alignCast(ctx orelse return C.k_ra8_err_invalid_arg));
            if (lba + count > d.block_count) return C.k_ra8_err_out_of_range;
            const n: usize = @as(usize, count) * k_mut_block_size;
            const off: usize = @as(usize, @intCast(lba)) * k_mut_block_size;
            @memcpy((buf orelse return C.k_ra8_err_null_ptr)[0..n], d.bytes[off..][0..n]);
            return C.k_ra8_ok;
        }

        pub fn internal_mut_write(ctx: ?*anyopaque, lba: u64, count: u32, buf: ?[*]const u8) callconv(.c) C.ra8_err_t {
            if (s_mut_wr_fail_in == 0) {
                s_mut_wr_fail_in = k_mut_fault_never;
                return C.k_ra8_err_out_of_range;
            }
            if (s_mut_wr_fail_in > 0) s_mut_wr_fail_in -= 1;
            const d: *mut_disk_t = @ptrCast(@alignCast(ctx orelse return C.k_ra8_err_invalid_arg));
            if (lba + count > d.block_count) return C.k_ra8_err_out_of_range;
            const n: usize = @as(usize, count) * k_mut_block_size;
            const off: usize = @as(usize, @intCast(lba)) * k_mut_block_size;
            @memcpy(d.bytes[off..][0..n], (buf orelse return C.k_ra8_err_null_ptr)[0..n]);
            return C.k_ra8_ok;
        }

        pub fn internal_mut_capacity(ctx: ?*anyopaque, block_count: ?*u64, block_size: ?*u32) callconv(.c) C.ra8_err_t {
            const d: *const mut_disk_t = @ptrCast(@alignCast(ctx orelse return C.k_ra8_err_invalid_arg));
            block_count.?.* = d.block_count;
            block_size.?.* = k_mut_block_size;
            return C.k_ra8_ok;
        }

        pub const s_backend: C.ra8_fs_backend_t = .{
            .read_block = @ptrCast(&internal_mut_read),
            .write_block = @ptrCast(&internal_mut_write),
            .get_capacity = @ptrCast(&internal_mut_capacity),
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
            const total: usize = @as(usize, k_mut_blocks_exfat) * k_mut_block_size;
            s_disk.bytes = @ptrCast(std.c.malloc(total) orelse @panic("malloc failed"));
            s_disk.block_count = k_mut_blocks_exfat;
            @memset(s_disk.bytes[0..total], @intCast(k_mut_fill_byte));
            s_mut_rd_fail_in = k_mut_fault_never;
            s_mut_wr_fail_in = k_mut_fault_never;
            var opts: C.ra8_fs_format_opts_t = .{};
            opts.type = C.k_ra8_fs_type_exfat;
            if (C.ra8_fs_format(&s_backend, &opts) != C.k_ra8_ok) @panic("format failed");
        }

        pub fn internal_count_cb(name: ?[*:0]const u8, attr: u8, size: u64, ctx: ?*anyopaque) callconv(.c) void {
            _ = name;
            _ = attr;
            _ = size;
            const lc: *mut_list_ctx_t = @ptrCast(@alignCast(ctx orelse return));
            lc.count += 1;
        }

        pub fn internal_root_byte(h_in: ?*const C.ra8_fs_mount_t, idx: u32) u32 {
            const h = h_in.?;
            const root_lba: u32 = @as(u32, @intCast(h.partition_base_lba + h.first_data_lba)) +
                @as(u32, @intCast(@as(u64, h.root_cluster - 2) * h.sectors_per_cluster));
            return (root_lba * k_mut_block_size) + (idx * k_mut_entry_bytes);
        }

        pub fn internal_fat_byte(h_in: ?*const C.ra8_fs_mount_t, clus: u32) u32 {
            const h = h_in.?;
            return @as(u32, @intCast((h.partition_base_lba + h.first_fat_lba) * k_mut_block_size)) +
                @as(u32, @intCast(@as(u64, clus) * 4));
        }

        pub fn internal_disk_set_u32le(off: u32, val: u32) void {
            s_disk.bytes[off] = @intCast(val & k_mut_mask_byte);
            s_disk.bytes[off + 1] = @intCast((val >> @intCast(k_mut_shift_byte8)) & k_mut_mask_byte);
            s_disk.bytes[off + 2] = @intCast((val >> @intCast(k_mut_shift_byte16)) & k_mut_mask_byte);
            s_disk.bytes[off + 3] = @intCast((val >> @intCast(k_mut_shift_byte24)) & k_mut_mask_byte);
        }

        pub fn internal_disk_get_u32le(off: u32) u32 {
            return @as(u32, s_disk.bytes[off]) |
                (@as(u32, s_disk.bytes[off + 1]) << @intCast(k_mut_shift_byte8)) |
                (@as(u32, s_disk.bytes[off + 2]) << @intCast(k_mut_shift_byte16)) |
                (@as(u32, s_disk.bytes[off + 3]) << @intCast(k_mut_shift_byte24));
        }

        pub fn internal_alloc_bitmap_used(h_in: ?*const C.ra8_fs_mount_t) u32 {
            const h = h_in.?;
            const entry_off = internal_root_byte(h, k_mut_root_bitmap_idx);
            const bmp_clus = internal_disk_get_u32le(entry_off + k_mut_strm_off_clus);
            const bmp_lba: u32 = @as(u32, @intCast(h.partition_base_lba + h.first_data_lba)) +
                @as(u32, @intCast(@as(u64, bmp_clus - k_mut_cluster_first) * h.sectors_per_cluster));
            const base = bmp_lba * k_mut_block_size;
            var used: u32 = 0;
            var i: u32 = 0;
            while (i < h.count_of_clusters) : (i += 1) {
                const byte = s_disk.bytes[base + (i / k_mut_bits_per_byte)];
                if (((byte >> @intCast(i % k_mut_bits_per_byte)) & 1) != 0) used += 1;
            }
            return used;
        }

        pub fn internal_alloc_bitmap_fill(h_in: ?*const C.ra8_fs_mount_t) void {
            const h = h_in.?;
            const entry_off = internal_root_byte(h, k_mut_root_bitmap_idx);
            const bmp_clus = internal_disk_get_u32le(entry_off + k_mut_strm_off_clus);
            const bmp_lba: u32 = @as(u32, @intCast(h.partition_base_lba + h.first_data_lba)) +
                @as(u32, @intCast(@as(u64, bmp_clus - k_mut_cluster_first) * h.sectors_per_cluster));
            const base = bmp_lba * k_mut_block_size;
            const bytes: u32 = (h.count_of_clusters + k_mut_bits_per_byte - 1) / k_mut_bits_per_byte;
            @memset(s_disk.bytes[base..][0..bytes], @intCast(k_mut_mask_byte));
        }

        pub fn internal_mark_first_file_as_directory(h: ?*const C.ra8_fs_mount_t) void {
            const entry_off = internal_root_byte(h, k_mut_root_file0_idx);
            s_disk.bytes[entry_off + k_mut_file_attr_off] |= @intCast(k_mut_attr_directory);
        }
    };
}
