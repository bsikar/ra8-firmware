// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Shared fixture for `test_ra8_fs_fat_dir_*_cov`, `alloc_*`, `rmdir`, and `timestamps*`.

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
        pub const bpb_off_sig0: u16 = 510;
        pub const bpb_off_sig1: u16 = 511;

        pub const bpb_sig0_val: u8 = 0x55;
        pub const bpb_sig1_val: u8 = 0xAA;
        pub const byte_mask: u8 = 0xFF;

        pub const geo_blk_sz: u32 = 512;
        pub const geo_fat16_spc1: u32 = 8 * 1024;
        pub const geo_fat16_spc2: u32 = 16 * 1024;
        pub const geo_exfat: u32 = 131072;
        pub const geo_reads_inf: u32 = 0xFFFFFFFF;

        pub const MemDisk = struct {
            bytes: []u8 = &.{},
            block_count: u32 = 0,
            byte_count: u32 = 0,
        };

        pub var disk: MemDisk = .{};

        pub fn memRead(ctx: ?*anyopaque, lba: u64, count: u32, buf: ?[*]u8) callconv(.c) C.Ra8Err {
            const d: *const MemDisk = @ptrCast(@alignCast(ctx orelse return C.k_ra8_err_invalid_arg));
            if (lba + count > d.block_count) return C.k_ra8_err_out_of_range;
            const n: usize = @as(usize, count) * geo_blk_sz;
            const off: usize = @as(usize, @intCast(lba)) * geo_blk_sz;
            @memcpy((buf orelse return C.k_ra8_err_null_ptr)[0..n], d.bytes[off..][0..n]);
            return C.k_ra8_ok;
        }

        pub fn memWrite(ctx: ?*anyopaque, lba: u64, count: u32, buf: ?[*]const u8) callconv(.c) C.Ra8Err {
            const d: *MemDisk = @ptrCast(@alignCast(ctx orelse return C.k_ra8_err_invalid_arg));
            if (lba + count > d.block_count) return C.k_ra8_err_out_of_range;
            const n: usize = @as(usize, count) * geo_blk_sz;
            const off: usize = @as(usize, @intCast(lba)) * geo_blk_sz;
            @memcpy(d.bytes[off..][0..n], (buf orelse return C.k_ra8_err_null_ptr)[0..n]);
            return C.k_ra8_ok;
        }

        pub fn memCapacity(ctx: ?*anyopaque, block_count: ?*u64, block_size: ?*u32) callconv(.c) C.Ra8Err {
            const d: *const MemDisk = @ptrCast(@alignCast(ctx orelse return C.k_ra8_err_invalid_arg));
            block_count.?.* = d.block_count;
            block_size.?.* = geo_blk_sz;
            return C.k_ra8_ok;
        }

        pub const state_backend: C.Ra8FsBackend = .{
            .read_block = @ptrCast(&memRead),
            .write_block = @ptrCast(&memWrite),
            .get_capacity = @ptrCast(&memCapacity),
            .ctx = &disk,
        };

        pub const InjectDisk = struct {
            bytes: []u8 = &.{},
            block_count: u32 = 0,
            byte_count: u32 = 0,
            reads_left: u32 = 0,
            writes_fail: u8 = 0,
        };

        pub var inject: InjectDisk = .{};

        pub fn injRead(ctx: ?*anyopaque, lba: u64, count: u32, buf: ?[*]u8) callconv(.c) C.Ra8Err {
            const d: *InjectDisk = @ptrCast(@alignCast(ctx orelse return C.k_ra8_err_invalid_arg));
            if (d.reads_left == 0) return C.k_ra8_err_hw_error;
            if (d.reads_left != geo_reads_inf) d.reads_left -= 1;
            if (lba + count > d.block_count) return C.k_ra8_err_out_of_range;
            const n: usize = @as(usize, count) * geo_blk_sz;
            const off: usize = @as(usize, @intCast(lba)) * geo_blk_sz;
            @memcpy((buf orelse return C.k_ra8_err_null_ptr)[0..n], d.bytes[off..][0..n]);
            return C.k_ra8_ok;
        }

        pub fn injWrite(ctx: ?*anyopaque, lba: u64, count: u32, buf: ?[*]const u8) callconv(.c) C.Ra8Err {
            const d: *InjectDisk = @ptrCast(@alignCast(ctx orelse return C.k_ra8_err_invalid_arg));
            if (d.writes_fail != 0) return C.k_ra8_err_hw_error;
            if (lba + count > d.block_count) return C.k_ra8_err_out_of_range;
            const n: usize = @as(usize, count) * geo_blk_sz;
            const off: usize = @as(usize, @intCast(lba)) * geo_blk_sz;
            @memcpy(d.bytes[off..][0..n], (buf orelse return C.k_ra8_err_null_ptr)[0..n]);
            return C.k_ra8_ok;
        }

        pub fn injCapacity(ctx: ?*anyopaque, block_count: ?*u64, block_size: ?*u32) callconv(.c) C.Ra8Err {
            const d: *const InjectDisk = @ptrCast(@alignCast(ctx orelse return C.k_ra8_err_invalid_arg));
            block_count.?.* = d.block_count;
            block_size.?.* = geo_blk_sz;
            return C.k_ra8_ok;
        }

        pub const WcountDisk = struct {
            bytes: []u8 = &.{},
            block_count: u32 = 0,
            byte_count: u32 = 0,
            writes_left: u32 = 0,
        };

        pub var wcount: WcountDisk = .{};

        pub fn wcoRead(ctx: ?*anyopaque, lba: u64, count: u32, buf: ?[*]u8) callconv(.c) C.Ra8Err {
            const d: *const WcountDisk = @ptrCast(@alignCast(ctx orelse return C.k_ra8_err_invalid_arg));
            if (lba + count > d.block_count) return C.k_ra8_err_out_of_range;
            const n: usize = @as(usize, count) * geo_blk_sz;
            const off: usize = @as(usize, @intCast(lba)) * geo_blk_sz;
            @memcpy((buf orelse return C.k_ra8_err_null_ptr)[0..n], d.bytes[off..][0..n]);
            return C.k_ra8_ok;
        }

        pub fn wcoWrite(ctx: ?*anyopaque, lba: u64, count: u32, buf: ?[*]const u8) callconv(.c) C.Ra8Err {
            const d: *WcountDisk = @ptrCast(@alignCast(ctx orelse return C.k_ra8_err_invalid_arg));
            if (d.writes_left == 0) return C.k_ra8_err_hw_error;
            d.writes_left -= 1;
            if (lba + count > d.block_count) return C.k_ra8_err_out_of_range;
            const n: usize = @as(usize, count) * geo_blk_sz;
            const off: usize = @as(usize, @intCast(lba)) * geo_blk_sz;
            @memcpy(d.bytes[off..][0..n], (buf orelse return C.k_ra8_err_null_ptr)[0..n]);
            return C.k_ra8_ok;
        }

        pub fn wcoCapacity(ctx: ?*anyopaque, block_count: ?*u64, block_size: ?*u32) callconv(.c) C.Ra8Err {
            const d: *const WcountDisk = @ptrCast(@alignCast(ctx orelse return C.k_ra8_err_invalid_arg));
            block_count.?.* = d.block_count;
            block_size.?.* = geo_blk_sz;
            return C.k_ra8_ok;
        }

        pub fn put16(p: ?[*]u8, off: u32, v: u16) void {
            p.?[off] = @intCast(v & byte_mask);
            p.?[off + 1] = @intCast((v >> 8) & byte_mask);
        }

        pub fn buildFat16Vol() void {
            freeVol();
            disk.byte_count = geo_fat16_spc1 * geo_blk_sz;
            disk.bytes = std.testing.allocator.alloc(u8, disk.byte_count) catch @panic("alloc failed");
            @memset(disk.bytes, 0);
            disk.block_count = geo_fat16_spc1;
            const bpb: [*]u8 = disk.bytes.ptr;
            put16(bpb, bpb_off_bytes_per_sec, @intCast(geo_blk_sz));
            bpb[bpb_off_sec_per_clus] = 1;
            put16(bpb, bpb_off_rsvd_sec_cnt, 1);
            bpb[bpb_off_num_fats] = 2;
            put16(bpb, bpb_off_root_ent_cnt, 16);
            put16(bpb, bpb_off_tot_sec16, @intCast(geo_fat16_spc1));
            put16(bpb, bpb_off_fat_sz16, 32);
            bpb[bpb_off_sig0] = bpb_sig0_val;
            bpb[bpb_off_sig1] = bpb_sig1_val;
        }

        pub fn buildFat16Spc2Vol() void {
            freeVol();
            disk.byte_count = geo_fat16_spc2 * geo_blk_sz;
            disk.bytes = std.testing.allocator.alloc(u8, disk.byte_count) catch @panic("alloc failed");
            @memset(disk.bytes, 0);
            disk.block_count = geo_fat16_spc2;
            const bpb: [*]u8 = disk.bytes.ptr;
            put16(bpb, bpb_off_bytes_per_sec, @intCast(geo_blk_sz));
            bpb[bpb_off_sec_per_clus] = 2;
            put16(bpb, bpb_off_rsvd_sec_cnt, 1);
            bpb[bpb_off_num_fats] = 2;
            put16(bpb, bpb_off_root_ent_cnt, 16);
            put16(bpb, bpb_off_tot_sec16, @intCast(geo_fat16_spc2));
            put16(bpb, bpb_off_fat_sz16, 32);
            bpb[bpb_off_sig0] = bpb_sig0_val;
            bpb[bpb_off_sig1] = bpb_sig1_val;
        }

        pub fn buildExfatVol() void {
            freeVol();
            disk.byte_count = geo_exfat * geo_blk_sz;
            disk.bytes = std.testing.allocator.alloc(u8, disk.byte_count) catch @panic("alloc failed");
            @memset(disk.bytes, 0);
            disk.block_count = geo_exfat;
            var opts: C.Ra8FsFormatOpts = .{};
            opts.type = C.k_ra8_fs_type_exfat;
            if (C.ra8_fs_format(&state_backend, &opts) != C.k_ra8_ok) @panic("format failed");
        }

        pub fn freeVol() void {
            if (disk.bytes.len > 0) {
                std.testing.allocator.free(disk.bytes);
                disk.bytes = &.{};
            }
        }

        pub fn countCb(name: ?[*:0]const u8, attr: u8, size: u64, ctx: ?*anyopaque) callconv(.c) void {
            _ = name;
            _ = attr;
            _ = size;
            const p: *u32 = @ptrCast(@alignCast(ctx orelse return));
            p.* += 1;
        }

        pub fn swapToInject(h_in: ?*C.Ra8FsMount, reads_left: u32, writes_fail: u8) void {
            const h = h_in.?;
            inject.bytes = disk.bytes;
            inject.block_count = disk.block_count;
            inject.byte_count = disk.byte_count;
            inject.reads_left = reads_left;
            inject.writes_fail = writes_fail;
            h.backend.read_block = @ptrCast(&injRead);
            h.backend.write_block = @ptrCast(&injWrite);
            h.backend.get_capacity = @ptrCast(&injCapacity);
            h.backend.ctx = &inject;
        }

        pub fn swapToWcount(h_in: ?*C.Ra8FsMount, writes_left: u32) void {
            const h = h_in.?;
            wcount.bytes = disk.bytes;
            wcount.block_count = disk.block_count;
            wcount.byte_count = disk.byte_count;
            wcount.writes_left = writes_left;
            h.backend.read_block = @ptrCast(&wcoRead);
            h.backend.write_block = @ptrCast(&wcoWrite);
            h.backend.get_capacity = @ptrCast(&wcoCapacity);
            h.backend.ctx = &wcount;
        }

        pub fn createEmptyFiles(h_in: ?*C.Ra8FsMount, dir_path: []const u8, count: u32) void {
            const h = h_in.?;
            var i: u32 = 0;
            while (i < count) : (i += 1) {
                var buf: [32]u8 = undefined;
                const name = if (std.mem.eql(u8, dir_path, "/"))
                    std.mem.printSentinel(&buf, "/F{d:0>2}.TXT", .{i}, 0) catch unreachable
                else
                    std.mem.printSentinel(&buf, "{s}/G{d:0>2}.TXT", .{ dir_path, i }, 0) catch unreachable;
                var f: ?*C.Ra8FsFile = null;
                if (C.ra8_fs_open(h, name.ptr, C.k_ra8_fs_mode_write, &f) != C.k_ra8_ok) @panic("create open failed");
                if (C.ra8_fs_close(f) != C.k_ra8_ok) @panic("create close failed");
            }
        }

        pub fn unlinkEmptyFiles(h_in: ?*C.Ra8FsMount, dir_path: []const u8, count: u32) void {
            const h = h_in.?;
            var i: u32 = 0;
            while (i < count) : (i += 1) {
                var buf: [32]u8 = undefined;
                const name = if (std.mem.eql(u8, dir_path, "/"))
                    std.mem.printSentinel(&buf, "/F{d:0>2}.TXT", .{i}, 0) catch unreachable
                else
                    std.mem.printSentinel(&buf, "{s}/G{d:0>2}.TXT", .{ dir_path, i }, 0) catch unreachable;
                if (C.ra8_fs_unlink(h, name.ptr) != C.k_ra8_ok) @panic("unlink failed");
            }
        }
    };
}
