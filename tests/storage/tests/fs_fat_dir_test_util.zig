// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Shared fixture for `test_ra8_fs_fat_dir_*_cov`, `alloc_*`, `rmdir`, and `timestamps*`.

const std = @import("std");
const common = @import("fs_fat_common_test_util.zig");

pub fn forC(comptime C: type) type {
    const cu = common.forC(C);
    const md = cu.md;
    return struct {
        pub const bpb_off_bytes_per_sec = common.bpb_off_bytes_per_sec;
        pub const bpb_off_sec_per_clus = common.bpb_off_sec_per_clus;
        pub const bpb_off_rsvd_sec_cnt = common.bpb_off_rsvd_sec_cnt;
        pub const bpb_off_num_fats = common.bpb_off_num_fats;
        pub const bpb_off_root_ent_cnt = common.bpb_off_root_ent_cnt;
        pub const bpb_off_tot_sec16 = common.bpb_off_tot_sec16;
        pub const bpb_off_fat_sz16 = common.bpb_off_fat_sz16;
        pub const bpb_off_sig0 = common.bpb_off_sig0;
        pub const bpb_off_sig1 = common.bpb_off_sig1;

        pub const bpb_sig0_val = common.bpb_sig0_val;
        pub const bpb_sig1_val = common.bpb_sig1_val;
        pub const byte_mask = common.byte_mask;

        pub const geo_blk_sz = common.block_size;
        pub const geo_fat16_spc1 = common.blocks_fat16_spc1;
        pub const geo_fat16_spc2 = common.blocks_fat16_spc2;
        pub const geo_exfat = common.blocks_exfat;
        pub const geo_reads_inf = common.reads_inf;

        pub const MemDisk = common.MemDisk;
        pub var disk: MemDisk = .{};
        pub const memRead = md.read;
        pub const memWrite = md.write;
        pub const memCapacity = md.capacity;
        pub const InjectDisk = common.InjectDisk;
        pub var inject: InjectDisk = .{};
        pub const injRead = md.injRead;
        pub const injWrite = md.injWrite;
        pub const injCapacity = md.injCapacity;

        pub const state_backend: C.Ra8FsBackend = md.backend(&disk);

        pub const WcountDisk = struct {
            bytes: []u8 = &.{},
            block_count: u32 = 0,
            byte_count: u32 = 0,
            writes_left: u32 = 0,
        };

        pub var wcount: WcountDisk = .{};

        pub fn wcoRead(ctx: ?*anyopaque, lba: u64, count: u32, buf: ?[*]u8) C.Ra8Err {
            const d: *const WcountDisk = @ptrCast(@alignCast(ctx orelse return C.invalid_arg));
            if (count > d.block_count or lba > d.block_count - count) return C.out_of_range;
            const n: usize = @as(usize, count) * geo_blk_sz;
            const off: usize = @as(usize, @intCast(lba)) * geo_blk_sz;
            @memcpy((buf orelse return C.null_ptr)[0..n], d.bytes[off..][0..n]);
            return C.ok;
        }

        pub fn wcoWrite(ctx: ?*anyopaque, lba: u64, count: u32, buf: ?[*]const u8) C.Ra8Err {
            const d: *WcountDisk = @ptrCast(@alignCast(ctx orelse return C.invalid_arg));
            if (d.writes_left == 0) return C.hw_error;
            d.writes_left -= 1;
            if (count > d.block_count or lba > d.block_count - count) return C.out_of_range;
            const n: usize = @as(usize, count) * geo_blk_sz;
            const off: usize = @as(usize, @intCast(lba)) * geo_blk_sz;
            @memcpy(d.bytes[off..][0..n], (buf orelse return C.null_ptr)[0..n]);
            return C.ok;
        }

        pub fn wcoCapacity(ctx: ?*anyopaque, block_count: ?*u64, block_size: ?*u32) C.Ra8Err {
            const d: *const WcountDisk = @ptrCast(@alignCast(ctx orelse return C.invalid_arg));
            block_count.?.* = d.block_count;
            block_size.?.* = geo_blk_sz;
            return C.ok;
        }

        pub fn put16(p: ?[*]u8, off: u32, v: u16) void {
            common.put16(p.?, off, v);
        }

        pub fn buildFat16Vol() void {
            common.buildFat16(&disk, geo_fat16_spc1, 1);
        }

        pub fn buildFat16Spc2Vol() void {
            common.buildFat16(&disk, geo_fat16_spc2, 2);
        }

        pub fn buildExfatVol() void {
            cu.buildExfat(&disk, &state_backend, geo_exfat);
        }

        pub fn freeVol() void {
            disk.free();
        }

        pub const countCb = common.countCb;

        pub fn swapToInject(h_in: ?*C.Ra8FsMount, reads_left: u32, writes_fail: u8) void {
            cu.swapToInject(&inject, &disk, h_in, reads_left, writes_fail);
        }

        pub fn swapToWcount(h_in: ?*C.Ra8FsMount, writes_left: u32) void {
            const h = h_in.?;
            wcount = .{
                .bytes = disk.bytes,
                .block_count = disk.block_count,
                .byte_count = disk.byte_count,
                .writes_left = writes_left,
            };
            h.backend.read_block = @ptrCast(&wcoRead);
            h.backend.write_block = @ptrCast(&wcoWrite);
            h.backend.get_capacity = @ptrCast(&wcoCapacity);
            h.backend.ctx = &wcount;
        }

        fn emptyFilePath(buf: *[32]u8, dir_path: []const u8, i: u32) [:0]u8 {
            return if (std.mem.eql(u8, dir_path, "/"))
                std.mem.printSentinel(buf, "/F{d:0>2}.TXT", .{i}, 0) catch unreachable
            else
                std.mem.printSentinel(buf, "{s}/G{d:0>2}.TXT", .{ dir_path, i }, 0) catch unreachable;
        }

        pub fn createEmptyFiles(h_in: ?*C.Ra8FsMount, dir_path: []const u8, count: u32) void {
            const h = h_in.?;
            for (0..count) |i| {
                var buf: [32]u8 = undefined;
                const name = emptyFilePath(&buf, dir_path, @intCast(i));
                var f: ?*C.Ra8FsFile = null;
                if (C.ra8_fs_open(h, name.ptr, C.ra8_fs_mode_write, &f) != C.ok) @panic("create open failed");
                if (C.ra8_fs_close(f) != C.ok) @panic("create close failed");
            }
        }

        pub fn unlinkEmptyFiles(h_in: ?*C.Ra8FsMount, dir_path: []const u8, count: u32) void {
            const h = h_in.?;
            for (0..count) |i| {
                var buf: [32]u8 = undefined;
                const name = emptyFilePath(&buf, dir_path, @intCast(i));
                if (C.ra8_fs_unlink(h, name.ptr) != C.ok) @panic("unlink failed");
            }
        }
    };
}
