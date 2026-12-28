// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Region-addressed fault injection for the exFAT streaming write paths.

const std = @import("std");

pub fn forC(comptime C: type) type {
    return struct {
        pub const flt_block_size: u32 = 512;
        pub const flt_blocks: u32 = 131072;
        pub const flt_payload: u32 = 4200;
        pub const flt_small: u32 = 200;
        pub const flt_fill: u32 = 0xA5;
        pub const flt_entry: u32 = 32;
        pub const flt_byte_mask: u32 = 0xFF;

        pub const FltRegion = u8;
        pub const flt_region_none: FltRegion = 0;
        pub const flt_region_fat: FltRegion = 1;
        pub const flt_region_bitmap: FltRegion = 2;
        pub const flt_region_dir: FltRegion = 3;
        pub const flt_region_data: FltRegion = 4;

        pub const FltDisk = struct {
            bytes: []u8 = &.{},
            block_count: u32 = 0,
            fat_lba: u32 = 0,
            fat_secs: u32 = 0,
            bmp_lba: u32 = 0,
            bmp_secs: u32 = 0,
            dir_lba: u32 = 0,
            dir_secs: u32 = 0,
            heap_lba: u32 = 0,
        };

        pub var flt: FltDisk = .{};
        pub var flt_read_arm: FltRegion = flt_region_none;
        pub var flt_write_arm: FltRegion = flt_region_none;

        pub fn fltRegionOf(lba: u32) FltRegion {
            if (lba >= flt.fat_lba and lba < flt.fat_lba + flt.fat_secs) return flt_region_fat;
            if (lba >= flt.bmp_lba and lba < flt.bmp_lba + flt.bmp_secs) return flt_region_bitmap;
            if (lba >= flt.dir_lba and lba < flt.dir_lba + flt.dir_secs) return flt_region_dir;
            if (lba >= flt.heap_lba) return flt_region_data;
            return flt_region_none;
        }

        pub fn fltArmRead(region: FltRegion) void {
            flt_read_arm = region;
        }

        pub fn fltArmWrite(region: FltRegion) void {
            flt_write_arm = region;
        }

        pub fn fltRead(ctx: ?*anyopaque, lba: u64, count: u32, buf: ?[*]u8) callconv(.c) C.Ra8Err {
            _ = ctx;
            if (lba + count > flt.block_count) return C.k_ra8_err_out_of_range;
            if (flt_read_arm != flt_region_none and fltRegionOf(@intCast(lba)) == flt_read_arm) {
                flt_read_arm = flt_region_none;
                return C.k_ra8_err_out_of_range;
            }
            const n: usize = @as(usize, count) * flt_block_size;
            const off: usize = @as(usize, @intCast(lba)) * flt_block_size;
            @memcpy((buf orelse return C.k_ra8_err_null_ptr)[0..n], flt.bytes[off..][0..n]);
            return C.k_ra8_ok;
        }

        pub fn fltWrite(ctx: ?*anyopaque, lba: u64, count: u32, buf: ?[*]const u8) callconv(.c) C.Ra8Err {
            _ = ctx;
            if (lba + count > flt.block_count) return C.k_ra8_err_out_of_range;
            if (flt_write_arm != flt_region_none and fltRegionOf(@intCast(lba)) == flt_write_arm) {
                flt_write_arm = flt_region_none;
                return C.k_ra8_err_out_of_range;
            }
            const n: usize = @as(usize, count) * flt_block_size;
            const off: usize = @as(usize, @intCast(lba)) * flt_block_size;
            @memcpy(flt.bytes[off..][0..n], (buf orelse return C.k_ra8_err_null_ptr)[0..n]);
            return C.k_ra8_ok;
        }

        pub fn fltCapacity(ctx: ?*anyopaque, block_count: ?*u64, block_size: ?*u32) callconv(.c) C.Ra8Err {
            _ = ctx;
            block_count.?.* = flt.block_count;
            block_size.?.* = flt_block_size;
            return C.k_ra8_ok;
        }

        pub const flt_backend: C.Ra8FsBackend = .{
            .read_block = @ptrCast(&fltRead),
            .write_block = @ptrCast(&fltWrite),
            .get_capacity = @ptrCast(&fltCapacity),
            .ctx = &flt,
        };

        pub fn fltFreeVolume() void {
            flt_read_arm = flt_region_none;
            flt_write_arm = flt_region_none;
            if (flt.bytes.len > 0) {
                std.testing.allocator.free(flt.bytes);
                flt.bytes = &.{};
            }
        }

        pub fn fltBuildVolume() void {
            fltFreeVolume();
            const total: usize = @as(usize, flt_blocks) * flt_block_size;
            flt.bytes = std.testing.allocator.alloc(u8, total) catch @panic("alloc failed");
            flt.block_count = flt_blocks;
            @memset(flt.bytes[0..total], @intCast(flt_fill));
            var opts: C.Ra8FsFormatOpts = .{};
            opts.type = C.k_ra8_fs_type_exfat;
            if (C.ra8_fs_format(&flt_backend, &opts) != C.k_ra8_ok) @panic("format failed");
        }

        pub fn fltBindGeometry(h_in: ?*const C.Ra8FsMount) void {
            const h = h_in.?;
            const heap: u32 = @intCast(h.partition_base_lba + h.first_data_lba);
            const root = heap + ((h.root_cluster - 2) * h.sectors_per_cluster);
            const be = flt.bytes.ptr + (@as(usize, root) * flt_block_size);
            const bclu: u32 = @as(u32, be[0x14]) | (@as(u32, be[0x15]) << 8) |
                (@as(u32, be[0x16]) << 16) | (@as(u32, be[0x17]) << 24);
            flt.heap_lba = heap;
            flt.fat_lba = @intCast(h.partition_base_lba + h.first_fat_lba);
            flt.fat_secs = h.fat_size_sectors;
            flt.bmp_lba = heap + ((bclu - 2) * h.sectors_per_cluster);
            flt.bmp_secs = h.sectors_per_cluster;
            flt.dir_lba = root;
            flt.dir_secs = h.sectors_per_cluster;
        }

        pub fn fltMount(out_h: *?*C.Ra8FsMount) void {
            if (C.ra8_fs_mount(&flt_backend, out_h) != C.k_ra8_ok) @panic("mount failed");
            fltBindGeometry(out_h.*.?);
        }

        var make_buf: [flt_payload]u8 = @splat(0);

        pub fn fltMakeFile(h: ?*C.Ra8FsMount, name: [*:0]const u8, len: u32) void {
            var i: u32 = 0;
            while (i < len) : (i += 1) {
                make_buf[i] = @truncate(i & flt_byte_mask);
            }
            if (C.ra8_fs_write_file(h, name, &make_buf, len) != C.k_ra8_ok) @panic("write_file failed");
        }
    };
}
