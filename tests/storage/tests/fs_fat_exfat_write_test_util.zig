// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Shared fixture for `test_ra8_fs_fat_exfat_write_{bmp,dir}_cov`.

const std = @import("std");

pub fn forC(comptime C: type) type {
    return struct {
        pub const wc_block_size: u32 = 512;
        pub const wc_blocks_exfat: u32 = 131072;
        pub const wc_entry_bytes: u32 = 32;
        pub const wc_per_cluster: u32 = 128;
        pub const wc_entry_inuse: u32 = 0xC1;
        pub const wc_entry_eod: u32 = 0x00;
        pub const wc_fat_eoc: u32 = 0xFFFFFFFF;
        pub const wc_patch_start: u32 = 3;
        pub const wc_chain_offset: u32 = 100;
        pub const wc_shift_byte8: u32 = 8;
        pub const wc_shift_byte16: u32 = 16;
        pub const wc_shift_byte24: u32 = 24;
        pub const wc_mask_byte: u32 = 0xFF;
        pub const wc_name_too_long: u32 = 65;
        pub const wc_fill_byte: u32 = 0xA5;

        pub const wc_rd_never: i32 = -1;
        pub const wc_rd_at_r1: i32 = 0;
        pub const wc_rd_at_r2: i32 = 1;
        pub const wc_rd_at_r3: i32 = 2;
        pub const wc_rd_at_r4: i32 = 3;
        pub const wc_rd_at_r10: i32 = 9;
        pub const wc_rd_fat_get: i32 = 131;

        pub const wc_wr_never: i32 = -1;
        pub const wc_wr_at_w1: i32 = 0;
        pub const wc_wr_at_w3: i32 = 2;

        pub const WcDisk = struct {
            bytes: []u8 = &.{},
            block_count: u32 = 0,
        };

        pub var disk: WcDisk = .{};
        pub var rd_remaining: i32 = wc_rd_never;
        pub var wr_remaining: i32 = wc_wr_never;

        pub fn wcRead(ctx: ?*anyopaque, lba: u64, count: u32, buf: ?[*]u8) callconv(.c) C.Ra8Err {
            if (rd_remaining == 0) return C.k_ra8_err_out_of_range;
            if (rd_remaining > 0) rd_remaining -= 1;
            const d: *const WcDisk = @ptrCast(@alignCast(ctx orelse return C.k_ra8_err_invalid_arg));
            if (lba + count > d.block_count) return C.k_ra8_err_out_of_range;
            const n: usize = @as(usize, count) * wc_block_size;
            const off: usize = @as(usize, @intCast(lba)) * wc_block_size;
            @memcpy((buf orelse return C.k_ra8_err_null_ptr)[0..n], d.bytes[off..][0..n]);
            return C.k_ra8_ok;
        }

        pub fn wcWrite(ctx: ?*anyopaque, lba: u64, count: u32, buf: ?[*]const u8) callconv(.c) C.Ra8Err {
            if (wr_remaining == 0) return C.k_ra8_err_out_of_range;
            if (wr_remaining > 0) wr_remaining -= 1;
            const d: *WcDisk = @ptrCast(@alignCast(ctx orelse return C.k_ra8_err_invalid_arg));
            if (lba + count > d.block_count) return C.k_ra8_err_out_of_range;
            const n: usize = @as(usize, count) * wc_block_size;
            const off: usize = @as(usize, @intCast(lba)) * wc_block_size;
            @memcpy(d.bytes[off..][0..n], (buf orelse return C.k_ra8_err_null_ptr)[0..n]);
            return C.k_ra8_ok;
        }

        pub fn wcCapacity(ctx: ?*anyopaque, block_count: ?*u64, block_size: ?*u32) callconv(.c) C.Ra8Err {
            const d: *const WcDisk = @ptrCast(@alignCast(ctx orelse return C.k_ra8_err_invalid_arg));
            block_count.?.* = d.block_count;
            block_size.?.* = wc_block_size;
            return C.k_ra8_ok;
        }

        pub const ctrl_backend: C.Ra8FsBackend = .{
            .read_block = @ptrCast(&wcRead),
            .write_block = @ptrCast(&wcWrite),
            .get_capacity = @ptrCast(&wcCapacity),
            .ctx = &disk,
        };

        pub fn freeVolume() void {
            if (disk.bytes.len > 0) {
                std.testing.allocator.free(disk.bytes);
                disk.bytes = &.{};
            }
        }

        pub fn buildExfatVolume() void {
            freeVolume();
            rd_remaining = wc_rd_never;
            wr_remaining = wc_wr_never;
            const total: usize = @as(usize, wc_blocks_exfat) * wc_block_size;
            disk.bytes = std.testing.allocator.alloc(u8, total) catch @panic("alloc failed");
            disk.block_count = wc_blocks_exfat;
            @memset(disk.bytes[0..total], @intCast(wc_fill_byte));
            var opts: C.Ra8FsFormatOpts = .{};
            opts.type = C.k_ra8_fs_type_exfat;
            if (C.ra8_fs_format(&ctrl_backend, &opts) != C.k_ra8_ok) @panic("format failed");
        }

        pub fn rootEntryOff(h_in: ?*const C.Ra8FsMount, idx: u32) u32 {
            const h = h_in.?;
            const root_lba: u32 = @as(u32, @intCast(h.partition_base_lba + h.first_data_lba)) +
                @as(u32, @intCast(@as(u64, h.root_cluster - 2) * h.sectors_per_cluster));
            return (root_lba * wc_block_size) + (idx * wc_entry_bytes);
        }

        pub fn fatEntryOff(h_in: ?*const C.Ra8FsMount, clus: u32) u32 {
            const h = h_in.?;
            return @as(u32, @intCast((h.partition_base_lba + h.first_fat_lba) * wc_block_size)) +
                @as(u32, @intCast(@as(u64, clus) * 4));
        }

        pub fn diskSetU32le(off: u32, val: u32) void {
            disk.bytes[off] = @intCast(val & wc_mask_byte);
            disk.bytes[off + 1] = @intCast((val >> @intCast(wc_shift_byte8)) & wc_mask_byte);
            disk.bytes[off + 2] = @intCast((val >> @intCast(wc_shift_byte16)) & wc_mask_byte);
            disk.bytes[off + 3] = @intCast((val >> @intCast(wc_shift_byte24)) & wc_mask_byte);
        }

        pub fn patchRootFull(h: ?*const C.Ra8FsMount, start: u32) void {
            var i: u32 = start;
            while (i < wc_per_cluster) : (i += 1) {
                disk.bytes[rootEntryOff(h, i)] = @intCast(wc_entry_inuse);
            }
        }
    };
}
