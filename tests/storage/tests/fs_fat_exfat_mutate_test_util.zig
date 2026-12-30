// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Shared fixture for the exFAT mutate + `write_file` test executables.

const std = @import("std");

pub fn forC(comptime C: type) type {
    return struct {
        pub const mut_block_size: u32 = 512;
        pub const mut_blocks_exfat: u32 = 131072;
        pub const mut_entry_bytes: u32 = 32;
        pub const mut_strm_off_clus: u32 = 0x14;
        pub const mut_strm_off_dlen: u32 = 0x18;
        pub const mut_strm_off_flags: u32 = 1;
        pub const mut_file_secnt_off: u32 = 1;
        pub const mut_payload_two_cls: u32 = 5000;
        pub const mut_fat_eoc: u32 = 0xFFFFFFFF;
        pub const mut_no_fat_bit: u32 = 0x02;
        pub const mut_max_secondary: u32 = 19;
        pub const mut_root_bitmap_idx: u32 = 0;
        pub const mut_root_upcase_idx: u32 = 1;
        pub const mut_root_label_idx: u32 = 2;
        pub const mut_root_file0_idx: u32 = 3;
        pub const mut_root_strm0_idx: u32 = 4;
        pub const mut_root_name0_idx: u32 = 5;
        pub const mut_root_file1_idx: u32 = 6;
        pub const mut_shift_byte8: u32 = 8;
        pub const mut_shift_byte16: u32 = 16;
        pub const mut_shift_byte24: u32 = 24;
        pub const mut_mask_byte: u32 = 0xFF;
        pub const mut_type_file: u32 = 0x85;
        pub const mut_type_stream: u32 = 0xC0;
        pub const mut_type_name: u32 = 0xC1;
        pub const mut_type_bogus: u32 = 0x42;
        pub const mut_fill_byte: u32 = 0xA5;
        pub const mut_file_attr_off: u32 = 4;
        pub const mut_attr_directory: u32 = 0x10;
        pub const mut_cluster_first: u32 = 2;
        pub const mut_bits_per_byte: u32 = 8;

        pub const mut_fault_never: i32 = -1;

        pub const MutDisk = struct {
            bytes: []u8 = &.{},
            block_count: u32 = 0,
        };

        pub const MutListCtx = extern struct {
            count: u32 = 0,
        };

        pub var disk: MutDisk = .{};
        pub var mut_rd_fail_in: i32 = mut_fault_never;
        pub var mut_wr_fail_in: i32 = mut_fault_never;

        pub fn mutRead(ctx: ?*anyopaque, lba: u64, count: u32, buf: ?[*]u8) C.Ra8Err {
            if (mut_rd_fail_in == 0) {
                mut_rd_fail_in = mut_fault_never;
                return C.out_of_range;
            }
            if (mut_rd_fail_in > 0) mut_rd_fail_in -= 1;
            const d: *const MutDisk = @ptrCast(@alignCast(ctx orelse return C.invalid_arg));
            if (lba + count > d.block_count) return C.out_of_range;
            const n: usize = @as(usize, count) * mut_block_size;
            const off: usize = @as(usize, @intCast(lba)) * mut_block_size;
            @memcpy((buf orelse return C.null_ptr)[0..n], d.bytes[off..][0..n]);
            return C.ok;
        }

        pub fn mutWrite(ctx: ?*anyopaque, lba: u64, count: u32, buf: ?[*]const u8) C.Ra8Err {
            if (mut_wr_fail_in == 0) {
                mut_wr_fail_in = mut_fault_never;
                return C.out_of_range;
            }
            if (mut_wr_fail_in > 0) mut_wr_fail_in -= 1;
            const d: *MutDisk = @ptrCast(@alignCast(ctx orelse return C.invalid_arg));
            if (lba + count > d.block_count) return C.out_of_range;
            const n: usize = @as(usize, count) * mut_block_size;
            const off: usize = @as(usize, @intCast(lba)) * mut_block_size;
            @memcpy(d.bytes[off..][0..n], (buf orelse return C.null_ptr)[0..n]);
            return C.ok;
        }

        pub fn mutCapacity(ctx: ?*anyopaque, block_count: ?*u64, block_size: ?*u32) C.Ra8Err {
            const d: *const MutDisk = @ptrCast(@alignCast(ctx orelse return C.invalid_arg));
            block_count.?.* = d.block_count;
            block_size.?.* = mut_block_size;
            return C.ok;
        }

        pub const backend: C.Ra8FsBackend = .{
            .read_block = @ptrCast(&mutRead),
            .write_block = @ptrCast(&mutWrite),
            .get_capacity = @ptrCast(&mutCapacity),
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
            const total: usize = @as(usize, mut_blocks_exfat) * mut_block_size;
            disk.bytes = std.testing.allocator.alloc(u8, total) catch @panic("alloc failed");
            disk.block_count = mut_blocks_exfat;
            @memset(disk.bytes[0..total], @intCast(mut_fill_byte));
            mut_rd_fail_in = mut_fault_never;
            mut_wr_fail_in = mut_fault_never;
            var opts: C.Ra8FsFormatOpts = .{};
            opts.type = C.ra8_fs_type_exfat;
            if (C.ra8_fs_format(&backend, &opts) != C.ok) @panic("format failed");
        }

        pub fn countCb(name: ?[*:0]const u8, attr: u8, size: u64, ctx: ?*anyopaque) void {
            _ = name;
            _ = attr;
            _ = size;
            const lc: *MutListCtx = @ptrCast(@alignCast(ctx orelse return));
            lc.count += 1;
        }

        pub fn rootByte(h_in: ?*const C.Ra8FsMount, idx: u32) u32 {
            const h = h_in.?;
            const root_lba: u32 = @as(u32, @intCast(h.partition_base_lba + h.first_data_lba)) +
                @as(u32, @intCast(@as(u64, h.root_cluster - 2) * h.sectors_per_cluster));
            return (root_lba * mut_block_size) + (idx * mut_entry_bytes);
        }

        pub fn fatByte(h_in: ?*const C.Ra8FsMount, clus: u32) u32 {
            const h = h_in.?;
            return @as(u32, @intCast((h.partition_base_lba + h.first_fat_lba) * mut_block_size)) +
                @as(u32, @intCast(@as(u64, clus) * 4));
        }

        pub fn diskSetU32le(off: u32, val: u32) void {
            disk.bytes[off] = @intCast(val & mut_mask_byte);
            disk.bytes[off + 1] = @intCast((val >> @intCast(mut_shift_byte8)) & mut_mask_byte);
            disk.bytes[off + 2] = @intCast((val >> @intCast(mut_shift_byte16)) & mut_mask_byte);
            disk.bytes[off + 3] = @intCast((val >> @intCast(mut_shift_byte24)) & mut_mask_byte);
        }

        pub fn diskGetU32le(off: u32) u32 {
            return @as(u32, disk.bytes[off]) |
                (@as(u32, disk.bytes[off + 1]) << @intCast(mut_shift_byte8)) |
                (@as(u32, disk.bytes[off + 2]) << @intCast(mut_shift_byte16)) |
                (@as(u32, disk.bytes[off + 3]) << @intCast(mut_shift_byte24));
        }

        pub fn allocBitmapUsed(h_in: ?*const C.Ra8FsMount) u32 {
            const h = h_in.?;
            const entry_off = rootByte(h, mut_root_bitmap_idx);
            const bmp_clus = diskGetU32le(entry_off + mut_strm_off_clus);
            const bmp_lba: u32 = @as(u32, @intCast(h.partition_base_lba + h.first_data_lba)) +
                @as(u32, @intCast(@as(u64, bmp_clus - mut_cluster_first) * h.sectors_per_cluster));
            const base = bmp_lba * mut_block_size;
            var used: u32 = 0;
            var i: u32 = 0;
            while (i < h.count_of_clusters) : (i += 1) {
                const byte = disk.bytes[base + (i / mut_bits_per_byte)];
                if (((byte >> @intCast(i % mut_bits_per_byte)) & 1) != 0) used += 1;
            }
            return used;
        }

        pub fn allocBitmapFill(h_in: ?*const C.Ra8FsMount) void {
            const h = h_in.?;
            const entry_off = rootByte(h, mut_root_bitmap_idx);
            const bmp_clus = diskGetU32le(entry_off + mut_strm_off_clus);
            const bmp_lba: u32 = @as(u32, @intCast(h.partition_base_lba + h.first_data_lba)) +
                @as(u32, @intCast(@as(u64, bmp_clus - mut_cluster_first) * h.sectors_per_cluster));
            const base = bmp_lba * mut_block_size;
            const bytes: u32 = (h.count_of_clusters + mut_bits_per_byte - 1) / mut_bits_per_byte;
            @memset(disk.bytes[base..][0..bytes], @intCast(mut_mask_byte));
        }

        pub fn markFirstFileAsDirectory(h: ?*const C.Ra8FsMount) void {
            var idx: u32 = mut_root_file0_idx;
            while (idx < 32) : (idx += 1) {
                const entry_off = rootByte(h, idx);
                if (disk.bytes[entry_off] == 0x85) {
                    disk.bytes[entry_off + mut_file_attr_off] |= @intCast(mut_attr_directory);
                    return;
                }
            }
            const entry_off = rootByte(h, mut_root_file0_idx);
            disk.bytes[entry_off + mut_file_attr_off] |= @intCast(mut_attr_directory);
        }
    };
}
