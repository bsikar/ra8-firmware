// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Shared fixture for `test_ra8_fs_fat_file_{open,err}_cov`.

const std = @import("std");
const mem_disk = @import("mem_disk_fixture.zig");

pub fn forC(comptime C: type) type {
    const md = mem_disk.forC(C, 512);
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

        pub const cov_block_size: u32 = 512;
        pub const cov_blocks_fat16: u32 = 8 * 1024;
        pub const cov_blocks_exfat: u32 = 131072;
        pub const cov_reads_inf: u32 = 0xFFFFFFFF;

        pub const MemDisk = mem_disk.MemDisk;
        pub var disk: MemDisk = .{};
        pub const memRead = md.read;
        pub const memWrite = md.write;
        pub const memCapacity = md.capacity;
        pub const InjectDisk = mem_disk.InjectDisk;
        pub var inject: InjectDisk = .{};
        pub const injRead = md.injRead;
        pub const injWrite = md.injWrite;
        pub const injCapacity = md.injCapacity;

        pub const state_backend: C.Ra8FsBackend = md.backend(&disk);

        pub fn put16(p: [*]u8, off: u32, v: u16) void {
            mem_disk.put16(p[0 .. off + 2], off, v);
        }

        pub fn buildFat16Volume() void {
            freeVolume();
            disk.byte_count = cov_blocks_fat16 * cov_block_size;
            disk.bytes = std.testing.allocator.alloc(u8, disk.byte_count) catch @panic("alloc failed");
            @memset(disk.bytes, 0);
            disk.block_count = cov_blocks_fat16;
            const bpb: [*]u8 = disk.bytes.ptr;
            put16(bpb, bpb_off_bytes_per_sec, @intCast(cov_block_size));
            bpb[bpb_off_sec_per_clus] = 1;
            put16(bpb, bpb_off_rsvd_sec_cnt, 1);
            bpb[bpb_off_num_fats] = 2;
            put16(bpb, bpb_off_root_ent_cnt, 16);
            put16(bpb, bpb_off_tot_sec16, @intCast(cov_blocks_fat16));
            put16(bpb, bpb_off_fat_sz16, 32);
            bpb[bpb_off_sig0] = bpb_sig0_val;
            bpb[bpb_off_sig1] = bpb_sig1_val;
        }

        pub fn buildExfatVolume() void {
            freeVolume();
            disk.byte_count = cov_blocks_exfat * cov_block_size;
            disk.bytes = std.testing.allocator.alloc(u8, disk.byte_count) catch @panic("alloc failed");
            @memset(disk.bytes, 0);
            disk.block_count = cov_blocks_exfat;
            var opts: C.Ra8FsFormatOpts = .{};
            opts.type = C.ra8_fs_type_exfat;
            if (C.ra8_fs_format(&state_backend, &opts) != C.ok) @panic("format failed");
        }

        pub fn freeVolume() void {
            disk.free();
        }

        pub fn countCb(name: ?[*:0]const u8, attr: u8, size: u64, ctx: ?*anyopaque) void {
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
    };
}
