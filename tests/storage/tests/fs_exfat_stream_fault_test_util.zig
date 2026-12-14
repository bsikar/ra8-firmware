// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Region-addressed fault injection for the exFAT streaming write paths.

const std = @import("std");

pub fn forC(comptime C: type) type {
    return struct {
        pub const k_flt_block_size: u32 = 512;
        pub const k_flt_blocks: u32 = 131072;
        pub const k_flt_payload: u32 = 4200;
        pub const k_flt_small: u32 = 200;
        pub const k_flt_fill: u32 = 0xA5;
        pub const k_flt_entry: u32 = 32;
        pub const k_flt_byte_mask: u32 = 0xFF;

        pub const flt_region_t = u8;
        pub const k_flt_region_none: flt_region_t = 0;
        pub const k_flt_region_fat: flt_region_t = 1;
        pub const k_flt_region_bitmap: flt_region_t = 2;
        pub const k_flt_region_dir: flt_region_t = 3;
        pub const k_flt_region_data: flt_region_t = 4;

        pub const flt_disk_t = extern struct {
            bytes: [*c]u8 = null,
            block_count: u32 = 0,
            fat_lba: u32 = 0,
            fat_secs: u32 = 0,
            bmp_lba: u32 = 0,
            bmp_secs: u32 = 0,
            dir_lba: u32 = 0,
            dir_secs: u32 = 0,
            heap_lba: u32 = 0,
        };

        pub var s_flt: flt_disk_t = .{};
        pub var s_flt_read_arm: flt_region_t = k_flt_region_none;
        pub var s_flt_write_arm: flt_region_t = k_flt_region_none;

        pub fn internal_flt_region_of(lba: u32) flt_region_t {
            if (lba >= s_flt.fat_lba and lba < s_flt.fat_lba + s_flt.fat_secs) return k_flt_region_fat;
            if (lba >= s_flt.bmp_lba and lba < s_flt.bmp_lba + s_flt.bmp_secs) return k_flt_region_bitmap;
            if (lba >= s_flt.dir_lba and lba < s_flt.dir_lba + s_flt.dir_secs) return k_flt_region_dir;
            if (lba >= s_flt.heap_lba) return k_flt_region_data;
            return k_flt_region_none;
        }

        pub fn internal_flt_arm_read(region: flt_region_t) void {
            s_flt_read_arm = region;
        }

        pub fn internal_flt_arm_write(region: flt_region_t) void {
            s_flt_write_arm = region;
        }

        pub fn internal_flt_read(ctx: ?*anyopaque, lba: u64, count: u32, buf: ?[*]u8) callconv(.c) C.ra8_err_t {
            _ = ctx;
            if (lba + count > s_flt.block_count) return C.k_ra8_err_out_of_range;
            if (s_flt_read_arm != k_flt_region_none and internal_flt_region_of(@intCast(lba)) == s_flt_read_arm) {
                s_flt_read_arm = k_flt_region_none;
                return C.k_ra8_err_out_of_range;
            }
            const n: usize = @as(usize, count) * k_flt_block_size;
            const off: usize = @as(usize, @intCast(lba)) * k_flt_block_size;
            @memcpy((buf orelse return C.k_ra8_err_null_ptr)[0..n], s_flt.bytes[off..][0..n]);
            return C.k_ra8_ok;
        }

        pub fn internal_flt_write(ctx: ?*anyopaque, lba: u64, count: u32, buf: ?[*]const u8) callconv(.c) C.ra8_err_t {
            _ = ctx;
            if (lba + count > s_flt.block_count) return C.k_ra8_err_out_of_range;
            if (s_flt_write_arm != k_flt_region_none and internal_flt_region_of(@intCast(lba)) == s_flt_write_arm) {
                s_flt_write_arm = k_flt_region_none;
                return C.k_ra8_err_out_of_range;
            }
            const n: usize = @as(usize, count) * k_flt_block_size;
            const off: usize = @as(usize, @intCast(lba)) * k_flt_block_size;
            @memcpy(s_flt.bytes[off..][0..n], (buf orelse return C.k_ra8_err_null_ptr)[0..n]);
            return C.k_ra8_ok;
        }

        pub fn internal_flt_capacity(ctx: ?*anyopaque, block_count: ?*u64, block_size: ?*u32) callconv(.c) C.ra8_err_t {
            _ = ctx;
            block_count.?.* = s_flt.block_count;
            block_size.?.* = k_flt_block_size;
            return C.k_ra8_ok;
        }

        pub const s_flt_backend: C.ra8_fs_backend_t = .{
            .read_block = @ptrCast(&internal_flt_read),
            .write_block = @ptrCast(&internal_flt_write),
            .get_capacity = @ptrCast(&internal_flt_capacity),
            .ctx = &s_flt,
        };

        pub fn internal_flt_free_volume() void {
            s_flt_read_arm = k_flt_region_none;
            s_flt_write_arm = k_flt_region_none;
            if (s_flt.bytes != null) {
                std.c.free(s_flt.bytes);
                s_flt.bytes = null;
            }
        }

        pub fn internal_flt_build_volume() void {
            internal_flt_free_volume();
            const total: usize = @as(usize, k_flt_blocks) * k_flt_block_size;
            s_flt.bytes = @ptrCast(std.c.malloc(total) orelse @panic("malloc failed"));
            s_flt.block_count = k_flt_blocks;
            @memset(s_flt.bytes[0..total], @intCast(k_flt_fill));
            var opts: C.ra8_fs_format_opts_t = .{};
            opts.type = C.k_ra8_fs_type_exfat;
            if (C.ra8_fs_format(&s_flt_backend, &opts) != C.k_ra8_ok) @panic("format failed");
        }

        pub fn internal_flt_bind_geometry(h_in: ?*const C.ra8_fs_mount_t) void {
            const h = h_in.?;
            const heap: u32 = @intCast(h.partition_base_lba + h.first_data_lba);
            const root = heap + ((h.root_cluster - 2) * h.sectors_per_cluster);
            const be = s_flt.bytes + (@as(usize, root) * k_flt_block_size);
            const bclu: u32 = @as(u32, be[0x14]) | (@as(u32, be[0x15]) << 8) |
                (@as(u32, be[0x16]) << 16) | (@as(u32, be[0x17]) << 24);
            s_flt.heap_lba = heap;
            s_flt.fat_lba = @intCast(h.partition_base_lba + h.first_fat_lba);
            s_flt.fat_secs = h.fat_size_sectors;
            s_flt.bmp_lba = heap + ((bclu - 2) * h.sectors_per_cluster);
            s_flt.bmp_secs = h.sectors_per_cluster;
            s_flt.dir_lba = root;
            s_flt.dir_secs = h.sectors_per_cluster;
        }

        pub fn internal_flt_mount(out_h: *?*C.ra8_fs_mount_t) void {
            if (C.ra8_fs_mount(&s_flt_backend, out_h) != C.k_ra8_ok) @panic("mount failed");
            internal_flt_bind_geometry(out_h.*.?);
        }

        var s_make_buf: [k_flt_payload]u8 = @splat(0);

        pub fn internal_flt_make_file(h: ?*C.ra8_fs_mount_t, name: [*:0]const u8, len: u32) void {
            var i: u32 = 0;
            while (i < len) : (i += 1) {
                s_make_buf[i] = @truncate(i & k_flt_byte_mask);
            }
            if (C.ra8_fs_write_file(h, name, &s_make_buf, len) != C.k_ra8_ok) @panic("write_file failed");
        }
    };
}
