// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! RAM-backed block device and helpers shared by the formatter tests.

const std = @import("std");

pub fn forC(comptime C: type) type {
    return struct {
        pub const fmt_fill_unformatted: u8 = 0xA5;

        pub const fs_pattern_stride: u8 = 31;
        pub const fs_spc_max: u8 = 128;
        pub const fs_pattern_bias: u8 = 7;

        pub const fs_block_size_unsupported: u16 = 8192;

        pub const fmt_block_size: u32 = 512;
        pub const fmt_blocks_fat12: u32 = 1024;
        pub const fmt_blocks_fat16: u32 = 8192;
        pub const fmt_blocks_fat32: u32 = 73728;
        pub const fmt_blocks_tiny: u32 = 64;
        pub const fmt_payload_bytes: u32 = 1300;
        pub const fmt_blocks_exfat: u32 = 131072;

        pub const exfat_de_spc_off: u32 = 109;
        pub const exfat_blk_64m: u32 = 131072;
        pub const exfat_blk_1g: u32 = 2097152;
        pub const exfat_blk_64g: u32 = 134217728;
        pub const exfat_blk_512g: u32 = 1073741824;
        pub const exfat_spc_64m: u32 = 3;
        pub const exfat_spc_1g: u32 = 6;
        pub const exfat_spc_64g: u32 = 8;
        pub const exfat_spc_512g: u32 = 9;

        pub const exfat_test_part_lba: u32 = 2048;

        pub const MemDisk = struct {
            bytes: []u8 = &.{},
            block_count: u32 = 0,
        };

        pub const ListCtx = extern struct {
            count: u32 = 0,
            last: [C.k_ra8_fs_short_name_len]u8 = @splat(0),
        };

        pub var disk: MemDisk = .{};

        pub fn memRead(ctx: ?*anyopaque, lba: u64, count: u32, buf: ?[*]u8) callconv(.c) C.Ra8Err {
            const d: *MemDisk = @ptrCast(@alignCast(ctx orelse return C.k_ra8_err_invalid_arg));
            if (lba + count > d.block_count) return C.k_ra8_err_out_of_range;
            const n: usize = @as(usize, count) * fmt_block_size;
            const off: usize = @as(usize, @intCast(lba)) * fmt_block_size;
            @memcpy((buf orelse return C.k_ra8_err_null_ptr)[0..n], d.bytes[off..][0..n]);
            return C.k_ra8_ok;
        }

        pub fn memWrite(ctx: ?*anyopaque, lba: u64, count: u32, buf: ?[*]const u8) callconv(.c) C.Ra8Err {
            const d: *MemDisk = @ptrCast(@alignCast(ctx orelse return C.k_ra8_err_invalid_arg));
            if (lba + count > d.block_count) return C.k_ra8_err_out_of_range;
            const n: usize = @as(usize, count) * fmt_block_size;
            const off: usize = @as(usize, @intCast(lba)) * fmt_block_size;
            @memcpy(d.bytes[off..][0..n], (buf orelse return C.k_ra8_err_null_ptr)[0..n]);
            return C.k_ra8_ok;
        }

        pub fn memCapacity(ctx: ?*anyopaque, block_count: ?*u64, block_size: ?*u32) callconv(.c) C.Ra8Err {
            const d: *MemDisk = @ptrCast(@alignCast(ctx orelse return C.k_ra8_err_invalid_arg));
            block_count.?.* = d.block_count;
            block_size.?.* = fmt_block_size;
            return C.k_ra8_ok;
        }

        pub const backend: C.Ra8FsBackend = .{
            .read_block = @ptrCast(&memRead),
            .write_block = @ptrCast(&memWrite),
            .get_capacity = @ptrCast(&memCapacity),
            .ctx = &disk,
        };

        pub var sink_boot: [fmt_block_size]u8 = @splat(0);
        pub var sink_vbr: [fmt_block_size]u8 = @splat(0);
        pub var sink_blocks: u32 = 0;

        pub fn sinkRead(ctx: ?*anyopaque, lba: u64, count: u32, buf: ?[*]u8) callconv(.c) C.Ra8Err {
            _ = ctx;
            _ = lba;
            const n: usize = @as(usize, count) * fmt_block_size;
            @memset((buf orelse return C.k_ra8_err_null_ptr)[0..n], 0);
            return C.k_ra8_ok;
        }

        pub fn sinkWrite(ctx: ?*anyopaque, lba: u64, count: u32, buf: ?[*]const u8) callconv(.c) C.Ra8Err {
            _ = ctx;
            const b = buf orelse return C.k_ra8_err_null_ptr;
            if (lba == 0 and count >= 1) {
                @memcpy(&sink_boot, b[0..fmt_block_size]);
            }
            if (lba == exfat_test_part_lba and count >= 1) {
                @memcpy(&sink_vbr, b[0..fmt_block_size]);
            }
            return C.k_ra8_ok;
        }

        pub fn sinkCapacity(ctx: ?*anyopaque, block_count: ?*u64, block_size: ?*u32) callconv(.c) C.Ra8Err {
            _ = ctx;
            block_count.?.* = sink_blocks;
            block_size.?.* = fmt_block_size;
            return C.k_ra8_ok;
        }

        pub const sink_backend: C.Ra8FsBackend = .{
            .read_block = @ptrCast(&sinkRead),
            .write_block = @ptrCast(&sinkWrite),
            .get_capacity = @ptrCast(&sinkCapacity),
            .ctx = null,
        };

        pub const EraseMode = u8;
        pub const erase_mode_zero: EraseMode = 0;
        pub const erase_mode_unsupported: EraseMode = 1;
        pub const erase_mode_error: EraseMode = 2;

        pub var erase_mode: EraseMode = erase_mode_zero;
        pub var erase_calls: u32 = 0;

        pub fn memErase(ctx: ?*anyopaque, lba: u64, count: u64) callconv(.c) C.Ra8Err {
            const d: *MemDisk = @ptrCast(@alignCast(ctx orelse return C.k_ra8_err_invalid_arg));
            erase_calls += 1;
            if (erase_mode == erase_mode_unsupported) return C.k_ra8_err_not_supported;
            if (erase_mode == erase_mode_error) return C.k_ra8_err_out_of_range;
            if (lba + count > d.block_count) return C.k_ra8_err_out_of_range;
            const n: usize = @as(usize, @intCast(count)) * fmt_block_size;
            const off: usize = @as(usize, @intCast(lba)) * fmt_block_size;
            @memset(d.bytes[off..][0..n], 0);
            return C.k_ra8_ok;
        }

        pub const backend_erase: C.Ra8FsBackend = .{
            .read_block = @ptrCast(&memRead),
            .write_block = @ptrCast(&memWrite),
            .get_capacity = @ptrCast(&memCapacity),
            .erase_blocks = @ptrCast(&memErase),
            .ctx = &disk,
        };

        pub var fault_read_at: u32 = 0;
        pub var fault_read_seen: u32 = 0;
        pub var fault_write_all: bool = false;
        pub var fault_read_lba: u64 = 0;
        pub var fault_lba_skip: u32 = 0;
        pub var fault_lba_armed: bool = false;

        pub fn faultReset() void {
            fault_read_at = 0;
            fault_read_seen = 0;
            fault_write_all = false;
            fault_read_lba = 0;
            fault_lba_skip = 0;
            fault_lba_armed = false;
        }

        pub fn faultReadLba(lba: u64, skip: u32) void {
            fault_read_lba = lba;
            fault_lba_skip = skip;
            fault_lba_armed = true;
        }

        pub fn faultRead(ctx: ?*anyopaque, lba: u64, count: u32, buf: ?[*]u8) callconv(.c) C.Ra8Err {
            if (fault_lba_armed and lba == fault_read_lba) {
                if (fault_lba_skip == 0) {
                    fault_lba_armed = false;
                    return C.k_ra8_err_hw_error;
                }
                fault_lba_skip -= 1;
            }
            fault_read_seen += 1;
            if (fault_read_at != 0 and fault_read_seen >= fault_read_at) {
                return C.k_ra8_err_hw_error;
            }
            return memRead(ctx, lba, count, buf);
        }

        pub fn faultWrite(ctx: ?*anyopaque, lba: u64, count: u32, buf: ?[*]const u8) callconv(.c) C.Ra8Err {
            if (fault_write_all) return C.k_ra8_err_hw_error;
            return memWrite(ctx, lba, count, buf);
        }

        pub const fault_backend: C.Ra8FsBackend = .{
            .read_block = @ptrCast(&faultRead),
            .write_block = @ptrCast(&faultWrite),
            .get_capacity = @ptrCast(&memCapacity),
            .ctx = &disk,
        };

        pub fn freeVolume() void {
            if (disk.bytes.len > 0) {
                std.testing.allocator.free(disk.bytes);
                disk.bytes = &.{};
            }
        }

        pub fn allocGarbageCard(blocks: u32) void {
            freeVolume();
            const total: usize = @as(usize, blocks) * fmt_block_size;
            disk.bytes = std.testing.allocator.alloc(u8, total) catch @panic("alloc failed");
            disk.block_count = blocks;
            @memset(disk.bytes[0..total], fmt_fill_unformatted);
        }

        pub fn countCb(name: ?[*:0]const u8, attr: u8, size: u64, ctx: ?*anyopaque) callconv(.c) void {
            _ = attr;
            _ = size;
            const lc: *ListCtx = @ptrCast(@alignCast(ctx orelse return));
            lc.count += 1;
            const src = std.mem.sliceTo(name orelse return, 0);
            const copy_len = @min(src.len, lc.last.len - 1);
            @memcpy(lc.last[0..copy_len], src[0..copy_len]);
            lc.last[copy_len] = 0;
        }
    };
}
